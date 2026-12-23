# FlyNest Operations Runbook

| Field | Value |
| --- | --- |
| Version | 2.1 |
| Date | 24 December 2026 |
| Owner | Sujoy (trainee 30259) |
| Applies to | FlyNest PROD, DEV and the CI and monitoring tools |

## Contents

| Chapter | Title | Content |
| --- | --- | --- |
| 1 | [Overview](#1-overview) | Platform, service commitments, access, rules |
| 2 | [Build from zero](#2-build-from-zero) | Tools, secrets, AWS, images, DEV, PROD, acceptance |
| 3 | [Routine operation](#3-routine-operation) | Start, stop, health, logs, databases, cost, VMs |
| 4 | [Release and rollback](#4-release-and-rollback) | Release path, DEV, PROD, canary, failed releases |
| 5 | [Changes and maintenance](#5-changes-and-maintenance) | Restart, scale, settings, secrets, firewall |
| 6 | [Monitoring](#6-monitoring) | Service levels, Grafana, Prometheus |
| 7 | [Alert response](#7-alert-response) | One response for each alert |
| 8 | [Incident response](#8-incident-response) | Assessment and seven failure types |
| 9 | [Daily data pipeline](#9-daily-data-pipeline) | Run, check, backfill, failures |
| 10 | [Backup and restore](#10-backup-and-restore) | Backup, test of a backup, one database, whole server |
| 11 | [Security](#11-security) | Controls, network isolation, secret scan, certificate |
| 12 | [Failure and verification tests](#12-failure-and-verification-tests) | Pod, database, Redis, RabbitMQ, server, release, autoscaling |
| 13 | [Rebuild and removal](#13-rebuild-and-removal) | DEV, all environments, final removal |
| Appendix | [Revision history](#appendix-revision-history) | Versions and changes |

**Quick reference**

| Task | Section |
| --- | --- |
| Start or stop PROD | [3.2](#32-start-or-stop-prod) |
| Check platform health | [3.3](#33-check-platform-health) |
| Run the smoke test | [3.4](#34-run-the-smoke-test) |
| Read and search logs | [3.5](#35-read-and-search-logs) |
| View metrics | [6.3](#63-view-metrics-in-grafana) |
| Release to PROD | [4.3](#43-release-to-prod) |
| Roll back PROD | [4.4](#44-roll-back-prod) |
| Restart a service | [5.1](#51-restart-a-service) |
| Scale a service | [5.2](#52-scale-a-service) |
| Rotate a secret | [5.4](#54-rotate-an-application-secret) |
| Change a firewall rule | [5.7](#57-change-a-firewall-rule) |
| Respond to an alert | [7.1](#71-alert-overview) |
| Diagnose an incident | [8.1](#81-initial-assessment) |
| Run the daily data pipeline | [9.2](#92-run-the-pipeline-now) |
| Backfill an earlier day | [9.4](#94-backfill-an-earlier-day) |
| Back up the databases | [10.2](#102-back-up-the-databases-now) |
| Restore one database | [10.4](#104-restore-one-database) |
| Restore the whole server | [10.5](#105-restore-the-whole-server) |
| Test a backup without risk | [10.7](#107-verify-a-backup) |
| Demonstrate a failure and its recovery | [12.1](#121-overview) |
| Rebuild an environment | [13.1](#131-select-the-procedure) |

## 1. Overview

### 1.1 Platform

FlyNest is a flight-booking platform. It runs as containers on Kubernetes (k3s). Git holds the complete configuration, and
Argo CD deploys it.

**Environments**

| Environment | Location | Address | Purpose |
| --- | --- | --- | --- |
| PROD | One AWS EC2 server, `us-east-1` | Public address, new after every start | Live service |
| DEV | Laptop VM `dev` | [http://192.168.56.10](http://192.168.56.10) | Test of every change before release |
| ops | Laptop VM `ops` | Jenkins [http://192.168.56.20:8080](http://192.168.56.20:8080), Grafana [http://192.168.56.20:3000](http://192.168.56.20:3000) | Build, release and monitoring |

**Services**

| Component | Function | Workload type |
| --- | --- | --- |
| `web` | Website | Rollout (canary) |
| `auth-service` | Accounts and login | Deployment |
| `flight-service` | Search, fares and seats | Rollout (canary), autoscaled |
| `booking-service`, `hold-expiry` | Bookings, and release of unpaid seats | Rollout (canary), autoscaled; Deployment |
| `payment-service` | Simulated payments | Deployment |
| `notification-service` | Confirmation emails | Deployment, autoscaled |
| `postgres-0` | Five databases, one for each service | StatefulSet |
| `rabbitmq-0` | Messages between services | StatefulSet |
| `redis` | Search cache and login rate limit | Deployment |

### 1.2 Service commitments and escalation

**Service commitments**

| Commitment | Target | Reference |
| --- | --- | --- |
| Service hours | Working days, 08:00 to 17:00 (Dhaka), office network only | Section [3.1](#31-service-hours) |
| Booking availability | 99.5% of requests succeed | [Service levels](slo.md) |
| Search response time | 95% of searches within 250 ms | [Service levels](slo.md) |
| Recovery time | Under 30 minutes | [Recovery plan](07-recovery.md) |
| Maximum data loss | 4 hours | [Recovery plan](07-recovery.md) |

**Escalation**

| Level | Contact | Condition |
| --- | --- | --- |
| 1 | Sujoy | Every alert and incident |
| 2 | Engineering lead | Customers affected for more than a few minutes, suspected data loss, or a leaked secret |

### 1.3 Access

Each procedure states where its commands run.

| Name | Prompt | Description |
| --- | --- | --- |
| Workstation | `<user>@…/FlyNest$` | WSL terminal in the repository root |
| PowerShell | `PS …\infra\vagrant>` | Windows terminal in `infra\vagrant` |
| PROD server | `$` | Session Manager shell on the AWS server |
| DEV VM | `vagrant@flynest-dev:~$` | Shell on the DEV cluster |
| ops VM | `vagrant@flynest-ops:~$` | Shell on the Jenkins and Grafana VM |

SSH is not available. The user on the PROD server is `ssm-user`; administrative commands require `sudo`. AWS closes a session after
20 minutes without input.

**PROD server**

1. Read the server ID:

   ```bash
   terraform -chdir=infra/terraform/prod output -raw instance_id
   ```

2. Open the session:

   ```bash
   aws ssm start-session --profile flynest --region us-east-1 --target <server ID>
   ```

**DEV VM and ops VM** (PowerShell)

```powershell
vagrant ssh dev
```
```powershell
vagrant ssh ops
```

**Troubleshooting:** `TargetNotConnected` indicates that PROD is stopped or still starting. See section [3.2](#32-start-or-stop-prod).

**The session does not open:** check that the server's agent is online. Expected: `Online`.

```bash
aws ssm describe-instance-information --profile flynest --region us-east-1 --filters "Key=InstanceIds,Values=<server ID>" --query "InstanceInformationList[].PingStatus"
```

### 1.4 Operating rules

1. Configuration changes are made in Git. Argo CD reverts manual changes to managed objects.
2. Every change is tested in DEV before it is released to PROD.
3. PROD changes only through the release job and its approval (section [4.3](#43-release-to-prod)).
4. Secrets are never printed, committed or shown on a shared screen.
5. Text in angle brackets, such as `<pod>`, is replaced before a command is run.
6. From chapter 3, the commands contain the values of the current installation, such as the prefix `trainee-30259`. Another installation uses
   its own values from section [2.5](#25-prepare-the-repository).

## 2. Build from zero

This chapter builds the complete platform on a new laptop, without saved images or data. The sections are completed in order.

**Precondition:** the AWS account contains no FlyNest resources. Existing resources are removed first (section [13.4](#134-remove-the-platform)).

**Notation:** a command with a placeholder, such as `<prefix>`, is followed by an example. The example shows the original command of the current
installation, unless stated otherwise.

### 2.1 Select the build path

| Situation | Path |
| --- | --- |
| New laptop or new AWS account, and no saved images | This chapter, in the given order |
| Everything was destroyed with [destroy-all.sh](../scripts/destroy-all.sh), and its saved images exist | Section [13.3](#133-destroy-and-rebuild-all-environments) |
| Only DEV, or only the PROD server | Section [13.1](#131-select-the-procedure) |

**Order and reason**

| Step | Result | Required by |
| --- | --- | --- |
| Tools, repository, Databricks, secrets | Input for the build | Every later step |
| AWS and the ops VM | Image repositories, server, Jenkins | The image build |
| Image build | Signed images in ECR | DEV |
| DEV | A tested release | The PROD release |
| PROD | The live platform | Alerts, backups, daily report |

### 2.2 Requirements

| Item | Requirement |
| --- | --- |
| Laptop | Windows 11 with hardware virtualization. The two VMs use 8 GB of memory |
| AWS | An account with programmatic access, region `us-east-1`, and permission to create the resources in section [2.13](#213-terraform-stacks) |
| GitHub | An account with access to the FlyNest repository, and permission to add deploy keys to the repository in use |
| Databricks | A Free Edition workspace |
| Email | An address for alerts |

### 2.3 Prepare Windows

Performed once, in PowerShell as administrator.

**Install the programs**

1. Install Git, VirtualBox and Vagrant:

   ```powershell
   winget install --id Git.Git
   ```
   ```powershell
   winget install --id Oracle.VirtualBox
   ```
   ```powershell
   winget install --id Hashicorp.Vagrant
   ```

2. Install WSL with Ubuntu. The option `--enable-wsl1` is required for step 2 of the next table.

   ```powershell
   wsl --install --enable-wsl1 -d Ubuntu
   ```

3. Restart Windows, open **Ubuntu** from the Start menu, and create the Linux user name and password.

**Release the virtualization for VirtualBox**

VirtualBox requires exclusive use of the processor's virtualization, which WSL 2, Hyper-V and Virtualization-Based Security (VBS) otherwise
occupy.

| Step | Command | Reversal |
| --- | --- | --- |
| 1. Back up WSL, only if it already contains data | `wsl --shutdown`, then `wsl --export Ubuntu <folder>\ubuntu-backup.tar` | `wsl --import Ubuntu <new folder> <folder>\ubuntu-backup.tar` |
| 2. Change WSL to version 1 | `wsl --set-version Ubuntu 1`, then `wsl --set-default-version 1` | `wsl --set-version Ubuntu 2` |
| 3. Disable Hyper-V at start | `bcdedit /set hypervisorlaunchtype off` | `bcdedit /set hypervisorlaunchtype auto` |
| 4. Disable the VBS engine at start | `bcdedit /set vsmlaunchtype off` | `bcdedit /deletevalue vsmlaunchtype` |
| 5. Disable VBS | `Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard" -Name EnableVirtualizationBasedSecurity -Value 0` | The same command with `-Value 1` |
| 6. Remove the Virtual Machine Platform | `Disable-WindowsOptionalFeature -Online -FeatureName VirtualMachinePlatform -NoRestart` | `Enable-WindowsOptionalFeature -Online -FeatureName VirtualMachinePlatform` |
| 7. Restart Windows | | |

**Example for step 1,** with an existing folder: `wsl --export Ubuntu C:\Backup\ubuntu-backup.tar`.

**Verification:** `Get-ComputerInfo -Property HyperVisorPresent` returns `False`.

**Note:** WSL 1 cannot run Docker. Images are built and scanned on the ops VM, where the repository is available at `/vagrant`.

### 2.4 Install the tools

All commands of this section run in WSL.

1. Install the basic packages:

   ```bash
   sudo apt update
   ```
   ```bash
   sudo apt install -y git unzip curl gpg openssl python3-venv skopeo
   ```

2. Install Terraform from the HashiCorp repository:

   ```bash
   curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp.gpg
   ```
   ```bash
   echo "deb [signed-by=/usr/share/keyrings/hashicorp.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
   ```
   ```bash
   sudo apt update
   ```
   ```bash
   sudo apt install -y terraform
   ```

3. Install the AWS CLI:

   ```bash
   curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o /tmp/awscli.zip
   ```
   ```bash
   unzip -q /tmp/awscli.zip -d /tmp
   ```
   ```bash
   sudo /tmp/aws/install
   ```

4. Install the Session Manager plugin:

   ```bash
   curl -fsSL https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb -o /tmp/session-manager-plugin.deb
   ```
   ```bash
   sudo dpkg -i /tmp/session-manager-plugin.deb
   ```

5. Install Cosign and Gitleaks in `~/bin`:

   ```bash
   mkdir -p ~/bin
   ```
   ```bash
   curl -fsSL https://github.com/sigstore/cosign/releases/download/v3.0.5/cosign-linux-amd64 -o ~/bin/cosign
   ```
   ```bash
   chmod +x ~/bin/cosign
   ```
   ```bash
   curl -fsSL https://github.com/gitleaks/gitleaks/releases/download/v8.28.0/gitleaks_8.28.0_linux_x64.tar.gz | tar -xz -C ~/bin gitleaks
   ```

6. Install the Databricks CLI:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/databricks/setup-cli/main/install.sh | sudo sh
   ```

7. Configure the AWS access. The profile name `flynest` is used by all scripts and is not changed.

   ```bash
   aws configure --profile flynest
   ```

   | Question | Answer |
   | --- | --- |
   | AWS Access Key ID, AWS Secret Access Key | The access key of the engineer's own AWS user |
   | Default region name | `us-east-1` |
   | Default output format | `json` |

8. Set the author of the commits:

   ```bash
   git config --global user.name "<name>"
   ```

   Example:

   ```bash
   git config --global user.name "Sujoy"
   ```

   ```bash
   git config --global user.email "<email>"
   ```

   Example, with an invented address:

   ```bash
   git config --global user.email "name@example.com"
   ```

9. Create an SSH key for GitHub, and display its public part. Existing keys in `~/.ssh` can be used instead.

   ```bash
   ssh-keygen -t ed25519
   ```
   ```bash
   cat ~/.ssh/id_ed25519.pub
   ```

10. Add the displayed line on GitHub under **profile picture → Settings → SSH and GPG keys → New SSH key**.

**Verification**

| Tool | Verification |
| --- | --- |
| AWS CLI with the profile `flynest` | `aws sts get-caller-identity --profile flynest` |
| Session Manager plugin | `session-manager-plugin --version` |
| Terraform 1.11 or later | `terraform version` |
| Skopeo, Python | `skopeo --version`, `python3 --version` |
| Cosign, Gitleaks | `~/bin/cosign version`, `~/bin/gitleaks version` |
| Databricks CLI | `databricks --version` |
| GitHub access. Expected: `successfully authenticated` | `ssh -T git@github.com` |
| Vagrant 2.4 or later | `vagrant --version` (PowerShell) |
| `vagrant.exe` in WSL | `vagrant.exe --version` |

### 2.5 Prepare the repository

1. In WSL, open the folder that will hold the project. It can be any folder on a Windows drive (`/mnt/c/…`), because Vagrant runs in Windows.
   The Linux home folder (`~`) is not suitable.

   ```bash
   cd <project folder>
   ```

   Example:

   ```bash
   cd /mnt/c/Users/bjit/Desktop
   ```

2. Clone the FlyNest repository. The example contains the address of the current repository.

   ```bash
   git clone git@github.com:<owner>/<repository>.git
   ```

   Example:

   ```bash
   git clone git@github.com:SujoySadhu/FlyNest.git
   ```

3. Open the repository. All later commands run from here, the repository root.

   ```bash
   cd FlyNest
   ```

**Same AWS account and repository:** the preparation is complete. Continue with section [2.6](#26-prepare-databricks).

**Another AWS account or repository:** the repository contains the values of the current installation. Replace them as follows.

| Placeholder | Meaning | Example (current installation) | Location |
| --- | --- | --- | --- |
| `<prefix>` | Prefix of all resource names. It must be unique, because bucket names are unique worldwide | `trainee-30259` | Many files |
| `<account ID>` | AWS account number, 12 digits | `072262450408` | [deploy/](../deploy/) |
| `<owner>/<repository>` | New GitHub repository, if another one is used | `SujoySadhu/FlyNest` | [deploy/argocd/](../deploy/argocd/), [scripts/](../scripts/), [infra/jenkins/jenkins.yaml](../infra/jenkins/jenkins.yaml), Dockerfiles |
| `<alert email>` | Address that receives the alerts | See the files | [infra/terraform/prod/alerts.tf](../infra/terraform/prod/alerts.tf), [data/resources/daily_pipeline.job.yml](../data/resources/daily_pipeline.job.yml) |
| `<network>` | Public address that may open the website. `curl https://checkip.amazonaws.com` shows it; `/32` is added | `103.197.206.34/32` | [infra/terraform/prod/network.tf](../infra/terraform/prod/network.tf) |
| `<boundary>` | Permissions boundary, if the account requires one | `BJIT-ACADEMY-YSD6-DEVOPS-CLOUD-TRAINEES-BOUNDARY` | [infra/terraform/prod/iam.tf](../infra/terraform/prod/iam.tf). Without a boundary, `permissions_boundary` is removed from all roles and users |
| Databricks address and job ID | Workspace and pipeline | See the section | Section [2.6](#26-prepare-databricks) |

**Procedure for each value**

List the files that contain the current value:

```bash
git grep -l "<current value>" -- . ':!docs'
```

Replace it in all of these files:

```bash
git grep -l "<current value>" -- . ':!docs' | xargs sed -i "s#<current value>#<new value>#g"
```

**Example:** the prefix of the current installation, `trainee-30259`, becomes `trainee-10001`.

```bash
git grep -l "trainee-30259" -- . ':!docs' | xargs sed -i "s#trainee-30259#trainee-10001#g"
```

**Verification:** the first command returns no file.

**Save the changes**

- **Same repository:** merge them into `main` with a pull request.
- **New repository:** create an empty repository on GitHub, and connect the folder to it:

  ```bash
  git remote set-url origin git@github.com:<owner>/<repository>.git
  ```

  Example, with the address of the current repository:

  ```bash
  git remote set-url origin git@github.com:SujoySadhu/FlyNest.git
  ```

  Commit the changes and upload them:

  ```bash
  git commit -am "Set the values of the new installation"
  ```
  ```bash
  git push -u origin main
  ```

  Create the branch that PROD follows:

  ```bash
  git push origin origin/main:refs/heads/release/prod
  ```

### 2.6 Prepare Databricks

1. In the workspace, open the **SQL Editor** and create the storage for the raw files:

   ```sql
   CREATE SCHEMA IF NOT EXISTS workspace.flynest;
   CREATE VOLUME IF NOT EXISTS workspace.flynest.raw;
   ```

2. Create an access token under **Settings → Developer → Access tokens**, and store it in the folder for secrets. In the editor, the token is
   pasted, saved with Ctrl+O and Enter, and closed with Ctrl+X.

   ```bash
   mkdir -p secrets
   ```
   ```bash
   nano secrets/databricks-token
   ```

3. Sign in with the CLI:

   ```bash
   databricks auth login --host <workspace address> --profile flynest
   ```

   Example:

   ```bash
   databricks auth login --host https://dbc-5778f818-1694.cloud.databricks.com --profile flynest
   ```

4. For a new workspace, replace its address in [data/databricks.yml](../data/databricks.yml), [data/resources/daily_pipeline.job.yml](../data/resources/daily_pipeline.job.yml),
   [deploy/overlays/prod/daily-export.yaml](../deploy/overlays/prod/daily-export.yaml) and [scripts/destroy-all.sh](../scripts/destroy-all.sh).
5. Deploy the pipeline and the dashboard from the folder [data/](../data/), then return to the repository root:

   ```bash
   cd data
   ```
   ```bash
   databricks bundle deploy --profile flynest
   ```
   ```bash
   cd ..
   ```

6. Read the ID of the job `<prefix>-flynest-daily-pipeline`. Example: `trainee-30259-flynest-daily-pipeline`.

   ```bash
   databricks jobs list --profile flynest
   ```

7. Enter the ID as `DATABRICKS_JOB_ID` in [deploy/overlays/prod/daily-export.yaml](../deploy/overlays/prod/daily-export.yaml). Example: `39062037077815`.
8. Save the changes (section [2.5](#25-prepare-the-repository), "Save the changes").

### 2.7 Create the secrets

All files are stored in `secrets/`, which Git ignores. They are never printed or committed. If the folder `secrets/` of an earlier installation
exists, it is copied to the new laptop, and this section is skipped.

1. Create the folders:

   ```bash
   mkdir -p secrets/dev secrets/prod secrets/argocd secrets/jenkins secrets/grafana
   ```

2. Create the application passwords:

   ```bash
   bash scripts/new-app-env.sh > secrets/dev/app.env
   ```
   ```bash
   bash scripts/new-app-env.sh > secrets/prod/app.env
   ```

3. Create the JWT keys:

   ```bash
   openssl genrsa -out secrets/jwt-private.pem 2048
   ```
   ```bash
   openssl genrsa -out secrets/prod/jwt-private.pem 2048
   ```

4. Create the passwords of Jenkins, Grafana and the signing key:

   ```bash
   openssl rand -base64 24 | tr -d '\n' > secrets/jenkins/JENKINS_ADMIN_PASSWORD
   ```
   ```bash
   openssl rand -base64 24 | tr -d '\n' > secrets/grafana/admin-password
   ```
   ```bash
   openssl rand -base64 24 | tr -d '\n' > secrets/jenkins/COSIGN_PASSWORD
   ```

5. Create the three GitHub deploy keys:

   ```bash
   ssh-keygen -t ed25519 -N "" -C flynest-argocd -f secrets/argocd/github-deploy-key
   ```
   ```bash
   ssh-keygen -t ed25519 -N "" -C flynest-jenkins-deploy-key -f secrets/jenkins/github-deploy-key
   ```
   ```bash
   ssh-keygen -t ed25519 -N "" -C flynest-jenkins-push-key -f secrets/jenkins/github-push-key
   ```

6. Add the public keys on GitHub, in the repository, under **Settings → Deploy keys**. The command displays all three, in this order:

   ```bash
   cat secrets/argocd/github-deploy-key.pub secrets/jenkins/github-deploy-key.pub secrets/jenkins/github-push-key.pub
   ```

   | Key | Allow write access |
   | --- | --- |
   | `flynest-argocd` | No |
   | `flynest-jenkins-deploy-key` | No |
   | `flynest-jenkins-push-key` | Yes |

7. Create the signing key in the folder `secrets/jenkins`, then return to the repository root:

   ```bash
   cd secrets/jenkins
   ```
   ```bash
   export COSIGN_PASSWORD="$(cat COSIGN_PASSWORD)"
   ```
   ```bash
   ~/bin/cosign generate-key-pair
   ```
   ```bash
   unset COSIGN_PASSWORD
   ```
   ```bash
   cd ../..
   ```

8. Copy the public key into the repository, and save the change (section [2.5](#25-prepare-the-repository), "Save the changes"):

   ```bash
   cp secrets/jenkins/cosign.pub infra/cosign/cosign.pub
   ```

**Files that are not created by hand**

| File | Origin |
| --- | --- |
| `secrets/databricks-token` | Section [2.6](#26-prepare-databricks) |
| `secrets/jenkins/aws-ci-key.json`, `AWS_CI_ACCESS_KEY_ID`, `AWS_CI_SECRET_ACCESS_KEY` | Build script: AWS key of Jenkins |
| `secrets/dev/aws-ecr-pull` | Build script: AWS key with which DEV reads images |
| `secrets/jenkins/dev-kubeconfig` | Written when the DEV VM is created: read-only access to DEV |

**Important:** `cosign.key` is kept permanently. A new key makes existing signatures unverifiable
([ADR-0013](adr/0013-cosign-signing.md)).

### 2.8 Build AWS and the ops VM

1. Start the build. The script checks the tools and secrets, displays the account and requires the word `build`.

   ```bash
   ./scripts/setup-all.sh --first-build
   ```

2. Confirm the subscription in the email from AWS Notifications. Alerts arrive only after this confirmation.

**Verification**

- The last line is `First part done. Next: build the images in Jenkins`.
- Jenkins and Grafana open at the addresses in section [1.1](#11-platform).

**Note:** the PROD server exists now, but its services cannot start without images. Section [2.10](#210-release-to-prod-for-the-first-time) completes it.

### 2.9 Build the images and DEV

1. Open the Jenkins job `flynest-build` (login: section [4.10](#410-operate-jenkins)). It starts by itself within 2 minutes and builds all services.
2. Wait until the stage **Update DEV (Git)** is successful. The next stage fails at this point, because DEV does not exist yet. This is
   expected.
3. In PowerShell, open the folder of the VMs, and create the DEV VM:

   ```powershell
   cd <project folder>\FlyNest\infra\vagrant
   ```

   Example:

   ```powershell
   cd C:\Users\bjit\Desktop\FlyNest\infra\vagrant
   ```

   ```powershell
   vagrant up dev
   ```

4. Check DEV (section [3.3](#33-check-platform-health)).
5. Select **Build Now** in `flynest-build`. This build must complete all stages.

**Verification:** the build is successful, and the smoke test passes on DEV (section [3.4](#34-run-the-smoke-test)).

### 2.10 Release to PROD for the first time

1. Release the images to PROD (section [4.3](#43-release-to-prod), procedure). The verification follows in step 3.
2. Replace the server, so that it starts with the released images. It contains no data yet.

   ```bash
   terraform -chdir=infra/terraform/prod apply -replace=aws_instance.app
   ```

3. After about 3 minutes, open a shell on the new server (section [1.3](#13-access)), and wait until all applications are `Synced` and `Healthy`
   (section [3.3](#33-check-platform-health)).

**Verification:** the smoke test passes on PROD (section [3.4](#34-run-the-smoke-test)).

### 2.11 Complete the operation

| Step | Section |
| --- | --- |
| Verify the alert emails | Section [6.6](#66-verify-alert-delivery) |
| Connect Grafana to PROD | Section [6.4](#64-set-up-and-troubleshoot-grafana), initial setup, step 2, then section [6.3](#63-view-metrics-in-grafana) |
| Create the first backup | Section [10.2](#102-back-up-the-databases-now) |
| Run the daily data pipeline | Section [9.2](#92-run-the-pipeline-now) |

### 2.12 Acceptance checklist

| Check | Expected result |
| --- | --- |
| Applications in DEV and PROD | All `Synced` and `Healthy` |
| Smoke test on DEV and PROD | `Booking journey passed` |
| Test alert | Email received |
| Backup | `Complete` |
| Daily pipeline | `Complete`, and the day is visible in the dashboard |
| Network isolation (section [11.2](#112-verify-network-isolation)) | `web` cannot reach the database |
| Terraform | `terraform -chdir=infra/terraform/prod plan` shows no change |

**Test status**

| Part | Status |
| --- | --- |
| Terraform stacks, both VMs and the secrets | Tested in the full rebuild of 11 December 2026 |
| PROD server from the current code | Tested on 23 December 2026 ([recovery drill](reports/recovery-drill.md)) |
| Complete first build in an empty account, with `--first-build` | Not tested. The option was checked with simulated tools only |
| WSL installation with `--enable-wsl1` on a new laptop | Not tested. The current laptop already contained WSL |

### 2.13 Terraform stacks

The script applies three stacks in this order:

| Order | Stack | Resources |
| --- | --- | --- |
| 1 | [infra/terraform/bootstrap](../infra/terraform/bootstrap/) | State bucket. Its own state is a local file |
| 2 | [infra/terraform/data-raw](../infra/terraform/data-raw/) | Raw-data bucket |
| 3 | [infra/terraform/prod](../infra/terraform/prod/) | Network, server, image repositories, backup bucket, secrets, logs, alarms, schedules |

**Apply one stack only**

```bash
terraform -chdir=infra/terraform/prod init
```
```bash
terraform -chdir=infra/terraform/prod apply
```

## 3. Routine operation

### 3.1 Service hours

| Time (Dhaka) | Action |
| --- | --- |
| 08:00, working days | Automatic start. No start at weekends, on 16 December or on 25 December |
| 17:00, daily | Automatic stop |
| 20:00, 22:00 and 00:00, daily | Safety stop, in case the server was started manually |

- PROD answers customers about 5 minutes after a start.
- Data on the disk is kept. The public address changes with every start.
- Manual operation follows section [3.2](#32-start-or-stop-prod).
- A shutdown before a weekend or holiday is recorded in the [cost record](cost-record.md).

### 3.2 Start or stop PROD

| Run from | Duration | Impact |
| --- | --- | --- |
| Workstation | 5 minutes until the website answers | Service starts or stops |

PROD starts and stops on a schedule (section [3.1](#31-service-hours)). This procedure applies outside service hours.

**Start**

```bash
./scripts/server.sh start
```

**Status and current public address**

```bash
./scripts/server.sh status
```

**Stop**

```bash
./scripts/server.sh stop
```

**Verification:** the status is `running` with an address, and section [3.3](#33-check-platform-health) passes.

### 3.3 Check platform health

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | 1 minute | None |

1. List the applications. Expected: `Synced` and `Healthy` for each one.

   ```bash
   sudo kubectl -n argocd get applications
   ```

2. List the pods. Expected: `1/1` and `Running` for services, `Completed` for jobs.

   ```bash
   sudo kubectl -n flynest get pods
   ```

3. Check the memory. Expected: more than 600 MB in the column `available`.

   ```bash
   free -m
   ```

**Troubleshooting:** see section [8](#8-incident-response).

### 3.4 Run the smoke test

| Run from | Duration | Impact |
| --- | --- | --- |
| Workstation | Under 1 minute | One test booking, paid and cancelled |

**DEV**

```bash
SMOKE_BASE_URL=http://192.168.56.10 SMOKE_MAILPIT_URL= ~/smoke-venv/bin/python tests/smoke/smoke_test.py
```

**PROD** (address from section [3.2](#32-start-or-stop-prod))

```bash
SMOKE_BASE_URL=https://<PROD address> SMOKE_MAILPIT_URL= SMOKE_VERIFY_TLS=false ~/smoke-venv/bin/python tests/smoke/smoke_test.py
```

**Verification:** the last line is `Booking journey passed`.

**Troubleshooting:** the output names the failed step. Read the log of that service (section [3.5](#35-read-and-search-logs)).

### 3.5 Read and search logs

| Run from | Duration | Impact |
| --- | --- | --- |
| Workstation, PROD server or DEV VM | 1 minute | None |

**Live log of a service** (PROD server or DEV VM; Ctrl+C ends it)

```bash
sudo kubectl -n flynest logs -l app=booking-service --tail=20 -f
```

**Stored PROD logs, last 7 days** (Workstation)

```bash
aws logs tail /trainee-30259/flynest/booking-service --since 1h --profile flynest --region us-east-1
```

**Errors only**

```bash
aws logs tail /trainee-30259/flynest/booking-service --since 1h --filter-pattern error --profile flynest --region us-east-1
```

**One request across services**

Each log line contains a `request_id`. The same value identifies the request in the next service:

```bash
aws logs tail /trainee-30259/flynest/payment-service --since 1h --filter-pattern '"<request_id>"' --profile flynest --region us-east-1
```

**Note:** health checks are not logged. A service without customer requests produces almost no lines.

Each service has its own log group, `/trainee-30259/flynest/<service>`. The group of `web` is almost empty, because its access log is
disabled.

### 3.6 Inspect a database or queue

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | 1 minute | None |

**Bookings by status**

```bash
sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -d bookings -c "SELECT status, count(*), sum(total_bdt) FROM bookings GROUP BY status;"
```

**Databases and owners**

```bash
sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "\l"
```

**Messages waiting in RabbitMQ**

```bash
sudo kubectl -n flynest exec rabbitmq-0 -- rabbitmqctl list_queues name messages consumers
```

**Restriction:** names, email addresses and phone numbers of customers are not displayed on a shared screen.

### 3.7 Report the cloud cost

| Run from | Duration | Impact |
| --- | --- | --- |
| Workstation | 1 minute | USD 0.01 per request |

```bash
aws ce get-cost-and-usage --time-period Start=2026-12-01,End=<tomorrow, YYYY-MM-DD> --granularity MONTHLY --metrics UnblendedCost --filter '{"Tags":{"Key":"Owner","Values":["trainee-30259"]}}' --group-by Type=DIMENSION,Key=SERVICE --profile flynest --region us-east-1
```

**Reference:** the expected cost is about USD 12 per month ([cost report](08-cost-report.md)).

### 3.8 Operate the DEV and ops VMs

[infra/vagrant/Vagrantfile](../infra/vagrant/Vagrantfile) defines two VMs ([ADR-0005](adr/0005-vagrant-dev.md)):

| VM | Address | Memory | Content |
| --- | --- | --- | --- |
| `dev` | 192.168.56.10 | 4 GB | k3s and Argo CD, installed by the same script as PROD |
| `ops` | 192.168.56.20 | 4 GB | Jenkins (port 8080) and Grafana (port 3000) in Docker |

Run in PowerShell, in `infra\vagrant`.

| Task | Command |
| --- | --- |
| Start both VMs | `vagrant up` |
| Show their state | `vagrant status` |
| Repeat the setup scripts | `vagrant provision dev` or `vagrant provision ops` |
| Shut both down | `vagrant halt` |
| Rebuild one VM | `vagrant destroy -f ops`, then `vagrant up ops` |

**Important:** run `vagrant halt` before Windows restarts or shuts down.

### 3.9 Troubleshoot the VMs

| Symptom | Cause | Resolution |
| --- | --- | --- |
| `Timed out while waiting for the machine to boot` | VirtualBox runs without hardware virtualization | Complete section [2.3](#23-prepare-windows), then destroy the VM and create it again |
| `vagrant ssh` requests a password | The first start was interrupted | Destroy the VM and create it again |
| `VERR_ALREADY_EXISTS` | The folder of the old VM remains | Destroy the VM, delete `$HOME\VirtualBox VMs\<vm name>`, create it again |
| `VERR_SSM_LOAD_CONFIG_MISMATCH` | The VM was saved in a different VirtualBox mode | `VBoxManage discardstate <vm name>`, then `vagrant up <vm>` |
| `Signature expired` from AWS, or `System clock synchronized: no` | The VM's clock is wrong, usually after the workstation slept. It is corrected within about a minute, and Jenkins waits for it | If it stays wrong: `vagrant provision <vm> --provision-with clock` |
| `JSON::ParserError` in `synced_folders.rb` | A Vagrant state file is damaged | `Remove-Item .vagrant\machines\<vm>\virtualbox\synced_folders`, then `vagrant reload <vm>`. Vagrant creates the file again |
| `JSON::ParserError` in `cleanup_disks.rb` | A Vagrant state file is damaged | `Set-Content -Path .vagrant\machines\<vm>\virtualbox\disk_meta -Value '{}' -NoNewline`, then `vagrant up <vm>` |
| `lookup github.com … server misbehaving` | The network's DNS server refuses GitHub | `vagrant provision <vm> --provision-with dns`. Then, in `dev`: `sudo kubectl -n kube-system rollout restart deployment coredns`; in `ops`: `sudo systemctl restart docker` |

## 4. Release and rollback

### 4.1 Release path

| Step | Action | Performed by |
| --- | --- | --- |
| 1 | A pull request is merged into `main` | Person |
| 2 | Changed services are built, tested, scanned and signed | Jenkins, job `flynest-build` |
| 3 | DEV receives the new version | Argo CD, from the branch `main` |
| 4 | The release is approved | Person, job `flynest-promote-prod` |
| 5 | PROD receives the version tested in DEV | Argo CD, from the branch `release/prod` |

Argo CD deploys the folder [deploy/](../deploy/) and reads Git about every 3 minutes ([ADR-0006](adr/0006-gitops-argocd.md)). Jenkins has no access to
the PROD server, and only its release job moves `release/prod` ([ADR-0021](adr/0021-release-branch.md)).

### 4.2 Release to DEV

Every merge into `main` is released to DEV automatically.

`flynest-build` checks `main` every 2 minutes and builds only the services that changed. A failed stage stops the build.

| Stage | Function |
| --- | --- |
| Secret scan | Gitleaks scans the new commits |
| Lint and unit tests | Tests of each changed service |
| Build | New image without cache |
| Image scan | Trivy stops the build on a Critical vulnerability or a secret ([ADR-0012](adr/0012-trivy-gate.md)) |
| SBOM | Syft lists the packages of the image |
| Push and sign | ECR, tagged with the commit ([ADR-0011](adr/0011-image-tags.md)); Cosign signature |
| Update DEV | One commit with the new image digests |
| Wait for DEV | Up to 15 minutes, until DEV runs the new digests |
| Smoke test | Complete booking journey in DEV |

Reports are stored with each build under **Build Artifacts → reports**.

**Read Git immediately** (DEV VM)

```bash
sudo kubectl annotate application flynest -n argocd argocd.argoproj.io/refresh=hard --overwrite
```

### 4.3 Release to PROD

| Run from | Duration | Impact | Rollback |
| --- | --- | --- | --- |
| Jenkins | A few minutes, plus about 3 minutes per canary | PROD changes | Section [4.4](#44-roll-back-prod) |

**Prerequisites**

- The change is merged into `main`.
- DEV runs the newest `main`, and all DEV applications are `Synced` and `Healthy` (section [3.3](#33-check-platform-health)).

**Changes waiting for release** (Workstation, after `git fetch`)

```bash
git log --oneline origin/release/prod..origin/main
```

**Procedure**

1. Open the Jenkins job **flynest-promote-prod** and select **Build with Parameters**.
2. Set `ACTION` to `release` and select **Build**. The job checks DEV, the image signatures and the smoke test.
3. At the stage **Approve**, review the commits, files and images.
4. Select **Approve this release**. **Abort** leaves PROD unchanged.

**Verification**

1. All applications on the PROD server are `Synced` and `Healthy` (section [3.3](#33-check-platform-health)).
2. The smoke test passes on PROD (section [3.4](#34-run-the-smoke-test)).
3. The release is recorded on the *Releases* page in Redmine.

**Troubleshooting**

| Observation | Action |
| --- | --- |
| The job stops before the approval | PROD is unchanged. See the messages in section [4.9](#49-resolve-a-stopped-prod-release) |
| An application stays `Degraded` | A canary check stopped the release, and the previous version serves. See section [4.5](#45-monitor-abort-or-repeat-a-canary-release) |

### 4.4 Roll back PROD

| Run from | Duration | Impact |
| --- | --- | --- |
| Jenkins | A few minutes | PROD returns to the images before the last image release |

**Procedure**

1. Open the Jenkins job **flynest-promote-prod** and select **Build with Parameters**.
2. Set `ACTION` to `rollback` and select **Build**.
3. At the stage **Approve**, review the images and select **Approve this rollback**.

**Verification:** sections [3.3](#33-check-platform-health) and [3.4](#34-run-the-smoke-test) pass on PROD.

**Limitations**

- The job restores images only. A faulty configuration change is reverted by pull request and released (section [4.3](#43-release-to-prod)).
- DEV still runs the faulty version. It must be corrected on `main` before the next release.

### 4.5 Monitor, abort or repeat a canary release

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | About 3 minutes per service | None when monitoring |

`booking-service`, `flight-service` and `web` use Argo Rollouts ([ADR-0014](adr/0014-canary-argo-rollouts.md)). The new version receives
about half of the requests during the check.

| Service | Check | Result |
| --- | --- | --- |
| `booking-service`, `flight-service` | About 3 minutes: fewer than 2% errors, and 95% of answers within 0.5 seconds | Success: the new version replaces the old one. Failure, or no measurements: the new version is removed |
| `web` | Pause of 2 minutes | The new version replaces the old one |

**Monitor the release** (Ctrl+C ends it)

```bash
sudo kubectl -n flynest get rollouts -w
```

**List the automatic checks, newest last**

```bash
sudo kubectl -n flynest get analysisruns --sort-by=.metadata.creationTimestamp
```

**Abort the release.** The previous version continues to serve.

```bash
sudo kubectl -n flynest patch rollout web --subresource status --type merge -p '{"status":{"abort":true}}'
```

**Follow-up:** the application stays `Degraded` until Git names a good version. Roll back (section [4.4](#44-roll-back-prod)).

**Reason for a failed check**

```bash
sudo kubectl -n flynest describe analysisrun <name>
```

| `Value` in the output | Meaning | Action |
| --- | --- | --- |
| A number above the limit | The new version is faulty | Roll back (section [4.4](#44-roll-back-prod)) and correct the fault |
| `[]` | Prometheus had no measurements | Check the pods in the namespace `monitoring`, then repeat the canary |

**Repeat a canary.** Permitted only when the result was `[]`.

```bash
sudo kubectl -n flynest patch rollout flight-service --subresource status --type merge -p '{"status":{"abort":false}}'
```

Argo CD continues with the remaining release within about 5 minutes.

**Skip the remaining checks.** Permitted only when the new version is known to be good.

```bash
sudo kubectl -n flynest patch rollout web --subresource status --type merge -p '{"status":{"promoteFull":true}}'
```

**Measure the availability during a release** (ops VM). The script requests the address about every 2 seconds; Ctrl+C prints a summary.

```bash
bash /vagrant/scripts/probe.sh https://<PROD address>/api/v1/bookings /home/vagrant/probe.log
```

| Code | Meaning |
| --- | --- |
| `401` | The service answered |
| `500` | The request failed |
| `000` | No answer within 2 seconds |

**Reference:** [rollback rehearsal](reports/rollback-rehearsal.md).

### 4.6 Trace an image to its commit

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM, then Workstation | 2 minutes | None |

1. Read the digest of the running image. Example: `web`.

   ```bash
   sudo kubectl -n flynest get pods -l app=web -o jsonpath='{.items[0].status.containerStatuses[0].imageID}'
   ```

2. Read the image tag from ECR (Workstation). The tag is the Git commit.

   ```bash
   aws ecr describe-images --repository-name trainee-30259-flynest-ecr-web --image-ids imageDigest=<sha256:…> --query 'imageDetails[0].imageTags' --profile flynest --region us-east-1
   ```

3. Display the commit (Workstation):

   ```bash
   git show --stat <commit>
   ```

**Compare DEV and PROD.** Run the command in both environments. The digests must be equal.

```bash
sudo kubectl -n flynest get deployment payment-service -o jsonpath='{.spec.template.spec.containers[0].image}'
```

**Verify the signature.** An altered or unknown image fails this check (Workstation).

```bash
aws ecr get-login-password --region us-east-1 --profile flynest | ~/bin/cosign login --username AWS --password-stdin 072262450408.dkr.ecr.us-east-1.amazonaws.com
```
```bash
~/bin/cosign verify --key infra/cosign/cosign.pub 072262450408.dkr.ecr.us-east-1.amazonaws.com/trainee-30259-flynest-ecr-web@<sha256:…>
```

### 4.7 Check a branch before the merge

1. Push the branch to GitHub.
2. Open **flynest-branch-check → Build with Parameters**, set `BRANCH` to the branch name and select **Build**.
3. Delete a branch that was made only for a test: `git push origin --delete <branch>`.

A branch build never pushes or deploys an image.

### 4.8 Resolve a failed DEV release

| Stage | Cause | Resolution |
| --- | --- | --- |
| Update DEV (Git) | The push key is missing or read-only | Check `secrets/jenkins/github-push-key` and its write access on GitHub, then `vagrant provision ops` |
| Wait for DEV | The DEV VM is stopped, or `dev-kubeconfig` is missing | `vagrant up dev`, then `vagrant provision dev`; repeat the build |
| Wait for DEV | A pod does not start | Chapter [8](#8-incident-response) |
| Wait for DEV | `DEV is Degraded`: a canary check failed | The previous version is active. See section [4.5](#45-monitor-abort-or-repeat-a-canary-release), correct the fault and merge |
| Push and sign | `409 createLogEntryConflict` | Repeat the build. If the image remains unsigned, delete its tag in ECR and build again. Unsigned images are never deployed |
| Smoke test | The application answers incorrectly | Read the test output. PROD is not affected |

### 4.9 Resolve a stopped PROD release

**Stages**

| Stage | Function |
| --- | --- |
| Check | DEV is healthy and runs the newest `main` |
| Images | Every new image has a valid signature |
| Smoke test DEV | The booking journey works in DEV |
| Approve | Shows all commits, files and images. Expires after 1 hour without a decision |
| Promote (Git) | Moves `release/prod`. Argo CD deploys it within about 3 minutes |

**Messages**

| Message | Cause | Resolution |
| --- | --- | --- |
| `Nothing to promote` | PROD already runs the newest `main` | None required |
| `DEV app <name> runs <commit>, not the newest main` | DEV has not read the merge yet | Repeat the job after 3 minutes |
| `DEV app <name> is not Synced and Healthy`, or `DEV does not run <image>` | DEV is faulty, or a canary is active | Restore DEV, or wait for the canary |
| `main moved on after the check` | A merge took place during the approval | Repeat the job |
| No signature found | The image was restored and not signed | Run `flynest-build` with `BUILD_ALL` |
| `release/prod has a commit that main does not have` | A rollback was not recorded on `main` | Merge `release/prod` into `main` by pull request |
| `The branch release/prod does not exist` | The branch was deleted | `git push origin <last PROD commit>:refs/heads/release/prod` |
| Promote (Git): permission denied | The push key is missing or read-only | Section [4.8](#48-resolve-a-failed-dev-release), first row |

### 4.10 Operate Jenkins

Jenkins runs on the ops VM at [http://192.168.56.20:8080](http://192.168.56.20:8080). Its image, settings, jobs and credentials are defined in [infra/jenkins](../infra/jenkins/)
([ADR-0019](adr/0019-jenkins-ops-vm.md)). Changes made in the web page are lost at the next rebuild.

| Task | Command or location |
| --- | --- |
| Start Jenkins, or apply a change in [infra/jenkins](../infra/jenkins/) | `vagrant provision ops` (PowerShell) |
| Check the start | `vagrant ssh ops -c "docker logs vagrant-jenkins-1 2>&1 \| grep -E 'fully up\|SEVERE'"` |
| Log in | User `admin`, password in `secrets/jenkins/JENKINS_ADMIN_PASSWORD` |

### 4.11 Resolve Argo CD problems

| Symptom | Cause | Resolution |
| --- | --- | --- |
| `root` is `Unknown`: `SSH agent requested but SSH_AUTH_SOCK not-specified` | The repository key is empty or wrong | Check the key on GitHub and the file size in `/etc/flynest/secrets`, then repeat the bootstrap |
| `ImagePullBackOff` in DEV, and `no EC2 IMDS role found` in the k3s log | `secrets/dev/aws-ecr-pull` is missing or wrong | Correct the file, then `vagrant provision dev` |
| `ImagePullBackOff` of one pod during a rebuild | The image was not yet available | Kubernetes retries within 5 minutes. Immediate retry: delete the pod |
| `no matches for kind`, and an application stays `OutOfSync` | It was synchronized before the required object type existed | Start a synchronization (below) |
| Only Jobs were changed, and nothing happens | Argo CD does not compare Jobs that run as hooks | Start a synchronization (below) |
| Bootstrap stops at `Waiting for Argo CD to be ready` | Slow internet connection | Repeat `vagrant provision dev` |

**Start a synchronization.** In PROD, the revision is `release/prod`.

```bash
sudo kubectl -n argocd patch application flynest --type merge -p '{"operation":{"initiatedBy":{"username":"operator"},"sync":{"revision":"main"}}}'
```

## 5. Changes and maintenance

### 5.1 Restart a service

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | 15 to 30 seconds | Restarting RabbitMQ interrupts booking for about 30 seconds |

**`auth-service`, `payment-service`, `notification-service`, `hold-expiry`, `redis`**

```bash
sudo kubectl -n flynest rollout restart deployment payment-service
```

**`booking-service`, `flight-service`, `web`, `postgres`, `rabbitmq`**

```bash
sudo kubectl -n flynest delete pod -l app=booking-service
```

**Verification:** the new pod is `1/1` and `Running` (section [3.3](#33-check-platform-health)).

### 5.2 Scale a service

| Run from | Duration | Impact | Rollback |
| --- | --- | --- | --- |
| Git, then Jenkins | About 3 minutes in DEV | Higher memory use | Revert the pull request |

| Service | Pods | Trigger | Controller |
| --- | --- | --- | --- |
| `flight-service`, `booking-service` | 1 to 3 | More than 70% of the requested CPU | Kubernetes (HPA) |
| `notification-service` | 1 to 3 | More than 10 waiting emails per pod | KEDA |

Additional pods are removed after 3 minutes without load ([ADR-0022](adr/0022-autoscaling.md)). Current state:

```bash
sudo kubectl -n flynest get hpa
```

**Prerequisite:** the PROD server has free memory (section [6.3](#63-view-metrics-in-grafana)). At 80% use, only a few small pods fit.

**Procedure**

1. Change the value in Git and merge the pull request:

   | Service | File | Fields |
   | --- | --- | --- |
   | `flight-service`, `booking-service` | [deploy/base/autoscaling.yaml](../deploy/base/autoscaling.yaml) | `minReplicas`, `maxReplicas` |
   | `notification-service` | [deploy/base/autoscaling.yaml](../deploy/base/autoscaling.yaml) | `minReplicaCount`, `maxReplicaCount` |
   | `auth-service`, `payment-service`, `web` | `<service>.yaml` in [deploy/base](../deploy/base/) | `replicas` |

2. Verify the number of pods in DEV (section [3.3](#33-check-platform-health)).
3. Release to PROD (section [4.3](#43-release-to-prod)).

**Note:** `kubectl scale` has no lasting effect. The number from Git, or from the autoscaler, is restored within seconds.

**Troubleshooting**

| Symptom | Cause | Resolution |
| --- | --- | --- |
| `TARGETS` shows `<unknown>` | The pod is new, or the metrics server is unavailable | Wait 1 minute, then check `sudo kubectl top pods -n flynest` |
| `notification-service` does not scale | KEDA cannot read the queue | `sudo kubectl -n flynest describe scaledobject notification-service`, then check the KEDA rule in the network policies |
| A pod stays `Pending` | The server has no free memory | Reduce `maxReplicas` in Git |

### 5.3 Change a service setting or resource limit

| Run from | Duration | Impact | Rollback |
| --- | --- | --- | --- |
| Git, then Jenkins | About 3 minutes in DEV | The service restarts | Revert the pull request |

Settings are environment variables in `<service>.yaml` in [deploy/base](../deploy/base/), for example `LOG_LEVEL`. The CPU and memory
limits are under `resources` in the same file. Secrets follow section [5.4](#54-rotate-an-application-secret).

1. Change the value in Git and merge the pull request.
2. Verify DEV (sections [3.3](#33-check-platform-health) and [3.4](#34-run-the-smoke-test)).
3. Release to PROD (section [4.3](#43-release-to-prod)).

**Verification:** the pod description shows the new value. Secret values are not displayed.

```bash
sudo kubectl -n flynest describe pod -l app=auth-service
```

### 5.4 Rotate an application secret

| Run from | Duration | Impact |
| --- | --- | --- |
| Workstation, then PROD server | 10 minutes | All services restart |

**Prerequisite:** the same change was tested in DEV with `secrets/dev/app.env`, `vagrant provision dev` and step 5.

**Procedure**

1. Change the value in `secrets/prod/app.env`.
2. Increase `secrets_version` by one in [infra/terraform/prod/app-secrets.tf](../infra/terraform/prod/app-secrets.tf).
3. Send the value to AWS Parameter Store. The plan must change only the four `aws_ssm_parameter.app` entries.

   ```bash
   terraform -chdir=infra/terraform/prod apply
   ```

4. Load the value on the PROD server. Expected last line: `Cluster ready (prod)`.

   ```bash
   sudo flynest-bootstrap prod
   ```

   For the secrets in the following table, complete the additional action before step 5.

   | Secret | Additional action on the PROD server |
   | --- | --- |
   | Database password | Run `sudo kubectl -n flynest exec -it postgres-0 -- psql -U postgres`, then `\password <database user>`, then `\q` |
   | RabbitMQ password | Run `sudo kubectl -n flynest exec -it rabbitmq-0 -- rabbitmqctl change_password flynest` |
   | JWT key, `secrets/prod/jwt-private.pem` | None. All customers must log in again |

5. Restart the services:

   ```bash
   sudo kubectl -n flynest rollout restart deployment auth-service payment-service notification-service hold-expiry
   ```
   ```bash
   sudo kubectl -n flynest delete pod -l 'app in (booking-service, flight-service)'
   ```

6. Merge the new `secrets_version`.

**Verification:** sections [3.3](#33-check-platform-health) and [3.4](#34-run-the-smoke-test) pass on PROD.

**Other credentials:** the Jenkins AWS key follows section [5.5](#55-rotate-the-aws-key-of-jenkins), and the Databricks token follows section [5.6](#56-replace-the-databricks-token).

### 5.5 Rotate the AWS key of Jenkins

1. Create a new key:

   ```bash
   aws iam create-access-key --user-name trainee-30259-flynest-ci --profile flynest > secrets/jenkins/aws-ci-key.json
   ```

2. Copy `AccessKeyId` into the file `secrets/jenkins/AWS_CI_ACCESS_KEY_ID`, and `SecretAccessKey` into
   `secrets/jenkins/AWS_CI_SECRET_ACCESS_KEY`.
3. Load the key with `vagrant provision ops` (PowerShell), and run a build.
4. List the keys:

   ```bash
   aws iam list-access-keys --user-name trainee-30259-flynest-ci --profile flynest
   ```

5. Delete the old key:

   ```bash
   aws iam delete-access-key --user-name trainee-30259-flynest-ci --access-key-id <old key ID> --profile flynest
   ```

### 5.6 Replace the Databricks token

The token expires after 30 days.

1. In Databricks, create a token under **Settings → Developer → Access tokens**.
2. Save it in `secrets/databricks-token`.
3. Increase `secrets_version` in [infra/terraform/prod/app-secrets.tf](../infra/terraform/prod/app-secrets.tf), then apply (Workstation):

   ```bash
   terraform -chdir=infra/terraform/prod apply
   ```

**Verification:** a manual export is `Complete` (section [9.2](#92-run-the-pipeline-now)).

### 5.7 Change a firewall rule

| Run from | Duration | Impact | Rollback |
| --- | --- | --- | --- |
| Workstation | 5 minutes | Network access to PROD changes at once | Restore the file and apply again |

Only ports 80 and 443 are open, and only to the office address. The rules are defined in [infra/terraform/prod/network.tf](../infra/terraform/prod/network.tf).

**Procedure**

1. Read the public address of the network that needs access. Run this from inside that network.

   ```bash
   curl https://checkip.amazonaws.com
   ```

2. Add the address with `/32` to `allowed_cidrs`. For another port, copy an `ingress` block and change `description`, `from_port`
   and `to_port`.
3. Review the plan. Only `aws_security_group.app` may change.

   ```bash
   terraform -chdir=infra/terraform/prod plan
   ```

4. Apply the change:

   ```bash
   terraform -chdir=infra/terraform/prod apply
   ```

5. Merge the change.

**Verification:** the website opens from the added network.

**Restriction:** ports 22, 6443 and 30090 are never opened. Session Manager provides access to them.

### 5.8 Allow a connection between services

Add an `egress` rule at the calling service and an `ingress` rule at the called service, test the change in
DEV and release it (section [4.3](#43-release-to-prod)).

### 5.9 Update the server setup

A new server runs [scripts/bootstrap.sh prod](../scripts/bootstrap.sh) at its first start. The script installs k3s and Argo CD at pinned versions, and Argo CD
then deploys the platform.

| Task (PROD server) | Command |
| --- | --- |
| Read the setup log. Expected last line: `Cluster ready (prod)` | `sudo tail -n 20 /var/log/flynest-bootstrap.log` |
| Repeat the setup. It changes only what differs | `sudo flynest-bootstrap prod` |
| Check the node | `sudo kubectl get nodes -o wide` |
| List all pods | `sudo kubectl get pods -A` |

**Install a new version of [bootstrap.sh](../scripts/bootstrap.sh).** Terraform does not transfer it to a running server.

1. Upload the script (Workstation):

   ```bash
   aws s3 cp scripts/bootstrap.sh s3://trainee-30259-flynest-s3-backup/tools/bootstrap.sh --profile flynest
   ```

2. Install and run it (PROD server):

   ```bash
   sudo /snap/bin/aws s3 cp s3://trainee-30259-flynest-s3-backup/tools/bootstrap.sh /usr/local/bin/flynest-bootstrap
   ```
   ```bash
   sudo bash /usr/local/bin/flynest-bootstrap prod
   ```

## 6. Monitoring

### 6.1 Components

| Component | DEV | PROD |
| --- | --- | --- |
| Prometheus and Alertmanager (namespace `monitoring`) | Yes | Yes |
| Alert rules ([deploy/monitoring/](../deploy/monitoring/)) | Yes | Yes |
| Alert emails (AWS SNS) | No | Yes |
| Logs in CloudWatch, 7 days | No | Yes |
| CloudWatch alarms outside the server | No | Yes |

**Reference:** [ADR-0015](adr/0015-monitoring.md).

### 6.2 Service levels

| Service level | Target | Measurement |
| --- | --- | --- |
| Booking availability | 99.5% | Share of requests to `booking-service` without a server error (5xx) |
| Fast search | 95% | Share of flight searches answered within 250 ms |

- Measurements cover 09:00 to 17:00 on working days. Health checks are excluded.
- Prometheus calculates the values from the metrics of the services and keeps them for 7 days.
- The dashboard **FlyNest service levels** shows the current values, the error budget and the burn rate (section [6.3](#63-view-metrics-in-grafana)).
- `No requests in this period` indicates a period outside service hours or without requests.

**Reference:** definitions, formulas and alerts are in [service levels](slo.md).

### 6.3 View metrics in Grafana

| Run from | Duration | Impact |
| --- | --- | --- |
| Workstation and browser | 2 minutes | None |

1. For PROD, open the tunnel and keep the terminal open. DEV requires no tunnel.

   ```bash
   bash scripts/server.sh tunnel
   ```

2. Open [http://192.168.56.20:3000](http://192.168.56.20:3000). User: `admin`. Password: file `secrets/grafana/admin-password`.
3. Open **Dashboards → FlyNest → FlyNest overview** and select the **Environment**. The buttons at the top open the other dashboards.

| Dashboard | Content |
| --- | --- |
| FlyNest overview | First page to open: health of each service, active alerts, service levels, server usage, last backup and export, running pods |
| FlyNest platform | CPU, memory and disk of the server; memory of each service compared with its limit |
| FlyNest services | Requests, errors and response time of each service; running pods; restarts; waiting emails |
| FlyNest business | Bookings, payments and refunds in the selected time |
| FlyNest service levels | Service levels, error budget and burn rate |

**Queries for Explore** (data source `DEV` or `PROD`, mode **Code**)

Requests per second, by service:

```promql
sum by (service) (rate(http_requests_total{namespace="flynest"}[5m]))
```

Share of failed requests, by service:

```promql
sum by (service) (rate(http_requests_total{namespace="flynest", status=~"5.."}[5m])) / sum by (service) (rate(http_requests_total{namespace="flynest"}[5m]))
```

95th percentile of the response time, by service:

```promql
histogram_quantile(0.95, sum by (service, le) (rate(http_request_duration_seconds_bucket{namespace="flynest"}[5m])))
```

Memory in use, as a share of the server's memory:

```promql
1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes
```

**Troubleshooting:** see section [6.4](#64-set-up-and-troubleshoot-grafana).

### 6.4 Set up and troubleshoot Grafana

Grafana runs on the ops VM. Its data sources and dashboards are files in [infra/grafana/](../infra/grafana/); changes made in the web page are not stored.
PROD data is available only while the tunnel of section [6.3](#63-view-metrics-in-grafana) is open.

**Initial setup** (once)

1. Create the administrator password (section [2.7](#27-create-the-secrets)), then run `vagrant provision ops` (PowerShell).
2. Forward the tunnel to the ops VM (PowerShell as administrator). The firewall rule admits the ops VM only.

   ```powershell
   netsh interface portproxy add v4tov4 listenaddress=192.168.56.1 listenport=9091 connectaddress=127.0.0.1 connectport=9091
   ```
   ```powershell
   New-NetFirewallRule -DisplayName "FlyNest Grafana to PROD tunnel" -Direction Inbound -Protocol TCP -LocalAddress 192.168.56.1 -LocalPort 9091 -RemoteAddress 192.168.56.20 -Action Allow
   ```

**Load a changed dashboard** (ops VM)

```bash
docker restart vagrant-grafana-1
```

**Troubleshooting**

| Symptom | Cause | Resolution |
| --- | --- | --- |
| No PROD data | The tunnel is closed, or PROD is stopped | Start PROD (section [3.2](#32-start-or-stop-prod)) and open the tunnel (section [6.3](#63-view-metrics-in-grafana)) |
| No PROD data while the tunnel is open | The forwarding rule is missing | Check `netsh interface portproxy show v4tov4`, then repeat the initial setup |
| No PROD data after the server was replaced | The tunnel uses the old server ID | Close the tunnel with Ctrl+C and open it again |
| `TargetNotConnected` | The server is still starting | Repeat after 3 minutes |
| No DEV data | The DEV VM is stopped or starting | `vagrant up dev` |
| Login as `admin` fails | The password differs from the file | `vagrant provision ops` |
| No data at all, and no pod `prometheus-monitoring-kube-prometheus-prometheus-0` in the namespace `monitoring` | The Prometheus operator started before the object types existed | On the affected server: `sudo kubectl -n monitoring rollout restart deployment monitoring-kube-prometheus-operator` |
| `migration failed` in the Grafana log, and Grafana restarts repeatedly | The database was damaged during its creation | On the ops VM: `docker rm -f vagrant-grafana-1`, then `docker volume rm vagrant_grafana_data`. Then `vagrant provision ops`. Nothing is lost, because the dashboards are files |

### 6.5 Query Prometheus directly

**DEV**

1. Open a shell with port forwarding (PowerShell):

   ```powershell
   vagrant ssh dev -- -L 9090:localhost:9090
   ```

2. Forward the port of Prometheus (DEV VM):

   ```bash
   sudo kubectl -n monitoring port-forward svc/monitoring-kube-prometheus-prometheus 9090
   ```

3. Open [http://localhost:9090](http://localhost:9090). **Status → Target health** lists the targets, and **Alerts** lists the rules.

**PROD**

The following command counts the monitored targets. The query `up == 0` lists targets that do not answer; the expected result is empty.

```bash
sudo kubectl -n monitoring exec prometheus-monitoring-kube-prometheus-prometheus-0 -c prometheus -- promtool query instant http://localhost:9090 'count(up)'
```

### 6.6 Verify alert delivery

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server | 6 minutes | One test alert by email |

```bash
sudo kubectl -n monitoring exec alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager -- amtool alert add TestAlert severity=warning service=test '--annotation=summary="Test alert from FlyNest PROD"' --alertmanager.url=http://localhost:9093
```

**Verification:** the email `[FlyNest PROD] TestAlert (firing)` arrives within about 1 minute, and the `(resolved)` email about 5 minutes
later.

**Troubleshooting**

| Symptom | Resolution |
| --- | --- |
| No email arrives | Read the Alertmanager log (below) |
| No email arrives after a full rebuild | Confirm the new subscription in the email from AWS Notifications |

```bash
sudo kubectl -n monitoring logs alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager --tail 20
```

### 6.7 Add or change an alert rule

| Run from | Duration | Impact | Rollback |
| --- | --- | --- | --- |
| Git, then Jenkins | About 3 minutes in DEV | None on the services | Revert the pull request |

1. Change or add the rule in [deploy/monitoring/monitoring.yaml](../deploy/monitoring/monitoring.yaml). An existing rule serves as the template: `expr` is the condition, `for` the
   duration, and `runbook` the section of this document.
2. Merge the pull request, and check the rule in DEV under **Alerts** (section [6.5](#65-query-prometheus-directly)).
3. Release to PROD (section [4.3](#43-release-to-prod)).

**Verification:** the rule is listed in Prometheus. Alert emails are sent by PROD only.

## 7. Alert response

The email subject is `[FlyNest PROD] <alert> (firing)`, followed later by `(resolved)`.

### 7.1 Alert overview

| Alert | Severity | Condition |
| --- | --- | --- |
| `PodCrashLooping` (section [7.2](#72-podcrashlooping)) | Critical | More than 3 restarts in 15 minutes |
| `HighErrorRate` (section [7.3](#73-higherrorrate)) | Critical | More than 5% failed requests for 5 minutes |
| `BookingErrorBudgetFastBurn` (section [7.4](#74-bookingerrorbudgetfastburn)) | Critical | About 7% of booking requests fail |
| `BookingErrorBudgetSlowBurn` (section [7.5](#75-bookingerrorbudgetslowburn)) | Warning | The error budget will be used within days |
| `HighLatency` (section [7.6](#76-highlatency)) | Warning | 95th percentile above 500 ms for 10 minutes |
| `NodeMemoryHigh` (section [7.7](#77-nodememoryhigh)) | Warning | Memory above 85% for 10 minutes |
| `NodeDiskHigh` (section [7.8](#78-nodediskhigh)) | Warning | Disk above 80% for 10 minutes |
| `RedisDown` (section [7.9](#79-redisdown)) | Warning | Redis unavailable for 2 minutes |
| `DeadLetterQueueNotEmpty` (section [7.10](#710-deadletterqueuenotempty)) | Warning | An email failed three times |
| `DailyExportFailed` (section [7.11](#711-dailyexportfailed)) | Warning | A data export failed |
| `DbBackupFailed` (section [7.12](#712-dbbackupfailed)) | Warning | A database backup failed |

Critical alerts are handled first, because customers are affected.

### 7.2 PodCrashLooping

- **Impact:** the service has reduced capacity or is unavailable.
- **Diagnosis and mitigation:** section [8.2](#82-pod-crash-loop).

### 7.3 HighErrorRate

- **Impact:** customers receive errors from the service named in the email.
- **Diagnosis:** check the pods (section [3.3](#33-check-platform-health)), then the errors in the service's log (section [3.5](#35-read-and-search-logs)).
- **Mitigation:** roll back if the errors began with a release (section [4.4](#44-roll-back-prod)). If `postgres-0` or `rabbitmq-0` is not ready, see section [8.4](#84-database-unavailable) or
  restart RabbitMQ (section [5.1](#51-restart-a-service)).

### 7.4 BookingErrorBudgetFastBurn

- **Impact:** the booking service level is at risk within hours.
- **Diagnosis and mitigation:** as for HighErrorRate, with priority on `booking-service`.

### 7.5 BookingErrorBudgetSlowBurn

- **Impact:** a minor fault persists and will exceed the service level within days.
- **Diagnosis:** compare the errors per service in the dashboard **FlyNest services**.
- **Mitigation:** correct the cause in a planned release.

### 7.6 HighLatency

- **Impact:** pages respond slowly.
- **Diagnosis:** identify the service in the dashboard **FlyNest services**. Check the number of pods with
  `sudo kubectl -n flynest get hpa`, and the server's CPU in **FlyNest platform**.
- **Mitigation:** the services scale automatically (section [5.2](#52-scale-a-service)). If the delay began with a release, roll back (section [4.4](#44-roll-back-prod)).

### 7.7 NodeMemoryHigh

- **Impact:** new pods may not start, and health checks may fail.
- **Diagnosis:** list the largest processes:

  ```bash
  ps -eo rss,comm --sort=-rss | head
  ```

- **Mitigation:** if `k3s-server` uses far more than 1,000 MB, restart it. The pods continue to run; the Kubernetes control plane is
  unavailable for about 30 seconds.

  ```bash
  sudo systemctl restart k3s
  ```

- **Note:** Grafana shows the correct value. `kubectl top nodes` reports a lower one.

### 7.8 NodeDiskHigh

- **Impact:** a full disk stops the databases.
- **Diagnosis:** `df -h /`
- **Mitigation:** remove unused images:

  ```bash
  sudo k3s crictl rmi --prune
  ```

### 7.9 RedisDown

- **Impact:** the login rate limit is inactive, and searches run without a cache. Login and booking continue to work.
- **Diagnosis:** `sudo kubectl -n flynest get pods -l app=redis`
- **Mitigation:** delete the pod. Redis holds no permanent data.

  ```bash
  sudo kubectl -n flynest delete pod -l app=redis
  ```

### 7.10 DeadLetterQueueNotEmpty

- **Impact:** a customer did not receive an email. The booking is not affected.
- **Diagnosis:** read the reason in the log:

  ```bash
  sudo kubectl -n flynest logs deploy/notification-service --tail=50
  ```

- **Mitigation:** restore the mail server `mailpit` if it is not ready (section [5.1](#51-restart-a-service)).

### 7.11 DailyExportFailed

- **Impact:** the business report lacks the newest data.
- **Diagnosis and mitigation:** section [9.5](#95-resolve-a-failed-export).

### 7.12 DbBackupFailed

- **Impact:** the possible data loss exceeds 4 hours until the next successful backup.
- **Diagnosis and mitigation:** section [10.6](#106-resolve-a-failed-backup).

### 7.13 CloudWatch alarms

These alarms monitor PROD from outside the server. They are inactive while the server is stopped.

| Alarm `trainee-30259-flynest-alarm-…` | Condition | Response |
| --- | --- | --- |
| `status-check` | The AWS health check failed | Stop and start the server (section [3.2](#32-start-or-stop-prod)). AWS then uses other hardware |
| `heartbeat` | No signal from the monitoring for 15 minutes | Check the pods: `sudo kubectl -n monitoring get pods` |
| `cpu-high` | CPU above 80% for 10 minutes | Identify the pod in **FlyNest platform** (section [6.3](#63-view-metrics-in-grafana)) |
| `cpu-extra-cost` | Extra CPU cost above USD 0.50 | Identify the pod, and record the cost in the [cost record](cost-record.md) |
| `memory-high` | Memory above 90% for 10 minutes | Section [7.7](#77-nodememoryhigh) |
| `disk-high` | Disk above 85% | Section [7.8](#78-nodediskhigh) |

**State of all alarms** (Workstation)

```bash
aws cloudwatch describe-alarms --profile flynest --region us-east-1 --alarm-name-prefix trainee-30259-flynest --query "MetricAlarms[].[AlarmName,StateValue]" --output table
```

## 8. Incident response

### 8.1 Initial assessment

**Principles**

1. Restore the service first. Investigate the cause afterwards.
2. If the incident began with a release, roll back at once (section [4.4](#44-roll-back-prod)).
3. Record the start time, the actions and the end time in a Redmine Bug ticket.
4. Escalate as defined in section [1.2](#12-service-commitments-and-escalation).

**Initial assessment** (PROD server or DEV VM)

1. Identify the unhealthy application:

   ```bash
   sudo kubectl -n argocd get applications
   ```

2. Identify the affected pod:

   ```bash
   sudo kubectl -n flynest get pods
   ```

3. Read the most recent events, newest last:

   ```bash
   sudo kubectl -n flynest get events --sort-by=.lastTimestamp
   ```

**Classification**

| Observation | Section |
| --- | --- |
| `CrashLoopBackOff`, or an increasing number of restarts | Section [8.2](#82-pod-crash-loop) |
| `CreateContainerConfigError`, or `password authentication failed` in the log | Section [8.3](#83-incorrect-or-missing-secret) |
| `postgres-0` is not ready, or several services fail together | Section [8.4](#84-database-unavailable) |
| `ImagePullBackOff` or `ErrImagePull` | Section [8.5](#85-image-cannot-be-pulled) |
| A pod is `Running`, but stays `0/1` | Section [8.6](#86-failing-health-check) |
| All pods are ready, but a service is unreachable | Section [8.7](#87-incorrect-service-port-or-selector) |
| A secret was exposed | Section [8.8](#88-secret-exposure) |
| An alert email was received | Section [7.1](#71-alert-overview) |

### 8.2 Pod crash loop

**Impact:** the service has reduced capacity or is unavailable.

**Diagnosis**

1. Read the exit code under `Last State`:

   ```bash
   sudo kubectl -n flynest describe pod <pod>
   ```

2. Read the log of the previous container:

   ```bash
   sudo kubectl -n flynest logs <pod> --previous
   ```

**Resolution**

| Exit code | Cause | Action |
| --- | --- | --- |
| `137`, `OOMKilled` | Memory limit exceeded | Increase the limit in `<service>.yaml` in [deploy/base](../deploy/base/) and release it |
| `0` | Restarted by Kubernetes after failed health checks | Check the server's CPU and memory (section [6.3](#63-view-metrics-in-grafana)), then section [8.6](#86-failing-health-check) |
| Other | Program error | Follow the log. Common causes are the database (section [8.4](#84-database-unavailable)) and secrets (section [8.3](#83-incorrect-or-missing-secret)) |

### 8.3 Incorrect or missing secret

**Impact:** the affected pod does not start, or cannot log in to its database.

**Diagnosis:** list the keys and their sizes. Values are not displayed.

```bash
sudo kubectl -n flynest describe secret flynest-env
```

**Resolution**

| Finding | Action |
| --- | --- |
| A key is missing or has `0 bytes` | Correct the file in `secrets/` and load it again (section [5.4](#54-rotate-an-application-secret)) |
| The log contains `password authentication failed for user` | The secret and PostgreSQL differ. Set the database password again (section [5.4](#54-rotate-an-application-secret), step 4) |

### 8.4 Database unavailable

**Impact:** login, search and booking fail.

**Diagnosis**

1. Read the state and the log:

   ```bash
   sudo kubectl -n flynest describe pod postgres-0
   ```
   ```bash
   sudo kubectl -n flynest logs postgres-0 --tail=50
   ```

2. Check the free disk space. `Use%` must be below 90%.

   ```bash
   df -h /
   ```

**Resolution**

1. Restart the database. The data remains on the server's disk.

   ```bash
   sudo kubectl -n flynest delete pod postgres-0
   ```

2. If a database is missing or damaged, restore it (section [10.4](#104-restore-one-database)).

**Verification:** `postgres-0` is `1/1`, and the smoke test passes (section [3.4](#34-run-the-smoke-test)).

### 8.5 Image cannot be pulled

**Impact:** the new version does not start. The previous pods continue to serve.

**Diagnosis:** the events at the end of the output contain the image and the reason.

```bash
sudo kubectl -n flynest describe pod <pod>
```

**Resolution**

| Reason | Action |
| --- | --- |
| `not found` | The image does not exist in ECR. Roll back (section [4.4](#44-roll-back-prod)) |
| `no basic auth credentials` or `403` | The server cannot log in to ECR. In DEV, see section [4.11](#411-resolve-argo-cd-problems). In PROD, Kubernetes retries within 5 minutes |

### 8.6 Failing health check

**Impact:** the pod runs, but receives no requests.

**Diagnosis**

1. Read the event `Readiness probe failed` or `Liveness probe failed`:

   ```bash
   sudo kubectl -n flynest describe pod <pod>
   ```

2. Connect to the pod. Example: `auth-service`, port 8001.

   ```bash
   sudo kubectl -n flynest port-forward <pod> 18001:8001
   ```

3. In a second shell, call the health check:

   ```bash
   curl -i http://localhost:18001/readyz
   ```

**Resolution**

| Answer | Action |
| --- | --- |
| `200` | The service is healthy. Correct the probe's path, port or timeout in `<service>.yaml` in [deploy/base](../deploy/base/) |
| `503` | A dependency is unavailable. Read the answer and the service's log, then restore the dependency |

### 8.7 Incorrect Service port or selector

**Impact:** all pods are healthy, but requests do not reach them.

**Diagnosis:** the output must show the pod's address and the port of the program. Example: `auth-service`, port 8001.

```bash
sudo kubectl -n flynest get endpointslices -l kubernetes.io/service-name=auth-service
```

**Resolution**

| Finding | Action |
| --- | --- |
| `ENDPOINTS` is `<unset>` | The Service's `selector` does not match the pod's `app` label. Correct it in Git and release it |
| The port differs | Correct the port in `<service>.yaml` in [deploy/base](../deploy/base/) and release it |
| Both are correct | A network policy may block the connection (section [11.1](#111-controls)) |

### 8.8 Secret exposure

A secret in Git, a screenshot or a message is considered exposed, regardless of the duration. Deletion alone is not sufficient.

**Resolution**

1. Replace the secret immediately:

   | Secret | Procedure |
   | --- | --- |
   | Application password, token or JWT key | Section [5.4](#54-rotate-an-application-secret) |
   | AWS key of Jenkins | Section [5.5](#55-rotate-the-aws-key-of-jenkins) |
   | Personal AWS key | Create a new key in IAM, configure it with `aws configure --profile flynest`, delete the old key |
   | Databricks token | Section [5.6](#56-replace-the-databricks-token). Delete the old token in Databricks |
   | GitHub deploy key | Delete it on GitHub, create a new key (section [2.7](#27-create-the-secrets)) and load it (section [5.4](#54-rotate-an-application-secret)) |

2. Inform the engineering lead: what was exposed, where, since when, and the time of replacement.
3. Create a Redmine Bug ticket. The secret itself is never included.
4. Scan the Git history. Expected: `no leaks found`.

   ```bash
   ~/bin/gitleaks git --redact .
   ```

## 9. Daily data pipeline

### 9.1 Design

The pipeline produces the daily business report ([ADR-0016](adr/0016-daily-export.md), [ADR-0018](adr/0018-databricks-medallion.md)).

| Step | Component | Result |
| --- | --- | --- |
| 1. Export, 16:30 while PROD runs | CronJob `daily-export` in PROD | Changed bookings, payments and flights in S3 and Databricks |
| 2. Processing | Databricks job `trainee-30259-flynest-daily-pipeline` | Checked and masked tables, then report tables |
| 3. Report | Databricks dashboard `daily_report` | Bookings, revenue, seats, cancellations |

Raw files are stored under `s3://trainee-30259-flynest-s3-data-raw/<table>/date=<day>/` and are never changed.

### 9.2 Run the pipeline now

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server | 30 seconds, then the Databricks job | Adds data files |

The pipeline runs automatically at 16:30. Running a day twice gives the same report.

1. Start the export. The number must be new for each run.

   ```bash
   sudo kubectl -n flynest create job export-manual-<number> --from=cronjob/daily-export
   ```

2. Check the result:

   ```bash
   sudo kubectl -n flynest get job export-manual-<number>
   ```

**Verification:** the export is `Complete`, the Databricks job `trainee-30259-flynest-daily-pipeline` succeeds, and the dashboard
`daily_report` shows the day.

**Earlier day (backfill):** see section [9.4](#94-backfill-an-earlier-day).

### 9.3 Check a run

1. List the runs (PROD server):

   ```bash
   sudo kubectl -n flynest get jobs
   ```

2. Read the two steps of a run. Expected last line: `Export finished`.

   ```bash
   sudo kubectl -n flynest logs job/<job> -c export
   ```
   ```bash
   sudo kubectl -n flynest logs job/<job> -c upload
   ```

3. List the files of a day (Workstation):

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-data-raw/bookings/date=<YYYY-MM-DD>/ --profile flynest
   ```

### 9.4 Backfill an earlier day

Repeating a day is safe. New files are added, and Databricks replaces the results of that day.

1. Write the job to a file (PROD server). The number must be new.

   ```bash
   sudo kubectl -n flynest create job export-manual-<number> --from=cronjob/daily-export --dry-run=client -o yaml > export-manual.yaml
   ```

2. Set `RUN_DATE` to the day, for example `"2026-12-18"`:

   ```bash
   nano export-manual.yaml
   ```

3. Start the job:

   ```bash
   sudo kubectl -n flynest apply -f export-manual.yaml
   ```

**Verification:** as in section [9.2](#92-run-the-pipeline-now).

### 9.5 Resolve a failed export

1. Read the logs (section [9.3](#93-check-a-run)) and correct the cause.
2. Run the export again (section [9.2](#92-run-the-pipeline-now)).
3. Delete the failed job. This ends the alert.

   ```bash
   sudo kubectl -n flynest delete job <failed job>
   ```

| Symptom | Cause | Resolution |
| --- | --- | --- |
| The step `export` fails with a `psql` error | PostgreSQL is not ready | Section [8.4](#84-database-unavailable), then run the export again |
| The step `upload` fails at the first `aws` command | The export role is missing | `terraform -chdir=infra/terraform/prod plan` must show no change |
| `curl: (22) … 403` | The Databricks token is invalid or expired | Section [5.6](#56-replace-the-databricks-token) |
| No run on a day | PROD was stopped at 16:30 | Backfill the day (section [9.4](#94-backfill-an-earlier-day)) |

A failure inside Databricks is reported by email with the date, the step and the reason.

## 10. Backup and restore

### 10.1 Design

| Property | Value |
| --- | --- |
| Content | All five databases, one file each |
| Schedule | 08:40, 12:40 and 16:40 while PROD runs, by the CronJob `db-backup` |
| Storage | `s3://trainee-30259-flynest-s3-backup/pg/<database>/<UTC time>.dump` |
| Retention | 7 days |
| Maximum data loss | About 4 hours |

**Reference:** [ADR-0017](adr/0017-backup-strategy.md). Disk snapshots are not available, because the academy's policy denies them.

**Selection of the restore procedure**

| Scenario | Procedure | Measured duration |
| --- | --- | --- |
| One database is damaged or deleted | Section [10.4](#104-restore-one-database) | 9 min 17 s |
| The server or its disk is lost | Section [10.5](#105-restore-the-whole-server) | 26 min 27 s |

**Warning:** a restore replaces the current data. If the database still answers, create a backup first (section [10.2](#102-back-up-the-databases-now)).

### 10.2 Back up the databases now

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server | 30 seconds | None |

Backups run automatically at 08:40, 12:40 and 16:40. A manual backup precedes every risky change and every restore.

1. Start the backup. The number must be new for each run.

   ```bash
   sudo kubectl -n flynest create job backup-manual-<number> --from=cronjob/db-backup
   ```

2. Check the result:

   ```bash
   sudo kubectl -n flynest get job backup-manual-<number>
   ```

**Verification:** the job is `Complete`, and a new file exists in S3 (Workstation):

```bash
aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/ --profile flynest
```

**Troubleshooting:** see section [10.6](#106-resolve-a-failed-backup).

### 10.3 Check a backup

1. List the runs (PROD server):

   ```bash
   sudo kubectl -n flynest get jobs
   ```

2. Read the two steps of a run. Expected last line: `Backup finished`.

   ```bash
   sudo kubectl -n flynest logs job/<job> -c dump
   ```
   ```bash
   sudo kubectl -n flynest logs job/<job> -c upload
   ```

### 10.4 Restore one database

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server | About 10 minutes | Replaces the database. Its service is unavailable meanwhile |

The example restores `bookings`. Values for the other databases:

| Database | User | Services to restart | Read by the export |
| --- | --- | --- | --- |
| `auth` | `auth_user` | `auth-service` | No |
| `flights` | `flight_user` | `flight-service` | Yes |
| `bookings` | `booking_user` | `booking-service`, `hold-expiry` | Yes |
| `payments` | `payment_user` | `payment-service` | Yes |
| `notifications` | `notification_user` | `notification-service` | No |

**Procedure**

1. If the database still exists, create a backup (section [10.2](#102-back-up-the-databases-now)), then delete the damaged database:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "DROP DATABASE bookings WITH (FORCE);"
   ```

2. List the backups. The newest is the last line.

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/ --region us-east-1
   ```

3. Copy the backup into the database pod:

   ```bash
   aws s3 cp s3://trainee-30259-flynest-s3-backup/pg/bookings/<file> /tmp/bookings.dump --region us-east-1
   ```
   ```bash
   sudo kubectl -n flynest cp /tmp/bookings.dump postgres-0:/tmp/bookings.dump
   ```

4. Create the database and restrict it to its own user:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "CREATE DATABASE bookings OWNER booking_user;"
   ```
   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "REVOKE ALL ON DATABASE bookings FROM PUBLIC;"
   ```

5. If the export reads the database, restore its access:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "GRANT CONNECT ON DATABASE bookings TO export_reader;"
   ```

6. Restore the data. The command prints nothing when it succeeds.

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- pg_restore -U postgres --dbname=bookings --exit-on-error /tmp/bookings.dump
   ```

7. Restart the services of the database (section [5.1](#51-restart-a-service)).
8. Delete both copies of the backup, because they contain customer data:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- rm /tmp/bookings.dump
   ```
   ```bash
   rm /tmp/bookings.dump
   ```

**Verification:** the number of rows is plausible (section [3.6](#36-inspect-a-database-or-queue)), and the smoke test passes (section [3.4](#34-run-the-smoke-test)).

**Reference:** [restore test](reports/restore-test.md), 9 min 17 s from the loss to the restored data.

### 10.5 Restore the whole server

| Run from | Duration | Impact |
| --- | --- | --- |
| Workstation, then the new PROD server | Under 30 minutes | **Deletes the current server and its disk** |

**Prerequisite:** if the current server still answers, create a backup first (section [10.2](#102-back-up-the-databases-now)).

**Procedure**

1. Find the newest backup run. Its name is the time in the file name, for example `20261223T034047Z`.

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/ --profile flynest
   ```

2. Check that the run is complete. Expected: `5`.

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/ --recursive --profile flynest | grep -c <run>
   ```

3. Upload the restore script:

   ```bash
   aws s3 cp scripts/restore-all.sh s3://trainee-30259-flynest-s3-backup/tools/restore-all.sh --profile flynest
   ```

4. Replace the server. Confirm only if the plan replaces nothing except `aws_instance.app`.

   ```bash
   terraform -chdir=infra/terraform/prod apply -replace=aws_instance.app
   ```

5. After about 3 minutes, open a shell on the new server (section [1.3](#13-access)). The server ID is new.
6. Wait until all applications are `Synced` and `Healthy`, about 6 minutes after the start (section [3.3](#33-check-platform-health)).
7. Restore all databases. Expected last line: `All five databases are restored`.

   ```bash
   sudo /snap/bin/aws s3 cp s3://trainee-30259-flynest-s3-backup/tools/restore-all.sh /tmp/restore-all.sh
   ```
   ```bash
   sudo bash /tmp/restore-all.sh <run>
   ```

**Verification:** the bookings are complete (section [3.6](#36-inspect-a-database-or-queue)), and the smoke test passes with the new address (section [3.4](#34-run-the-smoke-test)).

**Reference:** [recovery drill](reports/recovery-drill.md), 26 min 27 s without data loss.

### 10.6 Resolve a failed backup

1. Read the logs (section [10.3](#103-check-a-backup)) and correct the cause.
2. Create a new backup (section [10.2](#102-back-up-the-databases-now)).
3. Delete the failed job. This ends the alert.

   ```bash
   sudo kubectl -n flynest delete job <failed job>
   ```

| Symptom | Cause | Resolution |
| --- | --- | --- |
| The step `dump` fails with a `pg_dump` error | PostgreSQL is not ready, or a password differs | Section [8.4](#84-database-unavailable) or [8.3](#83-incorrect-or-missing-secret) |
| The step `upload` fails at the first `aws` command | The backup role is missing | `terraform -chdir=infra/terraform/prod plan` must show no change |
| `AccessDenied` during the upload | The role's policy differs from Git | Check the statement `AddDumps` in [infra/terraform/prod/iam.tf](../infra/terraform/prod/iam.tf) |
| No run at 08:40 | PROD started more than 10 minutes late | Create a manual backup |

### 10.7 Verify a backup

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server | Not measured | None on the live data |

This test proves that a backup can be restored. It uses a separate database, `bookings_check`, and does not change the live database.

1. List the backups. The newest is the last line.

   ```bash
   aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/ --region us-east-1
   ```

2. Copy the backup into the database pod:

   ```bash
   aws s3 cp s3://trainee-30259-flynest-s3-backup/pg/bookings/<file> /tmp/check.dump --region us-east-1
   ```
   ```bash
   sudo kubectl -n flynest cp /tmp/check.dump postgres-0:/tmp/check.dump
   ```

3. Create the test database and restore the backup into it:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "CREATE DATABASE bookings_check;"
   ```
   ```bash
   sudo kubectl -n flynest exec postgres-0 -- pg_restore -U postgres --dbname=bookings_check --exit-on-error /tmp/check.dump
   ```

4. Count the bookings in the backup, and compare the result with the live database (section [3.6](#36-inspect-a-database-or-queue)):

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -d bookings_check -c "SELECT status, count(*), sum(total_bdt) FROM bookings GROUP BY status;"
   ```

5. Remove the test database and both copies of the backup:

   ```bash
   sudo kubectl -n flynest exec postgres-0 -- psql -U postgres -c "DROP DATABASE bookings_check;"
   ```
   ```bash
   sudo kubectl -n flynest exec postgres-0 -- rm /tmp/check.dump
   ```
   ```bash
   rm /tmp/check.dump
   ```

**Expected:** both results are equal, except for bookings made after the backup.

## 11. Security

### 11.1 Controls

| Control | Implementation |
| --- | --- |
| Access from the internet | Ports 80 and 443, from the office address only (section [5.7](#57-change-a-firewall-rule)) |
| Traffic between pods | Denied by default. Each allowed connection is defined in [network-policies.yaml](../deploy/base/network-policies.yaml) |
| Pod permissions | Pod Security Standard `restricted`: no root user, no additional rights |
| Backup bucket | Accepts requests only from the PROD network and from the owner's AWS user |

The verification is section [11.2](#112-verify-network-isolation). **Reference:** [security review](reports/security-review.md).

**Troubleshooting**

| Symptom | Cause | Resolution |
| --- | --- | --- |
| The website does not open from the office | The office address changed | Update `allowed_cidrs` (section [5.7](#57-change-a-firewall-rule)) |
| `Connection refused` or a timeout between services | No policy allows the connection | Add the two rules |
| `violates PodSecurity "restricted"` | The pod requires more rights than allowed | Use the `securityContext` of the other pods in [deploy/base](../deploy/base/) |
| A Job fails in its first seconds with a connection error | The policy is not yet active for the new pod | Add a waiting step, as in [deploy/base/migrations.yaml](../deploy/base/migrations.yaml) |
| `AccessDenied` on the backup bucket | The request does not use the permitted user | Use `--profile flynest` |

**Emergency removal of the default rule.** Permitted only when a policy change blocks the service and a rollback takes too long. Argo CD
restores the rule within minutes; the change must be reverted in Git as well.

```bash
sudo kubectl -n flynest delete networkpolicy default-deny
```

### 11.2 Verify network isolation

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | 1 minute | None |

1. Read the name of the `web` pod:

   ```bash
   sudo kubectl -n flynest get pods -l app=web
   ```

2. Connect from `web` to the database. Expected: the connection fails.

   ```bash
   sudo kubectl -n flynest exec <web pod> -- nc -zv -w 5 postgres 5432
   ```

3. Connect from `notification-service` to the database. Expected: `connected`.

   ```bash
   sudo kubectl -n flynest exec deploy/notification-service -- python -c "import socket; socket.create_connection(('postgres', 5432), 5); print('connected')"
   ```

### 11.3 Scan for secrets

The scan covers the complete Git history. Expected: `no leaks found`. Reviewed exceptions are documented in [.gitleaks.toml](../.gitleaks.toml).

```bash
~/bin/gitleaks git --redact .
```

### 11.4 PROD certificate

PROD accepts HTTPS only. It uses a self-signed certificate, because the platform has no domain name.

- Browsers display a warning. The address must match the one in section [3.2](#32-start-or-stop-prod).
- Tools require `curl -k` or `SMOKE_VERIFY_TLS=false`. This is permitted for the PROD address only.

## 12. Failure and verification tests

### 12.1 Overview

| Failure | Section | Expected recovery | Measured |
| --- | --- | --- | --- |
| A pod is lost | Section [12.2](#122-lost-pod) | A new pod starts automatically | 12 s, no failed request |
| A manual change in the cluster | Section [12.3](#123-manual-change-in-the-cluster) | Argo CD restores the state from Git | About 1 s |
| The database stops | Section [12.4](#124-database-failure) | It starts again with its data | About 10 s in DEV |
| Redis stops | Section [12.5](#125-redis-failure) | Login and search continue; an alert is sent | No failed request |
| RabbitMQ stops | Section [12.6](#126-rabbitmq-failure) | The services reconnect | About 30 s |
| The server restarts | Section [12.7](#127-server-restart) | Everything starts automatically | About 2.5 min |
| A faulty release | Section [12.8](#128-faulty-release) | The canary check removes it | 60 s; the first check now takes place after 90 s |
| A database is lost | Section [10.4](#104-restore-one-database) | Restore from the backup | 9 min 17 s |
| The server and its disk are lost | Section [10.5](#105-restore-the-whole-server) | New server and restore | 26 min 27 s |

Before a failure test in PROD, create a backup (section [10.2](#102-back-up-the-databases-now)). Afterwards, run the smoke test (section [3.4](#34-run-the-smoke-test)).

**Reference:** [failure tests](reports/failure-tests.md), [recovery plan](07-recovery.md).

### 12.2 Lost pod

| Run from | Duration | Impact |
| --- | --- | --- |
| Two shells on the PROD server or DEV VM | 1 minute | None expected |

1. In the first shell, monitor the pods:

   ```bash
   sudo kubectl -n flynest get pods -w
   ```

2. In the second shell, delete a pod:

   ```bash
   sudo kubectl -n flynest delete pod -l app=booking-service
   ```

**Expected:** a new pod is `1/1` after about 12 seconds. The old pod continues to answer until then.

### 12.3 Manual change in the cluster

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | 1 minute | None expected |

**Wrong number of pods**

```bash
sudo kubectl -n flynest scale deployment payment-service --replicas=3
```

**Wrong image**

```bash
sudo kubectl -n flynest set image deployment/payment-service payment-service=payment-service:does-not-exist
```

**Result**

```bash
sudo kubectl -n flynest get deployment payment-service -o wide
```

**Expected:** within seconds, the output shows 1 pod and the image from Git again. The running pod is not affected.

### 12.4 Database failure

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | About 10 seconds in DEV | Login, search and booking fail until the database answers |

1. Count the bookings (section [3.6](#36-inspect-a-database-or-queue)), and note the result.

2. Delete the database pod:

   ```bash
   sudo kubectl -n flynest delete pod postgres-0
   ```

3. Monitor the start. Ctrl+C ends it.

   ```bash
   sudo kubectl -n flynest get pods -w
   ```

4. When `postgres-0` and the services are `1/1`, count the bookings again.

**Expected:** both results are equal, because the data is stored on the server's disk. A lost database requires a restore (section [10.4](#104-restore-one-database)).

### 12.5 Redis failure

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | 5 minutes | The login rate limit is inactive during the test |

1. Stop the answers of Redis for 5 minutes:

   ```bash
   sudo kubectl -n flynest exec deploy/redis -- redis-cli CLIENT PAUSE 300000 ALL
   ```

2. Check the pods. Expected: `redis` is `0/1`, and the other services remain `1/1`.

   ```bash
   sudo kubectl -n flynest get pods
   ```

3. Run the smoke test (section [3.4](#34-run-the-smoke-test)). Expected: it passes.

**Expected in PROD:** the email `RedisDown (firing)` arrives after about 3 minutes, and `(resolved)` after the pause.

### 12.6 RabbitMQ failure

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server or DEV VM | 1 minute | Booking is unavailable for about 30 seconds |

```bash
sudo kubectl -n flynest delete pod rabbitmq-0
```

**Expected:** `rabbitmq-0` is ready after about 22 seconds, and `booking-service` is `1/1` about 10 seconds later. Waiting messages are kept.
An event sent during the interruption can be lost (Bug [#664033](https://redmine.bjitgroup.com/issues/664033)).

### 12.7 Server restart

| Run from | Duration | Impact |
| --- | --- | --- |
| PROD server | About 2.5 minutes | PROD is unavailable for about 2 minutes |

1. Restart the server. The session closes.

   ```bash
   sudo reboot
   ```

2. After 1 minute, open a new shell (section [1.3](#13-access)), and check the platform (section [3.3](#33-check-platform-health)).

**Expected:** all services are `1/1` about 2.5 minutes after the restart. The public address stays the same. Some pods show restarts, because
they started before the database.

### 12.8 Faulty release

| Run from | Duration | Impact |
| --- | --- | --- |
| Git, then DEV VM | Not measured | DEV only: some booking requests fail during the check |

1. On a branch, set `FAULT_ERROR_RATE` to `"0.3"` in [deploy/base/booking-service.yaml](../deploy/base/booking-service.yaml), and merge the pull request. About 30% of the new
   version's answers then fail.

2. Monitor the release (section [4.5](#45-monitor-abort-or-repeat-a-canary-release)). Do not release it to PROD.

3. Revert the pull request.

**Expected:** the check is `Failed` after about 90 seconds, the new pod is removed, and the previous version continues to serve. The application
stays `Degraded` until the revert.

**Reference:** the same test in PROD is documented in the [rollback rehearsal](reports/rollback-rehearsal.md).

### 12.9 Verify autoscaling

| Run from | Duration | Impact |
| --- | --- | --- |
| DEV VM and ops VM | 10 minutes | Load and test bookings in DEV |

**Restriction:** this test runs in DEV only. Test bookings would falsify the PROD business report.

1. On the DEV VM, monitor the number of pods:

   ```bash
   sudo kubectl -n flynest get hpa -w
   ```

2. On the ops VM, simulate 50 customers for 5 minutes:

   ```bash
   docker run --rm -i -e BASE_URL=http://192.168.56.10 grafana/k6:1.8.3 run - < /vagrant/tests/load/search-and-book.js
   ```

**Verification:** `flight-service` grows to 3 pods, and returns to 1 pod within about 4 minutes after the test.

**Reference:** [load test report](reports/load-test.md).

**Verify the email queue scaling.** DEV only: the script creates 8,000 test messages. Expected: 3 pods within about 30 seconds.

```bash
sudo kubectl -n flynest exec -i deploy/notification-service -- python - < /vagrant/tests/load/fill-email-queue.py
```

### 12.10 Verify the heartbeat alarm

This test silences the signal of the monitoring for 30 minutes (PROD server). The alarm email arrives after 20 to 25 minutes.

```bash
sudo kubectl -n monitoring exec alertmanager-monitoring-kube-prometheus-alertmanager-0 -c alertmanager -- amtool silence add alertname=Watchdog --duration=30m --comment="Heartbeat test" --alertmanager.url=http://localhost:9093
```

## 13. Rebuild and removal

### 13.1 Select the procedure

| Goal | Procedure | Duration | Impact |
| --- | --- | --- | --- |
| Rebuild DEV | Section [13.2](#132-rebuild-dev) | About 17 minutes | Deletes the DEV data |
| Rebuild PROD with its data | Section [10.5](#105-restore-the-whole-server) | Under 30 minutes | Deletes the server and its disk |
| Rebuild everything from saved images | Section [13.3](#133-destroy-and-rebuild-all-environments) | Not measured in one run | Deletes everything first |
| Build on a new laptop or account | Chapter [2](#2-build-from-zero) | Not measured | None on existing environments |
| Remove everything | Section [13.4](#134-remove-the-platform) | Not measured | Deletes everything |

**Reference:** [rebuild log](reports/rebuild-log.md).

### 13.2 Rebuild DEV

| Run from | Duration | Impact |
| --- | --- | --- |
| PowerShell | About 25 minutes | All data in DEV is deleted. PROD is not affected |

1. Delete the VM:

   ```powershell
   vagrant destroy -f dev
   ```

2. Create it again. Expected last line: `Cluster ready (dev)`.

   ```powershell
   vagrant up dev
   ```

**Verification:** sections [3.3](#33-check-platform-health) and [3.4](#34-run-the-smoke-test) pass on DEV.

**Test status:** tested on 23 December 2026. The cluster was ready after about 12 minutes, and all applications were healthy after at most
25 minutes.

### 13.3 Destroy and rebuild all environments

**Impact:** everything is deleted in AWS and on the VMs. Data that PROD received after its last backup is lost.

**Prerequisites**

- The secret files exist on the workstation (section [2.7](#27-create-the-secrets)).
- `skopeo` and `vagrant.exe` are available in WSL, and at least 10 GB of disk space are free.
- The newest database backup is recent. If necessary, create one (section [10.2](#102-back-up-the-databases-now)).
- The workstation is in the office network, connected to power, and set to never sleep (Windows: Settings, System, Power). Sleep stops the VMs and their clocks.

| Item | Before the destruction | After the rebuild |
| --- | --- | --- |
| Deployed images, Databricks token | Saved by `destroy-all.sh` | Restored by `setup-all.sh` |
| Database backups, raw data | Saved by `destroy-all.sh` | Copied to S3 by `setup-all.sh`. The databases are restored in step 4 |
| Image signatures | Not possible | The first run of `flynest-build` builds and signs all services. They are then released |
| Jenkins build history, metrics and logs | Save the required evidence | Not restored. Build numbers start again at 1 |

**Procedure**

1. Destroy everything:

   ```bash
   ./scripts/destroy-all.sh 2>&1 | tee ~/flynest-backup/destroy-all.log
   ```

2. Rebuild everything:

   ```bash
   ./scripts/setup-all.sh 2>&1 | tee ~/flynest-backup/setup-all.log
   ```

3. Confirm the new subscription in the email from AWS Notifications. Alarms are not delivered before the confirmation.
4. Restore the databases. `setup-all.sh` prints the commands at its end, with the server ID and the newest backup run.
5. Wait for the first run of `flynest-build`. It starts automatically and builds all services, because the new Jenkins has no earlier build.
6. Release to PROD (section [4.3](#43-release-to-prod)).

**Verification**

- The smoke tests of PROD and DEV pass.
- All applications are `Synced` and `Healthy` on PROD and DEV (section [3.3](#33-check-platform-health)). The smoke test does not cover the monitoring.
- The bookings are complete (section [3.6](#36-inspect-a-database-or-queue)).

**Test status:** completed on 24 December 2026 in 2 h 7 min, from the start of the destruction to both smoke tests. The run required unplanned
corrections: the first start of Grafana, the first start of Prometheus on PROD, and the clock of the ops VM. The corrections are part of the
scripts. A run with all corrections has not been recorded yet.

### 13.4 Remove the platform

| Run from | Impact | Rollback |
| --- | --- | --- |
| Workstation | Deletes PROD, all backups, all images and both VMs | None |

**Prerequisite:** all evidence and data that must be kept are saved outside the platform (section [13.3](#133-destroy-and-rebuild-all-environments)).

```bash
./scripts/destroy-all.sh --final
```

The script shows a preview and requires the word `destroy`.

The script deletes the CI and DEV access keys, all Terraform stacks and both VMs. It then searches for remaining resources.

**Order of the stacks:** `prod`, then `data-raw`, then `bootstrap`. The stack `bootstrap` holds the state of the others and is always
destroyed last.

**Verification:** the list is empty (`[]`). Resources deleted seconds ago can still appear for a minute.

```bash
aws resourcegroupstaggingapi get-resources --profile flynest --region us-east-1 --tag-filters Key=Owner,Values=trainee-30259 --query "ResourceTagMappingList[].ResourceARN"
```

## Appendix: revision history

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 0.1 | 8 Dec 2026 | Sujoy (trainee 30259) | First sections: build and destroy the cloud resources |
| 0.2 | 8 Dec 2026 | Sujoy (trainee 30259) | Open a shell on the server; stop and start it |
| 0.3 | 9 Dec 2026 | Sujoy (trainee 30259) | Set up and check the PROD cluster (k3s and Argo CD) |
| 0.4 | 9 Dec 2026 | Sujoy (trainee 30259) | Automatic start and stop; [server.sh](../scripts/server.sh) |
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
| 1.17 | 23 Dec 2026 | Sujoy (trainee 30259) | Bring back the whole server with [restore-all.sh](../scripts/restore-all.sh) (13), as measured in the recovery drill |
| 1.18 | 23 Dec 2026 | Sujoy (trainee 30259) | Autoscaling, the load test and the queue test (15); what to do for five more alert emails (11.5) |
| 1.19 | 23 Dec 2026 | Sujoy (trainee 30259) | Repeat a canary whose check found no numbers (9.8) |
| 2.0 | 23 Dec 2026 | Sujoy (trainee 30259) | Reorganized into 13 chapters, with one place for each subject. New: build from zero (2), a response for every alert (7), incident response (8). Section numbers in older rows refer to the previous structure |
| 2.1 | 24 Dec 2026 | Sujoy (trainee 30259) | Complete rebuild (13.3): the scripts save and copy back the data; new entries for Grafana and Prometheus (6.4) and the VM clock (3.9) |
