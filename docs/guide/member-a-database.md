# Member A — Database Architect

**You own:** requirements, ERD, normalization, DDL, sample data, indexing/partitioning, performance evidence, the design document.
**Rubric areas you drive:** 1. Conceptual & Physical Design (4 pts), 3. Performance Tuning (3 pts).
**Your main reviewer:** Member B (they build on your schema). C reviews your seed data.

Read first: [`../idea.md`](../idea.md), [`../../DECISION.md`](../../DECISION.md), [github-workflow.md](github-workflow.md).

---

## T0 — README & topic registration (shared) · due Sun Dec 13
- **You lead:** writing `README.md` (C sets up the GitHub repo).
- **Requirements:** README contains project title, description, functional & non-functional requirements, planned core entities, tech stack, team members & roles, timeline (course milestone 1).
- **Hand to:** all members approve the PR.

## A1 — Requirements & conceptual ERD · due Tue Dec 15
- **Depends on:** T0
- **Blocks:** A2, B0
- **Hand to (reviewer):** **B**
- **Deliverables:** `docs/design/requirements.md`, `docs/design/erd.png` (+ source file: draw.io / dbdiagram / MySQL Workbench `.mwb`)
- **Requirements:**
  - Functional requirements per role (public, donor, authorized person, org manager, auditor, admin) and non-functional ones (integrity, privacy, auditability, performance, reproducibility).
  - ERD covering every entity in idea.md §5 with cardinalities and participation.
  - Show the **party → person / organization specialization** (D-010).
  - Every relationship labelled; every entity has a primary key.

## A2 — Logical schema in 3NF + data dictionary · due Tue Dec 15
- **Depends on:** A1
- **Blocks:** A3, B0
- **Hand to:** **B**
- **Deliverables:** `docs/design/data-dictionary.md`, `docs/design/normalization.md`
- **Requirements:**
  - Each table: columns, MySQL type, NULL/NOT NULL, default, PK, FK (with ON DELETE/UPDATE action), UNIQUE, CHECK, and a one-line meaning.
  - Normalization argument: show the functional dependencies and why each table is in 3NF.
  - Document **deliberate denormalizations** (e.g. cached balance, if any) and how they stay consistent.
  - Amounts `DECIMAL(15,0)` + `CHECK (amount > 0)` (D-011). Encrypted columns are `VARBINARY` (B5 will use AES).
  - Plan for D-012: no FKs on partitioned tables.

## A3 — DDL & build script · due Thu Dec 17 · ⚠ CRITICAL PATH
- **Depends on:** A2
- **Blocks:** A4, A5, B1–B5, C2–C4 (everyone)
- **Hand to:** **B**
- **Deliverables:** `db/schema/01_tables.sql`, `db/schema/02_indexes.sql` (basic indexes on FKs/lookups), `db/build.sql`, `.env.example` (DB name, user, password placeholders)
- **Requirements:**
  - `db/build.sql` runs on an empty MySQL 8 server without errors and is re-runnable.
  - All PK/FK/UNIQUE/CHECK constraints from the data dictionary are in place; engine InnoDB, charset `utf8mb4` (Vietnamese text).
  - Includes `UNIQUE (account_id, bank_txn_id)` on `bank_event` (D-005), `UNIQUE (ref_code)` on `payment_intent`, `UNIQUE (campaign_id)` on `monitored_bank_account`.
  - `tests/sql/test_constraints.sql`: statements that **should fail** (negative amount, duplicate bank txn, orphan FK…) and do.
- **Tip:** push a draft branch early (Dec 16) so B and C can start against it.

## A4 — Sample data & bulk generator · due Sat Dec 19
- **Depends on:** A3
- **Blocks:** A5, B3 testing, C4 demo
- **Hand to:** **C** (they will demo with it)
- **Deliverables:** `db/seed/01_sample.sql`, `db/seed/generate_bulk.py` (or SQL procedure), `db/seed/README.md`
- **Requirements:**
  - **Sample set** (realistic, Vietnamese names, small): ~3 organizations, ~5 authorized persons, ~10 campaigns, projects, donations, spending with explanations, 1 refund, 1 inter-campaign transfer, budget revisions, period extensions, and **deliberately suspicious campaigns** that should trigger each red flag in idea.md §6.2.
  - **Bulk set**: ≥ 1,000,000 `bank_event`/`ledger_entry` rows spread over ≥ 3 years, for performance tests.
  - Sample data should be inserted **through B's procedures** once B1 exists (so it respects business rules); before that, plain INSERTs are fine.
  - Sensitive fields inserted encrypted (coordinate with B5).

## A5 — Performance tuning & partitioning · due Thu Dec 24
- **Depends on:** A3, A4, B3 (the real report queries)
- **Blocks:** A6, S1
- **Hand to:** **B**
- **Deliverables:** `db/schema/03_partitions.sql`, extra indexes in `02_indexes.sql`, `db/perf/benchmark.sql`, `docs/design/performance.md`
- **Requirements:**
  - Pick ≥ 5 heavy queries (campaign statement, monthly analytics, retention, donation trace, flex-checker lookup).
  - For each: `EXPLAIN ANALYZE` + timing **before** and **after** your change (index, composite index, covering index, query rewrite, partitioning). Screenshots/outputs saved in `db/perf/`.
  - Partitioning per D-012 (`audit_log` and/or reporting table by `RANGE(YEAR)`), with a query that shows partition pruning in `EXPLAIN`.
  - Explain *why* each optimization helps (not just the numbers). Mention trade-offs (write cost of extra indexes).
  - If you change D-012, update DECISION.md via PR.

## A6 — Design document · due Fri Dec 25
- **Depends on:** A1–A3, guide README (task division)
- **Hand to:** **all** members approve
- **Deliverable:** `docs/design/design-document.pdf` (and its source)
- **Requirements (course):** ERD, DDL, task division. Also include requirements, data dictionary summary, normalization justification, key decisions (link DECISION.md).

## S1 / S2 — Report, slides, presentation (shared)
- You **coordinate** the final report & slides (collect sections, consistent formatting, export PDFs).
- Your sections: requirements, design, normalization, performance.
- You present: problem → design → performance (≈ 4 min).

---

### Things others need from you (keep them unblocked)
| Who | Needs | By |
|---|---|---|
| B | Draft DDL branch | Dec 16 |
| B, C | Merged DDL + build.sql | Dec 17 |
| C | Sample data with flagged campaigns for demo | Dec 19 |
| everyone | Notice **immediately** if A3 slips | — |
