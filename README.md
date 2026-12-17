# 🛡️ FraudShield — 3-Tier Web Architecture on AWS with DevOps Tools

**Concept:** Bajaj Finance's 5-Step Fraud Prevention Framework + case study
(blocking fraudulent loan applications)
**Stack:** Terraform 🏗️ · Docker 🐳 · Git/GitHub 🔀 · Jenkins 🚀 · AWS EC2 ☁️ ·
Prometheus + Grafana 📊 · CloudWatch ☁️
**Region:** ap-south-1 (Mumbai) · **VPC:** 10.0.0.0/16

A customer applies for a loan on a web portal. Behind the scenes the system
checks every application like a security guard: AI scoring 🤖, encryption 🔐,
biometric consent 👆, audit trail 🧾, customer alerts 📢.
Fraud detected → flagged 🟡 → manual review → blocked 🔴.

## 🗺️ Architecture

```
                         🌐 Internet / Customer
                                  |
                        🛡️ AWS WAF + ALB (HTTPS)
                                  |
        ┌──────────────── VPC 10.0.0.0/16 (ap-south-1) ────────────────┐
        |  🟢 PUBLIC:  Tier 1 Frontend ASG (Nginx) | Jenkins | NAT     |
        |  🟡 PRIVATE APP: Tier 2 Backend ASG (Docker)                 |
        |       loan-api :3000 · fraud-engine :8000 · notify :3001     |
        |  🔴 PRIVATE DB: Tier 3 RDS PostgreSQL Multi-AZ | Redis       |
        └──────────────────────────────────────────────────────────────┘
   📦 S3 KYC (KMS)  🔑 Secrets Manager  📜 CloudTrail  🚨 GuardDuty + Config
   📊 CloudWatch alarms + Prometheus/Grafana  👆 Cognito MFA
```

Full details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## 🚀 Quick Start (Local)

```bash
cp .env.example .env
docker compose up --build
# Portal:     http://localhost:8080
# Grafana:    http://localhost:3002  (admin/admin)
# Prometheus: http://localhost:9090

./scripts/seed-fraud-scenarios.sh   # run the 6 fraud scenarios
```

## ☁️ Deploy on AWS

```bash
# 1. One-time: create state bucket + backend.hcl (needs AWS credentials)
./scripts/bootstrap-backend.sh

# 2. Fill your values
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
#    edit terraform.tfvars: admin_cidr (your IP/32), key_pair_name, alert_email

# 3. Deploy
cd terraform
export TF_VAR_db_password='YourStrongPassword123!'
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
terraform output   # ALB DNS, Jenkins URL, ECR repos

# Validate code only (no AWS resources, no cost):
#   terraform init -backend=false && terraform validate
```

> ⚠️ If bootstrap fails with `AccessDenied ... explicit deny in a service
> control policy`, your account is in an AWS Organization that blocks S3
> bucket creation. Use a personal AWS account or ask the org admin —
> this cannot be fixed in code.

Then configure Jenkins (Pipeline from SCM → `Jenkinsfile`) for CI/CD:
test → SonarQube (optional) → Docker build → Trivy scan → ECR push →
SSM deploy → health check → rollback on failure.

Step-by-step: [docs/IMPLEMENTATION_GUIDE.md](docs/IMPLEMENTATION_GUIDE.md) ·
Scenarios: [docs/USE_CASES.md](docs/USE_CASES.md) ·
Cost/cleanup: [docs/COST_AND_CLEANUP.md](docs/COST_AND_CLEANUP.md)

## 📁 Project Structure

```
fraudshield-3tier/
├── frontend/                  # Tier 1: static portal + Nginx (Docker)
├── services/
│   ├── loan-api/              # Tier 2: Node.js Express API + tests
│   ├── fraud-engine/          # Tier 2: Python FastAPI AI scoring + tests
│   └── notify-service/        # Tier 2: SNS/SES notifications
├── db/schema.sql              # Tier 3: PostgreSQL schema + seed (case study)
├── terraform/                 # VPC, ALB, ASGs, RDS, Redis, WAF, IAM,
│                              # CloudTrail, GuardDuty, Config, alarms
├── monitoring/                # Prometheus config, alert rules, Grafana dashboard
├── scripts/                   # deploy.sh, seed-fraud-scenarios.sh, cleanup.sh
├── docs/                      # Architecture, implementation guide, use cases, cost
├── docker-compose.yml         # Full local stack
├── Jenkinsfile                # CI/CD pipeline
└── README.md
```

## 🧪 Tests

```bash
cd services/loan-api && npm install && npm test        # node --test
cd services/fraud-engine && python3 -m unittest discover tests -v
```

## ⚠️ Before AWS Deployment — Replace These Placeholders

| Placeholder | Where |
|-------------|-------|
| `admin_cidr` (your IP/32) | `terraform/variables.tf` |
| `key_pair_name` | `terraform/variables.tf` |
| `alert_email` | `terraform/variables.tf` |
| `certificate_arn` (ACM, for HTTPS) | `terraform/variables.tf` |
| State bucket `<ACCOUNT_ID>` | `terraform/backend.tf` |
| `TF_VAR_db_password` | your shell env (never commit) |
| Jenkins `AWS_ACCOUNT_ID`, `PORTAL_URL` | Jenkins job env vars |

---

*Built as a learning project inspired by Bajaj Finance's public fraud-prevention
framework. Not affiliated with Bajaj Finance.*
*© 2026 Cloud Messenger™ — Learn • Build • Visualize • Troubleshoot • Grow ·
Made with care by Cloud Messenger™*
