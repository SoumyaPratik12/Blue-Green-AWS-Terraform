#!/usr/bin/env bash
set -Eeuo pipefail

ACTIVE_COLOR="${1:?Usage: validate-and-rollback.sh <blue|green>}"
case "$ACTIVE_COLOR" in
  blue) PREVIOUS_COLOR="green" ;;
  green) PREVIOUS_COLOR="blue" ;;
  *) echo "Invalid active color: $ACTIVE_COLOR" >&2; exit 2 ;;
esac

if [[ "$ACTIVE_COLOR" == "blue" ]]; then
  TARGET_GROUP_ARN="$(terraform output -raw blue_target_group_arn)"
  PREVIOUS_TARGET_GROUP_ARN="$(terraform output -raw green_target_group_arn)"
else
  TARGET_GROUP_ARN="$(terraform output -raw green_target_group_arn)"
  PREVIOUS_TARGET_GROUP_ARN="$(terraform output -raw blue_target_group_arn)"
fi

APP_URL="$(terraform output -raw application_url)"
APP_URL="${APP_URL%/}"
TARGET_GROUP_NAME="$(aws elbv2 describe-target-groups \
  --target-group-arns "$TARGET_GROUP_ARN" \
  --query 'TargetGroups[0].TargetGroupName' --output text)"
SUFFIX="-${ACTIVE_COLOR}-tg"
BASE_NAME="${TARGET_GROUP_NAME%$SUFFIX}"
LOAD_BALANCER_NAME="${BASE_NAME}-alb"
LOAD_BALANCER_ARN="$(aws elbv2 describe-load-balancers \
  --names "$LOAD_BALANCER_NAME" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)"
LISTENER_ARN="$(aws elbv2 describe-listeners \
  --load-balancer-arn "$LOAD_BALANCER_ARN" \
  --query 'Listeners[?Port==\`80\`].ListenerArn | [0]' --output text)"

if [[ -z "$LISTENER_ARN" || "$LISTENER_ARN" == "None" ]]; then
  echo "Could not find the HTTP listener for $LOAD_BALANCER_NAME" >&2
  exit 1
fi

check_http_health() {
  local expected_color="$1"
  local attempt response

  for attempt in $(seq 1 24); do
    response="$(curl --fail --silent --show-error --max-time 8 "$APP_URL/health" 2>/dev/null || true)"
    if RESPONSE="$response" EXPECTED_COLOR="$expected_color" python3 - <<'PY'
import json
import os
import sys

try:
    payload = json.loads(os.environ["RESPONSE"])
except (KeyError, json.JSONDecodeError):
    sys.exit(1)

sys.exit(0 if payload.get("status") == "healthy"
         and payload.get("color") == os.environ["EXPECTED_COLOR"] else 1)
PY
    then
      echo "Application health verified: color=$expected_color"
      echo "$response"
      return 0
    fi
    echo "Health check attempt $attempt/24 failed for $expected_color; retrying in 10 seconds..."
    sleep 10
  done

  return 1
}

rollback() {
  echo "::error::Health validation failed for $ACTIVE_COLOR. Rolling traffic back to $PREVIOUS_COLOR."

  aws elbv2 modify-listener \
    --listener-arn "$LISTENER_ARN" \
    --default-actions "Type=forward,TargetGroupArn=$PREVIOUS_TARGET_GROUP_ARN"

  echo "ALB listener returned to $PREVIOUS_COLOR. Reconciling Terraform state..."
  terraform plan \
    -var="active_color=$PREVIOUS_COLOR" \
    -out=rollback.tfplan
  terraform apply -auto-approve rollback.tfplan

  echo "Waiting for the previous target group to become healthy..."
  aws elbv2 wait target-in-service \
    --target-group-arn "$PREVIOUS_TARGET_GROUP_ARN"

  if ! check_http_health "$PREVIOUS_COLOR"; then
    echo "::error::Traffic was switched back, but the previous environment did not pass its health check."
    return 1
  fi

  echo "Rollback completed. Terraform state and ALB traffic are reconciled."
}

echo "Waiting for $ACTIVE_COLOR targets to become healthy..."
if ! aws elbv2 wait target-in-service --target-group-arn "$TARGET_GROUP_ARN"; then
  echo "Target group did not become healthy."
  rollback
  exit 1
fi

if ! check_http_health "$ACTIVE_COLOR"; then
  rollback
  exit 1
fi

echo "Deployment validation passed. $ACTIVE_COLOR is serving traffic."
