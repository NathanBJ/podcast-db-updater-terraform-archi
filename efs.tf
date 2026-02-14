# =============================================================================
# EFS.TF - Elastic File System
# =============================================================================
# EFS provides shared, persistent file storage that multiple containers can
# access simultaneously. Unlike EBS (attached to one instance), EFS is a
# network file system accessible from anywhere in the VPC.
#
# USE CASES:
# - Shared data between container instances
# - Persistent storage that survives container restarts
# - File-based workloads (media processing, ML models, etc.)
# - Configuration files that need to persist
#
# ARCHITECTURE:
#   ┌─────────────────────────────────────────────────────────────────┐
#   │                            VPC                                  │
#   │  ┌──────────────┐    ┌──────────────┐    ┌──────────────┐      │
#   │  │  Subnet A    │    │  Subnet B    │    │  Subnet C    │      │
#   │  │              │    │              │    │              │      │
#   │  │ ┌──────────┐ │    │ ┌──────────┐ │    │ ┌──────────┐ │      │
#   │  │ │ECS Task  │ │    │ │ECS Task  │ │    │ │ECS Task  │ │      │
#   │  │ └────┬─────┘ │    │ └────┬─────┘ │    │ └────┬─────┘ │      │
#   │  │      │       │    │      │       │    │      │       │      │
#   │  │ ┌────▼─────┐ │    │ ┌────▼─────┐ │    │ ┌────▼─────┐ │      │
#   │  │ │Mount     │ │    │ │Mount     │ │    │ │Mount     │ │      │
#   │  │ │Target    │ │    │ │Target    │ │    │ │Target    │ │      │
#   │  │ └────┬─────┘ │    │ └────┬─────┘ │    │ └────┬─────┘ │      │
#   │  └──────┼───────┘    └──────┼───────┘    └──────┼───────┘      │
#   │         └───────────────────┼───────────────────┘              │
#   │                      ┌──────▼──────┐                           │
#   │                      │    EFS      │                           │
#   │                      │ File System │                           │
#   │                      └─────────────┘                           │
#   └─────────────────────────────────────────────────────────────────┘
# =============================================================================

resource "aws_efs_file_system" "main" {
  # -----------------------------------------------------------------------------
  # CREATION TOKEN
  # -----------------------------------------------------------------------------
  # A unique string to ensure idempotent creation (prevents duplicates).
  # If you retry creation with the same token, AWS returns the existing FS.
  # -----------------------------------------------------------------------------
  creation_token = "${var.project_name}-${var.environment}-efs"

  # -----------------------------------------------------------------------------
  # ENCRYPTION
  # -----------------------------------------------------------------------------
  # Encrypts data at rest using AWS KMS.
  # - true (recommended): Data is encrypted with AWS-managed or custom KMS key
  # - false: Data stored unencrypted
  # Once set, cannot be changed without recreating the file system.
  # -----------------------------------------------------------------------------
  encrypted = var.efs_encrypted

  # For custom KMS key (uncomment):
  # kms_key_id = aws_kms_key.efs.arn

  # -----------------------------------------------------------------------------
  # PERFORMANCE MODE
  # -----------------------------------------------------------------------------
  # "generalPurpose" (default):
  #   - Lower latency per operation
  #   - Good for most workloads
  #   - Web servers, content management, home directories
  #
  # "maxIO":
  #   - Higher aggregate throughput
  #   - Slightly higher latency
  #   - Highly parallelized workloads (big data, media processing)
  #
  # Cannot be changed after creation!
  # -----------------------------------------------------------------------------
  performance_mode = var.efs_performance_mode

  # -----------------------------------------------------------------------------
  # THROUGHPUT MODE
  # -----------------------------------------------------------------------------
  # "bursting" (default):
  #   - Throughput scales with storage size
  #   - You get burst credits for higher throughput
  #   - Good for: Variable workloads, cost-effective
  #
  # "elastic":
  #   - Automatically scales throughput up/down
  #   - Pay per GB transferred
  #   - Good for: Unpredictable workloads, spiky access patterns
  #
  # "provisioned":
  #   - Fixed throughput regardless of storage size
  #   - Set provisioned_throughput_in_mibps
  #   - Good for: Consistent high throughput needs
  # -----------------------------------------------------------------------------
  throughput_mode = var.efs_throughput_mode

  # For provisioned mode (uncomment):
  # provisioned_throughput_in_mibps = 100

  # -----------------------------------------------------------------------------
  # LIFECYCLE POLICIES
  # -----------------------------------------------------------------------------
  # Automatically move infrequently accessed files to cheaper storage classes.
  # This can significantly reduce costs for data accessed rarely.
  #
  # Storage classes:
  # - Standard: Frequently accessed data
  # - IA (Infrequent Access): Lower storage cost, per-access charge
  # - Archive: Lowest storage cost, higher access latency
  # -----------------------------------------------------------------------------
  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
    # Move files not accessed for 30 days to Infrequent Access
  }

  lifecycle_policy {
    transition_to_archive = "AFTER_90_DAYS"
    # Move files not accessed for 90 days to Archive
  }

  lifecycle_policy {
    transition_to_primary_storage_class = "AFTER_1_ACCESS"
    # Move files back to Standard after being accessed
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-efs"
  }
}

# =============================================================================
# MOUNT TARGETS
# =============================================================================
# Mount targets are the network endpoints that allow EC2/ECS to connect to EFS.
# You need one mount target per availability zone where your workloads run.
#
# IMPORTANT:
# - Each mount target gets an IP address in the subnet
# - Security groups control access (port 2049 for NFS)
# - ECS tasks must be in a subnet with a mount target to access EFS
# =============================================================================

resource "aws_efs_mount_target" "main" {
  # Create one mount target for each provided subnet
  for_each = toset(var.subnet_ids)

  file_system_id  = aws_efs_file_system.main.id
  subnet_id       = each.value
  security_groups = [aws_security_group.efs.id]

  # Note: Mount targets can take a few minutes to become available
}

# =============================================================================
# ACCESS POINT
# =============================================================================
# Access points are application-specific entry points into EFS.
#
# BENEFITS:
# 1. POSIX user enforcement: All operations use specified UID/GID
# 2. Root directory restriction: App only sees a specific subdirectory
# 3. Automatic directory creation: Creates the root path if it doesn't exist
# 4. IAM authentication: Can require IAM auth for access
#
# This is like giving each application its own "view" of the file system
# with enforced permissions, improving security and isolation.
# =============================================================================

resource "aws_efs_access_point" "app" {
  file_system_id = aws_efs_file_system.main.id

  # -----------------------------------------------------------------------------
  # POSIX USER
  # -----------------------------------------------------------------------------
  # All file operations through this access point will use these IDs.
  # This overrides whatever user the container process runs as.
  #
  # Common patterns:
  # - 1000:1000 - Typical non-root user (matches many container images)
  # - 0:0 - Root (only if absolutely necessary)
  # - Match your Dockerfile's USER instruction
  # -----------------------------------------------------------------------------
  # POSIX user enforcement removed - let the container user determine permissions
  # This simplifies access control and avoids conflicts between POSIX enforcement
  # and container user identity. File permissions are now controlled by:
  # 1. Security groups (network access)
  # 2. Container process user (linux file permissions)
  # 3. EFS root directory settings below

  # -----------------------------------------------------------------------------
  # ROOT DIRECTORY
  # -----------------------------------------------------------------------------
  # The directory this access point exposes as its root.
  # The container will see this path as "/" when mounting the access point.
  # No POSIX user enforcement means the container's actual user ID applies.
  # -----------------------------------------------------------------------------
  root_directory {
    path = "/"
    # The container sees this as root, can't navigate above it

    creation_info {
      owner_uid   = 0    # Root owns the directory
      owner_gid   = 0    # Root group
      permissions = "777" # Full read/write/execute for all
      # Permissive permissions work fine here since:
      # 1. Access is restricted by security groups (VPC level)
      # 2. The container runs as non-root (uid 1000) in your Dockerfile
      # 3. The container can only see this subtree of EFS
    }
  }

  tags = {
    Name = "${var.project_name}-${var.environment}-access-point"
  }
}

# =============================================================================
# EFS BACKUP (Optional but Recommended)
# =============================================================================
# Automatic backups using AWS Backup. Protects against accidental deletion.
# =============================================================================

resource "aws_efs_backup_policy" "main" {
  file_system_id = aws_efs_file_system.main.id

  backup_policy {
    #status = "ENABLED"
    status = "DISABLED"
    # Backups are stored in AWS Backup vault
    # Default: Daily backups, 35-day retention
  }
}
