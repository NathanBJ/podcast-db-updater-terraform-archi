# =============================================================================
# ECS.TF - Elastic Container Service
# =============================================================================
# ECS runs your Docker containers. Key components:
#
# CLUSTER: Logical grouping of tasks and services
# TASK DEFINITION: Blueprint for your container (image, CPU, memory, etc.)
# TASK: Running instance of a task definition
# SERVICE: Maintains a desired number of tasks (for long-running apps)
#
# For your use case (scheduled batch job), we use:
# - Cluster + Task Definition + EventBridge Scheduler
# - No ECS Service (the scheduler runs tasks directly)
#
# FARGATE vs EC2:
# - Fargate: Serverless, no servers to manage, pay per task
# - EC2: You manage the instances, more control, potentially cheaper at scale
# We use Fargate for simplicity.
# =============================================================================

# =============================================================================
# CLOUDWATCH LOG GROUP
# =============================================================================
# Container logs are sent here. Create this first as it's referenced elsewhere.

resource "aws_cloudwatch_log_group" "ecs" {
  name              = "/ecs/${var.project_name}-${var.environment}"
  retention_in_days = var.log_retention_days

  # Logs can be encrypted with KMS (optional, additional cost)
  # kms_key_id = aws_kms_key.logs.arn

  tags = {
    Name = "${var.project_name}-${var.environment}-logs"
  }
}

# =============================================================================
# ECS CLUSTER
# =============================================================================
# A cluster is a logical grouping. With Fargate, it's mostly just a namespace.

resource "aws_ecs_cluster" "main" {
  name = "${var.project_name}-${var.environment}"

  # ---------------------------------------------------------------------------
  # CONTAINER INSIGHTS
  # ---------------------------------------------------------------------------
  # Provides detailed metrics and logs for containers.
  # - CPU/Memory utilization per task and container
  # - Network metrics
  # - Storage metrics
  # Additional cost, but very useful for debugging and monitoring.
  # ---------------------------------------------------------------------------
  setting {
    name  = "containerInsights"
    #value = var.environment == "prod" ? "enabled" : "disabled"
    # Enable in prod, disable in dev to save costs
    value = "enabled"
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-cluster"
  }
}

# Optional: Cluster capacity providers (for Fargate Spot)
resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name = aws_ecs_cluster.main.name

  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  # Default to regular Fargate, but you can override per-task
  default_capacity_provider_strategy {
    base              = 1                                            # First task always on regular Fargate
    weight            = 1                                            # Then balance between providers
    capacity_provider = var.environment == "prod" ? "FARGATE" : "FARGATE_SPOT"
    # Use Spot in non-prod for cost savings (can be interrupted)
  }
}

# =============================================================================
# ECS TASK DEFINITION
# =============================================================================
# The blueprint for running your container. Defines:
# - Which image to use
# - CPU and memory allocation
# - Environment variables
# - Volumes (EFS)
# - Logging configuration
# - IAM roles

resource "aws_ecs_task_definition" "app" {
  family = "${var.project_name}-${var.environment}"
  # Family is the name for a group of task definition revisions

  # ---------------------------------------------------------------------------
  # FARGATE REQUIREMENTS
  # ---------------------------------------------------------------------------
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc" # Required for Fargate
  # awsvpc gives each task its own ENI (network interface)
  # This means each task gets its own IP address

  # ---------------------------------------------------------------------------
  # RESOURCE ALLOCATION
  # ---------------------------------------------------------------------------
  cpu    = var.container_cpu    # CPU units (256 = 0.25 vCPU)
  memory = var.container_memory # Memory in MiB

  # Valid Fargate CPU/Memory combinations:
  # CPU    | Memory (MiB)
  # 256    | 512, 1024, 2048
  # 512    | 1024, 2048, 3072, 4096
  # 1024   | 2048, 3072, 4096, 5120, 6144, 7168, 8192
  # 2048   | 4096 - 16384 (in 1024 increments)
  # 4096   | 8192 - 30720 (in 1024 increments)
  # 8192   | 16384 - 61440 (in 4096 increments)
  # 16384  | 32768 - 122880 (in 8192 increments)

  # ---------------------------------------------------------------------------
  # IAM ROLES
  # ---------------------------------------------------------------------------
  execution_role_arn = aws_iam_role.ecs_execution.arn
  # Used by ECS agent: pull images, write logs

  task_role_arn = aws_iam_role.ecs_task.arn
  # Used by your application: access EFS, other AWS services

  # ---------------------------------------------------------------------------
  # CONTAINER DEFINITION
  # ---------------------------------------------------------------------------
  container_definitions = jsonencode([
    {
      name  = "app"
      image = "${aws_ecr_repository.app.repository_url}:${var.container_image_tag}"
      # Example: 123456789012.dkr.ecr.eu-west-1.amazonaws.com/my-app-dev:latest

      # Essential means: if this container stops, stop the whole task
      essential = true

      stopTimeout = 120 # (2 hours) Seconds to wait for graceful shutdown before force kill

      # Environment variables
      environment = [
        for key, value in var.container_environment : {
          name  = key
          value = value
        }
      ]

      # For sensitive values, use Secrets Manager instead:
      # secrets = [
      #   {
      #     name      = "DATABASE_PASSWORD"
      #     valueFrom = "arn:aws:secretsmanager:eu-west-1:123456789012:secret:my-secret"
      #   }
      # ]

      # Mount the EFS volume
      mountPoints = [
        {
          sourceVolume  = "efs-storage"
          containerPath = var.efs_mount_path
          readOnly      = false
        }
      ]

      # Logging configuration
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.ecs.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "ecs"
        }
      }

      # Health check (optional, useful for services)
      # healthCheck = {
      #   command     = ["CMD-SHELL", "curl -f http://localhost/health || exit 1"]
      #   interval    = 30
      #   timeout     = 5
      #   retries     = 3
      #   startPeriod = 60
      # }

      # Resource limits (optional, for multi-container tasks)
      # cpu           = 256  # Soft limit
      # memory        = 512  # Hard limit
      # memoryReservation = 256  # Soft limit
    }
  ])

  # ---------------------------------------------------------------------------
  # EFS VOLUME
  # ---------------------------------------------------------------------------
  volume {
    name = "efs-storage"

    efs_volume_configuration {
      file_system_id = aws_efs_file_system.main.id

      # Encrypt data in transit (NFS over TLS)
      transit_encryption = "ENABLED"

      # Use the access point for authentication and path restriction
      authorization_config {
        access_point_id = aws_efs_access_point.app.id
        iam             = "DISABLED"
        # Disabled: Use security group-based access control instead
        # This is simpler and avoids IAM auth conflicts with POSIX user enforcement
        # The security group rules handle network-level access control
      }
    }
  }

  # ---------------------------------------------------------------------------
  # RUNTIME PLATFORM
  # ---------------------------------------------------------------------------
  # Specify the OS and CPU architecture
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
    # Use "ARM64" for Graviton (often cheaper and faster)
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-task"
  }
}

# =============================================================================
# NOTE ON ECS SERVICES
# =============================================================================
# We're NOT creating an ECS Service because:
# - Your task runs on a schedule, not continuously
# - Services are for long-running applications (web servers, APIs)
# - The EventBridge Scheduler runs tasks directly
#
# If you later need a continuously running task, add:
#
# resource "aws_ecs_service" "app" {
#   name            = "${var.project_name}-${var.environment}"
#   cluster         = aws_ecs_cluster.main.id
#   task_definition = aws_ecs_task_definition.app.arn
#   desired_count   = 1
#   launch_type     = "FARGATE"
#   
#   network_configuration {
#     subnets          = var.subnet_ids
#     security_groups  = [aws_security_group.ecs.id]
#     assign_public_ip = var.assign_public_ip
#   }
# }
# =============================================================================
