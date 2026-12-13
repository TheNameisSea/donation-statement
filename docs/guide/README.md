# Team Guide — Work Division & Plan

| Member | GitHub | Role | Guide |
|---|---|---|---|
| **Member A** — Do Chi Hai | [TheNameisSea](https://github.com/TheNameisSea) | Database Architect: requirements, ERD, schema/DDL, data, red flags, performance, design doc | [member-a-database.md](member-a-database.md) |
| **Member B** — Pham Duy Phat | [phamduyphat](https://github.com/phamduyphat) | Database Logic & Security: interface contract, procedures, triggers, roles/encryption, views & analytics | [member-b-logic-security.md](member-b-logic-security.md) |
| **Member C** — Nguyen Vu Nhat Minh | [garan1610](https://github.com/garan1610) | Web & Integration: Flask app, auth/RBAC, CRUD UI, VietQR + mock bank, dashboards, E2E tests, demo | [member-c-web.md](member-c-web.md) |

**Everyone reads first:** [`../idea.md`](../idea.md), [`../../DECISION.md`](../../DECISION.md), [github-workflow.md](github-workflow.md), [conventions.md](conventions.md).

## How the work fits together

| Stage | Dates | Tasks (→ = must finish first) |
|---|---|---|
| 1. Design | Dec 13–16 | A1 → A2 → B0 |
| 2. Foundation | Dec 16–17 | A2 → A3; C1 (with stubs) |
| 3. Core logic | Dec 18–21 | A3 → A4 part 1, B1, B2; B1 → B3, A4 part 2; C2 (B1) |
| 4. Features | Dec 21–23 | B1 + A4 → B4 → A5 → C4; B1 → C3 |
| 5. Quality & delivery | Dec 24–28 | B4 → A6; C2–C4 → C5; everything → S1 → S2 |

**Critical path:** `A1 → A2 → A3 → B1 → B4 → C4 → C5 → S1`. **A3 on Dec 17 is the most important date.** If it is going to slip, say so on Dec 16.

**Working in parallel before the DB is ready:**
- B writes the interface contract (B0) from A's schema draft, then procedures against A's **Draft PR** branch.
- C builds pages against B0 using **stub functions** that return fake rows in the contract's shape, then swaps in real calls (see member-c guide).

## Who reviews whom (hand-off)

The reviewer is usually the person who **depends on** the work, because they'll notice what's missing.

| Work | Reviewer | Why them |
|---|---|---|
| A1, A2, A3 (design, schema) | **B** | B builds every procedure on it |
| A4 (seed data) | **C** | C demos with it |
| A5 (red flags), A6 (performance) | **B** | B owns the views/queries they use and tune |
| B0 (interface contract) | **A + C** | A: schema fits; C: covers every page |
| B1, B2 (procedures, triggers) | **A** | A owns the business rules and schema |
| B3 (security), B4 (views/analytics) | **C** | C's app connects with these users and renders these views |
| C1 (skeleton/auth), C5 (tests) | **A** | Independent eye on security and test coverage |
| C2, C3, C4 (pages, donation flow) | **B** | C calls B's procedures/views |
| T0, A7, S1, DECISION.md changes | **all three** | Shared deliverables |

If a reviewer can't review within 24 h, the third member may review instead.

## Timeline

| Date (2026) | Milestone | Due |
|---|---|---|
| **Sun Dec 13** | **Topic registration, public repo, README** | T0 (all) |
| Mon Dec 14 | Requirements & ERD | A1 |
| Tue Dec 15 | Logical schema & data dictionary | A2 |
| Wed Dec 16 | Interface contract; **Draft PR of DDL** for others to build on | B0, (A3 draft) |
| **Thu Dec 17** | **Core DDL merged** (critical path), web skeleton | A3, C1 |
| **Fri Dec 18** | **Peer review of other teams' proposals** | everyone reviews ≥ 1 team |
| Sat Dec 19 | Sample entities + bulk generator | A4 part 1 |
| Sun Dec 20 | Core logic | B1, B2 |
| Mon Dec 21 | Security; CRUD pages; money scenarios seeded | B3, C2, A4 part 2 |
| Tue Dec 22 | Views & analytics; donation flow | B4, C3 |
| Wed Dec 23 | Red flags; public pages & dashboards | A5, C4 |
| Thu Dec 24 | Performance evidence; design document draft | A6, A7 draft |
| **Fri Dec 25** | **Design document submitted** (ERD, DDL, task division) | A7 |
| Sat Dec 26 (noon) | **Feature freeze**; E2E tests; bug fixing only after this | C5 |
| **Sun Dec 27** | **Final submission:** report PDF, slides PDF, GitHub; full rehearsal | S1 |
| **Mon Dec 28** | **Presentation (10–15 min) + Q&A** | S2 |

## All tasks

| ID | Task | Owner | Depends on | Blocks | Reviewer | Due |
|---|---|---|---|---|---|---|
| T0 | Repo, README, board, topic registration | All (A: README; C: board/issues) | idea.md | everything | all | Dec 13 |
| A1 | Requirements & conceptual ERD | A | T0 | A2 | B | Dec 14 |
| A2 | Logical schema (3NF) & data dictionary | A | A1 | A3, B0 | B | Dec 15 |
| B0 | Interface contract (procedures, views, webhook payload, errors) | B | A2 | B1, B4, C2, C3, C4 | A + C | Dec 16 |
| A3 | DDL, reference data, `build.sql`, constraint tests | A | A2 | A4, A6, B1–B4, C2–C4 | B | Dec 17 |
| C1 | Flask skeleton, DB pools, auth, RBAC | C | T0 (stubs until A3) | C2–C5 | A | Dec 17 |
| A4 | Sample data (part 1: entities; part 2: money via procedures) + bulk generator | A | A3; B1 for part 2 | A5, A6, B4, C4, C5 | C | Dec 19 / Dec 21 |
| B1 | Core stored procedures (incl. bank-event ingestion) | B | A3, B0 | A4 part 2, A5, B3, B4, C2, C3 | A | Dec 20 |
| B2 | Triggers (append-only, refund cap, validation, audit) | B | A3 | A5, C5 | A | Dec 20 |
| B3 | Security: roles, users, grants, encryption, passwords | B | A3, B1 | C5 | C | Dec 21 |
| C2 | Entity management pages | C | C1, B0, B1 | C5 | B | Dec 21 |
| B4 | Views, summary table + event, analytics, donation trace | B | A3, B1, A4 | A5, A6, C4 | C | Dec 22 |
| C3 | Donation flow: VietQR, mock bank, webhook, outflow explanations | C | C1, B0, B1 | C5 | B | Dec 22 |
| A5 | Red-flag detection + resolve procedure + event | A | A4, B1, B2, B4 | C4 | B | Dec 23 |
| C4 | Public pages, flex checker, trace, dashboards, auditor pages | C | B4, A5, A4 | C5 | B | Dec 23 |
| A6 | Indexing, partitioning, before/after evidence | A | A3, A4, B4 | S1 | B | Dec 24 |
| A7 | Design document (ERD, DDL, task division) | A | A1–A3 | — | all | Dec 25 |
| C5 | E2E tests, demo script, backup recording | C | C2–C4, B2, B3 | S2 | A | Dec 26 |
| S1 | Final report PDF + slides PDF | All (A coordinates) | everything | S2 | all | Dec 27 |
| S2 | Rehearsal + presentation | All (C drives demo) | S1, C5 | — | — | Dec 28 |

**Workload check:** A has 7 tasks, but the early ones are documents and A is free from Dec 19; B has 5 dense SQL tasks; C has 5 large web tasks. Rebalance in the stand-up if someone falls behind (e.g. A can take some of B4's analytics queries).

## Team rhythm

- **Daily 10-minute check-in** (chat is fine): what I finished, what I'm doing next, **what is blocking me**.
- Move your issue on the board when its status changes.
- Blocked for more than half a day? @-mention the person you're waiting for on the issue.

## Shared tasks

- **T0 (Dec 13):** fill in names in README and this file; confirm or change the *Proposed* decisions in DECISION.md (tech stack D-024 especially); register the topic.
- **Peer review (Dec 18):** each member reviews at least one other team's proposal. Collect the feedback **we** receive into one issue and decide in DECISION.md what we change.
- **S1 report:** each member writes the sections for their own tasks (A: requirements, design, performance; B: DB objects, security, analytics; C: web, testing). A merges them and exports PDFs.
- **S2 presentation:** A ≈ 4 min (problem, design, performance), B ≈ 4 min (logic, security), C ≈ 5 min (live demo). Rehearse once on Dec 27 with a timer.
