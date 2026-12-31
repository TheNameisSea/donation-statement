"""Benchmark the representative queries (task A6) and save plans and timings.

    python db/perf/run_bench.py --port 3307 --label before
    python db/perf/run_bench.py --port 3307 --label after --only Q1,Q4

For every query: one cold run is discarded, then 5 timed runs; the median is reported (MySQL 8 has no query
cache, so repeated runs are fair). The event scheduler is switched off while measuring. "Rows read" is the sum of the session's Handler_read_* counters for one run,
i.e. how many index/row reads the storage engine did. SELECTs also get EXPLAIN FORMAT=TREE and EXPLAIN ANALYZE,
saved to db/perf/results/<label>/<query>.txt. A summary goes to db/perf/results/<label>.json and .md.
"""
import argparse
import json
import os
import statistics
import time

import mysql.connector

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = 5

# (id, title, SQL with %(name)s parameters, is_call)
QUERIES = [
    ("Q1", "Public statement, newest 20 rows of the biggest campaign",
     """SELECT occurred_at, txn_type, direction, amount, donor_display
        FROM v_public_statement WHERE campaign_id = %(big)s
        ORDER BY occurred_at DESC, txn_id DESC LIMIT 20""", False),
    ("Q2", "Running balance of the biggest campaign, latest 20 (window over all its rows)",
     """SELECT * FROM (
            SELECT bt.txn_id, bt.occurred_at, bt.amount,
                   SUM(IF(bt.direction = 'IN', bt.amount, -bt.amount))
                       OVER (ORDER BY bt.occurred_at, bt.txn_id ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS balance
            FROM bank_transaction bt JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
            WHERE mba.campaign_id = %(big)s) x
        ORDER BY occurred_at DESC, txn_id DESC LIMIT 20""", False),
    ("Q3", "Monthly in/out totals for 2025, live from the ledger (GROUP BY ... WITH ROLLUP)",
     """SELECT YEAR(occurred_at) AS yr, MONTH(occurred_at) AS mo,
               SUM(IF(direction = 'IN', amount, 0)) AS total_in, SUM(IF(direction = 'OUT', amount, 0)) AS total_out
        FROM bank_transaction WHERE YEAR(occurred_at) = 2025
        GROUP BY YEAR(occurred_at), MONTH(occurred_at) WITH ROLLUP""", False),
    ("Q4", "Monthly totals for 2025 from the summary table (sp_report_totals)",
     "sp_report_totals", True),
    ("Q5", "Campaign list with balances (v_campaign_balance, the home page)",
     """SELECT campaign_id, title, status, received, total_out, held
        FROM v_campaign_balance WHERE status = 'ACTIVE' ORDER BY held DESC LIMIT 20""", False),
    ("Q6", "Retention per owner, top 10 (v_owner_retention)",
     """SELECT owner_party_id, owner_name, external_received, total_held, retention_pct
        FROM v_owner_retention ORDER BY retention_pct DESC LIMIT 10""", False),
    ("Q7", "Flex checker by ref code (v_flex_lookup)",
     "SELECT * FROM v_flex_lookup WHERE ref_code = %(ref)s", False),
    ("Q8", "Flex checker by name, as the web app searches (substring, OR ref code)",
     """SELECT txn_id, ref_code, donor_display, campaign_id, campaign_title, amount, occurred_at
        FROM v_flex_lookup
        WHERE ref_code = %(donor)s OR (is_anonymous = 0 AND LOCATE(%(donor)s, donor_display) > 0)
        ORDER BY occurred_at DESC, txn_id DESC""", False),
    ("Q9", "Donation trace from the biggest campaign (recursive CTE, sp_trace_donation)",
     "sp_trace_donation", True),
    ("Q10", "Rankings for 2025 (RANK / DENSE_RANK / ROW_NUMBER, sp_rankings)",
     "sp_rankings", True),
    ("Q11", "Red-flag detection over all campaigns (sp_detect_flags)",
     "sp_detect_flags", True),
    ("Q12", "Audit log of one year (partition pruning)",
     """SELECT table_name, COUNT(*) FROM audit_log
        WHERE changed_at >= '2025-01-01' AND changed_at < '2026-01-01' GROUP BY table_name""", False),
    ("Q13", "Change history of one row (audit log)",
     """SELECT changed_at, action, db_user FROM audit_log
        WHERE table_name = 'campaign' AND row_pk = %(row)s ORDER BY changed_at""", False),
    ("Q14", "Flex checker by name prefix or exact ref code (sp_flex_lookup, A6)",
     "sp_flex_lookup", True),
    ("Q15", "Home page campaign list as the web app builds it (donations summed from v_public_statement)",
     """SELECT b.campaign_id, b.title, b.held, COALESCE(d.donations, 0) AS donations
        FROM v_campaign_balance b
        LEFT JOIN (SELECT campaign_id, SUM(amount) AS donations FROM v_public_statement
                   WHERE txn_type IN ('DONATION', 'ANONYMOUS_IN') GROUP BY campaign_id) d
               ON d.campaign_id = b.campaign_id
        WHERE b.status <> 'DRAFT' AND b.is_account_verified ORDER BY b.campaign_id""", False),
    ("Q16", "Home page campaign list from v_campaign_balance.donations (A6)",
     """SELECT b.campaign_id, b.title, b.held, b.donations
        FROM v_campaign_balance b
        WHERE b.status <> 'DRAFT' AND b.is_account_verified ORDER BY b.campaign_id""", False),
    ("Q17", "Statement page as the web app built it before S2 (visibility check joined from v_campaign_balance)",
     """SELECT s.occurred_at, s.txn_id, s.txn_type, s.direction, s.amount, s.donor_display,
               s.is_fully_explained, s.allocated_amount, s.evidence_count
        FROM v_public_statement s JOIN v_campaign_balance b ON b.campaign_id = s.campaign_id
        WHERE s.campaign_id = %(big)s AND b.status <> 'DRAFT' AND b.is_account_verified
        ORDER BY s.occurred_at DESC, s.txn_id DESC LIMIT 21""", False),
    ("Q18", "Statement page with the visibility check from v_campaign_visibility (S2)",
     """SELECT s.occurred_at, s.txn_id, s.txn_type, s.direction, s.amount, s.donor_display,
               s.is_fully_explained, s.allocated_amount, s.evidence_count
        FROM v_public_statement s JOIN v_campaign_visibility b ON b.campaign_id = s.campaign_id
        WHERE s.campaign_id = %(big)s AND b.status <> 'DRAFT' AND b.is_account_verified
        ORDER BY s.occurred_at DESC, s.txn_id DESC LIMIT 21""", False),
]
CALL_ARGS = {"sp_report_totals": lambda p: ("MONTHLY", 2025, None),
             "sp_trace_donation": lambda p: (p["big"],),
             "sp_rankings": lambda p: (2025,),
             "sp_detect_flags": lambda p: (),
             "sp_flex_lookup": lambda p: (p["donor"],)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=3306)
    ap.add_argument("--user", default="root")
    ap.add_argument("--password", default="")
    ap.add_argument("--database", default="donation_statement")
    ap.add_argument("--label", required=True)
    ap.add_argument("--only", help="comma-separated query ids")
    a = ap.parse_args()
    only = set(a.only.split(",")) if a.only else None

    db = mysql.connector.connect(host=a.host, port=a.port, user=a.user, password=a.password, database=a.database,
                                 charset="utf8mb4", autocommit=True)
    cur = db.cursor(buffered=True)
    cur.execute("SET time_zone = '+07:00'")
    # scheduled events (the hourly red-flag run, the report refresh) would compete with the measurements
    cur.execute("SELECT @@GLOBAL.event_scheduler")
    scheduler = cur.fetchone()[0]
    cur.execute("SET GLOBAL event_scheduler = OFF")

    def one(sql, args=None):
        cur.execute(sql, args or ())
        return cur.fetchone()

    # parameters are chosen from the data, the same way on every run
    p = {
        "big": one("SELECT mba.campaign_id FROM bank_transaction bt JOIN monitored_bank_account mba USING (account_id) "
                   "GROUP BY mba.campaign_id ORDER BY COUNT(*) DESC, mba.campaign_id LIMIT 1")[0],
        "ref": one("SELECT pi.ref_code FROM payment_intent pi JOIN bank_transaction bt ON bt.intent_id = pi.intent_id "
                   "ORDER BY pi.intent_id DESC LIMIT 1")[0],
        "donor": one("SELECT dp.display_name FROM payment_intent pi JOIN user_account ua ON ua.user_id = pi.donor_user_id "
                     "JOIN party dp ON dp.party_id = ua.person_party_id WHERE NOT pi.is_anonymous "
                     "ORDER BY pi.intent_id LIMIT 1 OFFSET 5000")[0],
        "row": one("SELECT row_pk FROM audit_log WHERE table_name = 'campaign' ORDER BY log_id LIMIT 1")[0],
    }
    sizes = {t: one(f"SELECT COUNT(*) FROM {t}")[0] for t in
             ("bank_transaction", "payment_intent", "outflow_allocation", "evidence", "campaign", "audit_log")}
    version = one("SELECT VERSION()")[0]

    def handler_reads():
        cur.execute("SHOW SESSION STATUS LIKE 'Handler_read%'")
        return sum(int(v) for _, v in cur.fetchall())

    def run(qid, sql, is_call):
        if is_call:
            cur.callproc(sql, CALL_ARGS[sql](p))
            n = 0
            for r in cur.stored_results():
                n += len(r.fetchall())
            return n
        cur.execute(sql, p)
        return len(cur.fetchall())

    out_dir = os.path.join(HERE, "results", a.label)
    os.makedirs(out_dir, exist_ok=True)
    results = []
    cur.execute("SELECT routine_name FROM information_schema.routines WHERE routine_schema = DATABASE()")
    routines = {r[0] for r in cur.fetchall()}
    for qid, title, sql, is_call in QUERIES:
        if only and qid not in only:
            continue
        if is_call and sql not in routines:
            print(f"{qid:<4} skipped: {sql} does not exist in this state")
            continue
        try:
            run(qid, sql, is_call)                          # cold run, discarded
        except mysql.connector.Error as error:
            if error.errno != 1054:                         # unknown column: the query needs a later step
                raise
            print(f"{qid:<4} skipped: {error.msg}")
            continue
        before = handler_reads()
        rows = run(qid, sql, is_call)
        reads = handler_reads() - before
        times = []
        for _ in range(RUNS):
            t = time.perf_counter()
            run(qid, sql, is_call)
            times.append((time.perf_counter() - t) * 1000)
        med = statistics.median(times)
        plan = ""
        if not is_call:
            cur.execute("EXPLAIN FORMAT=TREE " + sql, p)
            tree = "\n".join(r[0] for r in cur.fetchall())
            cur.execute("EXPLAIN ANALYZE " + sql, p)
            analyze = "\n".join(r[0] for r in cur.fetchall())
            plan = f"-- EXPLAIN FORMAT=TREE\n{tree}\n\n-- EXPLAIN ANALYZE\n{analyze}\n"
        with open(os.path.join(out_dir, f"{qid}.txt"), "w", encoding="utf-8", newline="\n") as f:
            f.write(f"-- {qid}: {title}\n-- label: {a.label}; median {med:.2f} ms of {RUNS}; "
                    f"rows returned {rows}; handler reads {reads}\n\n"
                    f"{sql if not is_call else 'CALL ' + sql + str(CALL_ARGS[sql](p))}\n\n{plan}")
        results.append({"id": qid, "title": title, "median_ms": round(med, 2), "min_ms": round(min(times), 2),
                        "rows": rows, "handler_reads": reads})
        print(f"{qid:<4} {med:10.2f} ms  reads {reads:>10,}  rows {rows:>6}  {title}")

    meta = {"label": a.label, "mysql": version, "params": p, "sizes": sizes, "runs": RUNS,
            "when": time.strftime("%Y-%m-%d %H:%M")}
    path = os.path.join(HERE, "results", f"{a.label}.json")
    if only and os.path.exists(path):                       # merge a partial re-run into the saved results
        with open(path, encoding="utf-8") as f:
            old = json.load(f)
        keep = {r["id"]: r for r in old["results"]}
        keep.update({r["id"]: r for r in results})
        results = [keep[q[0]] for q in QUERIES if q[0] in keep]
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump({"meta": meta, "results": results}, f, indent=2, ensure_ascii=False, default=str)
    print("saved", path)
    cur.execute(f"SET GLOBAL event_scheduler = {scheduler}")


if __name__ == "__main__":
    main()
