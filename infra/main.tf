
# ─────────────────────────────────────────────────────────────────────────────
# Remote backend — state stored in S3, locking via DynamoDB
# (Provisioned by the bootstrap/ folder)
# ─────────────────────────────────────────────────────────────────────────────
terraform {
  backend "s3" {
    bucket         = "tfstate-etl-pipeline-wqdkhaef"
    key            = "infra/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tflock-etl-pipeline-wqdkhaef"
    encrypt        = true
  }
}

terraform {
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.5"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

data "aws_region" "current" {}
data "aws_caller_identity" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
}

resource "random_string" "suffix" {
  length  = 8
  upper   = false
  special = false
}

locals {
  random_suffix       = random_string.suffix.result
  common_tags         = { ManagedBy = "Terraform" }
  scripts_bucket_name = "data-pipeline-scripts-${local.random_suffix}"
  output_bucket_name  = "etl-output-storage-${local.random_suffix}"
  vpc_cidr            = "10.0.0.0/16"
  public_subnet_cidr  = "10.0.1.0/24"
  private_subnet_cidr = "10.0.2.0/24"
  db_name             = "etlapp"
  db_username         = "etladmin"
  db_password         = "Et1!${local.random_suffix}Pwd"
}

resource "aws_s3_bucket" "scripts" {
  bucket        = local.scripts_bucket_name
  force_destroy = true

  tags = merge(local.common_tags, {
    Name    = local.scripts_bucket_name
    Purpose = "Data Pipeline scripts and temporary artifacts"
  })
}

resource "aws_s3_bucket_versioning" "scripts" {
  bucket = aws_s3_bucket.scripts.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "scripts" {
  bucket = aws_s3_bucket.scripts.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket" "output" {
  bucket        = local.output_bucket_name
  force_destroy = true

  tags = merge(local.common_tags, {
    Name    = local.output_bucket_name
    Purpose = "ETL output and storage"
  })
}

resource "aws_s3_bucket_versioning" "output" {
  bucket = aws_s3_bucket.output.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "output" {
  bucket = aws_s3_bucket.output.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_vpc" "main" {
  cidr_block           = local.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge(local.common_tags, {
    Name = "etl-vpc-${local.random_suffix}"
  })
}

resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id

  tags = merge(local.common_tags, {
    Name = "etl-igw-${local.random_suffix}"
  })
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = local.public_subnet_cidr
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = merge(local.common_tags, {
    Name = "etl-public-subnet-${local.random_suffix}"
  })
}

resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.private_subnet_cidr
  availability_zone = data.aws_availability_zones.available.names[1]

  tags = merge(local.common_tags, {
    Name = "etl-private-subnet-${local.random_suffix}"
  })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }

  tags = merge(local.common_tags, {
    Name = "etl-public-rt-${local.random_suffix}"
  })
}

resource "aws_route_table_association" "public" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "rds" {
  name        = "etl-rds-sg-${local.random_suffix}"
  description = "Allow Glue and internal VPC access to RDS"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "MySQL from VPC"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [local.vpc_cidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.common_tags, {
    Name = "etl-rds-sg-${local.random_suffix}"
  })
}

resource "aws_db_subnet_group" "main" {
  name       = "etl-db-subnet-group-${local.random_suffix}"
  subnet_ids = [aws_subnet.public.id, aws_subnet.private.id]

  tags = merge(local.common_tags, {
    Name = "etl-db-subnet-group-${local.random_suffix}"
  })
}

resource "aws_db_instance" "main" {
  identifier                          = "etl-db-${local.random_suffix}"
  allocated_storage                   = 20
  max_allocated_storage               = 100
  engine                              = "mysql"
  engine_version                      = "8.0"
  instance_class                      = "db.t3.micro"
  db_name                             = local.db_name
  username                            = local.db_username
  password                            = local.db_password
  port                                = 3306
  db_subnet_group_name                = aws_db_subnet_group.main.name
  vpc_security_group_ids              = [aws_security_group.rds.id]
  publicly_accessible                 = false
  multi_az                            = false
  storage_encrypted                   = true
  auto_minor_version_upgrade          = true
  backup_retention_period             = 0
  deletion_protection                 = false
  skip_final_snapshot                 = true
  apply_immediately                   = true
  iam_database_authentication_enabled = false

  tags = merge(local.common_tags, {
    Name = "etl-db-${local.random_suffix}"
  })
}

resource "aws_iam_role" "glue" {
  name = "etl-glue-role-${local.random_suffix}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "glue.amazonaws.com"
        }
      }
    ]
  })

  tags = merge(local.common_tags, {
    Name = "etl-glue-role-${local.random_suffix}"
  })
}

resource "aws_iam_role_policy_attachment" "glue_service" {
  role       = aws_iam_role.glue.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGlueServiceRole"
}

resource "aws_iam_role_policy_attachment" "glue_admin" {
  role       = aws_iam_role.glue.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_iam_role_policy" "glue_inline" {
  name = "etl-glue-inline-${local.random_suffix}"
  role = aws_iam_role.glue.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "S3Access"
        Effect = "Allow"
        Action = ["s3:*"]
        Resource = [
          aws_s3_bucket.scripts.arn,
          "${aws_s3_bucket.scripts.arn}/*",
          aws_s3_bucket.output.arn,
          "${aws_s3_bucket.output.arn}/*"
        ]
      },
      {
        Sid    = "VpcAccess"
        Effect = "Allow"
        Action = [
          "ec2:*",
          "rds:*",
          "logs:*",
          "cloudwatch:*",
          "secretsmanager:*",
          "kms:*"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_security_group" "glue" {
  name        = "etl-glue-sg-${local.random_suffix}"
  description = "Security group for Glue job"
  vpc_id      = aws_vpc.main.id

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [local.vpc_cidr]
  }

  tags = merge(local.common_tags, {
    Name = "etl-glue-sg-${local.random_suffix}"
  })
}

resource "aws_security_group_rule" "rds_from_glue" {
  type                     = "ingress"
  from_port                = 3306
  to_port                  = 3306
  protocol                 = "tcp"
  security_group_id        = aws_security_group.rds.id
  source_security_group_id = aws_security_group.glue.id
  description              = "Allow Glue to connect to RDS"
}

resource "local_file" "glue_test_script" {
  filename = "${path.module}/glue_test_script.py"
  content  = <<EOF
print("Hello from TEST script")
EOF
}

data "archive_file" "glue_test_script_zip" {
  type        = "zip"
  source_file = local_file.glue_test_script.filename
  output_path = "${path.module}/glue_test_script.zip"
}

resource "aws_s3_object" "glue_test_script" {
  bucket       = aws_s3_bucket.scripts.id
  key          = "glue/test/glue_test_script.zip"
  source       = data.archive_file.glue_test_script_zip.output_path
  content_type = "application/zip"
  etag         = data.archive_file.glue_test_script_zip.output_md5
}

resource "aws_glue_connection" "main" {
  name = "etl-glue-connection-${local.random_suffix}"

  connection_properties = {
    JDBC_CONNECTION_URL = "jdbc:mysql://${aws_db_instance.main.address}:${aws_db_instance.main.port}/${aws_db_instance.main.db_name}"
    USERNAME            = aws_db_instance.main.username
    PASSWORD            = local.db_password
  }

  physical_connection_requirements {
    subnet_id              = aws_subnet.private.id
    security_group_id_list = [aws_security_group.glue.id]
    availability_zone      = aws_subnet.private.availability_zone
  }

  depends_on = [
    aws_security_group_rule.rds_from_glue
  ]
}

resource "aws_glue_job" "etl" {
  name              = "etl-job-${local.random_suffix}"
  description       = "Glue job that reads from S3, connects privately to RDS, and writes to S3"
  role_arn          = aws_iam_role.glue.arn
  glue_version      = "5.0"
  max_retries       = 0
  timeout           = 2880
  number_of_workers = 2
  worker_type       = "G.1X"
  connections       = [aws_glue_connection.main.name]
  execution_class   = "STANDARD"

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.scripts.bucket}/${aws_s3_object.glue_test_script.key}"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--enable-metrics"                   = ""
    "--enable-continuous-cloudwatch-log" = "true"
    "--enable-continuous-log-filter"     = "true"
    "--enable-auto-scaling"              = "true"
    "--TempDir"                          = "s3://${aws_s3_bucket.scripts.bucket}/tmp/"
    "--source_s3_bucket"                 = aws_s3_bucket.output.bucket
    "--target_s3_bucket"                 = aws_s3_bucket.output.bucket
    "--db_host"                          = aws_db_instance.main.address
    "--db_port"                          = tostring(aws_db_instance.main.port)
    "--db_name"                          = aws_db_instance.main.db_name
    "--db_user"                          = aws_db_instance.main.username
  }

  execution_property {
    max_concurrent_runs = 1
  }

  tags = merge(local.common_tags, {
    Name = "etl-job-${local.random_suffix}"
  })
}
