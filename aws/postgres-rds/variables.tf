variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

# Identity
variable "name_prefix" {
  description = "Prefix for the database instance name. A stable random suffix is appended automatically."
  type        = string
}

variable "environment" {
  description = "Environment name (e.g. production, staging)"
  type        = string
}

# Engine
variable "engine_version" {
  description = "PostgreSQL engine version (major or major.minor)"
  type        = string
  default     = "16"

  validation {
    condition     = can(regex("^(18|17|16|15|14|13)(\\.\\d+)?$", var.engine_version))
    error_message = "Supported PostgreSQL versions are 13-18, optionally with minor version (e.g. 16.4)."
  }
}

# Compute
variable "instance_class" {
  description = "Instance class for the RDS instance"
  type        = string
  default     = "db.t3.medium"
}

# Storage
variable "storage_gb" {
  description = "Allocated storage in GiB. Can only be increased, never decreased."
  type        = number
  default     = 20
}

variable "max_storage_gb" {
  description = "Maximum storage for autoscaling in GiB. Set to 0 to disable. Defaults to 1000 GiB to prevent silent disk-full outages."
  type        = number
  default     = 1000

  validation {
    condition     = var.max_storage_gb == 0 || var.max_storage_gb >= var.storage_gb
    error_message = "max_storage_gb must be 0 or greater than or equal to storage_gb."
  }
}

# High availability
variable "high_availability" {
  description = "Enable multi-AZ deployment for high availability"
  type        = bool
  default     = false
}

# Database credentials
variable "database_name" {
  description = "Name of the default database to create"
  type        = string
  default     = null
}

variable "database_username" {
  description = "Master username. Cannot be changed after creation."
  type        = string
}

variable "database_password" {
  description = "Master password. Must be null when manage_master_user_password is enabled, and provided otherwise."
  type        = string
  default     = null
  sensitive   = true

  validation {
    condition     = var.manage_master_user_password ? var.database_password == null : var.database_password != null
    error_message = "database_password must be null when manage_master_user_password is enabled, and must be provided when it is disabled."
  }
}

variable "manage_master_user_password" {
  description = "Let RDS generate and manage the master password in Secrets Manager, independently of IAM authentication."
  type        = bool
  default     = false
  nullable    = false
}

# IAM authentication
variable "iam_database_authentication_enabled" {
  description = "Enable RDS IAM authentication and publish per-user connect policies for the workload identity module. Switch SQL users back to passwords before disabling."
  type        = bool
  default     = false
}

variable "iam_read_only_username" {
  description = "Read-only application login to publish an IAM connect policy for, or null when the user is disabled."
  type        = string
  default     = null

  validation {
    condition     = var.iam_read_only_username == null ? true : can(regex("^[A-Za-z_][A-Za-z0-9_]{0,62}$", var.iam_read_only_username))
    error_message = "iam_read_only_username must be null or 1-63 letters, digits or underscores, starting with a letter or underscore."
  }
}

variable "iam_read_write_username" {
  description = "Read-write application login to publish an IAM connect policy for, or null when the user is disabled."
  type        = string
  default     = null

  validation {
    condition     = var.iam_read_write_username == null ? true : can(regex("^[A-Za-z_][A-Za-z0-9_]{0,62}$", var.iam_read_write_username))
    error_message = "iam_read_write_username must be null or 1-63 letters, digits or underscores, starting with a letter or underscore."
  }
}

# Encryption
variable "kms_key_id" {
  description = "ARN of a customer-managed KMS key for storage encryption (and Performance Insights data when enabled). Leave empty to use the AWS-managed aws/rds key. Cannot be changed after creation; the key policy must allow the provisioning role kms:DescribeKey and kms:CreateGrant."
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_id == null || trimspace(var.kms_key_id) == "" || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_id))
    error_message = "kms_key_id must be a KMS key ARN (arn:aws:kms:...). Key IDs and aliases are not accepted by RDS."
  }
}

# Protection
variable "deletion_protection" {
  description = "Prevent accidental deletion of the database instance"
  type        = bool
  default     = true
}

# Backup
variable "backup_retention_days" {
  description = "Number of days to retain automated backups"
  type        = number
  default     = 7
}

# Network
variable "vpc_id" {
  description = "VPC ID where the database will be created"
  type        = string
}

variable "subnet_ids" {
  description = "Comma-separated list of subnet IDs for the database subnet group"
  type        = string
}

variable "allowed_cidr_blocks" {
  description = "CIDR blocks allowed to access the database"
  type        = list(string)
  default     = []
}

variable "publicly_accessible" {
  description = "Whether the database should be publicly accessible"
  type        = bool
  default     = false
}

# Monitoring
variable "performance_insights_enabled" {
  description = "Enable Performance Insights for query-level monitoring"
  type        = bool
  default     = true
}

variable "performance_insights_retention_period" {
  description = "Retention period for Performance Insights data in days. Free tier is 7 days; valid values are 7, 31, 62, 93, 186, 372, 731."
  type        = number
  default     = 7
}

variable "monitoring_interval" {
  description = "Enhanced Monitoring interval in seconds. Set to 0 to disable. Valid values: 0, 1, 5, 10, 15, 30, 60."
  type        = number
  default     = 60

  validation {
    condition     = contains([0, 1, 5, 10, 15, 30, 60], var.monitoring_interval)
    error_message = "monitoring_interval must be one of: 0, 1, 5, 10, 15, 30, 60."
  }
}

variable "enabled_cloudwatch_logs_exports" {
  description = "List of log types to export to CloudWatch. Valid values: postgresql, upgrade."
  type        = list(string)
  default     = ["postgresql", "upgrade"]
}

# Cloud metrics opt-in. Blueprints wire this to {{ .ryvn.env.id }}; an empty
# value leaves the instance untagged and unread by the environment's
# cloud-metrics collector.
variable "ryvn_environment_id" {
  description = "Ryvn environment ID stamped into the ryvn.app/cloud-metrics tag so the environment's collector may read this instance's CloudWatch metrics"
  type        = string
  default     = ""
}

# Tags
variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}
