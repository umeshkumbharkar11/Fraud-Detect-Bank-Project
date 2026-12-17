# 🎬 Real-Time Production Use-Case Scenarios

Run them all with `./scripts/seed-fraud-scenarios.sh` against local compose
or the AWS ALB URL.

## Scenario 1 — Forged Document Loan Fraud (Bajaj Case Study) 📄🚨
- **Attack:** Fraudster applies for multiple loans with forged documents + stolen identity.
- **Detection:** `DOCUMENT_NAME_MISMATCH` (+35), `GEO_CITY_MISMATCH` (+15),
  `BIOMETRIC_NOT_CONSENTED` (+20), `AMOUNT_INCOME_RATIO_HIGH` (+20) → score ≥ 90.
- **Outcome:** 🔴 BLOCK, fraud team alerted via SNS, evidence in `fraud_flags` +
  `audit_log` + CloudTrail. Victim's credit history protected.
- **Seeded in DB:** `db/schema.sql` includes this exact record.

## Scenario 2 — Velocity Attack ⚡
- **Attack:** Bot submits 50 applications in 10 minutes, same PAN/mobile/IP pattern.
- **Detection:** Redis velocity counters (>3/hour) → `VELOCITY_*` flags (+30 each);
  WAF rate-limit (500 req/5min/IP) blocks at the edge.
- **Outcome:** Applications escalate REVIEW → BLOCK; `FraudBlockSpike` Prometheus
  alert + CloudWatch fraud-spike alarm notify the team; Grafana shows the spike live.

## Scenario 3 — Stolen Identity, Genuine Documents 🪪
- **Attack:** Real documents, but the applicant is not the owner.
- **Detection:** Name mismatch and/or missing biometric consent push score into
  REVIEW band; production adds Rekognition selfie-vs-KYC face-match.
- **Outcome:** 🟡 Held for manual verification; genuine customer alerted by SMS:
  "Someone tried to apply in your name."

## Scenario 4 — QR Code Scam Reporting 📱
- **Attack:** Fake "finance company" QR code on WhatsApp promising a refund.
- **Detection:** Customer reports via portal awareness section →
  `POST /api/fraud-reports` → `fraud_reports` table.
- **Outcome:** Fraud team tracks pattern; `QrScamReportSpike` alert (>10/hour)
  triggers an awareness-campaign update (Bajaj Step 5 in action).

## Scenario 5 — Insider / Audit Investigation 🕵️
- **Question:** "Who accessed customer KYC documents last Tuesday?"
- **Answer path:** CloudTrail S3 data events on the KYC bucket + app `audit_log`
  table + VPC Flow Logs. AWS Config proves encryption was never disabled.
- **Outcome:** Evidence in minutes, with log-file validation integrity.

## Scenario 6 — Production Outage During Peak Loan Season 🔥
- **Failure:** Backend CPU saturates / bad deployment.
- **Detection:** CloudWatch ALB 5xx alarm, Prometheus `LoanApiDown`,
  Grafana decision-rate panels flatline.
- **Recovery:** ASG target-tracking scales backend at 60% CPU; Jenkins health
  gate fails the pipeline and rollback = redeploy previous immutable ECR tag.
- **Outcome:** Zero-downtime rolling recovery; post-incident review from
  CloudWatch Logs (`/fraudshield/app`) + audit trail.

## Decision Bands Reference 🚦

| Score | Decision | Customer status |
|-------|----------|-----------------|
| < 40 | APPROVE | `APPROVED_FOR_PROCESSING` |
| 40–70 | REVIEW | `UNDER_MANUAL_REVIEW` |
| > 70 | BLOCK | `BLOCKED_FRAUD_SUSPECTED` |

Fail-safe: if fraud-engine is unreachable, loan-api defaults to REVIEW (50) —
never auto-approve blind.
