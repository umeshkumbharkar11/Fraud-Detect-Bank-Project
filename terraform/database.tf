# Tier 3: RDS PostgreSQL (Multi-AZ, KMS) + ElastiCache Redis (velocity counters)
# DB credentials in Secrets Manager (Step 2).

resource "aws_db_subnet_group" "main" {
  name       = "${var.project_name}-db-subnets"
  subnet_ids = aws_subnet.private_db[*].id
  tags       = { Name = "${var.project_name}-db-subnets" }
}

resource "aws_db_instance" "main" {
  identifier     = "${var.project_name}-postgres"
  engine         = "postgres"
  engine_version = "16"
  instance_class = "db.t3.micro" # lab size; production: db.r6g.large+

  allocated_storage     = 20
  max_allocated_storage = 100
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = aws_kms_key.main.arn

  db_name  = "fraudshield"
  username = "fraudshield_app"
  password = var.db_password # TF_VAR_db_password only — never commit

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.database.id]
  multi_az               = true
  publicly_accessible    = false

  backup_retention_period = 7
  backup_window           = "18:30-19:30" # UTC = 00:00-01:00 IST
  maintenance_window      = "sun:20:30-sun:21:30"

  deletion_protection = false # lab; set true in production
  skip_final_snapshot = true  # lab; set false in production

  performance_insights_enabled = true

  tags = { Name = "${var.project_name}-postgres" }
}

# DB secret for app servers (read via IAM role, injected at deploy time)
resource "aws_secretsmanager_secret" "db" {
  name       = "${var.project_name}/db-credentials"
  kms_key_id = aws_kms_key.main.arn
  tags       = { Name = "${var.project_name}-db-credentials" }
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id = aws_secretsmanager_secret.db.id
  secret_string = jsonencode({
    host     = aws_db_instance.main.address
    port     = 5432
    dbname   = "fraudshield"
    username = "fraudshield_app"
    password = var.db_password
  })
}

# ---------- ElastiCache Redis (velocity counters) ----------
resource "aws_elasticache_subnet_group" "main" {
  name       = "${var.project_name}-redis-subnets"
  subnet_ids = aws_subnet.private_db[*].id
}

resource "aws_elasticache_replication_group" "redis" {
  replication_group_id       = "${var.project_name}-redis"
  description                = "FraudShield velocity counters"
  engine                     = "redis"
  engine_version             = "7.1"
  node_type                  = "cache.t3.micro"
  num_cache_clusters         = 2
  automatic_failover_enabled = true
  multi_az_enabled           = true

  subnet_group_name  = aws_elasticache_subnet_group.main.name
  security_group_ids = [aws_security_group.database.id]
  port               = 6379

  at_rest_encryption_enabled = true
  kms_key_id                 = aws_kms_key.main.arn
  transit_encryption_enabled = true

  tags = { Name = "${var.project_name}-redis" }
}
