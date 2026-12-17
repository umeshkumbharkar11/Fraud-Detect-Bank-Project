// FraudShield CI/CD pipeline
// Checkout -> Test -> (SonarQube) -> Docker build -> Trivy scan -> ECR push
// -> Deploy via SSM -> Health check (rollback on failure) -> Notify
//
// Jenkins prerequisites:
//   Plugins: Pipeline, Git, GitHub, Credentials Binding, Docker Pipeline
//   Credentials: 'github-credentials' (if private repo)
//   Env vars (Manage Jenkins > System or job): AWS_ACCOUNT_ID, AWS_REGION
//   IAM: Jenkins EC2 instance role (see terraform/iam.tf) — no static keys.

pipeline {
    agent any

    environment {
        AWS_REGION   = 'ap-south-1'
        ECR_REGISTRY = "${env.AWS_ACCOUNT_ID}.dkr.ecr.${env.AWS_REGION}.amazonaws.com"
        IMAGE_TAG    = "${env.GIT_COMMIT?.take(7) ?: 'latest'}"
        // Set to 'true' once a SonarQube server + 'sonarqube-token' credential exist
        RUN_SONAR    = 'false'
    }

    options {
        timestamps()
        timeout(time: 30, unit: 'MINUTES')
        disableConcurrentBuilds()
    }

    stages {
        stage('📥 Checkout') {
            steps {
                checkout scm
                sh 'git rev-parse --short HEAD'
            }
        }

        stage('🧪 Unit Tests') {
            parallel {
                stage('loan-api tests') {
                    steps {
                        dir('services/loan-api') {
                            sh 'npm install --ignore-scripts'
                            sh 'npm test'
                        }
                    }
                }
                stage('fraud-engine tests') {
                    steps {
                        dir('services/fraud-engine') {
                            sh 'python3 -m unittest discover tests -v'
                        }
                    }
                }
            }
        }

        stage('🔍 SonarQube Scan') {
            when { environment name: 'RUN_SONAR', value: 'true' }
            steps {
                withCredentials([string(credentialsId: 'sonarqube-token', variable: 'SONAR_TOKEN')]) {
                    sh '''
                        sonar-scanner \
                          -Dsonar.projectKey=fraudshield \
                          -Dsonar.sources=services,frontend \
                          -Dsonar.host.url=${SONAR_HOST_URL} \
                          -Dsonar.token=${SONAR_TOKEN}
                    '''
                }
            }
        }

        stage('🐳 Docker Build') {
            steps {
                sh """
                    docker build -t ${ECR_REGISTRY}/fraudshield/frontend:${IMAGE_TAG} ./frontend
                    docker build -t ${ECR_REGISTRY}/fraudshield/loan-api:${IMAGE_TAG} ./services/loan-api
                    docker build -t ${ECR_REGISTRY}/fraudshield/fraud-engine:${IMAGE_TAG} ./services/fraud-engine
                    docker build -t ${ECR_REGISTRY}/fraudshield/notify-service:${IMAGE_TAG} ./services/notify-service
                """
            }
        }

        stage('🛡️ Trivy Image Scan') {
            steps {
                sh """
                    for img in frontend loan-api fraud-engine notify-service; do
                      echo "Scanning \$img..."
                      trivy image --severity HIGH,CRITICAL --exit-code 1 \
                        ${ECR_REGISTRY}/fraudshield/\$img:${IMAGE_TAG}
                    done
                """
            }
        }

        stage('📦 Push to ECR') {
            steps {
                sh """
                    aws ecr get-login-password --region ${AWS_REGION} \
                      | docker login --username AWS --password-stdin ${ECR_REGISTRY}
                    for img in frontend loan-api fraud-engine notify-service; do
                      docker push ${ECR_REGISTRY}/fraudshield/\$img:${IMAGE_TAG}
                    done
                """
            }
        }

        stage('🚀 Deploy (SSM rolling)') {
            steps {
                // Deploys to backend + frontend ASG instances via SSM Run Command.
                // scripts/deploy.sh runs ON each instance (pull image, restart container).
                sh """
                    aws ssm send-command \
                      --region ${AWS_REGION} \
                      --document-name "AWS-RunShellScript" \
                      --targets "Key=tag:Tier,Values=backend" \
                      --parameters 'commands=["/opt/fraudshield/deploy.sh backend ${IMAGE_TAG}"]' \
                      --comment "FraudShield backend deploy ${IMAGE_TAG}"
                    aws ssm send-command \
                      --region ${AWS_REGION} \
                      --document-name "AWS-RunShellScript" \
                      --targets "Key=tag:Tier,Values=frontend" \
                      --parameters 'commands=["/opt/fraudshield/deploy.sh frontend ${IMAGE_TAG}"]' \
                      --comment "FraudShield frontend deploy ${IMAGE_TAG}"
                """
            }
        }

        stage('❤️ Health Check') {
            steps {
                // REPLACE_ME: set PORTAL_URL job env var to the ALB DNS / domain.
                sh '''
                    for i in $(seq 1 12); do
                      if curl -fsS "${PORTAL_URL}/health" > /dev/null; then
                        echo "✅ Portal healthy"
                        exit 0
                      fi
                      echo "Waiting for portal... ($i/12)"
                      sleep 10
                    done
                    echo "❌ Health check failed — rollback required"
                    exit 1
                '''
            }
        }
    }

    post {
        success {
            echo "✅ FraudShield deployed: tag ${IMAGE_TAG}"
            // Optional: Slack/Email notification plugin step goes here.
        }
        failure {
            echo "❌ Pipeline failed. Rollback: re-run deploy with previous IMAGE_TAG:"
            echo "   /opt/fraudshield/deploy.sh backend <previous-git-sha>"
            echo "   (ECR tags are immutable, so the previous image is always available.)"
        }
        always {
            sh 'docker image prune -f || true'
        }
    }
}
