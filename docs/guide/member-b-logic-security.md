# Member B (Pham Duy Phat): Database Logic & Security

**You own:** the interface contract, stored procedures and functions, triggers, MySQL roles/users/grants, encryption, views and analytics SQL, and the reporting summary table.
**Rubric areas you drive:** 2. Implementation of DB Entities (4 pts), 4. Security Configuration (3 pts).
**Main reviewer of your work:** Member A (owns the schema you build on). C reviews your security setup and views, because C's app runs on them.

**Read first:** [`../idea.md`](../idea.md), [`../../DECISION.md`](../../DECISION.md), [github-workflow.md](github-workflow.md), [conventions.md](conventions.md) (procedure template and test pattern).

## Your tasks at a glance

| ID | Task | Due | Depends on | Blocks | Reviewer |
|---|---|---|---|---|---|
| T0 | Topic registration (shared) | Sun Dec 13 | — | — | all |
| B0 | Interface contract | Wed Dec 16 | A2 | B1, B4, C2, C3, C4 | A + C |
| B1 | Core stored procedures | Sun Dec 20 | A3, B0 | A4 part 2, A5, B3, B4, C2, C3 | A |
| B2 | Triggers | Sun Dec 20 | A3 | A5, C5 | A |
| B3 | Security: roles, users, grants, encryption | Mon Dec 21 | A3, B1 | C5 (and C's `.env`) | C |
| B4 | Views, analytics & reporting | Tue Dec 22 | A3, B1, A4 | A5, A6, C4 | C |
| S1/S2 | Report, slides, presentation | Dec 27 / 28 | — | — | all |

---

## T0 — Topic registration · Sun Dec 13

Review the README and the Proposed decisions in DECISION.md, especially the ones that affect you: D-010, D-011, D-018 to D-021, and D-026 to D-030. Comment or approve.

---

## B0 — Interface contract · Wed Dec 16

**Why:** C can't wait until Dec 20 to start calling procedures. The contract fixes the names, parameters, errors and view columns in advance, so C builds the web app against it with stubs while you implement. It's also the reference A checks the schema against.

**Steps**
1. **Start from the screens, not the tables.** List every page C will build (C2–C4 in [member-c-web.md](member-c-web.md)). For each, write down the data it shows (→ a **view**, or a read procedure if it needs parameters) and the actions it performs (→ a **write procedure**).
2. **For every procedure, write:**
   ```markdown
   ### sp_create_payment_intent
   - **Called by:** web_user (any logged-in user) — see B3
   - **IN:** p_actor_user_id BIGINT UNSIGNED, p_campaign_id BIGINT UNSIGNED,
            p_amount DECIMAL(15,0), p_is_anonymous BOOLEAN
   - **OUT:** p_intent_id BIGINT UNSIGNED, p_ref_code VARCHAR(16), p_expires_at DATETIME
   - **Does:** creates a PENDING intent with a unique ref code, valid for 30 minutes
   - **Errors (SQLSTATE 45000):** 'Campaign is not accepting donations', 'Amount must be positive'
   ```
3. **For every view:** name, columns with meaning, who may read it, and whether it's public.
4. **Define the webhook payload** that the mock bank sends (C3), the web app receives, and `sp_ingest_bank_event` stores. It's loosely modelled on SePay/Casso, but it's **our** format:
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
5. **Error message list:** collect every `SIGNAL` message in one table so C can test that each is shown properly.

**Done when**
- [ ] Every page in C's guide maps to views or procedures in the contract
- [ ] Every procedure has its caller role, parameters, behaviour and errors
- [ ] The webhook payload is defined

**Hand-off:** PR `[B0] Interface contract` → **A** (does the schema support all of this?) **and C** (does it cover every page?) both approve. After merging, **every signature or view-column change must update this file in the same PR and tag C.**

---

## B1 — Core stored procedures · Sun Dec 20

**Why:** All business logic lives in the database (rubric 2), and the web app only calls procedures. That makes the rules hold regardless of client and makes least-privilege security possible (B3).

**Write every procedure from the template in [conventions.md §3](conventions.md):** actor first, validate, check permission, then a transaction.

**Helpers first** (`db/procedures/fn_helpers.sql`): `fn_can_manage_campaign(user, campaign)`, `fn_is_authorized(user)`, `fn_config_int(key)`, `fn_config_decimal(key)`. All declared `READS SQL DATA`.

**Procedure groups**

| Group | Procedures | Key rules |
|---|---|---|
| Accounts | `sp_register_user`, `sp_login`, `sp_submit_kyc`, `sp_review_kyc` | Password salted + hashed (B3). KYC stores national ID encrypted + hash (D-029). Only an admin reviews. |
| Organizations | `sp_create_organization`, `sp_add_org_member`, `sp_remove_org_member` | Creator becomes the first manager |
| Campaigns | `sp_create_campaign`, `sp_update_campaign`, `sp_extend_period`, `sp_close_campaign` | Create the campaign **and** its monitored bank account in **one** transaction (1:1). `sp_update_campaign` may change only text fields; dates change only through `sp_extend_period`, which writes `campaign_period_history` (D-014). Only KYC-approved persons or org managers may create (D-023). |
| Projects | `sp_create_project`, `sp_update_project`, `sp_delete_project`, `sp_revise_budget` | Delete is allowed only if no spending is tagged to the project. Budget changes are always a new `budget_revision` row (D-017). |
| Money in/out | `sp_create_payment_intent`, `sp_ingest_bank_event`, `sp_explain_outflow`, `sp_reverse_entry` | See below |

**Deletes:** the course requires delete operations. Allow them where nothing financial depends on the row (a draft campaign with no transactions, a project with no spending, an org member). Anything with money attached is **closed/cancelled** instead, and the error message says why.

### `sp_create_payment_intent`
- Ref code: `'DN'` + 8 uppercase hex characters, e.g. `CONCAT('DN', UPPER(HEX(RANDOM_BYTES(4))))`. Retry if it collides with the UNIQUE index. Keep it short and alphanumeric only: bank apps cut long messages and strip special characters.
- Expires after 30 minutes. A late payment is still recorded (D-004); it just no longer matches the intent and becomes `ANONYMOUS_IN`.

### `sp_ingest_bank_event`: the heart of the system
Input: the webhook payload fields. Output: `p_result` (`'CREATED'` / `'DUPLICATE'`) and `p_entry_id`.

1. **Find the campaign** by `(bank_bin, account_number)` in `monitored_bank_account`. Unknown account → SIGNAL error.
2. **Idempotency (D-005):** insert into `bank_event`. If `(account_id, bank_txn_id)` already exists, return `'DUPLICATE'` **without error**: the bank retries, and that's not a failure. Use a handler for error 1062:
   ```sql
   DECLARE CONTINUE HANDLER FOR 1062 SET v_duplicate = TRUE;
   ```
   The UNIQUE constraint is the real guarantee; checking with a SELECT first is not enough when two retries arrive at once.
3. **Classify the event:**
   | Direction | Condition | Ledger type |
   |---|---|---|
   | IN | counterparty account is another monitored account | `TRANSFER_IN` |
   | IN | content contains a ref code of a **PENDING** intent for this campaign | `DONATION` (mark the intent `MATCHED`) |
   | IN | otherwise | `ANONYMOUS_IN` |
   | OUT | counterparty account is another monitored account | `TRANSFER_OUT` |
   | OUT | otherwise | `OUTFLOW` (waits for an explanation, D-028) |

   Find the ref code anywhere in the message, because bank apps add text: `REGEXP_SUBSTR(UPPER(p_content), 'DN[0-9A-F]{8}')`.
4. **Linking transfers under append-only (D-016):** the two halves can arrive in either order, and the first row can never be updated. So the **second** row to arrive stores `related_entry_id` pointing at the first unlinked opposite half with the same amount and accounts within 3 days. A pair is "row X references row Y". A `TRANSFER_OUT` that nothing references after N days is what A5 flags.
5. **Insert the ledger entry** with the amount from the bank (D-004). Steps 2–5 happen in **one transaction**.

### `sp_explain_outflow`
- The entry must be an `OUTFLOW` of a campaign the actor manages.
- Purpose (D-028): `PROJECT_SPEND` needs a project **of the same campaign**; `OPERATING_COST` needs no project (D-019); `REFUND` needs `refunded_entry_id` pointing to a `DONATION` of the same campaign. The trigger in B2 enforces the refund cap.
- The explanation may be edited (typos happen); every edit is captured by the audit trigger.

### `sp_reverse_entry`
- Auditor/admin only. Inserts a `REVERSAL` with `reverses_entry_id`, the same amount and a mandatory reason. Each entry can be reversed only once (UNIQUE on `reverses_entry_id`).

**Tests** (`tests/sql/test_procedures.sql`): for each procedure, one success case and at least one failure case. For ingestion, test all five classification rows, a duplicate delivery, a wrong amount, a missing ref code, and both transfer arrival orders.

**Done when**
- [ ] Every procedure in the contract exists, matches its signature, and follows the template
- [ ] All tests print `PASS`
- [ ] No procedure builds SQL by string concatenation
- [ ] `build.sql` sources your files in the `[B]` section

**Hand-off:** PR `[B1] Core procedures` → **A** reviews against the business rules. When merged, tell **A** (they start seeding money, A4 part 2) and **C** (they can swap stubs for real calls).

---

## B2 — Triggers · Sun Dec 20

**Why:** Procedures can be bypassed by anyone with direct table access; triggers can't. This is where "history cannot be rewritten" (D-006) is guaranteed. The course also requires at least one audit/validation trigger.

**Basics to know**
- `BEFORE` triggers can validate and reject (`SIGNAL`) or adjust `NEW`; `AFTER` triggers see the final row and are used for logging.
- `OLD` is the row before the change and `NEW` the row after. A trigger can't modify the table it's defined on, and `SIGNAL` in a trigger aborts the whole statement.
- If a rule involves only columns of the same row (like date order), use a **CHECK** constraint (A3), not a trigger.

**Triggers to write**
1. **Append-only (D-006):** `BEFORE UPDATE` and `BEFORE DELETE` on `ledger_entry`, `bank_event`, `campaign_period_history`, `budget_revision`, `audit_log`:
   ```sql
   DROP TRIGGER IF EXISTS trg_ledger_entry_before_update;
   DELIMITER //
   CREATE TRIGGER trg_ledger_entry_before_update
   BEFORE UPDATE ON ledger_entry FOR EACH ROW
   BEGIN
     SIGNAL SQLSTATE '45000'
       SET MESSAGE_TEXT = 'ledger_entry is append-only; use sp_reverse_entry to correct';
   END //
   DELIMITER ;
   ```
2. **Refund cap (D-015):** `BEFORE INSERT` / `BEFORE UPDATE` on `outflow_explanation` when the purpose is `REFUND`: (refunds already linked to that donation + this outflow's amount) ≤ the donation amount.
3. **Cross-table validation:** an explanation may only be attached to an `OUTFLOW` entry; `PROJECT_SPEND` must name a project of the same campaign.
4. **Audit log:** `AFTER INSERT/UPDATE/DELETE` on the mutable tables (`campaign`, `project`, `user_account`, `person`, `organization`, `org_member`, `outflow_explanation`, `flag`, `system_config`). Write `JSON_OBJECT(...)` of the old and new rows into `audit_log`.
   - `CURRENT_USER()` only tells you **which MySQL user** made the change (e.g. `web_user`), not which person. So C's app runs `SET @app_user_id = <logged-in user id>` on each request, and the trigger stores both. Agree on this with C.

**Tests** (`tests/sql/test_triggers.sql`): UPDATE and DELETE on each append-only table fail **even as root**. An over-refund fails. An explanation on an incoming entry fails. One change to each audited table produces one `audit_log` row with the right old/new data.

**Q&A to prepare:** *"Can't root just drop the trigger?"* Yes, root can do anything. The point is that **no application account has the privilege** (B3), and dropping a trigger is itself visible in the server logs. Document this honestly in `security.md`.

**Hand-off:** PR `[B2] Triggers` → **A** reviews.

---

## B3 — Security: roles, users, grants, encryption · Mon Dec 21

**Why:** Worth 3 points. The course explicitly asks for least-privilege MySQL accounts, encrypted sensitive fields and SQL-injection protection, and the grader wants to see these **in the database**, not only in the app.

### 1. Roles and users (D-026)
The web app doesn't use one all-powerful user: it picks a MySQL user based on who's logged in. Procedures and views run with their **definer's** rights (`SQL SECURITY DEFINER`, MySQL's default), so app users only need `EXECUTE` and `SELECT` on views, **never** direct table access.

| MySQL user | Role | Granted |
|---|---|---|
| `web_public` | `r_public` | SELECT on public views only |
| `web_user` | `r_user` | `r_public` + EXECUTE on donor / authorized-person / org-manager procedures |
| `web_auditor` | `r_auditor` | `r_public` + SELECT on all views incl. flags/audit, EXECUTE on `sp_resolve_flag`, `sp_reverse_entry` |
| `web_admin` | `r_admin` | `r_user` + EXECUTE on admin procedures (KYC review, config) — **still no table writes** |
| `web_webhook` | `r_webhook` | EXECUTE on `sp_ingest_bank_event` **only** |
| `analyst` | `r_readonly` | SELECT on views, for reporting tools/humans |

```sql
CREATE ROLE IF NOT EXISTS r_public, r_user;
GRANT SELECT ON donation_statement.v_public_statement TO r_public;
GRANT r_public TO r_user;
GRANT EXECUTE ON PROCEDURE donation_statement.sp_create_payment_intent TO r_user;
CREATE USER IF NOT EXISTS 'web_user'@'localhost' IDENTIFIED BY '<from .env, not committed>';
GRANT r_user TO 'web_user'@'localhost';
SET DEFAULT ROLE ALL TO 'web_user'@'localhost';
```
Passwords must not be committed. The security script reads them from session variables set by a small local, git-ignored file, or prompts for them. Document how in `db/security/README.md`.

Ownership ("a KOL may edit only their own campaign") is a row-level rule that MySQL grants can't express. It's enforced inside procedures through `p_actor_user_id` (conventions.md §3). Say so in `security.md`.

### 2. Encryption (D-029)
- Mode: `aes-256-cbc` (the default `aes-128-ecb` leaks patterns). Set `block_encryption_mode = 'aes-256-cbc'` in `my.ini` or per session.
- Key: `UNHEX(SHA2(<secret>, 256))`, with the secret from `.env`. The app runs `SET @aes_key = ...` when it opens a connection, and **the key is never in a committed file**.
- Store a random IV with each value: `CONCAT(iv, AES_ENCRYPT(text, @aes_key, iv))` with `iv = RANDOM_BYTES(16)`; decrypt with `AES_DECRYPT(SUBSTRING(v, 17), @aes_key, SUBSTRING(v, 1, 16))`. Wrap these in `fn_encrypt` / `fn_decrypt`, which SIGNAL if `@aes_key` is NULL.
- Because each value has a random IV, the same national ID encrypts differently every time, so `UNIQUE` can't work on it. Store `national_id_hash = SHA2(CONCAT(@hash_pepper, normalized_id), 256)` with `UNIQUE` for duplicate checks.
- **Who may decrypt:** only the admin KYC-review procedure. Nothing public ever returns decrypted data.

### 3. Passwords
`salt = HEX(RANDOM_BYTES(16))`, `hash = SHA2(CONCAT(salt, password), 256)`, both stored, compared in `sp_login`. This meets the course requirement ("MySQL encryption functions"). In `security.md`, note that bcrypt/argon2 in the application would be stronger; graders like seeing that you know the limitation.

### 4. SQL injection
Everything is parameterized (conventions.md §5) and goes through procedures, so user input never becomes SQL text. Prepare a **demo**: entering `' OR '1'='1` in the login and search forms is treated as plain text and fails safely.

### Deliverables
`db/security/01_roles.sql`, `db/security/02_users.sql`, `db/procedures/fn_crypto.sql`, `docs/design/security.md` (privilege matrix, encryption design, key handling, injection protection, limitations), `tests/security/test_privileges.py`. The tests need several MySQL logins, so use a small Python script that connects as each user and attempts something forbidden, e.g. `web_public` running `INSERT INTO ledger_entry` or `web_user` calling an admin procedure; each attempt must be denied.

**Done when**
- [ ] Each web user can do exactly what its role needs and nothing more (privilege tests pass)
- [ ] No sensitive value is readable in plain text in the tables
- [ ] No password, key or pepper in any committed file

**Hand-off:** PR `[B3] Security` → **C** reviews (C's app must work with these users). C then puts the users' passwords in their local `.env`.

---

## B4 — Views, analytics & reporting · Tue Dec 22

**Why:** The course requires GROUP BY + window functions for daily/monthly/yearly statistics and views or materialized tables for reports. These views are also everything the public sees, so they **are** the product.

### 1. Core views
| View | Content | Readable by |
|---|---|---|
| `v_campaign_balance` | per campaign: received, disbursed, refunded, held | public |
| `v_public_statement` | every ledger entry of a campaign: time, type, amount, donor display (**"Anonymous"** if the intent was anonymous, D-022), explanation | public |
| `v_flex_lookup` | ref code / donor display name → confirmed amount, campaign, time | public |
| `v_budget_vs_actual` | per project: original budget, current budget (latest revision), spent, % used, number of revisions | public |
| `v_campaign_history` | period extensions and budget revisions, merged into one timeline | public |
| `v_owner_retention` | retention aggregated per owner across campaigns (D-013) | public |
| `v_flags_open` | open flags with campaign and owner | public (summary), auditor (details) |

Views can't take parameters. Per-user pages such as "my donations" are read procedures (`sp_my_donations(p_actor_user_id)`).

### 2. Reporting summary table: the "materialized view"
- `report_daily_campaign (campaign_id, day, total_in, total_out, n_donations)`, refreshed by event `ev_refresh_reports` (e.g. every 10 minutes, recomputing only the last 2 days, so it's incremental and cheap).
- Monthly and yearly reports read from this table instead of scanning the ledger. That's an optimization A6 will measure. No FKs on it, so A6 may partition it.

### 3. Analytics queries (read procedures with parameters, used by C's dashboards)
- **Daily / monthly / yearly totals** with `GROUP BY`, plus `WITH ROLLUP` for subtotals.
- **Running balance**:
  ```sql
  SELECT campaign_id, created_at, entry_type, amount,
         SUM(CASE WHEN entry_type IN ('DONATION','ANONYMOUS_IN','TRANSFER_IN') THEN amount ELSE -amount END)
           OVER (PARTITION BY campaign_id ORDER BY created_at, entry_id) AS running_balance
  FROM ledger_entry
  WHERE campaign_id = p_campaign_id;
  ```
  (Remember reversals: a reversal cancels its original. Decide and document how they're counted.)
- **Month-over-month change** with `LAG()`; **rankings** of campaigns by money raised, speed of disbursement and explained-spend ratio with `RANK()` / `DENSE_RANK()`; **top donors** (non-anonymous) with `ROW_NUMBER()`.

### 4. Donation trace (recursive CTE)
Money is fungible: once 500k lands in a campaign, you can't say which exact coins left. So the trace answers an honest question: *"the campaign you gave to sent money to these campaigns, which spent it on these projects"*. It walks the transfer graph from the donor's campaign:
```sql
WITH RECURSIVE flow (campaign_id, depth, path) AS (
  SELECT p_campaign_id, 0, CAST(p_campaign_id AS CHAR(500))
  UNION ALL
  SELECT dst.campaign_id, f.depth + 1, CONCAT(f.path, '>', dst.campaign_id)
  FROM flow f
  JOIN ledger_entry o   ON o.campaign_id = f.campaign_id AND o.entry_type = 'TRANSFER_OUT'
  JOIN ledger_entry dst ON (dst.related_entry_id = o.entry_id OR o.related_entry_id = dst.entry_id)
                       AND dst.entry_type = 'TRANSFER_IN'
  WHERE f.depth < 5
    AND FIND_IN_SET(dst.campaign_id, REPLACE(f.path, '>', ',')) = 0   -- no cycles
)
SELECT ... ;
```
Explain this limitation on the trace page and in Q&A: it's the honest answer to "where did my money go".

**Tests:** check view totals against hand-calculated numbers for the sample campaigns, and check that the summary table equals a live aggregation after a refresh.

**Done when**
- [ ] All views and report procedures in the contract exist and return correct numbers on sample data
- [ ] GROUP BY + at least 3 different window functions are used
- [ ] The event refreshes the summary table; the refresh is documented
- [ ] Public views never expose anonymous donors' names or any decrypted data

**Hand-off:** PR `[B4] Views and analytics` → **C** reviews (C builds the dashboards on it). Tell **A** your heaviest queries; they're A6's tuning targets.

---

## S1 / S2 — Report, slides, presentation

- Your report sections: procedures and triggers (with the business-rule table from A1), security design, analytics.
- Your presentation part (≈ 4 min): the ingestion flow, the live "even admin can't edit the ledger" demo, and the role/privilege matrix.
- Q&A prep: definer rights, why triggers as well as procedures, idempotency, the fungibility limit of the trace.

---

### What others are waiting on from you

| Who | Needs | By |
|---|---|---|
| C | Interface contract + webhook payload | Dec 16 |
| A, C | Procedures merged (A seeds money through them; C swaps stubs) | Dec 20 |
| C | `@app_user_id` convention for audit (agree early) | Dec 17 |
| C | MySQL users per role, documented | Dec 21 |
| C, A | Views, summary table, report procedures | Dec 22 |
