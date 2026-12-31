# Security Design — Donation Statement

Task **B3** · Owner: Pham Duy Phat (`phamduyphat`) · Reviewer: Nguyen Vu Nhat Minh (`garan1610`)

Related: [`../../DECISION.md`](../../DECISION.md) (D-026, D-029, D-031), [`interface-contract.md`](interface-contract.md), [`../../db/security/01_roles.sql`](../../db/security/01_roles.sql).

---

## 1. Least-Privilege Role & Privilege Matrix (D-026, BR-42)

Instead of connecting the web app as `root` or a single superuser, Flask picks a MySQL connection pool matching the caller's role. All views and stored procedures run with `SQL SECURITY DEFINER` rights, so **no application account has direct `SELECT`, `INSERT`, `UPDATE`, or `DELETE` privileges on any base table**.

| MySQL User | Role | Inherits | Views (`SELECT`) | Procedures (`EXECUTE`) |
|---|---|---|---|---|
| `web_public` | `r_public` | — | `v_campaign_balance`, `v_public_statement`, `v_outflow_status`, `v_flex_lookup`, `v_budget_vs_actual`, `v_campaign_history`, `v_owner_retention`, `v_flags_open_public`, `v_organization_list`, `v_public_allocations`, `v_public_evidence` | `sp_register_user`, `sp_login`, `sp_trace_donation`, `sp_report_totals`, `sp_campaign_running_balance`, `sp_rankings` |
| `web_user` | `r_user` | `r_public` | `v_banks` and inherited public views | `sp_get_my_profile`, `sp_my_workspace`, `sp_update_organization`, `sp_request_campaign`, `sp_my_campaign_requests`, `sp_submit_kyc`, `sp_create_organization`, `sp_add_org_member`, `sp_remove_org_member`, `sp_create_campaign`, `sp_update_campaign`, `sp_activate_campaign`, `sp_extend_period`, `sp_close_campaign`, `sp_cancel_campaign`, `sp_delete_campaign`, `sp_create_project`, `sp_update_project`, `sp_delete_project`, `sp_revise_budget`, `sp_create_payment_intent`, `sp_allocate_outflow`, `sp_update_allocation`, `sp_delete_allocation`, `sp_add_evidence`, `sp_delete_evidence`, `sp_get_intent_status`, `sp_my_donations` |
| `web_auditor` | `r_auditor` | `r_public` | `v_flags_open`, `v_audit_log` *(+ `r_public`)* | `sp_correct_transaction`, `sp_get_intent_status`, `sp_resolve_flag`, `sp_detect_flags` |
| `web_admin` | `r_admin` | `r_user` | `v_flags_open`, `v_audit_log`, `v_admin_users`, `v_admin_kyc`, `v_admin_proposals`, `v_admin_config`, `v_pending_intents` and inherited user views | `sp_review_campaign_request`, `sp_update_user`, `sp_get_kyc_detail`, `sp_review_kyc`, `sp_revoke_kyc`, `sp_verify_organization`, `sp_verify_bank_account`, `sp_update_config` *(+ `r_user`)* |
| `web_webhook` | `r_webhook` | — | *(none)* | **`sp_ingest_bank_event` only** (BR-22) |
| `analyst` | `r_readonly` | `r_public` | `v_flags_open`, `v_audit_log`, `report_daily_campaign` *(+ `r_public`)* | *(none for writes; analytics from `r_public`)* |

### Row-level ownership
MySQL grants cannot express *"a KOL may edit only their own campaign."* That check lives inside every write procedure via `p_actor_user_id` and helper functions (`fn_can_manage_campaign`, `fn_is_org_manager`, `fn_is_admin`, `fn_is_auditor`), so ownership is enforced regardless of client.

---

## 2. Field-Level Encryption & Key Handling (D-029, BR-41)

- **Sensitive fields encrypted:** `person.national_id_enc`, `person.phone_enc`, `bank_transaction.counterparty_account_enc`.
- **Algorithm & mode:** `aes-256-cbc` (avoiding MySQL's leaky default `aes-128-ecb`). Sessions set `SET SESSION block_encryption_mode = 'aes-256-cbc';`.
- **Format (`VARBINARY(80)`):** 16-byte random IV (`RANDOM_BYTES(16)`) prepended to AES-256-CBC ciphertext (`CONCAT(iv, AES_ENCRYPT(plaintext, @aes_key, iv))`). Plaintext is capped at 63 bytes so ciphertext + IV always fits `VARBINARY(80)`.
- **Uniqueness with random IV:** Because random IVs produce different ciphertexts for the same national ID, `person.national_id_hash` stores `SHA2(CONCAT(@hash_pepper, normalized_id), 256)` with `UNIQUE (national_id_hash)` (BR-03).
- **Decryption boundary:** Only `sp_get_kyc_detail` (granted exclusively to `r_admin`) calls `fn_decrypt`. Public views never expose encrypted columns or anonymous donor names (BR-40).
- **Key storage:** `@aes_key = UNHEX(SHA2('<AES_KEY>', 256))` and `@hash_pepper` are loaded from `.env` per session; neither is ever committed to the repository.

---

## 3. Password Hashing & Limitations

- Stored as `password_salt = HEX(RANDOM_BYTES(16))` (`CHAR(32)`) and `password_hash = SHA2(CONCAT(password_salt, password), 256)` (`CHAR(64)`).
- **Known limitation:** Fast salted SHA-256 inside MySQL satisfies the course's *"use MySQL encryption functions"* requirement, but a production deployment should use a memory-hard KDF (`bcrypt` / `argon2id` / `scrypt`) in the application layer (and never send plaintext passwords over SQL).

---

## 4. SQL Injection Protection (NFR-07)

- All database writes go through stored procedures with bound parameters (`cursor.callproc(...)`).
- All dynamic reads in Flask use parameterized `%s` placeholders; sort columns are mapped through a static Python whitelist.
- Zero procedures in `db/procedures/` construct SQL via string concatenation (`PREPARE` / `EXECUTE` are never used in runtime procedures).
- Demo payload `' OR '1'='1` in login/search inputs is treated strictly as literal text.

---

## 5. Auditability & Immutability

- **Audit trail (`audit_log`, BR-43):** Trigger-based `AFTER INSERT/UPDATE/DELETE` logging on all 12 mutable tables plus `AFTER UPDATE` on `bank_transaction` (recording `@audit_reason` for auditor corrections).
- Both `CURRENT_USER()` (MySQL account, e.g. `web_user@localhost`) and `@app_user_id` (logged-in application user) are recorded.
- Password salts/hashes and encrypted binary columns are **redacted** (`'[REDACTED]'` / `'[ENCRYPTED]'`) in audit JSON snapshots.
- **Immutability limitation (honest Q&A):** *Can `root` drop the triggers?* Yes — a database superuser can bypass or drop any trigger. The protection is defence in depth: **no application account** has `TRIGGER`, `DROP`, `ALTER`, or direct DML privileges on `bank_transaction`, `audit_log`, `budget_revision`, or `campaign_period_history`, and DDL changes by `root` are visible in server logs.

---

## 6. Privilege Verification

Run `tests/security/test_privileges.py` after provisioning users (see `db/security/README.md`). It connects as each MySQL account and verifies allowed reads/calls succeed and forbidden operations raise MySQL error `1142` (`ER_TABLEACCESS_DENIED_ERROR`) or `1370` (`ER_PROCACCESS_DENIED_ERROR`).

## 7. SQL Injection Tests

Run `python tests/security/test_sqli.py` (reads `.env`). The static part needs no database: it rejects `PREPARE`/`EXECUTE`/`DEALLOCATE` in `db/procedures` and `db/events`, and parses `web/*.py` with `ast` to reject SQL text built with f-strings, `.format()`, `%` or `+`, and any `execute`/`callproc`/`query`/`call_procedure` call whose SQL or procedure name is not a constant. The pass-through wrappers are listed in `ALLOWED` with a reason. The live part (needs `DB_PUBLIC_*` and `DB_USER_*`) sends tautologies, comment-outs, LIKE wildcards and stacked statements to `sp_login`, `sp_flex_lookup` and a parameterized view query. It expects `SQLSTATE 45000` or zero rows, and checks that the public totals are unchanged afterwards.
