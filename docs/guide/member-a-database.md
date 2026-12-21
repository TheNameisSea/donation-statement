# Member A (Do Chi Hai): Database Architect

**You own:** requirements, ERD, normalization, DDL and the build script, sample and bulk data, red-flag detection, performance tuning, and the design document. You also coordinate the final report.
**Rubric areas you drive:** 1. Conceptual & Physical Design (4 pts), 3. Performance Tuning (3 pts).
**Main reviewer of your work:** Member B, who builds procedures on your schema. C reviews your seed data because they demo with it.

**Read first:** [`../idea.md`](../idea.md), [`../../DECISION.md`](../../DECISION.md), [github-workflow.md](github-workflow.md), [conventions.md](conventions.md).

## Your tasks at a glance

| ID | Task | Due | Depends on | Blocks | Reviewer |
|---|---|---|---|---|---|
| T0 | README & topic registration (lead) | Sun Dec 13 | — | everything | all |
| A1 | Requirements & conceptual ERD | Mon Dec 14 | T0 | A2 | B |
| A2 | Logical schema (3NF) & data dictionary | Tue Dec 15 | A1 | A3, B0 | B |
| A3 | DDL & build script ⚠ critical path | Thu Dec 17 | A2 | almost everything | B |
| A4 | Sample data & bulk data generator | Sat Dec 19 (part 1) / Mon Dec 21 (part 2) | A3, B1 for part 2 | A5, A6, B4, C4, C5 | C |
| A5 | Red-flag detection | Wed Dec 23 | A4, B1, B2, (B4 balance view) | C4 | B |
| A6 | Performance tuning & partitioning | Thu Dec 24 | A3, A4, B4 | S1 | B |
| A7 | Design document | Fri Dec 25 | A1–A3, guide README | — | all |
| S1/S2 | Report, slides, presentation | Dec 27 / 28 | everything | — | all |

---

## T0 — README & topic registration · Sun Dec 13

**Why:** The README is milestone 1 and the first thing the peer reviewers and lecturer see.

**Steps**
1. A draft `README.md` is already in the repo. Replace the `_Name A/B/C_` placeholders with real names.
2. Bring any change the team made to Proposed decisions (especially the tech stack, D-024) into the README.
3. Read it once as a stranger: can someone understand the problem and the solution in 2 minutes?
4. Open a PR `[T0] Finalize README`; all three approve. Then register the topic on Canvas.

**Done when:** README has every section the milestone asks for (title, description, requirements, entities, tech stack, members and roles, timeline), and the topic is registered.

---

## A1 — Requirements & conceptual ERD · Mon Dec 14

**Why:** Every later task builds on this. The rubric grades "requirements analysis" and "ER modeling" explicitly, and in Q&A you'll need to justify every entity from a requirement.

**Steps**
1. **Actors and use cases.** For each role in idea.md §7 (public, donor, authorized person, org manager, auditor, admin), write short user stories:
   > *As a donor, I can look up a ref code to see whether a donation was confirmed and for how much.*
   > *As an authorized person, I must explain every outgoing payment from my campaign account.*
2. **Non-functional requirements, made measurable.** Write "the public statement of a campaign with 100,000 entries loads in < 1 s", not "the system is fast". The same goes for integrity ("no MySQL user can UPDATE a bank transaction's amount"), privacy ("national ID unreadable without the key") and reproducibility ("one script rebuilds the DB").
3. **Business rules list.** Number them (`BR-01`…). Examples:
   - BR-01 A campaign has exactly one monitored bank account.
   - BR-02 Every amount is > 0.
   - BR-03 `collect_start ≤ collect_end ≤ disburse_deadline`.
   - BR-04 Total refunds for a donation ≤ the donation amount.
   - BR-05 Bank transaction facts are never updated or deleted.

   For each rule, note **where it will be enforced**: `CHECK`, `FK`, `UNIQUE`, trigger (B2), or procedure (B1). This table becomes a strong slide ("every rule is enforced in the database, here's where").
4. **Draw the ERD** in Crow's-foot notation. Recommended tool: **dbdiagram.io**, because its text source can be committed and diffed. MySQL Workbench EER is fine too. Include:
   - every entity from idea.md §5, plus anything the rules reveal (e.g. a `bank` lookup table, see A2);
   - PK for every entity; relationships labelled with a verb ("owns", "funds");
   - cardinality **and** optionality (does a campaign *have to* have a project? No: 0..N);
   - the **specialization** `party → person / organization` (disjoint and total: every party is exactly one of them, D-010);
   - M:N resolved through junction tables (person ↔ organization via `org_member`).
5. **Walk the ERD with scenarios.** Trace each one: donation → `payment_intent` → `bank_transaction`; outflow → allocations → projects + evidence; refund; inter-campaign transfer; period extension; KYC → campaign creation; retention flag. If any step has nowhere to be stored, the ERD is missing something.

**Watch out** (resolved in the A1 design; see [erd.md §3](../design/erd.md))
- Don't keep a separate ledger table that copies amounts from the bank data: one `bank_transaction` holds facts + classification (D-031).
- Transfer pairs are a **self-relationship** on `bank_transaction` (`paired_txn_id`). Draw it.
- Refunds are identified by an **allocation** with purpose `REFUND`, not by the transaction type (D-032).

**Deliverables:** `docs/design/requirements.md` (stories, NFRs, business rules with enforcement point), `docs/design/erd.md` (diagram + reasoning + scenarios), `docs/design/erd.dbml` (source) and `docs/design/erd.png` (exported from dbdiagram.io).

**Done when**
- [ ] Every entity traces back to at least one requirement or business rule
- [ ] All scenarios above can be walked through the ERD
- [ ] Every business rule has an enforcement point

**Hand-off:** PR `[A1] Requirements and ERD` → **B** reviews (B checks that every procedure they'll write has the data it needs). Tell B as soon as it's up, because B0 starts from your draft.

---

## A2 — Logical schema (3NF) & data dictionary · Tue Dec 15

**Why:** This is what the "normalization" and "data integrity constraints" marks are for, and B's interface contract (B0) and your DDL (A3) are written straight from it.

**Steps**
1. **Map the ERD to tables:**
   | ERD element | Becomes |
   |---|---|
   | Entity | Table |
   | 1:N | FK on the N side |
   | 1:1 | FK + `UNIQUE` on one side (e.g. `monitored_bank_account.campaign_id UNIQUE`) |
   | M:N | Junction table with a composite PK |
   | Specialization | Subtype tables sharing the supertype's PK (`person.party_id` is both PK and FK) |
2. **Write the data dictionary.** One section per table:
   | Column | Type | Null | Default | Key | Constraint | Meaning |
   |---|---|---|---|---|---|---|
   | `txn_id` | BIGINT UNSIGNED | NO | auto | PK | | |
   | `intent_id` | BIGINT UNSIGNED | YES | | FK → payment_intent, UNIQUE | NOT NULL iff `txn_type = 'DONATION'` | The donation request this payment matched |
   | `amount` | DECIMAL(15,0) | NO | | | `CHECK (amount > 0)` | VND as reported by the bank |

   For every FK, also choose `ON DELETE` behaviour. For money and history tables it is **always `RESTRICT`**: nothing financial is ever cascade-deleted.
3. **Normalization argument** (`normalization.md`). For each table, list its functional dependencies and check:
   - **1NF:** atomic values, no lists. If a spending entry can have several evidence files, that's a child table, not a comma-separated column.
   - **2NF:** no attribute depends on only part of a composite key (check junction tables like `org_member`).
   - **3NF:** no transitive dependency. Example: `bank_bin → bank_name`, so bank names live in the `bank` lookup table, not repeated in every account or transaction. Another: `bank_transaction` doesn't store `campaign_id`, because `account_id → campaign_id` already (1:1).
4. **Derived data is not stored.** Balance, total received, current budget (= latest `budget_revision`) and retention % are computed. If you decide a cached column is worth it for performance, document it as a **deliberate denormalization** and say which trigger keeps it correct.
5. **Start from the A1 design** ([`erd.dbml`](../design/erd.dbml), [`erd.md`](../design/erd.md)), which already applies D-026 to D-038. Things to carry into the dictionary precisely:
   - D-027/D-033: `user_account.role` holds only `USER / AUDITOR / ADMIN`; "authorized" is derived from the latest decided `kyc_request`, "org manager" from `org_member`.
   - D-031/D-032: `bank_transaction` (facts + classification), `outflow_allocation` (purpose, project or `refunded_txn_id`), `evidence`.
   - D-029: `national_id_hash` (keyed SHA-256) with `UNIQUE`, because encrypted values can't be compared.
   - The two generated columns (`kyc_request.pending_person_id`, `flag.open_key`) and the composite subtype FKs; see erd.md §3.1 and §3.7.
6. **Plan partitioning** (D-012). Mark which tables will be partitioned and check that none of them have or receive FKs.

**Deliverables:** `docs/design/data-dictionary.md`, `docs/design/normalization.md`, updated ERD if anything changed.

**Done when**
- [ ] Every table and column is documented with type, nullability, keys and constraints
- [ ] Each table has its FDs listed and a 1NF/2NF/3NF argument
- [ ] Derived values and any denormalization are explicitly listed

**Hand-off:** PR `[A2] Logical schema` → **B** reviews. B starts the interface contract (B0) from it right away. C should skim it too, since C builds forms for these tables.

---

## A3 — DDL & build script · Thu Dec 17 · ⚠ critical path

**Why:** Everyone is blocked until the schema is in `main`. This is the single most important date in the plan, so if it's going to slip, say so on Dec 16, not Dec 18.

**Steps**
1. **Create `db/build.sql`.** You own this file; others add their `SOURCE` lines in their own PRs, in the marked sections:
   ```sql
   -- db/build.sql : run from repo root (see conventions.md §1)
   DROP DATABASE IF EXISTS donation_statement;
   CREATE DATABASE donation_statement
     CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
   USE donation_statement;
   SET time_zone = '+07:00';

   -- [A] schema
   SOURCE db/schema/01_tables.sql;
   SOURCE db/schema/02_indexes.sql;
   -- [B] functions, procedures, triggers, views, events
   -- [B] security (roles, users, grants)
   -- [A] seed data
   SOURCE db/seed/01_reference.sql;
   ```
   `utf8mb4_0900_ai_ci` is accent-insensitive, so searching "nguyen" finds "Nguyễn". That's useful for Vietnamese names.
2. **Write `01_tables.sql`** with parents before children (party → person/organization → campaign → …) and **named** constraints. Example:
   ```sql
   CREATE TABLE bank_transaction (
     txn_id                   BIGINT UNSIGNED AUTO_INCREMENT,
     account_id               BIGINT UNSIGNED NOT NULL,
     bank_txn_id              VARCHAR(64)     NOT NULL,
     direction                ENUM('IN','OUT') NOT NULL,
     amount                   DECIMAL(15,0)   NOT NULL,
     content                  VARCHAR(500)    NULL,
     counterparty_bank_bin    CHAR(6)         NULL,
     counterparty_account_enc VARBINARY(80)   NULL,
     counterparty_name        VARCHAR(150)    NULL,
     counterparty_account_id  BIGINT UNSIGNED NULL,
     occurred_at              DATETIME        NOT NULL,
     received_at              DATETIME        NOT NULL DEFAULT CURRENT_TIMESTAMP,
     txn_type                 ENUM('DONATION','ANONYMOUS_IN','TRANSFER_IN','OUTFLOW','TRANSFER_OUT') NOT NULL,
     intent_id                BIGINT UNSIGNED NULL,
     paired_txn_id            BIGINT UNSIGNED NULL,
     CONSTRAINT pk_bank_transaction PRIMARY KEY (txn_id),
     CONSTRAINT uq_bank_transaction_idempotent UNIQUE (account_id, bank_txn_id),
     CONSTRAINT uq_bank_transaction_intent UNIQUE (intent_id),
     CONSTRAINT uq_bank_transaction_pair   UNIQUE (paired_txn_id),
     CONSTRAINT fk_bank_transaction_account      FOREIGN KEY (account_id) REFERENCES monitored_bank_account(account_id) ON DELETE RESTRICT,
     CONSTRAINT fk_bank_transaction_counterparty FOREIGN KEY (counterparty_account_id) REFERENCES monitored_bank_account(account_id),
     CONSTRAINT fk_bank_transaction_cp_bank      FOREIGN KEY (counterparty_bank_bin) REFERENCES bank(bank_bin),
     CONSTRAINT fk_bank_transaction_intent       FOREIGN KEY (intent_id) REFERENCES payment_intent(intent_id),
     CONSTRAINT fk_bank_transaction_pair         FOREIGN KEY (paired_txn_id) REFERENCES bank_transaction(txn_id),
     CONSTRAINT chk_bank_transaction_amount   CHECK (amount > 0),
     CONSTRAINT chk_bank_transaction_type_dir CHECK (
       (direction = 'IN'  AND txn_type IN ('DONATION','ANONYMOUS_IN','TRANSFER_IN')) OR
       (direction = 'OUT' AND txn_type IN ('OUTFLOW','TRANSFER_OUT'))),                          -- BR-25
     CONSTRAINT chk_bank_transaction_donation CHECK ((txn_type = 'DONATION') = (intent_id IS NOT NULL)),   -- BR-26
     CONSTRAINT chk_bank_transaction_transfer CHECK (
       (txn_type IN ('TRANSFER_IN','TRANSFER_OUT')) = (counterparty_account_id IS NOT NULL)),         -- BR-27
     CONSTRAINT chk_bank_transaction_not_self CHECK (counterparty_account_id IS NULL OR counterparty_account_id <> account_id),
     CONSTRAINT chk_bank_transaction_pair_type CHECK (paired_txn_id IS NULL OR txn_type IN ('TRANSFER_IN','TRANSFER_OUT'))
   ) ENGINE = InnoDB;
   ```
   Note: MySQL forbids a `CHECK` on a column that is used in an FK with a referential action such as `ON UPDATE CASCADE`. We use plain `RESTRICT`/default actions everywhere, so these CHECKs are allowed. Verify on your server.
3. **Know what `CHECK` can't do in MySQL.** It can't use subqueries, other tables, or non-deterministic functions like `NOW()`. Rules like "refund ≤ donation" or "allocations attach only to an OUTFLOW" go to **B's triggers**. Note them in the business-rule table as "trigger".
4. **Indexes (`02_indexes.sql`): only the obvious ones for now.** InnoDB already indexes PKs, UNIQUEs and FK columns. Add indexes for lookups the app will obviously do (e.g. `payment_intent.ref_code` is already UNIQUE). Real tuning is A6; don't over-index now.
5. **Reference data (`db/seed/01_reference.sql`):** the `bank` list (5–10 common Vietnamese banks with BIN codes) and `system_config` defaults (thresholds from idea.md §6.2).
6. **`.env.example`:** `DB_HOST`, `DB_PORT`, `DB_NAME=donation_statement`, plus user and password placeholders for each web DB user (D-026), `AES_KEY`, `WEBHOOK_SECRET`.
7. **Constraint tests** (`tests/sql/test_constraints.sql`, pattern in conventions.md §4): for each constraint, one statement that **must fail** (negative amount, duplicate `bank_txn_id`, orphan FK, bad date order, second bank account for a campaign…).
8. **Unblock others early.** Push your branch and open a **Draft PR** by **Dec 16**, so B can write procedures against it and C can see the columns.

**Done when**
- [ ] `db/build.sql` runs on an empty MySQL 8.0.16+ server with no errors, twice in a row
- [ ] All constraints from the data dictionary exist, with names
- [ ] Constraint tests all print `PASS`
- [ ] Schema matches the data dictionary; if you changed anything, the dictionary is updated too

**Hand-off:** PR `[A3] Core DDL and build script` → **B** reviews (fast-track it; B is waiting). When it's merged, post in the team chat: "A3 merged, rebase your branches."

---

## A4 — Sample data & bulk generator · part 1 Sat Dec 19, part 2 Mon Dec 21

**Why:** Three different consumers need data: C needs a believable demo, B and A need data that triggers every rule and flag, and A6 needs volume to measure performance.

**Part 1 (Dec 19), plain INSERTs:** `db/seed/02_sample_entities.sql`
- About 3 organizations, 5 authorized persons (KYC approved), 2 pending KYC, about 15 donors, 1 auditor and 1 admin, with realistic Vietnamese names.
- About 10 campaigns with monitored bank accounts, 2–4 projects each, budget revisions and period extensions.
- Sensitive fields encrypted the same way B does it (agree the key and the format with B; see D-029).
- Write demo logins and passwords in `db/seed/README.md`. This is demo data only; say so clearly.

**Part 2 (Dec 21, after B1 is merged), money through the real path:** `db/seed/03_sample_money.sql`
- Create money **only** by calling `sp_create_payment_intent` and `sp_ingest_bank_event`, exactly as the mock bank will. That way, sample data proves the procedures work and can never violate business rules.
- Design one campaign per scenario so every rule and flag is visible in the demo:
  | Campaign | Scenario | Expected result |
  |---|---|---|
  | "Lũ miền Trung 2026" (org) | Healthy: donations, explained spending, budget respected | No flags |
  | KOL campaign 1 | Holds 90% of money 30 days after deadline | `HIGH_RETENTION` |
  | KOL campaign 2 | Deadline extended 4 times | `REPEATED_EXTENSION` |
  | KOL campaign 3 | Outflows never explained | `UNEXPLAINED_OUTFLOW` |
  | Org fund 2 | Transfer to another campaign that never arrives | `TRANSFER_MISMATCH` |
  | Org fund 3 | Budget increased after overspending | `BUDGET_PATCHED` |
  | KOL campaign 4 | 40% spent as operating cost | `HIGH_OVERHEAD` |
  | KOL with 3 campaigns | Money moved between the owner's own campaigns (8 → 9 → 10) by transfers, so each past-deadline campaign looks spent, but 85% of what the owner received from donors is still held | `OWNER_HIGH_RETENTION` on the owner (A5: transfers between campaigns of the **same owner** don't count as disbursed) |
  | Closed campaign | A donation arrives after it was closed | `MONEY_AFTER_CLOSE` |
  | Healthy campaign | One 50M outflow split over two projects, with invoice + photo | Fully explained |
  | Two org funds | Completed transfer A → B, both halves paired | No flag; appears on both statements |
  | Any | Donation paid with wrong amount / missing ref code | Recorded at bank amount / `ANONYMOUS_IN` |
  | Any | One partial refund (of a donation) and one refund of an anonymous transfer | `REFUND` allocations linked to the incoming transactions |
  | Any | A person with a rejected then approved KYC request; one with a pending request | Correct authorized status |

**Bulk data (Dec 19; for A6, not part of the default build):** `db/seed/generate_bulk.py` + `db/seed/bulk_load.sql`
- Generate ≥ 1,000,000 bank transactions (with allocations for outflows) over ≥ 3 years, with a realistic skew (a few big campaigns get most donations; donation peaks after disasters).
- Use a **fixed random seed**, so anyone who re-runs it gets identical data (reproducibility).
- Write CSVs into `db/seed/generated/` (git-ignored) and load them with `LOAD DATA LOCAL INFILE`. It's about 100× faster than procedure calls. Document that bulk data bypasses procedures on purpose and is consistent by construction.
- Keep it **out of `build.sql`**, because the default build must be quick. Run it separately for performance testing.

**Done when**
- [ ] `build.sql` loads the sample data with no errors
- [ ] Every scenario row above exists and can be found in the UI or queries
- [ ] Bulk script produces the same row counts on two runs
- [ ] `db/seed/README.md` lists demo accounts and how to run the bulk load

**Hand-off:** Part 1 PR → **C** reviews (C checks whether it's good enough to demo). Part 2 PR → **C** reviews; also tell **B**, since their tests can use it.

---

## A5 — Red-flag detection · Wed Dec 23

**Why:** Flags are what turns the ledger into *accountability*. They directly answer the "they hold the money and don't spend it" problem, and they're the most memorable part of the demo.

**Steps**
1. **Specify each flag first** in `docs/design/red-flags.md`: name, plain-English rule, exact formula, the `system_config` keys it uses, severity, and which seed campaign demonstrates it. Base it on idea.md §6.2 and DECISION D-013, D-014, D-016, D-017, D-019.
   - Received = sum of `IN` transactions (`DONATION + ANONYMOUS_IN + TRANSFER_IN`)
   - Refunded = sum of `REFUND` allocations
   - Disbursed = sum of `OUT` transactions (`OUTFLOW + TRANSFER_OUT`) − refunded
   - Held = received − all `OUT` transactions (money that is still in the account)
2. **Write each rule as a plain SELECT** and test it against the sample data before wrapping it in anything.
3. **`sp_detect_flags()`** runs every rule as `INSERT … SELECT … WHERE NOT EXISTS (open flag of the same type for the same campaign)`. The `NOT EXISTS` is what prevents duplicate flags on every run. Example for retention:
   ```sql
   INSERT INTO flag (campaign_id, flag_type, severity, details)
   SELECT b.campaign_id, 'HIGH_RETENTION', 'HIGH',
          CONCAT('Holding ', ROUND(100 * b.held / b.received), '% of funds ',
                 DATEDIFF(CURDATE(), c.disburse_deadline), ' days after deadline')
   FROM v_campaign_balance b
   JOIN campaign c ON c.campaign_id = b.campaign_id
   WHERE b.received > 0
     AND b.held / b.received > fn_config_decimal('retention_max_ratio')
     AND CURDATE() > c.disburse_deadline + INTERVAL fn_config_int('retention_grace_days') DAY
     AND NOT EXISTS (SELECT 1 FROM flag f
                     WHERE f.campaign_id = b.campaign_id
                       AND f.flag_type = 'HIGH_RETENTION' AND f.status = 'OPEN');
   ```
   (`v_campaign_balance` comes from B4. If it isn't merged yet, use an inline subquery and switch later.)
   The `UNIQUE` on the generated `flag.open_key` column (BR-37) is the safety net: even if two runs overlap, a second open flag for the same target and type is rejected.
   Also add the **owner-level** check `OWNER_HIGH_RETENTION` across all of an owner's campaigns (D-013, D-036): these flags set `party_id` instead of `campaign_id`, so moving money between your own campaigns doesn't hide it. And `MONEY_AFTER_CLOSE` (D-038).
4. **`sp_resolve_flag(p_actor_user_id, p_flag_id, p_status, p_note)`**: auditor only. Sets `RESOLVED` or `DISMISSED` with a note; B's audit trigger logs it.
5. **Schedule it:** `db/events/ev_detect_flags.sql` creates an event that calls `sp_detect_flags()` every hour (every minute during the demo is fine). It needs `event_scheduler = ON` (conventions.md §1).
6. **Tests** (`tests/sql/test_flags.sql`): after the build, each scenario campaign has exactly its expected flag, the healthy campaign has none, and running `sp_detect_flags()` twice creates no duplicates.

**Done when**
- [ ] Every flag in idea.md §6.2 is implemented and documented
- [ ] Tests pass on the sample data; there are no duplicate flags
- [ ] Thresholds come from `system_config`, with no magic numbers in the SQL

**Hand-off:** PR `[A5] Red-flag detection` → **B** reviews. Tell **C**: the flag table and resolve procedure are ready for the auditor page (C4).

---

## A6 — Performance tuning & partitioning · Thu Dec 24

**Why:** This is worth 3 points, and "supported by meaningful analysis and evidence" means **before/after numbers with an explanation**, not just "we added indexes".

**Steps**
1. **Load the bulk data** (A4) into a fresh build.
2. **Pick at least 5 representative heavy queries**, mostly B4's real report queries:
   - public statement of one big campaign, sorted by time, paginated
   - monthly in/out totals for a year (GROUP BY)
   - running balance per campaign (window function)
   - retention per owner (the flag query)
   - flex-checker lookup by donor name / ref code
   - donation trace (recursive CTE)
3. **Baseline.** Keep only PK/UNIQUE/FK indexes. For each query, record:
   - `EXPLAIN FORMAT=TREE` and `EXPLAIN ANALYZE` output, saved to `db/perf/before/`
   - the median time of 5 runs (MySQL 8 has no query cache, so repeated runs are fair; discard the first, cold run)
4. **Learn to read EXPLAIN**, because you'll be asked about it in Q&A:
   - `type: ALL` = full table scan (bad on 1M rows); `ref` / `range` / `eq_ref` = index used (good)
   - `rows` = estimated rows examined; compare it to the rows returned
   - `Extra: Using filesort` / `Using temporary` = extra sort or temp-table work; `Using index` = covering index (best)
5. **Optimize one change at a time** and re-measure after each:
   - **composite index** in WHERE-then-ORDER-BY order, e.g. `(campaign_id, created_at)` for the statement
   - **covering index**, so the query never touches the table rows
   - **query rewrite**: correlated subquery → JOIN or window function
   - **summary table** (B4's event-refreshed report table) vs. live aggregation
   - **partitioning** (D-012): `audit_log` (and/or the reporting table) `PARTITION BY RANGE (YEAR(changed_at))`. The partition column must be in the PK: `PRIMARY KEY (log_id, changed_at)`. Show **partition pruning**: `EXPLAIN` on a one-year query lists only one partition in the `partitions` column.
6. **Measure the cost too.** Time inserting 10,000 rows before and after your new indexes. Indexes speed up reads but slow down writes; showing you know this earns marks.
7. **Write `docs/design/performance.md`:**
   | Query | Before (ms / rows examined / access type) | Change | After | Why it helped |
   |---|---|---|---|---|

   Add a short paragraph per optimization explaining *why* it worked.
8. If the partitioning choice changes, update D-012 through a decision PR.

**Done when**
- [ ] ≥ 5 queries with before/after EXPLAIN and timings saved in `db/perf/`
- [ ] Partition pruning demonstrated
- [ ] Write-cost trade-off measured
- [ ] Final indexes are in `02_indexes.sql` and partitions in `03_partitions.sql`, and the normal build still passes

**Hand-off:** PR `[A6] Performance tuning` → **B** reviews. Give the before/after table to whoever makes the slides.

---

## A7 — Design document · Fri Dec 25 (course deadline)

**Why:** This is a graded submission. The course asks for **ERD, DDL and task division**; we add enough around them that it reads as a real design.

**Structure** (`docs/design/design-document.md` → export to PDF with Pandoc, VS Code "Markdown PDF", or by pasting into Word):
1. Introduction: problem and solution (from README / idea.md)
2. Requirements: functional, non-functional, business rules with enforcement points (A1)
3. ERD: image, plus an explanation of the key modelling choices (specialization, 1:1 campaign–account, self-relationships)
4. Logical schema: table list and data-dictionary summary (link the full dictionary)
5. Normalization: summary of the 3NF argument and the documented denormalizations
6. Physical design: DDL (as an appendix, or a link to `db/schema/`), indexing and partitioning plan
7. Key decisions: short list linking to DECISION.md
8. Task division: the table from `docs/guide/README.md`

**Steps:** have a draft by Dec 24 evening and ask B and C to proofread their parts (B: DB objects and security plan; C: the web plan). Submit on Canvas on Dec 25.

**Hand-off:** PR `[A7] Design document` → **all** approve before you submit.

---

## S1 / S2 — Final report, slides, presentation · Dec 27 / Dec 28

- **You coordinate S1.** Create the report and slides skeleton by **Dec 25**, assign sections (A: requirements, design, performance; B: DB objects, security; C: web, testing), merge them, make the formatting consistent, and export the PDFs.
- **Your presentation part (≈ 4 min):** the problem, the design (ERD plus the "every rule is enforced in the DB" table), then performance before/after.
- **Q&A prep:** be ready to justify 3NF choices, the partitioning/FK constraint (D-012), and why derived values aren't stored.

---

### What others are waiting on from you

| Who | Needs | By |
|---|---|---|
| B | ERD draft, to start the interface contract | Dec 14 |
| B, C | Draft DDL branch (Draft PR) | Dec 16 |
| B, C | **A3 merged** | **Dec 17** |
| C | Sample entities to demo with | Dec 19 |
| B, C | Sample money scenarios | Dec 21 |
| C | Flags + resolve procedure for the auditor page | Dec 23 |
| everyone | A message **immediately** if any of the above will slip | — |
