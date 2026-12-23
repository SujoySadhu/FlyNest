# FlyNest — Operations Runbook

## Document control

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 0.1 | 8 Dec 2026 | Sujoy (trainee 30259) | First sections: build and destroy the cloud resources |
| 0.2 | 8 Dec 2026 | Sujoy (trainee 30259) | Open a shell on the server; stop and start it |
| 0.3 | 9 Dec 2026 | Sujoy (trainee 30259) | Set up and check the PROD cluster (k3s and Argo CD) |
| 0.4 | 9 Dec 2026 | Sujoy (trainee 30259) | Automatic start and stop; `server.sh` |
| 0.5 | 9 Dec 2026 | Sujoy (trainee 30259) | DEV on the laptop: the dev and ops VMs, and the laptop setup |
| 0.6 | 10 Dec 2026 | Sujoy (trainee 30259) | Jenkins CI: secrets, start, log in, builds, key rotation |
| 0.7 | 10 Dec 2026 | Sujoy (trainee 30259) | Deploy with Argo CD: secrets, DEV, PROD release, checks, problems |
| 0.8 | 11 Dec 2026 | Sujoy (trainee 30259) | Rebuild from zero: times and new problems (see the rebuild log) |
| 0.9 | 11 Dec 2026 | Sujoy (trainee 30259) | Service window; one-command destroy and rebuild (10.7); PROD certificate trust (10.8); new problems |
| 1.0 | 14 Dec 2026 | Sujoy (trainee 30259) | Jenkins gates: Cosign key secrets (9.1), the gates in each build (9.3), building a branch to test a gate (9.5) |
| 1.1 | 14 Dec 2026 | Sujoy (trainee 30259) | Automatic DEV release: push key (9.1), release steps (9.3), when a DEV release fails (9.6) |
| 1.2 | 14 Dec 2026 | Sujoy (trainee 30259) | Branch tests move to their own job, flynest-branch-check (9.5); clean main after a test |
| 1.3 | 14 Dec 2026 | Sujoy (trainee 30259) | Signing retries a Cosign log conflict; what to do if it still fails (9.6) |
| 1.4 | 15 Dec 2026 | Sujoy (trainee 30259) | Shorter server day (6): start 08:00, stop 17:00, safety-net stops at 20:00, 22:00 and 00:00 |
| 1.5 | 15 Dec 2026 | Sujoy (trainee 30259) | Promote to PROD with approval in Jenkins (9.7); PROD syncs by itself (10.3); the rebuild saves DEV's and PROD's images (10.7) |
| 1.6 | 15 Dec 2026 | Sujoy (trainee 30259) | Monitoring and logs (11): Prometheus in DEV and PROD, test alert, CloudWatch logs, problems we have met |
| 1.7 | 17 Dec 2026 | Sujoy (trainee 30259) | Canary releases with Argo Rollouts (9.8): watch, stop or finish a release; a failed canary in a DEV release (9.6) |
| 1.8 | 17 Dec 2026 | Sujoy (trainee 30259) | VM clocks kept correct by Ubuntu's time service; two new problems in 8.3 (clock behind, damaged Vagrant state file) |
| 1.9 | 17 Dec 2026 | Sujoy (trainee 30259) | Grafana on the ops VM for DEV and PROD (11.6): the admin password, the one-time Windows setup, the PROD tunnel opened by a person (reopens itself after the 20-minute idle limit), problems |
| 1.10 | 17 Dec 2026 | Sujoy (trainee 30259) | Outside alarms and heartbeat (11.7): what each alarm email means, the CloudWatch agent on the running server, the heartbeat test |
| 1.11 | 17 Dec 2026 | Sujoy (trainee 30259) | Service levels and the four dashboards (11.8); heartbeat test silence 30 minutes (11.7) |
| 1.12 | 18 Dec 2026 | Sujoy (trainee 30259) | Rollback rehearsal and the probe (9.8); reload the dashboards with a Grafana restart, and "No requests yet" (11.8) |
| 1.13 | 18 Dec 2026 | Sujoy (trainee 30259) | Daily data export to S3 and Databricks (12): check a run, run it by hand, export a day again, the failure email, the token |
| 1.14 | 21 Dec 2026 | Sujoy (trainee 30259) | Database backups and restore (13); the `RedisDown` alert (11.5) |
| 1.15 | 22 Dec 2026 | Sujoy (trainee 30259) | PROD follows `release/prod`: release and roll back in Jenkins (9.7, 10.3); an earlier day exported again is also processed as that day (12) |
| 1.16 | 22 Dec 2026 | Sujoy (trainee 30259) | Network policies, pod security, office-only access and the S3 endpoint (14); two missing restore steps (13) |
| 1.17 | 23 Dec 2026 | Sujoy (trainee 30259) | Bring back the whole server with `restore-all.sh` (13), as measured in the recovery drill |
| 1.18 | 23 Dec 2026 | Sujoy (trainee 30259) | Autoscaling, the load test and the queue test (15); what to do for five more alert emails (11.5) |
| 1.19 | 23 Dec 2026 | Sujoy (trainee 30259) | Repeat a canary whose check found no numbers (9.8) |

## 1. Purpose

How to build, run, fix and remove the FlyNest platform. Sections are added as each part is built; the complete runbook is delivered at Checkpoint 4.

## 2. Before you start

| Need | Check |
| --- | --- |
| AWS CLI with the `flynest` profile | `aws sts get-caller-identity --profile flynest` shows account and user |
| Terraform 1.11 or newer | `terraform version` |
| A Linux shell (WSL 1 on Windows, see section 8) | Commands are run from the repository root |
| Vagrant and VirtualBox (for DEV) | `vagrant --version` (2.4 or newer) and VirtualBox 7 |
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
| 08:00 on working days | The server starts by itself (EventBridge Scheduler). No start on weekends, 16 Dec or 25 Dec |
| 17:00 every day | The server stops by itself |
| 20:00, 22:00 and 00:00 every day | Safety nets: the server is stopped again if it was started by hand and is still running |
| Work after 17:00 | Start it yourself, and stop it yourself before you leave: `./scripts/server.sh stop` |

```bash
./scripts/server.sh status    # running or stopped, and the public address
./scripts/server.sh start     # start now (before 08:00, after 17:00, or at the weekend)
./scripts/server.sh stop      # stop now
```

The public address changes after every start. Disk data is kept. k3s and the platform come back by themselves within about 5 minutes.

**Service window (agreed):** PROD is available on working days from about 08:05 (after the 08:00 start) until
17:00. After 17:00 it runs only when started by hand, and only until the next safety-net stop (20:00, 22:00
or 00:00). It is off at weekends and on holidays (16 and 25 December). Each shutdown before a
weekend or holiday is recorded in the [cost record](cost-record.md).

## 7. Destroy everything

**One command:**

```bash
./scripts/destroy-all.sh
```

It shows the account and a preview, asks you to type `destroy`, saves what a rebuild needs (the deployed images and
the Databricks token), deletes the CI and DEV access keys, destroys every stack and both VMs, then checks that nothing
tagged as FlyNest is left. To bring everything back, see 10.7. At handover use `./scripts/destroy-all.sh --final`,
which revokes the Databricks token instead of saving it.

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

## 8. DEV on the laptop (Vagrant)

Two VMs, defined in `infra/vagrant/Vagrantfile` ([ADR-0005](adr/0005-vagrant-dev.md)):

| VM | Address | Memory | Runs |
| --- | --- | --- | --- |
| `dev` | 192.168.56.10 | 4 GB | k3s and Argo CD (the same `bootstrap.sh` as PROD) |
| `ops` | 192.168.56.20 | 4 GB, about 3 GB swap | Jenkins on port 8080 and Grafana on port 3000, in Docker |

### 8.1 Laptop setup (once)

VirtualBox needs the CPU's virtualization (VT-x) for itself. On Windows 11, WSL 2, Hyper-V and Virtualization-Based Security (VBS) take it, and VirtualBox then runs very slowly (the VM log `VBox.log` says `fall back to NEM`). Turn them off once. Run PowerShell **as Administrator** (the title bar says "Administrator"):

| Step | Command | Undo |
| --- | --- | --- |
| 1. Back up WSL | `wsl --shutdown`, then `wsl --export Ubuntu <folder>\ubuntu-backup.tar` | `wsl --import Ubuntu <new folder> <folder>\ubuntu-backup.tar` |
| 2. Switch WSL to version 1 (no hypervisor needed) | `wsl --set-version Ubuntu 1`, then `wsl --set-default-version 1` | `wsl --set-version Ubuntu 2` |
| 3. Do not start Hyper-V at boot | `bcdedit /set hypervisorlaunchtype off` | `bcdedit /set hypervisorlaunchtype auto` |
| 4. Do not start the VBS engine at boot | `bcdedit /set vsmlaunchtype off` | `bcdedit /deletevalue vsmlaunchtype` |
| 5. Turn VBS off | `Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard" -Name EnableVirtualizationBasedSecurity -Value 0` | the same with `-Value 1` |
| 6. Remove Virtual Machine Platform | `Disable-WindowsOptionalFeature -Online -FeatureName VirtualMachinePlatform -NoRestart` | `Enable-WindowsOptionalFeature -Online -FeatureName VirtualMachinePlatform` |
| 7. Restart Windows | | |

Check after the restart:
- `Get-ComputerInfo -Property HyperVisorPresent` shows `False`.
- After a VM boots, `Select-String -Path "$HOME\VirtualBox VMs\flynest-ops\Logs\VBox.log" -Pattern "NEM:|VT-x"` shows `HM: Using VT-x` and no `NEM` line.

WSL 1 cannot run Docker. Build and scan images on `ops` instead: the repository is at `/vagrant` there.

### 8.2 Daily use

Run these in PowerShell, from `infra\vagrant`:

| Task | Command |
| --- | --- |
| Start both VMs (the first run builds them, about 15 minutes) | `vagrant up` |
| See their state | `vagrant status` |
| Log in | `vagrant ssh dev` or `vagrant ssh ops` |
| Run one command inside | `vagrant ssh dev -c "sudo k3s kubectl get nodes"` |
| Run the setup scripts again | `vagrant provision dev` or `vagrant provision ops` |
| Shut both down | `vagrant halt` |
| Delete and rebuild one | `vagrant destroy -f ops`, then `vagrant up ops` |

**Always `vagrant halt` before restarting or shutting down Windows.** Otherwise VirtualBox saves the VMs' memory and may not be able to restore it.

### 8.3 Problems we have met

| Symptom | Cause | Fix |
| --- | --- | --- |
| `Timed out while waiting for the machine to boot` | VirtualBox in NEM mode, so the boot takes many minutes | Do the laptop setup (8.1). Then `vagrant destroy -f <vm>` and `vagrant up <vm>`: a timed-out first boot leaves the VM half set up |
| `vagrant ssh` asks for a password | The first boot timed out during the SSH key swap | `vagrant destroy -f <vm>`, then `vagrant up <vm>` |
| `Could not rename the directory ... VERR_ALREADY_EXISTS` | `destroy` left the old VM folder behind | `vagrant destroy -f <vm>`; check `VBoxManage list vms` no longer shows it; delete `$HOME\VirtualBox VMs\<vm name>`; `vagrant up <vm>` |
| `Config mismatch ... VERR_SSM_LOAD_CONFIG_MISMATCH` when resuming | The VM's memory was saved under a different VirtualBox mode | `VBoxManage discardstate <vm name>` (keeps the disk), then `vagrant up <vm>` |
| Jenkins: `SignatureDoesNotMatch ... Signature expired` from AWS; or `timedatectl` in a VM shows `System clock synchronized: no` | The VM's clock fell behind (the laptop slept, or the VM stopped suddenly) and its time service was not running. AWS refuses requests more than 15 minutes off | `vagrant provision <vm> --provision-with clock` (or `vagrant up`, which runs that step every time). Check with `timedatectl`: `synchronized: yes` and the right UTC time. Then run the Jenkins job again |
| `vagrant up` fails with `JSON::ParserError ... unexpected token at ''` in `cleanup_disks.rb` | Vagrant's small state file `.vagrant\machines\<vm>\virtualbox\disk_meta` was damaged (filled with zero bytes) when the VM stopped suddenly | In `infra\vagrant`: `Set-Content -Path .vagrant\machines\<vm>\virtualbox\disk_meta -Value '{}' -NoNewline`, then `vagrant up <vm>` |
| Argo CD or Jenkins: `lookup github.com ... server misbehaving` or `no such host`, only sometimes | The VMs copied the laptop's DNS servers, and the office's server refused `github.com` (22 Dec) | `vagrant provision <vm> --provision-with dns`, then let the programs read the new setting: in `dev`, `sudo kubectl -n kube-system rollout restart deployment coredns`; in `ops`, `sudo systemctl restart docker`. Check with `resolvectl dns eth0`: only `8.8.8.8 1.1.1.1` |

## 9. Jenkins (CI)

Jenkins runs on the `ops` VM at `http://192.168.56.20:8080`. It is built entirely from code ([ADR-0019](adr/0019-jenkins-ops-vm.md)): image in `infra/jenkins`, settings, job and credentials in `infra/jenkins/jenkins.yaml`, pipeline in `Jenkinsfile`. Changes made in the web page are lost on rebuild: change the files instead.

### 9.1 Secrets (once, on the laptop)

The files live in `secrets/jenkins` (git-ignored) and are mounted read-only at `/run/secrets`. Create them from the repository root in WSL:

| File | How |
| --- | --- |
| `aws-ci-key.json` | `aws iam create-access-key --user-name trainee-30259-flynest-ci --profile flynest > secrets/jenkins/aws-ci-key.json` (the user is created by Terraform, `ci.tf`) |
| `AWS_CI_ACCESS_KEY_ID`, `AWS_CI_SECRET_ACCESS_KEY` | Split from the JSON file without printing it (Python one-line command in the T2.3.2 ticket) |
| `JENKINS_ADMIN_PASSWORD` | `openssl rand -base64 24 \| tr -d '\n' > secrets/jenkins/JENKINS_ADMIN_PASSWORD` |
| `github-deploy-key` (and `.pub`) | `ssh-keygen -t ed25519 -N "" -C "flynest-jenkins-deploy-key" -f secrets/jenkins/github-deploy-key`; add the `.pub` file on GitHub under Settings → Deploy keys, **read-only** |
| `COSIGN_PASSWORD` | `openssl rand -base64 24 \| tr -d '\n' > secrets/jenkins/COSIGN_PASSWORD` |
| `cosign.key`, `cosign.pub` | Made once inside the ops VM (`vagrant ssh ops`) with the official Cosign image: `export COSIGN_PASSWORD="$(cat /vagrant/secrets/jenkins/COSIGN_PASSWORD)"`, then `docker run --rm -e COSIGN_PASSWORD -v /vagrant/secrets/jenkins:/keys -w /keys ghcr.io/sigstore/cosign/cosign:v3.0.5 generate-key-pair`, then `unset COSIGN_PASSWORD`. Copy `cosign.pub` to `infra/cosign/cosign.pub` and commit it: it is public. Keep `cosign.key` forever: a new key means old signatures can no longer be checked ([ADR-0013](adr/0013-cosign-signing.md)) |

| `github-push-key` (and `.pub`) | `ssh-keygen -t ed25519 -N "" -C "flynest-jenkins-push-key" -f secrets/jenkins/github-push-key`; add the `.pub` file on GitHub under Settings → Deploy keys, **with write access**. Used only to push the DEV release commit ([ADR-0006](adr/0006-gitops-argocd.md)) |
| `dev-kubeconfig` | Not made by hand: `bootstrap.sh` writes it when DEV is provisioned (step 10). Read-only access to DEV |

Never print, paste or commit these files (except `cosign.pub`).

### 9.2 Start, check and log in

| Task | Command or place |
| --- | --- |
| Build and start Jenkins (after any change in `infra/jenkins`) | `vagrant provision ops` (PowerShell, `infra\vagrant`) |
| Check it started and read its settings | `vagrant ssh ops -c "docker logs vagrant-jenkins-1 2>&1 \| grep -E 'fully up\|flynest-build\|SEVERE'"` |
| Log in | `admin`, with the password in `secrets/jenkins/JENKINS_ADMIN_PASSWORD` |

### 9.3 Builds

- The job `flynest-build` checks `main` every 2 minutes. Each new commit builds only the services whose `apps/<service>` folder changed since the last successful build of `main`; with no earlier successful build, all of them. A branch build compares with `origin/main`.
- Every build runs the gates in this order ([ADR-0012](adr/0012-trivy-gate.md)); a failed gate stops it:
  1. **Secret scan:** Gitleaks on the same commits (since the last successful build of `main`, or since `origin/main` on a branch).
  2. **Lint and unit tests** of each changed service, in its own language image (`scripts/ci-test.sh`). Results: *Test Result* on the build page.
  3. **Build** with `--no-cache`.
  4. **Image scan:** Trivy stops on any Critical vulnerability or any secret in the image. High findings are saved for the [triage table](reports/trivy-triage.md).
  5. **SBOM:** Syft lists every package in each image.
  6. **Push and sign** (main only): push to ECR tagged with the short commit ([ADR-0011](adr/0011-image-tags.md)), sign the digest with Cosign and check the signature ([ADR-0013](adr/0013-cosign-signing.md)).
  7. **Update DEV** (main only): Jenkins writes the new digests into `deploy/overlays/dev` and pushes one commit to `main`, named `refs #<ticket> Release <commit> to DEV: <services>` (`scripts/ci-deploy-dev.sh update`).
  8. **Wait for DEV:** Argo CD deploys that commit by itself (it checks Git about every 3 minutes). Jenkins waits, at most 15 minutes, until the app is Synced and Healthy on that commit, then checks each changed deployment runs the new digest.
  9. **Smoke test DEV:** the end-to-end test against `http://192.168.56.10` (Mailpit check skipped: not reachable from the ops VM).
- Jenkins' own release commit starts one more build a few minutes later. It changes no service, so it runs only the secret scan and ends green.
- All reports (Gitleaks, Trivy High, SBOMs, digests) are kept with the build: *Build Artifacts*, folder `reports`.
- A commit already in ECR is not pushed again (tags cannot be overwritten), and an image already signed is not signed again.
- Full log of build N: `vagrant ssh ops -c "docker exec vagrant-jenkins-1 cat /var/jenkins_home/jobs/flynest-build/builds/N/log"`.

### 9.4 Rotate the CI access key

1. `aws iam create-access-key --user-name trainee-30259-flynest-ci --profile flynest > secrets/jenkins/aws-ci-key.json`, then split it into the two files again (9.1).
2. `vagrant provision ops` so Jenkins reads the new key; run a build to check.
3. `aws iam list-access-keys --user-name trainee-30259-flynest-ci --profile flynest`, then delete the old one: `aws iam delete-access-key --user-name trainee-30259-flynest-ci --access-key-id <old id> --profile flynest`.

### 9.5 Build a branch (to test a gate)

1. Push the branch to GitHub. Every commit still starts with `refs #<id>`.
2. In Jenkins: **`flynest-branch-check`** → *Build with Parameters* → `BRANCH` = the branch name (without `origin/`) → *Build*. (`flynest-build` always builds `main`.)
3. A branch build runs every gate but never pushes to ECR or deploys: only `main` makes release images.
4. Delete the branch when the test is done: `git push origin --delete <branch>`.
5. Back on `main`, run `git status` before the next commit: a change made for the test must not come along (on 14 Dec an evidence line reached `main` this way, and the Trivy gate stopped build #9).

To check any pushed image yourself (WSL, with Cosign installed): `cosign verify --key infra/cosign/cosign.pub <repository>@<digest>`.

### 9.6 When a DEV release fails

| Stage that failed | Likely cause | What to do |
| --- | --- | --- |
| Update DEV (Git) | The push key is missing or read-only; or `main` is protected | Check `secrets/jenkins/github-push-key` exists and its `.pub` is on GitHub **with write access**; `vagrant provision ops` |
| Wait for DEV (Argo CD) | The DEV VM is off, or `dev-kubeconfig` is missing | `vagrant up dev`, then `vagrant provision dev` (rewrites `dev-kubeconfig`); then run the build again |
| Wait for DEV (Argo CD) | A pod does not start | In DEV: `sudo kubectl -n flynest get pods`, then `describe pod` on the failing one |
| Push and sign | `409 createLogEntryConflict` three times in a row (the step already retries) | Run the build again. If the image stays unsigned: delete its tag (`aws ecr batch-delete-image --repository-name trainee-30259-flynest-ecr-<service> --image-ids imageTag=<commit> --profile flynest --region us-east-1`) and run the build again, so a fresh image is pushed and signed. Never deploy an unsigned image |
| Wait for DEV (Argo CD) | `DEV is Degraded`: a canary check failed | Argo Rollouts has already put the old version back. See why in 9.8, fix, merge, and Jenkins releases again |
| Smoke test DEV | The app answers wrongly | Read the smoke output in the log; the release is in DEV only, PROD is not touched. Fix, merge, and Jenkins releases again |

### 9.7 Release to PROD, and roll back (flynest-promote-prod)

PROD's Argo CD follows the branch `release/prod`, not `main` ([ADR-0021](adr/0021-release-branch.md)). A merge to
`main` changes DEV only, and waits. **Only this job moves `release/prod`, never a person**, and only after you approve.
The job never builds anything, and Jenkins never touches the PROD server: it changes Git, Argo CD deploys.

**What is waiting for PROD?** (laptop, after `git fetch`)

```bash
git log --oneline origin/release/prod..origin/main
```

**Release.** PROD gets the newest `main`: the configuration, and exactly the images DEV runs.

1. After a merge, wait about 3 minutes until DEV has deployed it. If a service changed, the last `flynest-build` must be green.
2. Jenkins → **flynest-promote-prod** → **Build with Parameters** → `ACTION` = `release` → **Build**. These stages change nothing:
   - **Check:** every Argo CD app in DEV must be Synced and Healthy on the newest `main`, and DEV must run each new
     image. When PROD already has the newest `main`, the build ends green with `Nothing to promote`.
   - **Images:** each new image must carry our Cosign signature (`infra/cosign/cosign.pub`).
   - **Smoke test DEV:** the end-to-end journey against DEV, right now.
3. The build stops at **Approve** and shows the waiting commits, the files that change in PROD, each image (old and
   new) and the checks. Read it, then click **Approve this release**. Only `admin` can approve. **Abort**, or no answer
   within 1 hour, changes nothing.
4. **Promote (Git)** makes one commit (`Promote <commit> to PROD: <services>`, or `configuration only`, with
   `Approved by admin in <build link>`) and moves `main` and `release/prod` to it together.
5. Argo CD on the PROD server deploys it by itself, within about 3 minutes while the server runs (08:00 to 17:00 on
   working days). Check it and run the PROD smoke test: 10.3.
6. Add a row to the *Releases* page on Redmine, and mark the build **Keep this build forever**.

**Roll back the images.** Use it when a released version is bad and its canary did not stop it. It also works when DEV is
broken, and it brings no waiting change of `main` along.

1. **flynest-promote-prod** → **Build with Parameters** → `ACTION` = `rollback` → **Build**.
2. **Approve** shows the images PROD goes back to: those before the last image release. Click **Approve this rollback**.
3. PROD deploys them as a normal canary (9.8), and the rollback is recorded on `main`.
4. DEV still runs the bad version, and the next release would offer it again: fix or revert it on `main` first.

**Undo a wrong configuration** (a network policy, an alert rule): revert its pull request on `main`, wait until DEV has it,
then release as above.

| What the build says | Likely cause | What to do |
| --- | --- | --- |
| `DEV app <name> is not Synced and Healthy`, or `DEV does not run <image>` | DEV is broken, or a canary is still running | Fix DEV first (9.6), or wait until the canary ends |
| `DEV app <name> runs <commit>, not the newest main` | Argo CD in DEV has not read the merge yet | Wait about 3 minutes, run the job again |
| `main moved on after the check` | Something was merged while the build waited for approval | Run the job again and approve the new state |
| Images: no signature found | An image restored by `setup-all.sh` and never signed again | Do not release it. `flynest-build` with `BUILD_ALL` builds and signs every service |
| `release/prod has a commit that main does not have` | A rollback could not be recorded on `main` | Merge `release/prod` into `main` with a pull request, then run the job again |
| `The branch release/prod does not exist` | A new repository, or the branch was deleted | Create it from the last commit PROD ran: `git push origin <commit>:refs/heads/release/prod` |
| Promote (Git): permission denied | The push key is missing or read-only | As for "Update DEV (Git)" in 9.6, then run the job again |

### 9.8 Canary releases (Argo Rollouts)

booking-service, flight-service and web are **Rollouts**, not Deployments ([ADR-0014](adr/0014-canary-argo-rollouts.md)).
A new version first gets one pod next to the old one, so it serves about half of the requests:

- **booking-service and flight-service:** the `canary-health` check runs for about 3 minutes. It sends test
  traffic to the new pod and asks Prometheus about the new pod only: under 2% server errors, and 95% of
  answers within 0.5 seconds. If it passes, the new version takes over. If it fails, or finds no numbers,
  the new pod is removed and the old version keeps serving.
- **web:** a 2-minute pause, then the new version takes over.

You start nothing by hand: a DEV release (9.3) or a PROD promotion (9.7) changes the digest in Git, and the
Rollout does the steps. The commands below run inside the dev VM (`vagrant ssh dev`) or the PROD server
(Session Manager, section 4), with `sudo`.

**Watch a release.** The first command lists the Rollouts with their step and state. The second follows one
of them live (Ctrl+C to stop). The third lists the canary checks, newest last.

```bash
sudo kubectl -n flynest get rollouts
```
```bash
sudo kubectl -n flynest get rollout booking-service -w
```
```bash
sudo kubectl -n flynest get analysisruns
```

**See why a check failed.** Each measurement and its value are in the AnalysisRun. Use the name from the list above.

```bash
sudo kubectl -n flynest describe analysisrun <name>
```

**Stop a release now** (for example, web during its pause). Argo Rollouts removes the new pods at once and the
old version keeps serving. Git still names the new digest, so the Rollout stays `Degraded` until Git changes:
in PROD, roll back in Jenkins (`ACTION` = `rollback`, 9.7); in DEV, merge a fix.

```bash
sudo kubectl -n flynest patch rollout web --subresource status --type merge -p '{"status":{"abort":true}}'
```

**Finish a release now** (skip the remaining steps). Only when you are sure the new version is good.

```bash
sudo kubectl -n flynest patch rollout web --subresource status --type merge -p '{"status":{"promoteFull":true}}'
```

| Problem | Cause | What to do |
| --- | --- | --- |
| A Rollout is `Degraded` and its AnalysisRun is `Failed` | The new version failed the check | Expected protection. Read the AnalysisRun (above). In PROD, roll back in Jenkins (9.7), so that Git names the good version again. Fix the code, merge; the next release starts a new canary |
| The AnalysisRun failed on `error-rate` or `latency` with an empty result | Prometheus has no numbers for the new pod: Prometheus was down, or the traffic Job did not run | Check `sudo kubectl -n monitoring get pods` and `sudo kubectl -n flynest get jobs`. When Prometheus runs again, repeat the canary (below) |
| The Rollout object type is missing on a new server ("no matches for kind Rollout") | The `flynest` app synced before `argo-rollouts` installed it | The app retries 10 times. If all retries ran out, start a sync by hand as in 11.5, with `flynest` in place of `flynest-monitoring` |

**Repeat a canary** whose check found no numbers (`Value: []` in the AnalysisRun). Never do this when the check measured
real errors or slow answers. The command removes the "aborted" mark, and the check starts again from the beginning:

```bash
sudo kubectl -n flynest patch rollout flight-service --subresource status --type merge -p '{"status":{"abort":false}}'
```

Argo CD continues with the rest of the release at its next try, within about 5 minutes.

**Rehearse a bad release.** On 18 Dec 2026 a broken booking-service release in PROD was removed by itself after
60 seconds, with no downtime; the steps, times and results are in the
[rollback rehearsal report](reports/rollback-rehearsal.md). To see whether customers could still connect during
a release, run the probe on the ops VM before you start, with today's PROD address
(`bash scripts/server.sh status`). It prints the time and answer code about every 2 seconds (it waits 1 second after each
answer); Ctrl+C prints a summary.
`401` means booking-service answered, `500` a failed answer, `000` no answer within 2 seconds.

```bash
bash /vagrant/scripts/probe.sh https://<PROD IP>/api/v1/bookings /home/vagrant/probe.log
```

## 10. Deploy the app with Argo CD

Argo CD deploys what is in `deploy/` on `main` ([ADR-0006](adr/0006-gitops-argocd.md)). DEV follows `main` by itself; PROD follows `release/prod`, which moves only after an approval (9.7). `scripts/bootstrap.sh` sets up everything a cluster needs: the ECR login, the secrets, the Argo CD project and the root app.

### 10.1 Secrets (once)

All files are git-ignored. Create them in WSL, from the repository root ([ADR-0008](adr/0008-secrets-and-teardown.md)):

| File | How |
| --- | --- |
| `secrets/dev/app.env`, `secrets/prod/app.env` | `bash scripts/new-app-env.sh > secrets/dev/app.env` (and the same for `prod`): fresh random passwords |
| `secrets/prod/jwt-private.pem` | `openssl genrsa -out secrets/prod/jwt-private.pem 2048` (DEV uses `secrets/jwt-private.pem`) |
| `secrets/argocd/github-deploy-key` (and `.pub`) | `ssh-keygen -t ed25519 -N "" -C flynest-argocd -f secrets/argocd/github-deploy-key`; add the `.pub` on GitHub under Settings → Deploy keys, **read-only** |
| `secrets/dev/aws-ecr-pull` | `aws iam create-access-key --user-name trainee-30259-flynest-dev-pull --profile flynest > secrets/dev/aws-ecr-pull.json`, then write a `[default]` section with the two values (no `.txt`, LF line endings). Check: `AWS_SHARED_CREDENTIALS_FILE=secrets/dev/aws-ecr-pull aws sts get-caller-identity --profile default` |

PROD secrets go into Parameter Store (the boxes are made by Terraform, `app-secrets.tf`):
`aws ssm put-parameter --profile flynest --region us-east-1 --name /trainee-30259/flynest/prod/<app-env|jwt-private-key|argocd-deploy-key> --type SecureString --overwrite --value file://<file>`

Never print, paste or screenshot these files. A key that was shown anywhere is replaced at once.

### 10.2 DEV

| Task | Command (PowerShell in `infra\vagrant`, or inside `vagrant ssh dev`) |
| --- | --- |
| Set up or update the cluster (after changing secrets or `bootstrap.sh`) | `vagrant provision dev` |
| See the apps | `sudo kubectl get applications -n argocd` |
| See the pods | `sudo kubectl get pods -n flynest` |
| Read Git now instead of waiting about 3 minutes | `sudo kubectl annotate application flynest -n argocd argocd.argoproj.io/refresh=hard --overwrite` |
| Smoke test (WSL) | `SMOKE_BASE_URL=http://192.168.56.10 SMOKE_MAILPIT_URL= ~/smoke-venv/bin/python tests/smoke/smoke_test.py` |

### 10.3 PROD release

A PROD release is a promotion in Jenkins (9.7), for images and for configuration: you approve, and Argo CD on the
server deploys the branch `release/prod` by itself. Nothing is started by hand on the server. After the promotion, check it:

1. Open a shell on the server (section 4).
2. Watch: `sudo kubectl get pods -n flynest --watch`, then `sudo kubectl get applications -n argocd` (Synced, Healthy).
3. The same digest in DEV and PROD, for each promoted service (here payment-service):
   - PROD: `sudo kubectl -n flynest get deployment payment-service -o jsonpath='{.spec.template.spec.containers[0].image}'`
   - DEV (PowerShell, `infra\vagrant`): `vagrant ssh dev -c "sudo kubectl -n flynest get deployment payment-service -o jsonpath='{.spec.template.spec.containers[0].image}'"`
4. Smoke test (WSL), with the server's public address:
   `SMOKE_BASE_URL=https://<public-ip> SMOKE_MAILPIT_URL= SMOKE_VERIFY_TLS=false ~/smoke-venv/bin/python tests/smoke/smoke_test.py`
   (`SMOKE_VERIFY_TLS=false` only while PROD uses Traefik's self-signed certificate.)
5. Memory: `sudo kubectl top nodes` must stay under 3.2 GB.

**Roll back:** run `flynest-promote-prod` with `ACTION` = `rollback` and approve it (9.7). Do not revert the promotion
commit by hand: DEV would still run the bad image, and the next release would bring it back.

A new server sets itself up on first boot (`/var/log/flynest-bootstrap.log` ends with `Cluster ready (prod)`). To run a newer `bootstrap.sh` on the running server: upload it with `aws s3 cp scripts/bootstrap.sh s3://trainee-30259-flynest-s3-backup/tools/bootstrap.sh --profile flynest`, then on the server `sudo /snap/bin/aws s3 cp s3://trainee-30259-flynest-s3-backup/tools/bootstrap.sh /usr/local/bin/flynest-bootstrap` and `sudo flynest-bootstrap prod`.

### 10.4 Secret scan

`~/bin/gitleaks git --redact .` from the repository root scans every commit; it must end with `no leaks found`. Reviewed exceptions, each with its reason, are in `.gitleaks.toml`.

### 10.5 Problems we have met

| What you see | Cause | Fix |
| --- | --- | --- |
| `root` Unknown: `project default which does not exist` | Argo CD Core has no API server, which normally creates it | Fixed in `bootstrap.sh` (it creates the project) |
| `root` Unknown: `SSH agent requested but SSH_AUTH_SOCK not-specified` | The repository key in the cluster is empty or wrong | Check the key is on GitHub; check `/etc/flynest/secrets` sizes are not 0; run bootstrap again |
| `ImagePullBackOff`, k3s log says `no EC2 IMDS role found` (DEV) | The ECR plugin found no AWS key: `secrets/dev/aws-ecr-pull` missing or wrong | Fix the file (10.1), `vagrant provision dev`, then `sudo kubectl delete pods -n flynest --field-selector=status.phase=Pending` |
| `RunContainerError` on auth-service | A secret mounted at `/run/secrets` clashed with Kubernetes' own files | Fixed: mounted at `/etc/flynest/jwt`; pods do not mount the API token |
| Bootstrap stops after `Writing the kubelet image credential settings` | Old script: a missing file on a new server ended it | Fixed in `bootstrap.sh` |
| Secret files on PROD are 0 bytes | The AWS CLI snap writes nothing when its output goes straight into a file | Fixed: values go through a variable, and an empty one stops the script |
| Bootstrap stops with `no matching resources found` | The API answered before the node had registered | Fixed: bootstrap waits until a node exists. Read `/var/log/flynest-bootstrap.log` (DEV and PROD) for any other failure |
| RabbitMQ restarts in a loop on a new PROD server | Slow first start (few CPU credits) | Fixed: startup probe, up to 5 minutes |
| `setup-all.sh` stops: `came back with a different digest` | The backup was made without `skopeo --all`, so the image index (the wrapper `docker buildx` adds) was lost | Fixed: backup and restore use `--all --preserve-digests` and check each digest with `sha256sum` |
| DEV bootstrap stops at `Waiting for Argo CD to be ready` (timed out) | Slow internet: the Argo CD images took longer than the 5-minute wait | Fixed: the wait is 10 minutes. Run `vagrant provision dev` again; it is safe to repeat |
| One pod in `ImagePullBackOff` during a rebuild, the others fine | The pod asked ECR before its image was pushed back | Kubernetes retries by itself (up to every 5 minutes). To retry now: `sudo kubectl -n flynest delete pod <name>` |

### 10.6 Rebuild from zero

- PROD: `terraform apply -replace=aws_instance.app` (in `infra/terraform/prod`), wait for `Cluster ready (prod)` (Argo CD then deploys the PROD overlay by itself), smoke test. About 15 minutes. The databases start empty; to bring the data back as well, use section 13, "Bring back the whole server".
- DEV: `vagrant destroy -f dev`, then `vagrant up dev`; DEV syncs by itself; smoke test. About 17 minutes.
- Times and findings: [rebuild log](reports/rebuild-log.md).

### 10.7 Destroy and rebuild everything with one command

Use this when the whole platform must go and come back (AWS, the PROD server, ECR images, access keys and both VMs).
Database data is **not** kept: bookings start empty after a rebuild until backups exist (Week 4).

**Tools in WSL (once):** `aws`, `terraform`, `python3`, `skopeo` (`sudo apt install skopeo`) and `vagrant.exe`
(the Windows Vagrant, which WSL can call). `setup-all.sh` checks them and says which one is missing.

**Destroy:**

```bash
./scripts/destroy-all.sh
```

It first saves every image the DEV and PROD overlays use to `~/flynest-backup/images/<repository>/<digest>`
with `skopeo copy --all --preserve-digests`, and checks that each saved copy has exactly the digest in the
overlay. DEV can run a newer image than PROD (not promoted yet), so both are kept; copies no overlay uses any
more are removed. Keep that folder: the rebuild needs it.

**Rebuild:**

```bash
./scripts/setup-all.sh 2>&1 | tee ~/flynest-backup/setup-all.log
```

It checks the tools, the secret files (10.1) and the saved images, asks you to type `build`, then: applies the
three Terraform stacks, pushes the images back to ECR and confirms each digest, creates new access keys into
`secrets/`, builds the ops and dev VMs, and waits until the PROD and DEV smoke tests pass. A brand-new PROD server
deploys the app by itself on first boot (Argo CD syncs PROD by itself).

**Check:** both smoke tests end with `Booking journey passed`, and `sudo kubectl -n argocd get applications` shows
`flynest  Synced  Healthy` in both environments.

### 10.8 PROD certificate trust

PROD answers on HTTPS only (HTTP gets a `301` redirect to HTTPS). Until FlyNest has a domain name, Traefik uses
its own **self-signed** certificate (`TRAEFIK DEFAULT CERT`), which no browser or tool trusts. So:

- A browser shows a security warning. Check the address is the server's public address (section 6), then continue.
- Tools need the check turned off on purpose: `SMOKE_VERIFY_TLS=false` for the smoke test, `curl -k` for curl.
  Never turn it off for any other address.
- To see which certificate the server sends:
  `openssl s_client -connect <public-ip>:443 </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer -dates`

A trusted certificate needs a domain name pointing at the server (for example with cert-manager and Let's Encrypt).
That is out of scope while the public address changes at every start; it is listed as a follow-up.

## 11. Monitoring and logs

What we built and why is in [ADR-0015](adr/0015-monitoring.md). In short:

| Part | DEV | PROD |
| --- | --- | --- |
| Prometheus, Alertmanager, node-exporter, kube-state-metrics (Argo CD app `monitoring`, namespace `monitoring`) | Yes | Yes |
| What to watch and the six alert rules (Argo CD app `flynest-monitoring`, folder `deploy/monitoring/`) | Yes | Yes |
| Alerts by email (SNS topic `trainee-30259-flynest-sns-alerts`) | No | Yes |
| Logs to CloudWatch (Argo CD app `logging`, Fluent Bit) | No | Yes |

### 11.1 Open Prometheus in DEV

You need two connections, one inside the other. `kubectl port-forward` makes Prometheus reachable on port 9090 inside the dev VM, and the SSH option `-L` carries port 9090 from the laptop into the VM.

1. PowerShell, in `infra\vagrant`: `vagrant ssh dev -- -L 9090:localhost:9090`
2. Inside that session: `sudo kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090`
3. On the laptop, open `http://localhost:9090`. **Status → Target health** lists every target. **Alerts** lists the six rules.
4. When you are done, press Ctrl+C, then type `exit`.

Useful queries: `up` (1 means the last scrape worked), `count(up)` (16 targets), and `up == 0` (should be empty).

### 11.2 Ask PROD's Prometheus

Open a shell on the server (section 4). The Prometheus image has no `wget` or `curl`, but it has `promtool`, Prometheus's own tool:

```
sudo kubectl -n monitoring exec prometheus-monitoring-kube-prometheus-prometheus-0 -c prometheus -- promtool query instant http://localhost:9090 'count(up)'
```

The answer looks like `{} => 16 @[…]`: 16 targets. Replace the query with `'up == 0'` to list the targets that are down; an empty answer means none are.

### 11.3 Send a test alert (PROD)

Inside the server shell. This adds a fake alert with Alertmanager's own tool, `amtool`:

```
sudo kubectl -n monitoring exec alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager -- amtool alert add TestAlert severity=warning service=test '--annotation=summary="Test alert from FlyNest PROD"' --alertmanager.url=http://localhost:9093
```

Within about a minute, an email "[FlyNest PROD] TestAlert (firing)" arrives; about five minutes later, a second email says "(resolved)". If no email arrives, read Alertmanager's last lines:
`sudo kubectl -n monitoring logs alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager --tail 20`

### 11.4 Read the logs (CloudWatch, PROD)

From WSL. Each service has its own log group, `/trainee-30259/flynest/<service>`, kept for 7 days:

```
aws logs tail /trainee-30259/flynest/booking-service --since 10m --profile flynest --region us-east-1
```

Health checks are logged at "debug" level, which is not printed, so a quiet service writes almost nothing. Run the smoke test (10.3) to create real requests. The `web` group stays almost empty, because nginx's access log is off; the backend services log every request with its request ID.

### 11.5 Problems we have met

| Problem | Cause | What to do |
| --- | --- | --- |
| No pods in `monitoring` right after `vagrant up` | The VM has just started; k3s needs a few minutes | Wait a few minutes and look again |
| `flynest-monitoring` stays OutOfSync with "no matches for kind ServiceMonitor" | It synced before the monitoring app had installed that type, and all 10 retries ran out (very slow start) | Start a new sync by hand, inside the server or VM: `sudo kubectl -n argocd patch application flynest-monitoring --type merge -p '{"operation":{"initiatedBy":{"username":"sujoy"},"sync":{"revision":"main"}}}'` |
| No alert emails after a rebuild (10.7) | `destroy-all.sh` deleted the SNS topic; the new topic has a new subscription | Click "Confirm subscription" in the new email from AWS Notifications (look in Spam too) |
| "Server time is out of sync" on the Prometheus page in DEV | The dev VM's clock fell behind after the VM was halted | Harmless; graphs may look shifted by about a minute |
| Email "[FlyNest PROD] RedisDown" | Redis has not been ready for 2 minutes. Login still works, but its rate limit is off, and search runs without its cache | `sudo kubectl -n flynest get pods -l app=redis`. If it is not `1/1 Running`, delete the pod so a new one starts: `sudo kubectl -n flynest delete pod -l app=redis` (Redis holds no data). A "resolved" email follows |
| Email "[FlyNest PROD] NodeMemoryHigh" | The server has used more than 85% of its memory for 10 minutes. On 23 Dec k3s itself held 1.5 GB after a large installation | `free -m` (look at `available`) and `ps -eo rss,comm --sort=-rss \| head`. If `k3s-server` is far above 1,000 MB, restart it: `sudo systemctl restart k3s`. Pods keep running; the control part is away for about 30 seconds. `kubectl top nodes` shows a lower number than Grafana; trust Grafana |
| Email "[FlyNest PROD] PodCrashLooping" | A pod restarted more than 3 times in 15 minutes | `sudo kubectl -n flynest describe pod <name>`, part `Last State`. Exit code `137`: out of memory. `0`: Kubernetes stopped it, because its health check got no answer; look at the server's CPU and memory at that time. Any other code: a fault in the program, see `sudo kubectl -n flynest logs <name> --previous`; if it began with a release, roll back (9.7) |
| Email "[FlyNest PROD] NodeDiskHigh" | The server's disk is more than 80% full | `df -h /`, then remove images nobody uses: `sudo k3s crictl rmi --prune` |
| Email "[FlyNest PROD] HighLatency" | One service answers slowly | Grafana, "FlyNest services", to see which one; `sudo kubectl -n flynest get hpa` shows if it already has 3 pods (15); `sudo kubectl top nodes` shows if the server is full |
| Email "[FlyNest PROD] DeadLetterQueueNotEmpty" | An email could not be sent three times, and waits in `notifications.dlq` | `sudo kubectl -n flynest logs deploy/notification-service --tail=50` for the reason, and check that Mailpit runs. The booking itself is not affected |

### 11.6 Grafana for DEV and PROD (ops VM)

One Grafana on the ops VM shows both environments ([ADR-0015](adr/0015-monitoring.md)). Its data sources and
dashboards are files in `infra/grafana/`; changes made in the web page are not kept.

- **DEV** is always there: Grafana reads `192.168.56.10:30090` over the VirtualBox network.
- **PROD** shows numbers only while **you** have the tunnel open on the laptop (below). The trainee
  permissions boundary does not let any user we create open Session Manager sessions, so the tunnel runs
  under your own AWS sign-in.

**Admin password (once, WSL).** The file is git-ignored. The first command makes the folder; the second makes a
random password without a line break (`tr -d '\n'` removes it). Then `vagrant provision ops` sets it.

```bash
mkdir -p secrets/grafana
```
```bash
openssl rand -base64 24 | tr -d '\n' > secrets/grafana/admin-password
```

**After PROD got a new server** (13), stop the tunnel with Ctrl+C and start it again: it reads the server's ID only when it
starts.

**Open Grafana:** `http://192.168.56.20:3000`, user `admin`, password from `secrets/grafana/admin-password`.
Dashboards → FlyNest → **FlyNest platform**. Choose DEV or PROD with **Environment** at the top.

**One-time Windows setup (PowerShell as administrator).** WSL 1 shares Windows' network, so the tunnel started
in WSL listens on Windows' `127.0.0.1:9091`. The ops VM cannot reach that address, so a forwarding rule passes
`192.168.56.1:9091` (the laptop on the VirtualBox network only, not the Wi-Fi) on to it. The firewall rule lets only
the ops VM in. Both rules stay after a restart.

```powershell
netsh interface portproxy add v4tov4 listenaddress=192.168.56.1 listenport=9091 connectaddress=127.0.0.1 connectport=9091
```
```powershell
New-NetFirewallRule -DisplayName "FlyNest Grafana to PROD tunnel" -Direction Inbound -Protocol TCP -LocalAddress 192.168.56.1 -LocalPort 9091 -RemoteAddress 192.168.56.20 -Action Allow
```

Check the forwarding rule (it should list `192.168.56.1  9091  127.0.0.1  9091`):

```powershell
netsh interface portproxy show v4tov4
```

**Open the PROD tunnel (WSL, PROD running).** It prints the exact `aws ssm start-session` command it runs, then
waits with `Waiting for connections...`. Leave the window open while you use Grafana; press Ctrl+C to close it.
AWS closes a session after 20 minutes without traffic (for example, while you look only at DEV); the script then
opens it again by itself after 5 seconds. Session Manager costs nothing extra for EC2 servers.

```bash
bash scripts/server.sh tunnel
```

| Problem | Cause | What to do |
| --- | --- | --- |
| PROD graphs empty, DEV fine | The tunnel is closed, or the PROD server is stopped | Start the server if needed (`bash scripts/server.sh start`), then open the tunnel |
| PROD graphs empty with the tunnel open | The Windows forwarding or firewall rule is missing | Check with `netsh interface portproxy show v4tov4`; add the rules above |
| The tunnel says `TargetNotConnected` | The server started less than a few minutes ago | Wait 2 to 3 minutes and run it again |
| PROD graphs empty after a while, tunnel window shows `Exiting session` | AWS closed the idle session (20 minutes without traffic) | The script reopens it within 5 seconds; click Refresh in Grafana. If the window shows the prompt again, run the script again |
| `AccessDeniedException ... document/AWS-StartPortForwardingSessionToRemoteHost` | The trainees' group policy allows only the plain port-forwarding type | Use `scripts/server.sh tunnel`, which uses `AWS-StartPortForwardingSession` |
| DEV graphs empty | The dev VM is off, or Prometheus is not ready yet | `vagrant up dev`, wait a few minutes |
| Cannot log in as `admin` | The password was changed in the web page, or the file changed | `vagrant provision ops` sets it again from the file |

### 11.7 Alarms from outside the server (CloudWatch, PROD)

Six CloudWatch alarms watch PROD from outside ([ADR-0015](adr/0015-monitoring.md)). Each sends an email when it
starts (`ALARM`) and when it ends (`OK`). None fires while the server is stopped.

| Alarm (`trainee-30259-flynest-alarm-...`) | Email means | What to do |
| --- | --- | --- |
| `status-check` | AWS's health check of the server failed | `bash scripts/server.sh stop`, wait until `stopped`, then `start` (AWS moves it to healthy hardware) |
| `cpu-high` | CPU above 80% for 10 minutes | Grafana PROD: which pod uses the CPU (11.6) |
| `cpu-extra-cost` | Extra CPU credits today are worth more than US$0.50 | Look for a busy pod; record it in `docs/cost-record.md` |
| `heartbeat` | The server runs, but its monitoring sent no heartbeat for 15 minutes | `sudo kubectl -n monitoring get pods` on PROD; Prometheus or Alertmanager is down |
| `memory-high` | Memory above 90% for 10 minutes | `sudo kubectl top pods -A --sort-by=memory` on PROD |
| `disk-high` | The root disk is more than 85% full | `sudo du -xh / --max-depth=2 \| sort -h \| tail` on PROD |

**List the alarms and their state (WSL):**

```bash
aws cloudwatch describe-alarms --profile flynest --region us-east-1 --alarm-name-prefix trainee-30259-flynest --query "MetricAlarms[].[AlarmName,StateValue]" --output table
```

**Check that the heartbeat arrives** (a number about every minute, WSL). Change the times to the last 15 minutes, in UTC.

```bash
aws cloudwatch get-metric-statistics --profile flynest --region us-east-1 --namespace FlyNest --metric-name Heartbeat --dimensions Name=Environment,Value=prod --start-time 2026-12-17T16:00:00Z --end-time 2026-12-17T16:15:00Z --period 60 --statistics Sum --output table
```

**The CloudWatch agent on a server that already runs.** A new server installs it by itself (bootstrap step 11).
The current server needs the same step once by hand, in a Session Manager shell (section 4). The first command
downloads the pinned agent; the second installs it; the third writes its settings (paste all of it, up to `AGENT`);
the fourth loads the settings and starts the agent, also after every reboot.

```bash
curl -sfL -o /tmp/amazon-cloudwatch-agent.deb https://amazoncloudwatch-agent.s3.amazonaws.com/ubuntu/amd64/1.300075.0b2061/amazon-cloudwatch-agent.deb
```
```bash
sudo dpkg -i /tmp/amazon-cloudwatch-agent.deb
```
```bash
sudo tee /opt/aws/amazon-cloudwatch-agent/etc/flynest.json > /dev/null <<'AGENT'
{
  "agent": { "metrics_collection_interval": 60, "run_as_user": "cwagent" },
  "metrics": {
    "namespace": "FlyNest",
    "append_dimensions": { "InstanceId": "${aws:InstanceId}" },
    "metrics_collected": {
      "mem": { "measurement": ["mem_used_percent"] },
      "disk": { "measurement": ["used_percent"], "resources": ["/"], "drop_device": true }
    }
  }
}
AGENT
```
```bash
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl -a fetch-config -m ec2 -c file:/opt/aws/amazon-cloudwatch-agent/etc/flynest.json -s
```

**Test the heartbeat alarm (PROD running).** Silence the `Watchdog` alert for 30 minutes, inside the PROD server.
Alertmanager then stops sending the heartbeat. The alarm needs three empty 5-minute periods plus CloudWatch's own
delay, so the `heartbeat` alarm email arrives after about 20 to 25 minutes.

```bash
sudo kubectl -n monitoring exec alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager -- amtool silence add alertname=Watchdog --duration=30m --comment="T3.2.3 heartbeat test" --alertmanager.url=http://localhost:9093
```

The command prints the silence's ID. To end the test early, expire it (put the ID in place of `<ID>`). The `OK`
email follows within about 5 minutes.

```bash
sudo kubectl -n monitoring exec alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager -- amtool silence expire <ID> --alertmanager.url=http://localhost:9093
```

### 11.8 Service levels and dashboards

The two service levels, how they are measured and the burn alerts are in [docs/slo.md](slo.md): booking
availability 99.5%, and 95% of searches under 250 ms, both in business hours (09:00 to 17:00 Dhaka).

Grafana (11.6), folder **FlyNest**, has four dashboards, all loaded from `infra/grafana/dashboards/` and all with the
DEV / PROD **Environment** switch:

| Dashboard | Shows |
| --- | --- |
| FlyNest platform | Node CPU, memory, disk and CPU steal; CPU and memory per pod |
| FlyNest services | Requests per second, server errors and p95 response time per service; restarts; RabbitMQ queues |
| FlyNest business | Bookings, payments, seat holds and refunds per hour; refunded taka; search cache hits |
| FlyNest service levels | Both service levels and the error budget for the selected time; the burn rate |

To change a dashboard, edit its JSON file in Git; changes made in the web page cannot be saved. The ops VM reads
the files from the laptop folder (`/vagrant`), so restart Grafana there to load them again (`vagrant provision ops`
does not restart it when nothing else changed):

```bash
docker restart vagrant-grafana-1
```

Use plain `docker` commands for this. A `docker compose` command typed in the ops VM stops with "required
variable DOCKER_GID is missing a value", because only `ops-setup.sh` sets that value.

| Problem | Cause | What to do |
| --- | --- | --- |
| Service level panels say "No requests yet" (grey) | Outside business hours there are no values by design, or there were no requests (for example, no searches in PROD) | Choose a time range that includes 09:00 to 17:00 on a working day, or wait for real traffic |
| "Error budget left" is far below 0% for a short time range | The budget is small for a short range: a few minutes of errors use it many times over | Judge the budget over 24 hours or longer |
| `BookingErrorBudgetFastBurn` email | About 7% of booking requests fail now | FlyNest services dashboard, then 11.7; after a release, see 9.8 |
| `BookingErrorBudgetSlowBurn` email | A slower problem that will use the budget within days | Look at the errors per service; plan a fix before the budget is gone |

## 12. Daily data export (S3 and Databricks)

Every day at 16:30 Dhaka time, the CronJob `daily-export` in PROD exports the rows of `bookings`, `payments` and
`flights` changed that day, copies them to the raw bucket and to the Databricks volume, and starts the Databricks
job ([ADR-0016](adr/0016-daily-export.md)). Each run adds new files; raw files are never changed:

- S3: `s3://trainee-30259-flynest-s3-data-raw/<table>/date=YYYY-MM-DD/run=<UTC time>.jsonl`, and `manifest/…` with
  the row count and amount per table.
- Databricks: the same files in `/Volumes/workspace/flynest/raw/`, then the job `trainee-30259-flynest-daily-pipeline`
  in the Free Edition workspace `https://dbc-5778f818-1694.cloud.databricks.com`.

The commands below run on the PROD server (Session Manager, section 4), except the S3 one (laptop, WSL).

**Check the last runs.** The list shows each run and whether it is `Complete` or `Failed`. Then read a run's two
steps, with the name from the list.

```bash
sudo kubectl -n flynest get jobs
```
```bash
sudo kubectl -n flynest logs job/<name> -c export
```
```bash
sudo kubectl -n flynest logs job/<name> -c upload
```

A good run's upload log starts with `AWS identity: …assumed-role/trainee-30259-flynest-role-export/…` and ends
with the Databricks `run_id` and `Export finished`.

**See the files in S3** (laptop, WSL; put in the date):

```bash
aws s3 ls s3://trainee-30259-flynest-s3-data-raw/bookings/date=2026-12-18/ --profile flynest
```

**Run it now, by hand.** The name must be new each time (for example `export-manual-5`).

```bash
sudo kubectl -n flynest create job export-manual-5 --from=cronjob/daily-export
```

**Export an earlier day again.** Write the Job to a file, set `RUN_DATE` to the day (for example `"2026-12-18"`)
in the editor, then create it. The new files are added next to the earlier ones, and Databricks processes that day.
Keep the name `export-manual-<number>`: the alert `DailyExportFailed` watches only `daily-export-…` and `export-manual-…`.

```bash
sudo kubectl -n flynest create job export-manual-6 --from=cronjob/daily-export --dry-run=client -o yaml > export-manual-6.yaml
```
```bash
nano export-manual-6.yaml
```
```bash
sudo kubectl -n flynest apply -f export-manual-6.yaml
```

**The `DailyExportFailed` email.** A run failed; failed runs are not retried by themselves. Read its logs (above),
fix the cause, run it again by hand, then delete the failed Job so the alert clears ("resolved" email):

```bash
sudo kubectl -n flynest delete job <failed name>
```

| Problem | Cause | What to do |
| --- | --- | --- |
| The export step fails (`psql` error) | PostgreSQL is not ready, or a password changed | `sudo kubectl -n flynest get pods`; wait for `postgres-0`, then run it again by hand |
| The upload step fails at the first `aws` command | The Job could not switch into the export role | Check that `trainee-30259-flynest-role-export` exists (`terraform -chdir=infra/terraform/prod plan` shows no change) |
| `curl: (22) … 403` after "Uploading the same files" | The Databricks token is wrong or expired (30 days), or `DATABRICKS_HOST` is a different workspace | Make a new token in the Free Edition workspace (Settings, Developer, Access tokens), save it in `secrets/databricks-token`, raise `secrets_version` in `infra/terraform/prod/app-secrets.tf`, run `terraform apply`, then run the export again |
| No run on a day | PROD was stopped at 16:30 | Export that day again (above) once PROD runs |


## 13. Database backups and restore

Three times a day while PROD runs (08:40, 12:40 and 16:40 Dhaka time), the CronJob `db-backup` dumps all five
databases with `pg_dump` and copies the dumps to the backup bucket with its own role
([ADR-0017](adr/0017-backup-strategy.md)). At most about four hours of changes can be lost. Dumps are kept 7 days:

- S3: `s3://trainee-30259-flynest-s3-backup/pg/<database>/<UTC time>.dump`, one file per database per run.

The commands below run on the PROD server (Session Manager, section 4), except where it says laptop.

**Check the last runs.** The list shows each run and whether it is `Complete` or `Failed`. Then read a run's two
steps, with the name from the list.

```bash
sudo kubectl -n flynest get jobs
```
```bash
sudo kubectl -n flynest logs job/<name> -c dump
```
```bash
sudo kubectl -n flynest logs job/<name> -c upload
```

A good run's dump log lists the five databases with their sizes. Its upload log starts with
`AWS identity: …assumed-role/trainee-30259-flynest-role-backup/…`, lists five `s3://` paths and ends with
`Backup finished`.

**See the dumps in S3** (laptop, WSL; one folder per database):

```bash
aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/ --profile flynest
```

**Back up now, by hand.** Do this before a risky change, a failure test or a rebuild, and before a restore. The name must be new each
time (for example `backup-manual-2`).

```bash
sudo kubectl -n flynest create job backup-manual-1 --from=cronjob/db-backup
```

**Disk snapshots are not possible.** The academy's policies deny `ec2:CreateSnapshot` to trainees, even by
hand (tested 21 Dec, ADR-0017). If the server or its disk is lost, use the next steps.

**Bring back the whole server.** Measured on 23 Dec: 26 minutes, with every booking back
([recovery drill](reports/recovery-drill.md)). **This deletes the PROD server and its disk for good.** If the old server
still answers, make a last backup first (above).

1. Find the newest backup run (laptop). Its name is the time in the file name, for example `20261223T034047Z`:

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/ --profile flynest
   ```

   This run must have five files, so this must print `5`:

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/ --recursive --profile flynest | grep -c <run>
   ```

2. Copy the restore script to S3, so the new server can read it (laptop):

   ```bash
   aws s3 cp scripts/restore-all.sh s3://trainee-30259-flynest-s3-backup/tools/restore-all.sh --profile flynest
   ```

3. Replace the server (laptop). Type `yes` only if the plan says `1 to add` and `1 to destroy`, and replaces nothing but
   `aws_instance.app`:

   ```bash
   terraform -chdir=infra/terraform/prod apply -replace=aws_instance.app
   ```

4. The new server has a new ID. Wait about 3 minutes, then connect to it:

   ```bash
   terraform -chdir=infra/terraform/prod output -raw instance_id
   ```
   ```bash
   aws ssm start-session --profile flynest --region us-east-1 --target <new ID>
   ```

5. On the server, check every minute until all six apps are Synced and Healthy (about 6 minutes after its start):

   ```bash
   sudo kubectl -n argocd get applications
   ```

6. Restore all five databases. It must end with `All five databases are restored`:

   ```bash
   sudo /snap/bin/aws s3 cp s3://trainee-30259-flynest-s3-backup/tools/restore-all.sh /tmp/restore-all.sh
   ```
   ```bash
   sudo bash /tmp/restore-all.sh <run>
   ```

7. Run the smoke test with the new address (10.3); `bash scripts/server.sh status` shows it.

**Restore one database from S3.** Measured on 21 Dec for `bookings`: 9 minutes 17 seconds from the loss to the
data back; the restore steps alone take about 3 minutes. The example restores `bookings`; for another database,
change the database name, its user (`auth_user`, `flight_user`, `booking_user`, `payment_user`,
`notification_user`) and the programs to restart.

Watch the prompt: `bjit@…$` is the laptop, a bare `$` is the PROD server. Every step below runs on the server, where
the `aws` commands use the server's own read-only access to the dumps. The session closes after 20 minutes
without typing, so run the steps in one go.

1. If the database still exists but is damaged, take a fresh dump first (`backup-manual-<n>`, above), then remove it:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "DROP DATABASE bookings WITH (FORCE);"
   ```

2. List the dumps; the newest is at the bottom:

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/ --region us-east-1
   ```

3. Download it (put in its name), and copy it into the database pod:

   ```bash
   aws s3 cp s3://trainee-30259-flynest-s3-backup/pg/bookings/<file name> /tmp/bookings.dump --region us-east-1
   ```
   ```bash
   sudo kubectl -n flynest cp /tmp/bookings.dump postgres-0:/tmp/bookings.dump
   ```

4. Create the empty database for its own user, and restore into it. `pg_restore` prints nothing when it succeeds:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "CREATE DATABASE bookings OWNER booking_user;"
   ```

   Only its own user may connect to it. Without this step every other service's user could:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "REVOKE ALL ON DATABASE bookings FROM PUBLIC;"
   ```

   The daily export's read-only user needs its right back (only for `bookings`, `payments` and `flights`):

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "GRANT CONNECT ON DATABASE bookings TO export_reader;"
   ```

   Now restore the data:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- pg_restore -U postgres --dbname=bookings --exit-on-error /tmp/bookings.dump
   ```

5. Restart the programs that use it, so they open new connections (booking-service is a Rollout, so its pod is
   deleted and started again; hold-expiry is a Deployment), and wait for `1/1 Running`:

   ```bash
   sudo kubectl -n flynest delete pod -l app=booking-service
   ```
   ```bash
   sudo kubectl -n flynest rollout restart deployment hold-expiry
   ```
   ```bash
   sudo kubectl -n flynest get pods -l 'app in (booking-service,hold-expiry)'
   ```

6. Check the rows, then remove both dump copies (they hold customer data):

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -d bookings -c "SELECT count(*) FROM bookings;"
   ```
   ```bash
   sudo kubectl -n flynest exec postgres-0 -- rm /tmp/bookings.dump
   ```
   ```bash
   rm /tmp/bookings.dump
   ```

While a database is missing, booking requests fail, and the `HighErrorRate` alert emails after about 7 minutes (only
when there is traffic). It sends a "resolved" email a few minutes after the restore.

**The `DbBackupFailed` email.** A run failed; failed runs are not retried by themselves. Read its logs (above),
fix the cause, back up again by hand, then delete the failed Job so the alert clears ("resolved" email):

```bash
sudo kubectl -n flynest delete job <failed name>
```

| Problem | Cause | What to do |
| --- | --- | --- |
| The dump step fails (`pg_dump` error) | PostgreSQL is not ready, or a database password changed | `sudo kubectl -n flynest get pods`; wait for `postgres-0`, then back up again by hand |
| The upload step fails at the first `aws` command | The Job could not switch into the backup role | Check that `trainee-30259-flynest-role-backup` exists (`terraform -chdir=infra/terraform/prod plan` shows no change) |
| `AccessDenied` on `s3 cp` | The dump path is outside `pg/`, or the role's policy changed | Compare `upload.sh` and the `AddDumps` statement in `infra/terraform/prod/iam.tf` |
| No run at 08:40 | PROD started late (the run is skipped after 10 minutes) | Back up by hand once PROD runs |

## 14. Network and pod security

**What is closed.** Ports 80 and 443 answer only the office. Inside the `flynest` namespace every connection is blocked
unless [network-policies.yaml](../deploy/base/network-policies.yaml) allows it, and no pod may run as root.

**The website does not open from the office.** The office's address may have changed. Check it (laptop):

```bash
curl https://checkip.amazonaws.com
```

If it is not the one in `allowed_cidrs` ([network.tf](../infra/terraform/prod/network.tf)), change it there, then:

```bash
terraform -chdir=infra/terraform/prod apply
```

The plan must show only the security group changing. Session Manager works from anywhere, so you are never locked out.

**Test the network policies** (PROD server or `vagrant ssh dev`). First find the web pod's name:

```bash
sudo kubectl -n flynest get pods -l app=web
```

The web pod must **not** reach the database. This must end with an error:

```bash
sudo kubectl -n flynest exec <web pod> -- nc -zv -w 5 postgres 5432
```

notification-service must reach it. This must print `connected`:

```bash
sudo kubectl -n flynest exec deploy/notification-service -- python -c "import socket; socket.create_connection(('postgres', 5432), 5); print('connected')"
```

The smoke test (10.2, 10.3) proves the other connections: login, search, booking, payment and email.

**Add a connection.** A service that must call another one needs two rules in `network-policies.yaml`: `egress` at the
caller and `ingress` at the service it calls. Merge it, test it in DEV, then release it (9.7).

| Problem | Cause | What to do |
| --- | --- | --- |
| A new or changed app gets `Connection refused` or a timeout to another app | No policy allows it, or its pods have no `app` label | Add the two rules (above) |
| `violates PodSecurity "restricted"` when a pod is created | The pod could run as root, or keeps extra rights | Give it the same `securityContext` as the other pods in `deploy/base` |
| A Job fails in its first seconds with a connection error | The policies need a few seconds to learn a new pod's address | Wait for the target first, as the `wait-for-postgres` step in `deploy/base/migrations.yaml` does (found in DEV on 22 Dec: all five migrations failed without it) |
| `wait-for-postgres` never ends, but PostgreSQL is healthy | `pg_isready` needs a user name. Without `-U`, a user number that the image does not know gets "no attempt" (found in DEV on 22 Dec) | Keep `-U postgres` in the command. Check by hand: `sudo kubectl -n flynest exec <pod> -c wait-for-postgres -- pg_isready -h postgres -U postgres` |
| A merge changed only Jobs, and nothing happens | The Jobs are Argo CD hooks. Argo CD does not compare hooks with Git, so the app stays Synced and no sync starts | Start one by hand: `sudo kubectl -n argocd patch application flynest --type merge -p '{"operation":{"initiatedBy":{"username":"sujoy"},"sync":{"revision":"main"}}}'` (in PROD, `release/prod` instead of `main`) |
| `AccessDenied` on the backup bucket from the laptop | Only my own user may use it from outside the VPC | Use `--profile flynest` |

**Everything is broken after a policy change.** Release the version before it: revert the pull request, then 9.7. If that is
too slow, delete the blocking rule on the server; Argo CD puts it back within minutes, so revert it in Git too:

```bash
sudo kubectl -n flynest delete networkpolicy default-deny
```

## 15. Autoscaling and the load test

Three services get more pods when it is busy, from 1 up to 3 ([autoscaling.yaml](../deploy/base/autoscaling.yaml)):

| Service | Grows when | Who decides |
| --- | --- | --- |
| flight-service, booking-service | Its pods use more than 70% of the CPU they reserve | Kubernetes (HPA) |
| notification-service | More than 10 emails per pod wait in RabbitMQ | KEDA, namespace `keda` |

Pods are removed again after 3 quiet minutes. Never set the number of pods by hand: it is put back within seconds.

**See the scaling** (DEV or PROD server). `TARGETS` shows the value now and the limit, `REPLICAS` the number of pods.
KEDA's own entry is called `keda-hpa-notification-service`:

```bash
sudo kubectl -n flynest get hpa -w
```

**Run the load test, in DEV only,** because it makes many bookings. 50 customers search and book for 5 minutes. Keep the
command above open in the DEV shell, then start the test on the ops VM (`vagrant ssh ops`):

```bash
docker run --rm -i -e BASE_URL=http://192.168.56.10 grafana/k6:1.8.3 run - < /vagrant/tests/load/search-and-book.js
```

It ends with a summary. A tick in `THRESHOLDS` means that the service level was held.

**Test the email queue, in DEV only.** This puts 8,000 test emails into RabbitMQ; within about 30 seconds
notification-service should have 3 pods (DEV shell):

```bash
sudo kubectl -n flynest exec -i deploy/notification-service -- python - < /vagrant/tests/load/fill-email-queue.py
```

Results of both tests: [load test report](reports/load-test.md).

| Problem | Cause | What to do |
| --- | --- | --- |
| `TARGETS` shows `<unknown>` | The pod is younger than about a minute, or metrics-server is down | Wait a minute; then `sudo kubectl top pods -n flynest` must show numbers |
| notification-service does not grow, although emails wait | KEDA cannot read the queue | `sudo kubectl -n flynest describe scaledobject notification-service`. `connection refused`: check the KEDA rule of the `rabbitmq` network policy |
| A new pod stays `Pending` | The server has no memory left | `sudo kubectl top nodes`; lower `maxReplicas` in Git |
