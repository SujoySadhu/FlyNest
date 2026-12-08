# FlyNest — Operations Runbook

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 0.1 | 8 Dec 2026 | Sujoy (trainee 30259) | First sections: build and destroy the cloud resources |

## 1. Purpose

How to build, run, fix and remove the FlyNest platform. Sections are added as each part is built; the complete runbook is delivered at Checkpoint 4.

## 2. Before you start

| Need | Check |
| --- | --- |
| AWS CLI with the `flynest` profile | `aws sts get-caller-identity --profile flynest` shows account and user |
| Terraform 1.11 or newer | `terraform version` |
| A Linux shell (WSL on Windows) | Commands are run from the repository root |

## 3. Build the cloud resources

**One command:**

```bash
./scripts/setup-all.sh
```

It shows the account, asks you to type `build`, then builds every stack in order.

**What it does, step by step** (the same steps by hand):

| Order | Stack | Creates | Command |
| --- | --- | --- | --- |
| 1 | `infra/terraform/bootstrap` | State bucket (its own state stays local) | `terraform -chdir=infra/terraform/bootstrap init` then `apply` |
| 2 | `infra/terraform/data-raw` | Raw-data bucket, Databricks token entry | `terraform -chdir=infra/terraform/data-raw init` then `apply` |
| 3 | `infra/terraform/prod` | Network, ECR repositories, backup bucket, log groups | `terraform -chdir=infra/terraform/prod init` then `apply` |

The order matters: stacks 2 and 3 keep their state in the bucket that stack 1 creates.

**After the build:** set the Databricks token once by hand. It is never stored in code:

```bash
aws --profile flynest ssm put-parameter --name /trainee-30259/flynest/databricks-token \
  --type SecureString --overwrite --value '<token>'
```

## 4. Destroy everything

**One command:**

```bash
./scripts/destroy-all.sh
```

It shows the account and a preview, asks you to type `destroy`, revokes the Databricks token, destroys every stack, then checks that nothing tagged as FlyNest is left.

**What it does, step by step** (the same steps by hand):

| Order | Stack | Command |
| --- | --- | --- |
| 1 | `infra/terraform/prod` | `terraform -chdir=infra/terraform/prod destroy` |
| 2 | `infra/terraform/data-raw` | `terraform -chdir=infra/terraform/data-raw destroy` |
| 3 | `infra/terraform/bootstrap` | `terraform -chdir=infra/terraform/bootstrap destroy` |

**Never destroy `bootstrap` first.** It holds the state of the other stacks; without it, their resources keep running and must be found and deleted by hand.

**Check that nothing is left:**

```bash
aws resourcegroupstaggingapi get-resources --profile flynest --region us-east-1 \
  --tag-filters Key=Owner,Values=trainee-30259 --query "ResourceTagMappingList[].ResourceARN"
```

An empty list (`[]`) means nothing is left. A resource deleted seconds ago can still appear briefly; wait a minute and check again.
