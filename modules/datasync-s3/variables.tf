variable "name_prefix" {
  description = "Prefix for resource names, usually <service>-<env>"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{1,40}$", var.name_prefix))
    error_message = "name_prefix must be 1-40 lowercase letters, digits or hyphens."
  }
}

variable "tags" {
  description = "Tags to be applied to resources"
  type        = map(string)

  validation {
    condition = alltrue([
      contains(keys(var.tags), "account-code"),
      contains(keys(var.tags), "cost-centre"),
      contains(keys(var.tags), "portfolio-id"),
      contains(keys(var.tags), "project-id"),
      contains(keys(var.tags), "service-id"),
      contains(keys(var.tags), "environment-type"),
      contains(keys(var.tags), "owner-business"),
      contains(keys(var.tags), "budget-holder")
    ])
    error_message = "Tags must include all mandatory fields."
  }
}

variable "permissions_boundary" {
  description = "ARN of the permissions boundary to set on every IAM role this module creates. Core Cloud accounts require one on roles that tenants create"
  type        = string
  default     = null

  validation {
    condition     = var.permissions_boundary == null || can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:policy/.+$", var.permissions_boundary))
    error_message = "permissions_boundary must be an IAM policy ARN."
  }
}

variable "transfers" {
  description = "Buckets to copy, keyed by a short name used in task names"
  type = map(object({
    source_bucket            = string
    destination_bucket       = string
    source_subdirectory      = optional(string, "/")
    destination_subdirectory = optional(string, "/")
    schedule_expression      = optional(string)
  }))

  validation {
    condition     = alltrue([for k in keys(var.transfers) : can(regex("^[a-z0-9-]{1,40}$", k))])
    error_message = "Transfer keys must be 1-40 lowercase letters, digits or hyphens."
  }
}

variable "create_transfers" {
  description = "Create the DataSync locations and tasks. Leave false until the source bucket policies are in place"
  type        = bool
  default     = false
}

variable "source_account_id" {
  description = "Account that owns the source buckets. When set, the role can only read buckets owned by it"
  type        = string
  default     = null

  validation {
    condition     = var.source_account_id == null || can(regex("^[0-9]{12}$", var.source_account_id))
    error_message = "source_account_id must be a 12-digit account ID."
  }
}

variable "source_policy_principals" {
  description = "Extra principals for the source bucket policy, such as the role Terraform runs as"
  type        = list(string)
  default     = []
}

variable "source_kms_key_arns" {
  description = "KMS keys that encrypt the source buckets. The role is allowed to decrypt with them"
  type        = list(string)
  default     = []
}

variable "destination_kms_key_arns" {
  description = "KMS keys that encrypt the destination buckets. The role is allowed to encrypt with them"
  type        = list(string)
  default     = []
}

variable "task_mode" {
  description = "DataSync task mode: ENHANCED or BASIC"
  type        = string
  default     = "ENHANCED"

  validation {
    condition     = contains(["ENHANCED", "BASIC"], var.task_mode)
    error_message = "task_mode must be ENHANCED or BASIC."
  }
}

variable "transfer_only_changed" {
  description = "Copy only new or changed objects on each run (CHANGED) instead of everything (ALL)"
  type        = bool
  default     = true
}

variable "remove_deleted_files" {
  description = "Delete destination objects that are no longer in the source"
  type        = bool
  default     = false

  validation {
    condition     = !var.remove_deleted_files || var.transfer_only_changed
    error_message = "remove_deleted_files requires transfer_only_changed = true."
  }
}

variable "schedule_expression" {
  description = "Schedule for all tasks, cron(...) or rate(...) in UTC. Tasks without a schedule only run when started by hand"
  type        = string
  default     = null

  validation {
    condition     = var.schedule_expression == null || can(regex("^(cron|rate)\\(.+\\)$", var.schedule_expression))
    error_message = "schedule_expression must be cron(...) or rate(...)."
  }
}

variable "verify_mode" {
  description = "DataSync verify mode"
  type        = string
  default     = "ONLY_FILES_TRANSFERRED"

  validation {
    condition     = contains(["ONLY_FILES_TRANSFERRED", "POINT_IN_TIME_CONSISTENT", "NONE"], var.verify_mode)
    error_message = "verify_mode must be ONLY_FILES_TRANSFERRED, POINT_IN_TIME_CONSISTENT or NONE."
  }
}

variable "log_level" {
  description = "Task log level: OFF, BASIC (errors) or TRANSFER (every object)"
  type        = string
  default     = "BASIC"

  validation {
    condition     = contains(["OFF", "BASIC", "TRANSFER"], var.log_level)
    error_message = "log_level must be OFF, BASIC or TRANSFER."
  }
}

variable "log_retention_days" {
  description = "Retention of the task log group in days"
  type        = number
  default     = 365

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "log_retention_days must be a retention period CloudWatch Logs accepts, such as 90, 365 or 731."
  }
}

variable "log_kms_key_arn" {
  description = "KMS key that encrypts the task log group. Its policy must allow the CloudWatch Logs service. When null, the module creates a key"
  type        = string
  default     = null

  validation {
    condition     = var.log_kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.log_kms_key_arn))
    error_message = "log_kms_key_arn must be a KMS key ARN."
  }
}
