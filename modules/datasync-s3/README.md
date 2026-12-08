# datasync-s3

Copies S3 buckets from the source (ACP) account into buckets that already exist
in the target (Core Cloud) account. DataSync runs in the target account and
pulls from the source, so nothing is deployed in the source account apart from
bucket and key policy changes.

Use it in a service repo's `migration` component. Create the destination
buckets in the `service` component, so they survive when the migration is
removed.

## Requirements

| Name | Version |
| --- | --- |
| terraform | >= 1.9.0 |
| aws | >= 6.0.0 |

## Resources

| Name | Created |
| --- | --- |
| `aws_iam_role.this`, `aws_iam_role_policy.access` | always |
| `aws_cloudwatch_log_group.this`, `aws_cloudwatch_log_resource_policy.this` | always |
| `aws_kms_key.logs` | when `log_kms_key_arn` is not set |
| `aws_datasync_location_s3.source`, `aws_datasync_location_s3.destination` | one per transfer, when `create_transfers = true` |
| `aws_datasync_task.this` | one per transfer, when `create_transfers = true` |

## Inputs

| Name | Description | Type | Default | Required |
| --- | --- | --- | --- | :---: |
| `name_prefix` | Prefix for resource names, usually `<service>-<env>` | `string` | n/a | yes |
| `tags` | Tags for all resources. Must contain the eight mandatory Core Cloud keys | `map(string)` | n/a | yes |
| `transfers` | Buckets to copy, keyed by a short name (see below) | `map(object)` | n/a | yes |
| `create_transfers` | Create the locations and tasks. Leave `false` until the source policies are in place | `bool` | `false` | no |
| `permissions_boundary` | ARN of the permissions boundary for every IAM role the module creates. Core Cloud accounts require one | `string` | `null` | no |
| `source_account_id` | Account that owns the source buckets. When set, the role can only read buckets owned by it | `string` | `null` | no |
| `source_policy_principals` | Extra principals for the source bucket policy, such as the role Terraform runs as | `list(string)` | `[]` | no |
| `source_kms_key_arns` | KMS keys that encrypt the source buckets | `list(string)` | `[]` | no |
| `destination_kms_key_arns` | KMS keys that encrypt the destination buckets | `list(string)` | `[]` | no |
| `task_mode` | `ENHANCED` or `BASIC` | `string` | `"ENHANCED"` | no |
| `transfer_only_changed` | `true` copies only new or changed objects (`CHANGED`); `false` copies everything (`ALL`) | `bool` | `true` | no |
| `remove_deleted_files` | Delete destination objects that are no longer in the source. Needs `transfer_only_changed = true` | `bool` | `false` | no |
| `schedule_expression` | Schedule for all tasks, `cron(...)` or `rate(...)` in UTC | `string` | `null` | no |
| `verify_mode` | `ONLY_FILES_TRANSFERRED`, `POINT_IN_TIME_CONSISTENT` or `NONE` | `string` | `"ONLY_FILES_TRANSFERRED"` | no |
| `log_level` | `OFF`, `BASIC` (errors) or `TRANSFER` (every object) | `string` | `"BASIC"` | no |
| `log_retention_days` | Retention of the task log group, in a period CloudWatch Logs accepts | `number` | `365` | no |
| `log_kms_key_arn` | KMS key for the task log group. Its policy must allow `logs.<region>.amazonaws.com`. When not set, the module creates one | `string` | `null` | no |

Each entry in `transfers`:

| Name | Default | Description |
| --- | --- | --- |
| `source_bucket` | required | Bucket name in the source account |
| `destination_bucket` | required | Existing bucket name in the target account |
| `source_subdirectory` | `/` | Prefix to copy from |
| `destination_subdirectory` | `/` | Prefix to copy to |
| `schedule_expression` | none | Overrides `schedule_expression` for this transfer |

## Outputs

| Name | Description |
| --- | --- |
| `role_arn` | IAM role DataSync uses |
| `source_bucket_policies` | Policy for each source bucket, keyed by bucket name, for the source account owners to add |
| `source_kms_key_policy` | Key policy statement for the source KMS keys, or `null` when there are none |
| `task_arns` | Task ARNs keyed by transfer name, empty until `create_transfers = true` |
| `log_group_name` | CloudWatch log group for task logs |

## Usage

```hcl
module "datasync" {
  source = "git::https://github.com/UKHomeOffice/acp-cc-migration-modules.git//modules/datasync-s3?ref=<version>"

  name_prefix       = "orders-dev"
  tags              = var.global_tags
  source_account_id = "111111111111"
  create_transfers  = true

  transfer_only_changed = true
  remove_deleted_files  = true
  schedule_expression   = "cron(0 2 * * ? *)"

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
```

## Rollout

The source buckets must grant access to an IAM role that only exists after the
first apply, so a migration needs two applies.

1. Deploy with `create_transfers = false`. This creates the role and the log
   group.
2. Take the `source_bucket_policies` output from the apply log. The source
   account owners add each statement to the matching bucket's policy. Include
   the role Terraform runs as in `source_policy_principals`, because creating
   a cross-account location checks that role's access too.
3. If a source bucket uses a KMS key, list it in `source_kms_key_arns` and have
   the source account owners add the `source_kms_key_policy` statement to that
   key's policy. Cross-account decryption needs both sides.
4. Deploy again with `create_transfers = true`. This creates the locations and
   tasks, and fails if a source bucket policy is still missing.
5. Tasks run on their schedule. For the final run at cutover, start each task
   by hand with `aws datasync start-task-execution --task-arn <arn>`.

Adding a bucket later follows the same order: add it to `transfers`, deploy,
have the source policy updated, then deploy with the task enabled.

## Schedules

The shortest interval DataSync accepts is one hour. Without a schedule, tasks
only run when started by hand.

| Expression | Runs |
| --- | --- |
| `cron(0 2 * * ? *)` | every day at 02:00 |
| `cron(0 */4 * * ? *)` | every 4 hours |
| `cron(0 20 ? * MON-FRI *)` | weekdays at 20:00 |
| `rate(6 hours)` | every 6 hours |

## Transfer mode

With `transfer_only_changed = true`, each run copies only objects that are new
or different, so the same task can run repeatedly up to cutover.

With `remove_deleted_files = true`, objects deleted from the source are also
deleted from the destination on the next run. Anything in the destination
prefix that is not in the source is removed, including objects written there
directly. On a versioned destination bucket the deletes leave delete markers.

## Removal

After cutover, set `create_transfers = false` and deploy to remove the tasks,
then remove the module and deploy again. Ask the source account owners to take
the statements out of their bucket and key policies. A log key the module created
is deleted after a 7-day waiting period.
