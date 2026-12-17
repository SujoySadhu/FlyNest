# PROD stack: the network now; ECR, buckets and the server are added in T2.1.2 and T2.1.3.

terraform {
  required_version = ">= 1.11"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    # Zips the heartbeat Lambda's code (heartbeat.tf, T3.2.3).
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }

  # State lives in the bootstrap bucket, with S3-native locking.
  backend "s3" {
    bucket       = "trainee-30259-flynest-s3-iac-state"
    key          = "prod/terraform.tfstate"
    region       = "us-east-1"
    profile      = "flynest"
    encrypt      = true
    use_lockfile = true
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

# Every resource name starts with this prefix (AWS Guideline, section 3).
locals {
  prefix = "trainee-30259-flynest"
}
