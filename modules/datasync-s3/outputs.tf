output "role_arn" {
  description = "ARN of the IAM role DataSync uses to read the source and write the destination"
  value       = aws_iam_role.this.arn
}

output "source_bucket_policies" {
  description = "Bucket policy for each source bucket, keyed by bucket name, for the source account owners to add"
  value       = { for bucket, doc in data.aws_iam_policy_document.source_bucket : bucket => doc.json }
}

output "source_kms_key_policy" {
  description = "Key policy statement for the source KMS keys, for the source account owners to add. Null when source_kms_key_arns is empty"
  value       = try(data.aws_iam_policy_document.source_kms_key[0].json, null)
}

output "task_arns" {
  description = "DataSync task ARNs, keyed by transfer name. Empty until create_transfers is true"
  value       = { for k, t in aws_datasync_task.this : k => t.arn }
}

output "log_group_name" {
  description = "CloudWatch log group for task logs"
  value       = aws_cloudwatch_log_group.this.name
}
