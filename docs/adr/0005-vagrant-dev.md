# ADR-0005: DEV as a Vagrant multi-machine setup (dev 4 GB, ops 4 GB)

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-09 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in [T2.2.2 #660031](https://redmine.bjitgroup.com/issues/660031) |

## Context
- *"DEV runs on a virtual machine on your own computer, so changes are tried there first"* (*Project Handbook, §4, need 1*).
- Every environment must be rebuildable from code (*need 2*).
- The laptop has 16 GB of RAM and must also run Jenkins and central monitoring ([ADR-0019](0019-jenkins-ops-vm.md)).
- The laptop runs Windows 11 with WSL for the command-line tools (Git, Terraform, AWS CLI).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Vagrant with two VMs: `dev` (4 GB, k3s) and `ops` (4 GB, Jenkins and monitoring) | VMs are code; one command rebuilds them; DEV isolated from CI | Uses 8 GB; VirtualBox can conflict with WSL 2 |
| **B.** One large VM for everything | Less overhead | CI builds starve DEV; one failure takes down both |
| **C.** Hand-made VMs | Quick | Not code, so it fails need 2 |
| **D.** kind or k3d directly on the laptop | Very light | Not a VM as the handbook asks |

## Decision
**Option A is selected: Vagrant with a `dev` VM (4 GB) and an `ops` VM (4 GB), defined in one Vagrantfile (`infra/vagrant/`).**

Why:
- Both VMs are code and rebuild with one command.
- Keeping DEV apart from CI and monitoring makes each predictable.

How it is built:
- Box `bento/ubuntu-24.04` at a pinned version, 2 CPUs per VM.
- `dev` (192.168.56.10) runs `scripts/bootstrap.sh dev`, the same script as PROD, so DEV and PROD get the same k3s and Argo CD versions.
- `ops` (192.168.56.20) runs Docker with Jenkins and Grafana at pinned versions (`ops-setup.sh`, `ops-compose.yml`).

How `ops` fits in 4 GB:
- Jenkins runs **one build at a time** (one executor), so memory peaks never stack.
- Jenkins's Java memory is capped at 768 MB.
- The box already has about 3 GB of swap as a safety net; the setup adds 2 GB only if a box has none.

## Findings during implementation (9 Dec)
The "Revisit if" condition below came true. With WSL 2, Windows runs Hyper-V and Virtualization-Based Security (VBS). VirtualBox then cannot use the CPU's VT-x directly and falls back to running through Hyper-V ("NEM" mode in `VBox.log`).
- `dev` alone booted in 21 s, but `ops` booted next to it took **24 min 41 s** (kernel stage), so Vagrant timed out and left the VM half set up.

**Fix chosen:** keep VirtualBox, switch WSL to version 1 (it needs no hypervisor), and turn Hyper-V and VBS off. VirtualBox now uses VT-x directly ("HM" mode): `ops` boots in **13.7 s** and `dev` in **22.4 s**, both at the same time.

Why not the other ways:
- **Hyper-V provider for Vagrant:** would also work, but changes how the VMs get fixed addresses and needs the Vagrantfile reworked.
- **Remove WSL completely:** every tool and script would need rebuilding on Windows; WSL 1 keeps them all.

The laptop steps, and how to undo each one, are in the [Runbook, section 2.3](../06-runbook.md#23-prepare-windows).

## Consequences
**Benefits**
- DEV and PROD both run k3s `v1.34.13+k3s1` ([ADR-0002](0002-k3s.md)), so behaviour matches.
- Both VMs boot in under 30 s and run together.

**Accepted risks**
- 8 GB of the laptop's 16 GB is in use while the VMs run.
- Builds run one at a time, so two changes pushed together wait in a queue.
- WSL 1 cannot run Docker: images are built and scanned on `ops`, which has Docker and the repository at `/vagrant`.
- Windows VBS is off on this laptop. No VBS security service was in use (`SecurityServicesRunning` was empty), so no protection is lost.

**Revisit if**
- Jenkins or Prometheus on `ops` is killed for lack of memory. Fix: raise `ops` to 5 GB (one line in the Vagrantfile).
- WSL 2 is needed again (for example, Docker in WSL). Then move the VMs to the Hyper-V provider instead.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| `vagrant status`: `dev` and `ops` running, [Redmine #660031](https://redmine.bjitgroup.com/issues/660031) | DEV exists as code | Done |
| `kubectl get nodes -o wide` on `dev`: Ready, `192.168.56.10`, `v1.34.13+k3s1` | DEV runs the same k3s as PROD | Done |
| `free -m`: `dev` 3913 MB total, 2684 MB available; `ops` 3913 MB total, 2801 MB available, 2.9 GB swap | Each VM fits in its 4 GB | Done |
| `VBox.log`: NEM before, `HM: Using VT-x` after; `systemd-analyze`: `ops` 24 min 41 s before, 13.7 s after | The hypervisor fix works | Done |
| First `flynest-build` on a new `ops` VM, 24 Dec: all services tested, built and scanned while Grafana ran on the same VM; every stage passed, [Redmine #660073](https://redmine.bjitgroup.com/issues/660073) | `ops` completes a full build with 4 GB | Done |
| `vagrant destroy -f` then `vagrant up`: both VMs rebuilt from nothing in about 17 minutes (finished 22:06 on 9 Dec), most of it downloading images | DEV rebuilds from code | Done |
