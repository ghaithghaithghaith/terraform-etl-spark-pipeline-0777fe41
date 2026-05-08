output "random_suffix" {
  value = random_string.suffix.result
}

output "s3_bucket_name" {
  value = aws_s3_bucket.data_pipeline.id
}

output "s3_bucket_arn" {
  value = aws_s3_bucket.data_pipeline.arn
}

output "glue_script_placeholder_s3_key" {
  value = aws_s3_object.glue_script_placeholder.key
}

output "glue_script_placeholder_s3_arn" {
  value = aws_s3_object.glue_script_placeholder.arn
}

output "glue_job_name" {
  value = aws_glue_job.api_to_s3_etl.id
}

output "glue_job_arn" {
  value = aws_glue_job.api_to_s3_etl.arn
}

output "glue_job_role_arn" {
  value = aws_iam_role.glue_job_role.arn
}
