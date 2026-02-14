# =============================================================================
# OUTPUTS.TF - Exported Values
# =============================================================================
# Outputs make important values available after terraform apply.
#
# USE CASES:
# - Display values to the user (ECR URL, cluster name)
# - Pass values to other Terraform configurations (modules, workspaces)
# - Use in scripts and CI/CD pipelines
# - Documentation of deployed infrastructure
#
# Access outputs with: terraform output <name>
# Or programmatically: terraform output -json
# =============================================================================

# -----------------------------------------------------------------------------
# ECR OUTPUTS
# -----------------------------------------------------------------------------

output "ecr_repository_url" {
  description = "URL of the ECR repository. Use this to push Docker images."
  value       = aws_ecr_repository.app.repository_url
  # Example: 123456789012.dkr.ecr.eu-west-1.amazonaws.com/my-app-dev
}

output "ecr_repository_arn" {
  description = "ARN of the ECR repository."
  value       = aws_ecr_repository.app.arn
}

output "docker_push_commands" {
  description = "Commands to build and push a Docker image to ECR."
  value       = <<-EOT
    # Authenticate Docker to ECR
    aws ecr get-login-password --region ${var.aws_region} | docker login --username AWS --password-stdin ${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com

    # Build your image (from directory with Dockerfile)
    docker build -t ${aws_ecr_repository.app.repository_url}:latest .

    # Push to ECR
    docker push ${aws_ecr_repository.app.repository_url}:latest
  EOT
}

# -----------------------------------------------------------------------------
# ECS OUTPUTS
# -----------------------------------------------------------------------------

output "ecs_cluster_name" {
  description = "Name of the ECS cluster."
  value       = aws_ecs_cluster.main.name
}

output "ecs_cluster_arn" {
  description = "ARN of the ECS cluster."
  value       = aws_ecs_cluster.main.arn
}

output "ecs_task_definition_arn" {
  description = "ARN of the ECS task definition (includes revision number)."
  value       = aws_ecs_task_definition.app.arn
}

output "ecs_task_definition_family" {
  description = "Family name of the task definition (without revision)."
  value       = aws_ecs_task_definition.app.family
}

output "run_task_command" {
  description = "AWS CLI command to manually run the ECS task."
  value       = <<-EOT
    aws ecs run-task \
      --cluster ${aws_ecs_cluster.main.name} \
      --task-definition ${aws_ecs_task_definition.app.family} \
      --launch-type FARGATE \
      --network-configuration "awsvpcConfiguration={subnets=[${join(",", var.subnet_ids)}],securityGroups=[${aws_security_group.ecs.id}],assignPublicIp=${var.assign_public_ip ? "ENABLED" : "DISABLED"}}"
  EOT
}

# -----------------------------------------------------------------------------
# EFS OUTPUTS
# -----------------------------------------------------------------------------

output "efs_file_system_id" {
  description = "ID of the EFS file system."
  value       = aws_efs_file_system.main.id
}

output "efs_file_system_arn" {
  description = "ARN of the EFS file system."
  value       = aws_efs_file_system.main.arn
}

output "efs_access_point_id" {
  description = "ID of the EFS access point."
  value       = aws_efs_access_point.app.id
}

output "efs_mount_targets" {
  description = "EFS mount target IDs by subnet."
  value = {
    for subnet_id, mt in aws_efs_mount_target.main :
    subnet_id => {
      id         = mt.id
      ip_address = mt.ip_address
      dns_name   = mt.dns_name
    }
  }
}

# -----------------------------------------------------------------------------
# EVENTBRIDGE SCHEDULER OUTPUTS
# -----------------------------------------------------------------------------

output "scheduler_name" {
  description = "Name of the EventBridge schedule."
  value       = aws_scheduler_schedule.ecs_task.name
}

output "scheduler_arn" {
  description = "ARN of the EventBridge schedule."
  value       = aws_scheduler_schedule.ecs_task.arn
}

output "schedule_expression" {
  description = "The schedule expression (cron or rate)."
  value       = var.schedule_expression
}

output "schedule_timezone" {
  description = "Timezone used for the schedule."
  value       = var.schedule_timezone
}

# -----------------------------------------------------------------------------
# SECURITY GROUP OUTPUTS
# -----------------------------------------------------------------------------

output "ecs_security_group_id" {
  description = "ID of the security group attached to ECS tasks."
  value       = aws_security_group.ecs.id
}

output "efs_security_group_id" {
  description = "ID of the security group attached to EFS mount targets."
  value       = aws_security_group.efs.id
}

# -----------------------------------------------------------------------------
# IAM OUTPUTS
# -----------------------------------------------------------------------------

output "ecs_execution_role_arn" {
  description = "ARN of the ECS execution role."
  value       = aws_iam_role.ecs_execution.arn
}

output "ecs_task_role_arn" {
  description = "ARN of the ECS task role."
  value       = aws_iam_role.ecs_task.arn
}

output "scheduler_role_arn" {
  description = "ARN of the EventBridge Scheduler role."
  value       = aws_iam_role.scheduler.arn
}

# -----------------------------------------------------------------------------
# CLOUDWATCH OUTPUTS
# -----------------------------------------------------------------------------

output "cloudwatch_log_group_name" {
  description = "Name of the CloudWatch log group for ECS tasks."
  value       = aws_cloudwatch_log_group.ecs.name
}

output "cloudwatch_log_group_arn" {
  description = "ARN of the CloudWatch log group."
  value       = aws_cloudwatch_log_group.ecs.arn
}

output "view_logs_command" {
  description = "AWS CLI command to view recent logs."
  value       = <<-EOT
    # View recent logs
    aws logs tail ${aws_cloudwatch_log_group.ecs.name} --follow

    # View logs from a specific time range
    aws logs filter-log-events \
      --log-group-name ${aws_cloudwatch_log_group.ecs.name} \
      --start-time $(date -d '1 hour ago' +%s)000
  EOT
}

# -----------------------------------------------------------------------------
# SUMMARY OUTPUT
# -----------------------------------------------------------------------------

output "deployment_summary" {
  description = "Summary of the deployed infrastructure."
  value       = <<-EOT
    
    ========================================
    DEPLOYMENT SUMMARY
    ========================================
    
    Project: ${var.project_name}
    Environment: ${var.environment}
    Region: ${var.aws_region}
    
    ECR Repository: ${aws_ecr_repository.app.repository_url}
    ECS Cluster: ${aws_ecs_cluster.main.name}
    EFS File System: ${aws_efs_file_system.main.id}
    
    Schedule: ${var.schedule_expression}
    Timezone: ${var.schedule_timezone}
    Status: ${var.schedule_enabled ? "ENABLED" : "DISABLED"}
    
    Next steps:
    1. Push your Docker image to ECR (see docker_push_commands output)
    2. The task will run automatically on schedule
    3. View logs with: aws logs tail ${aws_cloudwatch_log_group.ecs.name} --follow
    
    ========================================
  EOT
}
