# Data dictionary: Donation Statement

Task **A2** · Owner: Do Chi Hai · Reviewer: Pham Duy Phat

Every table and column of the schema in [`db/schema/01_tables.sql`](../../db/schema/01_tables.sql) and [`03_campaign_request.sql`](../../db/schema/03_campaign_request.sql). Types, nullability, defaults and keys are **generated from the built database** (`information_schema`), so they match the DDL exactly; CHECK constraints are quoted from the DDL. Diagram: [erd.md](erd.md). Normal-form argument: [normalization.md](normalization.md). Business rules (BR-xx): [requirements.md](requirements.md).

## Conventions

- **Keys:** every surrogate key is `BIGINT UNSIGNED AUTO_INCREMENT`. FK columns have the same type as the key they reference.
- **Money:** `DECIMAL(15,0)` VND, always positive; direction comes from the row's type (D-005).
- **Time:** `DATETIME` in Vietnam time (`time_zone = '+07:00'`); `audit_log` uses `DATETIME(3)`.
- **ON DELETE:** every FK uses the default, `RESTRICT`. Nothing is ever cascade-deleted; financial and history rows are never deleted at all (BR-24, triggers).
- **ENUM vs lookup table:** fixed, code-defined value sets (`txn_type`, `status`, `role`, ...) are `ENUM`, because the code branches on each value and adding one needs a code change anyway. Banks are a lookup table (`bank`), because they are data: they have attributes and the list grows without code changes.
- **Rules not in this file:** CHECK can't read other rows or `NOW()`, so cross-row rules (BR-12, BR-24, BR-29, BR-30, BR-32, BR-33, ...) are triggers or procedures (B1/B2); see the *Enforced by* column of requirements.md §4.

Key column: **PK** primary key · **FK → t** foreign key to table t · **UQ** unique (alone or with the columns listed). Generated columns are marked *generated*.

## Contents

- **Parties & identity:** [`party`](#party) · [`person`](#person) · [`organization`](#organization) · [`user_account`](#user_account) · [`kyc_request`](#kyc_request) · [`org_member`](#org_member)
- **Campaigns & budgets:** [`campaign`](#campaign) · [`campaign_period_history`](#campaign_period_history) · [`bank`](#bank) · [`monitored_bank_account`](#monitored_bank_account) · [`project`](#project) · [`budget_revision`](#budget_revision) · [`campaign_request`](#campaign_request)
- **Money:** [`payment_intent`](#payment_intent) · [`bank_transaction`](#bank_transaction) · [`outflow_allocation`](#outflow_allocation) · [`evidence`](#evidence)
- **Oversight:** [`flag`](#flag) · [`audit_log`](#audit_log) · [`system_config`](#system_config)

## Parties & identity

### party

Supertype of everyone who can own a campaign (D-010). One row per person or organization.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `party_id` | BIGINT UNSIGNED | NO | auto | PK, UQ (party_id, party_type) | Surrogate key |
| `party_type` | ENUM('PERSON', 'ORGANIZATION') | NO |  | UQ (party_id, party_type) | Which subtype table holds the details |
| `display_name` | VARCHAR(150) | NO |  |  | Public name shown on campaigns |
| `created_at` | DATETIME | NO | now |  | When the party was registered |

**Checks**

- `chk_party_display_name`: `CHAR_LENGTH(TRIM(display_name)) > 0`

### person

Subtype of `party` for natural persons. Sensitive fields are filled when the person submits KYC.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `party_id` | BIGINT UNSIGNED | NO |  | FK → party, PK | Same key as the party row |
| `party_type` | ENUM('PERSON', 'ORGANIZATION') | NO | `PERSON` | FK → party | Always PERSON; part of the subtype FK |
| `full_name` | VARCHAR(150) | NO |  |  | Legal name |
| `date_of_birth` | DATE | YES |  |  | From the ID document |
| `phone_enc` | VARBINARY(80) | YES |  |  | Phone, AES-256-CBC with IV prepended (D-029) |
| `national_id_enc` | VARBINARY(80) | YES |  |  | National ID (CCCD), encrypted like phone |
| `national_id_hash` | CHAR(64) | YES |  | UQ | Keyed SHA-256 of the normalized ID; lets UNIQUE work on an encrypted value |

**Checks**

- `chk_person_type`: `party_type = 'PERSON'` (BR-44)
- `chk_person_id_pair`: `(national_id_enc IS NULL) = (national_id_hash IS NULL)`

### organization

Subtype of `party` for charities, companies and clubs. Must be verified by an admin before it can own a campaign (BR-05, BR-08).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `party_id` | BIGINT UNSIGNED | NO |  | FK → party, PK | Same key as the party row |
| `party_type` | ENUM('PERSON', 'ORGANIZATION') | NO | `ORGANIZATION` | FK → party | Always ORGANIZATION; part of the subtype FK |
| `legal_name` | VARCHAR(200) | NO |  |  | Registered name |
| `registration_no` | VARCHAR(50) | NO |  | UQ | Business / charity registration number |
| `address` | VARCHAR(300) | YES |  |  | Registered address |
| `contact_email` | VARCHAR(254) | YES |  |  | Public contact |
| `created_by_user_id` | BIGINT UNSIGNED | NO |  | FK → user_account | User who registered the organization (becomes its first manager) |
| `verified_by_user_id` | BIGINT UNSIGNED | YES |  | FK → user_account | Admin who verified it; NULL = not verified |
| `verified_at` | DATETIME | YES |  |  | When it was verified |
| `rejection_reason` | VARCHAR(500) | YES |  |  | Admin's reason for refusing verification, shown to its managers; cleared when verified (D-042) |

**Checks**

- `chk_organization_type`: `party_type = 'ORGANIZATION'` (BR-44)
- `chk_organization_verified`: `(verified_by_user_id IS NULL) = (verified_at IS NULL)`
- `chk_organization_rejection`: `verified_at IS NULL OR rejection_reason IS NULL` (D-042)
- `chk_organization_email`: `contact_email IS NULL OR contact_email LIKE '_%@_%._%'`

### user_account

Login of a person. Holds only the system role; "authorized" and "org manager" are derived (D-027).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `user_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `person_party_id` | BIGINT UNSIGNED | NO |  | FK → person, UQ | The person this login belongs to |
| `email` | VARCHAR(254) | NO |  | UQ | Login name |
| `password_salt` | CHAR(32) | NO |  |  | Random 16-byte salt, hex |
| `password_hash` | CHAR(64) | NO |  |  | SHA2(salt + password, 256), hex |
| `role` | ENUM('USER', 'AUDITOR', 'ADMIN') | NO | `USER` |  | System role (D-027) |
| `status` | ENUM('ACTIVE', 'LOCKED', 'DEACTIVATED') | NO | `ACTIVE` |  | LOCKED / DEACTIVATED users cannot log in |
| `created_at` | DATETIME | NO | now |  | Sign-up time |
| `last_login_at` | DATETIME | YES |  |  | Last successful login |

**Checks**

- `chk_user_account_email`: `email LIKE '_%@_%._%'`
- `chk_user_account_hash`: `REGEXP_LIKE(password_hash, '^[0-9a-f]{64}$', 'c')`

### kyc_request

History of identity-verification requests (D-033). A person is authorized when the latest decided request is APPROVED (BR-06).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `request_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `person_party_id` | BIGINT UNSIGNED | NO |  | FK → person | Person asking to be verified |
| `document_url` | VARCHAR(500) | NO |  |  | Link to the uploaded ID images |
| `submitted_at` | DATETIME | NO | now |  | Submission time |
| `status` | ENUM('PENDING', 'APPROVED', 'REJECTED', 'REVOKED') | NO | `PENDING` |  | PENDING until an admin decides; APPROVED can later become REVOKED |
| `reviewed_by_user_id` | BIGINT UNSIGNED | YES |  | FK → user_account | Admin who decided |
| `reviewed_at` | DATETIME | YES |  |  | When it was decided |
| `review_note` | VARCHAR(500) | YES |  |  | Reason for rejection / revocation |
| `pending_person_id` | BIGINT UNSIGNED | YES | *generated* | UQ | Generated (STORED): person_party_id while PENDING, else NULL |

**Checks**

- `chk_kyc_request_review`: `(status = 'PENDING') = (reviewed_at IS NULL)`
- `chk_kyc_request_reviewer`: `(reviewed_at IS NULL) = (reviewed_by_user_id IS NULL)`
- `chk_kyc_request_order`: `reviewed_at IS NULL OR reviewed_at >= submitted_at`

### org_member

Junction table resolving person M:N organization, with the member's role.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `org_party_id` | BIGINT UNSIGNED | NO |  | FK → organization, PK (org_party_id, person_party_id) | The organization |
| `person_party_id` | BIGINT UNSIGNED | NO |  | FK → person, PK (org_party_id, person_party_id) | The member |
| `member_role` | ENUM('MANAGER', 'MEMBER') | NO | `MEMBER` |  | MANAGER can manage the organization's campaigns |
| `added_at` | DATETIME | NO | now |  | When the member joined |

## Campaigns & budgets

### campaign

A fundraising campaign with a fixed collection period and disbursement deadline. Phase (collecting / disbursing / overdue) is derived from the dates.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `campaign_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `owner_party_id` | BIGINT UNSIGNED | NO |  | FK → party | Person or organization that owns the campaign |
| `title` | VARCHAR(200) | NO |  |  | Public title |
| `description` | TEXT | YES |  |  | Public description |
| `target_amount` | DECIMAL(15,0) | YES |  |  | Fundraising goal in VND; NULL = none |
| `collect_start` | DATE | NO |  |  | First day donations are accepted |
| `collect_end` | DATE | NO |  |  | Last day donations are accepted |
| `disburse_deadline` | DATE | NO |  |  | Date by which money must be spent; retention is measured after it |
| `status` | ENUM('DRAFT', 'ACTIVE', 'CLOSED', 'CANCELLED') | NO | `DRAFT` |  | Forward-only lifecycle (BR-12, trigger) |
| `created_by_user_id` | BIGINT UNSIGNED | NO |  | FK → user_account | User who created it |
| `created_at` | DATETIME | NO | now |  | Creation time |
| `activated_at` | DATETIME | YES |  |  | When it went ACTIVE |
| `closed_at` | DATETIME | YES |  |  | When it was CLOSED or CANCELLED |

**Checks**

- `chk_campaign_title`: `CHAR_LENGTH(TRIM(title)) > 0`
- `chk_campaign_target`: `target_amount IS NULL OR target_amount > 0`
- `chk_campaign_dates`: `collect_start <= collect_end AND collect_end <= disburse_deadline` (BR-09)
- `chk_campaign_activated`: `(status <> 'DRAFT' OR activated_at IS NULL) AND (status NOT IN ('ACTIVE','CLOSED') OR activated_at IS NOT NULL)`
- `chk_campaign_closed`: `(closed_at IS NOT NULL) = (status IN ('CLOSED','CANCELLED'))`

### campaign_period_history

Append-only log of every change to `collect_end` / `disburse_deadline` (D-014, BR-13). Current dates live in `campaign`.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `history_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `campaign_id` | BIGINT UNSIGNED | NO |  | FK → campaign | Campaign whose dates changed |
| `old_collect_end` | DATE | NO |  |  | Value before the change |
| `new_collect_end` | DATE | NO |  |  | Value after the change |
| `old_disburse_deadline` | DATE | NO |  |  | Value before the change |
| `new_disburse_deadline` | DATE | NO |  |  | Value after the change |
| `reason` | VARCHAR(500) | NO |  |  | Why the period was extended (shown publicly) |
| `changed_by_user_id` | BIGINT UNSIGNED | NO |  | FK → user_account | Manager who extended it |
| `changed_at` | DATETIME | NO | now |  | When |

**Checks**

- `chk_campaign_period_history_order`: `new_collect_end <= new_disburse_deadline`
- `chk_campaign_period_history_change`: `new_collect_end <> old_collect_end OR new_disburse_deadline <> old_disburse_deadline`
- `chk_campaign_period_history_reason`: `CHAR_LENGTH(TRIM(reason)) > 0` (BR-13)

### bank

Lookup of Vietnamese banks by NAPAS BIN (used by VietQR). Keeps bank names out of account and transaction rows (3NF).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `bank_bin` | CHAR(6) | NO |  | PK | NAPAS BIN, e.g. 970422 |
| `short_name` | VARCHAR(30) | NO |  | UQ | e.g. MBBank |
| `full_name` | VARCHAR(200) | NO |  |  | Legal bank name |

**Checks**

- `chk_bank_bin`: `REGEXP_LIKE(bank_bin, '^[0-9]{6}$')`

### monitored_bank_account

The dedicated public bank account of one campaign (D-001). Verified by an admin before the campaign is activated (BR-11).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `account_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `campaign_id` | BIGINT UNSIGNED | NO |  | FK → campaign, UQ | The campaign it belongs to (1:1) |
| `bank_bin` | CHAR(6) | NO |  | FK → bank, UQ (bank_bin, account_number) | Bank of the account |
| `account_number` | VARCHAR(20) | NO |  | UQ (bank_bin, account_number) | Account number (public) |
| `holder_name` | VARCHAR(150) | NO |  |  | Account holder as printed by the bank |
| `verified_by_user_id` | BIGINT UNSIGNED | YES |  | FK → user_account | Admin who checked the account belongs to the campaign |
| `verified_at` | DATETIME | YES |  |  | When it was verified |
| `rejection_reason` | VARCHAR(500) | YES |  |  | Admin's reason for refusing the account, shown to the campaign's managers; cleared when verified (D-042) |

**Checks**

- `chk_monitored_bank_account_number`: `REGEXP_LIKE(account_number, '^[0-9A-Z]{6,20}$', 'c')`
- `chk_monitored_bank_account_verified`: `(verified_by_user_id IS NULL) = (verified_at IS NULL)`
- `chk_monitored_bank_account_rejection`: `verified_at IS NULL OR rejection_reason IS NULL` (D-042)

### project

A sub-budget of a campaign (D-009). Current budget = latest `budget_revision.new_budget`, else `original_budget`.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `project_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `campaign_id` | BIGINT UNSIGNED | NO |  | FK → campaign, UQ (campaign_id, name) | Campaign the sub-budget belongs to |
| `name` | VARCHAR(200) | NO |  | UQ (campaign_id, name) | Project name |
| `description` | TEXT | YES |  |  | What the money is for |
| `original_budget` | DECIMAL(15,0) | NO |  |  | Budget when created; later changes are in budget_revision |
| `status` | ENUM('PLANNED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED') | NO | `PLANNED` |  | Progress of the project |
| `created_at` | DATETIME | NO | now |  | Creation time |

**Checks**

- `chk_project_budget`: `original_budget > 0`
- `chk_project_name`: `CHAR_LENGTH(TRIM(name)) > 0`

### budget_revision

Append-only log of project budget changes with a mandatory reason (D-017, BR-17).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `revision_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `project_id` | BIGINT UNSIGNED | NO |  | FK → project | Project whose budget changed |
| `old_budget` | DECIMAL(15,0) | NO |  |  | Budget before |
| `new_budget` | DECIMAL(15,0) | NO |  |  | Budget after |
| `reason` | VARCHAR(500) | NO |  |  | Why (shown publicly) |
| `revised_by_user_id` | BIGINT UNSIGNED | NO |  | FK → user_account | Manager who changed it |
| `revised_at` | DATETIME | NO | now |  | When |

**Checks**

- `chk_budget_revision_amounts`: `old_budget > 0 AND new_budget > 0 AND new_budget <> old_budget`
- `chk_budget_revision_reason`: `CHAR_LENGTH(TRIM(reason)) > 0` (BR-17)

### campaign_request

A campaign proposal from any active user, before KYC, organization verification or a bank account exist (D-040). It is not a campaign: no money, no public view. An admin approves or rejects it; the decision, reviewer and time are kept and audited (D-042). Defined in [`db/schema/03_campaign_request.sql`](../../db/schema/03_campaign_request.sql).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `request_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `user_id` | BIGINT UNSIGNED | NO |  | FK → user_account, UQ (user_id, pending_title) | Who proposes it |
| `title` | VARCHAR(200) | NO |  |  | Proposed campaign title |
| `description` | TEXT | NO |  |  | Proposed description |
| `target_amount` | DECIMAL(15,0) | NO |  |  | Proposed goal in VND |
| `organization_name` | VARCHAR(200) | YES |  |  | Organization the proposal is for, as typed (it may not be on the platform yet) |
| `registration_no` | VARCHAR(50) | YES |  |  | That organization's registration number |
| `document_url` | VARCHAR(500) | YES |  |  | Link to a supporting document |
| `review_note` | VARCHAR(500) | YES |  |  | Admin's note; required when REJECTED |
| `status` | ENUM('PENDING', 'APPROVED', 'REJECTED') | NO | `PENDING` |  | Review state (D-042) |
| `submitted_at` | DATETIME | NO | now |  | When it was submitted |
| `reviewed_by_user_id` | BIGINT UNSIGNED | YES |  | FK → user_account | Admin who decided; NULL while PENDING |
| `reviewed_at` | DATETIME | YES |  |  | When it was decided |
| `pending_title` | VARCHAR(200) | YES |  | UQ (user_id, pending_title) | *generated* (stored): `title` while PENDING, else NULL, so a user can't submit the same title twice while it is pending |

**Checks**

- `chk_campaign_request_title`: `CHAR_LENGTH(TRIM(title)) > 0`
- `chk_campaign_request_target`: `target_amount > 0`
- `chk_campaign_request_org`: `(organization_name IS NULL) = (registration_no IS NULL)`
- `chk_campaign_request_url`: `document_url IS NULL OR document_url LIKE 'http://%' OR document_url LIKE 'https://%'`
- `chk_campaign_request_review`: `(status = 'PENDING') = (reviewed_by_user_id IS NULL) AND (status = 'PENDING') = (reviewed_at IS NULL)` (D-042)
- `chk_campaign_request_not_self`: `reviewed_by_user_id IS NULL OR reviewed_by_user_id <> user_id` (D-042)
- `chk_campaign_request_review_after`: `reviewed_at IS NULL OR reviewed_at >= submitted_at`
- `chk_campaign_request_reject_note`: `status <> 'REJECTED' OR review_note IS NOT NULL`

## Money

### payment_intent

A donor's request to donate: a unique ref code embedded in the VietQR content. No status: matched = referenced by a transaction, expired = `expires_at < now` (D-035).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `intent_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `ref_code` | CHAR(10) | NO |  | UQ | Code the donor puts in the transfer message |
| `campaign_id` | BIGINT UNSIGNED | NO |  | FK → campaign | Campaign being donated to |
| `donor_user_id` | BIGINT UNSIGNED | NO |  | FK → user_account | Logged-in donor |
| `expected_amount` | DECIMAL(15,0) | NO |  |  | Amount the donor said they would send |
| `is_anonymous` | BOOLEAN | NO | FALSE |  | Hide the donor's name publicly (BR-40) |
| `created_at` | DATETIME | NO | now |  | When the QR was generated |
| `expires_at` | DATETIME | NO |  |  | After this, a payment no longer matches (BR-21) |

**Checks**

- `chk_payment_intent_ref_code`: `REGEXP_LIKE(ref_code, '^DN[0-9A-F]{8}$', 'c')`
- `chk_payment_intent_amount`: `expected_amount > 0` (BR-19)
- `chk_payment_intent_expiry`: `expires_at > created_at`

### bank_transaction

One bank-reported movement on a monitored account, plus our classification (D-031). Facts are immutable; only the interpretation (`intent_id`/`txn_type`, `paired_txn_id`) is correctable by an auditor (BR-24).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `txn_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `account_id` | BIGINT UNSIGNED | NO |  | FK → monitored_bank_account, UQ (account_id, bank_txn_id) | Monitored account (and so the campaign) |
| `bank_txn_id` | VARCHAR(64) | NO |  | UQ (account_id, bank_txn_id) | The bank's own transaction id; the idempotency key |
| `direction` | ENUM('IN', 'OUT') | NO |  |  | Money in or out |
| `amount` | DECIMAL(15,0) | NO |  |  | VND as reported by the bank, always positive |
| `content` | VARCHAR(500) | YES |  |  | Transfer message as received |
| `counterparty_bank_bin` | CHAR(6) | YES |  | FK → bank | Other side's bank |
| `counterparty_account_enc` | VARBINARY(80) | YES |  |  | Other side's account number, encrypted |
| `counterparty_name` | VARCHAR(150) | YES |  |  | Other side's name as reported by the bank |
| `counterparty_account_id` | BIGINT UNSIGNED | YES |  | FK → monitored_bank_account | Set when the other side is another monitored account (= a transfer) |
| `occurred_at` | DATETIME | NO |  |  | When the bank says it happened |
| `received_at` | DATETIME | NO | now |  | When we ingested it |
| `txn_type` | ENUM('DONATION', 'ANONYMOUS_IN', 'TRANSFER_IN', 'OUTFLOW', 'TRANSFER_OUT') | NO |  |  | Our classification (see idea.md §3.4) |
| `intent_id` | BIGINT UNSIGNED | YES |  | FK → payment_intent, UQ | Intent this donation matched |
| `paired_txn_id` | BIGINT UNSIGNED | YES |  | FK → bank_transaction, UQ | Other half of a transfer; set on the half that arrives second |

**Checks**

- `chk_bank_transaction_amount`: `amount > 0`
- `chk_bank_transaction_type_dir`: `(direction = 'IN' AND txn_type IN ('DONATION','ANONYMOUS_IN','TRANSFER_IN')) OR (direction = 'OUT' AND txn_type IN ('OUTFLOW','TRANSFER_OUT'))` (BR-25)
- `chk_bank_transaction_donation`: `(txn_type = 'DONATION') = (intent_id IS NOT NULL)` (BR-26)
- `chk_bank_transaction_transfer`: `(txn_type IN ('TRANSFER_IN','TRANSFER_OUT')) = (counterparty_account_id IS NOT NULL)` (BR-27)
- `chk_bank_transaction_not_self`: `counterparty_account_id IS NULL OR counterparty_account_id <> account_id`
- `chk_bank_transaction_pair_type`: `paired_txn_id IS NULL OR txn_type IN ('TRANSFER_IN','TRANSFER_OUT')`

### outflow_allocation

Explains where an outflow went: split across projects, operating cost and refunds (D-032). Sum per outflow <= its amount (BR-30).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `allocation_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `txn_id` | BIGINT UNSIGNED | NO |  | FK → bank_transaction | The OUTFLOW being explained |
| `purpose` | ENUM('PROJECT_SPEND', 'OPERATING_COST', 'REFUND') | NO |  |  | What this part of the outflow was for |
| `project_id` | BIGINT UNSIGNED | YES |  | FK → project | Project funded (PROJECT_SPEND) |
| `refunded_txn_id` | BIGINT UNSIGNED | YES |  | FK → bank_transaction | Incoming transaction refunded (REFUND) |
| `amount` | DECIMAL(15,0) | NO |  |  | Part of the outflow, VND |
| `description` | VARCHAR(500) | YES |  |  | Free-text explanation |
| `created_by_user_id` | BIGINT UNSIGNED | NO |  | FK → user_account | Manager who explained it |
| `created_at` | DATETIME | NO | now |  | When |

**Checks**

- `chk_outflow_allocation_amount`: `amount > 0`
- `chk_outflow_allocation_purpose`: `(purpose = 'PROJECT_SPEND' AND project_id IS NOT NULL AND refunded_txn_id IS NULL) OR (purpose = 'OPERATING_COST' AND project_id IS NULL AND refunded_txn_id IS NULL) OR (purpose = 'REFUND' AND project_id IS NULL AND refunded_txn_id IS NOT NULL)` (BR-31)

### evidence

Invoices, receipts and photos supporting one outflow (BR-34). An outflow can have many.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `evidence_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `txn_id` | BIGINT UNSIGNED | NO |  | FK → bank_transaction | The outflow it supports |
| `evidence_type` | ENUM('INVOICE', 'RECEIPT', 'PHOTO', 'CONTRACT', 'OTHER') | NO |  |  | Kind of document |
| `document_no` | VARCHAR(64) | YES |  |  | Invoice / receipt number |
| `url` | VARCHAR(500) | NO |  |  | Link to the file |
| `description` | VARCHAR(300) | YES |  |  | What it shows |
| `uploaded_by_user_id` | BIGINT UNSIGNED | NO |  | FK → user_account | Manager who uploaded it |
| `uploaded_at` | DATETIME | NO | now |  | When |

**Checks**

- `chk_evidence_url`: `url LIKE 'http://%' OR url LIKE 'https://%'`

## Oversight

### flag

A red flag raised by detection (A5) on a campaign or on an owner (D-036), resolved or dismissed by an auditor.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `flag_id` | BIGINT UNSIGNED | NO | auto | PK | Surrogate key |
| `campaign_id` | BIGINT UNSIGNED | YES |  | FK → campaign | Flagged campaign (campaign-level flags) |
| `party_id` | BIGINT UNSIGNED | YES |  | FK → party | Flagged owner (owner-level flags) |
| `flag_type` | ENUM('HIGH_RETENTION', 'OWNER_HIGH_RETENTION', 'REPEATED_EXTENSION', 'UNEXPLAINED_OUTFLOW', 'TRANSFER_MISMATCH', 'BUDGET_PATCHED', 'HIGH_OVERHEAD', 'MONEY_AFTER_CLOSE') | NO |  |  | Which rule fired (idea.md §6.2) |
| `severity` | ENUM('LOW', 'MEDIUM', 'HIGH') | NO |  |  | How serious |
| `details` | VARCHAR(1000) | NO |  |  | Numbers that triggered it |
| `status` | ENUM('OPEN', 'RESOLVED', 'DISMISSED') | NO | `OPEN` |  | OPEN until an auditor resolves or dismisses it |
| `created_at` | DATETIME | NO | now |  | When it was raised |
| `resolved_by_user_id` | BIGINT UNSIGNED | YES |  | FK → user_account | Auditor who closed it |
| `resolved_at` | DATETIME | YES |  |  | When |
| `resolution_note` | VARCHAR(500) | YES |  |  | Auditor's explanation |
| `open_key` | VARCHAR(80) | YES | *generated* | UQ | Generated (STORED): 'TYPE:C<id>' / 'TYPE:P<id>' while OPEN, else NULL |

**Checks**

- `chk_flag_target`: `(campaign_id IS NULL) <> (party_id IS NULL)` (BR-36)
- `chk_flag_resolution`: `(status = 'OPEN') = (resolved_at IS NULL) AND (resolved_at IS NULL) = (resolved_by_user_id IS NULL) AND (status = 'OPEN' OR (resolution_note IS NOT NULL AND CHAR_LENGTH(TRIM(resolution_note)) > 0))` (BR-38)

### audit_log

Append-only change log written by audit triggers (B2). Partitioned by year, so it has no FKs (D-012).

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `log_id` | BIGINT UNSIGNED | NO | auto | PK (log_id, changed_at) | Surrogate key (with changed_at) |
| `table_name` | VARCHAR(64) | NO |  |  | Table that changed |
| `row_pk` | VARCHAR(100) | NO |  |  | PK of the changed row, as text |
| `action` | ENUM('INSERT', 'UPDATE', 'DELETE') | NO |  |  | Kind of change |
| `old_data` | JSON | YES |  |  | Row before (JSON) |
| `new_data` | JSON | YES |  |  | Row after (JSON) |
| `db_user` | VARCHAR(100) | NO |  |  | MySQL user (CURRENT_USER()) |
| `app_user_id` | BIGINT UNSIGNED | YES |  |  | Web user from @app_user_id; no FK (partitioned) |
| `changed_at` | DATETIME(3) | NO | now | PK (log_id, changed_at) | When, to the millisecond; partition key |

**Checks**

- `chk_audit_log_data`: `(action = 'INSERT' AND old_data IS NULL AND new_data IS NOT NULL) OR (action = 'UPDATE' AND old_data IS NOT NULL AND new_data IS NOT NULL) OR (action = 'DELETE' AND old_data IS NOT NULL AND new_data IS NULL)`

### system_config

Tunable thresholds for red flags and other settings (BR-39). No magic numbers in SQL.

| Column | Type | Null | Default | Key | Meaning |
|---|---|---|---|---|---|
| `config_key` | VARCHAR(64) | NO |  | PK | Setting name |
| `config_value` | VARCHAR(255) | NO |  |  | Value as text |
| `value_type` | ENUM('INT', 'DECIMAL', 'STRING') | NO |  |  | How to parse the value |
| `description` | VARCHAR(300) | YES |  |  | What the setting controls |
| `updated_by_user_id` | BIGINT UNSIGNED | YES |  | FK → user_account | Admin who last changed it |
| `updated_at` | DATETIME | YES |  |  | When |

**Checks**

- `chk_system_config_value`: `(value_type = 'INT' AND REGEXP_LIKE(config_value, '^-?[0-9]+$')) OR (value_type = 'DECIMAL' AND REGEXP_LIKE(config_value, '^-?[0-9]+(\\.[0-9]+)?$')) OR value_type = 'STRING'`
