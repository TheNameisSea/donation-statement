# Coding Conventions & Templates

Shared rules for SQL and Python so the three of us write code that fits together. The member guides refer to this file; read it before your first PR.

---

## 1. Local environment (everyone)

| Tool | Version | Why |
|---|---|---|
| MySQL Server | **8.0.16 or newer** (8.4 LTS recommended) | Window functions and CTEs need 8.0; `CHECK` constraints are only *enforced* from 8.0.16 |
| MySQL Workbench | 8.x | ERD, running scripts, EXPLAIN visualizer |
| Python | 3.11+ | Flask app, data generator |
| Git | any recent | |

MySQL server settings needed (put in `my.ini` on Windows / `my.cnf` on macOS/Linux, under `[mysqld]`, then restart MySQL):
```ini
event_scheduler = ON          # red-flag detection and report refresh run as MySQL events
local_infile    = 1           # optional: fast bulk loading of generated CSV data
```

### Running the build
`db/build.sql` uses `SOURCE` with paths relative to the **repository root**, so always run it from the root:

```bash
# Git Bash / macOS / Linux
mysql -u root -p < db/build.sql
```
```powershell
# Windows PowerShell has no "<" redirection. Use:
mysql -u root -p -e "source db/build.sql"
```
In MySQL Workbench: File → Open SQL Script → `db/build.sql`. The editor's working folder must be the repo root, so the CLI is more reliable.

---

## 2. SQL naming

| Object | Rule | Example |
|---|---|---|
| Table | singular, `snake_case` | `bank_transaction`, `campaign` |
| Primary key | `<table>_id`, `BIGINT UNSIGNED AUTO_INCREMENT` | `campaign_id` |
| Foreign key column | same name as the referenced PK | `campaign.owner_party_id → party.party_id` (prefix allowed when a role needs naming) |
| Constraint | `pk_`, `fk_<table>_<ref>`, `uq_<table>_<cols>`, `chk_<table>_<rule>` | `fk_project_campaign`, `chk_bank_transaction_amount` |
| Index | `idx_<table>_<cols>` | `idx_bank_transaction_account_occurred` |
| Procedure / function | `sp_<verb>_<noun>` / `fn_<noun>` | `sp_ingest_bank_event`, `fn_can_manage_campaign` |
| Trigger | `trg_<table>_<before/after>_<event>` | `trg_bank_transaction_before_update` |
| View | `v_<purpose>` | `v_public_statement` |
| Event | `ev_<purpose>` | `ev_detect_flags` |
| Procedure parameters | `p_` prefix; local variables `v_` prefix | `p_campaign_id`, `v_balance` |

Common types: money `DECIMAL(15,0)`, timestamps `DATETIME` (store **Vietnam local time, UTC+7**; set `time_zone = '+07:00'` in the session), text `VARCHAR(n)` with `utf8mb4`, encrypted values `VARBINARY(n)`, status/type columns `ENUM(...)`. Justify the ENUM vs. lookup-table choice in the normalization doc.

Every SQL file must be **re-runnable**: start with `DROP ... IF EXISTS` (procedures, triggers, events, users) or use `CREATE OR REPLACE VIEW`.

---

## 3. Stored procedure template

Copy this for every procedure that writes data.

```sql
-- db/procedures/sp_create_project.sql
DROP PROCEDURE IF EXISTS sp_create_project;
DELIMITER //
CREATE PROCEDURE sp_create_project(
    IN  p_actor_user_id BIGINT UNSIGNED,   -- who is calling (from the web session)
    IN  p_campaign_id   BIGINT UNSIGNED,
    IN  p_name          VARCHAR(200),
    IN  p_budget        DECIMAL(15,0),
    OUT p_project_id    BIGINT UNSIGNED
)
BEGIN
    -- Any SQL error: undo everything, then pass the error up to the caller.
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Validate input (clear message = friendly error in the web UI)
    IF p_budget IS NULL OR p_budget <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Budget must be a positive amount';
    END IF;

    -- 2. Check permission: the actor must manage this campaign
    IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
    END IF;

    -- 3. Do the work atomically
    START TRANSACTION;
        INSERT INTO project (campaign_id, name, original_budget)
        VALUES (p_campaign_id, p_name, p_budget);
        SET p_project_id = LAST_INSERT_ID();
    COMMIT;
END //
DELIMITER ;
```

Rules:
- Every write procedure takes **`p_actor_user_id`** first. Ownership ("a KOL may only edit their own campaign") is checked **inside the procedure**, so the rule holds whichever client calls it.
- Errors use `SQLSTATE '45000'` and a message a user can read. The web layer shows `MESSAGE_TEXT` directly.
- Never build SQL by concatenating parameters. If dynamic SQL is truly needed, use `PREPARE ... USING`.
- Read-only queries for the UI go through **views**, not procedures, unless they need parameters that a view can't take.
- **Stored functions** (`fn_*`) must declare `READS SQL DATA` (or `DETERMINISTIC` / `NO SQL` when true). MySQL 8 has binary logging on by default and rejects functions without these with error 1418.
- Procedures that use `START TRANSACTION` must not be called inside another open transaction: MySQL silently commits the outer one. Keep each procedure as the transaction boundary.

---

## 4. SQL test pattern

MySQL has no test framework, so we use two helper procedures in `tests/sql/00_helpers.sql`:

```sql
DROP PROCEDURE IF EXISTS t_assert;
DELIMITER //
CREATE PROCEDURE t_assert(IN p_test VARCHAR(255), IN p_ok BOOLEAN)
BEGIN
    SELECT IF(p_ok, CONCAT('PASS  ', p_test), CONCAT('FAIL  ', p_test)) AS result;
END //

-- Runs p_sql and PASSES only if it raises an error.
DROP PROCEDURE IF EXISTS t_expect_error //
CREATE PROCEDURE t_expect_error(IN p_test VARCHAR(255), IN p_sql TEXT)
BEGIN
    DECLARE v_failed BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION SET v_failed = TRUE;
    SET @t_sql = p_sql;
    PREPARE t_stmt FROM @t_sql;
    EXECUTE t_stmt;
    DEALLOCATE PREPARE t_stmt;
    CALL t_assert(p_test, v_failed);
END //
DELIMITER ;
```

Usage in a test file:
```sql
-- tests/sql/test_constraints.sql
CALL t_expect_error('evidence must reference an existing transaction',
  'INSERT INTO evidence (txn_id, evidence_type, url, uploaded_by_user_id) VALUES (999999, ''INVOICE'', ''x'', 1)');

CALL t_assert('refund total never exceeds donation',
  (SELECT COUNT(*) FROM v_refund_check WHERE refunded > donated) = 0);
```

- Run tests on a **fresh build**: `db/build.sql` first, then `tests/sql/run_all.sql`, which sources every test file. Any `FAIL` line means the PR is not ready.
- Caution: `t_expect_error` also "passes" if your test SQL has a typo, because a typo is an error too. Run the statement once by hand to check it fails for the *right* reason.

---

## 5. Python (Flask) rules

- Driver: `mysql-connector-python`. **No ORM** (D-024).
- Every query parameterized:
  ```python
  cur.execute("SELECT * FROM v_public_statement WHERE campaign_id = %s", (campaign_id,))  # ✅
  cur.execute(f"SELECT * FROM v_public_statement WHERE campaign_id = {campaign_id}")      # ❌ never
  ```
- Writes call procedures, and OUT parameters come back from `callproc`:
  ```python
  result = cur.callproc("sp_create_project", (user_id, campaign_id, name, budget, 0))
  project_id = result[4]          # index of the OUT parameter
  conn.commit()
  ```
- A MySQL error with SQLSTATE `45000` is a business-rule message. Show `err.msg` to the user. Any other error should log the details and show a generic message.
- Secrets (DB passwords, AES key, webhook secret) come only from `.env`, never from code.
- Format: `black` + `ruff` if you have them; otherwise just stay consistent.

---

## 6. Where things are documented

| What | File | Owner |
|---|---|---|
| Requirements | `docs/design/requirements.md` | A |
| ERD (image + source) | `docs/design/erd.*` | A |
| Data dictionary, normalization | `docs/design/data-dictionary.md`, `normalization.md` | A |
| Procedure signatures, view columns, webhook payload | `docs/design/interface-contract.md` | B |
| Security design | `docs/design/security.md` | B |
| Red-flag rules | `docs/design/red-flags.md` | A |
| Performance report | `docs/design/performance.md` | A |
| How to run the web app | `web/README.md` | C |
| Demo script | `docs/demo-script.md` | C |
