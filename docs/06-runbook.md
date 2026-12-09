# FlyNest — Operations Runbook

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 0.1 | 8 Dec 2026 | Sujoy (trainee 30259) | First sections: build and destroy the cloud resources |
| 0.2 | 8 Dec 2026 | Sujoy (trainee 30259) | Open a shell on the server; stop and start it |
| 0.3 | 9 Dec 2026 | Sujoy (trainee 30259) | Set up and check the PROD cluster (k3s and Argo CD) |
| 0.4 | 9 Dec 2026 | Sujoy (trainee 30259) | Automatic start and stop; `server.sh` |

## 1. Purpose

How to build, run, fix and remove the FlyNest platform. Sections are added as each part is built; the complete runbook is delivered at Checkpoint 4.

## 2. Before you start

| Need | Check |
| --- | --- |
| AWS CLI with the `flynest` profile | `aws sts get-caller-identity --profile flynest` shows account and user |
| Terraform 1.11 or newer | `terraform version` |
| A Linux shell (WSL on Windows) | Commands are run from the repository root |
| Session Manager plugin | `session-manager-plugin --version` shows a version |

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
| 3 | `infra/terraform/prod` | Network, ECR repositories, backup bucket, log groups, the PROD server (sets up k3s and Argo CD on first boot) | `terraform -chdir=infra/terraform/prod init` then `apply` |

The order matters: stacks 2 and 3 keep their state in the bucket that stack 1 creates.

**After the build:** set the Databricks token once by hand. It is never stored in code:

```bash
aws --profile flynest ssm put-parameter --name /trainee-30259/flynest/databricks-token \
  --type SecureString --overwrite --value '<token>'
```

## 4. Open a shell on the PROD server

There is no SSH. Find the server, then open a session:

```bash
ID=$(terraform -chdir=infra/terraform/prod output -raw instance_id)
aws ssm start-session --profile flynest --region us-east-1 --target "$ID"
```

You are `ssm-user`. Use `sudo` for administration, and `exit` to leave.

If the session does not open, check the agent is online:

```bash
aws ssm describe-instance-information --profile flynest --region us-east-1 \
  --filters "Key=InstanceIds,Values=$ID" --query "InstanceInformationList[].PingStatus"
```

## 5. The PROD cluster (k3s and Argo CD)

A new PROD server sets itself up on first boot: it runs `scripts/bootstrap.sh prod`, which installs k3s and Argo CD Core at pinned versions. This takes about 5 minutes after the server starts.

In a session (section 4):

| Task | Command |
| --- | --- |
| See how the first-boot setup went | `sudo tail -n 20 /var/log/flynest-bootstrap.log` (ends with `=== Cluster ready (prod)`) |
| Run the setup again, for example after changing `bootstrap.sh` | `sudo flynest-bootstrap prod` (safe to repeat; it only changes what is missing) |
| Check the node | `sudo k3s kubectl get nodes -o wide` |
| Check every pod | `sudo k3s kubectl get pods -A` |

An edited `bootstrap.sh` is **not** applied to a running server automatically: Terraform ignores the change so the server and its data are never rebuilt by accident. Copy the new script in a session, or rebuild the server on purpose with `terraform -chdir=infra/terraform/prod apply -replace=aws_instance.app` (this deletes everything on its disk).

## 6. Stop and start the server

| When | What happens |
| --- | --- |
| 07:45 on working days | The server starts by itself (EventBridge Scheduler). No start on weekends, 16 Dec or 25 Dec |
| End of your working day | Stop it yourself: `./scripts/server.sh stop` |
| 00:00 every night | Safety net: the server is stopped if it is still running |

```bash
./scripts/server.sh status    # running or stopped, and the public address
./scripts/server.sh start     # start now (before 07:45, or at the weekend)
./scripts/server.sh stop      # stop now
```

The public address changes after every start. Disk data is kept. k3s and the platform come back by themselves within about 5 minutes.

## 7. Destroy everything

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
