# Q130: static scan fixture only. This directory is never initialized or applied.
resource "aws_s3_bucket_public_access_block" "unsafe" {
  bucket                  = "never-deploy"
  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}
