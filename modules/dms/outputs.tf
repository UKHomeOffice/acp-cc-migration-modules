output "replication_config_arn" {
  description = "ARN of the DMS Serverless replication, used to start, stop and monitor it"
  value       = aws_dms_replication_config.this.arn
}

output "security_group_id" {
  description = "Security group DMS connects from. The source side allows its subnets' ranges on the database port"
  value       = aws_security_group.this.id
}

output "secrets_role_arn" {
  description = "IAM role DMS uses to read the endpoint secrets"
  value       = aws_iam_role.secrets.arn
}

output "source_endpoint_arn" {
  description = "ARN of the source endpoint, used to test the connection"
  value       = aws_dms_endpoint.source.endpoint_arn
}

output "target_endpoint_arn" {
  description = "ARN of the target endpoint, used to test the connection"
  value       = aws_dms_endpoint.target.endpoint_arn
}
