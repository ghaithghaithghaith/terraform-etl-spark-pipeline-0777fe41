output "s3_bucket_name" {
  value = aws_s3_bucket.data_pipeline.bucket
}

output "s3_bucket_arn" {
  value = aws_s3_bucket.data_pipeline.arn
}

output "glue_script_s3_uri" {
  value = "s3://${aws_s3_bucket.data_pipeline.bucket}/scripts/glue_script.py"
}

output "glue_job_name" {
  value = aws_glue_job.api_to_s3_etl.id
}

output "glue_job_arn" {
  value = aws_glue_job.api_to_s3_etl.arn
}

output "glue_job_role_arn" {
  value = aws_iam_role.glue_job.arn
}

output "random_suffix" {
  value = random_string.suffix.result
}
