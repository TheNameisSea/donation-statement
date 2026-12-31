# Decision Log

Shared, version-controlled record of every design decision the team has agreed on.
**This file is the source of truth.** If code, `docs/idea.md`, or any guide disagrees with an *Accepted* decision here, the decision wins (or must be changed here first).

## How to use

- **Read before you build.** Check the relevant decisions before starting a task.
- **Add or change a decision via PR only**, never directly on `main`. Title the PR `decision: D-0XX <short title>`.
- A decision becomes **Accepted** when **all 3 members** approve the PR (not just one reviewer).
- Never delete a decision. To change one, mark it `Superseded by D-0YY` and add a new entry.
- Status values: `Proposed` (open for discussion), `Accepted`, `Superseded`, `Rejected`.

Template:

```markdown
### D-0XX — Title
- **Status:** Proposed | Accepted | Superseded by D-0YY
- **Date:** YYYY-MM-DD
- **Context:** why we needed to decide
- **Decision:** what we chose
- **Consequences:** what this implies / costs
```

---

## Architecture & money tracking

### D-001 — The platform never holds money; it monitors a dedicated bank account per campaign
- **Status:** Accepted
- **Date:** 2026-12-12
- **Context:** Owners (KOLs, funds) will refuse a platform that touches their personal bank account; we also don't want to be a payment intermediary.
- **Decision:** Each campaign registers **one dedicated bank account** used only for that campaign. The platform reads its incoming **and** outgoing transactions (read-only). Personal accounts are never connected.
- **Consequences:** Campaign ↔ monitored account is 1:1. Outflows are bank-verified; owners only add explanations.

### D-002 — Donations are confirmed by VietQR + bank webhook, not by the donor
- **Status:** Accepted
- **Date:** 2026-12-12
- **Context:** Self-reported donations enable fake flexing.
- **Decision:** Donor creates a `payment_intent` with a unique ref code → platform shows a VietQR (account, amount, message = ref code) → the bank notification webhook creates a `bank_event` → a stored procedure matches it and creates the ledger entry.
- **Consequences:** Only bank-confirmed money exists in the ledger. Flexes to non-monitored accounts are out of scope.

### D-003 — Course demo uses a mock bank webhook
- **Status:** Accepted
- **Date:** 2026-12-12
- **Context:** Real integration needs a public HTTPS server, real bank linking and real money.
- **Decision:** Implement a mock bank endpoint + "simulate payment" admin button that sends the same payload shape as Casso/SePay. Real VietQR images are still generated (img.vietqr.io). Real integration is a stretch goal.
- **Consequences:** The webhook handler and DB procedures must not care whether the event is mock or real.

### D-004 — The bank-reported amount is the truth
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Ledger amounts always come from `bank_event.amount`. Incoming money with a missing/unknown ref code is logged as `ANONYMOUS_IN`.
- **Consequences:** `payment_intent.expected_amount` is informational only.

### D-005 — Webhook ingestion is idempotent
- **Status:** Accepted
- **Date:** 2026-12-12
- **Context:** Notification services retry (Casso up to 17 times).
- **Decision:** `UNIQUE (account_id, bank_txn_id)` on `bank_event`; ingestion procedure ignores duplicates.
- **Refined by:** D-031 (the table is now `bank_transaction`).

### D-006 — The ledger is append-only
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Triggers reject UPDATE/DELETE on `ledger_entry` and `bank_event` for every MySQL user, including admin. Corrections are `REVERSAL` entries.
- **Consequences:** Also applies to `campaign_period_history`, `budget_revision`, `audit_log`.
- **Refined by:** D-031. There is no `REVERSAL` any more: bank facts are immutable, and only the interpretation (intent link, transfer pair) can be corrected, by an auditor, with an audit trail.

### D-007 — Outflows require an explanation
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Each outgoing entry needs an `outflow_explanation` (project, category, description, invoice no., evidence URL). Missing after N days → flag.
- **Refined by:** D-032 (explanation = `outflow_allocation` lines + `evidence` items).

## Domain model

### D-008 — Campaign is the central unit; funds and KOLs use the same mechanism
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** A campaign is owned by a party (person or organization). An organization's "fund" is a campaign owned by that organization. One dedicated account **per campaign**.

### D-009 — Projects are sub-budgets of a campaign
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Projects have no bank account; spending is tagged to a project via `outflow_explanation` (now `outflow_allocation`, D-032).

### D-010 — Party supertype with Person / Organization specialization
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Context:** Campaign owner can be a person or an organization (exclusive arc).
- **Decision:** `party` supertype table; `person` and `organization` share its PK. `campaign.owner_party_id → party`.
- **Alternative rejected:** two nullable FKs + CHECK (less clean in 3NF).

### D-011 — Money type is DECIMAL(15,0), always positive
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Decision:** All VND amounts `DECIMAL(15,0)` with `CHECK (amount > 0)`; direction is given by entry type, never by sign.

### D-012 — Partitioning target
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Context:** MySQL InnoDB partitioned tables **cannot have or be referenced by foreign keys**, and the partition column must be part of every unique key (incl. PK).
- **Decision:** Do **not** partition FK-linked core tables (e.g. `bank_transaction`). Partition `audit_log` and the reporting summary table by `RANGE (YEAR(...))`. Final choice and evidence by Member A in task A6.

## Rules for money movements

### D-013 — Retention is measured against the campaign's own deadline
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Campaign has `collect_start`, `collect_end`, `disburse_deadline`. Flag if > X% of received money is still held N days after `disburse_deadline` (X, N in `system_config`). Retention is also aggregated per owner across all their campaigns.

### D-014 — Period extensions are logged and public
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Every change to the collection/disbursement dates is written to append-only `campaign_period_history` and shown publicly. More than K extensions → flag.

### D-015 — Refunds are tracked and capped
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** `REFUND` entries link to the original donation entry; a trigger enforces total refunds ≤ donation amount. Donor's sending account number (from the bank event) is stored AES-encrypted to allow refunds.
- **Note:** how a refund is identified in the append-only ledger is refined by D-028 (via the outflow explanation, not the ledger type).
- **Refined by:** D-032. A refund is an `outflow_allocation` with purpose `REFUND` pointing at a `DONATION` **or `ANONYMOUS_IN`** of the same campaign.

### D-016 — Inter-campaign transfers are tracked as linked pairs
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** `TRANSFER_OUT` on campaign A is linked to `TRANSFER_IN` on campaign B. Missing IN or amount mismatch → flag. Transfers appear on both public statements; donation trace follows them.
- **Refined by:** D-031. A transfer is detected when the counterparty is another monitored account (`counterparty_account_id`); the second half to arrive stores `paired_txn_id`.

### D-017 — Budget increases (e.g. overfunding) are logged
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Append-only `budget_revision` (old, new, reason, who, when). Reports show original budget, current budget and actual spend. Upward revision after spend already exceeded budget → flag.

### D-018 — Who may receive inter-campaign transfers
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Decision:** Any **verified** campaign on the platform (not limited to the same owner). Shown publicly on both statements.

### D-019 — Campaign-level operating costs are allowed
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Decision:** Outflows may use category `OPERATING_COST` without a project. Overhead % is reported; above Y% → flag.

### D-020 — Spending is allowed during the collection period
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Context:** Emergency relief must spend before collection ends.

### D-021 — Partial payments are recorded at the actual amount
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Decision:** If a donor pays less/more than the intent, the intent is still matched and the donation is the bank amount (follows D-004).

## Privacy & security

### D-022 — Donors may be anonymous publicly but self-verifiable
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Public views show "Anonymous" + amount + ref code; the donor sees full details in their account.

### D-023 — Authorized persons are approved by an admin (KYC)
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Only persons with `kyc_status = APPROVED` (and organizations) can open campaigns. National ID and phone are AES-encrypted.
- **Refined by:** D-033 (KYC is a `kyc_request` history; organizations must also be verified).

## Tooling

### D-024 — Web stack: Python Flask + raw parameterized SQL
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-12
- **Context:** The grade is about our SQL; an ORM hides it.
- **Decision:** Flask + `mysql-connector-python`, Jinja templates, Bootstrap, Chart.js. All DB writes go through stored procedures; all queries parameterized. No ORM.

### D-025 — Repository rules
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Workflow in [`docs/guide/github-workflow.md`](docs/guide/github-workflow.md), code rules in [`docs/guide/conventions.md`](docs/guide/conventions.md). `CLAUDE.md` is personal and **not tracked**; `DECISION.md` is tracked and shared.

## Added during guide review (2026-12-13)

### D-026 — The web app connects with a different MySQL user per role
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Context:** With a single all-powerful app user, the MySQL roles required by the course would exist but never be used by the system.
- **Decision:** Users `web_public`, `web_user`, `web_auditor`, `web_admin`, `web_webhook` (+ `analyst` for humans). The app picks the pool by the logged-in role. App users get only `EXECUTE` on procedures and `SELECT` on views (definer rights), never direct table writes. Row-level ownership is checked inside procedures via `p_actor_user_id`.
- **Consequences:** Every write must be a procedure; every read a view or read procedure. The app sets `@app_user_id` per request for audit logging.

### D-027 — Only system roles are stored; "authorized person" and "org manager" are derived
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Context:** A person can be a donor, an authorized person and an org manager at once; storing that in one role column is redundant with `person.kyc_status` and `org_member` (breaks 3NF).
- **Decision:** `user_account.role ∈ {USER, AUDITOR, ADMIN}`. Authorized = latest decided `kyc_request` is `APPROVED` (D-033); org manager = has an `org_member` row with `member_role = 'MANAGER'`.

### D-028 — Outflow purpose lives in the explanation, not the ledger type
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Context:** When a bank OUT event arrives we can't know yet whether it's spending, a refund or an operating cost; the ledger is append-only (D-006), so its type can't be filled in later.
- **Decision:** Ledger types: `DONATION`, `ANONYMOUS_IN`, `TRANSFER_IN`, `OUTFLOW`, `TRANSFER_OUT`, `REVERSAL`. `outflow_explanation.purpose ∈ {PROJECT_SPEND, OPERATING_COST, REFUND}`; refunds reference the donation via `refunded_entry_id`. Transfers are detected automatically (counterparty is another monitored account).
- **Refines:** D-007, D-015, D-019.
- **Refined by:** D-031 (table `bank_transaction`; `REVERSAL` removed) and D-032 (`outflow_explanation` becomes `outflow_allocation` + `evidence`; refunds use `refunded_txn_id`).

### D-029 — Encrypted identifiers get a keyed hash for uniqueness
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Context:** AES with a random IV per value (`aes-256-cbc`) makes equal values encrypt differently, so UNIQUE can't detect a duplicate national ID.
- **Decision:** Store `national_id_enc` (IV + ciphertext) and `national_id_hash = SHA2(pepper + normalized value)` with UNIQUE. Key and pepper come from `.env` via session variables, never from committed files.

### D-030 — Guests may donate without an account
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** Each campaign shows a static VietQR (no amount, no ref code). Money from it is recorded as `ANONYMOUS_IN`. Only logged-in donors get ref-code tracking and can use their donations in the flex checker.

## Added during A1 — requirements & ERD (2026-12-13)

Full rules: [`docs/design/requirements.md`](docs/design/requirements.md) §4 · ERD: [`docs/design/erd.md`](docs/design/erd.md)

### D-031 — One `bank_transaction` table holds bank facts and our classification
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Context:** Separate `bank_event` and `ledger_entry` tables duplicated amount and campaign (a 3NF problem), and existed only so a `REVERSAL` could have no bank event. But bank facts are never wrong; only our interpretation can be, and a real bank reversal arrives as a new bank event.
- **Decision:** Merge them into `bank_transaction`. Facts (account, bank txn id, direction, amount, content, counterparty, time) are immutable and rows are never deleted. Interpretation (`txn_type` DONATION ↔ ANONYMOUS_IN with `intent_id`; `paired_txn_id`) can be corrected only by an auditor via a procedure, and every correction is audited. `REVERSAL` is removed. Types: `DONATION`, `ANONYMOUS_IN`, `TRANSFER_IN`, `OUTFLOW`, `TRANSFER_OUT`. A transfer is detected when the counterparty is another monitored account (`counterparty_account_id`); the counterparty account number itself is stored encrypted.
- **Refines:** D-005, D-006, D-016, D-028.

### D-032 — Outflows are explained by allocation lines plus evidence items
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** `outflow_allocation` (purpose, project or refunded txn, amount) splits one outflow across projects, operating cost and refunds; allocations total ≤ the outflow amount. `evidence` (type, document no., URL) is a 1:N child of the outflow. Fully explained = allocations equal the amount and ≥ 1 evidence item. Refunds may point at `DONATION` or `ANONYMOUS_IN`.
- **Refines:** D-007, D-015, D-028.

### D-033 — KYC is a request history; admin verifies people, organizations and bank accounts
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** `kyc_request` (PENDING / APPROVED / REJECTED / REVOKED), at most one pending per person; authorized = latest decided request is APPROVED. An admin cannot decide their own request. Organizations and campaign bank accounts are verified by an admin; a campaign becomes ACTIVE only after its account is verified.
- **Refines:** D-023, D-027.

### D-034 — A bank account is never reused by another campaign
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** `UNIQUE (bank_bin, account_number)` across all campaigns, forever, so one account's statement always belongs to one campaign.

### D-035 — Statuses that can be derived are not stored
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** `payment_intent` has no status (matched = referenced by a transaction; expired = `expires_at < now`). The campaign phase is derived from dates; `campaign.status` stores only DRAFT / ACTIVE / CLOSED / CANCELLED, moving forward only.

### D-036 — Flags can target an owner as well as a campaign
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** `flag` has `campaign_id` or `party_id` (exactly one). Owner-level retention is flag `OWNER_HIGH_RETENTION`. At most one open flag per target and type (generated-column UNIQUE).

### D-037 — Person and user account are separate 1:1 tables
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** `person` holds identity and KYC data; `user_account` holds credentials and system role (separation of concerns; sensitive identity data stays apart from login data).

### D-038 — Closing rules
- **Status:** Accepted (team, 2026-12-13)
- **Date:** 2026-12-13
- **Decision:** A campaign can be CLOSED only when its held balance is 0. Money that still arrives at a CLOSED or CANCELLED campaign is recorded (it is a bank fact) and raises flag `MONEY_AFTER_CLOSE`.

## Added during A3: DDL & concurrency (2026-12-21)

### D-039: Concurrency control with a per-campaign money lock
- **Status:** Proposed
- **Date:** 2026-12-21
- **Context:** The course requires concurrency management, with the situations that need locks named explicitly. The webhook, several managers, admins, auditors and scheduled events write at the same time. Two-session tests on MySQL 8.0.46 showed real races: two concurrent allocations explained 4,000,000 of a 3,000,000 outflow (BR-30 broken), and locking two accounts in opposite order deadlocks.
- **Decision:** Keep InnoDB's REPEATABLE READ. Readers use plain snapshot reads and never lock. Every write procedure follows the lock rules L1-L6 in [docs/design/concurrency.md](docs/design/concurrency.md):
  - **money lock:** money operations first `SELECT ... FOR UPDATE` the campaign's `monitored_bank_account` row;
  - rules are checked on values read with locking reads;
  - lock order is fixed: account (ascending id) → campaign → bank_transaction → project → organization → kyc_request;
  - uniqueness races are settled by UNIQUE constraints with a 1062 handler;
  - events use `GET_LOCK`;
  - on deadlock (1213) or lock timeout (1205), the procedure rolls back and the web layer retries up to 3 times.

  The 17 situations C-01 to C-17 are listed there with their control.
- **Consequences:** Money operations of one campaign are serialized, while different campaigns stay parallel. B1/B2 must follow the rules, and each procedure names its C-xx cases. C adds retry and `innodb_lock_wait_timeout = 5`. The demo scripts are in `tests/concurrency/`.

## Added during web integration (2026-12-24)

### D-040: Campaign proposals from users who are not yet verified
- **Status:** Proposed
- **Date:** 2026-12-24
- **Context:** The web app (C) lets any logged-in user propose a campaign (title, description, target, optional organization and document) before they have passed KYC or registered a bank account. The A1 design has no place for this: `sp_create_campaign` requires an authorized person or verified organization, campaign dates and the monitored account, and creates a `DRAFT` campaign.
- **Decision (proposed):** Keep proposals in a separate table `campaign_request` (`db/schema/03_campaign_request.sql`), written only by `sp_request_campaign` and read by `sp_my_campaign_requests`, granted to `r_user`. A proposal is not a campaign: nothing public reads it, and it never holds money. An admin review flow (approve → the user completes KYC and creates the campaign with `sp_create_campaign`) is future work.
- **Consequences:** One extra entity outside the A1 ERD; the ERD, data dictionary and normalization doc must add it if accepted. If rejected, delete the table file, the procedure file and their grants, and remove the "Mở chiến dịch" form from the web app.

### D-041: The bank webhook is authenticated with an HMAC signature
- **Status:** Proposed
- **Date:** 2026-12-24
- **Context:** The peer review noted the webhook had no protection: anyone who can reach `POST /webhook/bank` could invent donations. The interface contract planned a plain `X-Webhook-Secret` header, but a secret sent with every request can be read from logs or proxies and reused, and it does not stop the body from being changed.
- **Decision (proposed):** The bank sends `X-Webhook-Timestamp` (Unix seconds) and `X-Webhook-Signature: sha256=<HMAC-SHA256(WEBHOOK_SECRET, "<timestamp>." + raw body)>`. The app recomputes it with `hmac.compare_digest`, rejects a timestamp more than 300 s off, and refuses everything while the secret is unset (`change-me`). Only then does it call `sp_ingest_bank_event` as `web_webhook` (BR-22). Replays inside the window are absorbed by idempotency (D-005). This is the scheme real notification services use (for example GitHub and Stripe webhooks).
- **Consequences:** The mock bank (`python -m web.mock_bank`) signs with the same secret. `interface-contract.md` §5 is updated. The database side is unchanged: grants still allow only `web_webhook` to ingest.

### D-042: Admins review campaign proposals and may delete draft campaigns
- **Status:** Proposed
- **Date:** 2026-12-30
- **Context:** PR #14 (C5) implemented what D-040 listed as future work: an admin approves or rejects a campaign proposal (`sp_review_campaign_request`, with a required note for rejections) and rejects bank-account or organization verifications with a reason (`sp_reject_verification`, new `rejection_reason` columns). It also lets an admin delete any draft campaign (`sp_delete_campaign`); BR-15 only covered the owner.
- **Decision (proposed):** Accept both. Approving a proposal does not create a campaign; the proposer still completes KYC and calls `sp_create_campaign` (D-040 unchanged otherwise). Admin deletion is limited by the same rules as the owner's: draft only, no money, intents or history (BR-15).
- **Consequences:** Record who reviewed a proposal and when: add `reviewed_by_user_id` and `reviewed_at` to `campaign_request` (today only the status and note are stored, and the table has no audit trigger). Add a CHECK that `rejection_reason` is NULL once `verified_at` is set. Document the new columns in the ERD and data dictionary.

