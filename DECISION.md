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

### D-006 — The ledger is append-only
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Triggers reject UPDATE/DELETE on `ledger_entry` and `bank_event` for every MySQL user, including admin. Corrections are `REVERSAL` entries.
- **Consequences:** Also applies to `campaign_period_history`, `budget_revision`, `audit_log`.

### D-007 — Outflows require an explanation
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Each outgoing entry needs an `outflow_explanation` (project, category, description, invoice no., evidence URL). Missing after N days → flag.

## Domain model

### D-008 — Campaign is the central unit; funds and KOLs use the same mechanism
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** A campaign is owned by a party (person or organization). An organization's "fund" is a campaign owned by that organization. One dedicated account **per campaign**.

### D-009 — Projects are sub-budgets of a campaign
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Projects have no bank account; spending is tagged to a project via `outflow_explanation`.

### D-010 — Party supertype with Person / Organization specialization
- **Status:** Proposed
- **Date:** 2026-12-12
- **Context:** Campaign owner can be a person or an organization (exclusive arc).
- **Decision:** `party` supertype table; `person` and `organization` share its PK. `campaign.owner_party_id → party`.
- **Alternative rejected:** two nullable FKs + CHECK (less clean in 3NF).

### D-011 — Money type is DECIMAL(15,0), always positive
- **Status:** Proposed
- **Date:** 2026-12-12
- **Decision:** All VND amounts `DECIMAL(15,0)` with `CHECK (amount > 0)`; direction is given by entry type, never by sign.

### D-012 — Partitioning target
- **Status:** Proposed
- **Date:** 2026-12-12
- **Context:** MySQL InnoDB partitioned tables **cannot have or be referenced by foreign keys**, and the partition column must be part of every unique key (incl. PK).
- **Decision:** Do **not** partition FK-linked core tables (`ledger_entry`, `bank_event`). Partition `audit_log` and the reporting summary table by `RANGE (YEAR(...))`. Final choice and evidence by Member A in task A5.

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

### D-016 — Inter-campaign transfers are tracked as linked pairs
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** `TRANSFER_OUT` on campaign A is linked to `TRANSFER_IN` on campaign B. Missing IN or amount mismatch → flag. Transfers appear on both public statements; donation trace follows them.

### D-017 — Budget increases (e.g. overfunding) are logged
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Append-only `budget_revision` (old, new, reason, who, when). Reports show original budget, current budget and actual spend. Upward revision after spend already exceeded budget → flag.

### D-018 — Who may receive inter-campaign transfers
- **Status:** Proposed
- **Date:** 2026-12-12
- **Decision:** Any **verified** campaign on the platform (not limited to the same owner). Shown publicly on both statements.

### D-019 — Campaign-level operating costs are allowed
- **Status:** Proposed
- **Date:** 2026-12-12
- **Decision:** Outflows may use category `OPERATING_COST` without a project. Overhead % is reported; above Y% → flag.

### D-020 — Spending is allowed during the collection period
- **Status:** Proposed
- **Date:** 2026-12-12
- **Context:** Emergency relief must spend before collection ends.

### D-021 — Partial payments are recorded at the actual amount
- **Status:** Proposed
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

## Tooling

### D-024 — Web stack: Python Flask + raw parameterized SQL
- **Status:** Proposed
- **Date:** 2026-12-12
- **Context:** The grade is about our SQL; an ORM hides it.
- **Decision:** Flask + `mysql-connector-python` (or PyMySQL), Jinja templates, Chart.js. All DB writes go through stored procedures; all queries parameterized. No ORM.
- **Open:** switch to Node.js/Express if most of the team prefers JS.

### D-025 — Repository rules
- **Status:** Accepted
- **Date:** 2026-12-12
- **Decision:** Workflow in [`docs/guide/github-workflow.md`](docs/guide/github-workflow.md). `CLAUDE.md` is personal and **not tracked**; `DECISION.md` is tracked and shared.
