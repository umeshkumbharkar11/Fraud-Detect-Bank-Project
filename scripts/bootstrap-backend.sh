#!/usr/bin/env bash
# One-time bootstrap: create the Terraform state bucket and write backend.hcl
set -euo pipefail
REGION="${AWS_REGION:-ap-south-1}"
cd "$(dirname "$0")/../terraform"

ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET="fraudshield-tfstate-${ACCOUNT_ID}"
echo "Account: ${ACCOUNT_ID}  Region: ${REGION}  Bucket: ${BUCKET}"

if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "Bucket already exists: $BUCKET"
else
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" \
    --create-bucket-configuration LocationConstraint="$REGION"
  aws s3api put-bucket-versioning --bucket "$BUCKET" \
    --versioning-configuration Status=Enabled
  aws s3api put-public-access-block --bucket "$BUCKET" \
    --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  echo "Bucket created with versioning + public access blocked."
fi

cat > backend.hcl <<HCL
bucket = "${BUCKET}"
HCL
echo "Wrote terraform/backend.hcl"
echo "Next: terraform init -backend-config=backend.hcl && terraform plan"
