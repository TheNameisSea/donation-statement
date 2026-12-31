"""Bulk data for performance testing (task A6). NOT part of db/build.sql.

Adds about 1,000,000 bank transactions over three years (2024-2026) on top of a normal build, plus the payment
intents, allocations and evidence that go with them, 20,000 donors, 50 organizations, 500 campaigns and
300,000 audit-log rows spread over three years (for partition pruning).

    python db/perf/bulk_data.py --host 127.0.0.1 --port 3307 --user root [--password ...] [--scale 1.0]

* Deterministic: a fixed random seed (2026). Run on a fresh build, it produces the same rows every time.
  The only input read from the database is what the normal build created (highest ids, existing ref codes),
  so bulk ids never collide with the demo data.
* Fast: rows are written to tab-separated files in db/perf/generated/ (git-ignored) and loaded with
  LOAD DATA LOCAL INFILE, about 100x faster than calling the procedures row by row. The server needs
  local_infile = ON (the script turns it on if the user may).
* Consistent by construction, not by the procedures: types match directions, every DONATION has its own intent,
  transfers are paired, no account ever goes negative, allocations never exceed their outflow. The insert
  triggers still run on every row (transfer-pair check, allocation caps, evidence only on outflows, audit).
"""
import argparse
import bisect
import datetime as dt
import json
import math
import os
import random
import time

import mysql.connector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "generated")
SEED = 2026
START, END = dt.date(2024, 1, 1), dt.date(2026, 12, 20)
# donation peaks after disasters: (first day, length in days, multiplier)
PEAKS = [(dt.date(2024, 9, 8), 21, 6.0),    # typhoon Yagi
         (dt.date(2025, 10, 27), 21, 5.0),  # central floods
         (dt.date(2026, 11, 3), 14, 4.0)]
FAMILY = ["Nguyễn", "Trần", "Lê", "Phạm", "Hoàng", "Huỳnh", "Phan", "Vũ", "Võ", "Đặng", "Bùi", "Đỗ", "Hồ", "Ngô",
          "Dương", "Lý"]
MIDDLE = ["Văn", "Thị", "Hữu", "Đức", "Minh", "Ngọc", "Thanh", "Quốc", "Gia", "Hoài", "Bảo", "Kim"]
GIVEN = ["An", "Bình", "Châu", "Dũng", "Giang", "Hà", "Hải", "Hạnh", "Hiếu", "Hoa", "Hùng", "Khánh", "Lan", "Linh",
         "Long", "Mai", "Nam", "Nga", "Phát", "Phúc", "Quân", "Sơn", "Tâm", "Thảo", "Trang", "Trung", "Tuấn", "Vy",
         "Yến", "Minh"]
CAUSES = ["Lũ lụt", "Bữa cơm", "Trường học", "Áo ấm", "Bệnh nhi", "Nước sạch", "Tủ sách", "Cầu dân sinh",
          "Nhà tình thương", "Học bổng"]
PLACES = ["Hà Giang", "Lào Cai", "Quảng Bình", "Quảng Trị", "Huế", "Quảng Nam", "Kon Tum", "Gia Lai", "Sài Gòn",
          "Cần Thơ", "Sơn La", "Yên Bái"]
VENDORS = ["CONG TY VAT TU XAY DUNG AN PHAT", "CUA HANG GAO MINH TAM", "NHA THUOC BINH AN", "CONG TY VAN TAI HOANG LONG",
           "SIEU THI DIEN MAY XANH", "CO SO MAY MAC THANH CONG", "NHA SACH FAHASA", "CONG TY NUOC SACH VIET"]
TABLES = ["campaign", "project", "outflow_allocation", "evidence", "user_account", "person", "organization",
          "monitored_bank_account", "kyc_request", "flag"]


class Writer:
    """One tab-separated file per table; None is written as \\N (LOAD DATA's NULL)."""

    def __init__(self, table, columns):
        self.table, self.columns, self.n = table, columns, 0
        self.path = os.path.join(OUT, f"{table}.tsv")
        self.f = open(self.path, "w", encoding="utf-8", newline="\n")

    def row(self, *values):
        assert len(values) == len(self.columns), (self.table, values)
        out = []
        for v in values:
            if v is None:
                out.append("\\N")
            elif isinstance(v, bool):
                out.append("1" if v else "0")
            elif isinstance(v, dt.datetime):
                out.append(v.strftime("%Y-%m-%d %H:%M:%S"))
            else:
                s = str(v)
                assert "\t" not in s and "\n" not in s and "\\" not in s, (self.table, s)
                out.append(s)
        self.f.write("\t".join(out) + "\n")
        self.n += 1

    def close(self):
        self.f.close()


def day_weights(lo, hi):
    """Relative donation rate per day in [lo, hi]: base 1, multiplied during disaster peaks."""
    days, weights = [], []
    d = lo
    while d <= hi:
        w = 1.0
        for p0, length, mult in PEAKS:
            if p0 <= d < p0 + dt.timedelta(days=length):
                w *= mult * (1 - (d - p0).days / length) + 1   # peak decays over its window
        days.append(d)
        weights.append(w)
        d += dt.timedelta(days=1)
    cum = []
    total = 0.0
    for w in weights:
        total += w
        cum.append(total)
    return days, cum


def pick_time(rng, days, cum):
    i = bisect.bisect_left(cum, rng.random() * cum[-1])
    hour = min(23, max(6, int(rng.gauss(15, 4))))
    return dt.datetime.combine(days[i], dt.time(hour, rng.randrange(60), rng.randrange(60)))


def round_k(x):
    return max(1000, int(round(x / 1000.0)) * 1000)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=3306)
    ap.add_argument("--user", default="root")
    ap.add_argument("--password", default="")
    ap.add_argument("--database", default="donation_statement")
    ap.add_argument("--scale", type=float, default=1.0, help="1.0 = about 1,015,000 transactions")
    ap.add_argument("--generate-only", action="store_true", help="write the files but do not load them")
    a = ap.parse_args()

    rng = random.Random(SEED)
    n_campaigns, n_donors, n_orgs = 500, 20000, 50
    # 1.04: some planned outflows are skipped (not enough money yet), so this lands just above 1,000,000 rows
    target_txns, n_audit = int(1_040_000 * a.scale), int(300_000 * a.scale)

    db = mysql.connector.connect(host=a.host, port=a.port, user=a.user, password=a.password, database=a.database,
                                 allow_local_infile=True, charset="utf8mb4", autocommit=True)
    cur = db.cursor()

    def scalar(sql):
        cur.execute(sql)
        return cur.fetchone()[0] or 0

    base = {k: scalar(f"SELECT MAX({c}) FROM {t}") for k, t, c in [
        ("party", "party", "party_id"), ("user", "user_account", "user_id"), ("campaign", "campaign", "campaign_id"),
        ("account", "monitored_bank_account", "account_id"), ("project", "project", "project_id"),
        ("intent", "payment_intent", "intent_id"), ("txn", "bank_transaction", "txn_id"),
        ("alloc", "outflow_allocation", "allocation_id"), ("evidence", "evidence", "evidence_id")]}
    if base["campaign"] > 100:
        raise SystemExit("bulk data already loaded (campaign_id > 100); rebuild the database first")
    cur.execute("SELECT ref_code FROM payment_intent")
    used_refs = {r[0] for r in cur.fetchall()}
    cur.execute("SELECT bank_bin FROM bank ORDER BY bank_bin")
    bins = [r[0] for r in cur.fetchall()]
    admin, auditor = 1, 2

    os.makedirs(OUT, exist_ok=True)
    t0 = time.time()
    w = {
        "party": Writer("party", ["party_id", "party_type", "display_name", "created_at"]),
        "person": Writer("person", ["party_id", "party_type", "full_name", "date_of_birth"]),
        "user_account": Writer("user_account", ["user_id", "person_party_id", "email", "password_salt",
                                                "password_hash", "role", "status", "created_at"]),
        "organization": Writer("organization", ["party_id", "party_type", "legal_name", "registration_no", "address",
                                                "contact_email", "created_by_user_id", "verified_by_user_id",
                                                "verified_at"]),
        "campaign": Writer("campaign", ["campaign_id", "owner_party_id", "title", "description", "target_amount",
                                        "collect_start", "collect_end", "disburse_deadline", "status",
                                        "created_by_user_id", "created_at", "activated_at", "closed_at"]),
        "monitored_bank_account": Writer("monitored_bank_account", ["account_id", "campaign_id", "bank_bin",
                                                                    "account_number", "holder_name",
                                                                    "verified_by_user_id", "verified_at"]),
        "project": Writer("project", ["project_id", "campaign_id", "name", "description", "original_budget",
                                      "status", "created_at"]),
        "payment_intent": Writer("payment_intent", ["intent_id", "ref_code", "campaign_id", "donor_user_id",
                                                    "expected_amount", "is_anonymous", "created_at", "expires_at"]),
        "bank_transaction": Writer("bank_transaction", [
            "txn_id", "account_id", "bank_txn_id", "direction", "amount", "content", "counterparty_bank_bin",
            "counterparty_account_enc", "counterparty_name", "counterparty_account_id", "occurred_at",
            "received_at", "txn_type", "intent_id", "paired_txn_id"]),
        "outflow_allocation": Writer("outflow_allocation", ["allocation_id", "txn_id", "purpose", "project_id",
                                                            "refunded_txn_id", "amount", "description",
                                                            "created_by_user_id", "created_at"]),
        "evidence": Writer("evidence", ["evidence_id", "txn_id", "evidence_type", "document_no", "url",
                                        "description", "uploaded_by_user_id", "uploaded_at"]),
        # no log_id: the audit triggers add their own rows while the other tables load, so let MySQL number them
        "audit_log": Writer("audit_log", ["table_name", "row_pk", "action", "old_data", "new_data",
                                          "db_user", "app_user_id", "changed_at"]),
    }

    # ── people: donors (some of them also campaign owners) ──
    party_id, user_id = base["party"], base["user"]
    donors = []                                    # (user_id, display name)
    for i in range(n_donors):
        party_id += 1
        user_id += 1
        name = f"{rng.choice(FAMILY)} {rng.choice(MIDDLE)} {rng.choice(GIVEN)}"
        joined = dt.datetime(2023, 6, 1) + dt.timedelta(minutes=rng.randrange(60 * 24 * 900))
        w["party"].row(party_id, "PERSON", name, joined)
        w["person"].row(party_id, "PERSON", name, dt.date(1960 + rng.randrange(45), 1 + rng.randrange(12),
                                                           1 + rng.randrange(28)))
        salt = f"{rng.getrandbits(128):032x}"
        w["user_account"].row(user_id, party_id, f"bulk.donor{i + 1}@example.com", salt,
                              f"{rng.getrandbits(256):064x}", "USER", "ACTIVE", joined)
        donors.append((user_id, party_id, name))
    # donor activity is skewed: a few donors give very often
    donor_cum = list(itertools_accumulate(1.0 / (k + 1) ** 0.8 for k in range(n_donors)))

    def pick_donor():
        return donors[bisect.bisect_left(donor_cum, rng.random() * donor_cum[-1])]

    # ── owners: 50 organizations and 100 individual KOLs (taken from the donors) ──
    owners = []                                    # (party_id, created_by_user_id, holder name, type)
    for i in range(n_orgs):
        party_id += 1
        name = f"Quỹ {rng.choice(CAUSES)} {rng.choice(PLACES)} {i + 1}"
        created = dt.datetime(2023, 9, 1) + dt.timedelta(days=rng.randrange(90))
        w["party"].row(party_id, "ORGANIZATION", name, created)
        w["organization"].row(party_id, "ORGANIZATION", name, f"BULK-{i + 1:04d}", f"{rng.choice(PLACES)}, Việt Nam",
                              f"contact{i + 1}@bulk-fund.example", admin, admin, created + dt.timedelta(days=3))
        owners.append((party_id, admin, f"QUY BULK {i + 1}", "ORG"))
    for uid, pid, name in donors[:100]:
        owners.append((pid, uid, name.upper(), "PERSON"))

    # ── campaigns, accounts, projects ──
    campaigns = []
    camp_id, acct_id, proj_id = base["campaign"], base["account"], base["project"]
    for i in range(n_campaigns):
        camp_id += 1
        acct_id += 1
        owner = owners[min(len(owners) - 1, int(rng.paretovariate(1.2)) - 1)] if rng.random() < 0.5 \
            else rng.choice(owners)                # some owners run many campaigns
        start = START + dt.timedelta(days=rng.randrange((dt.date(2026, 10, 15) - START).days))
        end = min(start + dt.timedelta(days=rng.randrange(30, 181)), END)
        deadline = end + dt.timedelta(days=rng.randrange(30, 121))
        title = f"{rng.choice(CAUSES)} {rng.choice(PLACES)} #{i + 1}"
        activated = dt.datetime.combine(start, dt.time(8))
        w["campaign"].row(camp_id, owner[0], title, "Bulk campaign for performance tests",
                          round_k(rng.lognormvariate(math.log(5e8), 0.8)), start, end, deadline, "ACTIVE",
                          owner[1], activated - dt.timedelta(days=3), activated, None)
        w["monitored_bank_account"].row(acct_id, camp_id, rng.choice(bins), f"9{camp_id:011d}", owner[2][:150],
                                        admin, activated - dt.timedelta(days=1))
        projects = []
        for k in range(3):
            proj_id += 1
            w["project"].row(proj_id, camp_id, f"Hạng mục {k + 1}", None, round_k(rng.uniform(5e7, 5e8)),
                             "IN_PROGRESS", activated)
            projects.append(proj_id)
        campaigns.append({"id": camp_id, "acct": acct_id, "owner": owner, "start": start, "end": end,
                          "deadline": deadline, "projects": projects})

    # ── transactions: per-campaign volume follows a Zipf-like law (a few big campaigns get most money) ──
    ranks = list(range(1, n_campaigns + 1))
    rng.shuffle(ranks)
    weights = [1.0 / r ** 1.05 for r in ranks]
    total_w = sum(weights)
    events = []                                    # (time, seq, kind, campaign index, extra)
    seq = 0
    for ci, c in enumerate(campaigns):
        n = max(40, int(target_txns * 1.04 * weights[ci] / total_w))
        n_in = int(n * 0.86)
        days, cum = day_weights(c["start"], c["end"])
        for _ in range(n_in):
            seq += 1
            events.append((pick_time(rng, days, cum), seq, "IN", ci, None))
        odays, ocum = day_weights(c["start"] + dt.timedelta(days=5), c["deadline"])
        for _ in range(n - n_in):
            seq += 1
            events.append((pick_time(rng, odays, ocum), seq, "OUT", ci, None))
        if rng.random() < 0.15:                   # a transfer to another campaign, often of the same owner
            same = [j for j, d in enumerate(campaigns) if d["owner"] == c["owner"] and j != ci]
            target = rng.choice(same) if same and rng.random() < 0.7 else rng.randrange(n_campaigns)
            if target != ci:
                seq += 1
                when = dt.datetime.combine(c["end"], dt.time(10)) + dt.timedelta(minutes=rng.randrange(600))
                events.append((when, seq, "XFER", ci, target))
    events.sort()

    balance = [0] * n_campaigns
    txn_id, intent_id, alloc_id, ev_id = base["txn"], base["intent"], base["alloc"], base["evidence"]
    ref_counter = 0
    bt, pi = w["bank_transaction"], w["payment_intent"]
    for when, _, kind, ci, extra in events:
        c = campaigns[ci]
        if kind == "IN":
            amount = round_k(rng.lognormvariate(math.log(250000), 1.1))
            txn_id += 1
            cp_bin = rng.choice(bins)
            if rng.random() < 0.76:                # DONATION through a payment intent
                while True:
                    ref_counter += 1
                    ref = "DN%08X" % ((ref_counter * 2654435761) % 2 ** 32)   # odd multiplier: no repeats
                    if ref not in used_refs:
                        break
                intent_id += 1
                donor = pick_donor()
                created = when - dt.timedelta(minutes=rng.randrange(1, 20))
                expected = amount if rng.random() > 0.05 else round_k(amount * 1.2)
                pi.row(intent_id, ref, c["id"], donor[0], expected, rng.random() < 0.15, created,
                       created + dt.timedelta(minutes=30))
                bt.row(txn_id, c["acct"], f"FT{txn_id:012d}", "IN", amount, f"{ref} ung ho", cp_bin, None,
                       donor[2].upper(), None, when, when + dt.timedelta(seconds=2), "DONATION", intent_id, None)
            else:                                  # ANONYMOUS_IN: no or unknown ref code
                bt.row(txn_id, c["acct"], f"FT{txn_id:012d}", "IN", amount, "ung ho chien dich", cp_bin, None,
                       None, None, when, when + dt.timedelta(seconds=2), "ANONYMOUS_IN", None, None)
            balance[ci] += amount
        elif kind == "OUT":
            amount = round_k(min(rng.lognormvariate(math.log(8e6), 1.0), balance[ci] * 0.6))
            if balance[ci] < 2_000_000 or amount > balance[ci]:
                continue                           # not enough money yet: no outflow
            txn_id += 1
            vendor = rng.choice(VENDORS)
            bt.row(txn_id, c["acct"], f"FT{txn_id:012d}", "OUT", amount, f"Chi {vendor.title()[:60]}",
                   rng.choice(bins), None, vendor, None, when, when + dt.timedelta(seconds=2), "OUTFLOW", None, None)
            balance[ci] -= amount
            explained_at = when + dt.timedelta(days=rng.randrange(0, 6), hours=rng.randrange(1, 20))
            r = rng.random()
            if r < 0.90:                           # fully explained: allocations = amount, plus evidence
                overhead = round_k(amount * rng.uniform(0.03, 0.12)) if rng.random() < 0.5 else 0
                overhead = overhead if overhead < amount else 0
                spend = amount - overhead
                parts = [spend] if rng.random() < 0.6 or spend < 2000 else [spend // 2000 * 1000, spend - spend // 2000 * 1000]
                for part in parts:
                    alloc_id += 1
                    w["outflow_allocation"].row(alloc_id, txn_id, "PROJECT_SPEND", rng.choice(c["projects"]), None,
                                                part, None, c["owner"][1], explained_at)
                if overhead:
                    alloc_id += 1
                    w["outflow_allocation"].row(alloc_id, txn_id, "OPERATING_COST", None, None, overhead,
                                                "Van chuyen", c["owner"][1], explained_at)
                ev_id += 1
                w["evidence"].row(ev_id, txn_id, rng.choice(["INVOICE", "RECEIPT", "PHOTO"]), f"HD{txn_id}",
                                  f"https://evidence.example/{txn_id}.pdf", None, c["owner"][1], explained_at)
            elif r < 0.95:                         # partly explained
                alloc_id += 1
                w["outflow_allocation"].row(alloc_id, txn_id, "PROJECT_SPEND", rng.choice(c["projects"]), None,
                                            round_k(amount * 0.5) if amount >= 4000 else amount, None,
                                            c["owner"][1], explained_at)
            # else: never explained
        else:                                      # XFER: both halves, the IN 90 s after the OUT and paired to it
            target = campaigns[extra]
            amount = round_k(balance[ci] * rng.uniform(0.2, 0.6))
            if balance[ci] < 5_000_000 or amount > balance[ci]:
                continue
            txn_id += 1
            out_id = txn_id
            bt.row(out_id, c["acct"], f"FT{out_id:012d}", "OUT", amount, f"Chuyen sang chien dich {target['id']}",
                   None, None, None, target["acct"], when, when + dt.timedelta(seconds=2), "TRANSFER_OUT", None, None)
            txn_id += 1
            later = when + dt.timedelta(seconds=90)
            bt.row(txn_id, target["acct"], f"FT{txn_id:012d}", "IN", amount, f"Nhan tu chien dich {c['id']}",
                   None, None, None, c["acct"], later, later + dt.timedelta(seconds=2), "TRANSFER_IN", None, out_id)
            balance[ci] -= amount
            balance[extra] += amount

    # ── audit log: 300,000 change rows over three years (partition pruning demo); no FKs, so direct rows ──
    span = int((dt.datetime(2026, 12, 20) - dt.datetime(2024, 1, 1)).total_seconds())
    stamps = sorted(rng.randrange(span) for _ in range(n_audit))
    for s in stamps:
        table = rng.choice(TABLES)
        when = dt.datetime(2024, 1, 1) + dt.timedelta(seconds=s)
        old = json.dumps({"status": "PLANNED"}, separators=(",", ":"))
        new = json.dumps({"status": "IN_PROGRESS"}, separators=(",", ":"))
        w["audit_log"].row(table, str(rng.randrange(1, 600000)), "UPDATE", old, new, "web_user@localhost",
                           rng.choice(donors)[0], when)

    for x in w.values():
        x.close()
    print(f"generated in {time.time() - t0:.1f} s:", ", ".join(f"{t} {x.n:,}" for t, x in w.items()))
    if a.generate_only:
        return

    # ── load: parents before children; ANALYZE so the optimizer sees the new sizes ──
    try:
        cur.execute("SET GLOBAL local_infile = 1")
    except mysql.connector.Error:
        pass                                       # not allowed: it must already be ON
    cur.execute("SET time_zone = '+07:00', unique_checks = 1, foreign_key_checks = 1")
    order = ["party", "person", "user_account", "organization", "campaign", "monitored_bank_account", "project",
             "payment_intent", "bank_transaction", "outflow_allocation", "evidence", "audit_log"]
    for t in order:
        t1 = time.time()
        path = w[t].path.replace("\\", "/")
        cur.execute(f"LOAD DATA LOCAL INFILE '{path}' INTO TABLE {t} CHARACTER SET utf8mb4 "
                    f"FIELDS TERMINATED BY '\\t' LINES TERMINATED BY '\\n' ({', '.join(w[t].columns)})")
        print(f"  loaded {t:<24} {w[t].n:>9,} rows in {time.time() - t1:6.1f} s")
    for t in order + ["flag"]:
        cur.execute(f"ANALYZE TABLE {t}")
        cur.fetchall()
    t1 = time.time()
    cur.callproc("sp_refresh_reports", (None,))
    for r in cur.stored_results():
        r.fetchall()
    print(f"  refreshed report_daily_campaign in {time.time() - t1:.1f} s; total {time.time() - t0:.0f} s")


def itertools_accumulate(values):
    total = 0.0
    for v in values:
        total += v
        yield total


if __name__ == "__main__":
    main()
