# ADR-0010: One PostgreSQL instance, one database per service

| Status | Date | Ticket |
|---|---|---|
| Accepted | 2026-12-03, accepted 2026-12-23 | [T1.4.1 #659686](https://redmine.bjitgroup.com/issues/659686) |

## Context
- *"Each part keeps its own data, and the product uses at least two different ways of storing data"* (*Project Handbook, §3.1*).
- Five FlyNest services need a relational database: auth, flights, bookings, payments, notifications.
- PROD has 4 GiB of RAM in total (*AWS Guideline, §2*).

## Options considered
| Option | Pros | Cons |
|---|---|---|
| **A.** One PostgreSQL instance; one database and user per service | Each service owns its data; one process to run, watch and back up; low memory | One shared point of failure |
| **B.** One PostgreSQL instance per service | Strongest isolation | Five instances, about 100–200 MB each; five backups |
| **C.** One database with a schema per service | Lightest | Services could read each other's data |
| **D.** Amazon RDS | Managed backups | Not an allowed service; extra cost |

## Decision
**Option A is selected: one PostgreSQL 16 instance, with a separate database and user for each service.**

Why:
- Clear data ownership: each service can open only its own database.
- Lowest cost and one backup routine for everything.
- Redis is the second storage type (search cache and login rate limit).

The databases are created by [`db/init/01-create-databases.sh`](../../db/init/01-create-databases.sh).

## Consequences
**Benefits**
- One backup covers all databases ([ADR-0017](0017-backup-strategy.md)).

**Accepted risks**
- PostgreSQL is a single point of failure. Mitigation: backups every 4 hours and a tested restore.

**Revisit if**
- A service needs a different database engine or must scale on its own.

## Evidence
| Evidence | Proves | State |
|---|---|---|
| [`restore-all.sh`](../../scripts/restore-all.sh), 24 Dec: five databases created, each with its own owner, and restored one by one ([rebuild log](../reports/rebuild-log.md)) | One database per service | Done |
| `flight_user` on the database `bookings`: `permission denied for database` ([security review](../reports/security-review.md)) | Each service reads only its own database | Done |
| `docker compose ps` with PostgreSQL healthy, [Redmine #659549](https://redmine.bjitgroup.com/issues/659549) | The setup runs | Done |
