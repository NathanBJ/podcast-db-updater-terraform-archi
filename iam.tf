# =============================================================================
# IAM.TF - Identity and Access Management
# =============================================================================
# IAM controls WHO can do WHAT on which AWS resources.
#
# For ECS, we need several roles:
#
# 1. EXECUTION ROLE: Used by the ECS agent (not your code)
#    - Pull images from ECR
#    - Write logs to CloudWatch
#    - Retrieve secrets from Secrets Manager
#
# 2. TASK ROLE: Used by YOUR APPLICATION code
#    - Access EFS
#    - Call other AWS services (S3, DynamoDB, etc.)
#
# 3. SCHEDULER ROLE: Used by EventBridge to start tasks
#    - Run ECS tasks
#    - Pass roles to ECS
#
# PRINCIPLE OF LEAST PRIVILEGE:
# Each role should have ONLY the permissions it needs, nothing more.
# =============================================================================

# =============================================================================
# ECS EXECUTION ROLE
# =============================================================================
# This role is assumed by the ECS agent (not your container code).
# It's used during task startup to pull images and set up logging.

resource "aws_iam_role" "ecs_execution" {
  name = "${var.project_name}-${var.environment}-ecs-execution-role"

  # Who can assume this role?
  assume_role_policy = data.aws_iam_policy_document.ecs_assume_role.json
  # This allows the ecs-tasks.amazonaws.com service to assume the role

  # Optional: Limit how long role sessions last
  max_session_duration = 3600 # 1 hour (minimum)

  tags = {
    Name = "${var.project_name}-${var.environment}-ecs-execution-role"
  }
}

# Custom policy with specific permissions
resource "aws_iam_role_policy" "ecs_execution" {
  name   = "${var.project_name}-${var.environment}-ecs-execution-policy"
  role   = aws_iam_role.ecs_execution.id
  policy = data.aws_iam_policy_document.ecs_execution_policy.json
}

# Optionally attach AWS managed policy for common ECS permissions
# This is broader than the custom policy above, use one or the other
# resource "aws_iam_role_policy_attachment" "ecs_execution_managed" {
#   role       = aws_iam_role.ecs_execution.name
#   policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
# }

# =============================================================================
# ECS TASK ROLE
# =============================================================================
# This role is assumed by YOUR APPLICATION running in the container.
# Add permissions here for any AWS services your app needs to access.

resource "aws_iam_role" "ecs_task" {
  name = "${var.project_name}-${var.environment}-ecs-task-role"

  assume_role_policy = data.aws_iam_policy_document.ecs_assume_role.json

  tags = {
    Name = "${var.project_name}-${var.environment}-ecs-task-role"
  }
}

# EFS access permissions
resource "aws_iam_role_policy" "ecs_task_efs" {
  name   = "${var.project_name}-${var.environment}-ecs-task-efs-policy"
  role   = aws_iam_role.ecs_task.id
  policy = data.aws_iam_policy_document.ecs_task_policy.json
}

# SSM permissions for ECS Exec (debugging)
resource "aws_iam_role_policy" "ecs_task_ssm" {
  name = "${var.project_name}-${var.environment}-ecs-task-ssm-policy"
  role = aws_iam_role.ecs_task.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel"
        ]
        Resource = "*"
      }
    ]
  })
}


# =============================================================================
# ADDITIONAL TASK PERMISSIONS (Examples)
# =============================================================================
# Uncomment and modify these based on what your application needs.

# Example: S3 bucket access
# resource "aws_iam_role_policy" "ecs_task_s3" {
#   name = "${var.project_name}-${var.environment}-ecs-task-s3-policy"
#   role = aws_iam_role.ecs_task.id
#   
#   policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [
#       {
#         Effect = "Allow"
#         Action = [
#           "s3:GetObject",
#           "s3:PutObject",
#           "s3:ListBucket"
#         ]
#         Resource = [
#           "arn:aws:s3:::my-bucket",
#           "arn:aws:s3:::my-bucket/*"
#         ]
#       }
#     ]
#   })
# }

# Example: Secrets Manager access (for database passwords, API keys)
# resource "aws_iam_role_policy" "ecs_task_secrets" {
#   name = "${var.project_name}-${var.environment}-ecs-task-secrets-policy"
#   role = aws_iam_role.ecs_task.id
#   
#   policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [
#       {
#         Effect = "Allow"
#         Action = ["secretsmanager:GetSecretValue"]
#         Resource = [
#           "arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.project_name}/*"
#         ]
#       }
#     ]
#   })
# }

# Example: SQS queue access
# resource "aws_iam_role_policy" "ecs_task_sqs" {
#   name = "${var.project_name}-${var.environment}-ecs-task-sqs-policy"
#   role = aws_iam_role.ecs_task.id
#   
#   policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [
#       {
#         Effect = "Allow"
#         Action = [
#           "sqs:ReceiveMessage",
#           "sqs:DeleteMessage",
#           "sqs:GetQueueAttributes"
#         ]
#         Resource = aws_sqs_queue.main.arn
#       }
#     ]
#   })
# }

# =============================================================================
# EVENTBRIDGE SCHEDULER ROLE
# =============================================================================
# This role allows EventBridge Scheduler to start ECS tasks on schedule.

resource "aws_iam_role" "scheduler" {
  name = "${var.project_name}-${var.environment}-scheduler-role"

  assume_role_policy = data.aws_iam_policy_document.scheduler_assume_role.json

  tags = {
    Name = "${var.project_name}-${var.environment}-scheduler-role"
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "${var.project_name}-${var.environment}-scheduler-policy"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler_policy.json
}

# =============================================================================
# IAM BEST PRACTICES SUMMARY
# =============================================================================
#
# 1. SEPARATE ROLES: Execution role vs Task role vs Scheduler role
#    - Don't combine them, each has different trust relationships
#
# 2. LEAST PRIVILEGE: Only grant permissions actually needed
#    - Start minimal, add permissions as needed
#    - Use resource-level restrictions (ARNs, not *)
#
# 3. USE CONDITIONS: Add extra restrictions where possible
#    - Restrict to specific EFS access points
#    - Restrict to specific clusters
#    - Restrict by source IP, time, MFA, etc.
#
# 4. AVOID MANAGED POLICIES: When possible, use custom policies
#    - Managed policies are often broader than needed
#    - Custom policies are self-documenting
#
# 5. AUDIT REGULARLY: Review who has what access
#    - Use AWS IAM Access Analyzer
#    - Review CloudTrail logs
# =============================================================================
