# ECS + EFS + EventBridge Scheduler - Terraform Project

This Terraform project creates a scheduled ECS task that mounts an EFS file system. Perfect for batch jobs, data processing, scheduled reports, etc.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                              AWS Account                                    │
│                                                                             │
│   ┌─────────────────┐                                                      │
│   │ EventBridge     │                                                      │
│   │ Scheduler       │─────────┐                                            │
│   │ (Every Wed 9AM) │         │                                            │
│   └─────────────────┘         │ RunTask                                    │
│                               ▼                                            │
│   ┌──────────────────────────────────────────────────────────────────┐    │
│   │                        VPC                                        │    │
│   │                                                                   │    │
│   │   ┌───────────────────────────────────────────────────────────┐  │    │
│   │   │  Subnet                                                   │  │    │
│   │   │                                                           │  │    │
│   │   │   ┌───────────┐  NFS :2049   ┌─────────────────────────┐ │  │    │
│   │   │   │ ECS Task  │─────────────►│   EFS Mount Target      │ │  │    │
│   │   │   │ (Fargate) │              └────────────┬────────────┘ │  │    │
│   │   │   └─────┬─────┘                           │              │  │    │
│   │   │         │                                 │              │  │    │
│   │   └─────────┼─────────────────────────────────┼──────────────┘  │    │
│   │             │                                 │                  │    │
│   │             │ Pull image                      │                  │    │
│   │             ▼                                 ▼                  │    │
│   │   ┌─────────────────┐         ┌─────────────────────────────┐   │    │
│   │   │      ECR        │         │          EFS                │   │    │
│   │   │  (Docker Repo)  │         │    (Shared Storage)         │   │    │
│   │   └─────────────────┘         └─────────────────────────────┘   │    │
│   │                                                                   │    │
│   └──────────────────────────────────────────────────────────────────┘    │
│                                                                             │
│   ┌─────────────────┐                                                      │
│   │ CloudWatch Logs │  ◄── Container logs                                  │
│   └─────────────────┘                                                      │
│                                                                             │
└─────────────────────────────────────────────────────────────────────────────┘
```

## Prerequisites

1. **Terraform** >= 1.5.0
2. **AWS CLI** configured with appropriate credentials
3. **Docker** (to build and push images)
4. An existing **VPC** with subnets

## Quick Start

### 1. Clone and Configure

```bash
# Copy example variables
cp terraform.tfvars.example terraform.tfvars

# Edit with your values
vim terraform.tfvars
```

Required values in `terraform.tfvars`:
- `vpc_id`: Your VPC ID
- `subnet_ids`: List of subnet IDs

### 2. Initialize and Deploy

```bash
# Initialize Terraform
terraform init

# Preview changes
terraform plan

# Apply changes
terraform apply
```

### 3. Push Your Docker Image

After deployment, push your Docker image to ECR:

```bash
# Get the push commands
terraform output docker_push_commands

# Or manually:
# 1. Authenticate
aws ecr get-login-password --region eu-west-1 | docker login --username AWS --password-stdin YOUR_ACCOUNT_ID.dkr.ecr.eu-west-1.amazonaws.com

# 2. Build
docker build -t YOUR_ECR_URL:latest .

# 3. Push
docker push YOUR_ECR_URL:latest
```

### 4. Monitor

```bash
# View logs
aws logs tail /ecs/my-ecs-app-dev --follow

# Manually trigger a task run
terraform output run_task_command
```

## File Structure

```
.
├── providers.tf          # AWS provider and backend configuration
├── variables.tf          # Input variable definitions
├── terraform.tfvars.example  # Example variable values
├── data.tf               # Data sources (VPC, IAM policies)
├── ecr.tf                # Container registry
├── efs.tf                # Elastic File System
├── security_groups.tf    # Network security rules
├── iam.tf                # IAM roles and policies
├── ecs.tf                # ECS cluster and task definition
├── eventbridge.tf        # Scheduler configuration
├── outputs.tf            # Output values
└── README.md             # This file
```

## Configuration Options

### Schedule Expression

The default schedule runs every Wednesday at 9 AM. Modify in `terraform.tfvars`:

```hcl
# Cron examples
schedule_expression = "cron(0 9 ? * WED *)"    # Every Wednesday at 9 AM
schedule_expression = "cron(0 8 1 * ? *)"      # First of every month at 8 AM
schedule_expression = "cron(0 0 ? * MON-FRI *)" # Every weekday at midnight

# Rate examples
schedule_expression = "rate(1 hour)"            # Every hour
schedule_expression = "rate(6 hours)"           # Every 6 hours
```

### Resource Sizing

Valid Fargate CPU/Memory combinations:

| CPU (units) | Memory (MiB) |
|-------------|--------------|
| 256         | 512, 1024, 2048 |
| 512         | 1024-4096 |
| 1024        | 2048-8192 |
| 2048        | 4096-16384 |
| 4096        | 8192-30720 |

### Environment Variables

Pass environment variables to your container:

```hcl
container_environment = {
  LOG_LEVEL    = "info"
  API_ENDPOINT = "https://api.example.com"
}
```

For sensitive values, use AWS Secrets Manager (see comments in `ecs.tf`).

## Outputs

After deployment, useful outputs include:

```bash
# Get all outputs
terraform output

# Specific outputs
terraform output ecr_repository_url
terraform output docker_push_commands
terraform output run_task_command
terraform output view_logs_command
```

## Common Operations

### Update Container Image

```bash
# Push new image
docker build -t YOUR_ECR_URL:latest .
docker push YOUR_ECR_URL:latest

# Force new deployment (creates new task definition revision)
terraform apply
```

### Pause/Resume Schedule

```hcl
# In terraform.tfvars
schedule_enabled = false  # Pause
schedule_enabled = true   # Resume
```

Then run `terraform apply`.

### Manually Run Task

```bash
# Get the command
terraform output run_task_command

# Or use AWS CLI directly
aws ecs run-task \
  --cluster my-ecs-app-dev \
  --task-definition my-ecs-app-dev \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[subnet-xxx],securityGroups=[sg-xxx],assignPublicIp=ENABLED}"
```

### Debug with ECS Exec

If enabled (non-prod environments), you can SSH into running containers:

```bash
# List running tasks
aws ecs list-tasks --cluster my-ecs-app-dev

# Connect to a task
aws ecs execute-command \
  --cluster my-ecs-app-dev \
  --task TASK_ID \
  --container app \
  --interactive \
  --command "/bin/sh"
```

## Cost Optimization Tips

1. **Use Fargate Spot** for non-production (up to 70% savings)
2. **Right-size** CPU/memory for your workload
3. **Enable EFS lifecycle policies** to move old data to cheaper storage
4. **Set log retention** to avoid indefinite growth
5. **Disable Container Insights** in non-production

## Troubleshooting

### Task Fails to Start

1. Check CloudWatch Logs: `aws logs tail /ecs/my-ecs-app-dev`
2. Verify image exists in ECR
3. Check security group allows outbound HTTPS (for ECR)
4. Verify IAM roles have correct permissions

### Can't Access EFS

1. Verify mount target exists in the same subnet as task
2. Check security group allows NFS (port 2049)
3. Verify task role has EFS permissions
4. Check access point configuration matches container user

### Schedule Not Running

1. Verify schedule is enabled: `aws scheduler get-schedule --name NAME`
2. Check EventBridge Scheduler logs in CloudWatch
3. Verify scheduler role has correct permissions
4. Check for failed invocations in dead letter queue (if configured)

## Cleanup

To destroy all resources:

```bash
terraform destroy
```

**Note**: ECR repository must be empty (or set `force_delete = true`).

## Security Best Practices

1. **Never commit** `terraform.tfvars` with sensitive data
2. **Use remote state** with encryption for production
3. **Enable encryption** on EFS and ECR
4. **Use least privilege** IAM policies
5. **Review security groups** regularly
6. **Enable AWS CloudTrail** for audit logging



## Debugging commands
'''
TASK_ARN=$(aws ecs run-task   --cluster bkhk-podcast-pipeline-tf-dev   --task-definition bkhk-podcast-pipeline-tf-dev   --launch-type FARGATE --enable-execute-command  --network-configuration "awsvpcConfiguration={subnets=[subnet-00bf4601edba98fb2,subnet-0f1f5abd4e8950cd6,subnet-0296907ab9d5cc3dd],securityGroups=[sg-049d30d2f73dd2c82],assignPublicIp=ENABLED}" --overrides '{"containerOverrides":[{"name":"app","command":["sleep","3600"]}]}' --query 'tasks[0].taskArn' --output text)
'''
'''
aws ecs execute-command   --cluster bkhk-podcast-pipeline-tf-dev   --task $TASK_ARN   --container app   --interactive   --command "/bin/sh"
``` 
 aws ecs execute-command \
  --cluster bkhk-podcast-pipeline-tf-dev \
  --task $TASK_ARN \
  --container app \
  --interactive \
  --command "/bin/sh"

  TASK_ARN=$(aws ecs run-task   --cluster bkhk-podcast-pipeline-tf-dev   --task-definition bkhk-podcast-pipeline-tf-dev   --launch-type FARGATE --enable-execute-command  --network-configuration "awsvpcConfiguration={subnets=[subnet-00bf4601edba98fb2,subnet-0f1f5abd4e8950cd6,subnet-0296907ab9d5cc3dd],securityGroups=[sg-049d30d2f73dd2c82],assignPublicIp=ENABLED}" --overrides '{"containerOverrides":[{"name":"app","command":["sleep","3600"]}]}' --query 'tasks[0].taskArn' --output text)
nathan@NathanComputer:~/Documents/bkhk_podcast_db_updater$ aws ecs execute-command   --cluster bkhk-podcast-pipeline-tf-dev   --task $TASK_ARN   --container app   --interactive   --command "/bin/sh"