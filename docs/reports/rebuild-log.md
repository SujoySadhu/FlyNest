# Rebuild log: DEV and PROD from zero

> Version 1.2, 24 Dec 2026 (1.0: clean run of the morning of 11 Dec; 1.1: later run with the one-command scripts; 1.2: two complete
> rebuilds with all data on 24 Dec).

> Ticket: [T2.3.4 #660036](https://redmine.bjitgroup.com/issues/660036). Checks Need 2 of the handbook:
> "Every environment can be destroyed and rebuilt from code, by someone else, from your instructions."
> Steps: [Runbook](../06-runbook.md) chapters 2 and 13.

## Scope of "from zero"

| Environment | Destroyed | Kept intentionally |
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
| Bootstrap finished automatically (`Cluster ready (prod)`) | about 4 min after start | observed |
| Release approved by hand, then `flynest` Synced and Healthy | about 15 min after start | observed |
| Smoke test `Booking journey passed` | 09:05:57 (run later, not straight away) | `date` |

**From zero to a working PROD app: about 15 minutes.** Nothing was done by hand except the release approval,
which the handbook asks for (Need 4).

### DEV

| Step | Time | How measured |
|---|---|---|
| Start (`vagrant destroy -f dev`) | about 08:55 | estimated from pod ages |
| `vagrant up dev` done, `Cluster ready (dev)` | about 09:03 | node age in the bootstrap output |
| `flynest` Synced and Healthy (DEV syncs automatically) | 09:12:25 | `date` |
| Smoke test `Booking journey passed` | 09:14 | run straight after |

**From zero to a working DEV app: about 17 minutes.** Most of it is downloading the images to the laptop over the
home internet connection.

## Findings and corrections

| Found | Cause | Fix |
|---|---|---|
| Bootstrap stopped on a new server after "Writing the kubelet image credential settings" | A checksum of files that do not exist yet ended the script (`set -e`) | `\|\| true` on that line |
| PROD secret files were 0 bytes | The AWS CLI snap writes nothing when its output goes straight into a file | Read into a variable; an empty value stops the script |
| RabbitMQ restarted in a loop on a new PROD server | A fresh `t3a.medium` has few CPU credits and starts slowly; the liveness probe killed it after 60 s | A startup probe gives it up to 5 minutes |
| The root app stayed "Unknown" on one DEV build | The first refresh never completed | Bootstrap asks for a hard refresh at the end |
| DEV bootstrap failed once: `no matching resources found` | A race: the API answered before the node had registered, so `kubectl wait --all` found no node | Wait until a node exists, then wait for Ready |
| A short network interruption could stop the setup | No retries on downloads | Downloads and the Argo CD install are tried up to 5 times |
| A DEV failure could only be read in the PowerShell window | No log file on DEV | `/var/log/flynest-bootstrap.log` on DEV too, as on PROD |

## Notes and follow-ups

- **CPU credits:** PROD uses standard credits, so the bill never goes above the fixed price. The cost is a slow
  first start on a new server. The startup probe makes the app tolerate it.
- **Follow-up:** the `argocd` command-line tool in core mode (`argocd app sync flynest --core`), to make the
  PROD approval easier to read. It changes nothing in the cluster.
- **Follow-up:** the full `destroy-all.sh` run, with images rebuilt and promoted again (ADR-0008).

## Later run: Fri 11 Dec 2026, the one-command scripts

> Ticket: [T2.3.5 #662147](https://redmine.bjitgroup.com/issues/662147). Steps: [Runbook](../06-runbook.md) section 13.3.
> This time **everything** was destroyed, including the ECR images and the access keys.

| Step | Time | Result |
|---|---|---|
| `destroy-all.sh` started; images saved to the laptop | about 11:15 (images 11:17–11:23) | done |
| Everything destroyed (the state bucket last) | 11:47 | done |
| `setup-all.sh`: the three Terraform stacks | to 11:55:22 | done (server `i-065a65e53d3a3a41a`) |
| `setup-all.sh`: images back into ECR | 11:58 | **failed**: auth-service was pushed (11:58:19) but `came back with a different digest` |
| Second try (same script) | 21:07–21:08 | failed the same way |
| Fix merged (commit `be0b508`) | before 21:33 | backup and restore keep the image index; overlays use the restored digests |
| Third try: Terraform (no changes), then all 6 images restored | 21:33–21:42:25 | done, every digest confirmed by ECR |
| PROD released by hand (server already existed, 10.3) | 21:43:17 | Argo CD `Succeeded`, `flynest` Synced and Healthy |
| ops VM built; dev VM | 21:42:49 to about 22:25 | ops done; dev **stopped** at `Waiting for Argo CD` (time-out) |
| PROD smoke test, booking `FN••NN` | 22:55–22:59 | `Booking journey passed`; e-ticket in Mailpit at 22:57:35 |
| dev VM provisioned again with a 10-minute wait | about 23:10 | `Cluster ready (dev)`, then Synced and Healthy |
| DEV smoke test, booking `FN••ZB` | 23:15 | `Booking journey passed`; e-ticket in Mailpit at 23:15:45 |

**Result:** both environments were rebuilt completely and passed the full booking journey. It was not one
uninterrupted run: two problems stopped it, and both are now fixed in the scripts. One uninterrupted run is planned
for after database backups exist (Week 3).

### Findings of the later run

| Found | Cause | Fix |
|---|---|---|
| Images came back with different digests, so PROD and DEV could not pull them | `docker buildx` pushes an **image index** (a small wrapper that points to the image). The deployed digests were the wrappers' digests. The backup (`skopeo copy` without `--all`) kept only the image inside, and the old repositories were already deleted | `skopeo copy --all --preserve-digests`, plus a `sha256sum` check of the saved `manifest.json` right after the backup and before the restore. The overlays now point to the restored digests: same layers and configuration, without the wrapper |
| The web pod failed to pull once (`ImagePullBackOff`), then started | It asked ECR a minute before its image was pushed back | None needed; Kubernetes retries automatically |
| DEV bootstrap timed out waiting for Argo CD | Slow internet (5-minute limit) | Wait raised to 10 minutes |
| The smoke test did not show which booking it made | It printed only the status codes | It now prints the booking reference and the seats |
| DEV smoke test failed with `Connection refused` when Mailpit was not set | Mailpit is not reachable from the laptop on DEV either | Run it with `SMOKE_MAILPIT_URL=` and check the email inside the cluster: `sudo kubectl -n flynest exec deploy/mailpit -- wget -qO- "http://localhost:8025/api/v1/search?query=<reference>"` |

### Proof that PROD runs the restored images

Released by `sujoy` from commit `be0b508` (Argo CD finished at 21:43:17). Push and pull times are ECR's own records:
each image was pulled within a minute or two of being pushed back, which is the fresh pull on PROD.

| Service | Digest the pod runs (`imageID`) | Pushed back to ECR | Pull recorded by ECR |
|---|---|---|---|
| auth-service | `sha256:872d721d…` | 11:58:19 (morning run) | 21:38:41 |
| flight-service | `sha256:300a8d29…` | 21:38:01 | 21:38:38 |
| booking-service | `sha256:e7599506…` | 21:36:14 | 21:38:38 |
| payment-service | `sha256:31888b25…` | 21:41:18 | 21:41:25 |
| notification-service | `sha256:9b0e6414…` | 21:39:40 | 21:40:02 |
| web | `sha256:027394ae…` | 21:42:25 | 21:43:04 |

**ECR inventory after the run:** 8 FlyNest repositories. The 6 service repositories each hold one image, tag
`6736c73`, with the digest above. These 6 are the release: the images named in `deploy/overlays`.
`data-generator` is empty: Jenkins build #2 had pushed it at `6736c73`, but it is not part of the release (no
overlay uses it), so the backup did not save it. Jenkins builds it again when the data work needs it (Week 3).
`exporter` has never had an image (planned for Week 4). Follow-up: the backup should save every FlyNest repository,
not only the deployed images. Command: `aws ecr describe-repositories --query "repositories[?starts_with(repositoryName,'trainee-30259')].repositoryName"`.

## Later run: Wed 23 Dec 2026, PROD with its data

The PROD server was replaced again, this time followed by a restore of all five databases: 26 minutes until the smoke test
passed. Times and findings: [recovery drill](recovery-drill.md).

## Later runs: Thu 24 Dec 2026, everything destroyed twice, with all data

> Ticket: [T5.1.4 #660073](https://redmine.bjitgroup.com/issues/660073). Steps: [Runbook 13.3](../06-runbook.md#133-destroy-and-rebuild-all-environments). Times are
> Dhaka time.

**Summary:** AWS (all three Terraform stacks), the DEV VM and the ops VM were destroyed and rebuilt twice in one night. The first run required
manual corrections. They became part of the code, and the second run confirmed them. The second run was interrupted once by a
dead network connection. All five databases were restored in both runs, and no booking, user or payment of the backup was lost.

| Check | First run | Second run |
| --- | --- | --- |
| Destruction, from the confirmation | 00:15 to about 00:22 | 04:33:35 to 04:40:44 (**7 min 9 s**) |
| Both smoke tests passed | 02:22:17 | 06:44:22 |
| Databases restored | 03:26:51, in 47 s | 06:54:01, in **46 s** |
| From the confirmation to the restored data | 3 h 12 min | **2 h 20 min**, including the interruption |
| Corrections on the running system | Grafana database, Prometheus operator, clock of the ops VM | None |
| First Jenkins build | Failed twice, passed after the corrections | Passed, about 33 minutes |
| Release to PROD | Promoted at 04:19:42 | 07:27 to 07:40, smoke test passed |

### Timeline of the second run

| Time | Step | Source |
| --- | --- | --- |
| 04:33:35 | `destroy` confirmed. The script saves the backups, the raw data and the images | `destroy-all.sh` |
| 04:40:44 | `No FlyNest resources remain in us-east-1, and the VMs are gone` | `destroy-all.sh` |
| 04:41:39 | Rebuild started | `setup-all.sh` |
| 04:45:01 | AWS complete, data copied back to S3, images restored until 04:54 | `setup-all.sh` |
| 04:55:01 | DEV VM, then ops VM | `setup-all.sh` |
| Before 06:07 | **Interruption:** the download of the Grafana image received no more data. Docker was restarted, and the script stopped | Terminal |
| 06:19:26 | The same command was started again. It kept everything that existed | `setup-all.sh` |
| 06:44:20, 06:44:22 | Smoke tests of PROD and DEV passed, 25 minutes after the second start | `setup-all.sh` |
| 06:44 | The new Jenkins started its first build without an action | Jenkins |
| 06:53:15 to 06:54:01 | Databases restored: 19 users, 2,352 flights, 17 bookings, 31 payments | `restore-all.sh` |
| 07:30:10 | Release approved and promoted | [7a1126b](https://github.com/SujoySadhu/FlyNest/commit/7a1126b) |
| 07:40 | PROD healthy; the smoke test passed afterwards | Argo CD, smoke test |

### Findings and corrections

| Found | Cause | Correction | Confirmed by the second run |
| --- | --- | --- | --- |
| Grafana restarted repeatedly with `migration failed` | The script set the password while a new Grafana was creating its database | The script waits until Grafana is ready ([#91](https://github.com/SujoySadhu/FlyNest/pull/91)) | Yes |
| Prometheus was missing in PROD, although the smoke test passed | The Prometheus operator checks the installed object types only once, at its start, and started too early | Argo CD installs the operator after the object types ([#92](https://github.com/SujoySadhu/FlyNest/pull/92)) | Yes, in DEV and PROD |
| Jenkins could not sign in to AWS: `Signature expired` | The clock of the ops VM was about 17 minutes behind, most likely because the laptop had slept | The VMs check the time about every minute, and Jenkins waits for a correct clock ([#92](https://github.com/SujoySadhu/FlyNest/pull/92)) | The build passed. The laptop did not sleep, so the wait was not needed |
| A deleted VPC endpoint was reported as a leftover | The AWS tag search is delayed | The script asks AWS for the endpoint directly ([#91](https://github.com/SujoySadhu/FlyNest/pull/91)) | Yes |
| Backups and raw data were copied manually | The scripts did not contain this step | `destroy-all.sh` saves them, `setup-all.sh` copies them back ([#92](https://github.com/SujoySadhu/FlyNest/pull/92)) | Yes |
| The Grafana download stopped without an error | Dead network connection | The download is restarted after 5 minutes without data, up to 5 times ([#93](https://github.com/SujoySadhu/FlyNest/pull/93)) | **No.** Tested only with a simulated Docker. The next download worked at the first attempt |

### Lessons learned

1. **A passed smoke test does not prove that the monitoring works.** The verification in the Runbook therefore includes all Argo CD
   applications.
2. **Errors of the first start appear only on a new system.** They did not occur in any earlier update of the running VMs.
3. **The metrics history and the build history are lost in a complete rebuild.** Required evidence is saved before.
