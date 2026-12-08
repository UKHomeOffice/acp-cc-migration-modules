variable "name_prefix" {
  description = "Prefix for resource names, usually <service>-<env>"
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,38}[a-z0-9]$", var.name_prefix)) && !strcontains(var.name_prefix, "--")
    error_message = "name_prefix must be 2-40 lowercase letters, digits or single hyphens, starting with a letter and not ending with a hyphen."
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

variable "engine_name" {
  description = "Database engine of both source and target, as DMS names it"
  type        = string
  default     = "mysql"

  validation {
    condition     = contains(["mysql", "mariadb", "aurora", "postgres", "aurora-postgresql"], var.engine_name)
    error_message = "engine_name must be mysql, mariadb, aurora, postgres or aurora-postgresql."
  }
}

variable "source_secret_arn" {
  description = "Secrets Manager secret with the source database connection: username, password, host and port"
  type        = string
}

variable "target_secret_arn" {
  description = "Secrets Manager secret with the target database connection: username, password, host and port"
  type        = string
}

variable "secrets_kms_key_arns" {
  description = "Customer-managed KMS keys that encrypt the two secrets. DMS is allowed to decrypt with them"
  type        = list(string)
  default     = []
}

variable "kms_key_arn" {
  description = "KMS key that encrypts the endpoint settings and the replication's storage. When null, the module creates a key"
  type        = string
  default     = null

  validation {
    condition     = var.kms_key_arn == null || can(regex("^arn:aws[a-z-]*:kms:", var.kms_key_arn))
    error_message = "kms_key_arn must be a KMS key ARN."
  }
}

variable "source_database_name" {
  description = "Source database name. Required for PostgreSQL engines"
  type        = string
  default     = null
}

variable "target_database_name" {
  description = "Target database name. Required for PostgreSQL engines"
  type        = string
  default     = null
}

variable "ssl_mode" {
  description = "SSL mode for both endpoints: none, require, verify-ca or verify-full"
  type        = string
  default     = "require"

  validation {
    condition     = contains(["none", "require", "verify-ca", "verify-full"], var.ssl_mode)
    error_message = "ssl_mode must be none, require, verify-ca or verify-full."
  }
}

variable "ca_certificate_pem" {
  description = "CA bundle for verify-ca or verify-full, such as the RDS regional bundle"
  type        = string
  default     = null
  sensitive   = true
}

variable "vpc_id" {
  description = "VPC that DMS runs in"
  type        = string
}

variable "subnet_ids" {
  description = "Private subnets for DMS, in at least two availability zones"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "subnet_ids must list at least two subnets."
  }
}

variable "source_cidr_blocks" {
  description = "Network ranges of the source database. DMS is allowed to connect to them on source_port"
  type        = list(string)

  validation {
    condition     = length(var.source_cidr_blocks) > 0 && alltrue([for c in var.source_cidr_blocks : can(cidrhost(c, 0))])
    error_message = "source_cidr_blocks must list at least one valid CIDR block."
  }
}

variable "source_port" {
  description = "Port of the source database"
  type        = number
  default     = 3306
}

variable "target_security_group_id" {
  description = "Security group of the target database. The module adds one ingress rule from DMS, removed with the migration"
  type        = string
}

variable "target_port" {
  description = "Port of the target database"
  type        = number
  default     = 3306
}

variable "aws_service_cidr_blocks" {
  description = "Network ranges DMS reaches AWS services through on 443, such as VPC endpoints for Secrets Manager"
  type        = list(string)
  default     = []
}

variable "replication_type" {
  description = "full-load copies once; full-load-and-cdc also copies ongoing changes up to cutover"
  type        = string
  default     = "full-load-and-cdc"

  validation {
    condition     = contains(["full-load", "cdc", "full-load-and-cdc"], var.replication_type)
    error_message = "replication_type must be full-load, cdc or full-load-and-cdc."
  }
}

variable "schemas" {
  description = "Schemas to copy, every table in each. Ignored when table_mappings is set"
  type        = list(string)
  default     = []
}

variable "table_mappings" {
  description = "Full DMS table mappings JSON, for anything schemas cannot express"
  type        = string
  default     = null
}

variable "target_table_prep_mode" {
  description = "What DMS does to existing target tables on full load: DO_NOTHING, TRUNCATE_BEFORE_LOAD or DROP_AND_CREATE"
  type        = string
  default     = "TRUNCATE_BEFORE_LOAD"

  validation {
    condition     = contains(["DO_NOTHING", "TRUNCATE_BEFORE_LOAD", "DROP_AND_CREATE"], var.target_table_prep_mode)
    error_message = "target_table_prep_mode must be DO_NOTHING, TRUNCATE_BEFORE_LOAD or DROP_AND_CREATE."
  }
}

variable "enable_validation" {
  description = "Have DMS compare source and target rows after copying"
  type        = bool
  default     = true
}

variable "min_capacity_units" {
  description = "Minimum DMS capacity units"
  type        = number
  default     = 2

  validation {
    condition     = contains([1, 2, 4, 8, 16, 32, 64, 128, 192, 256, 384], var.min_capacity_units)
    error_message = "min_capacity_units must be 1, 2, 4, 8, 16, 32, 64, 128, 192, 256 or 384."
  }
}

variable "max_capacity_units" {
  description = "Maximum DMS capacity units"
  type        = number
  default     = 16

  validation {
    condition     = contains([1, 2, 4, 8, 16, 32, 64, 128, 192, 256, 384], var.max_capacity_units) && var.max_capacity_units >= var.min_capacity_units
    error_message = "max_capacity_units must be a valid capacity at least min_capacity_units."
  }
}

variable "multi_az" {
  description = "Run DMS in two availability zones"
  type        = bool
  default     = false
}

variable "start_replication" {
  description = "Start the replication on apply. Leave false to start it by hand once access is confirmed"
  type        = bool
  default     = false
}

variable "create_service_roles" {
  description = "Create the account-wide dms-vpc-role and dms-cloudwatch-logs-role. Set false if the account already has them"
  type        = bool
  default     = true
}
