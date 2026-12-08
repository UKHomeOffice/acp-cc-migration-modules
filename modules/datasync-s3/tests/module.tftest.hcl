mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::222222222222:role/svc-dev-datasync-s3"
    }
  }

  override_data {
    target = data.aws_caller_identity.current
    values = {
      account_id = "222222222222"
    }
  }

  override_data {
    target = data.aws_region.current
    values = {
      region = "eu-west-2"
    }
  }

  override_data {
    target = data.aws_partition.current
    values = {
      partition = "aws"
    }
  }
}

variables {
  name_prefix = "svc-dev"

  tags = {
    "cost-centre"      = "cc-001"
    "account-code"     = "ac-001"
    "portfolio-id"     = "pf-001"
    "project-id"       = "pr-001"
    "service-id"       = "sv-001"
    "environment-type" = "dev"
    "owner-business"   = "platform"
    "budget-holder"    = "engineering"
  }

  transfers = {
    app-data = {
      source_bucket      = "acp-app-data"
      destination_bucket = "cc-app-data"
    }
    reports = {
      source_bucket       = "acp-reports"
      destination_bucket  = "cc-reports"
      source_subdirectory = "/2026"
      schedule_expression = "rate(6 hours)"
    }
  }
}

run "first_apply_creates_role_only" {
  command = plan

  assert {
    condition     = aws_iam_role.this.name == "svc-dev-datasync-s3"
    error_message = "Expected the role name to use name_prefix."
  }

  assert {
    condition     = length(aws_datasync_task.this) == 0 && length(aws_datasync_location_s3.source) == 0
    error_message = "Expected no locations or tasks while create_transfers is false."
  }

  assert {
    condition     = toset(keys(output.source_bucket_policies)) == toset(["acp-app-data", "acp-reports"])
    error_message = "Expected one source bucket policy per source bucket."
  }

  assert {
    condition     = output.source_kms_key_policy == null
    error_message = "Expected no KMS key policy when source_kms_key_arns is empty."
  }

  assert {
    condition     = aws_iam_role.this.tags == var.tags
    error_message = "Role tags must match the provided tags map exactly."
  }
}

run "second_apply_creates_tasks" {
  command = plan

  variables {
    create_transfers     = true
    remove_deleted_files = true
    schedule_expression  = "cron(0 2 * * ? *)"
  }

  assert {
    condition     = length(aws_datasync_task.this) == 2
    error_message = "Expected one task per transfer."
  }

  assert {
    condition = alltrue([
      aws_datasync_task.this["app-data"].options[0].transfer_mode == "CHANGED",
      aws_datasync_task.this["app-data"].options[0].preserve_deleted_files == "REMOVE"
    ])
    error_message = "Expected CHANGED transfers that mirror deletes."
  }

  assert {
    condition = alltrue([
      aws_datasync_task.this["app-data"].schedule[0].schedule_expression == "cron(0 2 * * ? *)",
      aws_datasync_task.this["reports"].schedule[0].schedule_expression == "rate(6 hours)"
    ])
    error_message = "Expected the module schedule, overridden per transfer."
  }

  assert {
    condition     = aws_datasync_location_s3.source["reports"].subdirectory == "/2026"
    error_message = "Expected the source subdirectory to be passed through."
  }
}

run "log_level_off_drops_log_group_from_tasks" {
  command = plan

  variables {
    create_transfers = true
    log_level        = "OFF"
  }

  assert {
    condition     = aws_datasync_task.this["app-data"].cloudwatch_log_group_arn == null
    error_message = "Expected no log group on tasks when log_level is OFF."
  }
}

run "kms_key_policy_rendered" {
  command = plan

  variables {
    source_kms_key_arns = ["arn:aws:kms:eu-west-2:111111111111:key/abc"]
  }

  assert {
    condition     = length(data.aws_iam_policy_document.source_kms_key) == 1
    error_message = "Expected a source KMS key policy when source_kms_key_arns is set."
  }
}

run "missing_mandatory_tags" {
  command = plan

  variables {
    tags = { "service-id" = "sv-001" }
  }

  expect_failures = [var.tags]
}

run "remove_deleted_needs_changed_mode" {
  command = plan

  variables {
    transfer_only_changed = false
    remove_deleted_files  = true
  }

  expect_failures = [var.remove_deleted_files]
}

run "creates_log_key_by_default" {
  command = plan

  assert {
    condition     = length(aws_kms_key.logs) == 1 && aws_kms_key.logs[0].enable_key_rotation
    error_message = "Expected the module to create a rotating KMS key for the log group."
  }

  assert {
    condition     = aws_cloudwatch_log_group.this.retention_in_days == 365
    error_message = "Expected logs to be kept for a year by default."
  }
}

run "uses_given_log_key" {
  command = plan

  variables {
    log_kms_key_arn = "arn:aws:kms:eu-west-2:222222222222:key/11111111-2222-3333-4444-555555555555"
  }

  assert {
    condition     = length(aws_kms_key.logs) == 0 && aws_cloudwatch_log_group.this.kms_key_id == var.log_kms_key_arn
    error_message = "Expected the given key on the log group, and no new key."
  }
}

run "invalid_log_retention" {
  command = plan

  variables {
    log_retention_days = 100
  }

  expect_failures = [var.log_retention_days]
}

run "permissions_boundary_on_role" {
  command = plan

  variables {
    permissions_boundary = "arn:aws:iam::222222222222:policy/core-cloud-boundary"
  }

  assert {
    condition     = aws_iam_role.this.permissions_boundary == var.permissions_boundary
    error_message = "Expected the permissions boundary on the DataSync role."
  }
}

run "invalid_permissions_boundary" {
  command = plan

  variables {
    permissions_boundary = "core-cloud-boundary"
  }

  expect_failures = [var.permissions_boundary]
}
