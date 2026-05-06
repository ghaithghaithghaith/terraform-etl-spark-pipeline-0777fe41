
# ─────────────────────────────────────────────────────────────────────────────
# Remote backend — state stored in S3, locking via DynamoDB
# (Provisioned by the bootstrap/ folder)
# ─────────────────────────────────────────────────────────────────────────────
terraform {
  backend "s3" {
    bucket         = "tfstate-etl-spark-pipeline-ptxfb0cd"
    key            = "infra/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tflock-etl-spark-pipeline-ptxfb0cd"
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
  }
}

provider "aws" {
  region = var.aws_region
}

resource "random_string" "suffix" {
  length  = 17
  special = false
  upper   = false
}

resource "aws_s3_bucket" "data_pipeline" {
  bucket        = "data-pipeline-${random_string.suffix.result}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "data_pipeline" {
  bucket = aws_s3_bucket.data_pipeline.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "data_pipeline" {
  bucket = aws_s3_bucket.data_pipeline.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_object" "glue_script_placeholder" {
  bucket       = aws_s3_bucket.data_pipeline.id
  key          = "scripts/glue_script_placeholder.py"
  content      = <<-EOT
print("Hello from TEST script")
EOT
  content_type = "text/x-python"
}

resource "aws_s3_object" "temp_prefix_marker" {
  bucket       = aws_s3_bucket.data_pipeline.id
  key          = "temp/.keep"
  content      = ""
  content_type = "text/plain"
}

resource "aws_s3_object" "output_prefix_marker" {
  bucket       = aws_s3_bucket.data_pipeline.id
  key          = "output/.keep"
  content      = ""
  content_type = "text/plain"
}

resource "aws_iam_role" "glue_job_role" {
  name = "api-to-s3-etl-role-${random_string.suffix.result}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "GlueAssumeRole"
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "glue.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "glue_service_role" {
  role       = aws_iam_role.glue_job_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSGlueServiceRole"
}

resource "aws_iam_role_policy" "glue_s3_access" {
  name = "api-to-s3-etl-s3-access-${random_string.suffix.result}"
  role = aws_iam_role.glue_job_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowBucketList"
        Effect = "Allow"
        Action = [
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.data_pipeline.arn
        ]
      },
      {
        Sid    = "AllowObjectReadWrite"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject"
        ]
        Resource = [
          "${aws_s3_bucket.data_pipeline.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_glue_job" "api_to_s3_etl" {
  name              = "api-to-s3-etl-${random_string.suffix.result}"
  role_arn          = aws_iam_role.glue_job_role.arn
  glue_version      = "5.0"
  number_of_workers = 2
  worker_type       = "G.1X"
  timeout           = 60
  max_retries       = 0
  execution_class   = "STANDARD"

  command {
    name            = "glueetl"
    python_version  = "3"
    script_location = "s3://${aws_s3_bucket.data_pipeline.bucket}/scripts/glue_script_placeholder.py"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--TempDir"                          = "s3://${aws_s3_bucket.data_pipeline.bucket}/temp/"
    "--enable-continuous-cloudwatch-log" = "true"
    "--enable-continuous-log-filter"     = "true"
    "--enable-metrics"                   = ""
    "--enable-auto-scaling"              = "true"
    "--output_path"                      = "s3://${aws_s3_bucket.data_pipeline.bucket}/output/"
  }

  depends_on = [
    aws_s3_object.glue_script_placeholder,
    aws_s3_bucket_versioning.data_pipeline,
    aws_s3_bucket_server_side_encryption_configuration.data_pipeline,
    aws_iam_role_policy_attachment.glue_service_role,
    aws_iam_role_policy.glue_s3_access
  ]
}
