output "alb_dns_name" {
  description = "Portal URL (point your domain / ACM cert here)"
  value       = "http://${aws_lb.main.dns_name}"
}

output "jenkins_url" {
  description = "Jenkins UI (admin IP only)"
  value       = "http://${aws_eip.jenkins.public_ip}:8080"
}

output "rds_endpoint" {
  description = "RDS PostgreSQL endpoint"
  value       = aws_db_instance.main.address
}

output "redis_endpoint" {
  description = "ElastiCache Redis primary endpoint (TLS)"
  value       = aws_elasticache_replication_group.redis.primary_endpoint_address
}

output "kyc_bucket" {
  description = "S3 bucket for KYC documents"
  value       = aws_s3_bucket.kyc.id
}

output "ecr_repositories" {
  description = "ECR repository URLs for Jenkins pushes"
  value = {
    frontend     = aws_ecr_repository.frontend.repository_url
    loan_api     = aws_ecr_repository.loan_api.repository_url
    fraud_engine = aws_ecr_repository.fraud_engine.repository_url
    notify       = aws_ecr_repository.notify.repository_url
  }
}

output "sns_alerts_topic" {
  description = "SNS topic ARN for fraud/infra alerts"
  value       = aws_sns_topic.alerts.arn
}

output "cognito_user_pool_id" {
  description = "Cognito user pool for customer auth (Step 3)"
  value       = aws_cognito_user_pool.customers.id
}
