# ADR-0008: Storage of secrets, and complete removal with one command

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-10 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); started in [T1.3.1 #659684](https://redmine.bjitgroup.com/issues/659684); app secrets in [T2.3.3 #660035](https://redmine.bjitgroup.com/issues/660035) |

## Context
This record decides two related questions:
1. Where secrets (passwords, tokens) are stored.
2. How all resources of the project are removed with one command.

Requirements:
- *"No secrets in code or images, only the access each part needs"* (*Project Handbook, §4, need 7*).
- Secrets are stored in AWS **Parameter Store**, which encrypts each value (*AWS Guideline, §4*).
- Project rule: one command must remove every project resource.

Conflict between the requirements:
- A secret must not appear in Git, in Terraform's state file or in the terminal.
- `terraform destroy` deletes only resources that Terraform created. A manually created secret would remain.
- If Terraform holds the secret, its value is written to the state file. If the secret is created manually, Terraform cannot delete it.

The first secret is the Databricks token of the data path (T1.3.1).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Manually created secrets; a script deletes them by name | Simple; Terraform never reads the secret | Not in code; a secret can be forgotten |
| **B.** Terraform stores the secret value | Everything in code | The value is written to Terraform's state file |
| **C.** Terraform asks for the value at every run | The value is not written to the state file | `destroy` also asks for the value, so it is not one command |
| **D.** Terraform creates the parameter with a placeholder value; the secret value is entered once, manually | The parameter is in code and removed by `destroy`; the value is never in Git, files or state | One manual step for each secret |
| **E.** AWS Secrets Manager | Automatic rotation | Monthly cost for each secret; the rotation is not required |

## Decision
**Option D is selected: Terraform manages the parameter, and the secret value is entered separately.**

Design:
1. **Terraform creates the parameter** in Parameter Store, for example `/trainee-30259/flynest/databricks-token`, with the placeholder value `placeholder-set-by-cli`.
2. **The secret value is entered once** with the AWS command line. Terraform does not read it and does not write it to a file.
3. **Terraform does not change the value after the creation** (write-only argument), so the placeholder is not restored.
4. **Applications read the secret from Parameter Store.** From Week 2, Kubernetes receives it in the same way, so no secret is stored in Git.
5. **One command removes everything:** [`scripts/destroy-all.sh`](../../scripts/destroy-all.sh). The script:
   - displays the AWS account, region and profile;
   - lists the resources to be deleted, and waits for the confirmation `destroy`;
   - revokes the project's Databricks tokens, if it is started with `--final`;
   - runs `terraform destroy`, which removes the parameters and all other resources created by Terraform;
   - checks that no resource with the project's tag remains, and reports an error otherwise.

The values are encrypted with the AWS-managed key, which is free. No separate key is created.

## Application secrets in Kubernetes (T2.3.3)
Three parameters contain the PROD application secrets (`infra/terraform/prod/app-secrets.tf`), with the same design:
`/trainee-30259/flynest/prod/app-env` (application settings and passwords), `jwt-private-key` and `argocd-deploy-key`.

Delivery to the pods:
- **PROD:** `scripts/bootstrap.sh` reads the parameters with the **server's own role** and creates the Kubernetes secrets
  (`flynest-env`, `flynest-jwt` and the Argo CD repository secret). No person and no key from the laptop is involved.
- **DEV:** the Vagrantfile copies the same three files from the git-ignored folder `secrets/`; `bootstrap.sh` performs the remaining steps.
- The files on the server are stored in `/etc/flynest/secrets`, readable by root only, so that `bootstrap.sh` can run again.
- `scripts/new-app-env.sh` creates the passwords. They are random, and different in DEV and PROD.

A script is used instead of the External Secrets Operator, because it avoids an additional component on a server with 4 GiB of memory,
and secrets change rarely. **Revisit** when secrets must rotate without a new run of `bootstrap.sh`.

Verified before use: the server's role **can** decrypt SecureString parameters, although `kms:Decrypt` is not in the trainee boundary
(most likely because the AWS-managed key `aws/ssm` allows its use through Parameter Store).

**Lesson learned:** the AWS CLI snap wrote **no data** when its output was redirected to a file with `>`, and reported no error.
Therefore, the first PROD secret files were empty. This was confirmed on the server (redirect to a file: 0 bytes; through a variable:
603 bytes). `bootstrap.sh` now reads each value into a variable and **stops if it is empty**.

## Consequences
**Benefits**
- Every parameter is defined in code, so no secret is forgotten at the removal.
- The secret value is never in Git, in Terraform's files or in logs.
- One command removes all resources without access to the secret values.

**Accepted risks**
- Entering each secret value is one manual step. It is described in the Runbook.
- Databricks Free Edition offers only personal tokens. Each token expires after 30 days.
- Jenkins runs on the laptop, outside AWS, and cannot receive an AWS role like a server. It uses its own IAM user, which can only push images ([ADR-0019](0019-jenkins-ops-vm.md)).

**Revisit if**
- A future Terraform version writes the secret value to its state file.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Searched Terraform's state file for the token: nothing found | The secret is not in Terraform's files | Done |
| `terraform plan` said "No changes" after the real secret was put in | Terraform does not overwrite the real secret | Done |
| [Pull request #2](https://github.com/SujoySadhu/FlyNest/pull/2) | The parameter and the removal script are in code | Done |
| The PROD server's role reads the SecureString parameters (`get-parameter --with-decryption`), [Redmine #660035](https://redmine.bjitgroup.com/issues/660035) | Secrets reach PROD with no person's key | Done |
| A new PROD server came up with the app secrets from Parameter Store, and the smoke test passed | Kubernetes gets its secrets from Parameter Store, never from Git | Done |
| `gitleaks git` over the whole history: `no leaks found` (one reviewed exception, `.gitleaks.toml`) | No secret was ever committed | Done |
| A full run of `destroy-all.sh`, then everything rebuilt | One command removes everything, and everything can be rebuilt | Done (11 Dec with two interruptions; repeated twice on 24 Dec with all data): [rebuild log](../reports/rebuild-log.md) |
