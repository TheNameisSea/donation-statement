# Normalization: Donation Statement

Task **A2** · Owner: Do Chi Hai · Reviewer: Pham Duy Phat

This document shows that every table of [`db/schema/01_tables.sql`](../../db/schema/01_tables.sql) is in **3NF** (and in fact BCNF), lists what is derived instead of stored, and explains how the ERD's M:N and ternary candidates were resolved. Column details: [data-dictionary.md](data-dictionary.md).

## 1. Method

For each table we list the **functional dependencies** (FDs) that hold in the business domain, then check:

- **1NF:** every column holds one atomic value; no repeating groups or lists.
- **2NF:** no non-key column depends on only *part* of a composite candidate key. Only tables with a composite key can fail this.
- **3NF:** no non-key column depends on another non-key column (no transitive dependency `key → A → B`).
- **BCNF:** the left side of every non-trivial FD is a candidate key.

Notation: `K → X` means "K determines X". `{...}` is a set of columns. "CK" = candidate key.

## 2. 1NF, everywhere

| Possible 1NF violation | How the schema avoids it |
|---|---|
| Several evidence files per outflow | Child table `evidence` (1:N), not a list column |
| One outflow split across several projects / refunds | Child table `outflow_allocation`, not columns `project1, project2, ...` |
| Several members per organization | Junction table `org_member` |
| Several period extensions / budget changes | History tables `campaign_period_history`, `budget_revision` |
| Bank name repeated as text | Lookup table `bank` keyed by BIN |
| Audit snapshots (`old_data`, `new_data` JSON) | Deliberate: a JSON snapshot is one atomic value for the log (it is never queried by field, never updated). Accepted exception, same as storing a document. |

All other columns are scalars (numbers, dates, short strings, ENUMs).

## 3. Per-table FDs and normal form

Surrogate keys (`*_id AUTO_INCREMENT`) determine every column of their row; that FD is not repeated below. The interesting part is the **other** candidate keys and the FDs that *could* cause trouble.

### Parties & identity

| Table | Candidate keys | FDs that matter | Normal form |
|---|---|---|---|
| `party` | `party_id`; also `{party_id, party_type}` (superkey, declared UNIQUE only as the target of the subtype FKs) | `party_id → party_type, display_name, created_at` | BCNF |
| `person` | `party_id`; `national_id_hash` (when not NULL) | `party_id → all`; `national_id_hash → party_id` (BR-03). `party_type` is constant `PERSON` (CHECK), kept only so the composite FK can enforce BR-44. | BCNF. `party_type` duplicates nothing *variable*: it can never differ from `party.party_type`, because the composite FK forbids it. |
| `organization` | `party_id`; `registration_no` | `registration_no → party_id` | BCNF |
| `user_account` | `user_id`; `person_party_id`; `email` | the three keys determine each other | BCNF (3 CKs, all FDs start from a CK) |
| `kyc_request` | `request_id`; `pending_person_id` (when not NULL) | `pending_person_id` is computed from `(status, person_party_id)`: a generated column, see §4 | BCNF |
| `org_member` | `{org_party_id, person_party_id}` | `{org, person} → member_role, added_at` | **2NF check:** `member_role` and `added_at` describe the *membership*, not the organization alone or the person alone, so they depend on the whole key. BCNF. |

**Why `person` and `user_account` are separate** (D-037): `user_account` holds login data and is 1:1 with `person`. Merging them would still be 3NF, but keeps identity documents next to credentials; the split is for security separation, not normalization.

### Campaigns & budgets

| Table | Candidate keys | FDs that matter | Normal form |
|---|---|---|---|
| `campaign` | `campaign_id` | `campaign_id → owner, title, dates, status, ...` | BCNF. **Not stored:** balance, totals, phase (collecting / disbursing / overdue), retention %: all derived (§5). |
| `campaign_period_history` | `history_id` | each row is one change event | BCNF. `old_*` values are *history*, not a copy of current data: `campaign` holds the current dates, history holds what they were. |
| `bank` | `bank_bin`; `short_name` | `bank_bin → short_name, full_name` | BCNF |
| `monitored_bank_account` | `account_id`; `campaign_id`; `{bank_bin, account_number}` | `campaign_id → account_id` (1:1, BR-10); `{bank_bin, account_number} → account_id` (never reused) | BCNF. **3NF example:** the bank's name is *not* stored here, because `bank_bin → short_name` would be a transitive dependency `account_id → bank_bin → short_name`. It lives in `bank`. |
| `project` | `project_id`; `{campaign_id, name}` | `{campaign_id, name} → project_id` | BCNF. **Not stored:** current budget (= latest revision), actual spend (= sum of allocations). |
| `budget_revision` | `revision_id` | one change event | BCNF |
| `campaign_request` | `request_id`; `{user_id, pending_title}` while pending | `request_id → user, title, description, target, organization name, registration no, document, status, review note, reviewer, reviewed at` | BCNF. The organization name and registration number are what the proposer *typed*, not a reference to `organization`: the organization may not exist on the platform yet, and the proposal is not a campaign (D-040). The reviewer and time depend only on the proposal (one decision per proposal, D-042). `pending_title` is a generated column (§4). |

### Money

| Table | Candidate keys | FDs that matter | Normal form |
|---|---|---|---|
| `payment_intent` | `intent_id`; `ref_code` | `ref_code → intent_id` | BCNF. **No status column** (D-035): "matched" = some transaction references it; "expired" = `expires_at < now`. Storing it would create an update anomaly (status vs. transactions disagreeing). |
| `bank_transaction` | `txn_id`; `{account_id, bank_txn_id}`; `intent_id` (when not NULL); `paired_txn_id` (when not NULL) | `{account_id, bank_txn_id} → all facts` (the bank's own key, BR-23) | BCNF. **3NF example:** no `campaign_id` column, because `account_id → campaign_id` already holds (1:1); storing it would be the transitive dependency `txn_id → account_id → campaign_id`. Likewise no donor column: `intent_id → donor_user_id`. |
| `outflow_allocation` | `allocation_id` | `allocation_id → txn_id, purpose, project_id, refunded_txn_id, amount, ...` | BCNF. `purpose` is not redundant with `project_id` / `refunded_txn_id`: an `OPERATING_COST` row has neither, so purpose can't be derived from them. The CHECK (BR-31) keeps the three consistent. |
| `evidence` | `evidence_id` | one document | BCNF |

**Why `bank_event` and `ledger_entry` were merged** (D-031): in the first design the bank event and the ledger entry were 1:1 and both stored the amount, direction and time. That is the same fact in two places (`event → amount` and `entry → event → amount`). One `bank_transaction` row with fact columns plus interpretation columns removes the duplication.

### Oversight

| Table | Candidate keys | FDs that matter | Normal form |
|---|---|---|---|
| `flag` | `flag_id`; `open_key` (when not NULL) | `open_key` is generated from `(flag_type, campaign_id, party_id, status)` | BCNF |
| `audit_log` | `{log_id, changed_at}` (PK incl. the partition column); `log_id` alone is unique in practice | append-only events | BCNF. `changed_at` is in the PK only because MySQL requires the partitioning column in every unique key (D-012). |
| `system_config` | `config_key` | `config_key → value, type, ...` | BCNF |

## 4. Generated columns are not redundancy

`kyc_request.pending_person_id` and `flag.open_key` are **STORED generated columns**: MySQL computes them from other columns of the same row and they can never be written directly, so they can't become inconsistent. They exist only to carry a UNIQUE index, which gives *partial uniqueness* ("at most one pending request per person", "at most one open flag per target and type") that MySQL has no other declarative way to express (it has no partial / filtered indexes). See erd.md §3.7.

## 5. Derived values (computed, never stored)

| Value | Computed from | Where |
|---|---|---|
| Campaign balance (held) | Σ IN − Σ OUT of its account's transactions | view (B4) |
| Total received / disbursed / refunded | Σ by `txn_type` and by allocation purpose | view (B4), formulas in member-a guide A5 |
| Campaign phase | `collect_*`, `disburse_deadline` vs today | view / function |
| Project current budget | latest `budget_revision.new_budget`, else `original_budget` | view |
| Project actual spend | Σ `PROJECT_SPEND` allocations | view |
| Outflow "fully explained" | Σ allocations = amount and ≥ 1 evidence (BR-30) | view `v_outflow_status` |
| Payment-intent matched / expired | referencing transaction / `expires_at` | view |
| Person authorized | latest decided `kyc_request` is APPROVED (BR-06) | function |
| Org manager | `org_member.member_role = 'MANAGER'` | function |
| Retention %, overhead % | from the sums above | red-flag procedure (A5) |

**Deliberate denormalization:** only the reporting summary table refreshed by the event scheduler (B4, `report_daily_campaign`). It is a cache for dashboards, rebuilt from `bank_transaction`, never edited by users, and never the source of truth. It is listed here so the choice is explicit.

## 6. M:N and ternary relationships

Every M:N relationship is resolved by an associative table, and **no relationship in the final model is ternary**. We checked each candidate where three entities meet; in every case FDs show the three-way relationship splits into binary ones without losing information, so a ternary table would only add redundancy (and the chance of contradicting itself).

| Candidate | Three entities | How it is resolved | Why it is not a true ternary |
|---|---|---|---|
| **Donation** | Donor (user) · Campaign · Bank transaction | `payment_intent` resolves donor M:N campaign (with its own attributes: ref code, expected amount, expiry); `bank_transaction.intent_id` links the payment to the intent (1:1) | `txn → account → campaign` and `intent → (donor, campaign)`. A table `(donor, campaign, txn)` would store the campaign twice and could disagree with the account's campaign. |
| **Outflow allocation** | Outflow · Project · Refunded donation | associative entity `outflow_allocation`, with an **exclusive arc**: each row points to a project *or* a refunded transaction, never both (CHECK BR-31) | It is two binary M:N relationships (outflow–project, outflow–donation) sharing one table, never all three at once. |
| **Organization membership** | Person · Organization · Role | junction `org_member` with `member_role` as an attribute | A person has exactly **one** role per organization (PK `{org, person}`), so `{org, person} → role`. It would be ternary only if one person could hold several roles in the same organization, which the rules don't allow. |
| **Inter-campaign transfer** | Campaign A · Campaign B · Transaction | `bank_transaction.account_id` + `counterparty_account_id` (two FKs to `monitored_bank_account`) and the `paired_txn_id` self-reference | Each transaction row has its own account and one counterparty: two binary relationships. The pair links the two rows (one per campaign). |
| **KYC review** | Person · Admin · Request | `kyc_request` is an entity with two FKs (applicant, reviewer) | The request is the thing being related; each FK is a binary 1:N. |

## 7. ENUMs vs lookup tables

Status and type sets (`txn_type`, `campaign.status`, `role`, `purpose`, `flag_type`, ...) are `ENUM`: they are fixed by the code, which branches on each value, and adding one needs a code change anyway. A lookup table would add joins without adding data. `bank` is the opposite case: banks have attributes (names) and the list changes without code changes, so it is a table. This is a modelling choice, not a normal-form issue: an ENUM column is still a single atomic value (1NF).
