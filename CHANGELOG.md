All notable changes to this project will be documented in this file.

Semantic versioning (https://semver.org/) applies to every release.

### [Unreleased]

- `datasync-s3`: first version, ported from the `acp-cc-migration` prototype.
  - Required `tags` with the eight mandatory Core Cloud keys.
  - Descriptions and validation on every variable.
  - `source_kms_key_arns` and `destination_kms_key_arns` for encrypted buckets,
    with a rendered key policy statement for the source account.
  - `terraform test` coverage with a mocked AWS provider.
- `dms`: first version, based on the aftc DMS Serverless setup.
  - Uses an existing target database, security group and secrets owned by the
    service; adds one ingress rule to the target security group.
  - Schemas list or full table mappings, validation on by default.
  - Optional account-wide DMS roles and CA certificate.
