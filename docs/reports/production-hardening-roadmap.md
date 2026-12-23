# Production Hardening Roadmap

> Version 1.0, 23 Dec 2026, Sujoy (trainee 30259). Ticket [T4.4.1 #660065](https://redmine.bjitgroup.com/issues/660065).

**In short.** FlyNest runs on one small server. That is right for this project: it costs little, and we proved that it comes
back in 26 minutes. A real airline shop should not go offline when one machine fails. That needs several servers, a
managed database and a load balancer in two data centres (AWS calls them zones), for **about USD 450 a month**.

## 1. What can take FlyNest down today

| Single point of failure | What happens when it fails | Measured or known |
| --- | --- | --- |
| One server | No website until it is rebuilt | 26 min 27 s ([drill](recovery-drill.md)) |
| One PostgreSQL pod on that server's disk | No login, search or booking; up to 4 hours of changes can be lost | 9 min 17 s for one database ([test](restore-test.md)) |
| One zone (data centre) | The same as a lost server; we must rebuild in another zone | Not tested |
| One RabbitMQ pod | Booking stops while it restarts | About 30 seconds ([test c](failure-tests.md)) |
| One public address, new after every start | Customers have no fixed address, and the certificate is self-signed | Every morning |
| 4 GB of memory | Few extra pods fit in a rush | About 80% used in quiet times ([load test](load-test.md)) |
| Jenkins and Grafana on one laptop | No release and no dashboards while it is off. PROD itself keeps running, and its alert emails still arrive | Every evening |

## 2. The target: no single machine can stop the shop

| Part | Today | Target | What it brings |
| --- | --- | --- | --- |
| Kubernetes | k3s on one server | Amazon EKS with three servers (8 GB each) in two zones | One server can fail, and the shop stays open |
| Services | 1 to 3 pods on the same server | At least 2 pods of each, on different servers | No gap when a pod or server stops |
| Database | One pod, copies every 4 hours | Amazon RDS for PostgreSQL with a second copy in another zone | It switches to the copy by itself, usually in 1 to 2 minutes. Data can be restored to almost any moment |
| Messages | One RabbitMQ pod | Three RabbitMQ pods, and events saved in the database first (Bug [#664033](https://redmine.bjitgroup.com/issues/664033)) | Booking no longer depends on RabbitMQ, and no event is lost |
| Way in | The server's own address | Load balancer with a domain name and a real certificate | One fixed, trusted address |
| Network | Server in a public network | Servers and database in private networks | Nothing except the load balancer can be reached from the internet |
| Backups | Same account and region | A second copy in another region | Survives the loss of a region |
| Jenkins, Grafana | Laptop | A small server or a managed service | Releases do not depend on one laptop |

## 3. What the target costs

AWS list prices for us-east-1, running all day (730 hours a month), without tax and data transfer. This is an estimate:
check it with the AWS Pricing Calculator before you order.

| Item | Calculation | USD per month |
| --- | --- | --- |
| EKS control part | 0.10 × 730 | 73 |
| Three servers, t3a.large | 3 × 0.0752 × 730 | 165 |
| Three disks, 30 GB | 90 GB × 0.08 | 7 |
| Database, db.t4g.medium with a second copy | 0.129 × 730 | 94 |
| Database disk, 20 GB | 20 × 0.23 | 5 |
| Load balancer | 0.0225 × 730, plus about 6 for traffic | 22 |
| Way out for the private networks (NAT), two zones | 2 × 0.045 × 730 | 66 |
| Four public addresses | 4 × 0.005 × 730 | 15 |
| **Total** | | **about 447** |

For comparison: today's setup would cost about USD 35 a month if it ran all day, and costs about USD 12 with our daily
stop ([Cost Report](../08-cost-report.md)).

## 4. In which order

Each step is useful alone, so the client can stop after any of them.

| Step | Work | Why in this place | Extra per month |
| --- | --- | --- | --- |
| 1 | Fix Bug #664033: booking works without RabbitMQ | It costs nothing and removes a known outage | 0 |
| 2 | Domain name and a real certificate | Needed before the first real customer | about 1 to 2 |
| 3 | Backup copy in a second region | Cheap protection for the most valuable part | under 1 |
| 4 | Database to RDS with a second copy | The data is the hardest part to replace | about 99 |
| 5 | Three servers with EKS, private networks, load balancer | The biggest step. It needs step 4, because pods can then move freely | about 348 |
| 6 | Jenkins and Grafana away from the laptop | Important for the team, not for the customers | about 30 |

Steps 4 and 5 replace the server we have now.

## 5. Why we did not build it now

- **The AWS Guideline does not allow it.** It permits one `t3a.medium` server, and no NAT gateway or load balancer. EKS and
  RDS are not among the services we may use.
- **The cost target is USD 15 a month** ([BRD](../01-brd.md)). The target setup costs about 30 times as much.
- **The recovery target is met without it:** under 30 minutes, measured.
- **Moving later is prepared.** The applications are containers without data of their own, all settings are in Git, and
  the server is built from code. The same Kubernetes files work on EKS; mostly the database address, the storage and the
  way in must change.
