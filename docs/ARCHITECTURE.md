# 🗺️ FraudShield Architecture

**Concept:** Bajaj Finance's 5-Step Fraud Prevention Framework + case study
(blocking fraudulent loan applications), built as a production-style
3-tier AWS DevOps project.

## 3-Tier Design

```
                         🌐 Internet / Customer
                                  |
                        🛡️ AWS WAF + ALB (HTTPS/TLS)
                                  |
        ┌─────────────────────────VPC 10.0.0.0/16 (ap-south-1)─────────────────────────┐
        |                                                                               |
        |  🟢 PUBLIC SUBNETS 10.0.0.0/24, 10.0.1.0/24 (2 AZ)                            |
        |     Tier 1: Frontend ASG (Nginx + static portal)  |  Jenkins EC2  |  NAT GW   |
        |                                                                               |
        |  🟡 PRIVATE APP SUBNETS 10.0.10.0/24, 10.0.11.0/24 (2 AZ)                     |
        |     Tier 2: Backend ASG (Docker)                                              |
        |       ├── loan-api        Node.js Express :3000                               |
        |       ├── fraud-engine    Python FastAPI  :8000                               |
        |       └── notify-service  Node.js         :3001  -> SNS / SES                 |
        |                                                                               |
        |  🔴 PRIVATE DB SUBNETS 10.0.20.0/24, 10.0.21.0/24 (2 AZ, no internet route)   |
        |     Tier 3: RDS PostgreSQL Multi-AZ (KMS)  |  ElastiCache Redis (TLS, KMS)    |
        └───────────────────────────────────────────────────────────────────────────────┘
   📦 S3 KYC docs (KMS, versioning)   🔑 Secrets Manager   📜 CloudTrail -> S3 audit bucket
   📊 CloudWatch alarms + Prometheus/Grafana   🚨 GuardDuty + AWS Config + VPC Flow Logs
   👆 Cognito user pool (MFA) + Rekognition face-match (IAM permission wired)
```

## Security Group Chain

`Internet → ALB (443/80) → Frontend (80) → Backend (3000/3001/8000) → RDS (5432) / Redis (6379)`

Each tier accepts traffic **only** from the tier in front of it. The DB tier
has no route to the internet at all (no IGW, no NAT).

## Bajaj 5 Steps → Implementation

| # | Step | Implementation |
|---|------|----------------|
| 1 | 🤖 Advanced AI Algorithms | `fraud-engine`: velocity checks (Redis), document name mismatch, geo anomaly, amount/income ratio, odd-hour, optional scikit-learn IsolationForest. Score 0–100 → APPROVE <40, REVIEW 40–70, BLOCK >70 |
| 2 | 🔐 Data Encryption | KMS key (rotation on) for RDS, S3, EBS, ECR, Secrets Manager, SNS; TLS on ALB via ACM; Redis transit+at-rest encryption |
| 3 | 👆 Biometric Authentication | Cognito user pool with optional TOTP MFA; biometric consent captured per application (no consent = +20 risk); Rekognition `CompareFaces` IAM permission wired for selfie-vs-KYC |
| 4 | 🧾 Regular Audits | CloudTrail (multi-region, log validation, S3 data events on KYC bucket), AWS Config rules (encrypted volumes, RDS encryption, S3 public read), GuardDuty, VPC Flow Logs, app-level `audit_log` table |
| 5 | 📢 Customer Awareness | Portal awareness section (QR-scam warnings), QR-scam report form → `fraud_reports`, SNS SMS + SES email alerts on every decision |

## Request Flow (loan application)

1. Customer submits form → ALB (WAF checks: SQLi/XSS/rate-limit) → Frontend Nginx
2. Nginx proxies `/api/*` → loan-api (Tier 2)
3. loan-api validates input, upserts customer in RDS
4. loan-api calls fraud-engine `/score` (fail-safe: engine down → REVIEW, never blind-approve)
5. Decision + flags persisted (`loan_applications`, `fraud_flags`, `audit_log`)
6. notify-service alerts customer (SMS) and fraud team on BLOCK (SNS topic)
7. Prometheus scrapes `/metrics`; CloudWatch alarms watch ALB/RDS/fraud-spike

## Local vs AWS

`docker-compose.yml` mirrors the same tiers locally: frontend :8080,
loan-api :3000, fraud-engine :8000, notify :3001, postgres :5432,
redis :6379, prometheus :9090, grafana :3002. Notifications log locally
(`AWS_ENABLED=false`) instead of SNS/SES.

## Production Notes / Honest Limits

- One NAT gateway (lab cost). Production: one per AZ.
- Frontend→backend uses `--add-host loan-api:<ip>` in `scripts/deploy.sh`;
  production should use an internal ALB or Route 53 private hosted zone.
- Rekognition face-match and Cognito login UI are wired at IAM/infra level;
  the portal captures consent — full selfie upload flow is the next iteration.
- RDS `deletion_protection=false`, `skip_final_snapshot=true` for lab teardown;
  flip both for production.
