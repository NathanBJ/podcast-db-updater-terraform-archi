# =============================================================================
# DATA.TF - Data Sources
# =============================================================================
# Data sources allow Terraform to READ information about existing resources
# without managing them. This is different from resources which CREATE things.
#
# WHY USE DATA SOURCES?
# - Reference existing infrastructure (VPCs, subnets, accounts)
# - Get dynamic values (current AWS account ID, region)
# - Look up AMI IDs, availability zones, etc.
# - Avoid hardcoding values that might change
# =============================================================================

# -----------------------------------------------------------------------------
# AWS ACCOUNT AND REGION INFO
# -----------------------------------------------------------------------------
# These data sources give us information about the current AWS context.
# Useful for constructing ARNs and for multi-account setups.

data "aws_caller_identity" "current" {}
# Returns:
# - account_id: The AWS account ID (e.g., "123456789012")
# - arn: The ARN of the caller (the IAM user/role running Terraform)
# - user_id: The unique identifier of the caller

data "aws_region" "current" {}
# Returns:
# - name: The current region name (e.g., "eu-west-1")
# - description: Human-readable name (e.g., "Europe (Ireland)")

# -----------------------------------------------------------------------------
# VPC AND NETWORKING
# -----------------------------------------------------------------------------
# We reference your existing VPC rather than creating a new one.
# This is a common pattern - VPCs are often shared across many projects.

data "aws_vpc" "selected" {
  id = var.vpc_id
}
# Returns detailed info about the VPC including:
# - cidr_block: The IP range of the VPC
# - enable_dns_hostnames: Whether DNS hostnames are enabled
# - tags: All tags on the VPC

data "aws_subnets" "selected" {
  filter {
    name   = "vpc-id"
    values = [var.vpc_id]
  }

  filter {
    name   = "subnet-id"
    values = var.subnet_ids
  }
}
# This validates that the provided subnet IDs actually exist in the VPC

# Get detailed info about each subnet (for availability zone info)
data "aws_subnet" "selected" {
  for_each = toset(var.subnet_ids)
  id       = each.value
}
# Returns for each subnet:
# - availability_zone: The AZ (e.g., "eu-west-1a")
# - cidr_block: The subnet's IP range
# - map_public_ip_on_launch: Whether instances get public IPs by default

# -----------------------------------------------------------------------------
# AVAILABILITY ZONES
# -----------------------------------------------------------------------------
# Get all available AZs in the region. Useful for multi-AZ deployments.

data "aws_availability_zones" "available" {
  state = "available"

  # Exclude Local Zones and Wavelength Zones
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}
# Returns:
# - names: List of AZ names (e.g., ["eu-west-1a", "eu-west-1b", "eu-west-1c"])
# - zone_ids: List of AZ IDs (more stable than names across accounts)

# -----------------------------------------------------------------------------
# IAM POLICY DOCUMENTS
# -----------------------------------------------------------------------------
# We define IAM policies as data sources using the aws_iam_policy_document.
# This is better than writing raw JSON because:
# - Terraform validates the syntax
# - You can use references to other resources
# - It's easier to read and maintain
# - You get helpful error messages

# Policy that allows ECS tasks to assume a role
data "aws_iam_policy_document" "ecs_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# Policy that allows EventBridge Scheduler to assume a role
data "aws_iam_policy_document" "scheduler_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
  }
}

# Policy for ECS task execution role (pulling images, writing logs)
data "aws_iam_policy_document" "ecs_execution_policy" {
  # Allow pulling images from ECR
  statement {
    effect = "Allow"
    actions = [
      "ecr:GetAuthorizationToken",
    ]
    resources = ["*"]
    # GetAuthorizationToken doesn't support resource-level permissions
  }

  statement {
    effect = "Allow"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
    ]
    resources = [aws_ecr_repository.app.arn]
  }

  # Allow writing logs to CloudWatch
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
    ]
    resources = ["${aws_cloudwatch_log_group.ecs.arn}:*"]
  }
}

# Policy for ECS task role (what the application can do)
data "aws_iam_policy_document" "ecs_task_policy" {
  # Allow mounting and accessing EFS through access point
  # Note: IAM auth is disabled in the mount config, so these permissions are minimal
  # Access is primarily controlled by security groups and POSIX user enforcement
  statement {
    effect = "Allow"
    actions = [
      "elasticfilesystem:ClientMount",
      "elasticfilesystem:ClientWrite",
    ]
    resources = [aws_efs_file_system.main.arn]

    # Only allow access through the specific access point
    condition {
      test     = "StringEquals"
      variable = "elasticfilesystem:AccessPointArn"
      values   = [aws_efs_access_point.app.arn]
    }
  }

  # Add additional permissions your application needs here
  # Example: S3 access, SQS, DynamoDB, etc.
}

# Policy for EventBridge Scheduler to run ECS tasks
data "aws_iam_policy_document" "scheduler_policy" {
  # Allow running ECS tasks
  statement {
    effect    = "Allow"
    actions   = ["ecs:RunTask"]
    resources = ["${replace(aws_ecs_task_definition.app.arn, "/:\\d+$/", "")}:*"]
  }

  # Allow tagging tasks created by the scheduler
  statement {
    effect    = "Allow"
    actions   = ["ecs:TagResource"]
    resources = ["arn:aws:ecs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:task/${aws_ecs_cluster.main.name}/*"]
  }

  # Allow passing the execution and task roles to ECS
  statement {
    effect  = "Allow"
    actions = ["iam:PassRole"]
    resources = [
      aws_iam_role.ecs_execution.arn,
      aws_iam_role.ecs_task.arn,
    ]
    condition {
      test     = "StringLike"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}
