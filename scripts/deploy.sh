#!/bin/bash
# FraudShield deploy script — runs ON the EC2 instance (via Jenkins SSM or manually).
# Usage: ./deploy.sh <frontend|backend> <image-tag>
#
# Required env on the instance (set by SSM parameter / instance bootstrap):
#   AWS_ACCOUNT_ID, AWS_REGION (default ap-south-1)
# Backend also needs DB + Redis endpoints — fetched from Secrets Manager /
# environment file /opt/fraudshield/app.env (create during first setup).

set -euo pipefail

TIER="${1:?Usage: deploy.sh <frontend|backend> <image-tag>}"
IMAGE_TAG="${2:?Usage: deploy.sh <frontend|backend> <image-tag>}"
AWS_REGION="${AWS_REGION:-ap-south-1}"
: "${AWS_ACCOUNT_ID:?Set AWS_ACCOUNT_ID env var}"
ECR="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"

aws ecr get-login-password --region "$AWS_REGION" \
  | docker login --username AWS --password-stdin "$ECR"

run_container() {
  local name="$1" image="$2" port="$3"; shift 3
  docker pull "$image"
  docker rm -f "$name" 2>/dev/null || true
  docker run -d --name "$name" --restart unless-stopped \
    -p "$port" "$@" "$image"
  echo "✅ $name running ($image)"
}

if [ "$TIER" = "frontend" ]; then
  # NOTE: frontend Nginx proxies /api to host "loan-api".
  # In AWS, add --add-host loan-api:<backend-private-ip> or use an internal
  # ALB / Route 53 private hosted zone. See docs/IMPLEMENTATION_GUIDE.md.
  run_container fraudshield-frontend "$ECR/fraudshield/frontend:$IMAGE_TAG" "80:80" \
    ${BACKEND_PRIVATE_IP:+--add-host loan-api:$BACKEND_PRIVATE_IP}

elif [ "$TIER" = "backend" ]; then
  # Load DB/Redis/SNS config if present
  [ -f /opt/fraudshield/app.env ] && set -a && . /opt/fraudshield/app.env && set +a

  run_container fraudshield-fraud-engine "$ECR/fraudshield/fraud-engine:$IMAGE_TAG" "8000:8000" \
    -e REDIS_URL="${REDIS_URL:-}"

  run_container fraudshield-notify "$ECR/fraudshield/notify-service:$IMAGE_TAG" "3001:3001" \
    -e AWS_ENABLED=true -e AWS_REGION="$AWS_REGION" \
    -e SNS_TOPIC_ARN="${SNS_TOPIC_ARN:-}" -e SES_FROM_EMAIL="${SES_FROM_EMAIL:-}"

  run_container fraudshield-loan-api "$ECR/fraudshield/loan-api:$IMAGE_TAG" "3000:3000" \
    --add-host fraud-engine:127.0.0.1 --add-host notify-service:127.0.0.1 \
    -e DB_HOST="${DB_HOST:?Set DB_HOST}" -e DB_NAME="${DB_NAME:-fraudshield}" \
    -e DB_USER="${DB_USER:-fraudshield_app}" -e DB_PASSWORD="${DB_PASSWORD:?Set DB_PASSWORD}" \
    -e DB_SSL=true \
    -e FRAUD_ENGINE_URL="http://fraud-engine:8000" \
    -e NOTIFY_URL="http://notify-service:3001" \
    -e FRAUD_TEAM_EMAIL="${FRAUD_TEAM_EMAIL:-fraud-team@example.com}"

  # Health gate — Jenkins rolls back if this fails
  for i in $(seq 1 12); do
    if curl -fsS http://127.0.0.1:3000/health > /dev/null; then
      echo "✅ loan-api healthy"
      exit 0
    fi
    sleep 5
  done
  echo "❌ loan-api health check failed"
  exit 1
else
  echo "Unknown tier: $TIER (expected frontend|backend)" >&2
  exit 1
fi
