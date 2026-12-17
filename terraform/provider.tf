provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "FraudShield"
      Environment = var.environment
      ManagedBy   = "Terraform"
      Owner       = "Cloud Messenger"
    }
  }
}

data "aws_caller_identity" "current" {}

# Latest Ubuntu 22.04 LTS AMI (Canonical)
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}
