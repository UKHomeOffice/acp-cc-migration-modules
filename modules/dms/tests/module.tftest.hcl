mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "eu-west-2"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition = "aws"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "222222222222"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::222222222222:role/svc-dev-dms-secrets"
    }
  }

  mock_resource "aws_dms_endpoint" {
    defaults = {
      endpoint_arn = "arn:aws:dms:eu-west-2:222222222222:endpoint:EXAMPLE"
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

  source_secret_arn        = "arn:aws:secretsmanager:eu-west-2:222222222222:secret:svc/dev/acp-source-AbCdEf"
  target_secret_arn        = "arn:aws:secretsmanager:eu-west-2:222222222222:secret:svc/dev/target-AbCdEf"
  vpc_id                   = "vpc-0123456789abcdef0"
  subnet_ids               = ["subnet-aaaa1111", "subnet-bbbb2222"]
  source_cidr_blocks       = ["10.250.26.0/25", "10.250.29.0/25"]
  target_security_group_id = "sg-0123456789abcdef0"
  schemas                  = ["orders", "reference"]
}

run "defaults" {
  command = plan

  assert {
    condition = alltrue([
      aws_dms_replication_config.this.replication_type == "full-load-and-cdc",
      aws_dms_replication_config.this.start_replication == false,
      aws_dms_endpoint.source.ssl_mode == "require",
      aws_dms_endpoint.target.ssl_mode == "require"
    ])
    error_message = "Expected a stopped full-load-and-cdc replication with SSL required."
  }

  assert {
    condition = [
      for r in jsondecode(aws_dms_replication_config.this.table_mappings).rules : r["object-locator"]["schema-name"]
    ] == ["orders", "reference"]
    error_message = "Expected one selection rule per schema, in order."
  }

  assert {
    condition = alltrue([
      jsondecode(aws_dms_replication_config.this.replication_settings).ValidationSettings.EnableValidation,
      jsondecode(aws_dms_replication_config.this.replication_settings).FullLoadSettings.TargetTablePrepMode == "TRUNCATE_BEFORE_LOAD"
    ])
    error_message = "Expected validation on and target tables truncated before load."
  }

  assert {
    condition     = length(aws_vpc_security_group_egress_rule.source) == 2
    error_message = "Expected one egress rule per source CIDR block."
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.target_from_dms.security_group_id == var.target_security_group_id
    error_message = "Expected the ingress rule on the target database's security group."
  }

  assert {
    condition     = length(aws_iam_role.dms_vpc) == 1 && aws_iam_role.dms_vpc[0].name == "dms-vpc-role"
    error_message = "Expected the account-wide DMS roles by default."
  }

  assert {
    condition     = length(aws_dms_certificate.this) == 0
    error_message = "Expected no certificate unless a CA bundle is given."
  }

  assert {
    condition     = aws_security_group.this.tags == var.tags
    error_message = "Security group tags must match the provided tags map exactly."
  }
}

run "existing_service_roles_and_ca" {
  command = plan

  variables {
    create_service_roles = false
    ssl_mode             = "verify-full"
    ca_certificate_pem   = "-----BEGIN CERTIFICATE-----\nexample\n-----END CERTIFICATE-----\n"
  }

  assert {
    condition     = length(aws_iam_role.dms_vpc) == 0 && length(aws_iam_role.dms_cloudwatch_logs) == 0
    error_message = "Expected no account-wide roles when create_service_roles is false."
  }

  assert {
    condition     = length(aws_dms_certificate.this) == 1
    error_message = "Expected a DMS certificate when a CA bundle is given."
  }
}

run "custom_table_mappings_win" {
  command = plan

  variables {
    schemas        = []
    table_mappings = "{\"rules\":[{\"rule-type\":\"selection\",\"rule-id\":\"1\",\"rule-name\":\"one-table\",\"object-locator\":{\"schema-name\":\"orders\",\"table-name\":\"items\"},\"rule-action\":\"include\"}]}"
  }

  assert {
    condition     = jsondecode(aws_dms_replication_config.this.table_mappings).rules[0]["object-locator"]["table-name"] == "items"
    error_message = "Expected table_mappings to be used as given."
  }
}

run "nothing_to_copy" {
  command = plan

  variables {
    schemas = []
  }

  expect_failures = [aws_dms_replication_config.this]
}

run "missing_mandatory_tags" {
  command = plan

  variables {
    tags = { "service-id" = "sv-001" }
  }

  expect_failures = [var.tags]
}

run "capacity_range" {
  command = plan

  variables {
    min_capacity_units = 16
    max_capacity_units = 4
  }

  expect_failures = [var.max_capacity_units]
}

run "bad_name_prefix" {
  command = plan

  variables {
    name_prefix = "1svc--dev"
  }

  expect_failures = [var.name_prefix]
}

run "creates_kms_key_by_default" {
  command = plan

  assert {
    condition     = length(aws_kms_key.this) == 1 && aws_kms_key.this[0].enable_key_rotation
    error_message = "Expected the module to create a rotating KMS key when kms_key_arn is not set."
  }
}

run "uses_given_kms_key" {
  command = plan

  variables {
    kms_key_arn = "arn:aws:kms:eu-west-2:222222222222:key/11111111-2222-3333-4444-555555555555"
  }

  assert {
    condition = alltrue([
      length(aws_kms_key.this) == 0,
      aws_dms_endpoint.source.kms_key_arn == var.kms_key_arn,
      aws_dms_endpoint.target.kms_key_arn == var.kms_key_arn,
      aws_dms_replication_config.this.compute_config[0].kms_key_id == var.kms_key_arn
    ])
    error_message = "Expected the given key on both endpoints and the replication, and no new key."
  }
}

run "permissions_boundary_on_every_role" {
  command = plan

  variables {
    permissions_boundary = "arn:aws:iam::222222222222:policy/core-cloud-boundary"
  }

  assert {
    condition = alltrue([
      aws_iam_role.secrets.permissions_boundary == var.permissions_boundary,
      aws_iam_role.dms_vpc[0].permissions_boundary == var.permissions_boundary,
      aws_iam_role.dms_cloudwatch_logs[0].permissions_boundary == var.permissions_boundary
    ])
    error_message = "Expected the permissions boundary on every role the module creates."
  }
}
