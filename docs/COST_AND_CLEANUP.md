# 💰 Cost & Cleanup

## Estimated AWS Cost (ap-south-1, lab sizing, 24×7)

Rough monthly estimates — verify with the AWS Pricing Calculator before apply.

| Resource | Config | ~USD/month |
|----------|--------|-----------|
| ALB | 1 ALB + low LCU | ~18 |
| NAT Gateway | 1 (lab) | ~32 + data |
| Frontend EC2 | 2 × t3.micro | ~15 |
| Backend EC2 | 2 × t3.small | ~30 |
| Jenkins EC2 | 1 × t3.medium + EIP | ~30 |
| RDS PostgreSQL | db.t3.micro Multi-AZ | ~26 |
| ElastiCache Redis | 2 × cache.t3.micro | ~25 |
| EBS gp3 | ~150 GB total | ~14 |
| S3 + KMS + CloudTrail + Config + GuardDuty | low volume | ~10–20 |
| WAF | 1 ACL + managed rules | ~10 |
| **Total** | | **~210–220/month** |

💡 Lab tip: `terraform destroy` when not practicing. A weekend of hands-on
work costs only a few dollars. Biggest fixed costs are NAT + ALB + Jenkins.

Cost controls:
- AWS Budgets alert at 80% of your monthly limit
- ASG min sizes are the floor — lower to 1 per tier for pure lab (less HA)
- Stop Jenkins instance when idle (EBS still billed, compute stops)

## Cleanup 🧹

```bash
export TF_VAR_db_password='<same-password-used-at-apply>'
./scripts/cleanup.sh   # asks you to type "destroy"
```

Manual leftovers to check afterwards:
- S3 state bucket + DynamoDB lock table (backend bootstrap resources)
- ECR repositories (deleted by Terraform only when empty — force-delete images if needed)
- CloudWatch log groups `/fraudshield/*` (auto-expire by retention)
- SNS email subscription, ACM certificate, EC2 key pair (yours to keep/delete)

Local cleanup: `docker compose down -v` (removes containers + volumes).
