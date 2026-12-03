#!/usr/bin/env bash
set -euo pipefail
COLOR="${1:?Usage: ./scripts/rollback.sh blue|green}"
[[ "$COLOR" == "blue" || "$COLOR" == "green" ]] || { echo "Color must be blue or green"; exit 1; }
cd terraform
terraform init
terraform apply -var="active_color=$COLOR"
