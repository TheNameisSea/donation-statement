# Interface Contract — Donation Statement

Task **B0** · Owner: Pham Duy Phat (`phamduyphat`) · Reviewers: Do Chi Hai (`TheNameisSea`, schema fit) & Nguyen Vu Nhat Minh (`garan1610`, page coverage)

This document defines the contract between the MySQL 8 database layer (`db/procedures/`, `db/views/`) and the Flask web application (`web/`). Every procedure signature, view column set, webhook payload field, and `SQLSTATE '45000'` error message listed here is the source of truth.

> **Change rule:** After merging, any PR that changes a procedure signature or view column **must** update this file in the same PR and tag Member C.

---

## 1. Session Setup & Conventions

The application sets the time zone, lock timeout and actor on checkout. It sets the AES key for KYC detail, submission and webhook ingestion, and the hash pepper for KYC submission. The procedures set the encryption mode.

```sql
SET time_zone = '+07:00';
SET SESSION block_encryption_mode = 'aes-256-cbc';
SET SESSION innodb_lock_wait_timeout = 5;
SET @app_user_id = %s;          -- logged-in user_id (NULL for public/webhook)
SET @aes_key     = UNHEX(SHA2(%s, 256));  -- from .env AES_KEY (required for KYC & bank ingestion)
SET @hash_pepper = %s;          -- from .env ID_HASH_PEPPER (required for KYC national ID hash)
```

- **Time zone:** All `DATETIME` values are stored and interpreted in Vietnam local time (`UTC+07:00`).
- **Actor parameter:** Every write procedure takes `p_actor_user_id BIGINT UNSIGNED` first (except `sp_register_user`, `sp_login`, and `sp_ingest_bank_event`). Ownership and role checks are enforced inside the procedure (D-026).
- **Concurrency (D-039):** Write procedures follow lock rules L1–L5 from [`concurrency.md`](concurrency.md). On MySQL error `1213` (deadlock) or `1205` (lock wait timeout), the procedure rolls back and `RESIGNAL`s; the web layer retries the whole call up to 3 times (50–200 ms jitter).
- **Error mapping:** `SQLSTATE '45000'` indicates a business-rule or validation failure whose `MESSAGE_TEXT` is safe to show directly to end users.
- **Role routing.** Flask reloads the session profile before protected requests. Management and donor calls use `web_user`, admin calls use `web_admin`, and auditor calls use `web_auditor`. The simulator sends a signed HTTP request to the webhook, which uses `web_webhook`.

---

## 2. Screen-to-DB Mapping (C2–C4)

| Screen / Action (`member-c-web.md`) | DB Object(s) |
|---|---|
| Register / Login / Logout | `sp_register_user`, `sp_login` |
| Donate page: create QR, poll status | `sp_create_payment_intent`, `sp_get_intent_status` *(B4)* |
| My donations | `sp_my_donations` *(B4)* |
| Session profile | `sp_get_my_profile(actor)` returns id, name, email, role, person_party_id, is_org_member, is_manager, is_authorized |
| Organization membership | `GET /api/me` returns all joined organizations with `my_role` and their rosters. Only managers of the target organization may edit contact details, manage membership or open campaigns for it. |
| My workspace | `sp_my_workspace(actor)` returns four result sets for KYC history, managed organizations, members and managed campaigns. `v_banks` lists supported BINs. |
| Organization contact edit | `sp_update_organization(actor, org_party_id, address, contact_email)` checks manager membership |
| Admin review queues | `v_admin_users`, `v_admin_config`, `v_admin_kyc`, `v_admin_proposals`, `v_pending_intents` are admin-only. KYC identity details require a separate call. |
| Transaction search | `GET /api/admin/transactions` and `GET /api/review/campaigns` require ADMIN or AUDITOR. Search reads `v_public_statement` and `v_campaign_balance` across all campaigns, preserving anonymous donor labels. Optional filters are `q`, `campaign`, `direction`, `kind`, `start` and `end` (inclusive). Results are newest first, 20 per `page` starting at 1. |
| Audit | ADMIN and AUDITOR can read flags and logs via `GET /api/auditor`. Only AUDITOR may run detection, resolve flags or correct transaction links. |
| Proposal decision | `sp_review_campaign_request(actor, request_id, decision, review_note)` accepts APPROVED or REJECTED for another user's pending proposal. Rejection requires a reason. Stores `reviewed_by_user_id` and `reviewed_at` (D-042); a second decision on the same proposal fails (C-18). |
| Bank and organization review | `sp_reject_verification(actor, kind, target_id, review_note)` records a reason for a pending BANK or ORGANIZATION. Admins and relevant managers can see it until verification. |
| Public outflow detail | `v_public_allocations`, `v_public_evidence` by txn_id |
| Propose a campaign / my proposals | `sp_request_campaign`, `sp_my_campaign_requests` *(D-040)* |
| Submit KYC | `sp_submit_kyc` |
| Admin: review / revoke KYC | `sp_get_kyc_detail` *(B3/B4)*, `sp_review_kyc`, `sp_revoke_kyc` |
| Organizations: list/search, create, edit, members, verify | `v_organization_list` *(B4)*, `sp_create_organization`, `sp_verify_organization`, `sp_add_org_member`, `sp_remove_org_member` |
| Campaigns: list/search/filter/sort | `v_campaign_balance`, `v_owner_retention` *(B4)* |
| Campaign CRUD & lifecycle | `sp_create_campaign`, `sp_update_campaign`, `sp_activate_campaign`, `sp_extend_period`, `sp_close_campaign`, `sp_cancel_campaign`, `sp_delete_campaign` |
| Admin: verify campaign bank account | `sp_verify_bank_account` |
| Projects: CRUD & revise budget | `v_budget_vs_actual` *(B4)*, `sp_create_project`, `sp_update_project`, `sp_delete_project`, `sp_revise_budget` |
| Outflow explanation & evidence | `v_outflow_status` *(B4)*, `sp_allocate_outflow`, `sp_update_allocation`, `sp_delete_allocation`, `sp_add_evidence`, `sp_delete_evidence` |
| Admin: user management | `sp_update_user` |
| Admin: system config | `system_config` via `sp_update_config` *(B3/A5)* |
| Webhook `POST /webhook/bank` | `sp_ingest_bank_event` |
| Public campaign statement & CSV export | `v_public_statement` *(B4)*, joined to `v_campaign_visibility` for the draft / unverified check *(S2)* |
| Public campaign history timeline | `v_campaign_history` *(B4)* |
| Flex checker `GET /api/lookup?q=` | `sp_flex_lookup` *(A6: indexed search; the web calls it since S2)*. `q` of 1 character → 400 *Nhập ít nhất 2 ký tự.*; over 150 → `[]` |
| Donation trace | `sp_trace_donation` *(B4, recursive CTE)* |
| Dashboards (daily / monthly / yearly, running balance, rankings) | `report_daily_campaign`, `sp_report_totals`, `sp_campaign_running_balance`, `sp_rankings` *(B4)* |
| Auditor flags | `v_flags_open`, `sp_detect_flags()` returns flags_raised or a skipped-run status. `sp_resolve_flag(actor, flag_id, status, note)` takes RESOLVED or DISMISSED and a mandatory note. |
| Auditor: audit log | `v_audit_log` *(B4)* |
| Auditor: correct transaction interpretation | `sp_correct_transaction` |

---

## 3. Helper Functions (`db/procedures/`)

### `fn_crypto.sql` (encryption & hashing, D-029)

| Function | Signature | Characteristics | Does |
|---|---|---|---|
| `fn_encrypt` | `(p_plaintext VARCHAR(63)) RETURNS VARBINARY(80)` | `NOT DETERMINISTIC NO SQL` | Returns `CONCAT(iv, AES_ENCRYPT(p_plaintext, @aes_key, iv))` with 16-byte random IV. Returns `NULL` if input is `NULL`. Requires `@aes_key` (SIGNALs `45000` if NULL) and `block_encryption_mode = 'aes-256-cbc'`. |
| `fn_decrypt` | `(p_ciphertext VARBINARY(80)) RETURNS VARCHAR(63)` | `NOT DETERMINISTIC NO SQL` | Decrypts `SUBSTRING(p_ciphertext, 17)` using IV `SUBSTRING(p_ciphertext, 1, 16)` and `@aes_key`. Returns `NULL` if input is `NULL`. SIGNALs `45000` if `@aes_key` is NULL. |
| `fn_hash_id` | `(p_national_id VARCHAR(32)) RETURNS CHAR(64)` | `NOT DETERMINISTIC NO SQL` | Normalizes (`UPPER(TRIM(p_national_id))` removing spaces/dashes) and returns `SHA2(CONCAT(@hash_pepper, normalized), 256)`. SIGNALs `45000` if `@hash_pepper` is NULL. |

### `fn_helpers.sql` (authorization & configuration)

| Function | Signature | Characteristics | Does |
|---|---|---|---|
| `fn_config_int` | `(p_key VARCHAR(64)) RETURNS INT` | `READS SQL DATA` | Reads `system_config.config_value` cast to `SIGNED`. SIGNALs `45000` if key missing or not `INT`. |
| `fn_config_decimal` | `(p_key VARCHAR(64)) RETURNS DECIMAL(15,4)` | `READS SQL DATA` | Reads `system_config.config_value` cast to `DECIMAL(15,4)`. SIGNALs `45000` if key missing or not `DECIMAL`/`INT`. |
| `fn_is_active_user` | `(p_user_id BIGINT UNSIGNED) RETURNS BOOLEAN` | `READS SQL DATA` | `TRUE` iff user exists and `status = 'ACTIVE'`. |
| `fn_is_admin` | `(p_user_id BIGINT UNSIGNED) RETURNS BOOLEAN` | `READS SQL DATA` | `TRUE` iff user is `ACTIVE` and `role = 'ADMIN'`. |
| `fn_is_auditor` | `(p_user_id BIGINT UNSIGNED) RETURNS BOOLEAN` | `READS SQL DATA` | `TRUE` iff user is `ACTIVE` and `role = 'AUDITOR'`. |
| `fn_person_party_id` | `(p_user_id BIGINT UNSIGNED) RETURNS BIGINT UNSIGNED` | `READS SQL DATA` | Returns `user_account.person_party_id` for `p_user_id`, or `NULL`. |
| `fn_is_authorized` | `(p_user_id BIGINT UNSIGNED) RETURNS BOOLEAN` | `READS SQL DATA` | `TRUE` iff user is `ACTIVE` and their person's latest decided `kyc_request` (`status <> 'PENDING'`, ordered by `reviewed_at DESC, request_id DESC`) has `status = 'APPROVED'` (BR-06). |
| `fn_is_org_manager` | `(p_user_id BIGINT UNSIGNED, p_org_party_id BIGINT UNSIGNED) RETURNS BOOLEAN` | `READS SQL DATA` | `TRUE` iff user is `ACTIVE` and has an `org_member` row with `member_role = 'MANAGER'` for that org. |
| `fn_can_manage_campaign` | `(p_user_id BIGINT UNSIGNED, p_campaign_id BIGINT UNSIGNED) RETURNS BOOLEAN` | `READS SQL DATA` | `TRUE` iff user is `ACTIVE` and either: owns the campaign directly (`owner_party_id = person_party_id`), or is a `MANAGER` of the owning organization. |

---

## 4. Core Stored Procedures (B1)

### 4.1 Accounts

#### `sp_register_user`
- **Called by:** `web_public`
- **Concurrency:** C-15 (`UNIQUE (email)`)
- **IN:** `p_full_name VARCHAR(150)`, `p_display_name VARCHAR(150)`, `p_email VARCHAR(254)`, `p_password VARCHAR(255)`
- **OUT:** `p_user_id BIGINT UNSIGNED`, `p_party_id BIGINT UNSIGNED`
- **Does:** Creates `party` (`PERSON`), `person`, and `user_account` (`role = 'USER'`, `status = 'ACTIVE'`) in one transaction (BR-44). Generates 16-byte random hex salt and stores `SHA2(CONCAT(salt, p_password), 256)`.
- **Errors (`45000`):** `'Full name is required'`, `'Valid email address is required'`, `'Password must be at least 8 characters'`, `'Email is already registered'`

#### `sp_login`
- **Called by:** `web_public`
- **IN:** `p_email VARCHAR(254)`, `p_password VARCHAR(255)`
- **OUT:** `p_user_id BIGINT UNSIGNED`, `p_person_party_id BIGINT UNSIGNED`, `p_role VARCHAR(16)`, `p_is_authorized BOOLEAN`
- **Does:** Looks up `user_account` by normalized email (`LOWER(TRIM(p_email))`), verifies salted SHA-256 hash, checks `status = 'ACTIVE'`, updates `last_login_at = NOW()`.
- **Errors (`45000`):** `'Invalid email or password'`, `'Account is not active'`

#### `sp_update_user`
- **Called by:** `web_admin`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_target_user_id BIGINT UNSIGNED`, `p_role VARCHAR(16)`, `p_status VARCHAR(16)`
- **OUT:** *(none)*
- **Does:** Admin updates a user's system role (`USER`/`AUDITOR`/`ADMIN`) and/or status (`ACTIVE`/`LOCKED`/`DEACTIVATED`). Prevents an admin from locking/deactivating or demoting their own account.
- **Errors (`45000`):** `'Only an active admin can update users'`, `'Invalid role'`, `'Invalid status'`, `'User not found'`, `'Admins cannot lock, deactivate, or demote themselves'`

---

### 4.2 KYC

#### `sp_submit_kyc`
- **Called by:** `web_user`
- **Concurrency:** C-14 (`UNIQUE (pending_person_id)`)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_date_of_birth DATE`, `p_phone VARCHAR(20)`, `p_national_id VARCHAR(32)`, `p_document_url VARCHAR(500)`
- **OUT:** `p_request_id BIGINT UNSIGNED`
- **Does:** Sets `block_encryption_mode = 'aes-256-cbc'`. Encrypts `p_phone` and `p_national_id` via `fn_encrypt`, computes `fn_hash_id(p_national_id)` (D-029), updates `person`, and inserts a `PENDING` `kyc_request` in one transaction. Rejects duplicate national ID (`1062` on `uq_person_national_id_hash`) and second pending request (`1062` on `uq_kyc_request_one_pending`, BR-04).
- **Errors (`45000`):** `'Only an active user can submit KYC'`, `'National ID is required'`, `'Document URL must start with http:// or https://'`, `'Encryption key (@aes_key) is not set'`, `'Hash pepper (@hash_pepper) is not set'`, `'This national ID is already registered to another person'`, `'You already have a pending KYC request'`

#### `sp_review_kyc`
- **Called by:** `web_admin`
- **Concurrency:** C-13 (`kyc_request` `FOR UPDATE`)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_request_id BIGINT UNSIGNED`, `p_decision VARCHAR(16)`, `p_review_note VARCHAR(500)`
- **OUT:** *(none)*
- **Does:** Admin approves or rejects a `PENDING` KYC request (`p_decision` in `'APPROVED'`, `'REJECTED'`). Cannot decide their own request (BR-05). `REJECTED` requires a non-empty `p_review_note`.
- **Errors (`45000`):** `'Only an active admin can review KYC requests'`, `'Decision must be APPROVED or REJECTED'`, `'A reason is required when rejecting a KYC request'`, `'KYC request not found'`, `'Admins cannot review their own KYC request'`, `'Only pending KYC requests can be reviewed'`

#### `sp_revoke_kyc`
- **Called by:** `web_admin`
- **Concurrency:** C-13 (`kyc_request` `FOR UPDATE`)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_request_id BIGINT UNSIGNED`, `p_review_note VARCHAR(500)`
- **OUT:** *(none)*
- **Does:** Admin revokes a previously `APPROVED` KYC request with mandatory reason (BR-05, BR-06). Cannot revoke their own request.
- **Errors (`45000`):** `'Only an active admin can revoke KYC requests'`, `'A reason is required when revoking KYC'`, `'KYC request not found'`, `'Admins cannot revoke their own KYC request'`, `'Only approved KYC requests can be revoked'`

---

### 4.3 Organizations

#### `sp_create_organization`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_legal_name VARCHAR(200)`, `p_registration_no VARCHAR(50)`, `p_address VARCHAR(300)`, `p_contact_email VARCHAR(254)`
- **OUT:** `p_org_party_id BIGINT UNSIGNED`
- **Does:** Only an authorized person (BR-06) may create an organization. Creates `party` (`ORGANIZATION`), `organization` (unverified), and `org_member` (`MANAGER`) for the creator in one transaction.
- **Errors (`45000`):** `'Only an authorized person can create an organization'`, `'Legal name is required'`, `'Registration number is required'`, `'Invalid contact email'`, `'Registration number already exists'`

#### `sp_verify_organization`
- **Called by:** `web_admin`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_org_party_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Admin marks an organization verified (`verified_by_user_id`, `verified_at = NOW()`). Locks `organization` `FOR UPDATE`.
- **Errors (`45000`):** `'Only an active admin can verify organizations'`, `'Organization not found'`, `'Organization is already verified'`

#### `sp_add_org_member`
- **Called by:** `web_user`
- **Concurrency:** C-12 (`organization` `FOR UPDATE` before checking manager count on demotion)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_org_party_id BIGINT UNSIGNED`, `p_person_party_id BIGINT UNSIGNED`, `p_member_role VARCHAR(16)`
- **OUT:** *(none)*
- **Does:** Org manager adds a person as `MEMBER` or `MANAGER`, or updates an existing member's role. Refuses demoting the last `MANAGER` (BR-07).
- **Errors (`45000`):** `'Invalid member role'`, `'Organization not found'`, `'Only a manager of this organization can manage members'`, `'Person not found'`, `'Cannot demote the last manager of an organization'`

#### `sp_remove_org_member`
- **Called by:** `web_user`
- **Concurrency:** C-12 (`organization` `FOR UPDATE` before counting managers)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_org_party_id BIGINT UNSIGNED`, `p_person_party_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Org manager removes a member. Refuses removing the last `MANAGER` (BR-07).
- **Errors (`45000`):** `'Organization not found'`, `'Only a manager of this organization can manage members'`, `'Member not found in this organization'`, `'Cannot remove the last manager of an organization'`

---

### 4.4 Campaigns

#### `sp_create_campaign`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_owner_party_id BIGINT UNSIGNED`, `p_title VARCHAR(200)`, `p_description TEXT`, `p_target_amount DECIMAL(15,0)`, `p_collect_start DATE`, `p_collect_end DATE`, `p_disburse_deadline DATE`, `p_bank_bin CHAR(6)`, `p_account_number VARCHAR(20)`, `p_holder_name VARCHAR(150)`
- **OUT:** `p_campaign_id BIGINT UNSIGNED`, `p_account_id BIGINT UNSIGNED`
- **Does:** Verifies actor may create for `p_owner_party_id` (own authorized person OR verified org where actor is `MANAGER`, BR-08). Creates `campaign` (`DRAFT`) and `monitored_bank_account` in one transaction (BR-10).
- **Errors (`45000`):** `'Only an active user can create a campaign'`, `'Campaign title is required'`, `'Target amount must be positive'`, `'Invalid campaign dates: collect_start <= collect_end <= disburse_deadline required'`, `'Bank account holder name is required'`, `'Bank account number must be 6 to 20 alphanumeric characters'`, `'Bank BIN is not supported'`, `'Owner party not found'`, `'Only an authorized person can create a personal campaign'`, `'Only a manager of this organization can create its campaign'`, `'Organization must be verified before creating a campaign'`, `'This bank account is already registered to another campaign'`

#### `sp_update_campaign`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`, `p_title VARCHAR(200)`, `p_description TEXT`, `p_target_amount DECIMAL(15,0)`
- **OUT:** *(none)*
- **Does:** Updates text/target fields only; dates change exclusively through `sp_extend_period` (BR-13). Allowed only while `DRAFT` or `ACTIVE`.
- **Errors (`45000`):** `'Campaign title is required'`, `'Target amount must be positive'`, `'You are not allowed to manage this campaign'`, `'Campaign not found'`, `'Closed or cancelled campaigns cannot be edited'`

#### `sp_verify_bank_account`
- **Called by:** `web_admin`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_account_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Admin verifies a campaign's dedicated bank account (`verified_by_user_id`, `verified_at = NOW()`), enabling activation (BR-11).
- **Errors (`45000`):** `'Only an active admin can verify bank accounts'`, `'Monitored bank account not found'`, `'Bank account is already verified'`

#### `sp_activate_campaign`
- **Called by:** `web_user`, `web_admin`
- **Concurrency:** C-09 (lock `monitored_bank_account` → `campaign` `FOR UPDATE`)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Transitions `DRAFT → ACTIVE` only after the monitored bank account has been verified (BR-11, BR-12).
- **Errors (`45000`):** `'You are not allowed to activate this campaign'`, `'Campaign not found'`, `'Only draft campaigns can be activated'`, `'Bank account must be verified by an admin before activating the campaign'`

#### `sp_extend_period`
- **Called by:** `web_user`
- **Concurrency:** C-10 (`campaign` `FOR UPDATE`)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`, `p_new_collect_end DATE`, `p_new_disburse_deadline DATE`, `p_reason VARCHAR(500)`
- **OUT:** `p_history_id BIGINT UNSIGNED`
- **Does:** Updates `collect_end` and/or `disburse_deadline` on a `DRAFT`/`ACTIVE` campaign and appends a `campaign_period_history` row (BR-13). Changed dates cannot be moved into the past (`< CURDATE()`).
- **Errors (`45000`):** `'You are not allowed to manage this campaign'`, `'A reason is required to extend campaign dates'`, `'New dates are required'`, `'Campaign not found'`, `'Only draft or active campaigns can be extended'`, `'At least one date must change'`, `'Cannot move a changed date into the past'`, `'Invalid campaign dates: collect_start <= collect_end <= disburse_deadline required'`

#### `sp_close_campaign`
- **Called by:** `web_user`
- **Concurrency:** C-06, C-09 (`monitored_bank_account` → `campaign` → locking balance read)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Transitions `ACTIVE → CLOSED` only when held balance (`SUM(IN) - SUM(OUT)`) equals `0` (BR-14).
- **Errors (`45000`):** `'You are not allowed to manage this campaign'`, `'Campaign not found'`, `'Only active campaigns can be closed'`, `'Campaign can only be closed when the held balance is 0'`

#### `sp_cancel_campaign`
- **Called by:** `web_user`, `web_admin`
- **Concurrency:** C-06, C-09 (`monitored_bank_account` → `campaign` → locking balance read)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Transitions `DRAFT`/`ACTIVE → CANCELLED` only when held balance is `0`.
- **Errors (`45000`):** `'You are not allowed to cancel this campaign'`, `'Campaign not found'`, `'Campaign is already closed or cancelled'`, `'Campaign can only be cancelled when the held balance is 0'`

#### `sp_delete_campaign`
- **Called by:** `web_user` (campaign manager), `web_admin` (administrator)
- **Concurrency:** C-09 (`monitored_bank_account` → `campaign` `FOR UPDATE`)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Deletes a `DRAFT` campaign with no transactions, intents, period history, flags, or budget revisions (BR-15). Removes its unallocated `project` rows and `monitored_bank_account` in the same transaction.
- **Errors (`45000`):** `'You are not allowed to manage this campaign'`, `'Campaign not found'`, `'Only draft campaigns can be deleted; close or cancel active campaigns instead'`, `'Cannot delete a campaign that has bank transactions'`, `'Cannot delete a campaign that has payment intents'`, `'Cannot delete a campaign that has budget revisions or period history'`

---

### 4.5 Projects

#### `sp_create_project`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`, `p_name VARCHAR(200)`, `p_description TEXT`, `p_budget DECIMAL(15,0)`
- **OUT:** `p_project_id BIGINT UNSIGNED`
- **Does:** Creates a project sub-budget under a `DRAFT`/`ACTIVE` campaign managed by the actor (BR-16).
- **Errors (`45000`):** `'Project name is required'`, `'Budget must be a positive amount'`, `'You are not allowed to manage this campaign'`, `'Campaign not found'`, `'Cannot add projects to a closed or cancelled campaign'`, `'A project with this name already exists in this campaign'`

#### `sp_update_project`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_project_id BIGINT UNSIGNED`, `p_name VARCHAR(200)`, `p_description TEXT`, `p_status VARCHAR(16)`
- **OUT:** *(none)*
- **Does:** Updates project name, description, and status (`PLANNED`/`IN_PROGRESS`/`COMPLETED`/`CANCELLED`). Does **not** alter budget (use `sp_revise_budget`, BR-17).
- **Errors (`45000`):** `'Project name is required'`, `'Invalid project status'`, `'Project not found'`, `'You are not allowed to manage this campaign'`, `'A project with this name already exists in this campaign'`

#### `sp_delete_project`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_project_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Deletes a project with no `outflow_allocation` and no `budget_revision` rows (BR-18).
- **Errors (`45000`):** `'Project not found'`, `'You are not allowed to manage this campaign'`, `'Cannot delete a project that has outflow allocations'`, `'Cannot delete a project that has budget revision history'`

#### `sp_revise_budget`
- **Called by:** `web_user`
- **Concurrency:** C-11 (`project` `FOR UPDATE`, locking read of latest revision)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_project_id BIGINT UNSIGNED`, `p_new_budget DECIMAL(15,0)`, `p_reason VARCHAR(500)`
- **OUT:** `p_revision_id BIGINT UNSIGNED`
- **Does:** Reads the current budget (`latest budget_revision.new_budget`, else `project.original_budget`) and appends a `budget_revision` row (BR-17).
- **Errors (`45000`):** `'New budget must be a positive amount'`, `'A reason is required to revise a budget'`, `'Project not found'`, `'You are not allowed to manage this campaign'`, `'New budget must differ from the current budget'`

---

### 4.6 Money & Explanations

#### `sp_create_payment_intent`
- **Called by:** `web_user`
- **Concurrency:** C-08 (retry on `1062` for `ref_code`)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_campaign_id BIGINT UNSIGNED`, `p_amount DECIMAL(15,0)`, `p_is_anonymous BOOLEAN`
- **OUT:** `p_intent_id BIGINT UNSIGNED`, `p_ref_code CHAR(10)`, `p_expires_at DATETIME`
- **Does:** Creates a payment intent for an `ACTIVE` campaign within `[collect_start, collect_end]` (BR-19), expiring after `intent_ttl_minutes` (default 30 min). Generates `'DN'` + 8 uppercase hex characters and retries up to 5 times on collision.
- **Errors (`45000`):** `'Only an active user can create a payment intent'`, `'Amount must be positive'`, `'Campaign not found'`, `'Campaign is not accepting donations'`, `'Campaign collection period is not open'`, `'Could not generate a unique reference code; please try again'`

#### `sp_ingest_bank_event`
- **Called by:** `web_webhook` **only** (BR-22)
- **Concurrency:** C-01 (idempotent `1062` on `(account_id, bank_txn_id)`), C-02 (money lock + locking read of intent), C-03 (lock both accounts in ascending id order + locking pair read), C-06 (shares money lock with close/cancel)
- **IN:**
  - `p_bank_txn_id VARCHAR(64)`
  - `p_bank_bin CHAR(6)`
  - `p_account_number VARCHAR(20)`
  - `p_direction VARCHAR(3)` (`'IN'` or `'OUT'`)
  - `p_amount DECIMAL(15,0)`
  - `p_content VARCHAR(500)`
  - `p_counterparty_bank_bin CHAR(6)` (nullable)
  - `p_counterparty_account VARCHAR(32)` (plaintext; encrypted before storage)
  - `p_counterparty_name VARCHAR(150)` (nullable)
  - `p_occurred_at DATETIME`
- **OUT:** `p_result VARCHAR(16)` (`'CREATED'` or `'DUPLICATE'`), `p_txn_id BIGINT UNSIGNED`
- **Does:**
  1. Finds the monitored account (and campaign) by `(bank_bin, account_number)`.
  2. Checks idempotency fast-path and after lock (guaranteed by `uq_bank_transaction_idempotent`).
  3. While `p_counterparty_account` is plaintext, checks if `(counterparty_bank_bin, counterparty_account)` is another monitored account (`counterparty_account_id`), then encrypts it via `fn_encrypt`.
  4. Locks account(s) in ascending `account_id` order (L1, L3) and locks `campaign` to read `status`.
  5. Classifies: `TRANSFER_IN`/`TRANSFER_OUT` (counterparty is another monitored account); `DONATION` (IN with unmatched, unexpired `DN[0-9A-F]{8}` ref code for this campaign); `ANONYMOUS_IN` (other IN); `OUTFLOW` (other OUT).
  6. Pairs transfers (second half sets `paired_txn_id` to the unpaired opposite half with same amount, swapped accounts, within `transfer_pair_window_days`).
  7. Inserts `bank_transaction` at the bank-reported amount (D-004). If campaign is `CLOSED` or `CANCELLED`, also raises `MONEY_AFTER_CLOSE` flag (BR-28; ignores duplicate open flag `1062`).
- **Errors (`45000`):** `'Bank transaction ID is required'`, `'Direction must be IN or OUT'`, `'Amount must be positive'`, `'Occurred timestamp is required'`, `'Unknown monitored bank account'`, `'Encryption key (@aes_key) is not set'`

#### `sp_allocate_outflow`
- **Called by:** `web_user`
- **Concurrency:** C-04 (money lock + locking sum of outflow allocations), C-05 (money lock + locking sum of refunds)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_txn_id BIGINT UNSIGNED`, `p_purpose VARCHAR(16)`, `p_project_id BIGINT UNSIGNED`, `p_refunded_txn_id BIGINT UNSIGNED`, `p_amount DECIMAL(15,0)`, `p_description VARCHAR(500)`
- **OUT:** `p_allocation_id BIGINT UNSIGNED`
- **Does:** Adds an allocation line (`PROJECT_SPEND`, `OPERATING_COST`, or `REFUND`) to an `OUTFLOW` transaction of a campaign the actor manages (BR-29–BR-33, BR-35). Checks total allocations ≤ outflow amount and, for `REFUND`, total refunds ≤ refunded transaction amount.
- **Errors (`45000`):** `'Amount must be positive'`, `'Invalid allocation purpose'`, `'Invalid purpose fields for allocation'`, `'Transaction not found'`, `'You are not allowed to manage this campaign'`, `'Allocations can only be added to OUTFLOW transactions'`, `'Total allocations would exceed the outflow amount'`, `'Project not found in this campaign'`, `'Refunded transaction must be a DONATION or ANONYMOUS_IN of the same campaign'`, `'Total refunds would exceed the original incoming transaction amount'`

#### `sp_update_allocation`
- **Called by:** `web_user`
- **Concurrency:** C-04, C-05
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_allocation_id BIGINT UNSIGNED`, `p_purpose VARCHAR(16)`, `p_project_id BIGINT UNSIGNED`, `p_refunded_txn_id BIGINT UNSIGNED`, `p_amount DECIMAL(15,0)`, `p_description VARCHAR(500)`
- **OUT:** *(none)*
- **Does:** Updates an existing allocation line while enforcing the same rules as `sp_allocate_outflow` (excluding the current row from existing sums).
- **Errors (`45000`):** Same as `sp_allocate_outflow`, plus `'Allocation not found'`

#### `sp_delete_allocation`
- **Called by:** `web_user`
- **Concurrency:** C-04
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_allocation_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Deletes an allocation line belonging to a campaign the actor manages.
- **Errors (`45000`):** `'Allocation not found'`, `'You are not allowed to manage this campaign'`

#### `sp_add_evidence`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_txn_id BIGINT UNSIGNED`, `p_evidence_type VARCHAR(16)`, `p_document_no VARCHAR(64)`, `p_url VARCHAR(500)`, `p_description VARCHAR(300)`
- **OUT:** `p_evidence_id BIGINT UNSIGNED`
- **Does:** Attaches supporting evidence to an `OUTFLOW` transaction of a campaign the actor manages (BR-34, BR-35).
- **Errors (`45000`):** `'Invalid evidence type'`, `'Evidence URL must start with http:// or https://'`, `'Transaction not found'`, `'You are not allowed to manage this campaign'`, `'Evidence can only be attached to OUTFLOW transactions'`

#### `sp_delete_evidence`
- **Called by:** `web_user`
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_evidence_id BIGINT UNSIGNED`
- **OUT:** *(none)*
- **Does:** Deletes an evidence item belonging to a campaign the actor manages.
- **Errors (`45000`):** `'Evidence not found'`, `'You are not allowed to manage this campaign'`

#### `sp_correct_transaction`
- **Called by:** `web_auditor`
- **Concurrency:** C-07 (locks account(s) in ascending order, then transaction row(s) in ascending `txn_id` order)
- **IN:** `p_actor_user_id BIGINT UNSIGNED`, `p_txn_id BIGINT UNSIGNED`, `p_action VARCHAR(20)`, `p_intent_id BIGINT UNSIGNED`, `p_paired_txn_id BIGINT UNSIGNED`, `p_reason VARCHAR(500)`
- **OUT:** *(none)*
- **Does:** Auditor corrects only the **interpretation** of a transaction (BR-24), never bank facts. Sets `@audit_reason = p_reason` for audit triggers. Supported `p_action` values:
  - `'LINK_INTENT'`: links an `ANONYMOUS_IN` (or re-links a `DONATION`) to an unmatched intent of the same campaign (`txn_type` becomes `'DONATION'`).
  - `'UNLINK_INTENT'`: unlinks a `DONATION` (`txn_type` becomes `'ANONYMOUS_IN'`, `intent_id = NULL`).
  - `'SET_PAIR'`: links a `TRANSFER_IN`/`TRANSFER_OUT` to a valid opposite transfer on another campaign with matching amount and swapped accounts (BR-27).
  - `'CLEAR_PAIR'`: clears `paired_txn_id` on a transfer transaction.
- **Errors (`45000`):** `'Only an active auditor can correct transactions'`, `'A reason is required to correct a transaction'`, `'Invalid correction action'`, `'Transaction not found'`, `'Intent ID is required'`, `'Only ANONYMOUS_IN or DONATION transactions can be linked to an intent'`, `'Payment intent not found in this campaign'`, `'Payment intent is already matched to another transaction'`, `'Only DONATION transactions can be unlinked'`, `'Paired transaction ID is required'`, `'Only transfer transactions can be paired'`, `'Paired transaction not found'`, `'Transfer pair must be opposite directions, swapped accounts, and same amount'`, `'Transfer transaction is already paired with another transaction'`

---

## 5. Webhook Payload Format (`POST /webhook/bank`)

Loosely modelled on SePay/Casso, using our own schema. Implemented in `web/webhook.py` and the `/webhook/bank` route of `web/app.py`; `python -m web.mock_bank` sends signed test events (FR-X06).

**Authentication (D-041):** the bank signs each call with the shared `.env` `WEBHOOK_SECRET`; the secret itself is never sent.

| Header | Value |
|---|---|
| `X-Webhook-Timestamp` | Unix time in seconds; rejected if more than 300 s from the server clock |
| `X-Webhook-Signature` | `sha256=` + hex HMAC-SHA256(`WEBHOOK_SECRET`, `"<timestamp>." + raw body`), compared with `hmac.compare_digest` |

A changed body, a wrong secret or an old timestamp gives `401` before the database is touched. A replay inside the window is harmless because ingestion is idempotent (D-005). The route is exempt from CSRF (server-to-server) and connects as `web_webhook`, the only MySQL user that may run `sp_ingest_bank_event` (BR-22); that pool also sets `@aes_key` so the procedure can encrypt the counterparty account.

```json
{
  "bank_txn_id": "FT26350123456",
  "bank_bin": "970422",
  "account_number": "0123456789",
  "direction": "IN",
  "amount": 500000,
  "content": "DN8F3K2A9C ung ho mien trung",
  "counterparty_bank_bin": "970436",
  "counterparty_account": "9876543210",
  "counterparty_name": "NGUYEN VAN A",
  "occurred_at": "2026-12-20T14:03:11+07:00"
}
```

| Field | Type | Required | Notes |
|---|---|---|---|
| `bank_txn_id` | string (≤ 64) | Yes | Bank's transaction identifier; unique per monitored account |
| `bank_bin` | string (6 digits) | Yes | NAPAS BIN from `bank` |
| `account_number` | string (6–20) | Yes | Monitored campaign account number |
| `direction` | `"IN"` \| `"OUT"` | Yes | Cash-flow direction |
| `amount` | integer > 0 | Yes | VND amount (truth per D-004) |
| `content` | string (≤ 500) | No | Transfer message (parsed for `DN[0-9A-F]{8}`) |
| `counterparty_bank_bin` | string (6 digits) | No | Sending/receiving bank BIN |
| `counterparty_account` | string (≤ 32) | No | Plaintext only in transit; encrypted inside `sp_ingest_bank_event` |
| `counterparty_name` | string (≤ 150) | No | Counterparty account name |
| `occurred_at` | ISO-8601 datetime | Yes | Converted to `+07:00` before calling `sp_ingest_bank_event` |

**HTTP Responses:**
- `200 {"result": "CREATED", "txn_id": 123}` — new transaction recorded
- `200 {"result": "DUPLICATE", "txn_id": 123}` — duplicate delivery safely ignored (D-005)
- `400` — invalid JSON or schema validation failure
- `400` — `SIGNAL 45000` from the procedure, e.g. `'Unknown monitored bank account'` (a retry will not help)
- `401` — missing or invalid signature, or timestamp outside the window
- `503` — `WEBHOOK_SECRET` not configured (still `change-me`): every call is refused
- `500` — unexpected database error (signals the bank to retry)

---

## 6. Views, Summary Table & Read Procedures (B3/B4 — Implemented)

| Object | Kind | Public? | Key Columns / Purpose |
|---|---|---|---|
| `v_campaign_balance` | View | Yes | `campaign_id`, `owner_party_id`, `owner_name`, `owner_type`, `title`, `description`, `status`, `target_amount`, `collect_start`, `collect_end`, `disburse_deadline`, `received`, `total_out`, `refunded`, `disbursed`, `held`, `extension_count`, `open_flag_count`, `donations` (DONATION + ANONYMOUS_IN, A6) |
| `v_campaign_visibility` | View | Yes | `campaign_id`, `status`, `is_account_verified`: the statement page's visibility check without the balance sums (S2) |
| `v_public_statement` | View | Yes | `txn_id`, `campaign_id`, `occurred_at`, `direction`, `txn_type`, `amount`, `content`, `donor_display` (`"Anonymous"` if anonymous/unmatched), `ref_code`, `counterparty_campaign_id`, `paired_txn_id`, `allocated_amount`, `evidence_count`, `is_fully_explained` |
| `v_outflow_status` | View | Yes | `txn_id`, `campaign_id`, `occurred_at`, `content`, `amount`, `allocated_amount`, `unallocated_amount`, `evidence_count`, `is_fully_explained` |
| `v_flex_lookup` | View | Yes | `txn_id`, `ref_code`, `donor_display`, `is_anonymous`, `campaign_id`, `campaign_title`, `amount`, `occurred_at` |
| `v_budget_vs_actual` | View | Yes | `project_id`, `campaign_id`, `name`, `description`, `status`, `original_budget`, `current_budget`, `spent`, `remaining_budget`, `pct_used`, `revision_count` |
| `v_campaign_history` | View | Yes | Unified timeline of `campaign_period_history` and `budget_revision` |
| `v_owner_retention` | View | Yes | Owner-level retention aggregated across campaigns (D-013), excluding internal transfers |
| `v_flags_open_public` | View | Yes | Public summary of open flags (no internal detail strings) |
| `v_flags_open` | View | Auditor / Admin / Analyst | Open flags with full `details` |
| `v_organization_list` | View | Yes | Public organization list with verification state and member count |
| `v_audit_log` | View | Auditor / Admin / Analyst | `audit_log` joined with actor display name |
| `report_daily_campaign` | Summary table | Analyst | `(campaign_id, day, total_in, total_out, n_donations)`, no FKs (D-012), refreshed by `ev_refresh_reports` / `sp_refresh_reports` |
| `sp_get_kyc_detail` | Read proc | `web_admin` only | `(p_actor_user_id, p_request_id)` — sole decryption boundary (BR-41) |
| `sp_update_config` | Write proc | `web_admin` only | `(p_actor_user_id, p_config_key, p_config_value)` — validates `INT`/`DECIMAL`/`STRING` |
| `sp_get_intent_status` | Read proc | Donor / owner / auditor / admin | Returns intent metadata + derived status (`MATCHED`/`PENDING`/`EXPIRED`) + `txn_id` if matched |
| `sp_my_donations` | Read proc | `web_user` | Lists caller's donations including anonymous ones (D-022) |
| `sp_get_my_profile(p_actor_user_id)` | Read proc | `web_user` | One row `id, name, email, role, person_party_id, is_manager, is_authorized` for an ACTIVE account, else none (the app logs out) |
| `sp_request_campaign(p_actor_user_id, p_title, p_description, p_target, p_organization, p_registration, p_document)` | Write proc | `web_user` | Stores a PENDING proposal; returns `id`. Errors: `REQUEST_PENDING` (same title already pending), `SESSION_EXPIRED` (D-040; C-19) |
| `sp_my_campaign_requests(p_actor_user_id)` | Read proc | `web_user` | Caller's proposals with `id, title, description, target, status, organization_name, registration_no, review_note, submitted, reviewed` for reuse on Mở chiến dịch (D-040, D-042) |
| `sp_trace_donation` | Read proc | `web_public` | Recursive CTE walking `TRANSFER_OUT` graph (depth ≤ 5) to destination campaigns & projects |
| `sp_report_totals` | Read proc | `web_public` | Daily/monthly/yearly totals (`GROUP BY ... WITH ROLLUP` + `LAG()` MoM change) |
| `sp_campaign_running_balance` | Read proc | `web_public` | `SUM() OVER` chronological running balance |
| `sp_rankings` | Read proc | `web_public` | Campaign & non-anonymous donor rankings (`RANK`, `DENSE_RANK`, `ROW_NUMBER`) |
| `sp_flex_lookup(p_term)` | Read proc | `web_public` | Flex checker search (A6): exact ref code (any case) **or** the start of a donor's name; anonymous donations are found only by their ref code and shown as `Anonymous`. Returns `txn_id, ref_code, donor_display, campaign_id, campaign_title, amount, occurred_at`, newest first, at most 50. Both branches use an index (about 3 ms on 1M transactions); a substring search on `v_flex_lookup` (`LOCATE`, `LIKE '%x%'`) cannot use one and takes about 1 s. Error: `'Search term must be at least 2 characters'` |
| `sp_refresh_reports` | Maintenance proc | Event / root | `(p_days_back INT)` guarded by `GET_LOCK('ev_refresh_reports', 0)` (C-17) |

---

## 7. Consolidated `SIGNAL SQLSTATE '45000'` Error Messages

| Area | Error Message |
|---|---|
| Crypto | `Encryption key (@aes_key) is not set` |
| Crypto | `Hash pepper (@hash_pepper) is not set` |
| Crypto | `Value exceeds maximum encrypted length (63 bytes)` |
| Config | `System config key not found` |
| Config | `System config key is not an INT` |
| Config | `System config key is not a DECIMAL` |
| Flags | `Only an active auditor can resolve flags` |
| Flags | `Status must be RESOLVED or DISMISSED` |
| Flags | `A resolution note is required` |
| Flags | `Flag not found` |
| Flags | `Flag is not open` |
| Lookup | `Search term must be at least 2 characters` |
| Accounts | `Full name is required` |
| Accounts | `Valid email address is required` |
| Accounts | `Password must be at least 8 characters` |
| Accounts | `Email is already registered` |
| Accounts | `Invalid email or password` |
| Accounts | `Account is not active` |
| Accounts | `Only an active admin can update users` |
| Accounts | `Invalid role` |
| Accounts | `Invalid status` |
| Accounts | `User not found` |
| Accounts | `Admins cannot lock, deactivate, or demote themselves` |
| KYC | `Only an active user can submit KYC` |
| KYC | `National ID is required` |
| KYC | `Document URL must start with http:// or https://` |
| KYC | `This national ID is already registered to another person` |
| KYC | `You already have a pending KYC request` |
| KYC | `Only an active admin can review KYC requests` |
| KYC | `Decision must be APPROVED or REJECTED` |
| KYC | `A reason is required when rejecting a KYC request` |
| KYC | `KYC request not found` |
| KYC | `Admins cannot review their own KYC request` |
| KYC | `Only pending KYC requests can be reviewed` |
| KYC | `Only an active admin can revoke KYC requests` |
| KYC | `A reason is required when revoking KYC` |
| KYC | `Admins cannot revoke their own KYC request` |
| KYC | `Only approved KYC requests can be revoked` |
| Orgs | `Only an authorized person can create an organization` |
| Orgs | `Legal name is required` |
| Orgs | `Registration number is required` |
| Orgs | `Invalid contact email` |
| Orgs | `Registration number already exists` |
| Orgs | `Only an active admin can verify organizations` |
| Orgs | `Organization not found` |
| Orgs | `Organization is already verified` |
| Orgs | `Invalid member role` |
| Orgs | `Only a manager of this organization can manage members` |
| Orgs | `Person not found` |
| Orgs | `Member not found in this organization` |
| Orgs | `Cannot demote the last manager of an organization` |
| Orgs | `Cannot remove the last manager of an organization` |
| Campaigns | `Only an active user can create a campaign` |
| Campaigns | `Campaign title is required` |
| Campaigns | `Target amount must be positive` |
| Campaigns | `Invalid campaign dates: collect_start <= collect_end <= disburse_deadline required` |
| Campaigns | `Bank account holder name is required` |
| Campaigns | `Bank account number must be 6 to 20 alphanumeric characters` |
| Campaigns | `Bank BIN is not supported` |
| Campaigns | `Owner party not found` |
| Campaigns | `Only an authorized person can create a personal campaign` |
| Campaigns | `Only a manager of this organization can create its campaign` |
| Campaigns | `Organization must be verified before creating a campaign` |
| Campaigns | `This bank account is already registered to another campaign` |
| Campaigns | `You are not allowed to manage this campaign` |
| Campaigns | `Campaign not found` |
| Campaigns | `Closed or cancelled campaigns cannot be edited` |
| Campaigns | `Only an active admin can verify bank accounts` |
| Campaigns | `Monitored bank account not found` |
| Campaigns | `Bank account is already verified` |
| Campaigns | `You are not allowed to activate this campaign` |
| Campaigns | `Only draft campaigns can be activated` |
| Campaigns | `Bank account must be verified by an admin before activating the campaign` |
| Campaigns | `A reason is required to extend campaign dates` |
| Campaigns | `New dates are required` |
| Campaigns | `Only draft or active campaigns can be extended` |
| Campaigns | `At least one date must change` |
| Campaigns | `Cannot move a changed date into the past` |
| Campaigns | `Only active campaigns can be closed` |
| Campaigns | `Campaign can only be closed when the held balance is 0` |
| Campaigns | `You are not allowed to cancel this campaign` |
| Campaigns | `Campaign is already closed or cancelled` |
| Campaigns | `Campaign can only be cancelled when the held balance is 0` |
| Campaigns | `Only draft campaigns can be deleted; close or cancel active campaigns instead` |
| Campaigns | `Cannot delete a campaign that has bank transactions` |
| Campaigns | `Cannot delete a campaign that has payment intents` |
| Campaigns | `Cannot delete a campaign that has budget revisions or period history` |
| Projects | `Project name is required` |
| Projects | `Budget must be a positive amount` |
| Projects | `Cannot add projects to a closed or cancelled campaign` |
| Projects | `A project with this name already exists in this campaign` |
| Projects | `Invalid project status` |
| Projects | `Project not found` |
| Projects | `Cannot delete a project that has outflow allocations` |
| Projects | `Cannot delete a project that has budget revision history` |
| Projects | `New budget must be a positive amount` |
| Projects | `A reason is required to revise a budget` |
| Projects | `New budget must differ from the current budget` |
| Money | `Only an active user can create a payment intent` |
| Money | `Amount must be positive` |
| Money | `Campaign is not accepting donations` |
| Money | `Campaign collection period is not open` |
| Money | `Could not generate a unique reference code; please try again` |
| Money | `Bank transaction ID is required` |
| Money | `Direction must be IN or OUT` |
| Money | `Occurred timestamp is required` |
| Money | `Unknown monitored bank account` |
| Money | `Unique constraint conflict while ingesting bank transaction` |
| Money | `Invalid allocation purpose` |
| Money | `Invalid purpose fields for allocation` |
| Money | `Transaction not found` |
| Money | `Allocations can only be added to OUTFLOW transactions` |
| Money | `Total allocations would exceed the outflow amount` |
| Money | `Project not found in this campaign` |
| Money | `Refunded transaction must be a DONATION or ANONYMOUS_IN of the same campaign` |
| Money | `Total refunds would exceed the original incoming transaction amount` |
| Money | `Allocation not found` |
| Money | `Invalid evidence type` |
| Money | `Evidence URL must start with http:// or https://` |
| Money | `Evidence can only be attached to OUTFLOW transactions` |
| Money | `Evidence not found` |
| Money | `Only an active auditor can correct transactions` |
| Money | `A reason is required to correct a transaction` |
| Money | `Invalid correction action` |
| Money | `Intent ID is required` |
| Money | `Only ANONYMOUS_IN or DONATION transactions can be linked to an intent` |
| Money | `Payment intent not found in this campaign` |
| Money | `Payment intent is already matched to another transaction` |
| Money | `Only DONATION transactions can be unlinked` |
| Money | `Paired transaction ID is required` |
| Money | `Only transfer transactions can be paired` |
| Money | `Paired transaction not found` |
| Money | `Transfer pair must be opposite directions, swapped accounts, and same amount` |
| Money | `Transfer transaction is already paired with another transaction` |
| Admin / B3 | `Only an active admin can view decrypted KYC details` |
| Admin / B3 | `Only an active admin can update system config` |
| Admin / B3 | `Config value is required` |
| Admin / B3 | `System config value must be an integer` |
| Admin / B3 | `System config value must be a decimal number` |
| Read / B4 | `Payment intent not found` |
| Read / B4 | `You are not allowed to view this payment intent` |
| Read / B4 | `Only an active user can view their donations` |
| Read / B4 | `Granularity must be DAILY, MONTHLY, or YEARLY` |
