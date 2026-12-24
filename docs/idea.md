# Idea & Design — Charity Cash-Flow Transparency Platform

> Living design document. Binding decisions are recorded in [`../DECISION.md`](../DECISION.md); if this file and DECISION.md disagree, **DECISION.md wins** — fix this file.

---

## 1. Problem (Vietnam context)

| # | Problem | Today's "evidence" |
|---|---|---|
| P1 | Influencers / KOLs / celebrities ask the public to send donations to **their personal account**, then keep part or all of it. | A photo of a hand-made A4 statement, or nothing. Impossible to verify. |
| P2 | Charity funds are created, collect money, but **do not spend it as promised** (or sit on it for months). | Occasional summary posts; no line-by-line spending. |
| P3 | People **flex fake donations** ("I donated 50M") that never happened or were for a smaller amount. | A screenshot that anyone can edit. |

Root cause: **claims are not checkable.** The statement is produced by the same person who is being checked, in a format nobody can query.

## 2. Solution in one sentence

A platform that **monitors a dedicated bank account per campaign** (read-only, never holding money), turns every bank transaction into an **append-only public ledger**, and lets anyone query where the money came from, where it went, and whether the owner did what they promised.

We do **not** claim to make fraud impossible. We make claims **checkable**: unconfirmed claims look unconfirmed, history cannot be edited, and unexplained or idle money raises red flags automatically.

## 3. How money is tracked

### 3.1 Dedicated account per campaign
- Every campaign (a KOL's call for donations, or an organization's fund) registers **one dedicated bank account** used only for that campaign.
- The platform reads that account's transactions (incoming **and** outgoing) through a bank-notification service (Casso / SePay / payOS style webhook).
- Personal accounts are never connected → answers the "this platform invades my privacy" objection.
- **Course demo:** the bank is replaced by a **mock bank webhook** endpoint + "simulate payment" button. Schema and procedures are identical to a real integration.

### 3.2 Donation flow (VietQR)
```
Donor enters amount → platform creates payment_intent (unique ref code, e.g. "DN8F3K2")
→ platform shows a VietQR (campaign account, amount, message = ref code)
→ donor scans with bank app, confirms
→ bank → notification service → webhook → stored procedure records a bank_transaction,
  matches the ref code and classifies it as DONATION, at the amount the BANK reports
```
- The amount logged is always the **bank-reported** amount, never the intended amount.
- Incoming money with no/unknown ref code → `ANONYMOUS_IN` (still counts toward the campaign total).
- Webhooks can be retried many times → `bank_transaction` has a UNIQUE (account, bank transaction id) (idempotency).

### 3.3 Outflows
- Outgoing money appears from the bank feed automatically; the owner must **explain** it: split it into allocations (project spending, operating cost, refund) and attach evidence (invoice, receipt, photo…).
- Outflow not fully explained after N days → red flag.

### 3.4 Transaction types
One `bank_transaction` row holds the bank's facts (never changed) and our classification (D-031):

| Type | Dir | Rule |
|---|---|---|
| `DONATION` | in | Matched to a `payment_intent` |
| `ANONYMOUS_IN` | in | Unmatched incoming (no/unknown ref code, guest donation via static QR) |
| `TRANSFER_OUT` / `TRANSFER_IN` | out / in | Counterparty is another monitored campaign account → detected automatically; paired; flag if the IN never appears |
| `OUTFLOW` | out | Any other outgoing payment; must be explained, else flagged |

There is no "reversal": bank facts are never wrong. If our *interpretation* is wrong (wrong intent matched, wrong transfer pair), an auditor corrects only that link, and the correction is audit-logged.

An `OUTFLOW` is explained by **allocation lines** (D-032), because its purpose isn't known when the bank event arrives and one payment may cover several things:

| Purpose | Requires |
|---|---|
| `PROJECT_SPEND` | a project of the same campaign |
| `OPERATING_COST` | nothing extra; overhead % is reported |
| `REFUND` | the incoming donation being refunded; total refunds ≤ its amount |

Allocations total at most the outflow amount; the outflow is *fully explained* when they equal it and at least one evidence item is attached.

## 4. Core concepts

```
organization ─┐
              ├─(is a)─ party ─< campaign ─1:1─ monitored_bank_account
person ───────┘                     │
                                    ├─< project (sub-budget) ─< budget_revision
                                    ├─< campaign_period_history
                                    ├─< payment_intent
                                    └─(via account)─< bank_transaction ─< outflow_allocation, evidence
```
Full ERD: [`design/erd.md`](design/erd.md).

- **Party** (supertype) → **Person** or **Organization** (specialization). A campaign is owned by a party.
- **Campaign** = the unit of accountability. Owned by an authorized person (KOL campaign) or an organization (a fund). Has a collection period and a disbursement deadline.
- **Project** = a **sub-budget** inside a campaign (no own bank account). Spending is tagged to a project.
- **Authorized person** = a person whose identity (KYC) was approved by an admin; only they (and organizations) may open campaigns.

## 5. Entity list

Designed in task A1. The authoritative version, with every column, key and constraint, is [`design/erd.dbml`](design/erd.dbml); the reasoning is in [`design/erd.md`](design/erd.md).

| Entity | Key attributes | Notes |
|---|---|---|
| `party` | party_id, party_type, display_name | Supertype |
| `person` | party_id (PK/FK), full_name, national_id_enc, national_id_hash, phone_enc | Sensitive fields AES-encrypted; hash for uniqueness (D-029) |
| `organization` | party_id (PK/FK), legal_name, registration_no, verified_by, verified_at | Admin-verified (D-033) |
| `user_account` | user_id, person_party_id (UNIQUE), email, password_salt, password_hash, role, status | role ∈ USER/AUDITOR/ADMIN (D-027) |
| `kyc_request` | request_id, person_party_id, document_url, status, reviewed_by, reviewed_at | At most one pending per person; authorized = latest decided is APPROVED (D-033) |
| `org_member` | org_party_id, person_party_id, member_role | M:N; ≥ 1 manager per organization |
| `campaign` | campaign_id, owner_party_id, title, target_amount, collect_start, collect_end, disburse_deadline, status | Status DRAFT/ACTIVE/CLOSED/CANCELLED; phase derived from dates (D-035) |
| `campaign_period_history` | campaign_id, old/new dates, reason, changed_by, changed_at | Append-only; extensions are public |
| `bank` | bank_bin (PK), short_name, full_name | Lookup table (3NF) |
| `monitored_bank_account` | account_id, campaign_id (UNIQUE), bank_bin, account_number, holder_name, verified_by | 1:1 with campaign; never reused (D-034) |
| `project` | project_id, campaign_id, name, original_budget, status | Sub-budget |
| `budget_revision` | project_id, old_budget, new_budget, reason, revised_by, revised_at | Append-only; current budget = latest revision |
| `payment_intent` | intent_id, ref_code (UNIQUE), campaign_id, donor_user_id, expected_amount, is_anonymous, expires_at | No status column: matched/expired are derived (D-035) |
| `bank_transaction` | txn_id, account_id, bank_txn_id, direction, amount, content, counterparty fields, occurred_at, txn_type, intent_id, paired_txn_id | Facts immutable; UNIQUE(account_id, bank_txn_id) (D-031) |
| `outflow_allocation` | allocation_id, txn_id, purpose, project_id, refunded_txn_id, amount | Splits an outflow (D-032) |
| `evidence` | evidence_id, txn_id, evidence_type, document_no, url | Many per outflow |
| `flag` | flag_id, campaign_id or party_id, flag_type, severity, status, resolution | Campaign- or owner-level (D-036) |
| `audit_log` | log_id, table_name, row_pk, action, old_data, new_data, db_user, app_user_id, changed_at | Trigger-written; partitioned, no FKs |
| `system_config` | config_key, config_value, value_type | Thresholds (X%, N days) |

Money type: `DECIMAL(15,0)` (VND has no minor unit). Every amount has `CHECK (amount > 0)`.

## 6. Transparency features

### 6.1 Public
- **Campaign statement**: every in/out entry, filterable, exportable — the replacement for the A4 sheet.
- **Donation lookup ("flex checker")**: search by ref code or donor display name → the confirmed amount, or "no confirmed donation".
- **Donation trace**: follow a donation through transfers to the project/spending it funded (recursive CTE).
- **Budget vs actual** per project: original budget, current budget, actual spend, revision history.
- **Anonymous donors**: shown publicly as "Anonymous — 500,000 VND — ref DN8F3K2"; the donor can still verify it in their own account.

### 6.2 Red flags (computed automatically)
| Flag | Rule (thresholds in `system_config`) |
|---|---|
| High retention | > X% of received money still held N days after `disburse_deadline` |
| Owner high retention | The same, aggregated across all campaigns of one owner, so splitting money across campaigns doesn't hide it (flag on the owner, D-036) |
| Repeated extension | Disbursement deadline extended more than K times |
| Unexplained outflow | Outgoing payment not fully explained (allocations + evidence) after N days |
| Transfer mismatch | `TRANSFER_OUT` with no paired `TRANSFER_IN` after N days |
| Budget patched after overspend | Budget revised upward after actual spend already exceeded it |
| High overhead | Operating cost > Y% of total outflow |
| Money after close | Money arrives at a closed or cancelled campaign (D-038) |

### 6.3 Analytics (dashboards)
- Daily / monthly / yearly inflow & outflow (GROUP BY).
- Running balance per campaign (`SUM() OVER (PARTITION BY campaign ORDER BY time)`).
- Rank campaigns/owners by retention, disbursement speed, explained-spend ratio (window functions).
- Reporting summary table refreshed by MySQL Event Scheduler (materialized view substitute).

## 7. Access levels (application + MySQL level)

Only the system role (`USER`, `AUDITOR`, `ADMIN`) is stored, one per account (D-027). "Authorized person" is a status (latest decided `kyc_request` is `APPROVED`) and "org manager" a membership (`org_member.member_role = MANAGER`), so both are derived, and one person can hold several access levels at once.

| Access level | Determined by | Can do |
|---|---|---|
| Public (not logged in) | — | Read public views only |
| Donor | `role = USER` | Donate, see own donation history (incl. anonymous ones) |
| Authorized person | derived from `kyc_request` | Everything a donor can + manage own campaigns, projects, explanations |
| Org manager | derived from `org_member` | Manage the organization's members and campaigns |
| Auditor | `role = AUDITOR` | Read everything (incl. flags, audit log), resolve flags, correct a wrong intent match or transfer pair (audited); never changes bank facts |
| Admin | `role = ADMIN` | Approve KYC, verify organizations and bank accounts, manage users/config; still cannot UPDATE/DELETE bank transactions |

## 8. Mapping to the course rubric

| Requirement | Where |
|---|---|
| ERD ≥ 4 entities, 3NF | 19 tables; party specialization with composite FK; derived values not stored ([`design/erd.md`](design/erd.md)) |
| ≥ 2 stored procedures | `sp_create_payment_intent`, `sp_ingest_bank_event`, `sp_allocate_outflow`, `sp_revise_budget`, `sp_extend_period`, … |
| ≥ 1 trigger | Block changes to bank facts; refund cap; allocation total; audit log |
| ≥ 1 view | Public statement, flex-checker, retention, budget-vs-actual views |
| Indexing / partitioning | Composite indexes on `bank_transaction`; partition `audit_log` (and/or a reporting table) by RANGE(year) (D-012) |
| Performance evidence | ~1M generated bank transactions; EXPLAIN / timings before vs after |
| Security | Least-privilege MySQL users per role; AES for national ID / phone / counterparty account; password hashing; prepared statements only |
| GROUP BY + window functions | Section 6.3 |
| Concurrency management | Per-campaign money lock (`SELECT ... FOR UPDATE`), fixed lock order, UNIQUE-based idempotency, deadlock retry; 17 named situations ([`design/concurrency.md`](design/concurrency.md), D-039) |
| Web CRUD + reports | Flask app: entity management, donation flow, dashboards |

## 9. Out of scope (said honestly in Q&A)
- Real bank integration (mocked; architecture is real-integration-ready).
- Money sent outside the platform to accounts that are not monitored.
- Verifying that a vendor actually delivered goods (we store evidence, we don't audit it physically).
- Legal/KYC verification beyond admin approval.

## 10. Prepared Q&A answers
- **"Can't the KOL lie in your database too?"** — No money row is typed by the KOL. Every transaction comes from the bank feed; the KOL only adds explanations (allocations and evidence), and missing explanations are flagged.
- **"Isn't this a privacy risk?"** — Only a dedicated campaign account is monitored; personal accounts are never connected. Donor sensitive data is encrypted; donors may be anonymous publicly.
- **"Why not just publish the bank statement?"** — A 12,000-page PDF is not queryable. We give per-donor lookup, tracing, budget comparison and automatic flags.
