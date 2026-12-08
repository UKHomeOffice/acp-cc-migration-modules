All notable changes to this project will be documented in this file.

Semantic versioning (https://semver.org/) applies to every release.

### [Unreleased]

### [0.2.0] 2026-12-08

- `datasync-s3` and `dms`: optional `permissions_boundary`, set on every IAM
  role the modules create. Core Cloud accounts require a permissions boundary
  on roles that tenants create.

### [0.1.0] 2026-12-08

First release.

- `datasync-s3`: first version, ported from the `acp-cc-migration` prototype.
  - Required `tags` with the eight mandatory Core Cloud keys.
  - Descriptions and validation on every variable.
  - `source_kms_key_arns` and `destination_kms_key_arns` for encrypted buckets,
    with a rendered key policy statement for the source account.
  - `terraform test` coverage with a mocked AWS provider.
  - Task logs encrypted with a KMS key, created by the module unless
    `log_kms_key_arn` is given, and kept for 365 days by default.
- `dms`: first version, based on the aftc DMS Serverless setup.
  - Uses an existing target database, security group and secrets owned by the
    service; adds one ingress rule to the target security group.
  - Schemas list or full table mappings, validation on by default.
  - Optional account-wide DMS roles and CA certificate.
  - Endpoints and replication storage encrypted with a KMS key, created by the
    module unless `kms_key_arn` is given.
- SonarQube runs only when the repo is in the Home-Office-Digital
  organisation, the only one where Core Cloud offers it.
