# ERD — Donation Statement

Task **A1** · Owner: Do Chi Hai · Reviewer: Pham Duy Phat

- **Full ERD source (all columns, keys, notes):** [`erd.dbml`](erd.dbml). Also opens in <https://dbdiagram.io>.
- **Full diagram:** [`erd.svg`](erd.svg) (zoomable) · [`erd.png`](erd.png), generated from the DBML by [`render_erd.py`](render_erd.py) (`python docs/design/render_erd.py`). FKs to `user_account` that record who did something are tagged `→user` instead of drawn.
- **Requirements and business rules (BR-xx):** [`requirements.md`](requirements.md)

![Full ERD](erd.png)

## 1. Overview

20 tables. User-reference columns (`created_by_user_id`, `reviewed_by_user_id`, …) are FKs to `user_account`; they are left out of this diagram for readability but are in the DBML.

```mermaid
erDiagram
    PARTY ||--o| PERSON : "is a"
    PARTY ||--o| ORGANIZATION : "is a"
    PERSON ||--o| USER_ACCOUNT : "logs in as"
    PERSON ||--o{ KYC_REQUEST : submits
    PERSON ||--o{ ORG_MEMBER : "belongs via"
    ORGANIZATION ||--o{ ORG_MEMBER : "has members via"
    PARTY ||--o{ CAMPAIGN : owns
    CAMPAIGN ||--|| MONITORED_BANK_ACCOUNT : "collects through"
    BANK ||--o{ MONITORED_BANK_ACCOUNT : hosts
    CAMPAIGN ||--o{ CAMPAIGN_PERIOD_HISTORY : "extended by"
    CAMPAIGN ||--o{ PROJECT : "split into"
    PROJECT ||--o{ BUDGET_REVISION : "revised by"
    CAMPAIGN ||--o{ PAYMENT_INTENT : "asked via"
    USER_ACCOUNT ||--o{ PAYMENT_INTENT : creates
    USER_ACCOUNT ||--o{ CAMPAIGN_REQUEST : proposes
    MONITORED_BANK_ACCOUNT ||--o{ BANK_TRANSACTION : records
    MONITORED_BANK_ACCOUNT |o--o{ BANK_TRANSACTION : "is counterparty of"
    PAYMENT_INTENT |o--o| BANK_TRANSACTION : "matched by"
    BANK_TRANSACTION |o--o| BANK_TRANSACTION : "paired with"
    BANK_TRANSACTION ||--o{ OUTFLOW_ALLOCATION : "explained by"
    PROJECT |o--o{ OUTFLOW_ALLOCATION : "funded by"
    BANK_TRANSACTION |o--o{ OUTFLOW_ALLOCATION : "refunded by"
    BANK_TRANSACTION ||--o{ EVIDENCE : "supported by"
    CAMPAIGN |o--o{ FLAG : "flagged by"
    PARTY |o--o{ FLAG : "flagged by"
```

`AUDIT_LOG` and `SYSTEM_CONFIG` stand alone (no relationships): the audit log is partitioned, so it cannot have foreign keys (D-012).

## 2. Entity catalog

| Entity | Purpose | Justified by |
|---|---|---|
| `party` | Supertype: anyone who can own a campaign | FR-M03, D-010 |
| `person` | Individual; holds encrypted identity data | FR-D05, BR-03 |
| `organization` | Charity organization | FR-M01, FR-X02 |
| `user_account` | Login credentials and system role | FR-D01, D-027 |
| `kyc_request` | Identity verification requests and decisions (history) | FR-D05, FR-X01, BR-04–06 |
| `org_member` | Person ↔ organization membership (M:N) | FR-M02, BR-07 |
| `campaign_request` | A campaign proposal from a user who is not yet verified; never holds money | FR-D06, D-040 |
| `campaign` | A call for donations: the unit of accountability | FR-M03, D-008 |
| `campaign_period_history` | Every deadline change with reason | FR-P05, BR-13 |
| `bank` | Bank lookup (BIN → name) | 3NF, VietQR needs the BIN |
| `monitored_bank_account` | The campaign's dedicated account (1:1) | D-001, BR-10, BR-11 |
| `project` | Sub-budget of a campaign | FR-M05, D-009 |
| `budget_revision` | Every budget change with reason | FR-P04, BR-17 |
| `payment_intent` | A donor's donation request with a ref code | FR-D02, BR-19–21 |
| `bank_transaction` | One bank transaction: facts + classification | FR-S01–S03, D-031 |
| `outflow_allocation` | How an outflow is split (project / overhead / refund) | FR-M07, BR-29–33 |
| `evidence` | Invoices, receipts, photos for an outflow | FR-M08, BR-34 |
| `flag` | Red flags on a campaign or an owner | §2.7 of requirements, BR-36–38 |
| `audit_log` | Change history of mutable tables | NFR-09, BR-43 |
| `system_config` | Red-flag thresholds | BR-39, FR-X05 |

## 3. Key modelling decisions

### 3.1 Specialization: party → person / organization (disjoint, total)
A campaign owner can be a person or an organization (an *exclusive arc*). Instead of two nullable FKs in `campaign`, both subtypes share the supertype's key.
- **Disjoint** (a party can't be both): `party` has `UNIQUE (party_id, party_type)`; each subtype stores a fixed `party_type` (`CHECK (party_type = 'PERSON')`) and references the supertype with a **composite FK** `(party_id, party_type)`. A person row can therefore only point at a party whose type is `PERSON` (BR-44).
- **Total** (every party is one of them): the creating procedure inserts the party and its subtype in one transaction.

### 3.2 Campaign ↔ monitored account (1:1) and no reuse
`monitored_bank_account.campaign_id` is `UNIQUE` (one account per campaign) and `(bank_bin, account_number)` is `UNIQUE` across the whole table, so an account can never serve a second campaign (BR-10). Ingestion uses the same key to find the campaign of an incoming bank event.

### 3.3 One `bank_transaction` table: facts and interpretation (D-031)
An earlier draft had `bank_event` (raw facts) and `ledger_entry` (copied amount and campaign plus a type), which duplicated data. Bank facts are never wrong; only our *interpretation* (which intent, which transfer pair) can be. So one row holds both:
- **facts** (account, bank txn id, direction, amount, content, counterparty, time): immutable (trigger);
- **interpretation** (`txn_type`, `intent_id`, `paired_txn_id`): correctable only by an auditor through a procedure, every change audited (BR-24).

The campaign is reached through `account_id` (1:1), so it isn't repeated in each row.

### 3.4 Counterparty: encrypted, plus an FK when it's a campaign
A donor's bank account number is personal data, so it is stored encrypted with a random IV (D-029), which makes it impossible to compare later. Transfer detection therefore happens **at ingestion**, on the plaintext: if the counterparty is a monitored account, its id is stored in `counterparty_account_id`. Monitored accounts are public anyway (they're printed on QR codes). Transfer checks then compare ids, not ciphertext (BR-27).

### 3.5 Outflow allocations and evidence (D-032)
One payment can cover several projects, so `outflow_allocation` splits an outflow into lines: `PROJECT_SPEND` (→ project), `OPERATING_COST`, or `REFUND` (→ the refunded incoming transaction). This is an M:N between outflows and projects with an attribute (amount). Evidence is a separate child table (1NF: many documents per outflow).

Allocations may total **less** than the outflow while the owner is still filling them in; the database only forbids exceeding it. An outflow is *fully explained* when allocations = amount and ≥ 1 evidence exists; otherwise, after N days it is flagged (BR-30).

### 3.6 Derived, not stored (3NF)
| Value | Derived from |
|---|---|
| Campaign received / disbursed / refunded / held | sums over `bank_transaction` and `outflow_allocation` |
| Campaign phase (collecting, disbursing, overdue) | dates vs today; only manual states are stored in `status` |
| Project current budget | latest `budget_revision`, else `original_budget` |
| Intent matched / expired | a transaction references it / `expires_at < now` |
| Authorized person | latest decided `kyc_request` is `APPROVED` |
| Org manager | `org_member.member_role = 'MANAGER'` |

If performance later requires caching any of these (A6), it will be documented as a deliberate denormalization.

### 3.7 Partial uniqueness with generated columns
MySQL has no `UNIQUE … WHERE` index. Two rules need one:
- at most one **pending** KYC request per person (BR-04): `pending_person_id = IF(status='PENDING', person_party_id, NULL)` + `UNIQUE`;
- at most one **open** flag per target and type (BR-37): `open_key = IF(status='OPEN', CONCAT(flag_type, ':', target), NULL)` + `UNIQUE`.

This works because a `UNIQUE` index allows any number of NULLs.

### 3.8 History tables instead of overwriting
`campaign_period_history`, `budget_revision`, `kyc_request` and `audit_log` are append-only. The current value lives in the main row (`campaign` dates) or is derived (current budget, KYC status); the history is the public record of every change.

### 3.9 Partitioning constraint
InnoDB partitioned tables cannot have or be referenced by foreign keys, and the partition column must be in every unique key. Only `audit_log` (no FKs; PK `(log_id, changed_at)`) is designed for partitioning by year; the core money tables keep their FKs (D-012).

### 3.10 Ternary relationships: checked and resolved
The model has **no unresolved ternary relationship**. Every place where three entities meet was checked. In each case, functional dependencies split it into binary relationships, or an associative entity resolves it. A three-key table would only store something twice and could then contradict itself.

| Where three entities meet | Resolved as | Why it is not a true ternary |
|---|---|---|
| Donor · Campaign · Bank transaction (a donation) | `payment_intent` (donor M:N campaign, with ref code and expiry) + `bank_transaction.intent_id` (1:1) | `txn → account → campaign` and `intent → donor, campaign`. A `(donor, campaign, txn)` table would repeat the campaign, and the copy could disagree with the account's campaign. |
| Outflow · Project · Refunded donation | associative entity `outflow_allocation` with an **exclusive arc** (project *or* refunded txn, CHECK BR-31) | Two binary M:N relationships share one table; a row never links all three. |
| Person · Organization · Role | junction `org_member`, role as an attribute | One role per person per organization: `{org, person} → role`. This would only be ternary if a person could hold several roles in one organization. |
| Campaign A · Campaign B · Transaction (a transfer) | `account_id` + `counterparty_account_id` FKs, and the `paired_txn_id` self-reference | Each row has one account and one counterparty; the pair links two rows. |

Full FD argument: [normalization.md §6](normalization.md).

## 4. Scenario walkthroughs

Each scenario must be storable with the tables above. ✓ = where the data lands.

**S1 — Donation with ref code**
1. Donor (`user_account`) creates a `payment_intent` for an `ACTIVE` campaign ✓
2. Pays; the bank feed delivers the event → `bank_transaction` (`direction = IN`, `txn_type = DONATION`, `intent_id` set) ✓
3. The same event is delivered again → rejected by `UNIQUE (account_id, bank_txn_id)` ✓
4. Public statement shows it, "Anonymous" if `payment_intent.is_anonymous` ✓

**S2 — Outflow explained across two projects**
1. Bank feed: `bank_transaction` (`OUT`, `OUTFLOW`, 50,000,000) ✓
2. Owner adds `outflow_allocation` rows: 30M → project A, 20M → project B ✓
3. Owner adds two `evidence` rows (invoice no. HD-0012, delivery photo) ✓
4. Allocations = amount and evidence exists → fully explained; no flag ✓

**S3 — Refund**
1. Bank feed: `bank_transaction` (`OUT`, `OUTFLOW`, 200,000) to the donor's account ✓
2. Owner adds an `outflow_allocation` (`REFUND`, `refunded_txn_id` = the original donation) ✓
3. Trigger checks total refunds ≤ the donation amount (BR-33) ✓

**S4 — Transfer between campaigns A → B**
1. Bank feed for A: `OUT`, counterparty = B's monitored account → `TRANSFER_OUT`, `counterparty_account_id` = B's account ✓
2. Bank feed for B: `IN`, counterparty = A's account → `TRANSFER_IN`; the second half to arrive sets `paired_txn_id` to the first ✓
3. If B's half never arrives, the unpaired `TRANSFER_OUT` raises `TRANSFER_MISMATCH` ✓

**S5 — Deadline extended and budget raised**
1. Owner extends the disbursement deadline → `campaign` dates updated + `campaign_period_history` row with reason ✓
2. Owner raises project A's budget → `budget_revision` row with reason ✓
3. Both visible on the public history timeline; too many extensions → `REPEATED_EXTENSION` ✓

**S6 — KYC and campaign creation**
1. Person submits `kyc_request` (`PENDING`); a second pending request is rejected by `UNIQUE (pending_person_id)` ✓
2. Admin approves → status `APPROVED`, `reviewed_by_user_id` set → person is authorized ✓
3. Person creates `campaign` (`DRAFT`) + `monitored_bank_account` in one transaction ✓
4. Admin verifies the account → campaign can become `ACTIVE` ✓

**S7 — Retention red flag (owner level)**
1. A KOL holds 90% of money across three campaigns, 30 days after their deadlines ✓ (derived from `bank_transaction` + `outflow_allocation`)
2. Detection inserts `flag` (`OWNER_HIGH_RETENTION`, `party_id` = the KOL) ✓; re-running doesn't duplicate (`open_key`) ✓
3. Auditor resolves it with a note → `status`, `resolved_by_user_id`, `resolution_note` ✓, change in `audit_log` ✓
