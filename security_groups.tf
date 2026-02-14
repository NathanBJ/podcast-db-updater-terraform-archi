# =============================================================================
# SECURITY_GROUPS.TF - Network Access Control
# =============================================================================
# Security groups act as virtual firewalls for your resources.
#
# IMPORTANT: To avoid circular dependencies, we define security groups
# WITHOUT inline rules, then add rules as separate resources.
#
# Why? Because:
#   - ECS SG needs to reference EFS SG (for NFS egress)
#   - EFS SG needs to reference ECS SG (for NFS ingress)
#   - This creates a cycle if rules are inline
#
# Solution: Create empty SGs first, then add rules separately.
# =============================================================================

# =============================================================================
# SECURITY GROUPS (without inline rules)
# =============================================================================

resource "aws_security_group" "ecs" {
  name        = "${var.project_name}-${var.environment}-ecs-sg"
  description = "Security group for ECS tasks"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-${var.environment}-ecs-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "efs" {
  name        = "${var.project_name}-${var.environment}-efs-sg"
  description = "Security group for EFS mount targets"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.project_name}-${var.environment}-efs-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# =============================================================================
# ECS SECURITY GROUP RULES (Egress / Outbound)
# =============================================================================

# Allow HTTPS outbound (required for ECR, CloudWatch Logs, AWS APIs)
resource "aws_security_group_rule" "ecs_egress_https" {
  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTPS to AWS services and internet"
  security_group_id = aws_security_group.ecs.id
}

# Allow NFS outbound to EFS
resource "aws_security_group_rule" "ecs_egress_nfs" {
  type                     = "egress"
  from_port                = 2049
  to_port                  = 2049
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.efs.id
  description              = "NFS to EFS"
  security_group_id        = aws_security_group.ecs.id
}

# Allow HTTP outbound (some APIs, package managers)
# Comment out if not needed for your application
resource "aws_security_group_rule" "ecs_egress_http" {
  type              = "egress"
  from_port         = 80
  to_port           = 80
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTP outbound (if needed by application)"
  security_group_id = aws_security_group.ecs.id
}

# Allow DNS (required for name resolution)
resource "aws_security_group_rule" "ecs_egress_dns" {
  type              = "egress"
  from_port         = 53
  to_port           = 53
  protocol          = "udp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "DNS"
  security_group_id = aws_security_group.ecs.id
}

# =============================================================================
# EFS SECURITY GROUP RULES
# =============================================================================

# Allow NFS inbound from ECS tasks
resource "aws_security_group_rule" "efs_ingress_nfs" {
  type                     = "ingress"
  from_port                = 2049
  to_port                  = 2049
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.ecs.id
  description              = "NFS from ECS tasks"
  security_group_id        = aws_security_group.efs.id
}

# Allow all outbound (for NFS responses)
resource "aws_security_group_rule" "efs_egress_all" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "Allow responses to NFS clients"
  security_group_id = aws_security_group.efs.id
}

# =============================================================================
# OPTIONAL: Additional ECS Ingress Rules
# =============================================================================
# For a scheduled batch job that doesn't receive external requests,
# we typically don't need any inbound rules.
#
# If your task needs to receive traffic (web server, API), add rules like:
#
# resource "aws_security_group_rule" "ecs_ingress_http" {
#   type                     = "ingress"
#   from_port                = 8080
#   to_port                  = 8080
#   protocol                 = "tcp"
#   source_security_group_id = aws_security_group.alb.id
#   description              = "HTTP from ALB"
#   security_group_id        = aws_security_group.ecs.id
# }
# =============================================================================
