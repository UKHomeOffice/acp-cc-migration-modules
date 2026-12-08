data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  region      = data.aws_region.current.region
  partition   = data.aws_partition.current.partition
  kms_key_arn = var.kms_key_arn != null ? var.kms_key_arn : aws_kms_key.this[0].arn

  generated_table_mappings = jsonencode({
    rules = [
      for i, schema in var.schemas : {
        "rule-type"      = "selection"
        "rule-id"        = tostring(i + 1)
        "rule-name"      = "include-${i + 1}"
        "object-locator" = { "schema-name" = schema, "table-name" = "%" }
        "rule-action"    = "include"
      }
    ]
  })

  table_mappings = var.table_mappings != null ? var.table_mappings : local.generated_table_mappings

  replication_settings = jsonencode({
    Logging            = { EnableLogging = true }
    FullLoadSettings   = { TargetTablePrepMode = var.target_table_prep_mode }
    ValidationSettings = { EnableValidation = var.enable_validation }
  })
}

data "aws_iam_policy_document" "key" {
  count = var.kms_key_arn == null ? 1 : 0

  statement {
    sid       = "AccountAdministration"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }
}

resource "aws_kms_key" "this" {
  count = var.kms_key_arn == null ? 1 : 0

  description             = "DMS replication for ${var.name_prefix}"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.key[0].json
  tags                    = var.tags
}

resource "aws_security_group" "this" {
  name        = "${var.name_prefix}-dms"
  description = "DMS replication for ${var.name_prefix}"
  vpc_id      = var.vpc_id
  tags        = var.tags
}

resource "aws_vpc_security_group_egress_rule" "source" {
  for_each = toset(var.source_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "Source database"
  ip_protocol       = "tcp"
  from_port         = var.source_port
  to_port           = var.source_port
  cidr_ipv4         = each.value
  tags              = var.tags
}

resource "aws_vpc_security_group_egress_rule" "target" {
  security_group_id            = aws_security_group.this.id
  description                  = "Target database"
  ip_protocol                  = "tcp"
  from_port                    = var.target_port
  to_port                      = var.target_port
  referenced_security_group_id = var.target_security_group_id
  tags                         = var.tags
}

resource "aws_vpc_security_group_egress_rule" "aws_services" {
  for_each = toset(var.aws_service_cidr_blocks)

  security_group_id = aws_security_group.this.id
  description       = "AWS services"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
  tags              = var.tags
}

resource "aws_vpc_security_group_ingress_rule" "target_from_dms" {
  security_group_id            = var.target_security_group_id
  description                  = "DMS replication for ${var.name_prefix}"
  ip_protocol                  = "tcp"
  from_port                    = var.target_port
  to_port                      = var.target_port
  referenced_security_group_id = aws_security_group.this.id
  tags                         = var.tags
}

resource "aws_dms_replication_subnet_group" "this" {
  replication_subnet_group_id          = "${var.name_prefix}-dms"
  replication_subnet_group_description = "DMS replication for ${var.name_prefix}"
  subnet_ids                           = var.subnet_ids
  tags                                 = var.tags

  depends_on = [aws_iam_role_policy_attachment.dms_vpc]
}

resource "aws_dms_certificate" "this" {
  count = var.ca_certificate_pem == null ? 0 : 1

  certificate_id  = "${var.name_prefix}-dms-ca"
  certificate_pem = var.ca_certificate_pem
  tags            = var.tags
}

resource "aws_dms_endpoint" "source" {
  endpoint_id                     = "${var.name_prefix}-source"
  endpoint_type                   = "source"
  engine_name                     = var.engine_name
  database_name                   = var.source_database_name
  ssl_mode                        = var.ssl_mode
  certificate_arn                 = try(aws_dms_certificate.this[0].certificate_arn, null)
  secrets_manager_arn             = var.source_secret_arn
  secrets_manager_access_role_arn = aws_iam_role.secrets.arn
  kms_key_arn                     = local.kms_key_arn
  tags                            = var.tags

  depends_on = [aws_iam_role_policy.secrets]
}

resource "aws_dms_endpoint" "target" {
  endpoint_id                     = "${var.name_prefix}-target"
  endpoint_type                   = "target"
  engine_name                     = var.engine_name
  database_name                   = var.target_database_name
  ssl_mode                        = var.ssl_mode
  certificate_arn                 = try(aws_dms_certificate.this[0].certificate_arn, null)
  secrets_manager_arn             = var.target_secret_arn
  secrets_manager_access_role_arn = aws_iam_role.secrets.arn
  kms_key_arn                     = local.kms_key_arn
  tags                            = var.tags

  depends_on = [aws_iam_role_policy.secrets]
}

resource "aws_dms_replication_config" "this" {
  replication_config_identifier = var.name_prefix
  replication_type              = var.replication_type
  source_endpoint_arn           = aws_dms_endpoint.source.endpoint_arn
  target_endpoint_arn           = aws_dms_endpoint.target.endpoint_arn
  table_mappings                = local.table_mappings
  replication_settings          = local.replication_settings
  start_replication             = var.start_replication
  tags                          = var.tags

  compute_config {
    replication_subnet_group_id = aws_dms_replication_subnet_group.this.replication_subnet_group_id
    vpc_security_group_ids      = [aws_security_group.this.id]
    min_capacity_units          = var.min_capacity_units
    max_capacity_units          = var.max_capacity_units
    multi_az                    = var.multi_az
    kms_key_id                  = local.kms_key_arn
  }

  depends_on = [aws_iam_role_policy_attachment.dms_cloudwatch_logs]

  lifecycle {
    precondition {
      condition     = var.table_mappings != null || length(var.schemas) > 0
      error_message = "Set schemas or table_mappings, so DMS knows what to copy."
    }
  }
}
