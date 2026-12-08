data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  region     = data.aws_region.current.region
  partition  = data.aws_partition.current.partition

  source_buckets          = distinct([for t in values(var.transfers) : t.source_bucket])
  destination_buckets     = distinct([for t in values(var.transfers) : t.destination_bucket])
  source_bucket_arns      = [for b in local.source_buckets : "arn:${local.partition}:s3:::${b}"]
  destination_bucket_arns = [for b in local.destination_buckets : "arn:${local.partition}:s3:::${b}"]

  bucket_read_actions = [
    "s3:GetBucketLocation",
    "s3:ListBucket",
    "s3:ListBucketMultipartUploads",
  ]
  object_read_actions = [
    "s3:GetObject",
    "s3:GetObjectTagging",
    "s3:GetObjectVersion",
    "s3:GetObjectVersionTagging",
    "s3:ListMultipartUploadParts",
  ]
  object_write_actions = [
    "s3:AbortMultipartUpload",
    "s3:DeleteObject",
    "s3:PutObject",
    "s3:PutObjectTagging",
  ]

  active_transfers = var.create_transfers ? var.transfers : {}

  log_group_name  = "/aws/datasync/${var.name_prefix}"
  log_group_arn   = "arn:${local.partition}:logs:${local.region}:${local.account_id}:log-group:${local.log_group_name}"
  log_kms_key_arn = var.log_kms_key_arn != null ? var.log_kms_key_arn : aws_kms_key.logs[0].arn

  schedules = {
    for k, t in var.transfers :
    k => t.schedule_expression != null ? t.schedule_expression : var.schedule_expression
  }
}

data "aws_iam_policy_document" "log_key" {
  count = var.log_kms_key_arn == null ? 1 : 0

  statement {
    sid       = "AccountAdministration"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid = "CloudWatchLogs"
    actions = [
      "kms:Decrypt*",
      "kms:Describe*",
      "kms:Encrypt*",
      "kms:GenerateDataKey*",
      "kms:ReEncrypt*",
    ]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["logs.${local.region}.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = [local.log_group_arn]
    }
  }
}

resource "aws_kms_key" "logs" {
  count = var.log_kms_key_arn == null ? 1 : 0

  description             = "DataSync task logs for ${var.name_prefix}"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.log_key[0].json
  tags                    = var.tags
}

resource "aws_cloudwatch_log_group" "this" {
  name              = local.log_group_name
  retention_in_days = var.log_retention_days
  kms_key_id        = local.log_kms_key_arn
  tags              = var.tags
}

data "aws_iam_policy_document" "logs" {
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.this.arn}:*"]

    principals {
      type        = "Service"
      identifiers = ["datasync.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:${local.partition}:datasync:${local.region}:${local.account_id}:task/*"]
    }
  }
}

resource "aws_cloudwatch_log_resource_policy" "this" {
  policy_name     = "${var.name_prefix}-datasync"
  policy_document = data.aws_iam_policy_document.logs.json
}

resource "aws_datasync_location_s3" "source" {
  for_each = local.active_transfers

  s3_bucket_arn = "arn:${local.partition}:s3:::${each.value.source_bucket}"
  subdirectory  = each.value.source_subdirectory
  tags          = var.tags

  s3_config {
    bucket_access_role_arn = aws_iam_role.this.arn
  }

  depends_on = [aws_iam_role_policy.access]
}

resource "aws_datasync_location_s3" "destination" {
  for_each = local.active_transfers

  s3_bucket_arn = "arn:${local.partition}:s3:::${each.value.destination_bucket}"
  subdirectory  = each.value.destination_subdirectory
  tags          = var.tags

  s3_config {
    bucket_access_role_arn = aws_iam_role.this.arn
  }

  depends_on = [aws_iam_role_policy.access]
}

resource "aws_datasync_task" "this" {
  for_each = local.active_transfers

  name                     = "${var.name_prefix}-${each.key}"
  source_location_arn      = aws_datasync_location_s3.source[each.key].arn
  destination_location_arn = aws_datasync_location_s3.destination[each.key].arn
  task_mode                = var.task_mode
  cloudwatch_log_group_arn = var.log_level == "OFF" ? null : aws_cloudwatch_log_group.this.arn
  tags                     = var.tags

  options {
    transfer_mode          = var.transfer_only_changed ? "CHANGED" : "ALL"
    verify_mode            = var.verify_mode
    preserve_deleted_files = var.remove_deleted_files ? "REMOVE" : "PRESERVE"
    overwrite_mode         = "ALWAYS"
    object_tags            = "PRESERVE"
    log_level              = var.log_level
    uid                    = "NONE"
    gid                    = "NONE"
    posix_permissions      = "NONE"
    preserve_devices       = "NONE"
  }

  dynamic "schedule" {
    for_each = local.schedules[each.key] == null ? [] : [local.schedules[each.key]]
    content {
      schedule_expression = schedule.value
    }
  }

  depends_on = [aws_cloudwatch_log_resource_policy.this]
}
