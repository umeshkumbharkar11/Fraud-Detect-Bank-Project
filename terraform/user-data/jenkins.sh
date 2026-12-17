#!/bin/bash
# FraudShield Jenkins server bootstrap: Java 21 + Jenkins + Docker + tools.
set -euxo pipefail

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y fontconfig openjdk-21-jre docker.io awscli jq git curl unzip python3 python3-pip nodejs npm

# Jenkins official repo
curl -fsSL https://pkg.jenkins.io/debian-stable/jenkins.io-2023.key \
  | tee /usr/share/keyrings/jenkins-keyring.asc > /dev/null
echo "deb [signed-by=/usr/share/keyrings/jenkins-keyring.asc] https://pkg.jenkins.io/debian-stable binary/" \
  | tee /etc/apt/sources.list.d/jenkins.list > /dev/null
apt-get update -y
apt-get install -y jenkins

# Trivy image scanner (pipeline security stage)
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh \
  | sh -s -- -b /usr/local/bin

# Docker access for Jenkins user
systemctl enable docker
systemctl start docker
usermod -aG docker jenkins
usermod -aG docker ubuntu

systemctl enable jenkins
systemctl restart jenkins

echo "jenkins bootstrap complete" > /var/log/fraudshield-jenkins-bootstrap.log
