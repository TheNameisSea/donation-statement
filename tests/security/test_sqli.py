"""SQL injection defense and regression tests (B3).

Run from the repo root (reads .env if present):
    python tests/security/test_sqli.py

1. Static checks (no database needed):
   - no dynamic SQL (PREPARE / EXECUTE / DEALLOCATE) in db/procedures or db/events;
   - in web/*.py (parsed with ast, so multi-line calls count): no SQL text built with an f-string,
     .format(), % or +, and every execute / callproc / query / call_procedure call gets a constant
     SQL text or procedure name. The few pass-through wrappers are listed in ALLOWED with a reason.
2. Live checks (when DB_PUBLIC_* and DB_USER_* are set): sp_login, sp_flex_lookup and a
   parameterized view query treat quotes, comments, wildcards and tautologies as literal values,
   and the public totals are unchanged afterwards.
"""
from __future__ import annotations

import ast
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PASSED = 0
FAILED = 0

SQL_WORDS = re.compile(r"\b(SELECT|INSERT|UPDATE|DELETE|REPLACE|CALL|WHERE|FROM|ORDER BY)\b", re.I)
SQL_SINKS = {"execute", "executemany", "callproc", "query", "call_procedure"}
# (file, enclosing function): why a non-constant first argument is safe there
ALLOWED = {
    ("web/data/workspace.py", "query"): "wrapper: passes its sql argument to cur.execute(sql, params)",
    ("web/data/workspace.py", "read"): "local helper: callers pass constant SQL text",
    ("web/data/campaigns.py", "call_procedure"): "wrapper: passes its name argument to cur.callproc",
    ("web/dashboard.py", "apply_action"): "'sp_' + action, only after `action not in actions` (allowlist)",
}
SEEDED_EMAIL = "admin@example.com"  # db/seed/02_sample_entities.sql


def check(ok: bool, label: str, detail: str = "") -> None:
    global PASSED, FAILED
    if ok:
        PASSED += 1
        print(f"PASS  {label}")
    else:
        FAILED += 1
        print(f"FAIL  {label}" + (f" -- {detail}" if detail else ""))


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
# 1. Static checks
# ---------------------------------------------------------------------------
def literal_text(node: ast.AST) -> str:
    """The constant string parts of an expression (f-string pieces, both sides of + or %)."""
    if isinstance(node, ast.Constant) and isinstance(node.value, str):
        return node.value
    if isinstance(node, ast.JoinedStr):
        return "".join(literal_text(v) for v in node.values)
    if isinstance(node, ast.BinOp):
        return literal_text(node.left) + " " + literal_text(node.right)
    if isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr == "format":
        return literal_text(node.func.value)
    return ""


def is_built_string(node: ast.AST) -> bool:
    if isinstance(node, ast.JoinedStr):
        return any(isinstance(v, ast.FormattedValue) for v in node.values)
    if isinstance(node, ast.BinOp) and isinstance(node.op, (ast.Add, ast.Mod)):
        return True
    return isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr == "format"


def enclosing_functions(tree: ast.AST) -> dict[ast.AST, str]:
    owner: dict[ast.AST, str] = {}

    def visit(node: ast.AST, name: str) -> None:
        for child in ast.iter_child_nodes(node):
            here = child.name if isinstance(child, (ast.FunctionDef, ast.AsyncFunctionDef)) else name
            owner[child] = here
            visit(child, here)

    visit(tree, "<module>")
    return owner


def run_static_checks() -> None:
    dyn_sql_re = re.compile(r"\b(PREPARE|EXECUTE|DEALLOCATE)\b", re.IGNORECASE)
    sql_hits: list[str] = []
    for subdir in ("db/procedures", "db/events"):
        folder = ROOT / subdir
        for sql_file in sorted(folder.rglob("*.sql")) if folder.is_dir() else []:
            text = re.sub(r"/\*.*?\*/", "", sql_file.read_text(encoding="utf-8"), flags=re.S)
            for lineno, line in enumerate(text.splitlines(), 1):
                code = re.split(r"--|#", line, maxsplit=1)[0]
                if dyn_sql_re.search(code):
                    sql_hits.append(f"{sql_file.relative_to(ROOT).as_posix()}:{lineno}: {line.strip()}")
    check(not sql_hits, "static: no PREPARE/EXECUTE/DEALLOCATE in db/procedures or db/events",
          "; ".join(sql_hits[:3]))

    built: list[str] = []
    sinks: list[str] = []
    used_allowances: set[tuple[str, str]] = set()
    web_dir = ROOT / "web"
    for py_file in sorted(web_dir.rglob("*.py")) if web_dir.is_dir() else []:
        rel = py_file.relative_to(ROOT).as_posix()
        tree = ast.parse(py_file.read_text(encoding="utf-8"), filename=rel)
        owner = enclosing_functions(tree)
        for node in ast.walk(tree):
            if is_built_string(node) and SQL_WORDS.search(literal_text(node)):
                built.append(f"{rel}:{node.lineno}")
            if isinstance(node, ast.Call) and node.args:
                name = getattr(node.func, "attr", getattr(node.func, "id", ""))
                first = node.args[0]
                if name in SQL_SINKS and not (isinstance(first, ast.Constant) and isinstance(first.value, str)):
                    key = (rel, owner.get(node, "<module>"))
                    if key in ALLOWED:
                        used_allowances.add(key)
                    else:
                        sinks.append(f"{rel}:{node.lineno} {name}(...) in {key[1]}()")
    check(not built, "static: no SQL text built with f-string/.format()/%/+ in web/*.py", "; ".join(built[:3]))
    check(not sinks, "static: every SQL call in web/*.py gets constant SQL or goes through a listed wrapper",
          "; ".join(sinks[:3]))
    stale = sorted(set(ALLOWED) - used_allowances)
    check(not stale, "static: every ALLOWED wrapper still exists (list kept current)",
          "; ".join(f"{f}:{fn}" for f, fn in stale))

    dashboard = web_dir / "dashboard.py"
    guarded = dashboard.is_file() and re.search(
        r"def apply_action\(.*?\n\s+if action not in actions:", dashboard.read_text(encoding="utf-8"), re.S)
    check(bool(guarded), "static: apply_action checks the action allowlist before building 'sp_' + action")


# ---------------------------------------------------------------------------
# 2. Live checks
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


def flex_rows(cur, term: str) -> list:
    cur.callproc("sp_flex_lookup", (term,))
    rows = []
    for rs in cur.stored_results():
        rows.extend(rs.fetchall())
    return rows


def public_totals(cur) -> tuple:
    cur.execute("SELECT COUNT(*), COALESCE(SUM(received), 0), COALESCE(SUM(total_out), 0) FROM v_campaign_balance")
    return tuple(cur.fetchone())


def run_live_checks() -> None:
    try:
        from mysql.connector import Error
    except ImportError:
        print("SKIP  live DB checks (mysql-connector-python not installed)")
        return
    needed = ("DB_PUBLIC_USER", "DB_PUBLIC_PASSWORD", "DB_USER_USER", "DB_USER_PASSWORD")
    if any(k not in os.environ for k in needed):
        print("SKIP  live DB checks (missing DB_PUBLIC_* / DB_USER_* env vars)")
        return

    tautology = "' OR '1'='1"
    pub = connect_as("PUBLIC")
    cur = pub.cursor()
    try:
        before = public_totals(cur)

        rows = flex_rows(cur, "%%")
        check(not rows, "live: sp_flex_lookup('%%') escapes LIKE wildcards (0 rows)", f"{len(rows)} rows")
        rows = flex_rows(cur, tautology)
        check(not rows, "live: sp_flex_lookup treats a tautology as a literal (0 rows)", f"{len(rows)} rows")
        rows = flex_rows(cur, "x'; DELETE FROM campaign; -- ")
        check(not rows, "live: sp_flex_lookup treats a stacked statement as a literal (0 rows)", f"{len(rows)} rows")

        cur.execute("SELECT campaign_id FROM v_campaign_balance WHERE title = %s", (tautology,))
        rows = cur.fetchall()
        check(not rows, "live: parameterized SELECT on v_campaign_balance ignores SQL in the value",
              f"{len(rows)} rows")

        # sp_login(p_email, p_password, OUT user_id, OUT person_party_id, OUT role, OUT is_authorized)
        for label, email, password in [
            ("tautology email", tautology, "anything"),
            ("comment-out email", f"{SEEDED_EMAIL}' -- ", "anything"),
            ("tautology password (real account)", SEEDED_EMAIL, tautology),
            ("comment-out password (real account)", SEEDED_EMAIL, "x' OR 1=1 -- "),
        ]:
            outcome = "accepted"
            try:
                cur.callproc("sp_login", (email, password, None, None, None, None))
            except Error as err:
                outcome = "45000" if err.sqlstate == "45000" else f"{err.errno} {err.msg}"
            check(outcome == "45000", f"live: sp_login rejects {label} with SQLSTATE 45000", outcome)

        after = public_totals(cur)
        check(after == before, "live: public totals unchanged after the injection inputs",
              f"before {before}, after {after}")
    finally:
        cur.close()
        pub.close()

    usr = connect_as("USER")
    cur = usr.cursor()
    try:
        rows = flex_rows(cur, tautology)
        check(not rows, "live: user role sp_flex_lookup treats a tautology as a literal", f"{len(rows)} rows")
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
