# ACP to Core Cloud migration modules

Terraform modules for moving data from ACP to Core Cloud. They are temporary:
a service uses them during its migration and removes them after cutover.

Lasting infrastructure comes from Core Cloud's own module repos, not from here.

## Modules

| Module | Moves |
| --- | --- |
| [datasync-s3](modules/datasync-s3) | S3 buckets, with AWS DataSync |
| [dms](modules/dms) | Databases, with AWS DMS Serverless |

## Using a module

Call it from the `migration` component of a service repo, pinned to a release:

```hcl
module "datasync" {
  source = "git::https://github.com/<org>/acp-cc-migration-modules.git//modules/datasync-s3?ref=<version>"
  # ...
}
```

A release covers every module in the repo. Check the [changelog](CHANGELOG.md)
before moving to a new version.

## Conventions

These follow Core Cloud's module repos, such as `core-cloud-sqs-tf-module`.

- Every module takes a required `tags` map with the eight mandatory keys:
  `account-code`, `cost-centre`, `portfolio-id`, `project-id`, `service-id`,
  `environment-type`, `owner-business`, `budget-holder`.
- Every variable and output has a description.
- Modules set the lowest Terraform and AWS provider versions they need.
- Each module has `terraform test` files under `tests/` that use a mocked AWS
  provider, so they run without credentials.

## Adding a module

1. Create `modules/<name>/` with `main.tf`, `variables.tf`, `outputs.tf`,
   `versions.tf`, `README.md` and `tests/module.tftest.hcl`.
2. Add the module to the matrix in
   [.github/workflows/pull-request-sast.yaml](.github/workflows/pull-request-sast.yaml)
   and to the table above.
3. Add an entry to the [changelog](CHANGELOG.md).

## Checks and releases

Every pull request runs `terraform test`, `validate`, `fmt`, TFLint, Checkov
and SonarQube for each module, using Core Cloud's shared actions.

Label each pull request `major`, `minor` or `patch`. Merging it to `main` tags
the repo with the next version. Label it `skip-release` to merge without a
release.

To run the checks locally from a module folder:

```sh
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
terraform test
```
