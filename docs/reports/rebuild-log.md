# Rebuild log: DEV and PROD from zero

> Ticket: [T2.3.4 #660036](https://redmine.bjitgroup.com/issues/660036). Checks Need 2 of the handbook:
> "Every environment can be destroyed and rebuilt from code, by someone else, from your instructions."
> Steps: [Runbook](../06-runbook.md) sections 3, 8 and 10.

## What "from zero" means here

| Environment | Destroyed | Kept, on purpose |
|---|---|---|
| DEV | The whole `dev` VM: disk, k3s, Argo CD, database, every pod (`vagrant destroy -f dev`) | Nothing in the VM. The git-ignored `secrets/` folder on the laptop |
| PROD | The whole server: disk, k3s, Argo CD, database, every pod (`terraform apply -replace=aws_instance.app`) | ECR images, Parameter Store secrets, S3 buckets, network, IAM |

Why PROD keeps ECR: a full `destroy-all.sh` deletes the images. Rebuilt images get new digests, which would no
longer be the exact images DEV tested (ADR-0011). The full `destroy-all.sh` run is tracked separately (ADR-0008).

## Clean run: Fri 11 Dec 2026, with all fixes on `main`

### PROD

| Step | Time | How measured |
|---|---|---|
| Start | 08:35:52 | `date` |
| `terraform apply` done (old server destroyed in 53 s, new one created in 18 s) | about 08:37:30 | Terraform output |
| Bootstrap finished by itself (`Cluster ready (prod)`) | about 4 min after start | observed |
| Release approved by hand, then `flynest` Synced and Healthy | about 15 min after start | observed |
| Smoke test `Booking journey passed` | 09:05:57 (run later, not straight away) | `date` |

**From zero to a working PROD app: about 15 minutes.** Nothing was done by hand except the release approval,
which the handbook asks for (Need 4).

### DEV

| Step | Time | How measured |
|---|---|---|
| Start (`vagrant destroy -f dev`) | about 08:55 | estimated from pod ages |
| `vagrant up dev` done, `Cluster ready (dev)` | about 09:03 | node age in the bootstrap output |
| `flynest` Synced and Healthy (DEV syncs by itself) | 09:12:25 | `date` |
| Smoke test `Booking journey passed` | 09:14 | run straight after |

**From zero to a working DEV app: about 17 minutes.** Most of it is downloading the images to the laptop over the
home internet connection.

## What the rebuilds found, and what we changed

| Found | Cause | Fix |
|---|---|---|
| Bootstrap stopped on a new server after "Writing the kubelet image credential settings" | A checksum of files that do not exist yet ended the script (`set -e`) | `\|\| true` on that line |
| PROD secret files were 0 bytes | The AWS CLI snap writes nothing when its output goes straight into a file | Read into a variable; an empty value stops the script |
| RabbitMQ restarted in a loop on a new PROD server | A fresh `t3a.medium` has few CPU credits and starts slowly; the liveness probe killed it after 60 s | A startup probe gives it up to 5 minutes |
| The root app stayed "Unknown" on one DEV build | The first refresh never completed | Bootstrap asks for a hard refresh at the end |
| DEV bootstrap failed once: `no matching resources found` | A race: the API answered before the node had registered, so `kubectl wait --all` found no node | Wait until a node exists, then wait for Ready |
| One bad moment on the network could stop the setup | No retries on downloads | Downloads and the Argo CD install are tried up to 5 times |
| A DEV failure could only be read in the PowerShell window | No log file on DEV | `/var/log/flynest-bootstrap.log` on DEV too, as on PROD |

## Notes and follow-ups

- **CPU credits:** PROD uses standard credits, so the bill never goes above the fixed price. The cost is a slow
  first start on a new server. The startup probe makes the app tolerate it.
- **Follow-up:** the `argocd` command-line tool in core mode (`argocd app sync flynest --core`), to make the
  PROD approval easier to read. It changes nothing in the cluster.
- **Follow-up:** the full `destroy-all.sh` run, with images rebuilt and promoted again (ADR-0008).
