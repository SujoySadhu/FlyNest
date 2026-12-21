# Failure tests in PROD (T4.1.3)

> Version 1.0, 21 Dec 2026: all five tests, run in PROD between 13:46 and 16:09. Ticket
> [T4.1.3 #660056](https://redmine.bjitgroup.com/issues/660056). Times are Dhaka time unless marked UTC.

**Result in short.** PROD healed by itself in all five tests, with no data lost and no step by hand; even a full
server reboot was over in about 2.5 minutes. Two gaps were found and became Bug tickets: no alert while Redis is
down (the login rate limit is then off; fixed by the `RedisDown` alert, PR #68), and booking stops for about 30
seconds whenever RabbitMQ restarts.

| Test | What we broke | Recovery | Failed requests | Alert | Result |
| --- | --- | --- | --- | --- | --- |
| (a) | Deleted the booking-service pod | New pod `Running` after 12 s, by itself | **0** | None (as expected) | Passed |
| (b) | Redis stopped answering for 2 min (`CLIENT PAUSE`) | Redis answered again when the pause ended; nothing else needed | **0**: login and search kept working (login about 150 ms slower) | **None**: gap, [Bug #664032](https://redmine.bjitgroup.com/issues/664032) | Passed, 1 gap |
| (c) | Deleted the RabbitMQ pod | RabbitMQ ready after 22 s; booking-service reconnected by itself | Booking unavailable for **about 30 s**; one smoke test timed out | `HighErrorRate` for notification-service, 15:19 to 15:24 | Passed, 1 gap: [Bug #664033](https://redmine.bjitgroup.com/issues/664033) |
| (d) | Set booking-service's image to a tag that does not exist, directly in the cluster | **Argo CD reverted it from Git within seconds** (automated sync, 1 s) | **0**: no bad pod was ever started | None needed | Passed |
| (e) | `sudo reboot` of the server, twice | Server booted in 39 s; all pods ready about 2.5 min after the command, by themselves | No service for about 2 min (connection refused, then `503` while pods started) | None (too short for the heartbeat alarm) | Passed |

## How we tested

- A safety backup first (`backup-manual-3`, 13:46).
- The probe on the ops VM (`scripts/probe.sh`, one request about every 2 s) where it helps, the end-to-end smoke
  test (`tests/smoke/smoke_test.py`) during and after each failure, `kubectl get pods -w` on the server, and the
  services' own logs in CloudWatch or `kubectl logs`.
- **Probe noise.** From the office, about 10% of the probe's requests got no answer (`000`) in bursts of up to 20 s,
  also before and after the failures. booking-service's log in CloudWatch shows these requests never reached the
  server, so they were lost on the network. Every result below is checked against the server's own logs.

## (a) booking-service pod deleted, 13:46

- **Hypothesis.** booking-service runs one replica, so a new pod needs 10 to 30 s and some requests fail meanwhile.
- **What happened.** Deleted at 13:46:38. The new pod was `1/1 Running` 12 s later. booking-service logged a
  request every 1.8 to 2.1 s right through the change (13:46:36.6, 13:46:38.7, 13:46:40.7, …): **no gap, no failed
  request**. The old pod kept answering while it shut down (30 s grace period) until the new one was ready. The smoke
  test passed afterwards; Grafana showed 0% server errors.
- **Better than expected.** The "Pod restarts" panel stays at 0, because a deleted pod is replaced by a new pod, not
  restarted.

## (b) Redis not answering, 14:54:47 to 14:56:47

- **What Redis does.** auth-service: login rate limits. flight-service: the search cache. Nothing is stored in it.
- **How.** `redis-cli CLIENT PAUSE 120000 ALL`: Redis stops answering every command for 2 minutes, then continues by
  itself. Scaling Redis to 0 would not last: Argo CD's self-heal would start it again at once.
- **What happened.** Redis turned `0/1` (its own check failed); auth-service and flight-service stayed `1/1`. Two
  smoke tests at 14:55:01 and 14:55:22 passed: login `200` in 732 and 686 ms (normally 511 to 575 ms), search `200`
  in 209 ms, airports `200` every 2 s.
- **Gap.** auth-service logged `Login rate limit bypassed because Redis is unavailable`: login stays up, but the
  protection against password guessing is off, and **no alert** tells anyone. [Bug #664032](https://redmine.bjitgroup.com/issues/664032):
  an alert when Redis is not ready (T4.2.1).

## (c) RabbitMQ pod deleted, 15:15:02

- **Expected from the code.** booking-service's readiness check needs a RabbitMQ connection, and it reconnects every
  5 s. An event that cannot be sent within about 3.5 s is dropped (no outbox table).
- **What happened.** booking-service turned `0/1` a few seconds after the delete. RabbitMQ started in 14.4 s and was
  ready at 15:15:24; booking-service and notification-service reconnected at 15:15:31 and 15:15:32, and booking was
  `1/1` again at about 15:15:35. **Booking was unavailable for about 30 s**: a smoke test in that time timed out at
  the booking step instead of failing quickly. The queues are on disk, so no waiting message was lost.
- **Alert.** `HighErrorRate` fired for **notification-service** at 15:19 (more than 5% failed requests while it
  had no broker) and resolved at 15:24, by email.
- **Gap.** A booking does not need the broker, but the readiness check does, so every RabbitMQ restart (and every
  server reboot) stops booking; events sent in that time are lost. [Bug #664033](https://redmine.bjitgroup.com/issues/664033):
  readiness without the broker, and an outbox table. If it is not fixed before the freeze, it is a known limitation of
  v1.0.

## (d) A bad image tag, 15:37

- **How.** `kubectl patch` set booking-service's image to `…booking-service:does-not-exist` directly in the cluster,
  as a careless person might.
- **What happened.** No new pod ever appeared: the old pod (`…857b4ff95-fz46k`) kept running. A second identical
  patch still said `patched`, which shows the first change had already been undone. Argo CD's last sync was
  **automated** (`initiatedBy: automated`) at 09:37:53 UTC and took 1 s (`successfully synced`); the image is back
  to `@sha256:8b837d07…`, the digest in Git.
- **The normal path.** A bad image cannot arrive through a release either: the promotion job checks the Cosign
  signature of the exact digest, so a missing or unsigned image stops at its "Signatures" stage (Runbook 9.7).

## (e) Server reboot, 15:58 and 16:06

- **Hypothesis.** The server restarts in 1 to 2 minutes, then k3s and the pods start by themselves; booking waits for
  RabbitMQ (test c). About 3 to 6 minutes without service; the public IP stays the same (only stop and start change it).
- **What happened (second reboot, the one with full output).** `sudo reboot` at 16:06:15; the server had booted at
  16:06:54 (`uptime -s`). The probe got no connection from 16:06:27 to 16:07:54, then `503` from 16:07:56 to 16:08:11
  while Traefik was up but the pods were not ready. Postgres was ready first; web and auth-service crashed a few times
  (`CrashLoopBackOff`) until their dependencies were up, then ran; RabbitMQ, booking-service and notification-service
  were ready at about 16:08:55. The smoke test passed and all six CloudWatch alarms stayed `OK`.
- **The first reboot** at about 15:58 looked the same: a `502` at 15:58:50, then about 2 minutes without connection.
- **Alerts.** None: 2 minutes is shorter than the heartbeat alarm's window. Data was intact: Postgres and RabbitMQ keep
  it on disk, and the smoke test booked, paid and cancelled.

## What we learned

1. **Kubernetes and Argo CD heal the common failures by themselves**: a lost pod in seconds, a hand-made change in
   about a second, a whole server in about 2.5 minutes.
2. **"Fail open" needs an alert.** Keeping login up without Redis is right for users, but a silent security downgrade
   is not. The `RedisDown` alert (PR #68) now reports it after 2 minutes.
3. **A readiness check should only need what the service cannot work without.** booking-service's dependence on
   RabbitMQ turns a 15-second broker restart into a 30-second booking outage.
4. **Measure from the server, not only from the office.** The office network loses about 10% of requests in bursts;
   the server's logs tell real failures from network noise.
5. **Start-up order sorts itself out, slowly.** After a reboot, services that start before their database crash a few
   times and are restarted by Kubernetes. It works, but it adds about a minute; start-up checks that wait for the
   database would make the restart quieter.
