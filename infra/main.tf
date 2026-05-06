
# ─────────────────────────────────────────────────────────────────────────────
# Remote backend — state stored in S3, locking via DynamoDB
# (Provisioned by the bootstrap/ folder)
# ─────────────────────────────────────────────────────────────────────────────
terraform {
  backend "s3" {
    bucket         = "tfstate-etl-spark-pipeline-09sacku6"
    key            = "infra/terraform.tfstate"
    region         = "us-east-1"
    dynamodb_table = "tflock-etl-spark-pipeline-09sacku6"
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

resource "local_file" "glue_test_script" {
  filename = "${path.module}/glue_test_script.py"
  content  = <<-EOF
import sys
from pyspark.context import SparkContext
from awsglue.context import GlueContext
from awsglue.job import Job
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(sys.argv, ["JOB_NAME"])
sc = SparkContext()
glueContext = GlueContext(sc)
job = Job(glueContext)
job.init(args["JOB_NAME"], args)

print("Hello from TEST script")

job.commit()
EOF
}

resource "aws_s3_object" "glue_test_script" {
  bucket       = aws_s3_bucket.data_pipeline.id
  key          = "scripts/glue_test_script.py"
  source       = local_file.glue_test_script.filename
  content_type = "text/x-python"
}

resource "aws_iam_role" "glue_job_role" {
  name = "api-to-s3-etl-${random_string.suffix.result}-role"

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
  name = "api-to-s3-etl-${random_string.suffix.result}-s3-access"
  role = aws_iam_role.glue_job_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowBucketReadWrite"
        Effect = "Allow"
        Action = [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket"
        ]
        Resource = [
          aws_s3_bucket.data_pipeline.arn,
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
  worker_type       = "G.1X"
  number_of_workers = 2
  timeout           = 60
  max_retries       = 0
  execution_class   = "STANDARD"

  command {
    name            = "glueetl"
    script_location = "s3://${aws_s3_bucket.data_pipeline.bucket}/scripts/${aws_s3_object.glue_test_script.key}"
    python_version  = "3"
  }

  default_arguments = {
    "--job-language"                     = "python"
    "--TempDir"                          = "s3://${aws_s3_bucket.data_pipeline.bucket}/temp/"
    "--enable-continuous-cloudwatch-log" = "true"
    "--enable-continuous-log-filter"     = "true"
    "--enable-metrics"                   = ""
    "--enable-auto-scaling"              = "true"
    "--output_path"                      = "s3://${aws_s3_bucket.data_pipeline.bucket}/output/"
    "--api_endpoint"                     = var.api_endpoint
  }

  execution_property {
    max_concurrent_runs = 1
  }

  depends_on = [
    aws_s3_bucket.data_pipeline,
    aws_s3_object.glue_test_script,
    aws_iam_role_policy_attachment.glue_service_role,
    aws_iam_role_policy.glue_s3_access
  ]
}
