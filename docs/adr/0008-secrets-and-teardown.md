# ADR-0008: Where we keep secrets, and how one command deletes everything

| Status | Date | Ticket |
|---|---|---|
| Proposed | 2026-12-03 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); started in [T1.3.1 #659684](https://redmine.bjitgroup.com/issues/659684) |

## Context
This record answers two questions:
1. **Where do we keep secrets** (passwords, tokens) safely?
2. **How do we delete everything** the project created, with one command?

What we must follow:
- *"No secrets in code or images, only the access each part needs"* (*Project Handbook, §4, need 7*).
- Secrets go in AWS **Parameter Store** (*AWS Guideline, §4*). It keeps each value encrypted.
- Our own rule: one command must delete every project resource.

The problem:
- A secret must never appear in Git, in Terraform's state file (the file where Terraform records what it built), or in the terminal.
- `terraform destroy` only deletes what Terraform created. A secret made by hand would be left behind.
- So if Terraform holds the secret, the secret ends up in its state file. If we make the secret by hand, Terraform cannot delete it.

The first secret is the Databricks token used by the data path (T1.3.1).

## Options considered
| Option | Good | Bad |
|---|---|---|
| **A.** Make secrets by hand; a script deletes them by name | Simple; Terraform never sees the secret | Not in code; easy to forget one |
| **B.** Terraform stores the real secret | Everything in code | The secret is written into Terraform's state file |
| **C.** Terraform asks for the secret each time it runs | Secret not written to the state file | `destroy` also asks for the secret, so it is not truly one command |
| **D.** Terraform creates an empty "box" with a fake value; we put the real secret in once, by hand | Box is in code and deleted by `destroy`; secret never in Git, files or state | One manual step for each secret |
| **E.** AWS Secrets Manager | Can change secrets automatically | Costs money every month for each secret; we do not need that feature |

## Decision
**We chose D: Terraform owns the box, and we put the real secret in it ourselves.**

How it works:
1. **Terraform creates the box**, a Parameter Store entry such as `/trainee-30259/flynest/databricks-token`, with the fake value `placeholder-set-by-cli`.
2. **We put the real secret in once** with the AWS command line. Terraform never sees it, so it never writes it to any file.
3. **Terraform is told not to touch the value after creating it** (a "write-only" setting). It will not put the fake value back.
4. **Programs read the secret from Parameter Store** when they need it. From Week 2, Kubernetes gets it the same way, so no secret is ever stored in Git.
5. **One command deletes everything:** [`scripts/destroy-all.sh`](../../scripts/destroy-all.sh). It:
   - shows which AWS account, region and profile it will use;
   - lists what it will delete and waits until you type `destroy`;
   - cancels the project's Databricks tokens;
   - runs `terraform destroy`, which removes the boxes and everything else Terraform built;
   - checks that nothing tagged as ours is left, and reports an error if something is.

The values are encrypted with the free key that AWS provides. We do not create our own key.

## Consequences
**Benefits**
- Every secret's box is written in code, so nothing is forgotten.
- The secret itself is never in Git, in Terraform's files or in logs.
- One command removes everything, without needing to know any secret.

**Risks we accept**
- Putting each real secret in is one manual step. The runbook explains it.
- Databricks Free Edition only offers personal tokens, so each token is set to expire after 30 days as a safety net.
- Jenkins runs on the laptop, outside AWS, so it cannot get an AWS role the way a server does. Plan: Jenkins uses our own role that can only push images, through my access key kept only in Jenkins's protected credential store. Each build's access expires after one hour. To be confirmed with the trainer.

**Revisit if**
- A future Terraform version starts writing the secret into its state file.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Searched Terraform's state file for the token: nothing found | The secret is not in Terraform's files | Done |
| `terraform plan` said "No changes" after the real secret was put in | Terraform does not overwrite the real secret | Done |
| [Pull request #2](https://github.com/SujoySadhu/FlyNest/pull/2) | The box and the delete script are in code | Done |
| A full run of `destroy-all.sh`, then everything rebuilt | One command really deletes everything, and it can all be rebuilt | Planned (Mon 7 Dec) |
