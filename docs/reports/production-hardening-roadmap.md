# FlyNest Production Hardening Roadmap

| Field | Value |
| --- | --- |
| Version | 1.1 |
| Date | 23 December 2026 |
| Owner | Sujoy (trainee 30259) |
| Status | Proposal. Not implemented |
| Ticket | [T4.4.1 #660065](https://redmine.bjitgroup.com/issues/660065) |

This document describes the changes that FlyNest requires for operation without single points of failure, their order and their cost.

**Summary:** FlyNest runs on one server, which meets the cost and recovery targets of this project. Commercial operation requires several
servers, a managed database and a load balancer in two availability zones, for about USD 450 a month.

## 1. Single points of failure

| Component | Effect of a failure | Evidence |
| --- | --- | --- |
| One server | The website is unavailable until the server is rebuilt | 26 min 27 s ([recovery drill](recovery-drill.md)) |
| One PostgreSQL pod on the server's disk | No login, search or booking. Up to 4 hours of changes can be lost | 9 min 17 s for one database ([restore test](restore-test.md)) |
| One availability zone | Same effect as the loss of the server. It is rebuilt in another zone | Not tested |
| One RabbitMQ pod | Booking is unavailable during a restart | About 30 seconds ([failure test c](failure-tests.md)) |
| One public address, which changes at every start | Customers have no fixed address, and the certificate is self-signed | Every start |
| 4 GB of memory | Little capacity for additional pods | About 80% used at low load ([load test](load-test.md)) |
| Jenkins and Grafana on one laptop | No releases and dashboards while the laptop is off. PROD and its alert emails are not affected | Every evening |

## 2. Target architecture

| Component | Current | Target | Benefit |
| --- | --- | --- | --- |
| Kubernetes | k3s on one server | Amazon EKS with three servers (8 GB each) in two zones | The failure of one server does not interrupt the service |
| Services | 1 to 3 pods on the same server | At least 2 pods of each service on different servers | No interruption when a pod or server stops |
| Database | One pod, copies every 4 hours | Amazon RDS for PostgreSQL with a standby in another zone | Automatic failover, usually within 1 to 2 minutes, and restore to almost any point in time |
| Messages | One RabbitMQ pod | Three RabbitMQ pods, and events stored in the database first (Bug [#664033](https://redmine.bjitgroup.com/issues/664033)) | Booking is independent of RabbitMQ, and no event is lost |
| Public access | Address of the server | Load balancer with a domain name and a trusted certificate | One fixed and trusted address |
| Network | Server in a public subnet | Servers and database in private subnets | Only the load balancer is reachable from the internet |
| Backups | Same account and region | Additional copy in another region | Protection against the loss of a region |
| Jenkins, Grafana | Laptop | Small server or managed service | Releases do not depend on one laptop |

## 3. Cost estimate

**Basis:** AWS list prices for `us-east-1`, continuous operation (730 hours a month), without tax and data transfer. The estimate must be
confirmed with the AWS Pricing Calculator before implementation.

| Item | Calculation | USD per month |
| --- | --- | --- |
| EKS control plane | 0.10 × 730 | 73 |
| Three servers, t3a.large | 3 × 0.0752 × 730 | 165 |
| Three disks, 30 GB | 90 GB × 0.08 | 7 |
| Database, db.t4g.medium with standby | 0.129 × 730 | 94 |
| Database disk, 20 GB | 20 × 0.23 | 5 |
| Load balancer | 0.0225 × 730, plus about 6 for traffic | 22 |
| NAT gateways, two zones | 2 × 0.045 × 730 | 66 |
| Four public addresses | 4 × 0.005 × 730 | 15 |
| **Total** | | **About 447** |

**Comparison:** the current platform costs about USD 12 a month with the daily stop, and would cost about USD 35 in continuous operation
([Cost Report](../08-cost-report.md)).

## 4. Implementation order

Each step has its own benefit. The implementation can end after any step.

| Step | Work | Reason for the position | Additional USD per month |
| --- | --- | --- | --- |
| 1 | Bug #664033: booking independent of RabbitMQ | No cost, and removes a known interruption | 0 |
| 2 | Domain name and trusted certificate | Required before the first real customer | About 1 to 2 |
| 3 | Backup copy in a second region | Low-cost protection of the data | Under 1 |
| 4 | Database to RDS with a standby | The data is the most difficult part to replace | About 99 |
| 5 | EKS with three servers, private subnets, load balancer | Largest step. Requires step 4, because pods can then run on any server | About 348 |
| 6 | Jenkins and Grafana away from the laptop | Affects releases, but not customers | About 30 |

Steps 4 and 5 replace the current server.

## 5. Reasons for the current architecture

| Reason | Explanation |
| --- | --- |
| AWS Guideline | It permits one `t3a.medium` server, and no NAT gateway or load balancer. EKS and RDS are not in the list of permitted services |
| Cost target | USD 15 a month ([BRD](../01-brd.md)). The target architecture costs about 30 times as much |
| Recovery target | Under 30 minutes. It is met without the target architecture |
| Prepared migration | The applications are stateless containers, all settings are in Git, and the server is built from code. The Kubernetes files can be used on EKS. Mainly the database address, the storage and the public access change |

## Revision history

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 1.0 | 23 Dec 2026 | Sujoy (trainee 30259) | First version |
| 1.1 | 23 Dec 2026 | Sujoy (trainee 30259) | Formal language and uniform structure. The figures are unchanged |
