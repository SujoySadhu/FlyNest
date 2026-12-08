terraform {
  required_version = ">= 1.11" # needed for write-only arguments (value_wo)

  # State is stored in the bootstrap bucket. use_lockfile turns on S3-native locking,
  # so two runs at the same time cannot change the state together.
  backend "s3" {
    bucket       = "trainee-30259-flynest-s3-iac-state"
    key          = "data-raw/terraform.tfstate"
    region       = "us-east-1"
    profile      = "flynest"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# The five required tags are set once here, so every resource gets them.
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
  bucket_name = "trainee-30259-flynest-s3-data-raw"
}

resource "aws_s3_bucket" "data_raw" {
  bucket        = local.bucket_name
  force_destroy = true                         # destroy also removes every file and version, so teardown never gets stuck
  tags          = { Name = local.bucket_name } # the fifth tag differs per resource
}

# Nobody on the internet can read the raw data.
resource "aws_s3_bucket_public_access_block" "data_raw" {
  bucket                  = aws_s3_bucket.data_raw.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Files are encrypted at rest.
resource "aws_s3_bucket_server_side_encryption_configuration" "data_raw" {
  bucket = aws_s3_bucket.data_raw.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# If a file is ever overwritten by mistake, the old version can be recovered.
resource "aws_s3_bucket_versioning" "data_raw" {
  bucket = aws_s3_bucket.data_raw.id
  versioning_configuration {
    status = "Enabled"
  }
}