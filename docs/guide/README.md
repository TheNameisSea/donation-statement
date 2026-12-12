# Team Guide — Work Division & Plan

| Member | Role | Guide |
|---|---|---|
| **Member A** — _name_ | Database Architect: requirements, ERD, schema/DDL, data, performance | [member-a-database.md](member-a-database.md) |
| **Member B** — _name_ | Database Logic & Security: procedures, triggers, views, analytics SQL, roles/encryption | [member-b-logic-security.md](member-b-logic-security.md) |
| **Member C** — _name_ | Web & Integration: Flask app, auth, CRUD UI, donation/QR flow, dashboards, E2E tests | [member-c-web.md](member-c-web.md) |

Everyone: read [github-workflow.md](github-workflow.md), [`../idea.md`](../idea.md) and [`../../DECISION.md`](../../DECISION.md) first.

## Review pairs (who you hand work to)

```
A ──reviews──> B's procedures/triggers/security   (A owns the schema they depend on)
B ──reviews──> A's schema & perf, C's DB calls    (B consumes the schema; C calls B's procedures)
C ──reviews──> B's views/reports, A's seed data   (C consumes them in the UI)
A ──reviews──> C's auth & tests
```
Everyone reviews DECISION.md changes, the README, the design document and the slides.

## Timeline

| Date (2026) | Milestone | Tasks due |
|---|---|---|
| **Sun Dec 13** | **Topic registration + public repo + README** | T0 (all) |
| Tue Dec 15 | Design frozen enough to code against | A1, A2, B0 |
| Thu Dec 17 | **Core DDL merged** (critical path) | A3, C1 |
| **Fri Dec 18** | **Peer review of other teams' proposals** | everyone reviews ≥ 1 other team |
| Sat Dec 19 | Sample data | A4 |
| Sun Dec 20 | Core logic | B1, B2 |
| Mon Dec 21 | Security, CRUD UI | B5, C2 |
| Tue Dec 22 | Reports, donation flow | B3, C3 |
| Wed Dec 23 | Flags, dashboards | B4, C4 |
| Thu Dec 24 | Performance evidence, design doc draft | A5, A6 draft |
| **Fri Dec 25** | **Design document submitted (ERD, DDL, task division)** | A6 |
| Sat Dec 26 (noon) | **Feature freeze**, E2E tests, bug fixing | C5 |
| **Sun Dec 27** | **Final submission: report PDF + slides PDF + GitHub** | S1 (all) |
| **Mon Dec 28** | **Presentation (10–15 min) + Q&A** | S2 (all) |

## All tasks & dependencies

| ID | Task | Owner | Depends on | Blocks | Reviewer | Due |
|---|---|---|---|---|---|---|
| T0 | Repo, README, topic registration | All (A leads README, C sets up repo) | idea.md | everything | all | Dec 13 |
| A1 | Requirements + conceptual ERD | A | T0 | A2, B0 | B | Dec 15 |
| A2 | Logical schema 3NF + data dictionary | A | A1 | A3, B0 | B | Dec 15 |
| B0 | Interface contract (procedure signatures, view columns) | B | A2 | B1, B3, C2, C3, C4 | A + C | Dec 15 |
| A3 | DDL: tables, keys, constraints, build.sql | A | A2 | A4, A5, B1–B5, C2–C4 | B | Dec 17 |
| C1 | Flask skeleton, DB connection, auth, RBAC | C | T0 (A3 for real DB) | C2–C5 | A | Dec 17 |
| A4 | Sample + bulk data generator | A | A3 | A5, B3 tests, C4 demo | C | Dec 19 |
| B1 | Core stored procedures | B | A3, B0 | B3, B4, C2, C3 | A | Dec 20 |
| B2 | Triggers (append-only, caps, audit, validation) | B | A3 | B4, C5 | A | Dec 20 |
| B5 | MySQL roles/users/grants, encryption | B | A3, B1 | C1 (DB user), C5 | C | Dec 21 |
| C2 | Entity management pages (CRUD, search, filter, sort) | C | C1, B1 | C5 | B | Dec 21 |
| B3 | Views, analytics queries, reporting summary + event | B | A3, B1, A4 | C4, A5 | C | Dec 22 |
| C3 | Donation flow: VietQR, mock bank, webhook | C | C1, B1 | C5 | B | Dec 22 |
| B4 | Red-flag detection (event scheduler) | B | B1, B2, B3 | C4 | A | Dec 23 |
| C4 | Public statement, flex checker, trace, dashboards | C | B3, B4, A4 | C5 | B | Dec 23 |
| A5 | Indexing, partitioning, before/after evidence | A | A3, A4, B3 | A6, S1 | B | Dec 24 |
| A6 | Design document (ERD, DDL, task division) | A | A1–A3, this guide | — | all | Dec 25 |
| C5 | E2E + integration tests, demo script | C | C2–C4, B2, B5 | S2 | A | Dec 26 |
| S1 | Final report PDF + slides PDF | All (A coordinates) | everything | S2 | all | Dec 27 |
| S2 | Rehearsal + presentation | All | S1, C5 | — | — | Dec 28 |

### Critical path
`A1 → A2 → A3 → B1 → B3 → C4 → C5 → S1`
A3 (Dec 17) is the most important date. If it slips, tell the team immediately.

### Working in parallel before A3 is merged
- **B** writes procedures against the draft DDL on A's branch and the interface contract (B0).
- **C** builds the Flask skeleton, auth pages and UI against the interface contract with fake data (stub functions returning sample rows), then swaps in real calls.

## Shared tasks (all members)

- **T0 (Dec 13):** confirm member names/roles in README, confirm or change the *Proposed* decisions in DECISION.md (tech stack D-024 especially), register the topic.
- **Peer review (Dec 18):** each member reviews at least one other team's proposal; collect the feedback we receive into an issue.
- **S1 report sections:** each member writes the sections for their own tasks (A: design + performance, B: DB objects + security, C: web + testing).
- **S2 presentation:** each member presents their own part; C drives the live demo.
