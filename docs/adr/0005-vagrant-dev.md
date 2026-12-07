# ADR-0005: DEV as a Vagrant multi-machine setup (dev 4 GB, ops 4 GB)

| Status | Date | Ticket |
|---|---|---|
| Proposed | 2026-12-03 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686); built in T2.2.2 |

## Context
- *"DEV runs on a virtual machine on your own computer, so changes are tried there first"* (*Project Handbook, §4, need 1*).
- Every environment must be rebuildable from code (*need 2*).
- The laptop has 16 GB of RAM and must also run Jenkins and central monitoring ([ADR-0019](0019-jenkins-ops-vm.md)).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** Vagrant with two VMs: `dev` (4 GB, k3s) and `ops` (4 GB, Jenkins and monitoring) | VMs are code; one command rebuilds them; DEV isolated from CI | Uses 8 GB; VirtualBox can conflict with WSL 2 |
| **B.** One large VM for everything | Less overhead | CI builds starve DEV; one failure takes down both |
| **C.** Hand-made VMs | Quick | Not code, so it fails need 2 |
| **D.** kind or k3d directly on the laptop | Very light | Not a VM as the handbook asks |

## Decision
**We chose A: Vagrant with a `dev` VM (4 GB) and an `ops` VM (4 GB), defined in one Vagrantfile.**

Why:
- Both VMs are code and rebuild with one command.
- Keeping DEV apart from CI and monitoring makes each predictable.

How `ops` fits in 4 GB:
- Jenkins runs **one build at a time** (one executor), so memory peaks never stack.
- Jenkins's Java memory is capped at 768 MB.
- The VM has 2 GB of swap as a safety net for rare peaks.

## Consequences
**Benefits**
- DEV and PROD both run k3s ([ADR-0002](0002-k3s.md)), so behaviour matches.

**Risks we accept**
- 8 GB of the laptop's 16 GB is in use while the VMs run.
- Builds run one at a time, so two changes pushed together wait in a queue.

**Revisit if**
- VirtualBox will not run alongside WSL 2. Fallback: Vagrant with the Hyper-V provider.
- Jenkins or Prometheus on `ops` is killed for lack of memory. Fix: raise `ops` to 5 GB (one line in the Vagrantfile).

## Evidence
| Evidence | Proves | State |
|---|---|---|
| `vagrant status` with both VMs running | DEV exists as code | Planned (T2.2.2) |
| `free -h` on `ops` during a build | `ops` fits in 4 GB | Planned (T2.3.2) |
| Timed `vagrant destroy -f` then `vagrant up` | DEV rebuilds from code | Planned (T2.2.2) |
