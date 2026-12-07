# ADR-0003: Terraform with remote state in S3 and native locking

| Status | Date | Ticket |
|---|---|---|
| Proposed | 2026-12-03 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in T2.1.1 |

## Context
- *"Nothing built by hand. Every environment can be destroyed and rebuilt from code, by someone else"* (*Project Handbook, §4, need 2*).
- AWS resources are created only from code, with five required tags and the `trainee-30259-` name prefix (*AWS Guideline, §2–3*).
- S3 is allowed for infrastructure-code state (*AWS Guideline, §4 "Services you can use"*).
- Our own rule: everything can be destroyed with one command ([ADR-0008](0008-secrets-and-teardown.md)).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Terraform, state in S3 with S3-native locking | Industry standard; plan before apply; tags set once; only allowed services | The state bucket needs a one-time bootstrap |
| **B.** Terraform, state in S3 with a DynamoDB lock table | Long-established pattern | DynamoDB is not an allowed service |
| **C.** AWS CloudFormation | Native to AWS, no state file | Not an allowed service; AWS only |
| **D.** AWS CLI scripts | Quick to start | Not declarative; no drift detection; teardown written by hand |

## Decision
**We chose A: Terraform, with state in `trainee-30259-flynest-s3-iac-state` and S3-native locking.**

Why:
- Declarative: a plan is shown before every change.
- The required tags are set once for every resource.
- It uses only allowed services.

## Consequences
**Benefits**
- Drift is visible, and `terraform destroy` removes everything Terraform built.

**Risks we accept**
- Until T2.1.1, the first stack ([`infra/terraform/data-raw`](../../infra/terraform/data-raw/)) keeps its state locally. That state is never committed.

**Revisit if**
- The permissions boundary blocks S3-native locking.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| `terraform apply` output, [Redmine #659684](https://redmine.bjitgroup.com/issues/659684) | AWS resources are made from code | Done |
| `terraform init` showing the S3 backend | State is remote and locked | Planned (T2.1.1) |
