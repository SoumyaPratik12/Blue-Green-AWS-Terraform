#!/usr/bin/env bash
set -euo pipefail
COLOR="${1:?Usage: ./scripts/deploy.sh blue|green}"
[[ "$COLOR" == "blue" || "$COLOR" == "green" ]] || { echo "Color must be blue or green"; exit 1; }
cd terraform
terraform init
terraform fmt -check -recursive
terraform validate
terraform plan -var="active_color=$COLOR" -out=tfplan
terraform apply tfplan
rm -f tfplan
