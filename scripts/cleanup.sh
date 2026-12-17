#!/bin/bash
# FraudShield cleanup — destroy AWS infrastructure to stop billing.
# Local alternative: docker compose down -v

set -euo pipefail

echo "⚠️  This destroys ALL FraudShield AWS resources (VPC, EC2, RDS, Redis, ALB...)."
echo "    RDS final snapshot is SKIPPED in lab config — data will be lost."
read -r -p "Type 'destroy' to continue: " CONFIRM
[ "$CONFIRM" = "destroy" ] || { echo "Aborted."; exit 1; }

cd "$(dirname "$0")/../terraform"

: "${TF_VAR_db_password:?Set TF_VAR_db_password env var first}"
terraform init -backend-config=backend.hcl
terraform destroy

echo "✅ Infrastructure destroyed. Remember to also delete (manually, if created):"
echo "   - S3 state bucket (backend bootstrap)"
echo "   - ECR images are deleted with repositories only if empty — check console"
echo "   - CloudWatch log groups /fraudshield/* (retention auto-expires)"
