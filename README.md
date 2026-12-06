# Blue-Green AWS Deployment with Terraform

This project provisions two EC2 Auto Scaling Groups (Blue and Green) behind an AWS Application Load Balancer. Terraform changes the ALB listener target group to switch production traffic.

## Work entirely in GitHub Codespaces

No local installation or project download is required.

1. Open this repository on GitHub.
2. Select **Code → Codespaces → Create codespace on main**.
3. Wait for the Dev Container to finish installing Terraform, AWS CLI and Python.
4. Open the Codespaces terminal.

Verify tools:

```bash
terraform version
aws --version
python3 --version
```

## AWS authentication in Codespaces

Use AWS-issued credentials only. Do not invent access keys or commit credentials to this repository.

For a temporary learning session, configure the AWS CLI with credentials issued for your IAM identity:

```bash
aws configure
aws sts get-caller-identity
```

If the credentials are temporary STS credentials, set the matching session token as well. For a longer-lived setup, prefer AWS IAM Identity Center or another short-lived credential flow. Do not use root-user access keys.

## Bootstrap Terraform remote state

From the repository root:

```bash
chmod +x scripts/*.sh
./scripts/bootstrap-state.sh
```

The script creates an S3 state bucket with versioning, encryption and public access blocked, then writes the bucket name into `terraform/backend.tf`. The backend uses S3 native lockfiles.

**Important:** The generated bucket name is account-specific and must be committed to the repository for GitHub Actions to use the same backend:

```bash
git add terraform/backend.tf
git commit -m "Configure Terraform remote state backend"
git push
```

Do not commit AWS credentials, state files or `terraform.tfvars`.

## Initialize and validate

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
cd terraform
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

Review the plan before applying. The default deployment routes traffic to Blue.

## Deploy Blue and test both environments

From the `terraform/` directory:

```bash
terraform apply -var="active_color=blue"
terraform output -raw application_url
```

Wait for the Blue and Green target groups to report healthy targets in the AWS EC2 console. Inspect Green health:

```bash
aws elbv2 describe-target-health \
  --target-group-arn "$(terraform output -raw green_target_group_arn)"
```

Switch production traffic to Green only after it is healthy:

```bash
terraform apply -var="active_color=green"
curl "$(terraform output -raw application_url)/health"
```

Rollback to Blue:

```bash
../scripts/rollback.sh blue
```

## GitHub Actions using AWS OIDC

1. In AWS IAM, create an OIDC identity provider for `https://token.actions.githubusercontent.com` with audience `sts.amazonaws.com`, if one does not already exist.
2. Create an IAM role with a trust policy restricted to this repository and the GitHub Environments used by the workflow. Include these subjects:

   - `repo:SoumyaPratik12/Blue-Green-AWS-Terraform:environment:terraform-plan`
   - `repo:SoumyaPratik12/Blue-Green-AWS-Terraform:environment:production`

   Restrict the audience to `sts.amazonaws.com`. If using immutable repository subjects, configure the corresponding owner and repository IDs as well.
3. Attach a least-privilege policy for the Terraform-managed VPC, EC2, ELB, Auto Scaling, IAM instance profile/role and S3 state/lockfile resources. Restrict `iam:PassRole` to this project's EC2 role. Scope EC2 and ELB actions to the project resources wherever the action supports resource-level permissions; use `Resource: "*"` only for actions that require it (often describe/list actions).

   `ec2:RunInstances` needs separate review before narrowing: its authorization can involve the AMI, instance, subnet, network interface, volume, security group and other resources. Do not replace broad `RunInstances` resource patterns with only an instance ARN; verify the complete resource set and conditions required by the deployment flow. The deployment policy is managed in AWS and is not checked into this repository.

   For the EC2 role and instance profile in `terraform/main.tf`, split their IAM permissions into these scoped statements. The ARNs use this repository's default account and resource names; update them if those values change. These statements reflect the AWS provider version locked in this repository. The role read path requires `iam:ListRolePolicies`, even though this configuration defines no inline role policies; role cleanup also calls `iam:ListInstanceProfilesForRole`.

   ```json
   {
     "Sid": "ManageProjectEC2RoleLifecycle",
     "Effect": "Allow",
     "Action": [
       "iam:CreateRole",
       "iam:DeleteRole",
       "iam:GetRole",
       "iam:TagRole",
       "iam:UntagRole",
       "iam:ListRolePolicies",
       "iam:ListInstanceProfilesForRole"
     ],
     "Resource": "arn:aws:iam::560324877984:role/blue-green-aws-dev-ec2-role"
   }
   ```
   ```json
   {
     "Sid": "AttachOnlyApprovedEC2RolePolicy",
     "Effect": "Allow",
     "Action": [
       "iam:AttachRolePolicy",
       "iam:DetachRolePolicy"
     ],
     "Resource": "arn:aws:iam::560324877984:role/blue-green-aws-dev-ec2-role",
     "Condition": {
       "StringEquals": {
         "iam:PolicyARN": "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
       }
     }
   }
   ```
   ```json
   {
     "Sid": "ReadProjectEC2RolePolicyAttachments",
     "Effect": "Allow",
     "Action": "iam:ListAttachedRolePolicies",
     "Resource": "arn:aws:iam::560324877984:role/blue-green-aws-dev-ec2-role"
   }
   ```
   Keep `iam:ListAttachedRolePolicies` separate: AWS does not list `iam:PolicyARN` as a condition key for that action, so the attachment condition would prevent Terraform from reading the role's attachments.

   ```json
   {
     "Sid": "ManageProjectEC2InstanceProfile",
     "Effect": "Allow",
     "Action": [
       "iam:CreateInstanceProfile",
       "iam:DeleteInstanceProfile",
       "iam:GetInstanceProfile",
       "iam:AddRoleToInstanceProfile",
       "iam:RemoveRoleFromInstanceProfile",
       "iam:TagInstanceProfile",
       "iam:UntagInstanceProfile"
     ],
     "Resource": "arn:aws:iam::560324877984:instance-profile/blue-green-aws-dev-ec2-profile"
   }
   ```
   `iam:AddRoleToInstanceProfile` also requires `iam:PassRole`:

   ```json
   {
     "Sid": "PassProjectEC2RoleToEC2",
     "Effect": "Allow",
     "Action": "iam:PassRole",
     "Resource": "arn:aws:iam::560324877984:role/blue-green-aws-dev-ec2-role",
     "Condition": {
       "StringEquals": {
         "iam:PassedToService": "ec2.amazonaws.com"
       }
     }
   }
   ```
   Remove `iam:UpdateAssumeRolePolicy` from the deployment role so trust-policy changes remain administrative. Terraform still creates the initial trust policy through `iam:CreateRole`; later trust-policy changes in Terraform will require a separately authorized administrative apply. This configuration has no inline role policies, so do not grant `iam:GetRolePolicy` unless that changes.

   Keep the S3 backend permissions limited to the exact Terraform state bucket, state object and lock object. Add the following statements to the existing `BlueGreenTerraformDeployPolicy` for CloudWatch. The alarm and dashboard ARNs below match this repository's default account, region, project name and environment; update them if those values change. `DescribeAlarms` requires `"Resource": "*"`:

   ```json
   {
     "Sid": "ProjectCloudWatchAlarmManagement",
     "Effect": "Allow",
     "Action": [
       "cloudwatch:PutMetricAlarm",
       "cloudwatch:DeleteAlarms",
       "cloudwatch:ListTagsForResource",
       "cloudwatch:TagResource"
     ],
     "Resource": "arn:aws:cloudwatch:ap-south-1:560324877984:alarm:blue-green-aws-dev-*"
   }
   ```
   ```json
   {
     "Sid": "DescribeCloudWatchAlarms",
     "Effect": "Allow",
     "Action": "cloudwatch:DescribeAlarms",
     "Resource": "*"
   }
   ```
   ```json
   {
     "Sid": "CloudWatchDashboardManagement",
     "Effect": "Allow",
     "Action": [
       "cloudwatch:GetDashboard",
       "cloudwatch:PutDashboard",
       "cloudwatch:DeleteDashboards"
     ],
     "Resource": "arn:aws:cloudwatch::560324877984:dashboard/blue-green-aws-dev-dashboard"
   }
   ```
4. In GitHub repository **Settings → Secrets and variables → Actions**, add `AWS_GITHUB_ACTIONS_ROLE_ARN` with the role ARN.
5. Create two GitHub Environments: `terraform-plan` and `production`. Restrict deployment branches to `main`. Configure required reviewers for `production` to retain deployment approval.
6. Pushes run formatting and validation. To switch traffic, open **Actions → Terraform Blue-Green → Run workflow**, select Blue or Green, and run it.

The workflow uses OIDC, not long-lived AWS access keys. It expects the configured S3 backend to be committed in `terraform/backend.tf`.

## Architecture and security notes

- VPC with two public subnets in separate Availability Zones.
- Internet-facing ALB on HTTP port 80.
- Separate Blue and Green target groups and EC2 Auto Scaling Groups.
- Instances accept port 8080 only from the ALB security group.
- No SSH ingress; instances have an SSM instance role.
- This is a cost-conscious learning architecture. Public application subnets and HTTP are not production hardening. Production should use private subnets, HTTPS with ACM, controlled egress, least-privilege IAM and stronger deployment validation.

## Cleanup

From `terraform/`:

```bash
terraform destroy
```

The remote state bucket is retained. Delete it separately only after confirming the Terraform state and its version history are no longer needed.

AWS resources are billable. Check account permissions, organizational SCPs, service quotas and regional pricing before applying.
