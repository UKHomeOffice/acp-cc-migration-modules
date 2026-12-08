# dms

Copies a database from the source (ACP) into a database that already exists in
the target (Core Cloud) account, with AWS DMS Serverless. DMS runs in the
target account and connects out to the source, so nothing is deployed in the
source account.

Use it in a service repo's `migration` component. Create the target database,
its security group and its credentials secret in the `service` component, so
they survive when the migration is removed.

## Requirements

| Name | Version |
| --- | --- |
| terraform | >= 1.9.0 |
| aws | >= 6.0.0 |

## Resources

| Name | Created |
| --- | --- |
| `aws_dms_replication_config.this` | always: the serverless replication |
| `aws_dms_endpoint.source`, `aws_dms_endpoint.target` | always |
| `aws_dms_replication_subnet_group.this` | always |
| `aws_security_group.this` and its egress rules | always |
| `aws_vpc_security_group_ingress_rule.target_from_dms` | always: one rule on the target database's security group |
| `aws_iam_role.secrets`, `aws_iam_role_policy.secrets` | always: lets DMS read the two secrets |
| `aws_kms_key.this` | when `kms_key_arn` is not set: encrypts the endpoints and the replication's storage |
| `aws_dms_certificate.this` | when `ca_certificate_pem` is set |
| `dms-vpc-role`, `dms-cloudwatch-logs-role` | when `create_service_roles = true` |

## Inputs

| Name | Description | Type | Default | Required |
| --- | --- | --- | --- | :---: |
| `name_prefix` | Prefix for resource names, usually `<service>-<env>`. Starts with a letter | `string` | n/a | yes |
| `tags` | Tags for all resources. Must contain the eight mandatory Core Cloud keys | `map(string)` | n/a | yes |
| `permissions_boundary` | ARN of the permissions boundary for every IAM role the module creates. Core Cloud accounts require one | `string` | `null` | no |
| `source_secret_arn` | Secret with the source connection (see [Secrets](#secrets)) | `string` | n/a | yes |
| `target_secret_arn` | Secret with the target connection | `string` | n/a | yes |
| `vpc_id` | VPC that DMS runs in | `string` | n/a | yes |
| `subnet_ids` | Private subnets, in at least two availability zones | `list(string)` | n/a | yes |
| `source_cidr_blocks` | Network ranges of the source database | `list(string)` | n/a | yes |
| `target_security_group_id` | Security group of the target database | `string` | n/a | yes |
| `schemas` | Schemas to copy, every table in each | `list(string)` | `[]` | one of these two |
| `table_mappings` | Full DMS table mappings JSON, used instead of `schemas` | `string` | `null` | one of these two |
| `engine_name` | `mysql`, `mariadb`, `aurora`, `postgres` or `aurora-postgresql` | `string` | `"mysql"` | no |
| `source_database_name`, `target_database_name` | Database names. Required for PostgreSQL engines | `string` | `null` | no |
| `source_port`, `target_port` | Database ports | `number` | `3306` | no |
| `secrets_kms_key_arns` | Customer-managed KMS keys that encrypt the secrets | `list(string)` | `[]` | no |
| `kms_key_arn` | KMS key for the endpoints and the replication's storage. When not set, the module creates one | `string` | `null` | no |
| `ssl_mode` | `none`, `require`, `verify-ca` or `verify-full` | `string` | `"require"` | no |
| `ca_certificate_pem` | CA bundle for `verify-ca` or `verify-full` | `string` | `null` | no |
| `aws_service_cidr_blocks` | Ranges DMS reaches AWS services through on 443, such as VPC endpoints | `list(string)` | `[]` | no |
| `replication_type` | `full-load`, `cdc` or `full-load-and-cdc` | `string` | `"full-load-and-cdc"` | no |
| `target_table_prep_mode` | `DO_NOTHING`, `TRUNCATE_BEFORE_LOAD` or `DROP_AND_CREATE` | `string` | `"TRUNCATE_BEFORE_LOAD"` | no |
| `enable_validation` | Compare source and target rows after copying | `bool` | `true` | no |
| `min_capacity_units`, `max_capacity_units` | DMS capacity range | `number` | `2`, `16` | no |
| `multi_az` | Run in two availability zones | `bool` | `false` | no |
| `start_replication` | Start the replication on apply | `bool` | `false` | no |
| `create_service_roles` | Create the account-wide DMS roles | `bool` | `true` | no |

## Outputs

| Name | Description |
| --- | --- |
| `replication_config_arn` | The replication, used to start, stop and monitor it |
| `security_group_id` | Security group DMS connects from |
| `secrets_role_arn` | Role DMS uses to read the secrets |
| `source_endpoint_arn`, `target_endpoint_arn` | Endpoints, used to test the connections |

## Usage

```hcl
module "dms" {
  source = "git::https://github.com/UKHomeOffice/acp-cc-migration-modules.git//modules/dms?ref=<version>"

  name_prefix = "orders-dev"
  tags        = var.global_tags

  source_secret_arn = "arn:aws:secretsmanager:eu-west-2:222222222222:secret:orders/dev/acp-source-AbCdEf"
  target_secret_arn = data.aws_secretsmanager_secret.target.arn

  vpc_id                   = data.aws_vpc.this.id
  subnet_ids               = data.aws_subnets.private.ids
  source_cidr_blocks       = ["10.250.26.0/25"]
  target_security_group_id = data.aws_security_group.database.id
  aws_service_cidr_blocks  = ["10.252.80.0/21"]

  schemas = ["orders", "reference"]
}
```

## Secrets

Each secret holds one database connection as JSON:

```json
{
  "username": "dms_user",
  "password": "...",
  "host": "orders.example.eu-west-2.rds.amazonaws.com",
  "port": 3306
}
```

The source secret holds the credentials ACP gives you for its database. Create
it outside Terraform so the password is never in state, then pass its ARN.

## Rollout

1. Create the target database, its security group and the target secret in
   the `service` component, and create the schema in the target database.
2. Ask ACP to allow the DMS subnets' ranges to reach the source database, and
   for a database user with the read permissions DMS needs. For
   `full-load-and-cdc` on MySQL, that user also needs binary log access and
   the source must keep binary logs in `ROW` format.
3. Deploy the module with `start_replication = false`.
4. Test both endpoints from the DMS console, or with
   `aws dms test-connection`.
5. Start the replication, either by hand or by setting
   `start_replication = true` and deploying.

With `full-load-and-cdc`, DMS keeps copying changes after the full load. At
cutover, stop writes on the source, wait for the remaining changes to arrive,
then stop the replication.

## Validation

With `enable_validation = true`, DMS compares source and target rows after
copying and reports mismatches per table in the console and in its logs. Use
those results for the Validate stage before cutover.

## Removal

After cutover, stop the replication, remove the module and deploy. This
removes the endpoints, the security group and its rule on the target database,
and, if this module created them, the account-wide DMS roles. Ask ACP to
remove the access they granted. A KMS key the module created is deleted after
a 7-day waiting period.
