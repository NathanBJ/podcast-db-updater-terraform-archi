# =============================================================================
# EVENTBRIDGE.TF - Scheduled Task Execution
# =============================================================================
# EventBridge Scheduler runs your ECS task on a schedule.
#
# WHY EVENTBRIDGE SCHEDULER (vs CloudWatch Events)?
# - More flexible time windows
# - Built-in retry policies
# - Better timezone support
# - Higher throughput
# - Recommended by AWS for new implementations
#
# ALTERNATIVES:
# - CloudWatch Events: Older, still works, but fewer features
# - Step Functions: For complex workflows with multiple steps
# - Lambda + SDK: For custom scheduling logic
# =============================================================================

# =============================================================================
# SCHEDULER SCHEDULE
# =============================================================================

resource "aws_scheduler_schedule" "ecs_task" {
  name = "${var.project_name}-${var.environment}-weekly-task"

  # Optional: Put schedule in a group for organization
  group_name = "default"

  # ---------------------------------------------------------------------------
  # SCHEDULE EXPRESSION
  # ---------------------------------------------------------------------------
  # AWS supports two formats:
  #
  # CRON: cron(minutes hours day-of-month month day-of-week year)
  # Examples:
  #   cron(0 9 ? * WED *)     - Every Wednesday at 9:00 AM
  #   cron(0 8 1 * ? *)       - First day of every month at 8:00 AM
  #   cron(0 0 ? * MON-FRI *) - Every weekday at midnight
  #   cron(0/15 * * * ? *)    - Every 15 minutes
  #
  # RATE: rate(value unit)
  # Examples:
  #   rate(1 hour)   - Every hour
  #   rate(6 hours)  - Every 6 hours
  #   rate(1 day)    - Every day
  #
  # AWS Cron quirks:
  # - Use ? for day-of-month OR day-of-week (can't use both)
  # - Year is optional but recommended
  # - Minute precision only (no seconds)
  # ---------------------------------------------------------------------------
  schedule_expression = var.schedule_expression

  # Timezone for the schedule (IANA format)
  schedule_expression_timezone = var.schedule_timezone

  # ---------------------------------------------------------------------------
  # FLEXIBLE TIME WINDOW
  # ---------------------------------------------------------------------------
  # Allows AWS to run the task within a window around the scheduled time.
  # Benefits: Better resource utilization, reduced costs in some cases.
  #
  # OFF: Run exactly at scheduled time
  # FLEXIBLE: Run within specified window (1-1440 minutes)
  # ---------------------------------------------------------------------------
  flexible_time_window {
    mode = "OFF"
    # For flexible window:
    # mode = "FLEXIBLE"
    # maximum_window_in_minutes = 15
  }

  # Enable or disable the schedule
  state = var.schedule_enabled ? "ENABLED" : "DISABLED"

  # ---------------------------------------------------------------------------
  # TARGET: ECS RunTask
  # ---------------------------------------------------------------------------
  target {
    # Target ARN is the ECS cluster
    arn = aws_ecs_cluster.main.arn

    # Role that EventBridge assumes to run the task
    role_arn = aws_iam_role.scheduler.arn

    # ECS-specific parameters
    ecs_parameters {
      task_definition_arn = aws_ecs_task_definition.app.arn

      # Number of tasks to run (usually 1 for batch jobs)
      task_count = 1

      # Launch type
      launch_type = "FARGATE"
      # Alternative: Use capacity provider strategy for Fargate Spot
      # capacity_provider_strategy {
      #   capacity_provider = "FARGATE_SPOT"
      #   weight            = 1
      #   base              = 0
      # }

      # Enable ECS Exec for debugging (optional)
      enable_ecs_managed_tags = true
      enable_execute_command  = var.environment != "prod"
      # ECS Exec lets you SSH into running containers

      # Platform version (use LATEST or specific version)
      platform_version = "LATEST"

      # Network configuration (required for awsvpc network mode)
      network_configuration {
        subnets          = var.subnet_ids
        security_groups  = [aws_security_group.ecs.id]
        assign_public_ip = var.assign_public_ip
      }

      # Optionally override container settings at runtime
      # placement_constraints { }
      # placement_strategy { }

      # Tags for the launched task
      tags = {
        ScheduledBy = "eventbridge-scheduler"
        Schedule    = var.schedule_expression
      }
    }

    # -------------------------------------------------------------------------
    # RETRY POLICY
    # -------------------------------------------------------------------------
    # What happens if the task fails to start?
    retry_policy {
      maximum_event_age_in_seconds = 3600 # Give up after 1 hour
      maximum_retry_attempts       = 3    # Try up to 3 times
    }

    # -------------------------------------------------------------------------
    # DEAD LETTER QUEUE (Optional)
    # -------------------------------------------------------------------------
    # Send failed invocations to an SQS queue for analysis
    # Useful for debugging why scheduled tasks aren't running
    #
    # dead_letter_config {
    #   arn = aws_sqs_queue.dlq.arn
    # }
  }

  # Description for documentation
  description = "Runs ${var.project_name} ECS task on schedule: ${var.schedule_expression}"
}

# =============================================================================
# OPTIONAL: DEAD LETTER QUEUE FOR FAILED SCHEDULES
# =============================================================================
# Uncomment to capture failed schedule invocations

# resource "aws_sqs_queue" "scheduler_dlq" {
#   name = "${var.project_name}-${var.environment}-scheduler-dlq"
#   
#   # Keep messages for 14 days
#   message_retention_seconds = 1209600
#   
#   tags = {
#     Name = "${var.project_name}-${var.environment}-scheduler-dlq"
#   }
# }
# 
# # Allow EventBridge to send to the queue
# resource "aws_sqs_queue_policy" "scheduler_dlq" {
#   queue_url = aws_sqs_queue.scheduler_dlq.id
#   
#   policy = jsonencode({
#     Version = "2012-10-17"
#     Statement = [
#       {
#         Effect    = "Allow"
#         Principal = { Service = "scheduler.amazonaws.com" }
#         Action    = "sqs:SendMessage"
#         Resource  = aws_sqs_queue.scheduler_dlq.arn
#       }
#     ]
#   })
# }

# =============================================================================
# ALTERNATIVE: CLOUDWATCH EVENT RULE (Legacy approach)
# =============================================================================
# If you prefer CloudWatch Events (older but still supported):
#
# resource "aws_cloudwatch_event_rule" "ecs_schedule" {
#   name                = "${var.project_name}-${var.environment}-schedule"
#   description         = "Run ECS task on schedule"
#   schedule_expression = "cron(0 9 ? * WED *)"
# }
# 
# resource "aws_cloudwatch_event_target" "ecs_task" {
#   rule      = aws_cloudwatch_event_rule.ecs_schedule.name
#   target_id = "run-ecs-task"
#   arn       = aws_ecs_cluster.main.arn
#   role_arn  = aws_iam_role.events.arn
#   
#   ecs_target {
#     task_count          = 1
#     task_definition_arn = aws_ecs_task_definition.app.arn
#     launch_type         = "FARGATE"
#     
#     network_configuration {
#       subnets          = var.subnet_ids
#       security_groups  = [aws_security_group.ecs.id]
#       assign_public_ip = var.assign_public_ip
#     }
#   }
# }
# =============================================================================
