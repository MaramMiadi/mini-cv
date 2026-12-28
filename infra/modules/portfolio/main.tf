variable "environment" {
  type = string
}
locals {
  name = "portfolio-${var.environment}"
}
resource "aws_s3_bucket" "app" {
  bucket = local.name
}
resource "aws_s3_bucket_public_access_block" "app" {
  bucket                  = aws_s3_bucket.app.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_sqs_queue" "app" {
  name                    = local.name
  sqs_managed_sse_enabled = true
}
resource "aws_kms_key" "table" {
  description             = "Floci only - ${local.name}"
  deletion_window_in_days = 7
  enable_key_rotation     = true
}
resource "aws_dynamodb_table" "app" {
  name         = local.name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"
  attribute {
    name = "id"
    type = "S"
  }
  point_in_time_recovery {
    enabled = true
  }
  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.table.arn
  }
}
output "bucket" {
  value = aws_s3_bucket.app.id
}
