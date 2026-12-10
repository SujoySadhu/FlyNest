# Container image scan and triage (Trivy)

| Version | Date | Author | Change |
| --- | --- | --- | --- |
| 0.1 | 10 Dec 2026 | Sujoy (trainee 30259) | First scan of all 7 images, hardening, triage of what is left ([T2.3.1 #660033](https://redmine.bjitgroup.com/issues/660033)) |

## 1. How the scan is run

On the `ops` VM, from `/vagrant/apps`, for each image:

```bash
docker build -t flynest/<service>:hardened <service>
docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v trivy-cache:/root/.cache \
  aquasec/trivy:0.77.0 image --quiet --scanners vuln --severity HIGH,CRITICAL flynest/<service>:hardened
```

Only High and Critical findings are tracked. Jenkins runs the same scan on every build from T2.3.2.

**Release builds use `docker build --no-cache`.** The base images are pinned by digest, so without `--no-cache` Docker reuses the saved result of the `apt-get upgrade` / `apk upgrade` step forever and new security fixes never arrive. This happened during this scan: the first Python images still had openssl 3.5.9 although 3.5.10 was already published; rebuilding with `--no-cache` installed it.

## 2. Before and after

| Image | Size before | Size after | High + Critical before | High + Critical after | What changed |
| --- | --- | --- | --- | --- | --- |
| auth-service | 279 MB | 266 MB | 34 + 1 | **0 + 0** | npm, yarn and corepack removed from the final image (they held every finding); packages installed once in the build stage |
| payment-service | 275 MB | 263 MB | 34 + 1 | **0 + 0** | Same as auth-service |
| booking-service | 61.4 MB | 50.2 MB | 44 + 6 | **0 + 0** | Go 1.23.12 → 1.27.5; amqp091-go 1.10.0 → 1.17.0, pgx 5.7.5 → 5.13.0, x/text 0.24.0 → 0.45.0, x/crypto no longer needed; smaller binaries (`-trimpath -s -w`); tests pass |
| web | 74.3 MB | 114 MB | 75 + 3 | **0 + 0** | nginx 1.27 (Alpine 3.21) → nginx 1.31.7 mainline (Alpine 3.24) plus `apk upgrade`. Larger because the newer nginx image has more modules; accepted for zero known flaws |
| flight-service | 305 MB | 346 MB | 64 + 1 | **50 + 0** | PyJWT 2.10.1 → 2.15.1 (fixes the Critical authentication bypass); Debian fixes for openssl, libc and zstd installed; tests pass (9 of 9). Left: Debian packages with no fix and starlette, see section 3 |
| notification-service | 223 MB | 264 MB | 56 + 0 | **47 + 0** | Debian fixes for openssl, libc and zstd installed. Left: Debian packages with no fix, see section 3 |
| data-generator | 204 MB | 245 MB | 56 + 0 | **47 + 0** | Debian fixes for openssl, libc and zstd installed. Left: Debian packages with no fix, see section 3 |

The Python images grew by about 41 MB: `apt-get upgrade` writes the new libc and openssl files in a new layer, while the old copies stay in the base layer below. They shrink again once a newer `python:3.12-slim` with these fixes is published and pinned. Security first; size recorded honestly.

Every image also got: base images pinned by digest, OCI labels (`title`, `source`, `revision`, `version`, `created`) and a non-root user (`node`, `nonroot`, `101` or `10001:10001`).

## 3. Triage of what is left

All remaining findings are **High**; there is **no Critical** in any image. They are in the Debian base of `python:3.12-slim` (flight-service, notification-service, data-generator) and in starlette (flight-service only). One row per vulnerability; the Packages column lists every package that carries it.

Decisions: **fixed** = removed by an upgrade in this task; **accept** = no fix exists yet, the risk is acceptable for the reason given; **not affected** = the vulnerable feature is not used.

| CVE | Packages | Images | Fixed version | Decision | Reason | Date |
| --- | --- | --- | --- | --- | --- | --- |
| CVE-2026-76642 | util-linux, bsdutils, login, mount, libblkid1, libmount1, libsmartcols1, libuuid1, liblastlog2-2 | 3 Python | none yet | accept | Mount helper flaw. The services never call `mount`; they run as user 10001 without the privileges `mount` needs | 10 Dec 2026 |
| CVE-2026-78408 | same as above | 3 Python | none yet | accept | `nsenter` flaw. Never called; needs root and namespace privileges the container does not have | 10 Dec 2026 |
| CVE-2026-78409 | same as above | 3 Python | none yet | accept | `X-mount.subdir` mount option flaw. `mount` is never called | 10 Dec 2026 |
| CVE-2026-78410 | same as above | 3 Python | none yet | accept | Restricted bind mount flaw. `mount` is never called | 10 Dec 2026 |
| CVE-2026-54369 | libacl1 | 3 Python | none yet | accept | Symlink attack on ACL tools. No ACL tool is run; the user cannot change system files | 10 Dec 2026 |
| CVE-2025-69720 | libncursesw6, libtinfo6, ncurses-base | 3 Python | none yet | accept | Terminal library. The services have no terminal and never draw text screens | 10 Dec 2026 |
| CVE-2026-119373 | libsqlite3-0 | 3 Python | none yet | not affected | SQLite flaw. FlyNest uses PostgreSQL only; no service imports `sqlite3` (checked in the code) | 10 Dec 2026 |
| CVE-2026-119374 | libsqlite3-0 | 3 Python | none yet | not affected | As above (FTS5 feature of SQLite) | 10 Dec 2026 |
| CVE-2026-119379 | libsqlite3-0 | 3 Python | none yet | not affected | As above (SQLite sessions) | 10 Dec 2026 |
| CVE-2026-16742 | libsystemd0, libudev1 | 3 Python | none yet | not affected | `systemd-homed` flaw. There is no systemd inside a container | 10 Dec 2026 |
| CVE-2026-9538 | perl-base | 3 Python | deferred by Debian | not affected | Perl Archive::Tar flaw. No Perl program is run | 10 Dec 2026 |
| CVE-2026-107494 | openssl, libssl3t64, openssl-provider-legacy | 3 Python | 3.5.10-1~deb13u1 | fixed | Installed by `apt-get upgrade` (build with `--no-cache`) | 10 Dec 2026 |
| CVE-2026-124709 | openssl, libssl3t64, openssl-provider-legacy | 3 Python | 3.5.10-1~deb13u1 | fixed | As above | 10 Dec 2026 |
| CVE-2026-136270 | libc-bin | 3 Python | 2.41-12+deb13u6 | fixed | As above | 10 Dec 2026 |
| CVE-2026-124851 | libzstd1 | 3 Python | 1.5.7+dfsg-1+deb13u1 | fixed | As above | 10 Dec 2026 |
| CVE-2025-62727 | starlette 0.46.2 | flight-service | 0.49.1 | not affected | `Range` header flaw in file responses. The service serves JSON only: no `FileResponse` or `StaticFiles` (checked in the code) | 10 Dec 2026 |
| CVE-2026-48818 | starlette 0.46.2 | flight-service | 1.1.0 | not affected | Windows UNC path flaw in `StaticFiles`. Not used, and the service runs on Linux | 10 Dec 2026 |
| CVE-2026-54283 | starlette 0.46.2 | flight-service | 1.3.1 | not affected | `request.form()` limits. The service reads no forms (checked in the code) | 10 Dec 2026 |

## 4. Follow-up

- **Starlette:** the fixed starlette needs FastAPI 0.166, which breaks the request metrics middleware (`app/main.py`, route lookup now meets an `_IncludedRouter` with no `path`; 2 of 9 tests fail). Upgrade FastAPI and rewrite the lookup as a separate task.
- **Python base image:** a slimmer base (distroless or Alpine) would remove most of the Debian packages above. Planned as a later improvement.
- **Re-check:** every Jenkins build rescans (with `--no-cache`); review the "accept" rows at each checkpoint, as Debian may publish fixes.
