# 🪜 Implementation Guide — From Scratch

## Part A: Run Locally First (15 minutes) 💻

```bash
git clone <your-repo-url> fraudshield-3tier
cd fraudshield-3tier
cp .env.example .env
docker compose up --build
```

- Portal: http://localhost:8080
- Grafana: http://localhost:3002 (admin/admin — import `monitoring/grafana-dashboard.json`)
- Prometheus: http://localhost:9090

Test the fraud scenarios:

```bash
chmod +x scripts/*.sh
./scripts/seed-fraud-scenarios.sh
```

Expected: genuine → APPROVE ✅, forged docs → BLOCK 🔴, velocity → flag ⚡,
name mismatch → REVIEW 🟡, QR report recorded 📱.

Run unit tests without Docker:

```bash
cd services/loan-api && npm install && npm test
cd ../fraud-engine && python3 -m unittest discover tests -v
```

## Part B: GitHub 🔀

```bash
git init
git add .
git commit -m "FraudShield 3-tier AWS DevOps project"
git branch -M main
git remote add origin https://github.com/<YOUR_USERNAME>/fraudshield-3tier-aws-devops.git
git push -u origin main
```

Branch strategy: `main` = production, `develop`, `feature/*` via Pull Requests.
`.gitignore` already blocks `.env`, tfstate, keys — never commit secrets 🚫🔑.

## Part C: AWS Infrastructure with Terraform 🏗️

### 1. Prerequisites
- AWS account, IAM user/role with admin (lab) + MFA
- `aws configure` (region `ap-south-1`), Terraform ≥ 1.6, an EC2 key pair

### 2. Fill your values
```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```
Edit `terraform/terraform.tfvars`: `admin_cidr` (your IP/32), `key_pair_name`,
`alert_email`, and optionally `certificate_arn` (ACM, for HTTPS).

### 3. Bootstrap remote state (one time)
```bash
./scripts/bootstrap-backend.sh
```
Creates the S3 state bucket (versioning + public access blocked) and writes
`terraform/backend.hcl`. No placeholder editing needed.
If it fails with `AccessDenied ... service control policy`, your account is
in an AWS Organization blocking S3 creation — use a personal account or ask
the org admin. Code-only validation: `terraform init -backend=false`.

### 4. Apply
```bash
cd terraform
export TF_VAR_db_password='<strong-password>'   # never commit this
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform output   # ALB DNS, Jenkins URL, RDS endpoint, ECR repos
```

### 5. Initialize the database
From a backend instance (SSM Session Manager) or bastion:
```bash
psql -h <rds-endpoint> -U fraudshield_app -d fraudshield -f db/schema.sql
```

### 6. Confirm SNS alert email
Check `alert_email` inbox and click the SNS subscription confirmation.

## Part D: Jenkins CI/CD 🚀

1. Open Jenkins URL from `terraform output` (admin IP only).
2. Initial admin password: `sudo cat /var/lib/jenkins/secrets/initialAdminPassword`
   (via SSM/SSH on the Jenkins instance).
3. Install suggested plugins + Docker Pipeline.
4. Create Pipeline job → "Pipeline script from SCM" → your GitHub repo → `Jenkinsfile`.
5. Job environment variables: `AWS_ACCOUNT_ID`, `PORTAL_URL` (ALB DNS).
6. GitHub webhook: repo Settings → Webhooks →
   `http://<jenkins-eip>:8080/github-webhook/` (restrict by security group in real prod;
   use a domain + HTTPS).
7. First build: tests → Docker build → Trivy scan → ECR push → SSM deploy → health check.

Instance-side deploy prerequisites:
- Copy `scripts/deploy.sh` to `/opt/fraudshield/deploy.sh` on app instances
  (or bake into a golden AMI / pull from S3 in user-data).
- Backend `/opt/fraudshield/app.env` with `DB_HOST`, `DB_PASSWORD`,
  `REDIS_URL=rediss://<redis-endpoint>:6379`, `SNS_TOPIC_ARN`, `SES_FROM_EMAIL`.
- Frontend needs `BACKEND_PRIVATE_IP` (or internal ALB — see ARCHITECTURE.md).

## Part E: Monitoring 📊

- CloudWatch alarms are created by Terraform (ALB 5xx, RDS CPU/storage,
  fraud-flag spike) → SNS email.
- Prometheus/Grafana run in compose locally; on AWS run them on the Jenkins/
  monitoring instance or use Amazon Managed Prometheus/Grafana.
- Import `monitoring/grafana-dashboard.json` in Grafana.
- Publish the custom metric from a cron/Lambda:
  `aws cloudwatch put-metric-data --namespace FraudShield --metric-name FraudFlagsPerHour --value <count>`

## Part F: Security Hardening Checklist 🔐

- [ ] ACM certificate + HTTPS listener (`certificate_arn`), HTTP→HTTPS redirect (automatic)
- [ ] SES sender identity verified; SNS SMS spending limit raised if needed
- [ ] RDS deletion protection + final snapshot ON for production
- [ ] One NAT gateway per AZ
- [ ] Jenkins behind HTTPS + restricted webhook source
- [ ] AWS Budgets alert at 80% (see COST_AND_CLEANUP.md)
- [ ] Weekly `terraform plan` drift check in CI

## Part G: Cleanup 🧹

```bash
export TF_VAR_db_password='<same-password>'
./scripts/cleanup.sh
```
