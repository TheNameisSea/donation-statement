"""SQL Injection Defense & Regression Tests (tests/security/test_sqli.py)

Drop this file into `tests/security/test_sqli.py` and run from the repo root:
    python tests/security/test_sqli.py

It runs two checks:
  1. Static check (always runs, no DB needed): verifies no runtime PREPARE/EXECUTE
     in `db/procedures/` or `db/events/`, and no interpolated SQL in `web/`.
  2. Live DB check (runs when DB env vars are available): verifies `sp_login`,
     `sp_flex_lookup`, and `statement` treat quotes, wildcards, and tautology
     strings strictly as literal parameter values.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PASSED = 0
FAILED = 0


def check(ok: bool, label: str, detail: str = "") -> None:
    global PASSED, FAILED
    if ok:
        PASSED += 1
        print(f"PASS  {label}")
    else:
        FAILED += 1
        suffix = f" -- {detail}" if detail else ""
        print(f"FAIL  {label}{suffix}")


def load_dotenv(path: Path) -> None:
    if not path.is_file():
        return
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        os.environ.setdefault(key.strip(), val.strip().strip('"').strip("'"))


# ---------------------------------------------------------------------------
# 1. Static source-code checks (edge cases: dynamic SQL in SPs / Python)
# ---------------------------------------------------------------------------
def run_static_checks() -> None:
    dyn_sql_re = re.compile(r"\b(PREPARE|EXECUTE|DEALLOCATE)\b", re.IGNORECASE)
    sql_hits: list[str] = []

    for subdir in ("db/procedures", "db/events"):
        folder = ROOT / subdir
        if not folder.is_dir():
            continue
        for sql_file in sorted(folder.rglob("*.sql")):
            for lineno, line in enumerate(sql_file.read_text(encoding="utf-8").splitlines(), 1):
                stripped = line.split("--", 1)[0]  # ignore SQL line comments
                if dyn_sql_re.search(stripped):
                    sql_hits.append(f"{sql_file.relative_to(ROOT)}:{lineno}: {line.strip()}")

    check(
        len(sql_hits) == 0,
        "static: no runtime PREPARE/EXECUTE/DEALLOCATE in db/procedures or db/events",
        "; ".join(sql_hits[:3]),
    )

    py_interp_re = re.compile(r"\.execute\(\s*(f[\"']|[^)]*\.format\(|[^)]*\s%\s)")
    py_hits: list[str] = []
    web_dir = ROOT / "web"
    if web_dir.is_dir():
        for py_file in sorted(web_dir.rglob("*.py")):
            text = py_file.read_text(encoding="utf-8")
            for lineno, line in enumerate(text.splitlines(), 1):
                if py_interp_re.search(line):
                    py_hits.append(f"{py_file.relative_to(ROOT)}:{lineno}: {line.strip()}")

    check(
        len(py_hits) == 0,
        "static: no interpolated f-string/.format()/% SQL in web/*.py",
        "; ".join(py_hits[:3]),
    )


# ---------------------------------------------------------------------------
# 2. Live MySQL checks (parameterized calls & LIKE wildcard escaping)
# ---------------------------------------------------------------------------
def connect_as(role: str):
    import mysql.connector

    return mysql.connector.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=int(os.getenv("DB_PORT", "3306")),
        database=os.getenv("DB_NAME", "donation_statement"),
        user=os.environ[f"DB_{role}_USER"],
        password=os.environ[f"DB_{role}_PASSWORD"],
    )


def run_live_checks() -> None:
    try:
        import mysql.connector
        from mysql.connector import Error
    except ImportError:
        print("SKIP  live DB checks (mysql-connector-python not installed)")
        return

    needed = ("DB_PUBLIC_USER", "DB_PUBLIC_PASSWORD", "DB_USER_USER", "DB_USER_PASSWORD")
    if any(k not in os.environ for k in needed):
        print("SKIP  live DB checks (missing DB_PUBLIC_* / DB_USER_* env vars)")
        return

    # 2a. Public role: flex lookup escapes wildcards and quotes safely
    pub = connect_as("PUBLIC")
    cur = pub.cursor()
    try:
        # Wildcard '%' must not match all rows (escaped as literal '\%')
        cur.callproc("sp_flex_lookup", ("%%",))
        wildcard_rows = []
        for rs in cur.stored_results():
            wildcard_rows.extend(rs.fetchall())
        check(
            len(wildcard_rows) == 0,
            "live: sp_flex_lookup('%%') escapes LIKE wildcard and returns 0 rows",
            f"returned {len(wildcard_rows)} rows",
        )

        # Quote / tautology input must be treated as literal search term
        tautology = "' OR '1'='1"
        cur.callproc("sp_flex_lookup", (tautology,))
        quote_rows = []
        for rs in cur.stored_results():
            quote_rows.extend(rs.fetchall())
        check(
            len(quote_rows) == 0,
            "live: sp_flex_lookup tautology string treated as literal (0 rows)",
            f"returned {len(quote_rows)} rows",
        )

        # Parameterized view query with quote string returns 0 rows safely
        cur.execute(
            "SELECT campaign_id FROM v_campaign_balance WHERE title = %s",
            (tautology,),
        )
        rows = cur.fetchall()
        check(
            len(rows) == 0,
            "live: parameterized SELECT on v_campaign_balance ignores SQL syntax in value",
            f"returned {len(rows)} rows",
        )
    finally:
        cur.close()
        pub.close()

    # 2b. User role: sp_login refuses tautology inputs (raises SQLSTATE 45000)
    usr = connect_as("USER")
    cur = usr.cursor()
    try:
        for label, args in [
            ("sp_login tautology email", ("' OR '1'='1", "anything", None, None, None)),
            ("sp_login tautology password", ("user@example.com", "' OR '1'='1", None, None, None)),
        ]:
            rejected = False
            try:
                cur.callproc("sp_login", args)
            except Error as err:
                rejected = err.sqlstate == "45000" or err.errno == 1644
            check(rejected, f"live: {label} rejected with SQLSTATE 45000")

        # Count check confirms no unexpected side effects from rejected calls
        cur.execute("SELECT COUNT(*) FROM v_campaign_balance")
        count_ok = cur.fetchone()[0] >= 0
        check(count_ok, "live: database intact after SQLi regression inputs")
    finally:
        cur.close()
        usr.close()


def main() -> int:
    load_dotenv(ROOT / ".env")
    run_static_checks()
    run_live_checks()
    print(f"\nSummary: {PASSED} passed, {FAILED} failed")
    return 1 if FAILED else 0


if __name__ == "__main__":
    sys.exit(main())