# =============================================================================
# PROVIDERS.TF - Provider and Backend Configuration
# =============================================================================
# This file configures:
# 1. Required Terraform version and providers
# 2. AWS provider settings
# 3. (Optional) Remote state backend
#
# WHY SEPARATE FILE?
# Keeping provider config separate makes it easy to:
# - Change regions or AWS accounts
# - Switch between local and remote state
# - Share the same provider config across environments
# =============================================================================

terraform {
  # Minimum Terraform version required
  # We use 1.5+ for native import blocks and modern features
  required_version = ">= 1.5.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
      # ~> 5.0 means >= 5.0.0 and < 6.0.0
      # This allows minor updates but prevents breaking changes
    }
  }

  # =============================================================================
  # REMOTE STATE BACKEND (Recommended for production)
  # =============================================================================
  # Uncomment this block to store state in S3 instead of locally.
  # Benefits:
  # - State is backed up and versioned
  # - Multiple team members can collaborate
  # - State locking prevents concurrent modifications
  #
  # SETUP REQUIRED FIRST:
  # 1. Create S3 bucket: aws s3 mb s3://your-terraform-state-bucket
  # 2. Create DynamoDB table for locking:
  #    aws dynamodb create-table \
  #      --table-name terraform-locks \
  #      --attribute-definitions AttributeName=LockID,AttributeType=S \
  #      --key-schema AttributeName=LockID,KeyType=HASH \
  #      --billing-mode PAY_PER_REQUEST
  # =============================================================================
  
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "ecs-efs-project/terraform.tfstate"
  #   region         = "eu-west-1"
  #   encrypt        = true
  #   dynamodb_table = "terraform-locks"
  # }
}

# =============================================================================
# AWS PROVIDER
# =============================================================================
# The AWS provider is how Terraform communicates with AWS APIs.
#
# AUTHENTICATION OPTIONS (in order of precedence):
# 1. Static credentials (NOT recommended - don't put secrets in code)
# 2. Environment variables: AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY
# 3. Shared credentials file (~/.aws/credentials)
# 4. IAM role (when running on EC2/ECS/Lambda)
# 5. AWS SSO / Identity Center
#
# RECOMMENDATION: Use AWS CLI profiles or IAM roles, never hardcode credentials
# =============================================================================

provider "aws" {
  region = var.aws_region

  # Uncomment to use a specific AWS CLI profile
  # profile = "your-profile-name"

  # Default tags applied to ALL resources created by this provider
  # This ensures consistent tagging without repeating in every resource
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
      # This tag helps identify resources created by Terraform vs manually
    }
  }
}
