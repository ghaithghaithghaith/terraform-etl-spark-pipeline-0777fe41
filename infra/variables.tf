variable "aws_region" {
  type        = string
  description = "AWS region for deployment."
  default     = "us-east-1"
}

variable "api_endpoint" {
  type        = string
  description = "External API endpoint consumed by the Glue job."
}
