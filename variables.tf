# =============================================================================
# VARIABLES.TF - Input Variables
# =============================================================================
# Variables allow you to customize the infrastructure without modifying code.
# You can set values via:
# 1. terraform.tfvars file (recommended for defaults)
# 2. Command line: terraform apply -var="project_name=myapp"
# 3. Environment variables: TF_VAR_project_name=myapp
#
# BEST PRACTICES:
# - Always provide descriptions
# - Use validation blocks to catch errors early
# - Provide sensible defaults where possible
# - Mark sensitive variables (passwords, keys) with sensitive = true
# =============================================================================

# -----------------------------------------------------------------------------
# GENERAL PROJECT SETTINGS
# -----------------------------------------------------------------------------

variable "project_name" {
  description = "Name of the project. Used for naming resources and tagging."
  type        = string
  default     = "bkhk-podcast-pipeline-tf"

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.project_name))
    error_message = "Project name must contain only lowercase letters, numbers, and hyphens."
  }
}

variable "environment" {
  description = "Environment name (e.g., dev, staging, prod). Affects resource naming and configuration."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "aws_region" {
  description = "AWS region where resources will be created."
  type        = string
  default     = "eu-west-3"
}

# -----------------------------------------------------------------------------
# NETWORKING
# -----------------------------------------------------------------------------
# These reference your EXISTING VPC and subnets.
# ECS tasks need subnets to run in, and EFS mount targets need subnets too.
#
# WHY EXISTING VPC?
# Creating a VPC is a significant decision (CIDR ranges, multi-AZ setup, etc.)
# Most organizations already have VPCs. We reference them with data sources.
# -----------------------------------------------------------------------------

variable "vpc_id" {
  description = <<-EOT
    ID of the existing VPC where resources will be created.
    Find it with: aws ec2 describe-vpcs --query 'Vpcs[*].[VpcId,Tags[?Key==`Name`].Value|[0]]' --output table
  EOT
  type        = string
}

variable "subnet_ids" {
  description = <<-EOT
    List of subnet IDs where ECS tasks and EFS mount targets will be created.
    For high availability, provide subnets in multiple availability zones.
    Find them with: aws ec2 describe-subnets --filters "Name=vpc-id,Values=YOUR_VPC_ID" --query 'Subnets[*].[SubnetId,AvailabilityZone]' --output table
  EOT
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 1
    error_message = "At least one subnet ID must be provided."
  }
}

variable "assign_public_ip" {
  description = <<-EOT
    Whether to assign a public IP to ECS tasks.
    - true: Tasks can access internet directly (requires public subnet)
    - false: Tasks need NAT Gateway for internet access (private subnet)
    
    Choose based on your network architecture and security requirements.
  EOT
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# ECS TASK CONFIGURATION
# -----------------------------------------------------------------------------

variable "container_image_tag" {
  description = "Docker image tag to deploy. The full image URI will be: {ecr_repo_url}:{tag}"
  type        = string
  default     = "latest"
}

variable "container_cpu" {
  description = <<-EOT
    CPU units for the container (1 vCPU = 1024 units).
    Fargate supported values: 256, 512, 1024, 2048, 4096, 8192, 16384
    Must be compatible with memory setting.
  EOT
  type        = number
  default     = 256

  validation {
    condition     = contains([256, 512, 1024, 2048, 4096, 8192, 16384], var.container_cpu)
    error_message = "CPU must be a valid Fargate value: 256, 512, 1024, 2048, 4096, 8192, or 16384."
  }
}

variable "container_memory" {
  description = <<-EOT
    Memory (in MiB) for the container.
    Must be compatible with CPU setting. See AWS docs for valid combinations:
    https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task-cpu-memory-error.html
  EOT
  type        = number
  default     = 512
}

variable "container_environment" {
  description = "Environment variables to pass to the container."
  type        = map(string)
  default     = {}
  # Example: { "LOG_LEVEL" = "info", "API_URL" = "https://api.example.com" }
}

variable "efs_mount_path" {
  description = "Path inside the container where EFS will be mounted."
  type        = string
  default     = "/app/podcast_db_local_fr"
}

# -----------------------------------------------------------------------------
# EVENTBRIDGE SCHEDULER CONFIGURATION
# -----------------------------------------------------------------------------

variable "schedule_expression" {
  description = <<-EOT
    Cron or rate expression for when to run the ECS task.
    Examples:
    - "cron(0 9 ? * WED *)"  = Every Wednesday at 9:00 AM
    - "cron(0 8 1 * ? *)"    = First day of every month at 8:00 AM
    - "rate(1 hour)"         = Every hour
    
    AWS Cron format: cron(minutes hours day-of-month month day-of-week year)
  EOT
  type        = string
  default     = "cron(0 15 ? * 4 *)" # Every Wednesday at 9 AM
}

variable "schedule_timezone" {
  description = "Timezone for the schedule expression (IANA format)."
  type        = string
  default     = "Europe/Paris"
  # Common options: "UTC", "America/New_York", "Europe/London", "Asia/Tokyo"
}

variable "schedule_enabled" {
  description = "Whether the schedule is enabled. Set to false to pause scheduled runs."
  type        = bool
  default     = true
}

# -----------------------------------------------------------------------------
# EFS CONFIGURATION
# -----------------------------------------------------------------------------

variable "efs_encrypted" {
  description = "Whether to encrypt the EFS file system at rest."
  type        = bool
  default     = true
  # RECOMMENDATION: Always enable encryption for production workloads
}

variable "efs_performance_mode" {
  description = <<-EOT
    EFS performance mode:
    - "generalPurpose": Lower latency, suitable for most workloads (default)
    - "maxIO": Higher throughput, slightly higher latency, for highly parallel workloads
  EOT
  type        = string
  default     = "generalPurpose"

  validation {
    condition     = contains(["generalPurpose", "maxIO"], var.efs_performance_mode)
    error_message = "Performance mode must be 'generalPurpose' or 'maxIO'."
  }
}

variable "efs_throughput_mode" {
  description = <<-EOT
    EFS throughput mode:
    - "bursting": Throughput scales with storage size (cost-effective for variable workloads)
    - "elastic": Automatically scales throughput (best for unpredictable workloads)
    - "provisioned": Fixed throughput (set provisioned_throughput_in_mibps)
  EOT
  type        = string
  default     = "elastic"

  validation {
    condition     = contains(["bursting", "elastic", "provisioned"], var.efs_throughput_mode)
    error_message = "Throughput mode must be 'bursting', 'elastic', or 'provisioned'."
  }
}

# -----------------------------------------------------------------------------
# LOGGING CONFIGURATION
# -----------------------------------------------------------------------------

variable "log_retention_days" {
  description = <<-EOT
    Number of days to retain CloudWatch logs.
    Valid values: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653
    Set to 0 for never expire (not recommended due to costs).
  EOT
  type        = number
  default     = 30
}
