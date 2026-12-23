# ADR-0004: Network without NAT gateway or Elastic IP

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-08, updated 2026-12-22 | [T2.1.1 #660025](https://redmine.bjitgroup.com/issues/660025) |

## Context
- PROD needs one server that customers reach over HTTPS (*Project Handbook, §4, need 1*).
- *"One t3a.medium instance, with gp3 storage up to 30 GB. No NAT gateway, Elastic IP or load balancer"* (*AWS Guideline, §2 "The rules", rule 4*).
- No range is assigned: *"Tools, architecture, network design … Choose like a professional, write down why in a decision record"* (*Project Handbook, §4 "Everything else is your decision"*).
- The range must not overlap the other networks the platform uses: k3s pods 10.42.0.0/16, k3s services 10.43.0.0/16, Docker 172.17.0.0/16, Vagrant 192.168.56.0/24.

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** One VPC with one public subnet; security group open only on 80 and 443 | Free; simple; allowed services only; server reaches ECR and updates directly | One zone only; the server has a public address |
| **B.** Public and private subnets with a NAT gateway | Server hidden from the internet | NAT gateway not allowed (rule 4); about US$32 per month |
| **C.** The account's default VPC | Nothing to build | Not created from code; no control of names, tags or ranges |

## Decision
**Option A is selected: VPC `10.20.0.0/16` with one public subnet `10.20.1.0/24` in us-east-1a.**

Why:
- It uses only allowed services and costs nothing.
- The server gets its public address from the subnet, so no Elastic IP is needed.
- `10.20.0.0/16` is clear of every other range the platform uses, and leaves room for a second zone later (`10.20.2.0/24`).
- The security group allows only 80 (redirect) and 443 inbound; there is no SSH, and admin access goes through Session Manager (ADR-0007).
- AWS's default security group is taken over with no rules, so nothing can use it by accident.

Added on 22 Dec ([T4.2.1 #660058](https://redmine.bjitgroup.com/issues/660058)):
- **Office only.** Ports 80 and 443 accept only the office's public address (`allowed_cidrs` in `network.tf`), and no longer all addresses. FlyNest has no real customers yet, so no wider access is required. Session Manager does not use these ports, so administration still works from anywhere.
- **A private way to S3.** A gateway endpoint (free, and the only endpoint type trainees may create) carries backups and image layers inside the AWS network. The backup bucket refuses every request that does not come through it, except those of the trainee's own user. Stolen server credentials cannot read the dumps from outside.

## Consequences
**Benefits**
- The whole network is code, tagged, and destroyed with one command.

**Accepted risks**
- One zone and one server: no high availability. Recorded in the Production Hardening Roadmap.
- The public address changes after each daily start (Project Plan, risk R7).
- If the office's address changes, the website is not reachable from the office until `allowed_cidrs` is updated and applied (Runbook 5.7).
- Security-group rules are written inline in the group. Separate rule resources carry their own tags, and the trainee isolation policy refuses them (seen on 7 Dec).

**Revisit if**
- The client allows a NAT gateway or load balancer, or asks for a second zone.
- Real customers use FlyNest: then open 443 to everyone again.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| `terraform apply` output, [Redmine #660025](https://redmine.bjitgroup.com/issues/660025) | The network is made from code | Done |
| `aws ec2 describe-security-groups`: only 80 and 443 inbound | No SSH or other open port | Done |
| `aws resourcegroupstaggingapi get-resources`: 5 tags on every resource | Tagging rules applied | Done |
