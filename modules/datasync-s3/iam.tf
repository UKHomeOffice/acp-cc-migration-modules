data "aws_iam_policy_document" "assume" {
  statement {
    actions = ["sts:AssumeRole"]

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
      values   = ["arn:${local.partition}:datasync:${local.region}:${local.account_id}:*"]
    }
  }
}

resource "aws_iam_role" "this" {
  name                 = "${var.name_prefix}-datasync-s3"
  assume_role_policy   = data.aws_iam_policy_document.assume.json
  permissions_boundary = var.permissions_boundary
  tags                 = var.tags
}

data "aws_iam_policy_document" "access" {
  statement {
    sid       = "SourceBuckets"
    actions   = local.bucket_read_actions
    resources = local.source_bucket_arns

    dynamic "condition" {
      for_each = var.source_account_id == null ? [] : [var.source_account_id]
      content {
        test     = "StringEquals"
        variable = "s3:ResourceAccount"
        values   = [condition.value]
      }
    }
  }

  statement {
    sid       = "SourceObjects"
    actions   = local.object_read_actions
    resources = [for arn in local.source_bucket_arns : "${arn}/*"]

    dynamic "condition" {
      for_each = var.source_account_id == null ? [] : [var.source_account_id]
      content {
        test     = "StringEquals"
        variable = "s3:ResourceAccount"
        values   = [condition.value]
      }
    }
  }

  statement {
    sid       = "DestinationBuckets"
    actions   = local.bucket_read_actions
    resources = local.destination_bucket_arns
  }

  statement {
    sid       = "DestinationObjects"
    actions   = concat(local.object_read_actions, local.object_write_actions)
    resources = [for arn in local.destination_bucket_arns : "${arn}/*"]
  }

  dynamic "statement" {
    for_each = length(var.source_kms_key_arns) > 0 ? [1] : []
    content {
      sid       = "SourceKeys"
      actions   = ["kms:Decrypt", "kms:DescribeKey"]
      resources = var.source_kms_key_arns
    }
  }

  dynamic "statement" {
    for_each = length(var.destination_kms_key_arns) > 0 ? [1] : []
    content {
      sid       = "DestinationKeys"
      actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey"]
      resources = var.destination_kms_key_arns
    }
  }
}

resource "aws_iam_role_policy" "access" {
  name   = "s3-access"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.access.json
}

# Rendered for the source account; not applied here.
data "aws_iam_policy_document" "source_bucket" {
  for_each = toset(local.source_buckets)

  statement {
    sid       = "DataSyncMigrationBucket"
    actions   = local.bucket_read_actions
    resources = ["arn:${local.partition}:s3:::${each.value}"]

    principals {
      type        = "AWS"
      identifiers = concat([aws_iam_role.this.arn], var.source_policy_principals)
    }
  }

  statement {
    sid       = "DataSyncMigrationObjects"
    actions   = local.object_read_actions
    resources = ["arn:${local.partition}:s3:::${each.value}/*"]

    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.this.arn]
    }
  }
}

# Rendered for the source account; not applied here.
data "aws_iam_policy_document" "source_kms_key" {
  count = length(var.source_kms_key_arns) > 0 ? 1 : 0

  statement {
    sid       = "DataSyncMigrationDecrypt"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.this.arn]
    }
  }
}
