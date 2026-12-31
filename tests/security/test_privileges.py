"""tests/security/test_privileges.py : verify least-privilege MySQL role grants (task B3, D-026).

Usage:
    # Ensure .env (or env vars) has DB_HOST, DB_PORT, DB_NAME, DB_*_USER, DB_*_PASSWORD
    python tests/security/test_privileges.py
"""
import os
import sys

try:
    import mysql.connector
    from mysql.connector import Error
except ImportError:
    print("Install mysql-connector-python: pip install mysql-connector-python")
    sys.exit(2)


def load_dotenv(path=".env"):
    if not os.path.exists(path):
        return
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            os.environ.setdefault(k.strip(), v.strip())


def connect_as(role_key):
    return mysql.connector.connect(
        host=os.getenv("DB_HOST", "localhost"),
        port=int(os.getenv("DB_PORT", "3306")),
        database=os.getenv("DB_NAME", "donation_statement"),
        user=os.environ[f"DB_{role_key}_USER"],
        password=os.environ[f"DB_{role_key}_PASSWORD"],
        connection_timeout=5,
        charset="utf8mb4",
    )


def assert_denied(label, conn, sql, allowed_errnos=(1142, 1370, 1227)):
    cur = conn.cursor()
    try:
        cur.execute(sql)
        cur.fetchall()
        print(f"FAIL  {label} (unexpectedly succeeded)")
        return False
    except Error as err:
        if err.errno in allowed_errnos:
            print(f"PASS  {label} (denied: errno {err.errno})")
            return True
        print(f"FAIL  {label} (wrong error {err.errno}: {err.msg})")
        return False
    finally:
        cur.close()


def assert_allowed(label, conn, sql):
    cur = conn.cursor()
    try:
        cur.execute(sql)
        cur.fetchall()
        print(f"PASS  {label}")
        return True
    except Error as err:
        print(f"FAIL  {label} (errno {err.errno}: {err.msg})")
        return False
    finally:
        cur.close()


def main():
    load_dotenv()
    checks = []

    roles = ["PUBLIC", "USER", "AUDITOR", "ADMIN", "WEBHOOK"]
    conns = {}
    for r in roles:
        try:
            conns[r] = connect_as(r)
        except (KeyError, Error) as err:
            print(f"SKIP  Could not connect as {r}: {err}")

    if not conns:
        print("No database logins available. Provision users via db/security/README.md and configure .env.")
        sys.exit(1)

    if "PUBLIC" in conns:
        c = conns["PUBLIC"]
        checks.append(assert_allowed("web_public can read v_public_statement", c, "SELECT * FROM v_public_statement LIMIT 1"))
        checks.append(assert_allowed("web_public can read v_campaign_balance", c, "SELECT * FROM v_campaign_balance LIMIT 1"))
        checks.append(assert_allowed("web_public can read v_campaign_visibility", c, "SELECT * FROM v_campaign_visibility LIMIT 1"))
        checks.append(assert_denied("web_public cannot read campaign_request", c, "SELECT * FROM campaign_request LIMIT 1"))
        checks.append(assert_denied("web_public cannot read v_admin_proposals", c, "SELECT * FROM v_admin_proposals LIMIT 1"))
        checks.append(assert_denied("web_public cannot read audit_log", c, "SELECT * FROM audit_log LIMIT 1"))
        checks.append(assert_denied("web_public cannot read person", c, "SELECT * FROM person LIMIT 1"))
        checks.append(assert_denied("web_public cannot read v_audit_log", c, "SELECT * FROM v_audit_log LIMIT 1"))
        checks.append(assert_denied("web_public cannot INSERT bank_transaction", c,
            "INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, occurred_at, txn_type) VALUES (1,'X','IN',1,NOW(),'ANONYMOUS_IN')"))
        checks.append(assert_denied("web_public cannot CALL sp_ingest_bank_event", c,
            "CALL sp_ingest_bank_event('X','970436','1031000001','IN',1,'',NULL,NULL,NULL,NOW(),@r,@t)"))

    if "USER" in conns:
        c = conns["USER"]
        checks.append(assert_allowed("web_user can read v_flex_lookup", c, "SELECT * FROM v_flex_lookup LIMIT 1"))
        checks.append(assert_denied("web_user cannot read v_audit_log", c, "SELECT * FROM v_audit_log LIMIT 1"))
        checks.append(assert_denied("web_user cannot UPDATE campaign", c, "UPDATE campaign SET title='hacked' WHERE campaign_id=1"))
        checks.append(assert_denied("web_user cannot CALL sp_review_kyc", c, "CALL sp_review_kyc(1, 1, 'APPROVED', NULL)"))
        checks.append(assert_denied("web_user cannot CALL sp_get_kyc_detail", c, "CALL sp_get_kyc_detail(1, 1)"))
        checks.append(assert_denied("web_user cannot CALL sp_ingest_bank_event", c,
            "CALL sp_ingest_bank_event('X','970436','1031000001','IN',1,'',NULL,NULL,NULL,NOW(),@r,@t)"))

    if "AUDITOR" in conns:
        c = conns["AUDITOR"]
        checks.append(assert_allowed("web_auditor can read v_flags_open", c, "SELECT * FROM v_flags_open LIMIT 1"))
        checks.append(assert_allowed("web_auditor can read v_audit_log", c, "SELECT * FROM v_audit_log LIMIT 1"))
        checks.append(assert_denied("web_auditor cannot DELETE bank_transaction", c, "DELETE FROM bank_transaction WHERE txn_id=1"))
        checks.append(assert_denied("web_auditor cannot CALL sp_review_kyc", c, "CALL sp_review_kyc(2, 1, 'APPROVED', NULL)"))
        checks.append(assert_denied("web_auditor cannot CALL sp_ingest_bank_event", c,
            "CALL sp_ingest_bank_event('X','970436','1031000001','IN',1,'',NULL,NULL,NULL,NOW(),@r,@t)"))

    if "ADMIN" in conns:
        c = conns["ADMIN"]
        checks.append(assert_allowed("web_admin can read v_flags_open", c, "SELECT * FROM v_flags_open LIMIT 1"))
        checks.append(assert_allowed("web_admin can read v_audit_log", c, "SELECT * FROM v_audit_log LIMIT 1"))
        checks.append(assert_denied("web_admin cannot directly UPDATE bank_transaction", c, "UPDATE bank_transaction SET amount=1 WHERE txn_id=1"))
        checks.append(assert_denied("web_admin cannot directly DELETE audit_log", c, "DELETE FROM audit_log LIMIT 1"))
        checks.append(assert_denied("web_admin cannot CALL sp_ingest_bank_event", c,
            "CALL sp_ingest_bank_event('X','970436','1031000001','IN',1,'',NULL,NULL,NULL,NOW(),@r,@t)"))

    if "WEBHOOK" in conns:
        c = conns["WEBHOOK"]
        checks.append(assert_denied("web_webhook cannot read v_public_statement", c, "SELECT * FROM v_public_statement LIMIT 1"))
        checks.append(assert_denied("web_webhook cannot read bank_transaction", c, "SELECT * FROM bank_transaction LIMIT 1"))
        checks.append(assert_denied("web_webhook cannot CALL sp_review_kyc", c, "CALL sp_review_kyc(1, 1, 'APPROVED', NULL)"))
        checks.append(assert_denied("web_webhook cannot CALL sp_allocate_outflow", c, "CALL sp_allocate_outflow(1,1,'OPERATING_COST',NULL,NULL,1,NULL,@a)"))

    for c in conns.values():
        c.close()

    passed = sum(1 for x in checks if x)
    print(f"\nPrivilege checks: {passed}/{len(checks)} passed")
    sys.exit(0 if passed == len(checks) and checks else 1)


if __name__ == "__main__":
    main()
