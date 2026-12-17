#!/bin/bash
# FraudShield app-server bootstrap (frontend + backend EC2).
# Installs Docker + AWS CLI. Application containers are deployed by
# Jenkins (SSM) / scripts/deploy.sh pulling images from ECR.
set -euxo pipefail

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y docker.io awscli jq curl unzip

systemctl enable docker
systemctl start docker
usermod -aG docker ubuntu

# CloudWatch agent placeholder: containers log via Docker awslogs driver
# configured at deploy time (log group /fraudshield/app).

echo "app-server bootstrap complete" > /var/log/fraudshield-bootstrap.log
