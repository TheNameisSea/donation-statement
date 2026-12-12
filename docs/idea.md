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
→ bank → notification service → webhook → platform inserts bank_event
→ stored procedure matches ref code → ledger_entry (DONATION) with the amount the BANK reports
```
- The amount logged is always the **bank-reported** amount, never the intended amount.
- Incoming money with no/unknown ref code → `ANONYMOUS_IN` (still counts toward the campaign total).
- Webhooks can be retried many times → `bank_event` has a UNIQUE bank transaction id (idempotency).

### 3.3 Outflows
- Outgoing money appears from the bank feed automatically; the owner must attach an **explanation**: project (sub-budget), category, description, invoice number, evidence link.
- Outflow without explanation after N days → red flag.

### 3.4 Movement types
Ledger entry types (D-028):

| Type | Dir | Rule |
|---|---|---|
| `DONATION` | in | Matched to a `payment_intent` |
| `ANONYMOUS_IN` | in | Unmatched incoming (no/unknown ref code, guest donation via static QR) |
| `TRANSFER_OUT` / `TRANSFER_IN` | out / in | Counterparty is another monitored campaign account → detected automatically; linked pair; flag if the IN never appears or amounts differ |
| `OUTFLOW` | out | Any other outgoing payment; needs an `outflow_explanation`, else flagged |
| `REVERSAL` | — | Corrects a wrong entry; the original is never edited or deleted |

The purpose of an `OUTFLOW` is given by its explanation, because it isn't known when the bank event arrives and the ledger can't be updated later:

| Purpose | Requires |
|---|---|
| `PROJECT_SPEND` | a project of the same campaign |
| `OPERATING_COST` | nothing extra; overhead % is reported |
| `REFUND` | the donation being refunded; total refunds ≤ donation amount |

## 4. Core concepts

```
organization ─┐
              ├─(is a)─ party ─< campaign ─1:1─ monitored_bank_account
person ───────┘                     │
                                    ├─< project (sub-budget) ─< budget_revision
                                    ├─< campaign_period_history
                                    ├─< payment_intent
                                    └─< ledger_entry ── bank_event
```

- **Party** (supertype) → **Person** or **Organization** (specialization). A campaign is owned by a party.
- **Campaign** = the unit of accountability. Owned by an authorized person (KOL campaign) or an organization (a fund). Has a collection period and a disbursement deadline.
- **Project** = a **sub-budget** inside a campaign (no own bank account). Spending is tagged to a project.
- **Authorized person** = a person whose identity (KYC) was approved by an admin; only they (and organizations) may open campaigns.

## 5. Preliminary entity list (to be normalized to 3NF in the design phase)

| Entity | Key attributes (draft) | Notes |
|---|---|---|
| `party` | party_id, party_type, display_name, created_at | Supertype |
| `person` | party_id (PK/FK), full_name, national_id_enc, national_id_hash, phone_enc, kyc_status, kyc_reviewed_by | Sensitive fields AES-encrypted; hash for uniqueness (D-029) |
| `organization` | party_id (PK/FK), legal_name, registration_no, address, verified_at | |
| `org_member` | org_party_id, person_party_id, member_role | Who manages an organization |
| `user_account` | user_id, party_id, email, password_salt, password_hash, role, status | role ∈ USER/AUDITOR/ADMIN; authorized person & org manager are derived (D-027) |
| `campaign` | campaign_id, owner_party_id, title, target_amount, collect_start, collect_end, disburse_deadline, status | |
| `campaign_period_history` | campaign_id, old/new dates, reason, changed_by, changed_at | Append-only; extensions are public |
| `bank` | bank_bin (PK), short_name, full_name | Lookup table (3NF: bank name depends on BIN only) |
| `monitored_bank_account` | account_id, campaign_id (UNIQUE), bank_bin, account_number, holder_name, status | 1:1 with campaign |
| `project` | project_id, campaign_id, name, original_budget, status | Sub-budget |
| `budget_revision` | project_id, old_budget, new_budget, reason, revised_by, revised_at | Append-only; current budget = latest revision |
| `payment_intent` | intent_id, ref_code (UNIQUE), campaign_id, donor_user_id, expected_amount, is_anonymous, status, expires_at | |
| `bank_event` | event_id, account_id, bank_txn_id, direction, amount, message, counterparty_account_enc, counterparty_name, occurred_at, raw_payload | UNIQUE(account_id, bank_txn_id) |
| `ledger_entry` | entry_id, event_id (UNIQUE), campaign_id, entry_type, amount, intent_id, related_entry_id, reverses_entry_id | Append-only |
| `outflow_explanation` | entry_id (UNIQUE), purpose, project_id, refunded_entry_id, description, invoice_no, evidence_url, explained_by | purpose = PROJECT_SPEND / OPERATING_COST / REFUND (D-028) |
| `flag` | flag_id, campaign_id, flag_type, severity, details, status, created_at | Red flags |
| `audit_log` | log_id, table_name, row_pk, action, old_data, new_data, db_user, changed_at | Trigger-written |
| `system_config` | config_key, config_value | Thresholds (X%, N days) |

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
| High retention | > X% of received money still held N days after `disburse_deadline` (also aggregated across all campaigns of the same owner, so splitting money across campaigns doesn't hide it) |
| Repeated extension | Disbursement deadline extended more than K times |
| Unexplained outflow | Outgoing entry without explanation after N days |
| Transfer mismatch | `TRANSFER_OUT` with no matching `TRANSFER_IN`, or different amounts |
| Budget patched after overspend | Budget revised upward after actual spend already exceeded it |
| High overhead | "Operating cost" category > Y% of total spend |

### 6.3 Analytics (dashboards)
- Daily / monthly / yearly inflow & outflow (GROUP BY).
- Running balance per campaign (`SUM() OVER (PARTITION BY campaign ORDER BY time)`).
- Rank campaigns/owners by retention, disbursement speed, explained-spend ratio (window functions).
- Reporting summary table refreshed by MySQL Event Scheduler (materialized view substitute).

## 7. Roles (application + MySQL level)

| Role | Can do |
|---|---|
| Public (not logged in) | Read public views only |
| Donor | Donate, see own donation history (incl. anonymous ones) |
| Authorized person | Everything a donor can + manage own campaigns, projects, explanations |
| Org manager | Manage the organization's campaigns |
| Auditor | Read everything (incl. flags, audit log), resolve flags; no money-data writes |
| Admin | Approve KYC, manage users/config; still cannot UPDATE/DELETE ledger rows |

## 8. Mapping to the course rubric

| Requirement | Where |
|---|---|
| ERD ≥ 4 entities, 3NF | Section 5 (≈18 entities); party specialization; derived balances not stored (or a documented, trigger-maintained cache) |
| ≥ 2 stored procedures | `sp_create_payment_intent`, `sp_ingest_bank_event`, `sp_explain_outflow`, `sp_refund`, `sp_revise_budget`, `sp_extend_period`, … |
| ≥ 1 trigger | Block UPDATE/DELETE on ledger; refund cap; audit log; auto-flag |
| ≥ 1 view | Public statement, flex-checker, retention, budget-vs-actual views |
| Indexing / partitioning | Composite indexes on ledger; partition `audit_log` (and/or a reporting table) by RANGE(year) — see DECISION D-012 |
| Performance evidence | ~1M generated bank events; EXPLAIN / timings before vs after |
| Security | Least-privilege MySQL users per role; AES for national ID / phone / counterparty account; password hashing; prepared statements only |
| GROUP BY + window functions | Section 6.3 |
| Web CRUD + reports | Flask app: entity management, donation flow, dashboards |

## 9. Out of scope (said honestly in Q&A)
- Real bank integration (mocked; architecture is real-integration-ready).
- Money sent outside the platform to accounts that are not monitored.
- Verifying that a vendor actually delivered goods (we store evidence, we don't audit it physically).
- Legal/KYC verification beyond admin approval.

## 10. Prepared Q&A answers
- **"Can't the KOL lie in your database too?"** — No row in the ledger is typed by the KOL. Every money row comes from the bank feed; the KOL only adds explanations, and missing explanations are flagged.
- **"Isn't this a privacy risk?"** — Only a dedicated campaign account is monitored; personal accounts are never connected. Donor sensitive data is encrypted; donors may be anonymous publicly.
- **"Why not just publish the bank statement?"** — A 12,000-page PDF is not queryable. We give per-donor lookup, tracing, budget comparison and automatic flags.
