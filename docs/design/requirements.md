# Requirements — Donation Statement

Task **A1** · Owner: Do Chi Hai · Reviewer: Pham Duy Phat
Related: [`../idea.md`](../idea.md) (narrative), [`erd.md`](erd.md) (ERD), [`../../DECISION.md`](../../DECISION.md) (decisions).

---

## 1. Scope

The system monitors charity money for campaigns run by individuals (KOLs, celebrities) and organizations in Vietnam. It **never holds money**: each campaign registers a dedicated bank account, and the platform records that account's incoming and outgoing transactions from the bank feed (mocked in the course demo). It provides a public, queryable statement and automatic red flags.

### Actors

| Actor | Who | How identified |
|---|---|---|
| Public | Anyone, not logged in | — |
| Donor | Any registered user | `user_account.role = USER` |
| Authorized person | A user whose identity (KYC) an admin approved | derived: latest decided KYC request = `APPROVED` (D-027) |
| Org manager | A user who manages an organization | derived: `org_member.member_role = MANAGER` |
| Auditor | Independent reviewer | `role = AUDITOR` |
| Admin | Platform operator | `role = ADMIN` |
| Bank feed | Bank notification service (mocked) | webhook secret; MySQL user `web_webhook` |

A single person can be a donor, an authorized person and an org manager at the same time.

---

## 2. Functional requirements

### 2.1 Public
| ID | Requirement |
|---|---|
| FR-P01 | As the public, I can list and search campaigns by title, owner, status and whether they have open red flags. |
| FR-P02 | I can open a campaign's **statement**: every incoming and outgoing transaction, with time, type, amount, donor display name (or "Anonymous") and the outflow's explanation. |
| FR-P03 | I can see each campaign's totals: target, received, disbursed, refunded, **held**, and its collection and disbursement deadlines. |
| FR-P04 | I can see each project's original budget, current budget, actual spending and its revision history. |
| FR-P05 | I can see the full history of a campaign's deadline extensions, with reasons. |
| FR-P06 | I can **look up a claimed donation** by ref code or donor display name and see whether it was confirmed by the bank, and for how much ("flex checker"). |
| FR-P07 | I can **trace** where a campaign's money went: transfers to other campaigns and spending by project. |
| FR-P08 | I can see open red flags on campaigns and owners. |
| FR-P09 | I can view statistics: daily / monthly / yearly inflow and outflow, rankings of campaigns and owners. |
| FR-P10 | I can export a campaign statement as CSV. |
| FR-P11 | I can donate without an account using a campaign's static QR; the donation appears as anonymous (D-030). |

### 2.2 Donor (registered user)
| ID | Requirement |
|---|---|
| FR-D01 | I can register with email and password, log in and log out. |
| FR-D02 | I can create a donation for an active campaign: choose amount and anonymity, receive a VietQR with a unique ref code. |
| FR-D03 | After I pay in my bank app, I see the donation confirmed automatically, at the amount the bank reports. |
| FR-D04 | I can see all my donations, including anonymous ones, with their confirmation status. |
| FR-D05 | I can submit a KYC request (national ID, phone, document link) to become an authorized person. |
| FR-D06 | Before I am verified, I can propose a campaign (title, description, target, optional organization and document link) and see the status of my proposals (D-040). |

### 2.3 Authorized person / org manager (campaign managers)
| ID | Requirement |
|---|---|
| FR-M01 | As an authorized person, I can create an organization; I become its first manager. |
| FR-M02 | As an org manager, I can add and remove members and managers (an organization always keeps at least one manager). |
| FR-M03 | As an authorized person or org manager, I can create a campaign (owned by me or my organization) with its dedicated bank account. |
| FR-M04 | I can edit a campaign's title and description; I can extend its collection end or disbursement deadline only with a reason, which is shown publicly. |
| FR-M05 | I can create, edit and delete projects (sub-budgets) of my campaign; deleting is only possible if nothing has been spent on it. |
| FR-M06 | I can change a project budget only with a reason; the old value is kept in history. |
| FR-M07 | I can explain each outgoing transaction by splitting it into allocations (project spending, operating cost, or refund of a specific incoming transaction). |
| FR-M08 | I can attach several evidence items (invoice, receipt, photo, contract) with document number and link to an outgoing transaction. |
| FR-M09 | I see my campaigns' unexplained outflows and open flags. |
| FR-M10 | I can close a campaign once it holds no money, or cancel it. |

### 2.4 Auditor
| ID | Requirement |
|---|---|
| FR-A01 | I can view all flags, filter them, and resolve or dismiss each with a note. |
| FR-A02 | I can view the audit log (who changed what, when, old and new values). |
| FR-A03 | I can correct a wrongly linked transaction (intent match or transfer pair); the correction is audit-logged and money facts never change. |

### 2.5 Admin
| ID | Requirement |
|---|---|
| FR-X01 | I can review KYC requests (seeing decrypted identity data), approve, reject, or later revoke them. |
| FR-X02 | I can verify organizations. |
| FR-X03 | I can verify a campaign's bank account, which allows the campaign to become active. |
| FR-X04 | I can list, search and filter users; lock, deactivate and change their role. |
| FR-X05 | I can edit red-flag thresholds in the system configuration. |
| FR-X06 | (Demo) I can use the bank simulator to send incoming and outgoing transactions to the webhook. |
| FR-X07 | I can approve or reject another user's campaign proposal (a rejection needs a note), reject an organization or bank-account verification with a reason, and delete a draft campaign; who decided and when is kept (D-042). |

### 2.6 System (automatic)
| ID | Requirement |
|---|---|
| FR-S01 | Record every bank transaction of a monitored account exactly once, even if the bank resends it. |
| FR-S02 | Classify each transaction: donation (matched ref code), anonymous income, transfer in/out (counterparty is another monitored account), or outflow. |
| FR-S03 | Pair the two halves of an inter-campaign transfer. |
| FR-S04 | Detect red flags periodically (§2.7) and never open duplicate flags. |
| FR-S05 | Refresh reporting summaries periodically. |
| FR-S06 | Log every change to mutable data in the audit log. |

### 2.7 Red flags
| Flag | Target | Raised when (thresholds in `system_config`) |
|---|---|---|
| `HIGH_RETENTION` | campaign | held / received > X% more than N days after `disburse_deadline` |
| `OWNER_HIGH_RETENTION` | owner party | the same, aggregated across all the owner's campaigns |
| `REPEATED_EXTENSION` | campaign | deadline extended more than K times |
| `UNEXPLAINED_OUTFLOW` | campaign | an outflow is not fully explained (allocations = amount and ≥ 1 evidence) N days after it occurred |
| `TRANSFER_MISMATCH` | campaign | a `TRANSFER_OUT` has no paired `TRANSFER_IN` after N days |
| `BUDGET_PATCHED` | campaign | a project budget was raised after spending already exceeded it |
| `HIGH_OVERHEAD` | campaign | operating cost > Y% of total outflow |
| `MONEY_AFTER_CLOSE` | campaign | money arrives at a `CLOSED` or `CANCELLED` campaign |

---

## 3. Non-functional requirements

| ID | Category | Requirement (measurable) |
|---|---|---|
| NFR-01 | Integrity | No MySQL account, including root via normal DML, can UPDATE money facts or DELETE any bank transaction or history row; attempts fail with an error. |
| NFR-02 | Integrity | Every business rule in §4 is enforced in the database (constraint, trigger or procedure), not only in the web app. |
| NFR-03 | Idempotency | Delivering the same bank event N times creates exactly one transaction. |
| NFR-04 | Privacy | National ID, phone and donor bank account numbers are unreadable in the tables without the key; only the admin KYC review decrypts. |
| NFR-05 | Privacy | No public page or public view reveals an anonymous donor's identity. |
| NFR-06 | Security | Each web role connects with its own MySQL user holding only EXECUTE on its procedures and SELECT on its views (no direct table writes). |
| NFR-07 | Security | All SQL is parameterized; SQL-injection test strings in every input are treated as data. |
| NFR-08 | Security | Passwords are stored salted and hashed; secrets (DB passwords, AES key, webhook secret) are never in the repository. |
| NFR-09 | Auditability | 100% of changes to mutable tables produce an audit-log row with old/new values, MySQL user and application user. |
| NFR-10 | Performance | With ≥ 1,000,000 transactions: a campaign statement page (50 rows) < 200 ms; monthly statistics for a year < 500 ms; flex-checker lookup < 100 ms (measured in A6). |
| NFR-11 | Performance | Webhook ingestion of one event < 100 ms. |
| NFR-12 | Reproducibility | One script (`db/build.sql`) rebuilds schema, logic, security and sample data on an empty MySQL 8.0.16+ server; running it twice gives the same result. |
| NFR-13 | Usability | Amounts are shown in VND format (`500.000 ₫`), dates as `dd/mm/yyyy` in UTC+7; Vietnamese text is stored and searched correctly (accent-insensitive search). |
| NFR-14 | Usability | Every business-rule violation shows the user a readable message, not a database error. |
| NFR-15 | Concurrency | Concurrent requests never break a business rule: each race in [concurrency.md](concurrency.md) (C-01 to C-17) is prevented by a named lock or constraint. Readers never block the webhook. A deadlock or lock timeout is retried, not shown as a failure (D-039). |

---

## 4. Business rules

Each rule states where it is enforced. "Procedure" means inside the stored procedure that performs the action (B1); "trigger" means B2; "grants" means B3.

### 4.1 Identity & access
| # | Rule | Enforced by |
|---|---|---|
| BR-01 | A person has at most one user account; every account belongs to exactly one person. | `UNIQUE` + `NOT NULL` FK |
| BR-02 | Email addresses are unique. | `UNIQUE` |
| BR-03 | A national ID belongs to at most one person. | `UNIQUE` on `national_id_hash` |
| BR-04 | A person has at most one `PENDING` KYC request at a time. | `UNIQUE` on generated column `pending_person_id` |
| BR-05 | KYC requests and organizations are verified only by an admin; an admin cannot decide their own KYC request. | procedure |
| BR-06 | A person is *authorized* when their latest decided KYC request is `APPROVED`; an admin can later `REVOKE` it. | derived (function / view) |
| BR-07 | An organization always has at least one manager. | procedure |
| BR-44 | Every party is exactly one of person or organization, matching its `party_type`. | composite FK `(party_id, party_type)` + `CHECK` on subtype |

### 4.2 Campaigns
| # | Rule | Enforced by |
|---|---|---|
| BR-08 | A campaign's owner is an authorized person or a verified organization. | procedure |
| BR-09 | `collect_start ≤ collect_end ≤ disburse_deadline`. | `CHECK` |
| BR-10 | Each campaign has exactly one monitored bank account; an account (`bank_bin`, `account_number`) is never reused by another campaign. | `UNIQUE (campaign_id)`, `UNIQUE (bank_bin, account_number)`, both rows created in one transaction |
| BR-11 | A campaign becomes `ACTIVE` only after an admin has verified its bank account. | procedure |
| BR-12 | Status only moves forward: `DRAFT → ACTIVE → CLOSED`; `DRAFT` or `ACTIVE → CANCELLED`. | trigger (compares OLD/NEW) |
| BR-13 | Collection end and disbursement deadline change only through the extension procedure; each change is recorded with a reason; a date cannot be moved into the past. | procedure + append-only history |
| BR-14 | A campaign can be `CLOSED` only when its held balance is 0. | procedure |
| BR-15 | Only a `DRAFT` campaign with no transactions or intents can be deleted; others are closed or cancelled. | procedure + FK `RESTRICT` |

### 4.3 Projects & budgets
| # | Rule | Enforced by |
|---|---|---|
| BR-16 | A project belongs to one campaign; its budget is > 0; project names are unique within a campaign. | FK + `CHECK` + `UNIQUE` |
| BR-17 | Budget changes create an append-only revision with a mandatory reason. | procedure + trigger |
| BR-18 | A project that has allocations cannot be deleted. | FK `RESTRICT` |

### 4.4 Donations & bank transactions
| # | Rule | Enforced by |
|---|---|---|
| BR-19 | Payment intents are created only for `ACTIVE` campaigns during the collection period, by logged-in donors; amount > 0. | procedure + `CHECK` |
| BR-20 | Ref codes are unique; an intent is matched by at most one transaction. | `UNIQUE (ref_code)`, `UNIQUE (intent_id)` on `bank_transaction` |
| BR-21 | A transaction matches an intent only if it is incoming, to the intent's campaign, and occurred before the intent expired; it is recorded at the bank amount. A late or unmatched payment is `ANONYMOUS_IN`. | procedure |
| BR-22 | Bank transactions are created only by the bank-ingestion procedure. | grants (only `web_webhook` may execute it) |
| BR-23 | `(account_id, bank_txn_id)` is unique; repeated deliveries are ignored. | `UNIQUE` |
| BR-24 | Fact columns (account, bank txn id, direction, amount, content, counterparty, time) are never updated and no transaction is ever deleted. Only the interpretation may be corrected: `intent_id` together with `txn_type` (`DONATION` ↔ `ANONYMOUS_IN`, keeping BR-26), and `paired_txn_id`. Corrections are made only by an auditor, and every correction is audited. | trigger + procedure |
| BR-25 | The type matches the direction: IN → `DONATION`, `ANONYMOUS_IN`, `TRANSFER_IN`; OUT → `OUTFLOW`, `TRANSFER_OUT`. | `CHECK` |
| BR-26 | A transaction is a `DONATION` if and only if it references an intent. | `CHECK` |
| BR-27 | A transaction is a transfer if and only if its counterparty is another monitored account. A transfer pair is one `TRANSFER_OUT` and one `TRANSFER_IN` with the same amount, on different campaigns, each side's counterparty being the other's account; a transaction is in at most one pair. | `CHECK` + `UNIQUE (paired_txn_id)` + trigger |
| BR-28 | Money arriving at a `CLOSED` or `CANCELLED` campaign is still recorded and raises `MONEY_AFTER_CLOSE`. | procedure + flag |

### 4.5 Outflow explanations
| # | Rule | Enforced by |
|---|---|---|
| BR-29 | Allocations attach only to `OUTFLOW` transactions. | trigger |
| BR-30 | The allocations of an outflow total **at most** its amount. An outflow is *fully explained* when they equal the amount and it has ≥ 1 evidence item. | trigger (≤) + derived view |
| BR-31 | Purpose fields: `PROJECT_SPEND` needs `project_id` and no `refunded_txn_id`; `OPERATING_COST` needs neither; `REFUND` needs `refunded_txn_id` and no `project_id`. | `CHECK` |
| BR-32 | A project allocation's project belongs to the same campaign as the outflow. | trigger |
| BR-33 | A refund points to a `DONATION` or `ANONYMOUS_IN` of the same campaign; total refunds of a transaction ≤ its amount. | trigger |
| BR-34 | Evidence belongs to exactly one outflow; an outflow may have many evidence items. | FK |
| BR-35 | Only the campaign's managers allocate or attach evidence; every edit is audited. | procedure + audit trigger |

### 4.6 Flags, privacy, audit
| # | Rule | Enforced by |
|---|---|---|
| BR-36 | A flag targets exactly one campaign or one owner party. | `CHECK` |
| BR-37 | At most one `OPEN` flag per (target, type). | `UNIQUE` on generated column `open_key` |
| BR-38 | Only auditors resolve or dismiss flags, with a note; flags are never deleted. | procedure + trigger |
| BR-39 | Flag thresholds come from `system_config`. | procedure |
| BR-40 | Anonymous donors are never named in public data. | views |
| BR-41 | Sensitive fields are stored encrypted and decrypted only in the admin KYC review. | functions + grants |
| BR-42 | Application MySQL accounts have no direct table writes. | grants |
| BR-43 | Every change to mutable tables is audit-logged; the audit log is append-only. | triggers |

---

## 5. Assumptions and out of scope

- The bank feed is simulated; the payload format is ours (defined in B0), modelled on SePay/Casso.
- Money sent to accounts that are not monitored is invisible to the platform.
- Evidence is a link to a file hosted elsewhere; the platform does not store files.
- Whether goods were really delivered is not verified; evidence makes the claim checkable.
- KYC is an admin approval of submitted data, not a legal identity check.
- Amounts are VND only.
