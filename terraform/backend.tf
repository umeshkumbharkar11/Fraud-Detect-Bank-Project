# Remote state backend (S3 with native lockfile) — PARTIAL configuration.
#
# The bucket name is NOT hard-coded here (that caused the
# "fraudshield-tfstate-REPLACE_ME_ACCOUNT_ID does not exist" error).
# Instead:
#   1. Run:  ../scripts/bootstrap-backend.sh
#      (creates the S3 bucket and writes terraform/backend.hcl)
#   2. Run:  terraform init -backend-config=backend.hcl
#
# Local lab / code validation only (no AWS resources, no cost):
#   terraform init -backend=false
#   terraform validate
#
# NOTE: If your AWS account is inside an Organization and an SCP denies
# s3:CreateBucket, the bootstrap will fail with AccessDenied. That cannot
# be fixed in code — use a personal account or ask the org admin.

terraform {
  backend "s3" {
    key          = "fraudshield/terraform.tfstate"
    region       = "ap-south-1"
    encrypt      = true
    use_lockfile = true
  }
}
