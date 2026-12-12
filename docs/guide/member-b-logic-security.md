# Member B — Database Logic & Security

**You own:** the interface contract, stored procedures, triggers, views, analytics SQL, scheduled jobs (red flags, reporting refresh), MySQL roles/grants, encryption.
**Rubric areas you drive:** 2. Implementation of DB Entities (4 pts), 4. Security Configuration (3 pts).
**Your main reviewer:** Member A (owns the schema you build on). C reviews the views and security they consume.

Read first: [`../idea.md`](../idea.md), [`../../DECISION.md`](../../DECISION.md), [github-workflow.md](github-workflow.md).

---

## T0 — Topic registration (shared) · due Sun Dec 13
- Review README; confirm the Proposed decisions you care about (D-010, D-011, D-018–D-021).

## B0 — Interface contract · due Tue Dec 15
- **Depends on:** A2 (draft is enough)
- **Blocks:** B1, B3, C2, C3, C4
- **Hand to (reviewer):** **A** (schema fit) **and C** (it's what they call)
- **Deliverable:** `docs/design/interface-contract.md`
- **Requirements:**
  - For every procedure: name, IN/OUT parameters with types, what it does, errors it raises (`SIGNAL SQLSTATE '45000'` + message), which role may call it.
  - For every view: name, columns, who may read it.
  - This is a contract: after it is merged, any change must update this file in the same PR and tag C.

## B1 — Core stored procedures · due Sun Dec 20
- **Depends on:** A3, B0
- **Blocks:** B3, B4, C2, C3 (and A4 can seed through them)
- **Hand to:** **A**
- **Deliverables:** `db/procedures/sp_*.sql`, `tests/sql/test_procedures.sql`
- **Minimum set:**
  | Procedure | Purpose |
  |---|---|
  | `sp_register_user` / `sp_approve_kyc` | Accounts, KYC approval (D-023) |
  | `sp_create_campaign`, `sp_update_campaign`, `sp_extend_period` | Campaign CRUD; extension writes `campaign_period_history` (D-014) |
  | `sp_create_project`, `sp_revise_budget` | Sub-budgets; revision history (D-017) |
  | `sp_create_payment_intent` | Generates unique ref code, expiry (D-002) |
  | `sp_ingest_bank_event` | Idempotent insert (D-005) **and** matching → ledger entry with the bank amount (D-004): DONATION / ANONYMOUS_IN / TRANSFER_IN / outgoing types |
  | `sp_explain_outflow` | Adds explanation to an outgoing entry (D-007, D-019) |
  | `sp_record_refund`, `sp_link_transfer` | Refund linking (D-015), transfer pairing (D-016) |
  | `sp_reverse_entry` | Correction by reversal (D-006) |
- **Requirements:**
  - Multi-statement writes wrapped in `START TRANSACTION … COMMIT` with an `EXIT HANDLER FOR SQLEXCEPTION` that rolls back and re-signals.
  - Validate inputs and business rules; raise clear errors with `SIGNAL`.
  - No dynamic SQL built from user input.
  - Tests: one success case and ≥ 1 failure case per procedure.

## B2 — Triggers · due Sun Dec 20
- **Depends on:** A3
- **Blocks:** B4, C5
- **Hand to:** **A**
- **Deliverables:** `db/triggers/trg_*.sql`, `tests/sql/test_triggers.sql`
- **Requirements:**
  - **Append-only:** BEFORE UPDATE/DELETE on `ledger_entry`, `bank_event`, `campaign_period_history`, `budget_revision`, `audit_log` → SIGNAL error (D-006).
  - **Refund cap:** total refunds ≤ original donation (D-015).
  - **Validation:** e.g. explanation only on outgoing entries; campaign dates `collect_start ≤ collect_end ≤ disburse_deadline`.
  - **Audit log:** AFTER INSERT/UPDATE/DELETE on mutable tables (campaign, project, user_account, person KYC status, system_config) writes old/new JSON + `CURRENT_USER()` to `audit_log`.
  - Test proves that even the admin MySQL user cannot UPDATE a ledger row.

## B5 — Security: roles, grants, encryption · due Mon Dec 21
- **Depends on:** A3, B1
- **Blocks:** C1 (needs the app DB user), C5
- **Hand to:** **C**
- **Deliverables:** `db/security/01_roles.sql`, `db/security/02_users.sql`, `docs/design/security.md`, `tests/sql/test_security.sql`
- **Requirements:**
  - MySQL roles with **least privilege** (idea.md §7): `r_public`, `r_donor`, `r_authorized`, `r_org_manager`, `r_auditor`, `r_admin`, plus `app_web` (the account Flask uses — ideally EXECUTE on procedures + SELECT on views, **no direct INSERT/UPDATE/DELETE on base tables**).
  - Public role can only read public views (anonymous donors masked, D-022).
  - Encryption: `AES_ENCRYPT`/`AES_DECRYPT` for national ID, phone, counterparty account number; document where the key lives (not hard-coded in SQL files committed to git — passed via session variable/config).
  - Passwords: salted hash (`SHA2(CONCAT(salt, password), 256)` in MySQL as the course asks; document that bcrypt in the app would be stronger).
  - `security.md`: role → privilege matrix, encryption approach, SQL injection prevention (prepared statements), a demo of a blocked injection attempt.
  - Tests: each role tries something it must not do → denied.

## B3 — Views, analytics & reporting · due Tue Dec 22
- **Depends on:** A3, B1, A4 (data to test on)
- **Blocks:** C4, A5 (A tunes your queries)
- **Hand to:** **C**
- **Deliverables:** `db/views/v_*.sql`, `db/events/ev_refresh_reports.sql`, `db/perf/report_queries.sql`
- **Requirements:**
  - Views: public campaign statement, flex-checker lookup, budget vs actual (original / current / spent), retention per campaign and per owner, donor's own history.
  - Analytics with **GROUP BY + window functions** (course requirement): daily/monthly/yearly in/out, running balance (`SUM() OVER (PARTITION BY … ORDER BY …)`), rankings (`RANK()`/`DENSE_RANK()`), month-over-month change (`LAG()`).
  - **Donation trace** with a recursive CTE following transfers.
  - Reporting summary table (materialized view substitute) refreshed by a MySQL **Event**; document refresh frequency.

## B4 — Red-flag detection · due Wed Dec 23
- **Depends on:** B1, B2, B3
- **Blocks:** C4
- **Hand to:** **A**
- **Deliverables:** `db/procedures/sp_detect_flags.sql`, `db/events/ev_detect_flags.sql`, tests
- **Requirements:**
  - Implements every flag in idea.md §6.2; thresholds read from `system_config`.
  - Does not create duplicate open flags for the same issue.
  - Auditor can resolve/dismiss flags (procedure + audit log).
  - Every suspicious campaign in A's sample data produces its expected flag (test).

## S1 / S2 — Report, slides, presentation (shared)
- Your report sections: DB objects (procedures, triggers, views, events), security.
- You present: business logic & security (≈ 4 min), including the "admin can't edit the ledger" demo.

---

### Things others need from you
| Who | Needs | By |
|---|---|---|
| C | Interface contract | Dec 15 |
| C, A | Core procedures merged | Dec 20 |
| C | `app_web` DB user + grants | Dec 21 |
| C, A | Views & report queries | Dec 22 |
| C | Flags populated | Dec 23 |
