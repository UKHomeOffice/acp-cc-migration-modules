# ACP to Core Cloud migration modules

Terraform modules for moving data from ACP to Core Cloud. They are temporary:
a service uses them during its migration and removes them after cutover.

Lasting infrastructure comes from Core Cloud's own module repos, not from here.
Where Core Cloud has no module for something a service needs, we build one in
their pattern and offer it to them (see
[Building a module for Core Cloud](#building-a-module-for-core-cloud)).

## Contents

- [Modules](#modules)
- [Using a module](#using-a-module)
- [Repository layout](#repository-layout)
- [Module standards](#module-standards)
- [Adding a module](#adding-a-module)
- [Testing](#testing)
- [Pull requests and releases](#pull-requests-and-releases)
- [Building a module for Core Cloud](#building-a-module-for-core-cloud)
- [Checklist](#checklist)

## Modules

| Module | Moves |
| --- | --- |
| [datasync-s3](modules/datasync-s3) | S3 buckets, with AWS DataSync |
| [dms](modules/dms) | Databases, with AWS DMS Serverless |

## Using a module

Call a module from the `migration` component of a service repo, pinned to a
release tag:

```hcl
module "datasync" {
  source = "git::https://github.com/UKHomeOffice/acp-cc-migration-modules.git//modules/datasync-s3?ref=<version>"

  name_prefix = "${var.service_name}-${var.environment}"
  tags        = var.global_tags
  # ...
}
```

- Always pin `ref` to a release tag, never to `main` or a branch.
- A release covers every module in the repo. Read the
  [changelog](CHANGELOG.md) before moving to a new version.
- Pass the pipeline's `global_tags` straight into `tags`.
- Each module's README lists its inputs, outputs and rollout steps.

The service template repo already calls every module here from its
`migration` component, switched off by default.

## Repository layout

```text
modules/
  <name>/
    main.tf          resources
    iam.tf           IAM roles and policies, when there are several
    variables.tf     every input, with description and validation
    outputs.tf       every output, with description
    versions.tf      lowest Terraform and provider versions
    README.md        what it does, inputs, outputs, rollout, removal
    tests/
      module.tftest.hcl
.github/workflows/
  pull-request-sast.yaml                 checks, once per module
  pull-request-semver-label-check.yaml   requires a release label
  pull-request-semver-tag-merge.yaml     tags a release on merge
CHANGELOG.md
CODEOWNERS
```

## Module standards

These match Core Cloud's own module repos, such as
[`core-cloud-sqs-tf-module`](https://github.com/Home-Office-Digital/core-cloud-sqs-tf-module),
and the requirements of their pipeline,
[`core-cloud-workflow-terraform-actions`](https://github.com/Home-Office-Digital/core-cloud-workflow-terraform-actions).
Following them means a module can move to Core Cloud's organisation without
changes, and Core Cloud reviewers see what they expect.

### Required by Core Cloud

**Mandatory tags.** Every module takes a required `tags` variable and applies
it to every resource that supports tags. It must reject a map that is missing
any of the eight mandatory keys:

```hcl
variable "tags" {
  description = "Tags to be applied to resources"
  type        = map(string)

  validation {
    condition = alltrue([
      contains(keys(var.tags), "account-code"),
      contains(keys(var.tags), "cost-centre"),
      contains(keys(var.tags), "portfolio-id"),
      contains(keys(var.tags), "project-id"),
      contains(keys(var.tags), "service-id"),
      contains(keys(var.tags), "environment-type"),
      contains(keys(var.tags), "owner-business"),
      contains(keys(var.tags), "budget-holder")
    ])
    error_message = "Tags must include all mandatory fields."
  }
}
```

Do not give `tags` a default, and do not add or rename tags inside the module.
The pipeline supplies them from the service repo's `GLOBAL_TAGS` variable.

**Version limits.** `versions.tf` sets the lowest Terraform and AWS provider
versions the module needs, with `>=`, never an exact version or an upper
limit. Service repos choose the exact versions. Raise the lower limit only
when the module uses a newer feature, and check the tests still pass on the
lowest version (see [Testing](#testing)).

**Tests without credentials.** Every module has `terraform test` files under
`tests/` that use `mock_provider "aws"`, so they run in CI with no AWS access.

**Checks on every pull request.** `terraform fmt`, `terraform validate`,
`terraform test`, TFLint and Checkov, using Core Cloud's shared actions pinned
to a release. Checkov uses Core Cloud's own policies as well, so fix its
findings rather than skipping them. SonarQube is only available in the
Home-Office-Digital organisation, so the job is skipped while this repo is in
`UKHomeOffice`.

**Semantic versions.** Releases are tagged from pull request labels (see
[Pull requests and releases](#pull-requests-and-releases)).

### How we write modules

**Inputs**

- Every variable has a `description` and a `type`.
- Validate anything with a fixed set of values or a format, such as engine
  names, modes, ARNs and CIDR blocks, so mistakes fail at plan, not at apply.
- Give a default only when one value suits most services. Required inputs are
  better than a guessed default.
- Use `name_prefix` (usually `<service>-<env>`) for resource names, and
  validate it against the strictest naming rule of the resources it names.
- Use `null` for "not set", not empty strings.

**Outputs**

- Every output has a `description`.
- Output anything another team needs to act on, such as policy statements ACP
  must apply, and say in the description who uses it.
- Never output secrets.

**Resources**

- No `provider`, `backend` or `terraform { cloud }` blocks. The service repo
  owns those.
- No hard-coded account IDs, regions or partitions. Read them from
  `aws_caller_identity`, `aws_region` and `aws_partition`.
- Read infrastructure the module does not own (VPCs, subnets, hosted zones,
  databases) through inputs or data sources. Never manage it.
- IAM follows least privilege: give each permission statement a `sid`, scope
  `resources` to what the module created or was given, and add conditions
  such as `aws:SourceAccount` to trust policies where the AWS service
  supports them.
- Encrypt by default, and accept customer-managed KMS keys as inputs.
- Use `count` or `for_each` for optional parts, switched by clearly named
  inputs.
- Comments only where the code cannot explain itself, such as a limit imposed
  by AWS.

**Rules for temporary migration modules**

These apply to the modules in this repo, on top of the standards above.

- **Create nothing the service keeps.** Destination buckets, databases, KMS
  keys and their security groups belong to the service's `service` component.
  A migration module takes them as inputs.
- **Clean up completely.** Removing the module must remove everything it
  created, including any rule it added to a resource the service owns.
- **Make the other side's work explicit.** If ACP has to change something,
  output it in a form they can apply, and list it in the README.
- **Support the Validate stage.** Turn on the checks the AWS service offers by
  default, and explain in the README how to read their results.
- **Document removal.** Every README ends with a Removal section.

### README for each module

Each module's README has these sections, in this order:

1. What the module does, in two or three sentences, and which component of a
   service repo calls it.
2. Requirements: lowest Terraform and AWS provider versions.
3. Resources: what it creates, and when.
4. Inputs: a table of name, description, type, default and required.
5. Outputs: a table of name and description.
6. Usage: a complete example call.
7. Rollout: the steps in order, including anything another team must do.
8. Removal.

## Adding a module

1. Agree the module with the team first, in an issue or a message, and check
   it is temporary. Lasting infrastructure belongs in a Core Cloud module.
2. Create `modules/<name>/`, copying the layout of an existing module.
   `<name>` is lowercase with hyphens, named after what it moves or the AWS
   service it uses.
3. Write `variables.tf` with `name_prefix` and the mandatory `tags` variable
   first, then the module's own inputs.
4. Write the resources, `outputs.tf` and `versions.tf`.
5. Write `tests/module.tftest.hcl` (see [Testing](#testing)).
6. Write the module's `README.md` in the order above.
7. Add the module to:
   - the `module` matrix in
     [.github/workflows/pull-request-sast.yaml](.github/workflows/pull-request-sast.yaml)
   - the [Modules](#modules) table in this README
   - the [changelog](CHANGELOG.md), under `[Unreleased]`
8. Wire it into the service template's `migration` component, switched off by
   default, with a commented example in `environments/development/main.tfvars`
   and a component test.
9. Open a pull request with a `minor` label.

## Testing

Run these from the module's folder:

```sh
terraform init -backend=false
terraform fmt -check -recursive
terraform validate
terraform test
```

Run the tests on the lowest Terraform version in `versions.tf` as well as the
latest. With `tfenv`:

```sh
TFENV_TERRAFORM_VERSION=1.9.8 terraform init -backend=false
TFENV_TERRAFORM_VERSION=1.9.8 terraform test
```

What the tests should cover:

- The default case: the resources are created with the expected names, tags
  and settings.
- Each optional part, switched on and off.
- Each validation rule, with `expect_failures` on an invalid input.
  Always include a missing mandatory tag.
- Any value another team relies on, such as a rendered policy.

Tips for mocked tests:

- Use `command = plan`. Mocked applies need valid-looking values for every
  generated ARN, which is rarely worth it.
- Mocked values are random strings. Where the provider checks a format at plan
  time, set a default with `mock_data` or `mock_resource`, for example a JSON
  document for `aws_iam_policy_document`, an ARN for `aws_iam_role`, or
  `aws` for `aws_partition`.
- A value that is unknown until apply cannot be asserted at plan. Assert on
  something known instead, such as the number of resources.

## Pull requests and releases

- Branch from `main`, and keep a pull request to one change.
- Write commit messages and pull request titles in the imperative, such as
  "Add dms module".
- Label every pull request with one of:

  | Label | Use for |
  | --- | --- |
  | `major` | A change that breaks existing callers: a removed or renamed input, a changed default that changes behaviour, or a raised version limit |
  | `minor` | A new module, or a new optional input or output |
  | `patch` | A fix that changes nothing callers depend on |
  | `skip-release` | Documentation or CI only, with no release |

- Merging to `main` tags the repo with the next version.
- Move the changelog's `[Unreleased]` entries under the new version number in
  the same pull request.
- A `major` release needs a note in the changelog telling callers what to
  change.

### Signed commits

`main` only accepts signed commits, and cannot be pushed to directly or
deleted. Core Cloud's Home-Office-Digital organisation requires signed
commits, so signing here keeps this repo ready to move there.

Set up signing once, with the SSH key you already use for GitHub:

```sh
git config --global gpg.format ssh
git config --global user.signingkey ~/.ssh/id_ed25519.pub
git config --global commit.gpgsign true
git config --global tag.gpgsign true
```

Then add the same public key to GitHub as a **Signing key**, under
Settings → SSH and GPG keys → New SSH key. A key added only for
authentication does not count. Signed commits show as **Verified** on GitHub.

Merge pull requests with **Merge** or **Squash**, which GitHub signs.
**Rebase** is refused, because the rebased commits would be unsigned.

Commits from before this rule are unsigned. Core Cloud can turn their rules
off while a repo moves, so these older commits do not block a move.

## Building a module for Core Cloud

When a service needs lasting infrastructure that Core Cloud has no module for,
we build the module for Core Cloud rather than for this repo, so the service
does not depend on our team after handover.

- **One repo per module,** named like Core Cloud's own, such as
  `core-cloud-<resource>-tf-module`.
- **Start from Core Cloud's layout.** Copy the structure of
  `core-cloud-sqs-tf-module`: the module files at the repo root, `tests/`,
  `CHANGELOG.md`, `CODEOWNERS` and the same three workflows.
- **Follow the [standards above](#module-standards),** except the rules for
  temporary modules.
- **Agree it with Core Cloud early.** Share the inputs and outputs before
  building, so the module matches what they would have written, and agree who
  owns it once the service is migrated.
- **Offer it, then use it.** Service repos use the module once Core Cloud has
  accepted it or agreed where it lives.

## Checklist

Before opening a pull request for a module:

- [ ] `tags` is required and checks all eight mandatory keys
- [ ] `tags` is applied to every resource that supports tags
- [ ] Every variable and output has a description
- [ ] Inputs with fixed values or formats are validated
- [ ] No provider, backend, account ID, region or partition is hard-coded
- [ ] `versions.tf` sets the lowest versions with `>=`
- [ ] Tests pass on the lowest and latest Terraform versions
- [ ] `fmt` and `validate` pass
- [ ] The module creates nothing the service keeps, and removes everything it
      created
- [ ] The README has every section, including Rollout and Removal
- [ ] The workflow matrix, Modules table and changelog are updated
- [ ] The pull request has a release label
