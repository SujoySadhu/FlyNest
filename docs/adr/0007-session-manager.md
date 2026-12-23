# ADR-0007: Session Manager instead of SSH

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-08 | [T2.1.3 #660027](https://redmine.bjitgroup.com/issues/660027) |

## Context
- Installation, checks and repairs require a shell on the PROD server.
- *"Nothing public that does not have to be"* (*Project Handbook, §4, need 7*).
- *"Session Manager instead of open SSH"* is listed as the allowed way in (*AWS Guideline, §4 "Services you can use"*).
- The server's public address changes after every daily start (Project Plan, risk R7).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** AWS Systems Manager Session Manager | No open port; no key to lose; access controlled by the AWS login; sessions recorded in CloudTrail | Needs the SSM agent, an IAM role and a small plugin on the laptop |
| **B.** SSH with a key pair, port 22 open to one address only | Familiar | Open port; a key to protect and rotate; the address changes, so the rule needs frequent changes |
| **C.** SSH through a separate bastion server | Server itself not exposed | A second server: not allowed (one t3a.medium) and more cost |

## Decision
**Option A is selected: Session Manager. The server has no key pair and no port 22.**

Why:
- Nothing extra is open to the internet: the security group allows only 80 and 443 (ADR-0004).
- There is no SSH key to leak. Access depends on the AWS login, which can be revoked at once.
- It works even though the public address changes every day.

## Consequences
**Benefits**
- The server role gets `AmazonSSMManagedInstanceCore` only; every other permission is limited to FlyNest resources and capped by the trainee permissions boundary.
- The same channel gives the Grafana tunnel to PROD Prometheus (ADR-0015).

**Accepted risks**
- If the SSM agent stops, there is no other way in. Recovery: stop and start the server, or rebuild it from code (Runbook).
- The laptop needs the Session Manager plugin installed (Runbook 2.4).

**Revisit if**
- The client asks for direct SSH, or the SSM agent proves unreliable.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| Session started with `aws ssm start-session`; `whoami` → `ssm-user`, `hostname` → `ip-10-20-1-59`, [Redmine #660027](https://redmine.bjitgroup.com/issues/660027) | Shell access without SSH | Done |
| `aws ec2 describe-instances`: key `None`, IMDSv2 `required` | No SSH key on the server | Done |
| `aws iam get-role`: boundary attached | Role limited by the trainee boundary | Done |
