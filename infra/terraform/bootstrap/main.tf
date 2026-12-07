# Bootstrap: the S3 bucket that stores the Terraform state of every other stack.
# This stack keeps its own small state locally (never committed), so that
# scripts/destroy-all.sh can delete this bucket last without deleting its own state.

terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# The required tags are set once here, so every resource gets them.
provider "aws" {
  region  = "us-east-1"
  profile = "flynest"

  default_tags {
    tags = {
      Owner       = "trainee-30259"
      Project     = "flynest"
      Environment = "prod"
      CostCenter  = "bjit-academy-ysd6-devops-cloud-final-project"
    }
  }
}

locals {
  bucket_name = "trainee-30259-flynest-s3-iac-state"
}

resource "aws_s3_bucket" "state" {
  bucket        = local.bucket_name
  force_destroy = true   # teardown removes every state file and version, so it never gets stuck
  tags          = { Name = local.bucket_name }
}

# Every change to a state file keeps the previous version, so a bad write can be undone.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration {
    status = "Enabled"
  }
}

# State files can hold sensitive values, so they are encrypted at rest.
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Nobody on the internet can read the state.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Old state versions are removed after 30 days, so storage stays near zero.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
  }
}

output "state_bucket" {
  value = aws_s3_bucket.state.bucket
}
