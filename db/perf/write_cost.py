"""Write cost of the indexes (task A6): time to insert 10,000 bank transactions, then roll back.

    python db/perf/write_cost.py --port 3307 --label before

Every secondary index must be updated on each insert, so more or wider indexes make writes slower. The rows go into
one campaign account inside a transaction that is rolled back, so the data is unchanged afterwards. Three rounds;
the median is reported and saved to db/perf/results/write-<label>.json.
"""
import argparse
import datetime as dt
import json
import os
import statistics
import time

import mysql.connector

HERE = os.path.dirname(os.path.abspath(__file__))
N = 10_000


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=3306)
    ap.add_argument("--user", default="root")
    ap.add_argument("--password", default="")
    ap.add_argument("--database", default="donation_statement")
    ap.add_argument("--label", required=True)
    a = ap.parse_args()
    db = mysql.connector.connect(host=a.host, port=a.port, user=a.user, password=a.password, database=a.database,
                                 autocommit=True)
    cur = db.cursor()
    cur.execute("SET GLOBAL event_scheduler = OFF")
    cur.execute("SELECT account_id FROM monitored_bank_account ORDER BY account_id DESC LIMIT 1")
    account = cur.fetchone()[0]
    cur.execute("SELECT index_name FROM information_schema.statistics WHERE table_schema = DATABASE() "
                "AND table_name = 'bank_transaction' GROUP BY index_name ORDER BY index_name")
    indexes = [r[0] for r in cur.fetchall()]
    t0 = dt.datetime(2026, 12, 1, 9)
    rows = [(account, f"WCOST{i:08d}", "IN", 100000 + i, "write cost test", t0 + dt.timedelta(seconds=i), "ANONYMOUS_IN")
            for i in range(N)]
    sql = ("INSERT INTO bank_transaction (account_id, bank_txn_id, direction, amount, content, occurred_at, txn_type) "
           "VALUES (%s, %s, %s, %s, %s, %s, %s)")
    times = []
    for _ in range(3):
        db.start_transaction()
        t = time.perf_counter()
        for k in range(0, N, 500):                 # 500-row batches, as a busy webhook would commit them
            cur.executemany(sql, rows[k:k + 500])
        times.append(time.perf_counter() - t)
        db.rollback()
    med = statistics.median(times)
    out = {"label": a.label, "rows": N, "median_s": round(med, 3), "rows_per_s": round(N / med),
           "runs_s": [round(x, 3) for x in times], "indexes": indexes}
    os.makedirs(os.path.join(HERE, "results"), exist_ok=True)
    with open(os.path.join(HERE, "results", f"write-{a.label}.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, indent=2)
    print(f"{a.label}: {N:,} inserts in {med:.2f} s median ({N / med:,.0f} rows/s); indexes on bank_transaction: {len(indexes)}")
    cur.execute("SET GLOBAL event_scheduler = ON")


if __name__ == "__main__":
    main()
