# Backup bucket for database dumps (T4.1.1). Backups older than 7 days are removed.
# The raw-data bucket lives in the data-raw stack and has no expiry: raw files are kept.

resource "aws_s3_bucket" "backup" {
  bucket        = "${local.prefix}-s3-backup"
  force_destroy = true # teardown removes every backup, so destroy never gets stuck
  tags          = { Name = "${local.prefix}-s3-backup" }
}

resource "aws_s3_bucket_versioning" "backup" {
  bucket = aws_s3_bucket.backup.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "backup" {
  bucket                  = aws_s3_bucket.backup.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "backup" {
  bucket = aws_s3_bucket.backup.id
  rule {
    id     = "expire-after-7-days"
    status = "Enabled"
    filter {}
    expiration {
      days = 7
    }
    noncurrent_version_expiration {
      noncurrent_days = 1
    }
  }
}

# The dumps can be read or written only from inside our VPC, through the S3 endpoint (network.tf).
# So even stolen server credentials are useless from anywhere else. The one exception is the person
# who runs Terraform (my own user), for restore tests and clean-up from the laptop.
resource "aws_s3_bucket_policy" "backup" {
  bucket = aws_s3_bucket.backup.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "OnlyThroughOurS3Endpoint"
      Effect    = "Deny"
      Principal = "*"
      Action    = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"]
      Resource  = [aws_s3_bucket.backup.arn, "${aws_s3_bucket.backup.arn}/*"]
      # Both conditions must be true for the request to be refused.
      Condition = {
        StringNotEquals = { "aws:SourceVpce" = aws_vpc_endpoint.s3.id }
        ArnNotEquals    = { "aws:PrincipalArn" = data.aws_caller_identity.current.arn }
      }
    }]
  })

  depends_on = [aws_s3_bucket_public_access_block.backup]
}
