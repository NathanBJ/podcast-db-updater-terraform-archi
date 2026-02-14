# =============================================================================
# ECR.TF - Elastic Container Registry
# =============================================================================
# ECR is AWS's managed Docker registry. It stores your container images.
#
# WHY ECR?
# - Integrated with ECS (no separate authentication needed)
# - Images stay in your AWS account (security/compliance)
# - Supports image scanning for vulnerabilities
# - Pay only for storage used
# =============================================================================

resource "aws_ecr_repository" "app" {
  name = "${var.project_name}-${var.environment}"
  # Example: "my-ecs-app-dev"

  # -----------------------------------------------------------------------------
  # IMAGE TAG MUTABILITY
  # -----------------------------------------------------------------------------
  # MUTABLE (default): Same tag can point to different images over time
  #   - "latest" can be overwritten with each push
  #   - Convenient for development
  #   - Risk: You might not know exactly which image is running
  #
  # IMMUTABLE: Once a tag is used, it cannot be reused
  #   - Forces unique tags (git SHA, version numbers)
  #   - Better for production (reproducible deployments)
  #   - Recommended for compliance/audit requirements
  # -----------------------------------------------------------------------------
  image_tag_mutability = "MUTABLE"
  # Change to "IMMUTABLE" for production

  # -----------------------------------------------------------------------------
  # IMAGE SCANNING
  # -----------------------------------------------------------------------------
  # Automatically scan images for security vulnerabilities when pushed.
  # Findings are visible in the AWS Console and can trigger alerts.
  # Uses the Clair open-source scanner under the hood.
  # -----------------------------------------------------------------------------
  image_scanning_configuration {
    scan_on_push = true
  }

  # -----------------------------------------------------------------------------
  # ENCRYPTION
  # -----------------------------------------------------------------------------
  # Images are encrypted at rest. Options:
  # - AES256: AWS-managed keys (default, no extra cost)
  # - KMS: Your own KMS key (more control, additional cost)
  # -----------------------------------------------------------------------------
  encryption_configuration {
    encryption_type = "AES256"
    # For KMS:
    # encryption_type = "KMS"
    # kms_key        = aws_kms_key.ecr.arn
  }

  # Force delete even if images exist (be careful in production!)
  # Without this, terraform destroy fails if the repo contains images
  force_delete = var.environment != "prod"

  tags = {
    Name = "${var.project_name}-${var.environment}"
  }
}

# =============================================================================
# LIFECYCLE POLICY
# =============================================================================
# Automatically clean up old images to save storage costs.
# Without this, your repository will grow indefinitely.
#
# This policy:
# 1. Keeps the last 10 images tagged with "latest"
# 2. Keeps the last 30 images with version tags (v1.0.0, etc.)
# 3. Deletes untagged images older than 7 days
# =============================================================================

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        # Rule 1: Keep last 10 "latest" tagged images
        rulePriority = 1
        description  = "Keep last 10 latest images"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["latest"]
          countType     = "imageCountMoreThan"
          countNumber   = 10
        }
        action = {
          type = "expire"
        }
      },
      {
        # Rule 2: Keep last 30 version-tagged images
        rulePriority = 2
        description  = "Keep last 30 version images"
        selection = {
          tagStatus     = "tagged"
          tagPrefixList = ["v"]
          countType     = "imageCountMoreThan"
          countNumber   = 30
        }
        action = {
          type = "expire"
        }
      },
      {
        # Rule 3: Delete untagged images after 7 days
        # Untagged images are usually intermediate build layers
        rulePriority = 3
        description  = "Delete untagged images older than 7 days"
        selection = {
          tagStatus   = "untagged"
          countType   = "sinceImagePushed"
          countUnit   = "days"
          countNumber = 7
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}

# =============================================================================
# REPOSITORY POLICY (Optional)
# =============================================================================
# Control who can push/pull images. Uncomment if you need:
# - Cross-account access
# - CI/CD pipeline access
# - Specific IAM restrictions
# =============================================================================

# resource "aws_ecr_repository_policy" "app" {
#   repository = aws_ecr_repository.app.name
#   policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [
#       {
#         Sid    = "AllowPush"
#         Effect = "Allow"
#         Principal = {
#           AWS = "arn:aws:iam::123456789012:role/ci-cd-role"
#         }
#         Action = [
#           "ecr:GetDownloadUrlForLayer",
#           "ecr:BatchGetImage",
#           "ecr:BatchCheckLayerAvailability",
#           "ecr:PutImage",
#           "ecr:InitiateLayerUpload",
#           "ecr:UploadLayerPart",
#           "ecr:CompleteLayerUpload"
#         ]
#       }
#     ]
#   })
# }
