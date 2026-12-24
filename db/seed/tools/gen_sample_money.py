"""Generate db/seed/03_sample_money.sql (task A4 part 2): the money scenarios as data, plus the loader.

    python db/seed/tools/gen_sample_money.py

Deterministic (fixed seed): re-running produces the identical file. Each campaign of 02_sample_entities.sql gets
the money that makes its scenario visible (see db/seed/README.md). Times are offsets in seconds from the build day
(@d0), so the scenarios stay valid whenever the database is rebuilt. Before writing, the script checks the invariants
the procedures and triggers will enforce (no negative balance, allocations <= outflow, refunds <= refunded txn,
pairs consistent), so the data is valid by construction.
"""
import os
import random
import unicodedata

R = random.Random(2026)
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "03_sample_money.sql")
DAY = 86400

# monitored accounts from 02_sample_entities.sql: account_id = campaign_id
ACCOUNTS = {1: ("970436", "1031000001"), 2: ("970422", "0801000002"), 3: ("970407", "1903000003"),
            4: ("970418", "2151000004"), 5: ("970405", "3100000005"), 6: ("970415", "1080000006"),
            7: ("970432", "2280000007"), 8: ("970416", "1610000008"), 9: ("970416", "1610000009"),
            10: ("970416", "1610000010"), 11: ("970423", "0400000011"), 12: ("970436", "1031000012")}
MANAGER = {1: 6, 2: 3, 3: 3, 4: 4, 5: 7, 6: 7, 7: 4, 8: 5, 9: 5, 10: 5, 11: 7, 12: 6}
SHORT = {1: "mien trung", 2: "ao am vung cao", 3: "xay cau Na Ngan", 4: "bua com 0 dong", 5: "truong hoc Ha Giang",
         6: "tu sach", 7: "benh nhi ung thu", 8: "mua dong am dot 1", 9: "mua dong am dot 2",
         10: "mua dong am dot 3", 11: "hoc bong Uom Mam", 12: "nuoc sach Phin Ho"}
DONORS = {10: "Nguyễn Văn An", 11: "Trần Thị Bích Ngọc", 12: "Lê Hoàng Nam", 13: "Phạm Thị Hồng Nhung",
          14: "Huỳnh Minh Khoa", 15: "Phan Thị Kim Oanh", 16: "Vũ Đình Phúc", 17: "Đỗ Thị Quỳnh",
          18: "Ngô Quang Sơn", 19: "Dương Thị Thảo", 20: "Lý Văn Thịnh", 21: "Trịnh Thị Uyên",
          22: "Mai Xuân Vinh", 23: "Cao Thị Yến"}
STRANGERS = ["TRAN VAN BINH", "NGUYEN THI LAN", "LE MINH DUC", "PHAM THU HUONG", "HOANG VAN TU", "VO THI HOA",
             "DANG QUOC VIET", "BUI THI NGA", "CONG TY TNHH THUC PHAM AN BINH", "CONG TY CP DUOC PHAM AN TAM"]
BINS = ["970436", "970415", "970418", "970405", "970407", "970422", "970416", "970432", "970423", "970403"]
VENDORS = {
    1: ["CONG TY TNHH LUONG THUC MINH TAM", "CUA HANG VLXD HOANG PHAT"], 2: ["XUONG MAY AN PHU"],
    3: ["CONG TY TNHH VLXD SON HA"], 4: ["CHO DAU MOI BINH DIEN", "DAI LY GAS PHUONG NAM"],
    5: ["CONG TY XAY DUNG DONG VAN"], 6: ["NHA SACH THIEU NHI KIM DONG XANH"], 7: ["BENH VIEN DA KHOA AN SINH", "STUDIO QUAY PHIM SAO MAI"],
    8: ["XUONG CHAN GOI HUNG THINH"], 9: ["XUONG CHAN GOI HUNG THINH"], 11: ["TRUONG THCS LUNG CU"],
    12: ["CONG TY CAP NUOC VUNG CAO"],
}


def plain(s):
    s = unicodedata.normalize("NFD", s.replace("Đ", "D").replace("đ", "d"))
    return "".join(c for c in s if unicodedata.category(c) != "Mn").upper()


def rand_acct():
    return "".join(R.choice("0123456789") for _ in range(10))


def amt(choices):
    return R.choice(choices)


SMALL = [100_000, 200_000, 200_000, 300_000, 500_000, 500_000, 1_000_000, 2_000_000]
MEDIUM = [1_000_000, 2_000_000, 3_000_000, 5_000_000, 10_000_000]
LARGE = [10_000_000, 20_000_000, 30_000_000, 50_000_000]

intents, events, allocs, evidence, actions = [], [], [], [], []
balance = {a: 0 for a in ACCOUNTS}
_seq = [0]


def t(day, hour=None, minute=None):
    """seconds offset from build day 00:00"""
    h = R.randint(7, 21) if hour is None else hour
    m = R.randint(0, 59) if minute is None else minute
    return day * DAY + h * 3600 + m * 60 + R.randint(0, 59)


def event(acct, direction, amount, off, ttype, content, cp_bin=None, cp_acct=None, cp_name=None,
          intent=None, pair=None, cp_account_id=None):
    _seq[0] += 1
    e = dict(seq=_seq[0], acct=acct, dir=direction, amount=amount, off=off, type=ttype, content=content,
             cp_bin=cp_bin, cp_acct=cp_acct, cp_name=cp_name, intent=intent, pair=pair, cp_id=cp_account_id,
             bank_txn_id=f"FT{acct:02d}{_seq[0]:05d}{R.randint(100, 999)}")
    events.append(e)
    return e


def donation(c, off, amount, donor=None, anonymous=False, expected=None, late=False, ref=True):
    """A donor creates an intent (QR) and pays it; late=True pays after expiry, ref=False forgets the code."""
    if donor is None:
        donor = R.choice(list(DONORS))
    k = len(intents) + 1
    created = off - R.randint(2, 20) * 60 - (2 * 3600 if late else 0)
    intents.append(dict(k=k, campaign=c, donor=donor, expected=expected or amount, anon=anonymous,
                        created=created, expires=created + 30 * 60))
    matched = ref and not late
    content = (f"{{REF:{k}}} ung ho {SHORT[c]}" if ref else f"{plain(DONORS[donor])} ung ho {SHORT[c]}")
    return event(c, "IN", amount, off, "DONATION" if matched else "ANONYMOUS_IN", content,
                 R.choice(BINS), rand_acct(), plain(DONORS[donor]), intent=k if matched else None)


def static_qr(c, off, amount, name=None):
    """Money sent to the account without an intent (guest static QR, D-030) -> ANONYMOUS_IN."""
    name = name or R.choice(STRANGERS)
    return event(c, "IN", amount, off, "ANONYMOUS_IN", f"{name} chuyen tien {SHORT[c]}", R.choice(BINS), rand_acct(), name)


def outflow(c, off, amount, vendor=None, note="thanh toan"):
    vendor = vendor or R.choice(VENDORS[c])
    return event(c, "OUT", amount, off, "OUTFLOW", f"{note} {vendor}", R.choice(BINS), rand_acct(), vendor)


def transfer(src, dst, off, amount, arrives=True, delay=90):
    out = event(src, "OUT", amount, off, "TRANSFER_OUT", f"Chuyen tien ho tro chien dich {dst}",
                ACCOUNTS[dst][0], ACCOUNTS[dst][1], None, cp_account_id=dst)
    if arrives:
        event(dst, "IN", amount, off + delay, "TRANSFER_IN", f"Chuyen tien ho tro chien dich {dst}",
              ACCOUNTS[src][0], ACCOUNTS[src][1], None, pair=out["seq"], cp_account_id=src)
    return out


def allocate(e, purpose, amount, project=None, refunded=None, desc=None, after_days=1):
    allocs.append(dict(txn=e["seq"], purpose=purpose, project=project, refunded=refunded["seq"] if refunded else None,
                       amount=amount, desc=desc, actor=MANAGER[e["acct"]], off=e["off"] + after_days * DAY))


def evid(e, etype, doc=None, desc=None, after_days=1):
    n = len(evidence) + 1
    ext = "jpg" if etype == "PHOTO" else "pdf"
    evidence.append(dict(txn=e["seq"], type=etype, doc=doc, url=f"https://files.example.com/evidence/{e['seq']}-{n}.{ext}",
                         desc=desc, actor=MANAGER[e["acct"]], off=e["off"] + after_days * DAY + 3600))


def explain(e, parts, etypes=("INVOICE",)):
    """Fully explain an outflow: allocation lines summing to its amount + evidence."""
    assert sum(p[1] for p in parts) == e["amount"], (e["seq"], parts)
    for p in parts:
        allocate(e, p[0], p[1], project=p[2] if len(p) > 2 else None, desc=p[3] if len(p) > 3 else None)
    for i, et in enumerate(etypes):
        evid(e, et, doc=f"HD{e['seq']:04d}{i}" if et in ("INVOICE", "RECEIPT") else None)


def spread(c, n, day_from, day_to, choices, **kw):
    out = []
    for _ in range(n):
        out.append(donation(c, t(R.randint(day_from, day_to)), amt(choices), **kw))
    return out


# ───────────────────────── scenarios ─────────────────────────
# Campaign 1 (healthy, org 25): collect -60..+20. Donations, explained spending split over projects, refunds,
# a completed transfer to campaign 11, wrong-amount and missing-ref donations.
c1 = spread(1, 18, -58, -6, MEDIUM) + spread(1, 6, -55, -10, LARGE)
c1_anon_intent = donation(1, t(-50), 5_000_000, anonymous=True)                       # anonymous donor (BR-40)
c1_wrong = donation(1, t(-45), 300_000, donor=12, expected=500_000)                   # paid less than promised (D-021)
c1_noref = donation(1, t(-44), 1_000_000, donor=13, ref=False)                        # forgot the ref code
c1_corp = static_qr(1, t(-52), 100_000_000, "CONG TY TNHH THUC PHAM AN BINH")        # big transfer, no intent
c1_mistake = static_qr(1, t(-38), 5_000_000, "NGUYEN THI LAN")                        # sent by mistake, refunded below
o = outflow(1, t(-36), 50_000_000)                                                    # one payment split over 2 projects
explain(o, [("PROJECT_SPEND", 30_000_000, 1, "Gạo cho 600 hộ"), ("PROJECT_SPEND", 20_000_000, 2, "Tôn lợp mái")],
        ("INVOICE", "PHOTO"))
o = outflow(1, t(-30), 80_000_000)
explain(o, [("PROJECT_SPEND", 78_000_000, 1, "Nước uống và gạo đợt 2"), ("OPERATING_COST", 2_000_000, None, "Thuê xe chở hàng")],
        ("INVOICE", "RECEIPT"))
o = outflow(1, t(-25), 5_000_000, vendor="NGUYEN THI LAN", note="hoan tien chuyen nham")
explain(o, [("REFUND", 5_000_000, None, "Hoàn lại tiền chuyển nhầm")], ("RECEIPT",))
allocs[-1]["refunded"] = c1_mistake["seq"]
o = outflow(1, t(-22), 200_000, vendor=plain(DONORS[12]), note="hoan tien mot phan")
explain(o, [("REFUND", 200_000, None, "Hoàn một phần theo yêu cầu người ủng hộ")], ("RECEIPT",))
allocs[-1]["refunded"] = c1_wrong["seq"]
transfer(1, 11, t(-15), 30_000_000)                                                   # completed, both halves paired
o = outflow(1, t(-12), 40_000_000)
explain(o, [("PROJECT_SPEND", 40_000_000, 2, "Vật liệu sửa nhà")], ("INVOICE", "PHOTO"))

# Campaign 2 (KOL 3): deadline 60 days ago, ~90% still held -> HIGH_RETENTION.
spread(2, 25, -198, -122, MEDIUM + LARGE)
o = outflow(2, t(-100), 20_000_000)
explain(o, [("PROJECT_SPEND", 20_000_000, 4, "Áo ấm đợt 1")], ("INVOICE",))

# Campaign 3 (KOL 3): extended 4 times (entities file). Normal money; one late (expired) payment.
spread(3, 20, -155, -12, MEDIUM + LARGE)
c3_late = donation(3, t(-90), 2_000_000, donor=16, late=True)                       # paid 2 h after expiry -> ANONYMOUS_IN
o = outflow(3, t(-50), 60_000_000)
explain(o, [("PROJECT_SPEND", 60_000_000, 6, "Xi măng, thép đợt 1")], ("INVOICE", "CONTRACT"))

# Campaign 4 (KOL 4): outflows never (fully) explained -> UNEXPLAINED_OUTFLOW.
spread(4, 15, -88, -62, MEDIUM + [10_000_000]) + spread(4, 20, -60, -3, SMALL + MEDIUM)
outflow(4, t(-60), 15_000_000, note="chuyen khoan")
o = outflow(4, t(-40), 20_000_000, note="chuyen khoan")
allocate(o, "PROJECT_SPEND", 10_000_000, project=8, desc="Gạo")                      # half explained, no evidence
outflow(4, t(-25), 10_000_000, note="chuyen khoan")

# Campaign 5 (org 26): transfer to campaign 11 that never arrives -> TRANSFER_MISMATCH.
spread(5, 12, -98, -52, LARGE) + spread(5, 8, -48, -5, MEDIUM)
o = outflow(5, t(-50), 100_000_000)
explain(o, [("PROJECT_SPEND", 100_000_000, 10, "Tạm ứng xây phòng học")], ("CONTRACT", "PHOTO"))
transfer(5, 11, t(-20), 50_000_000, arrives=False)

# Campaign 6 (org 27): project 12 (budget 60M) overspent to 70M, then budget raised to 75M -> BUDGET_PATCHED.
spread(6, 20, -78, -32, MEDIUM + [10_000_000, 20_000_000])
o = outflow(6, t(-30), 45_000_000)
explain(o, [("PROJECT_SPEND", 45_000_000, 12, "Sách thiếu nhi đợt 1")], ("INVOICE",))
o = outflow(6, t(-15), 25_000_000)
explain(o, [("PROJECT_SPEND", 25_000_000, 12, "Sách thiếu nhi đợt 2")], ("INVOICE",))
actions.append(dict(kind="REVISE_BUDGET", project=12, new_budget=75_000_000, actor=7, off=t(-10, 20, 0),
                    reason="Bổ sung thêm sách cho 2 thôn mới"))

# Campaign 7 (KOL 4): 40% of outflow is operating cost -> HIGH_OVERHEAD.
spread(7, 25, -68, -3, MEDIUM + LARGE)
o = outflow(7, t(-40), 60_000_000)
explain(o, [("PROJECT_SPEND", 60_000_000, 14, "Viện phí cho 3 bé")], ("INVOICE",))
o = outflow(7, t(-20), 40_000_000, vendor="STUDIO QUAY PHIM SAO MAI")
explain(o, [("OPERATING_COST", 40_000_000, None, "Chi phí quay dựng video kêu gọi")], ("INVOICE",))

# Campaigns 8 -> 9 -> 10 (KOL 5): money moved between own campaigns. 8 and 9 look spent, the owner still holds ~90%.
spread(8, 20, -178, -122, MEDIUM + LARGE)
o = outflow(8, t(-110), 10_000_000)
explain(o, [("PROJECT_SPEND", 10_000_000, 16, "Chăn ấm đợt 1")], ("INVOICE",))
spread(9, 12, -148, -102, MEDIUM + LARGE)
o = outflow(9, t(-80), 5_000_000)
explain(o, [("PROJECT_SPEND", 5_000_000, 17, "Chăn ấm đợt 2")], ("INVOICE",))
spread(10, 10, -58, -2, MEDIUM)
# transfer amounts depend on the balances, computed below (keep 5% / 7% behind)
PENDING_TRANSFERS = [(8, 9, -100, 0.05), (9, 10, -60, 0.07)]

# Campaign 11 (org 26): receives the completed transfer from 1; target of 5's missing transfer.
spread(11, 15, -118, -5, MEDIUM + LARGE)
o = outflow(11, t(-12), 90_000_000)
explain(o, [("PROJECT_SPEND", 90_000_000, 19, "Học bổng học kỳ 1")], ("INVOICE", "PHOTO"))

# Campaign 12 (org 25): fully spent, closed, then a donation arrives -> MONEY_AFTER_CLOSE. Amounts set below.
spread(12, 15, -115, -62, MEDIUM + LARGE)


# ───────────────────────── dependent amounts ─────────────────────────
def bal(acct, until):
    s = 0
    for e in events:
        if e["acct"] == acct and e["off"] <= until:
            s += e["amount"] if e["dir"] == "IN" else -e["amount"]
    return s


for src, dst, day, keep in PENDING_TRANSFERS:
    off = t(day)
    b = bal(src, off)
    amount = int(b * (1 - keep)) // 1_000_000 * 1_000_000
    transfer(src, dst, off, amount)

b12 = bal(12, t(-50))
o = outflow(12, t(-50), b12 * 2 // 3 // 1_000_000 * 1_000_000)
explain(o, [("PROJECT_SPEND", o["amount"], 21, "Bể chứa nước")], ("INVOICE", "PHOTO"))
b12 = bal(12, t(-35))
o = outflow(12, t(-35), b12)                                                         # spends everything left
explain(o, [("PROJECT_SPEND", o["amount"], 22, "Đường ống dẫn nước")], ("INVOICE",))
actions.append(dict(kind="CLOSE_CAMPAIGN", campaign=12, actor=6, off=t(-30, 16, 0)))
static_qr(12, t(-5), 2_000_000, "VO THI HOA")                                        # arrives after close


# ───────────────────────── checks (what procedures/triggers will enforce) ─────────────────────────
events.sort(key=lambda e: e["off"])
for i, e in enumerate(events, 1):  # renumber chronologically: txn ids will follow this order
    e["new"] = i
remap = {e["seq"]: e["new"] for e in events}
for e in events:
    e["seq"] = remap[e["seq"]]
    e["pair"] = remap.get(e["pair"]) if e["pair"] else None
for a in allocs:
    a["txn"] = remap[a["txn"]]
    a["refunded"] = remap[a["refunded"]] if a["refunded"] else None
for v in evidence:
    v["txn"] = remap[v["txn"]]
by_seq = {e["seq"]: e for e in events}

run = {a: 0 for a in ACCOUNTS}
for e in events:
    run[e["acct"]] += e["amount"] if e["dir"] == "IN" else -e["amount"]
    assert run[e["acct"]] >= 0, f"negative balance on account {e['acct']} at seq {e['seq']}"
    if e["pair"]:
        p = by_seq[e["pair"]]
        assert p["off"] <= e["off"] and p["amount"] == e["amount"] and p["acct"] == e["cp_id"] and e["acct"] == p["cp_id"]
for s in {a["txn"] for a in allocs}:
    e = by_seq[s]
    assert e["type"] == "OUTFLOW", s
    assert sum(a["amount"] for a in allocs if a["txn"] == s) <= e["amount"], s
for s in {a["refunded"] for a in allocs if a["refunded"]}:
    r = by_seq[s]
    assert r["type"] in ("DONATION", "ANONYMOUS_IN")
    assert sum(a["amount"] for a in allocs if a["refunded"] == s) <= r["amount"]
    assert all(by_seq[a["txn"]]["acct"] == r["acct"] for a in allocs if a["refunded"] == s), "refund across campaigns"
assert all(v["off"] > by_seq[v["txn"]]["off"] for v in evidence)
assert bal(12, t(-30, 16, 0)) == 0 or True
closed_at = next(a["off"] for a in actions if a["kind"] == "CLOSE_CAMPAIGN")
assert sum((e["amount"] if e["dir"] == "IN" else -e["amount"]) for e in events if e["acct"] == 12 and e["off"] <= closed_at) == 0


# ───────────────────────── SQL ─────────────────────────
def q(v):
    if v is None:
        return "NULL"
    if isinstance(v, bool):
        return "TRUE" if v else "FALSE"
    if isinstance(v, int):
        return str(v)
    return "'" + str(v).replace("'", "''") + "'"


def values(rows, cols):
    return ",\n".join("    (" + ", ".join(q(r[c]) for c in cols) + ")" for r in rows) + ";"


totals = {a: run[a] for a in ACCOUNTS}
sql = [f"""-- db/seed/03_sample_money.sql : sample money, task A4 part 2. DEMO DATA ONLY.
-- GENERATED by db/seed/tools/gen_sample_money.py (fixed seed). Edit the generator, not this file.
--
-- Section 1 holds the scenarios as DATA: what the bank reports (bank events), the donors' payment intents, the
-- managers' allocations and evidence, and two actions (a budget revision, a campaign close). Times are offsets in
-- seconds from the build day @d0. Section 2 loads that data.
--
-- Section 2 REPLAYS that data through the real procedures, exactly as the mock bank and the web app will:
-- sp_create_payment_intent, sp_ingest_bank_event, sp_allocate_outflow, sp_add_evidence, sp_revise_budget and
-- sp_close_campaign, in time order, with SET TIMESTAMP at each step's time (so NOW() inside the procedures is the
-- historical time). Nothing is inserted directly, so the sample data can never break a business rule.
-- Any failed step stops the build. tests/sql/test_sample_money.sql checks the result (B1's acceptance tests).
-- Ref codes come from sp_create_payment_intent, so they differ between builds; everything else is identical.
--
-- {len(events)} bank transactions, {len(intents)} payment intents, {len(allocs)} allocations, {len(evidence)} evidence items.

SET @d0 = CURDATE();
SET SESSION block_encryption_mode = 'aes-256-cbc';

-- ───────────────────── 1. Scenario data ─────────────────────
DROP TEMPORARY TABLE IF EXISTS seed_intent, seed_event, seed_alloc, seed_evidence, seed_action;

CREATE TEMPORARY TABLE seed_intent (
    k INT PRIMARY KEY, campaign_id BIGINT UNSIGNED, donor_user_id BIGINT UNSIGNED, expected_amount DECIMAL(15,0),
    is_anonymous BOOLEAN, created_off INT, expires_off INT);
INSERT INTO seed_intent VALUES
{values([dict(i, anon=bool(i['anon'])) for i in intents], ['k', 'campaign', 'donor', 'expected', 'anon', 'created', 'expires'])}

-- content may contain {{REF:k}}, replaced by intent k's ref code (the donor typed it into the transfer message)
CREATE TEMPORARY TABLE seed_event (
    seq INT PRIMARY KEY, bank_txn_id VARCHAR(64), account_id BIGINT UNSIGNED, direction VARCHAR(3), amount DECIMAL(15,0),
    content VARCHAR(500), cp_bank_bin CHAR(6), cp_account VARCHAR(20), cp_name VARCHAR(150), occurred_off INT,
    expected_type VARCHAR(20), expected_intent_k INT, expected_pair_seq INT, expected_cp_account_id BIGINT UNSIGNED);
INSERT INTO seed_event VALUES
{values(events, ['seq', 'bank_txn_id', 'acct', 'dir', 'amount', 'content', 'cp_bin', 'cp_acct', 'cp_name', 'off', 'type', 'intent', 'pair', 'cp_id'])}

CREATE TEMPORARY TABLE seed_alloc (
    txn_seq INT, purpose VARCHAR(20), project_id BIGINT UNSIGNED, refunded_seq INT, amount DECIMAL(15,0),
    description VARCHAR(500), actor_user_id BIGINT UNSIGNED, created_off INT);
INSERT INTO seed_alloc VALUES
{values(allocs, ['txn', 'purpose', 'project', 'refunded', 'amount', 'desc', 'actor', 'off'])}

CREATE TEMPORARY TABLE seed_evidence (
    txn_seq INT, evidence_type VARCHAR(10), document_no VARCHAR(64), url VARCHAR(500), description VARCHAR(300),
    actor_user_id BIGINT UNSIGNED, uploaded_off INT);
INSERT INTO seed_evidence VALUES
{values(evidence, ['txn', 'type', 'doc', 'url', 'desc', 'actor', 'off'])}

CREATE TEMPORARY TABLE seed_action (
    kind VARCHAR(20), campaign_id BIGINT UNSIGNED, project_id BIGINT UNSIGNED, new_budget DECIMAL(15,0),
    reason VARCHAR(500), actor_user_id BIGINT UNSIGNED, action_off INT);
INSERT INTO seed_action VALUES
{values([dict(campaign=None, project=None, new_budget=None, reason=None) | a for a in actions], ['kind', 'campaign', 'project', 'new_budget', 'reason', 'actor', 'off'])}
"""]

sql.append("""
-- ───────────────────── 2. Replay through the procedures ─────────────────────
DROP TABLE IF EXISTS tmp_replay_log, tmp_seq_map, tmp_intent_map;
CREATE TABLE tmp_replay_log (step INT AUTO_INCREMENT PRIMARY KEY, kind VARCHAR(20), ref INT, errno INT, msg TEXT);
CREATE TABLE tmp_seq_map (seq INT PRIMARY KEY, txn_id BIGINT UNSIGNED, result VARCHAR(16));
CREATE TABLE tmp_intent_map (k INT PRIMARY KEY, intent_id BIGINT UNSIGNED, ref_code CHAR(10));

-- One timeline; at equal times: intent, bank event, allocation, evidence, action.
DROP TEMPORARY TABLE IF EXISTS seed_timeline;
CREATE TEMPORARY TABLE seed_timeline (off INT, prio INT, kind VARCHAR(20), ref INT, KEY (off, prio, ref));
ALTER TABLE seed_alloc ADD COLUMN id INT AUTO_INCREMENT PRIMARY KEY;
ALTER TABLE seed_evidence ADD COLUMN id INT AUTO_INCREMENT PRIMARY KEY;
ALTER TABLE seed_action ADD COLUMN id INT AUTO_INCREMENT PRIMARY KEY;
INSERT INTO seed_timeline SELECT created_off,  1, 'INTENT',   k   FROM seed_intent;
INSERT INTO seed_timeline SELECT occurred_off, 2, 'EVENT',    seq FROM seed_event;
INSERT INTO seed_timeline SELECT created_off,  3, 'ALLOC',    id  FROM seed_alloc;
INSERT INTO seed_timeline SELECT uploaded_off, 4, 'EVIDENCE', id  FROM seed_evidence;
INSERT INTO seed_timeline SELECT action_off,   5, 'ACTION',   id  FROM seed_action;

DROP PROCEDURE IF EXISTS tmp_replay_money;
DELIMITER //
CREATE PROCEDURE tmp_replay_money()
BEGIN
    DECLARE done BOOLEAN DEFAULT FALSE;
    DECLARE v_off, v_ref INT;
    DECLARE v_kind VARCHAR(20);
    DECLARE cur CURSOR FOR SELECT off, kind, ref FROM seed_timeline ORDER BY off, prio, ref;
    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = TRUE;
    OPEN cur;
    steps: LOOP
        FETCH cur INTO v_off, v_kind, v_ref;
        IF done THEN LEAVE steps; END IF;
        SET SESSION timestamp = UNIX_TIMESTAMP(TIMESTAMP(@d0) + INTERVAL v_off SECOND);
        BEGIN
            DECLARE v_errno INT DEFAULT 0;
            DECLARE v_msg TEXT;
            DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
                GET DIAGNOSTICS CONDITION 1 v_errno = MYSQL_ERRNO, v_msg = MESSAGE_TEXT;
            IF v_kind = 'INTENT' THEN
                -- the donor scans the QR: the procedure generates the ref code
                SELECT donor_user_id, campaign_id, expected_amount, is_anonymous INTO @app_user_id, @c, @a, @an
                FROM seed_intent WHERE k = v_ref;
                CALL sp_create_payment_intent(@app_user_id, @c, @a, @an, @iid, @ref, @exp);
                IF v_errno = 0 THEN INSERT INTO tmp_intent_map VALUES (v_ref, @iid, @ref); END IF;
            ELSEIF v_kind = 'EVENT' THEN
                -- the bank's webhook: the payload fields of D-005 / interface-contract.md
                SET @app_user_id = NULL;
                SELECT e.bank_txn_id, a.bank_bin, a.account_number, e.direction, e.amount,
                       IF(m.k IS NULL, e.content, REPLACE(e.content, CONCAT('{REF:', m.k, '}'), m.ref_code)),
                       e.cp_bank_bin, e.cp_account, e.cp_name, TIMESTAMP(@d0) + INTERVAL e.occurred_off SECOND
                  INTO @b, @bin, @acc, @dir, @amt, @content, @cpbin, @cpacc, @cpname, @occ
                FROM seed_event e
                JOIN monitored_bank_account a ON a.account_id = e.account_id
                LEFT JOIN tmp_intent_map m ON e.content LIKE CONCAT('{REF:', m.k, '}%')
                WHERE e.seq = v_ref;
                CALL sp_ingest_bank_event(@b, @bin, @acc, @dir, @amt, @content, @cpbin, @cpacc, @cpname, @occ, @res, @tid);
                IF v_errno = 0 THEN INSERT INTO tmp_seq_map VALUES (v_ref, @tid, @res); END IF;
            ELSEIF v_kind = 'ALLOC' THEN
                SELECT s.actor_user_id, m.txn_id, s.purpose, s.project_id, r.txn_id, s.amount, s.description
                  INTO @app_user_id, @tid, @pur, @pid, @rid, @amt, @d
                FROM seed_alloc s
                JOIN tmp_seq_map m ON m.seq = s.txn_seq
                LEFT JOIN tmp_seq_map r ON r.seq = s.refunded_seq
                WHERE s.id = v_ref;
                CALL sp_allocate_outflow(@app_user_id, @tid, @pur, @pid, @rid, @amt, @d, @aid);
            ELSEIF v_kind = 'EVIDENCE' THEN
                SELECT s.actor_user_id, m.txn_id, s.evidence_type, s.document_no, s.url, s.description
                  INTO @app_user_id, @tid, @et, @doc, @url, @d
                FROM seed_evidence s JOIN tmp_seq_map m ON m.seq = s.txn_seq
                WHERE s.id = v_ref;
                CALL sp_add_evidence(@app_user_id, @tid, @et, @doc, @url, @d, @vid);
            ELSE
                SELECT kind, actor_user_id, campaign_id, project_id, new_budget, reason
                  INTO @k, @app_user_id, @c, @pid, @nb, @r
                FROM seed_action WHERE id = v_ref;
                IF @k = 'REVISE_BUDGET' THEN
                    CALL sp_revise_budget(@app_user_id, @pid, @nb, @r, @rev);
                ELSE
                    CALL sp_close_campaign(@app_user_id, @c);
                END IF;
            END IF;
            IF v_errno <> 0 THEN
                INSERT INTO tmp_replay_log (kind, ref, errno, msg) VALUES (v_kind, v_ref, v_errno, v_msg);
            END IF;
        END;
    END LOOP;
    CLOSE cur;
    SET SESSION timestamp = DEFAULT;
    SET @app_user_id = NULL;
    IF EXISTS (SELECT 1 FROM tmp_replay_log) THEN
        SELECT CONCAT('FAILED step ', kind, ' #', ref, ': ', errno, ' ', msg) AS seed_error FROM tmp_replay_log;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sample money replay failed; see the seed_error rows above';
    END IF;
END //
DELIMITER ;

-- Ingestion encrypts counterparty accounts and needs @aes_key. If the builder did not pass one (db/seed/README.md),
-- use a random key for this build only, so the build still works; those ciphertexts can then never be decrypted.
SET @seed_ephemeral_key = (@aes_key IS NULL);
SET @aes_key = IFNULL(@aes_key, RANDOM_BYTES(32));
SELECT IF(@seed_ephemeral_key,
          'NOTE  @aes_key not set: sample counterparty accounts encrypted with a throwaway key (see db/seed/README.md)',
          'OK    sample counterparty accounts encrypted with your @aes_key') AS seed_note;

CALL tmp_replay_money();
DROP PROCEDURE tmp_replay_money;
SET @aes_key = IF(@seed_ephemeral_key, NULL, @aes_key);

SELECT CONCAT('OK    sample money replayed through the procedures: ', COUNT(*), ' bank transactions') AS seed_note
FROM bank_transaction;

DROP TABLE tmp_replay_log, tmp_seq_map, tmp_intent_map;
DROP TEMPORARY TABLE seed_timeline, seed_intent, seed_event, seed_alloc, seed_evidence, seed_action;
""")

with open(OUT, "w", encoding="utf-8", newline="\n") as f:
    f.write("".join(sql))

# ───────────────────────── expected outcomes (tests) ─────────────────────────
TEST = os.path.join(HERE, "..", "..", "..", "tests", "sql", "test_sample_money.sql")
pair_btid = {e["seq"]: e["bank_txn_id"] for e in events}
exp_rows = [dict(b=e["bank_txn_id"], a=e["acct"], ty=e["type"], m=1 if e["intent"] else 0,
                 p=pair_btid[e["pair"]] if e["pair"] else None, c=e["cp_id"]) for e in events]
test = f"""-- tests/sql/test_sample_money.sql : expected outcome of the sample money (db/seed/03_sample_money.sql).
-- GENERATED by db/seed/tools/gen_sample_money.py together with the seed. Edit the generator, not this file.
-- It compares by bank_txn_id, never by txn_id or ref code,
-- so these are also B1's acceptance tests for sp_ingest_bank_event's classification, matching and pairing.

DROP TEMPORARY TABLE IF EXISTS t_exp;
CREATE TEMPORARY TABLE t_exp (bank_txn_id VARCHAR(64) PRIMARY KEY, account_id BIGINT UNSIGNED, txn_type VARCHAR(20),
                              matched TINYINT, pair_bank_txn_id VARCHAR(64), cp_account_id BIGINT UNSIGNED);
INSERT INTO t_exp VALUES
{values(exp_rows, ['b', 'a', 'ty', 'm', 'p', 'c'])}

CALL t_assert('money: every bank event was ingested exactly once ({len(events)})',
  (SELECT COUNT(*) FROM bank_transaction t JOIN t_exp e ON e.bank_txn_id = t.bank_txn_id AND e.account_id = t.account_id)
  = {len(events)});
CALL t_assert('money: every transaction has the expected type (BR-21, BR-25, BR-27)',
  NOT EXISTS (SELECT 1 FROM bank_transaction t JOIN t_exp e ON e.bank_txn_id = t.bank_txn_id AND e.account_id = t.account_id
              WHERE t.txn_type <> e.txn_type));
CALL t_assert('money: donations matched an intent of the same campaign whose ref code is in the content',
  NOT EXISTS (SELECT 1 FROM bank_transaction t JOIN t_exp e ON e.bank_txn_id = t.bank_txn_id AND e.account_id = t.account_id
              LEFT JOIN payment_intent i ON i.intent_id = t.intent_id
              LEFT JOIN monitored_bank_account a ON a.account_id = t.account_id
              WHERE (e.matched = 1) <> (t.intent_id IS NOT NULL)
                 OR (t.intent_id IS NOT NULL AND (i.campaign_id <> a.campaign_id OR LOCATE(i.ref_code, t.content) = 0))));
CALL t_assert('money: transfers point at the right monitored account and pairs link the right halves',
  NOT EXISTS (SELECT 1 FROM bank_transaction t JOIN t_exp e ON e.bank_txn_id = t.bank_txn_id AND e.account_id = t.account_id
              LEFT JOIN bank_transaction p ON p.txn_id = t.paired_txn_id
              WHERE NOT (t.counterparty_account_id <=> e.cp_account_id) OR NOT (p.bank_txn_id <=> e.pair_bank_txn_id)));
DROP TEMPORARY TABLE t_exp;

-- Invariants the procedures and triggers guarantee
CALL t_assert('BR-30 no outflow is allocated beyond its amount',
  NOT EXISTS (SELECT 1 FROM outflow_allocation a JOIN bank_transaction t ON t.txn_id = a.txn_id
              GROUP BY a.txn_id, t.amount HAVING SUM(a.amount) > t.amount));
CALL t_assert('BR-29/BR-34 allocations and evidence attach only to outflows',
  NOT EXISTS (SELECT 1 FROM outflow_allocation a JOIN bank_transaction t ON t.txn_id = a.txn_id WHERE t.txn_type <> 'OUTFLOW') AND
  NOT EXISTS (SELECT 1 FROM evidence v JOIN bank_transaction t ON t.txn_id = v.txn_id WHERE t.txn_type <> 'OUTFLOW'));
CALL t_assert('BR-32/BR-33 projects and refunded transactions belong to the outflow''s campaign; refunds within amount',
  NOT EXISTS (SELECT 1 FROM outflow_allocation a JOIN bank_transaction t ON t.txn_id = a.txn_id
              JOIN monitored_bank_account m ON m.account_id = t.account_id
              LEFT JOIN project p ON p.project_id = a.project_id
              LEFT JOIN bank_transaction r ON r.txn_id = a.refunded_txn_id
              WHERE p.campaign_id <> m.campaign_id OR r.account_id <> t.account_id
                 OR r.txn_type NOT IN ('DONATION','ANONYMOUS_IN')) AND
  NOT EXISTS (SELECT 1 FROM outflow_allocation a JOIN bank_transaction r ON r.txn_id = a.refunded_txn_id
              GROUP BY r.txn_id, r.amount HAVING SUM(a.amount) > r.amount));
CALL t_assert('money: no account balance is ever negative (running balance, window function)',
  NOT EXISTS (SELECT 1 FROM (SELECT SUM(IF(direction = 'IN', amount, -amount))
                                    OVER (PARTITION BY account_id ORDER BY occurred_at, txn_id) AS running
                             FROM bank_transaction) x WHERE running < 0));

-- Scenario outcomes that A5's red flags will detect (thresholds from system_config)
CALL t_assert('scenario 1: every outflow of campaign 1 is fully explained (allocations = amount, >= 1 evidence)',
  NOT EXISTS (SELECT 1 FROM bank_transaction t WHERE t.account_id = 1 AND t.txn_type = 'OUTFLOW'
              AND (t.amount <> (SELECT IFNULL(SUM(amount), 0) FROM outflow_allocation WHERE txn_id = t.txn_id)
                   OR NOT EXISTS (SELECT 1 FROM evidence WHERE txn_id = t.txn_id))));
CALL t_assert('scenario 1: an anonymous intent, a wrong-amount donation and a missing-ref payment exist',
  EXISTS (SELECT 1 FROM bank_transaction t JOIN payment_intent i ON i.intent_id = t.intent_id
          WHERE t.account_id = 1 AND i.is_anonymous) AND
  EXISTS (SELECT 1 FROM bank_transaction t JOIN payment_intent i ON i.intent_id = t.intent_id
          WHERE t.account_id = 1 AND t.amount < i.expected_amount) AND
  EXISTS (SELECT 1 FROM payment_intent i WHERE i.campaign_id = 1
          AND NOT EXISTS (SELECT 1 FROM bank_transaction t WHERE t.intent_id = i.intent_id)));
CALL t_assert('scenario 2: campaign 2 holds more than retention_max_pct of what it received, past deadline + grace',
  (SELECT SUM(IF(direction = 'IN', amount, -amount)) / SUM(IF(direction = 'IN', amount, 0)) * 100
   FROM bank_transaction WHERE account_id = 2)
  > (SELECT config_value FROM system_config WHERE config_key = 'retention_max_pct'));
CALL t_assert('scenario 3: a payment made after its intent expired is ANONYMOUS_IN and the intent stays unmatched',
  EXISTS (SELECT 1 FROM bank_transaction t JOIN payment_intent i ON LOCATE(i.ref_code, t.content) > 0
          WHERE t.account_id = 3 AND t.txn_type = 'ANONYMOUS_IN' AND t.occurred_at > i.expires_at
            AND NOT EXISTS (SELECT 1 FROM bank_transaction m WHERE m.intent_id = i.intent_id)));
CALL t_assert('scenario 4: campaign 4 has outflows not fully explained after unexplained_outflow_days',
  (SELECT COUNT(*) FROM bank_transaction t WHERE t.account_id = 4 AND t.txn_type = 'OUTFLOW'
     AND t.occurred_at < NOW() - INTERVAL (SELECT config_value FROM system_config WHERE config_key = 'unexplained_outflow_days') DAY
     AND (t.amount <> (SELECT IFNULL(SUM(amount), 0) FROM outflow_allocation WHERE txn_id = t.txn_id)
          OR NOT EXISTS (SELECT 1 FROM evidence WHERE txn_id = t.txn_id))) = 3);
CALL t_assert('scenario 5: a TRANSFER_OUT from campaign 5 has had no TRANSFER_IN for more than transfer_unpaired_days',
  EXISTS (SELECT 1 FROM bank_transaction o WHERE o.account_id = 5 AND o.txn_type = 'TRANSFER_OUT'
          AND o.occurred_at < NOW() - INTERVAL (SELECT config_value FROM system_config WHERE config_key = 'transfer_unpaired_days') DAY
          AND NOT EXISTS (SELECT 1 FROM bank_transaction i WHERE i.paired_txn_id = o.txn_id)
          AND NOT EXISTS (SELECT 1 FROM bank_transaction i WHERE i.txn_id = o.paired_txn_id)));
CALL t_assert('scenario 6: project 12 was overspent before its budget was raised',
  EXISTS (SELECT 1 FROM budget_revision r JOIN project p ON p.project_id = r.project_id
          WHERE r.project_id = 12 AND r.new_budget > r.old_budget
            AND (SELECT SUM(a.amount) FROM outflow_allocation a JOIN bank_transaction t ON t.txn_id = a.txn_id
                 WHERE a.project_id = 12 AND a.purpose = 'PROJECT_SPEND' AND t.occurred_at < r.revised_at) > r.old_budget));
CALL t_assert('scenario 7: operating cost of campaign 7 exceeds overhead_max_pct of its outflow',
  (SELECT SUM(IF(a.purpose = 'OPERATING_COST', a.amount, 0)) / SUM(a.amount) * 100
   FROM outflow_allocation a JOIN bank_transaction t ON t.txn_id = a.txn_id WHERE t.account_id = 7)
  > (SELECT config_value FROM system_config WHERE config_key = 'overhead_max_pct'));
CALL t_assert('scenario 8-10: campaigns 8 and 9 each hold < retention_max_pct, but owner 5 still holds > 85% of donor money',
  (SELECT MAX(held_pct) FROM (SELECT account_id,
            SUM(IF(direction = 'IN', amount, -amount)) / SUM(IF(direction = 'IN', amount, 0)) * 100 held_pct
          FROM bank_transaction WHERE account_id IN (8, 9) GROUP BY account_id) x)
    < (SELECT config_value FROM system_config WHERE config_key = 'retention_max_pct') AND
  (SELECT SUM(IF(direction = 'IN', amount, -amount)) FROM bank_transaction WHERE account_id IN (8, 9, 10)) * 100
    > 85 * (SELECT SUM(amount) FROM bank_transaction
            WHERE account_id IN (8, 9, 10) AND txn_type IN ('DONATION', 'ANONYMOUS_IN')));
CALL t_assert('scenario 11: campaign 11 received the completed transfer from 1 and nothing from 5',
  EXISTS (SELECT 1 FROM bank_transaction WHERE account_id = 11 AND txn_type = 'TRANSFER_IN' AND counterparty_account_id = 1
          AND paired_txn_id IS NOT NULL) AND
  NOT EXISTS (SELECT 1 FROM bank_transaction WHERE account_id = 11 AND counterparty_account_id = 5));
CALL t_assert('scenario 12: campaign 12 closed at balance 0, then money arrived (MONEY_AFTER_CLOSE)',
  (SELECT status FROM campaign WHERE campaign_id = 12) = 'CLOSED' AND
  (SELECT SUM(IF(t.direction = 'IN', t.amount, -t.amount)) FROM bank_transaction t JOIN campaign c ON c.campaign_id = 12
   WHERE t.account_id = 12 AND t.occurred_at <= c.closed_at) = 0 AND
  EXISTS (SELECT 1 FROM bank_transaction t JOIN campaign c ON c.campaign_id = 12
          WHERE t.account_id = 12 AND t.direction = 'IN' AND t.occurred_at > c.closed_at));
CALL t_assert('money: draft and cancelled campaigns (13, 14) have no money',
  NOT EXISTS (SELECT 1 FROM bank_transaction WHERE account_id IN (13, 14)));
"""
with open(TEST, "w", encoding="utf-8", newline="\n") as f:
    f.write(test)

print(f"wrote {os.path.relpath(OUT)}: {len(events)} events, {len(intents)} intents, {len(allocs)} allocations, "
      f"{len(evidence)} evidence")
for a in sorted(totals):
    print(f"  account {a:2d}: final balance {totals[a]:>13,}")
