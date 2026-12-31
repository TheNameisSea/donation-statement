"""tests/perf/test_flex_lookup.py : sp_flex_lookup finds the right donations and never reveals anonymous ones (A6).

Runs as the public web user, so it also proves the grant. After a fresh db/build.sql:
    python tests/perf/test_flex_lookup.py          (reads DB_HOST, DB_PORT, DB_NAME, DB_PUBLIC_USER/PASSWORD
                                                     from the environment or .env, like tests/security)
"""
import os
import sys

import mysql.connector


def load_dotenv(path=".env"):
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    k, v = line.split("=", 1)
                    os.environ.setdefault(k.strip(), v.strip())


def main():
    load_dotenv()
    db = mysql.connector.connect(host=os.getenv("DB_HOST", "localhost"), port=int(os.getenv("DB_PORT", "3306")),
                                 database=os.getenv("DB_NAME", "donation_statement"),
                                 user=os.environ["DB_PUBLIC_USER"], password=os.environ["DB_PUBLIC_PASSWORD"],
                                 charset="utf8mb4", autocommit=True)
    cur = db.cursor(dictionary=True)
    results = []

    def check(label, ok):
        results.append(ok)
        print(("PASS  " if ok else "FAIL  ") + label)

    def lookup(term):
        cur.callproc("sp_flex_lookup", (term,))
        return [row for res in cur.stored_results() for row in res.fetchall()]

    def view(sql, args=()):
        cur.execute(sql, args)
        return cur.fetchall()

    # a non-anonymous donation and the donor's name, read through the public view
    named = view("SELECT txn_id, ref_code, donor_display FROM v_flex_lookup WHERE NOT is_anonymous "
                 "ORDER BY txn_id LIMIT 1")[0]
    anon = view("SELECT txn_id, ref_code FROM v_flex_lookup WHERE is_anonymous ORDER BY txn_id LIMIT 1")[0]

    rows = lookup(named["ref_code"].lower())
    check("lookup: exact ref code (any case) finds exactly that donation",
          [r["txn_id"] for r in rows] == [named["txn_id"]])

    rows = lookup(anon["ref_code"])
    check("lookup: an anonymous donation's own ref code finds it, shown as Anonymous",
          len(rows) == 1 and rows[0]["donor_display"] == "Anonymous")

    name = named["donor_display"]
    rows = lookup(name)
    expected = view("SELECT txn_id FROM v_flex_lookup WHERE NOT is_anonymous AND donor_display = %s", (name,))
    check(f"lookup: full name finds all of that donor's named donations ({len(expected)})",
          sorted(r["txn_id"] for r in rows) == sorted(e["txn_id"] for e in expected))
    check("lookup: newest first", [r["occurred_at"] for r in rows] == sorted((r["occurred_at"] for r in rows), reverse=True))

    prefix = name.split()[0]
    rows = lookup(prefix)
    check(f"lookup: a name prefix ({prefix!r}) finds only donors whose name starts with it",
          rows and all(r["donor_display"].startswith(prefix) for r in rows))

    # web_public can't read the base tables, so check every named donor through the procedure itself
    leaked = []
    for donor in {r["donor_display"] for r in view("SELECT donor_display FROM v_flex_lookup WHERE NOT is_anonymous")}:
        for r in lookup(donor):
            if r["donor_display"] == "Anonymous":
                leaked.append((donor, r["txn_id"]))
    check("lookup: no name search returns an anonymous donation", not leaked)

    check("lookup: LIKE wildcards are data, not patterns ('%' and '_' find nothing)",
          lookup("%%") == [] and lookup("__") == [])

    try:
        cur.execute("SELECT * FROM payment_intent LIMIT 1")
        cur.fetchall()
        check("grants: web_public still cannot read base tables", False)
    except mysql.connector.Error as e:
        check("grants: web_public still cannot read base tables", e.errno == 1142)

    print(f"\nflex lookup: {sum(results)}/{len(results)} passed")
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    main()
