variable "aws_region" {
  description = "AWS region (Mumbai)"
  type        = string
  default     = "ap-south-1"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "prod"
}

variable "project_name" {
  description = "Project name used in resource names"
  type        = string
  default     = "fraudshield"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "Availability Zones (2 for HA)"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}

variable "admin_cidr" {
  description = "YOUR public IP in CIDR form for SSH/Jenkins access, e.g. 203.0.113.5/32. REPLACE_ME before apply."
  type        = string
  default     = "203.0.113.5/32" # REPLACE_ME
}

variable "key_pair_name" {
  description = "Existing EC2 key pair name for SSH access. REPLACE_ME before apply."
  type        = string
  default     = "fraudshield-key" # REPLACE_ME
}

variable "certificate_arn" {
  description = "ACM certificate ARN for HTTPS on the ALB. Leave empty for HTTP-only (lab). REPLACE_ME for production."
  type        = string
  default     = ""
}

variable "db_password" {
  description = "RDS master password. Pass via environment: export TF_VAR_db_password='...' — never commit it."
  type        = string
  sensitive   = true
}

variable "alert_email" {
  description = "Email for CloudWatch/SNS fraud + infra alerts. REPLACE_ME before apply."
  type        = string
  default     = "fraud-team@example.com" # REPLACE_ME
}

variable "frontend_instance_type" {
  type    = string
  default = "t3.micro"
}

variable "backend_instance_type" {
  type    = string
  default = "t3.small"
}

variable "jenkins_instance_type" {
  type    = string
  default = "t3.medium"
}
