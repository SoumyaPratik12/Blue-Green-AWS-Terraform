terraform {
  backend "s3" {
    # bootstrap-state.sh replaces this placeholder with your bucket name.
    bucket       = "REPLACE_WITH_TERRAFORM_STATE_BUCKET"
    key          = "blue-green/dev/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
