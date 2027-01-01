---
title: "Donation Statement — Design Document"
subtitle: "COMP3030 Database Systems · Final Group Project · Fall 2026"
---

# Donation Statement: Design Document

**COMP3030 Database Systems · Final Group Project · Fall 2026**

| Member | Role | GitHub |
|---|---|---|
| Do Chi Hai | Database Architect | TheNameisSea |
| Pham Duy Phat | DB Logic & Security | phamduyphat |
| Nguyen Vu Nhat Minh | Web & Integration | garan1610 |

**Repository:** <https://github.com/TheNameisSea/donation-statement> · **Version:** {{VERSION}}

> This document is generated from the repository (`python docs/design/build_design_doc.py`). Requirements, business rules,
> the entity catalog, the key/index tables, the decision list, the task table and the DDL are copied from their source
> files, so the document always matches the code. Full details: `docs/design/` (requirements, ERD, data dictionary,
> normalization, concurrency) and `DECISION.md`.

| Required by the brief | Where |
|---|---|
| Functional and non-functional requirements | §2.1, §2.2 (business rules §2.3) |
| ERD (20 tables, all relationships) | §3 |
| Normalization proof up to 3NF | §4.2 (summary), Appendix B (per table) |
| DDL for all tables: keys, types, constraints | §4.1, §5.1, Appendix A.1–A.2 |
| Views, indexes, partitioning strategy | §5.3, Appendix A.3–A.5 |
| Team responsibilities, Gantt chart for Activities 1–5 | §8 |
| Rationale for tables, keys and indexes | §3.2, §4, §5.3, §7 |
| Sample data loading approach | §5.8 |

## 1. Introduction

### 1.1 Problem

In Vietnam, donating to charity often means transferring money to an influencer's personal account or to a newly
created fund, and then trusting them. Three problems keep recurring:

1. **Influencers (KOLs) keep donations.** When questioned, they publish a hand-made "statement" that nobody can verify.
2. **Funds collect but don't spend as promised**, or hold the money for months.
3. **Fake donation flexing:** people claim large donations they never made, or inflate the amount.

### 1.2 Solution

**Donation Statement** turns these claims into checkable data:

- Every campaign registers one **dedicated bank account** that the platform monitors read-only. The platform never holds money.
- Donors pay with a **VietQR** code carrying a unique reference (`DN` + 8 hex characters). The **bank's notification**
  (webhook) confirms the payment, so a donation exists only if the bank says so.
- Every incoming and outgoing bank transaction becomes an **immutable row** of a public statement.
- Owners must **explain each outflow**: split it across projects, operating cost or refunds, and attach evidence.
- The system raises **red flags** automatically: money held long after the deadline, unexplained spending,
  repeated deadline extensions, transfers that never arrive, budgets raised after overspending, high overhead,
  and money arriving after a campaign closed.

Anyone can open a campaign's statement, check whether a claimed donation really happened, and trace where a
campaign's money went.

### 1.3 Architecture

```
 Donor ──VietQR──▶ Bank ──webhook──▶ Flask app ──CALL sp_ingest_bank_event──▶ MySQL 8
                                      │  (one MySQL user per role, D-026)      │ procedures, triggers,
 Public / KOL / auditor / admin ──────┘  parameterized SQL only, no ORM        │ views, events, roles
```

All business rules live in the database (constraints, triggers, stored procedures); the web application only calls
procedures and reads views. The bank is mocked for the course demo, with a payload modelled on SePay/Casso.

### 1.4 Scope

{{SCOPE}}

## 2. Requirements

### 2.1 Functional requirements

{{FR}}

### 2.2 Non-functional requirements

{{NFR}}

### 2.3 Business rules and where each is enforced

Each rule names its enforcement point: a constraint (`CHECK`, `UNIQUE`, FK) where the rule involves one row, a
**trigger** (B2) where it involves other rows and must hold even if a procedure is bypassed, a **procedure** (B1) for
workflow rules, and **grants** (B3) for who may do what.

{{BR}}

### 2.4 Assumptions and out of scope

{{ASSUMPTIONS}}

## 3. Conceptual design (ERD)

![Entity-relationship diagram (20 tables). Lines join an FK column to the key it references; "→user" marks FKs to user_account that record who did something (lines omitted for readability).](erd.png)

### 3.1 Entities

{{ENTITY_CATALOG}}

### 3.2 Key modelling decisions

**Specialization: party → person / organization (disjoint, total; D-010).** A campaign owner is either a person or an
organization. `party` holds what they share; `person` and `organization` share its primary key. A composite FK
`(party_id, party_type) → party(party_id, party_type)` plus a `CHECK` on each subtype's `party_type` makes it
impossible for a party to be both, or to have the wrong subtype row (BR-44).

**Campaign ↔ monitored bank account (1:1, never reused; D-001, D-034).** `UNIQUE (campaign_id)` makes it 1:1 and
`UNIQUE (bank_bin, account_number)` forbids reusing an account for another campaign, so a statement can never mix two
campaigns' money.

**One `bank_transaction` table for facts and interpretation (D-031).** The first draft had a bank event and a ledger
entry, 1:1, both storing amount, direction and time: the same fact twice. The merged table stores the bank facts
(immutable, enforced by trigger) and our classification (`txn_type`, `intent_id`, `paired_txn_id`), which only an
auditor may correct. There is no "reversal" type: a mistake in the facts can't happen (they come from the bank), and
a misinterpretation is corrected in place with an audit trail.

**Self-relationships.** `bank_transaction.paired_txn_id → bank_transaction` links the two halves of an
inter-campaign transfer (1:1, `UNIQUE`). `counterparty_account_id → monitored_bank_account` records that the other
side is another campaign; it is set at ingestion, while the counterparty account number is still plaintext, because
afterwards it is encrypted with a random IV and can no longer be compared.

**Outflow allocation with an exclusive arc (D-032).** One payment can cover several projects, overhead and refunds.
`outflow_allocation` resolves outflow M:N project and outflow M:N refunded donation; each row points to a project
**or** a refunded transaction, never both (`CHECK`, BR-31). Evidence is a separate child table (several documents per
outflow).

**History instead of overwriting (D-014, D-017, D-033).** `campaign_period_history`, `budget_revision`, `kyc_request`
and `audit_log` are append-only; the current value lives in the main row or is derived.

**Partial uniqueness with generated columns.** MySQL has no `UNIQUE ... WHERE`. "At most one pending KYC request per
person" and "at most one open flag per target and type" are `UNIQUE` indexes on STORED generated columns that are
`NULL` except in the restricted state (NULLs never collide).

**Ternary relationships.** None remains. Every place where three entities meet was checked:

| Where three entities meet | Resolved as | Why it is not a true ternary |
|---|---|---|
| Donor · Campaign · Bank transaction | `payment_intent` (donor M:N campaign) + `bank_transaction.intent_id` (1:1) | `txn → account → campaign` and `intent → donor, campaign`: a three-key table would repeat the campaign and could contradict the account's campaign |
| Outflow · Project · Refunded donation | `outflow_allocation` with an exclusive arc | two binary M:N relationships sharing one table; a row never links all three |
| Person · Organization · Role | `org_member`, role as attribute | one role per person per organization: `{org, person} → role` |
| Campaign A · Campaign B · Transaction | `account_id` + `counterparty_account_id`, `paired_txn_id` | each row has one account and one counterparty; the pair links two rows |

## 4. Logical design

### 4.1 Tables, keys and indexes

Every surrogate key is `BIGINT UNSIGNED AUTO_INCREMENT`. Money is `DECIMAL(15,0)` VND, always positive (direction
comes from the row's type, D-011). Times are `DATETIME` in Vietnam time (+07:00). All 37 foreign keys use the default
`RESTRICT`: nothing is ever cascade-deleted. InnoDB automatically indexes every primary key, unique key and foreign
key; the secondary indexes in the last column are added for known access paths (tuning with `EXPLAIN` evidence is
task A6). Column-level detail for every table is in `docs/design/data-dictionary.md`.

{{KEYS}}

### 4.2 Normalization (3NF)

Every table is in 3NF; all are in fact in BCNF (the left side of every non-trivial functional dependency is a
candidate key). The full proof, table by table, is Appendix B; the decisive points:

- **1NF:** no lists in columns. Several evidence files, allocations, members, extensions and budget changes are child
  tables. The only non-scalar values are the `audit_log` JSON snapshots, which are written once and never queried by
  field (accepted, documented exception).
- **2NF:** only `org_member` has a composite key; its non-key attributes (`member_role`, `added_at`) describe the
  membership, i.e. the whole key.
- **3NF, examples of dependencies removed:** `bank_bin → bank name` (bank names live in `bank`, not in every account
  and transaction); `account_id → campaign_id` (so `bank_transaction` stores no `campaign_id`); `intent_id → donor`
  (no donor column on transactions); the merged `bank_transaction` (no fact stored twice).
- **Derived, not stored:** balances and totals, campaign phase, current project budget, actual spend, "fully
  explained", intent matched/expired, authorized person, org manager, retention and overhead percentages. Storing any
  of them would create update anomalies. The single deliberate denormalization is the reporting summary table
  refreshed by the event scheduler (B4), a cache that is never the source of truth.
- **ENUM vs lookup table:** fixed code-driven value sets are `ENUM`; banks are a table because they are data.

## 5. Physical design

### 5.1 Integrity constraints

The DDL (Appendix A) declares 20 tables plus the reporting summary table, 52 named `CHECK` constraints, 38 foreign keys
and the unique keys listed in §4.1. What a `CHECK` cannot do in MySQL (read other rows, call `NOW()`, reference the `AUTO_INCREMENT` column) is
done by triggers: bank facts immutable, history tables append-only, allocations only on outflows and never above the
outflow amount, refunds never above the refunded transaction, project and outflow in the same campaign, campaign
status only moving forward, and an audit row for every change to a mutable table.

Testing: `tests/sql/test_constraints.sql` runs **93** cases inside a rolled-back transaction. Each negative case
expects a **specific MySQL error number** (3819 CHECK, 1062 duplicate, 1452/1451 foreign key, 1265 bad ENUM value), so
a typo cannot pass as a constraint failure; dropping a constraint makes its tests fail (checked).
`tests/sql/test_seed.sql` checks that the sample data obeys the cross-row rules (15 cases).

### 5.2 Database objects

Implemented in the repository (`db/`) and rebuilt by `db/build.sql`. The web app never writes a table directly: every
write is a stored procedure, every read a view or a read procedure (D-026).

| Kind | Count | Objects (owner) | Rules covered |
|---|---|---|---|
| Stored procedures | 49 | accounts (`sp_register_user`, `sp_login`, ...), KYC (`sp_submit_kyc`, `sp_review_kyc`, `sp_revoke_kyc`), organizations, campaigns (`sp_create_campaign` with its account in one transaction, `sp_activate_campaign`, `sp_extend_period`, `sp_close_campaign`, ...), projects (`sp_revise_budget`, ...), money (`sp_create_payment_intent`, `sp_ingest_bank_event`, `sp_allocate_outflow`, `sp_add_evidence`, `sp_correct_transaction`), reports (`sp_report_totals`, `sp_rankings`, `sp_trace_donation`, ...), red flags (`sp_detect_flags`, `sp_resolve_flag`) (B1, B4, A5) | workflow rules BR-05..BR-21, BR-35..BR-39 |
| Functions | 12 | encryption and keyed hash (`fn_encrypt`, `fn_decrypt`, `fn_hash_id`), access checks (`fn_is_authorized`, `fn_can_manage_campaign`, ...), configuration (`fn_config_int`, `fn_config_decimal`) (B1) | D-027, D-029 |
| Triggers | 57 | immutable bank facts, append-only history, allocation/refund caps, evidence only on outflows, forward-only status, audit log on every mutable table (B2) | BR-12, BR-24, BR-29..BR-34, BR-43 |
| Views | 22 | see §5.3 (B4) | BR-30, BR-40 |
| Events | 2 | `ev_refresh_reports` (summary table, every 10 min), `ev_detect_flags` (red flags, hourly) | BR-37, BR-39 |
| Analytics | | daily/monthly/yearly totals (`GROUP BY ... WITH ROLLUP`), running balance (`SUM() OVER`), month-over-month (`LAG`), rankings (`RANK`, `DENSE_RANK`), donation trace (recursive CTE) (B4) | course §5 |

### 5.3 Views, indexes and partitioning

**Views.** Pages read views, so a reader gets exactly the columns that are safe to show; no public view exposes an
encrypted field. The aggregate views sum each child table in its own derived table before joining, so a campaign's
totals are never multiplied by the join. Definitions: Appendix A.5.

| View | Purpose | Read by |
|---|---|---|
| `v_campaign_balance` | per campaign: received, total out, refunded, disbursed, held, extension count, open flags | everyone |
| `v_public_statement` | the public statement: every transaction with donor display name ("Anonymous" if hidden) and how much is explained | everyone |
| `v_outflow_status` | per outgoing payment: allocated, unallocated, evidence count, fully explained or not | everyone |
| `v_flex_lookup` | the flex checker: look up a ref code or donor name to see whether a claimed donation exists | everyone |
| `v_budget_vs_actual` | per project: original and current budget, spent, remaining, % used | everyone |
| `v_campaign_history` | one timeline of period extensions and budget revisions | everyone |
| `v_owner_retention` | retention per owner across campaigns, internal transfers excluded (D-013) | everyone |
| `v_organization_list` | organizations with verification state and member count | everyone |
| `v_flags_open_public` | open flags without internal detail | everyone |
| `v_flags_open` | open flags with full details | auditor, admin, analyst |
| `v_audit_log` | audit log with the actor's name | auditor, admin, analyst |
| `v_campaign_visibility` | campaign status and whether its account is verified (access check of the statement page) | everyone |
| `v_public_allocations`, `v_public_evidence` | how each outgoing payment was explained, and its documents | everyone |
| `v_banks` | bank codes and names for forms | logged-in users, admin |
| `v_pending_intents` | unpaid, unexpired payment intents for the bank simulator | admin |
| `v_admin_users`, `v_admin_kyc`, `v_admin_proposals`, `v_admin_organizations`, `v_admin_accounts`, `v_admin_config` | the lists on the administration pages | admin |

**Indexes.** InnoDB already indexes every primary key, unique key and foreign key (§4.1), which covers most lookups.
Four secondary indexes are added for access paths the application is known to use (Appendix A.3):

| Index | Query it serves | Why this column order |
|---|---|---|
| `idx_bank_transaction_account_occurred (account_id, occurred_at)` | the statement page and running balance of one account, newest first | equality column first, then the sort column, so the rows come out of the index already in time order (no filesort) |
| `idx_kyc_request_person_submitted (person_party_id, submitted_at)` | "latest decided KYC request" of a person, used by every authorization check | reads one person's requests in time order and stops at the first |
| `idx_audit_log_table_row (table_name, row_pk)` | the change history of one row | the audit log has no FK indexes (it is partitioned) |
| `idx_campaign_status (status, collect_end)` | the public campaign list filtered by status | filter on status, then range/sort on the end date |

The performance task (A6, §5.7) measured these with `EXPLAIN ANALYZE` on 1,015,221 generated transactions; the
statement index became a covering index `(account_id, occurred_at, txn_id, direction, txn_type, amount)` and a
name-prefix index `idx_party_display_name` was added. The covering index costs 3 % on inserts (measured).

**Partitioning (D-012).** InnoDB does not allow foreign keys on partitioned tables, and the partition column must be
part of every unique key. So the core tables, which are joined by foreign keys, are not partitioned. Two tables
qualify:

- `audit_log` is partitioned `RANGE (YEAR(changed_at))` (p2024, p2025, p2026, p2027, pmax), with the primary key
  `(log_id, changed_at)`. It only grows, is read by time range and has no foreign keys. A query for one year reads
  one partition (partition pruning), and an old year can be archived with `ALTER TABLE ... DROP PARTITION`.
- `report_daily_campaign` (Appendix A.4) has no foreign keys on purpose and is partitioned by `YEAR(day)` in the same way.

### 5.4 Concurrency control (D-039)

The bank webhook, several managers of one campaign, admins, auditors and scheduled events write at the same time.
`docs/design/concurrency.md` lists **20 situations** where concurrent requests could break a rule, each with its
control. InnoDB runs at REPEATABLE READ; readers use snapshot reads and never block the webhook. Writers follow six
rules:

| # | Rule |
|---|---|
| L1 | **Money lock:** any transaction that reads or changes a campaign's money first locks that campaign's `monitored_bank_account` row (`SELECT ... FOR UPDATE`): a per-campaign mutex that leaves other campaigns parallel |
| L2 | Rules are checked on values read with **locking reads** after the lock (a plain read before the lock freezes a stale snapshot) |
| L3 | **Fixed lock order** (account by ascending id → campaign → transaction → project → organization → KYC request); a transfer locks both accounts in one statement |
| L4 | Short transactions; web sessions use `innodb_lock_wait_timeout = 5` |
| L5 | On deadlock (1213) or lock timeout (1205) the procedure rolls back and the web layer retries up to 3 times |
| L6 | The cap triggers lock the parent row too, so the rule holds even if a write bypasses the procedure |

Situations with explicit locks or constraints:

| # | Situation | Control |
|---|---|---|
| C-01 | The bank delivers the same webhook twice at once | `UNIQUE (account_id, bank_txn_id)` + 1062 handler → `DUPLICATE` |
| C-02 | Two payments carry the same ref code | money lock; second becomes `ANONYMOUS_IN`; `UNIQUE (intent_id)` |
| C-03 | Both halves of a transfer arrive at once | lock both accounts in ascending order; `UNIQUE (paired_txn_id)` |
| C-04 | Two managers explain the same outflow | money lock + locking sum; trigger re-checks |
| C-05 | Two refunds of the same donation | money lock; trigger locks the refunded row |
| C-06 | A campaign is closed while a payment arrives | close and ingestion share the money lock |
| C-07 | An auditor corrects a transaction during ingestion | money lock, then transaction rows in id order |
| C-08 | Two ref codes collide | `UNIQUE (ref_code)` + retry |
| C-09 | Two status changes at once | campaign row `FOR UPDATE`, re-check status |
| C-10 | Two period extensions at once | campaign row `FOR UPDATE` |
| C-11 | Two budget revisions at once | project row `FOR UPDATE` |
| C-12 | Two managers remove each other | organization row `FOR UPDATE`, count managers |
| C-13 | Two admins decide one KYC request | request row `FOR UPDATE`, require `PENDING` |
| C-14 | Two pending KYC submissions | `UNIQUE (pending_person_id)` |
| C-15 | Two sign-ups with one email | `UNIQUE (email)` |
| C-16 | Flag detection overlaps itself | `GET_LOCK` + `UNIQUE (open_key)` |
| C-17 | Report refresh overlaps itself | `GET_LOCK` |
| C-18 | Two admins decide the same campaign proposal | guarded `UPDATE ... WHERE status = 'PENDING'`, one row must change |
| C-19 | The same proposal submitted twice | `UNIQUE (user_id, pending_title)` on a generated column |
| C-20 | One admin rejects an organization or account while another verifies it | verify locks the row and re-checks; CHECK forbids a verified row with a rejection reason |

Verified on MySQL 8.0.46 with two sessions (`tests/concurrency/run_demo.sh`): without the lock, two concurrent
allocations explained **4,000,000 of a 3,000,000** outflow; with the money lock, 2,000,000. Locking two accounts in
opposite orders deadlocked (1213); in the fixed order both committed. A duplicate webhook waited for the first
delivery and then failed with 1062, leaving one row.

### 5.5 Security

| Mechanism | Design |
|---|---|
| Least privilege (D-026) | The web app connects as a different MySQL user per role: `web_public` (SELECT on public views), `web_user`, `web_auditor`, `web_admin` (EXECUTE on their procedures), `web_webhook` (EXECUTE on `sp_ingest_bank_event` only), `analyst` (read-only views). No application account has direct table writes; procedures and views run with definer rights. |
| Row-level ownership | "A KOL edits only their own campaign" can't be a grant; each procedure checks `p_actor_user_id` (e.g. `fn_can_manage_campaign`). |
| Sensitive data (D-029) | National ID, phone and counterparty account numbers are stored as `IV + AES_ENCRYPT(...)` in `aes-256-cbc` with a random IV; the key comes from `.env` via a session variable and is never committed. A keyed SHA-256 hash of the national ID carries the `UNIQUE` constraint. Only the admin KYC-review procedure decrypts. |
| Passwords | Random 16-byte salt + `SHA2(salt + password, 256)`. Application-side bcrypt/argon2 would be stronger; documented as a limitation. |
| Bank webhook (D-041) | `POST /webhook/bank` accepts only calls signed with HMAC-SHA256(`WEBHOOK_SECRET`, timestamp + raw body) and a timestamp within 5 minutes; a forged, altered or stale call gets `401` before any SQL runs. Replays inside the window are absorbed by `UNIQUE (account_id, bank_txn_id)` (D-005), and only `web_webhook` may run `sp_ingest_bank_event` (BR-22). |
| SQL injection | Parameterized calls only (`cursor.callproc` / placeholders), no SQL built by string concatenation; sort columns from a whitelist. |
| Immutability | Triggers block changing bank facts and history rows even for root's normal statements; no app account can drop triggers. |
| Audit | Trigger-based `audit_log` with the MySQL user and the web user (`@app_user_id`), partitioned by year. |

### 5.6 Red-flag detection (A5)

`sp_detect_flags` runs hourly from `ev_detect_flags` (and once at the end of the build). Each rule is an aggregate over
bank facts and explanations; every threshold is a `system_config` row. A flag is inserted only if no `OPEN` flag of the
same type exists for the same target (`UNIQUE (open_key)`, BR-37) and none was closed within `flag_reopen_days`. Only an
auditor closes a flag, with a note (`sp_resolve_flag`, BR-38). Full formulas: `docs/design/red-flags.md`.

| Flag | Rule (default threshold) | Sample data |
|---|---|---|
| `HIGH_RETENTION` | active campaign holds > 30% of what it received, 30 days after its own deadline | campaign 2 |
| `OWNER_HIGH_RETENTION` | same over an owner's past-deadline campaigns, ignoring transfers between the owner's own campaigns; raised only when such transfers exist | owner 5 |
| `REPEATED_EXTENSION` | disbursement deadline pushed later > 2 times | campaign 3 |
| `UNEXPLAINED_OUTFLOW` | outflow older than 7 days without full allocations and evidence | campaign 4 |
| `TRANSFER_MISMATCH` | transfer out with no matching transfer in after 3 days | campaign 5 |
| `BUDGET_PATCHED` | budget raised after spending (by payment date) exceeded the old budget | campaign 6 |
| `HIGH_OVERHEAD` | operating cost > 15% of spending | campaign 7 |
| `MONEY_AFTER_CLOSE` | money arrives at a closed or cancelled campaign | campaign 12 |

The owner rule closes the main loophole: moving money from an old campaign to a new one makes the old one look spent.
Without internal transfers, an owner's ratio can't exceed its worst campaign's, so the owner flag would only repeat a
campaign flag. Tests: 33 cases in `tests/sql/test_flags.sql`, including no flags on the healthy campaign, no duplicates
on a second run, and the re-raise window.

### 5.7 Performance results (A6, S2)

Measured on **1,015,221 bank transactions** (500 campaigns, 20,000 donors, 2024–2026, fixed seed) with
`EXPLAIN ANALYZE`, the median of 5 runs and the number of rows read (`Handler_read_*`, which does not depend on the
machine). Full write-up, every plan and the rejected attempts: `docs/design/performance.md`.

| Query | Before | After | Rows read before → after | Change |
|---|---:|---:|---|---|
| Public statement, newest 20 rows | 353 ms | 1.4 ms | 400,324 → 109 | covering index + `LATERAL` view rewrite |
| Change history of one row (audit log) | 145 ms | 0.37 ms | 570,710 → 6 | index `(table_name, row_pk)` |
| Flex checker by name | 2,494 ms | 2.2 ms | 3,353,131 → 335 | `sp_flex_lookup` (name-prefix index) |
| Statement page visibility check (web) | 1,380 ms | 1.3 ms | 2,806,390 → 117 | `v_campaign_visibility` instead of the balance view |
| Home page campaign list (web) | 4,713 ms | 465 ms | 7,763,810 → 1,169,060 | `donations` column in `v_campaign_balance` |
| Rankings for a year | 5,852 ms | 3,111 ms | 5,508,013 → 3,844,292 | sargable date range, aggregate before join |
| Red-flag detection | 7,729 ms | 5,424 ms | 7,223,746 → 6,160,210 | covering index, detector rewrite |
| Audit log of one year | 71.8 ms | 65.2 ms | 303,252 → 100,931 | one partition per year (pruning) |

- **Partitioning (D-012):** InnoDB partitioned tables cannot have or be referenced by foreign keys, and the partition
  column must be in every unique key. So the FK-linked core tables are not partitioned; `audit_log` (no FKs, PK
  `(log_id, changed_at)`) and the reporting summary table are partitioned `RANGE (YEAR(...))`, p2024 … pmax.
- **Reporting:** monthly/yearly dashboards read the event-refreshed summary table instead of scanning transactions.
- **Targets (NFR-10/11) met:** statement page 1.4 ms (< 200 ms), monthly statistics for a year 21 ms from the summary
  table (< 500 ms); writes lose 3 % to the covering index.
- **Demo data vs. benchmark data:** the build loads a small, readable sample (275 transactions) for the demo; the
  numbers above come from the separate 1M-row data set (`db/perf/bulk_data.py`), which is never part of the build.

### 5.8 Sample data loading and reproducibility

`db/build.sql` rebuilds everything on an empty MySQL 8.0.16+ server in dependency order: schema → functions →
procedures → triggers → views → events → security → reference data → sample data → first red-flag run. Every file
is re-runnable, so running the build twice gives the same database. Keys and passwords are never in the files: they
are passed as session variables (`mysql --init-command="SET @aes_key = ..., @hash_pepper = ..., @pw_web_user = ..."`).

Sample data is loaded in four steps (`db/seed/`), all fictional:

| File | What | How it is loaded |
|---|---|---|
| `01_reference.sql` | 10 banks (NAPAS BIN), 9 `system_config` thresholds | plain `INSERT ... ON DUPLICATE KEY UPDATE` |
| `02_sample_entities.sql` | 24 people (admin, auditor, 3 KOLs, 2 org managers, 2 pending KYC, 14 donors, 1 locked user), 4 organizations, 14 campaigns with their bank accounts, 24 projects, budget revisions and period extensions | plain `INSERT`s with fixed IDs; national IDs and phones encrypted with `fn_encrypt` when the key is passed |
| `03_sample_money.sql` | 275 bank transactions, 245 payment intents, allocations, evidence, a campaign closed and then paid | **replayed through the real procedures** (`sp_create_payment_intent`, `sp_ingest_bank_event`, `sp_allocate_outflow`, ...), one timeline step at a time with `SET SESSION timestamp` so each event happens at its own past time |
| `04_detect_flags.sql` | the first red-flag run | `CALL sp_detect_flags()` |

Design choices:

- **Money only through the procedures.** Inserting bank transactions directly would skip the classification, the
  intent matching, the transfer pairing and the triggers. Replaying the bank feed proves that the procedures produce
  every scenario, and that the sample data cannot break a business rule.
- **Dates relative to the build day** (`@d0 = CURDATE()`). The scenarios stay true whenever the database is built:
  a campaign 60 days past its deadline is always 60 days past it, so the red flags always fire the same way.
- **Generated, deterministic.** `03_sample_money.sql` is written by `db/seed/tools/gen_sample_money.py` with a fixed
  random seed (2026) and checked by `tests/sql/test_sample_money.sql`. Running the generator again gives the same file.
- **One campaign per scenario.** Each red flag, the healthy case, a completed and a missing transfer, a refund, a
  wrong-amount and a missing-ref donation all have their own campaign (table in `db/seed/README.md`).
- **Bulk data for performance (A6), not in the build.** About 1,000,000 transactions over 3 years with a realistic
  skew, generated with a fixed seed into CSV files and loaded with `LOAD DATA LOCAL INFILE`. That is about 100×
  faster than procedure calls; the bulk data is consistent by construction and is kept out of `build.sql` so the
  normal build stays fast.

Tests: `tests/sql/run_all.sql` (348 cases after a fresh build), `tests/security/test_privileges.py` (30 grant
checks), `tests/security/test_sqli.py` (15 SQL injection checks: 5 static, 10 live), `tests/perf/test_flex_lookup.py` (8), `tests/test_web_*.py` (12 web unit tests) and `tests/web/` (7
end-to-end tests on a temporary MySQL server).

## 6. Web application

Flask with raw parameterized SQL (D-024): one HTML page with plain JavaScript that calls a JSON API. Every request
connects as the MySQL user of the visitor's role (§5.5), and every write calls a stored procedure.

| Who | Pages |
|---|---|
| Public | campaign list with balances, public statement with CSV export, campaign history, budget vs. actual, flex checker, donation trace, reports (daily/monthly/yearly totals, running balance, rankings) |
| Donor | register, log in, log out; donation with a VietQR code and a unique ref code; payment status; my donations; KYC submission; campaign proposals (D-040) |
| Campaign manager | create, edit, activate, extend, close or cancel campaigns; projects and budget revisions; explain outflows (allocations, evidence); refunds; organization members |
| Auditor | open flags and their resolution, run the detector, correct a transaction's interpretation with a reason, audit log |
| Admin | KYC review, organization and bank-account verification or rejection with a reason, proposal review (D-042), users, thresholds, bank simulator |

The bank webhook is signed with HMAC-SHA256 (D-041); a mock bank sends signed events. `docs/demo-script.md` walks
through every role.

## 7. Key design decisions

The full log with context and consequences is `DECISION.md`; a decision changes only when all three members approve.

{{DECISIONS}}

## 8. Task division and project plan

### 8.1 Responsibilities

| Member | Role | Responsible for |
|---|---|---|
| Do Chi Hai (A) | Database Architect | requirements, ERD, normalization, DDL, concurrency design, sample data, red flags, performance tuning, design document |
| Pham Duy Phat (B) | DB Logic & Security | interface contract, stored procedures, triggers, roles and grants, encryption, views and analytics |
| Nguyen Vu Nhat Minh (C) | Web & Integration | Flask app, authentication and role-based access, CRUD pages, VietQR and mock bank, dashboards, end-to-end tests, demo |

Every task, its owner, its deadline and who reviews it:

{{TASKS}}

Workflow: one branch and pull request per task, reviewed by the member who depends on it (`docs/guide/github-workflow.md`);
the critical path is A1 → A2 → A3 → B1 → B4 → C4 → C5 → S1.

### 8.2 Timeline (Activities 1–5)

The Gantt chart maps every task to the five activities of the course brief. Status as of the final submission (Jan 1, 2027).

![Gantt chart: tasks per activity, Dec 13 – Jan 15](gantt.svg)

| Activity (course brief §8) | Our deliverables | Dates | Status |
|---|---|---|---|
| 1. Conceptual & logical design | requirements, ERD, 3NF, keys and indexes, DDL (this document) | Dec 13–25 | done |
| 2. Physical implementation | schema deployed by `db/build.sql`, sample data, 49 procedures, 12 functions, 57 triggers, 22 views, 2 events, indexes and partitioning | Dec 17–31 | done |
| 3. Verification & validation | 348 SQL tests, 30 privilege checks, two-session concurrency demos, 12 web unit and 7 end-to-end tests | Dec 17–31 | done |
| 4. Performance testing | 1M generated transactions, `EXPLAIN ANALYZE` before/after, partition pruning, write cost (A6, S2) | Dec 24–31 | done |
| 5. Final presentation | peer feedback applied (Dec 18–24), report and slides (Jan 1), 10–15 min live demo (Jan 11 / Jan 15) | Dec 18 – Jan 15 | report and slides done; presentation Jan 11 / 15 |

## Appendix A. DDL

The complete schema as it is executed by `db/build.sql`. Procedures, functions and triggers are in `db/procedures/` and
`db/triggers/` (implementation milestone).

{{DDL}}

## Appendix B. Normalization proof

Copied from `docs/design/normalization.md`.

{{NORMALIZATION}}
