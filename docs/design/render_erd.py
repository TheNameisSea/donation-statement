"""Render docs/design/erd.dbml to erd.svg with a fixed layout and orthogonal edge routing.

Usage:  python docs/design/render_erd.py            (writes docs/design/erd.svg)
PNG:    open erd.svg in a browser and screenshot, or use headless Edge/Chrome --screenshot.

Layout: tables are placed in hand-chosen columns. Every relationship line runs in the
gap between columns (each line gets its own vertical lane, ordered to minimise
crossings), so no line ever passes behind a table. "Who did it" FKs to user_account
(created_by_user_id, ...) are tagged in the table instead of drawn, to keep the
diagram readable; they are real FKs in the DBML and DDL.
"""
import html
import itertools
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
DBML = os.path.join(HERE, "erd.dbml")
OUT = os.path.join(HERE, "erd.svg")

# ───────────────────────── layout (edit here) ─────────────────────────
COLUMNS = [
    ["user_account", "kyc_request", "org_member", "campaign_request"],
    ["party", "person", "organization", "system_config", "audit_log"],
    ["campaign", "campaign_period_history", "flag"],
    ["payment_intent", "monitored_bank_account", "bank", "project", "budget_revision"],
    ["bank_transaction", "outflow_allocation", "evidence"],
]
# extra vertical offset before a table (to line rows up with their partners)
Y_OFFSET = {}
# side used by same-column relationships: (src_table, src_col) -> 'L' or 'R'
SAME_COL_SIDE = {
    ("campaign_request", "user_id"): "L",
    ("person", "party_id"): "R",
    ("organization", "party_id"): "R",
    ("campaign_period_history", "campaign_id"): "R",
    ("flag", "campaign_id"): "R",
    ("monitored_bank_account", "bank_bin"): "R",
    ("budget_revision", "project_id"): "L",
    ("outflow_allocation", "txn_id"): "R",
    ("outflow_allocation", "refunded_txn_id"): "R",
    ("evidence", "txn_id"): "R",
    ("bank_transaction", "paired_txn_id"): "L",
}
GROUP_COLOR = {
    "identity": "#2f5d8a",
    "campaign": "#2e7d5b",
    "money": "#a8571a",
    "oversight": "#6b4f9e",
}
TABLE_GROUP = {
    **dict.fromkeys(["party", "person", "organization", "user_account", "kyc_request", "org_member"], "identity"),
    **dict.fromkeys(["campaign", "campaign_period_history", "project", "budget_revision",
                     "monitored_bank_account", "bank", "campaign_request"], "campaign"),
    **dict.fromkeys(["payment_intent", "bank_transaction", "outflow_allocation", "evidence"], "money"),
    **dict.fromkeys(["flag", "audit_log", "system_config"], "oversight"),
}

# ───────────────────────── geometry ─────────────────────────
CW = 7.3          # monospace char width at FONT px
FONT = 12.5
ROW_H = 22
HEAD_H = 30
TABLE_GAP = 46    # vertical space between tables
LANE = 15         # spacing between lanes
GAP_PAD = 34      # free space on each side of the lanes in a gap
MARGIN_X = 30
TOP = 150         # y where tables start (title + legend above)
CHANNEL_Y0 = 118  # first horizontal channel for long edges
LINE = "#5b6b7d"


def strip_quotes(s):
    return re.sub(r"'''.*?'''|'[^']*'|\"[^\"]*\"|`[^`]*`", "", s, flags=re.S)


def parse(path):
    text = open(path, encoding="utf-8").read()
    tables, refs = {}, []
    for m in re.finditer(r"^Table (\w+) \{(.*?)^\}", text, flags=re.S | re.M):
        name, body = m.group(1), m.group(2)
        body = re.sub(r"Note:\s*'''.*?'''", "", body, flags=re.S)
        cols, in_idx = [], False
        for line in body.splitlines():
            s = line.strip()
            if not s or s.startswith("//") or s.startswith("Note:"):
                continue
            if s.startswith("indexes"):
                in_idx = True
                continue
            if in_idx:
                if s == "}":
                    in_idx = False
                    continue
                im = re.match(r"\(([^)]*)\)\s*\[(.*)\]", s)
                if im and re.search(r"\bpk\b", strip_quotes(im.group(2))):
                    for c in [x.strip() for x in im.group(1).split(",")]:
                        for col in cols:
                            if col["name"] == c:
                                col["pk"] = True
                continue
            cm = re.match(r"(\w+)\s+([\w(),]+)\s*(?:\[(.*)\])?$", s)
            if not cm:
                continue
            attrs = strip_quotes(cm.group(3) or "")
            cols.append({
                "name": cm.group(1),
                "type": cm.group(2),
                "pk": bool(re.search(r"\bpk\b", attrs)),
                "nn": bool(re.search(r"not null", attrs)),
                "uq": bool(re.search(r"\bunique\b", attrs)),
                "fk": None,
            })
        for c in cols:
            if c["pk"]:
                c["nn"] = True
        tables[name] = cols
    for m in re.finditer(r"^Ref:\s*(\w+)\.\(?([\w, ]+?)\)?\s*([<>-])\s*(\w+)\.\(?([\w, ]+?)\)?\s*$",
                         text, flags=re.M):
        st, scols, kind, dt, dcols = m.groups()
        refs.append({"st": st, "sc": scols.split(",")[0].strip(), "kind": kind,
                     "dt": dt, "dc": dcols.split(",")[0].strip(),
                     "composite": "," in scols})
    return tables, refs


def main():
    tables, refs = parse(DBML)
    placed = [t for col in COLUMNS for t in col]
    assert sorted(placed) == sorted(tables), set(tables) ^ set(placed)

    # classify refs: audit refs (*_by_user_id -> user_account) are tagged, not drawn
    edges = []
    for r in refs:
        col = next(c for c in tables[r["st"]] if c["name"] == r["sc"])
        if r["dt"] == "user_account" and r["sc"].endswith("_by_user_id"):
            col["fk"] = "user"
            continue
        col["fk"] = "fk"
        if r["composite"]:
            next(c for c in tables[r["st"]] if c["name"] == "party_type")["fk"] = "fk"
        r["nullable"] = not col["nn"]
        edges.append(r)

    # table sizes
    def badges(c):
        b = []
        if c["pk"]:
            b.append("PK")
        if c["fk"] == "fk":
            b.append("FK")
        if c["uq"] and not c["pk"]:
            b.append("UQ")
        if c["nn"] and not c["pk"]:
            b.append("NN")
        return " ".join(b)

    size = {}
    for t, cols in tables.items():
        n = max(len(c["name"]) for c in cols)
        ty = max(len(c["type"]) + (7 if c["fk"] == "user" else 0) for c in cols)
        bd = max(len(badges(c)) for c in cols)
        w = max(14 + (n + ty + bd) * CW + 48, len(t) * 8.5 + 40)
        size[t] = (w, HEAD_H + ROW_H * len(cols) + 6)

    col_of = {t: i for i, col in enumerate(COLUMNS) for t in col}
    col_w = [max(size[t][0] for t in col) for col in COLUMNS]

    # vertical positions
    pos = {}
    for i, col in enumerate(COLUMNS):
        y = TOP
        for t in col:
            y += Y_OFFSET.get(t, 0)
            pos[t] = [0, y]
            y += size[t][1] + TABLE_GAP

    def row_y(t, c):
        idx = next(i for i, x in enumerate(tables[t]) if x["name"] == c)
        return pos[t][1] + HEAD_H + ROW_H * idx + ROW_H / 2

    # route each edge into gap segments.  gap k = space left of column k (k = 0..len)
    # each "gap item": (edge id, list of stubs (y, side 'L'/'R' of the gap), y-span)
    gap_items = {k: [] for k in range(len(COLUMNS) + 1)}
    channel_edges = []
    for ei, e in enumerate(edges):
        sc, dc = col_of[e["st"]], col_of[e["dt"]]
        ys, yd = row_y(e["st"], e["sc"]), row_y(e["dt"], e["dc"])
        if sc == dc:
            side = SAME_COL_SIDE.get((e["st"], e["sc"]), "R")
            g = sc if side == "L" else sc + 1
            stub_side = "R" if side == "L" else "L"  # table sits on this side of the gap
            e["route"] = ("same", g)
            gap_items[g].append((ei, [(ys, stub_side), (yd, stub_side)], (min(ys, yd), max(ys, yd))))
        elif abs(sc - dc) == 1:
            g = max(sc, dc)
            e["route"] = ("adj", g)
            s_side = "L" if sc < dc else "R"
            d_side = "L" if dc < sc else "R"
            gap_items[g].append((ei, [(ys, s_side), (yd, d_side)], (min(ys, yd), max(ys, yd))))
        else:
            ch = CHANNEL_Y0 - 14 * len(channel_edges)
            channel_edges.append(ei)
            gs = sc + 1 if dc > sc else sc
            gd = dc if dc > sc else dc + 1
            e["route"] = ("chan", gs, gd, ch)
            gap_items[gs].append((ei, [(ys, "L" if dc > sc else "R")], (ch, ys)))
            gap_items[gd].append((ei, [(yd, "R" if dc > sc else "L")], (ch, yd)))

    # order lanes in each gap to minimise crossings (brute force, gaps are small)
    def cost(order):
        c = 0
        for a in range(len(order)):
            for b in range(a + 1, len(order)):
                ia, ib = order[a], order[b]     # ia is left of ib
                for (y, side) in ib[1]:
                    if side == "L" and ia[2][0] < y < ia[2][1]:
                        c += 1
                for (y, side) in ia[1]:
                    if side == "R" and ib[2][0] < y < ib[2][1]:
                        c += 1
                for (y1, s1) in ia[1]:
                    for (y2, s2) in ib[1]:
                        if abs(y1 - y2) < 1 and s1 == "R" and s2 == "L":
                            c += 10  # collinear overlap
        return c

    lane_of = {}
    gap_w = []
    for g in range(len(COLUMNS) + 1):
        items = gap_items[g]
        best = None
        if len(items) <= 8:
            for perm in itertools.permutations(items):
                k = cost(perm)
                if best is None or k < best[0]:
                    best = (k, perm)
        else:
            best = (cost(items), items)
        order = list(best[1]) if best else []
        for li, it in enumerate(order):
            lane_of[(it[0], g)] = li
        gap_w.append(max(len(order) - 1, 0) * LANE + 2 * GAP_PAD if g not in (0, len(COLUMNS)) or order
                      else MARGIN_X)

    # x positions
    gap_x = []
    x = 0
    col_x = []
    for i in range(len(COLUMNS)):
        gap_x.append(x)
        x += gap_w[i]
        col_x.append(x)
        x += col_w[i]
    gap_x.append(x)
    x += gap_w[-1]
    width = x
    for t in placed:
        pos[t][0] = col_x[col_of[t]]
    height = max(pos[t][1] + size[t][1] for t in placed) + 40

    def lane_x(ei, g):
        return gap_x[g] + GAP_PAD + LANE * lane_of[(ei, g)]

    def left(t):
        return pos[t][0]

    def right(t):
        return pos[t][0] + size[t][0]

    # ───────────────────────── draw ─────────────────────────
    out = []
    a = out.append
    a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{width:.0f}" height="{height:.0f}" '
      f'viewBox="0 0 {width:.0f} {height:.0f}" font-family="Consolas, \'DejaVu Sans Mono\', monospace">')
    a(f'<rect width="100%" height="100%" fill="#ffffff"/>')
    a('<style>.t{font-size:%spx;fill:#1f2933}.ty{font-size:%spx;fill:#7b8794}'
      '.b{font-size:10px;fill:#9aa5b1}.pk{font-weight:bold}.h{font-size:14px;fill:#fff;font-weight:bold}'
      '.u{font-size:10px;fill:#c2410c}.title{font-family:Segoe UI,Arial,sans-serif;font-size:24px;font-weight:600;fill:#1f2933}'
      '.lg{font-family:Segoe UI,Arial,sans-serif;font-size:13px;fill:#3e4c59}</style>' % (FONT, FONT))

    # title + legend
    a(f'<text class="title" x="{MARGIN_X}" y="42">Donation Statement: ERD ({len(tables)} tables)</text>')
    lx, ly = MARGIN_X, 72
    for g, label in [("identity", "Parties &amp; identity"), ("campaign", "Campaigns &amp; budgets"),
                     ("money", "Money"), ("oversight", "Oversight")]:
        a(f'<rect x="{lx}" y="{ly - 11}" width="14" height="14" rx="3" fill="{GROUP_COLOR[g]}"/>')
        a(f'<text class="lg" x="{lx + 20}" y="{ly}">{label}</text>')
        lx += 20 + len(label.replace("&amp;", "&")) * 7.2 + 26
    a(f'<text class="lg" x="{lx + 10}" y="{ly}">PK primary key · FK foreign key · UQ unique · NN not null · '
      f'<tspan fill="#c2410c">→user</tspan> FK to user_account (who did it; line omitted)</text>')
    # notation legend
    ly2 = 98
    lx = MARGIN_X
    a(f'<text class="lg" x="{lx}" y="{ly2}">Each line joins an FK column to the key it references. A nullable FK has no NN tag.</text>')
    lx += 560
    for kind, label in [("many", "many"), ("one", "one"),]:
        a(f'<line x1="{lx}" y1="{ly2 - 4}" x2="{lx + 40}" y2="{ly2 - 4}" stroke="{LINE}" stroke-width="1.4"/>')
        a(marker(lx + 40, ly2 - 4, -1, kind))
        a(f'<text class="lg" x="{lx + 50}" y="{ly2}">{label}</text>')
        lx += 50 + len(label) * 7.2 + 30

    # edge geometry
    paths = []
    for ei, e in enumerate(edges):
        st, dt = e["st"], e["dt"]
        ys, yd = row_y(st, e["sc"]), row_y(dt, e["dc"])
        r = e["route"]
        if r[0] == "chan":
            _, gs, gd, ch = r
            sx = right(st) if gs == col_of[st] + 1 else left(st)
            dx = right(dt) if gd == col_of[dt] + 1 else left(dt)
            l1, l2 = lane_x(ei, gs), lane_x(ei, gd)
            pts = [(sx, ys), (l1, ys), (l1, ch), (l2, ch), (l2, yd), (dx, yd)]
        else:
            g = r[1]
            lx_ = lane_x(ei, g)
            sx = right(st) if g == col_of[st] + 1 else left(st)
            dx = right(dt) if g == col_of[dt] + 1 else left(dt)
            pts = [(sx, ys), (lx_, ys), (lx_, yd), (dx, yd)]
        paths.append([list(pt) for pt in pts])

    # Several lines ending at the same key on the same side of a table would share their last segment and look
    # like one line. Give each its own y inside the row: lines arriving from above take the upper slots (the lane
    # nearest the table highest), lines from below the lower slots, so the spread lines never cross each other.
    ends = {}
    for ei, e in enumerate(edges):
        pts = paths[ei]
        ends.setdefault((e["st"], e["sc"], pts[0][0]), []).append((ei, 0, 1, 2))
        ends.setdefault((e["dt"], e["dc"], pts[-1][0]), []).append((ei, -1, -2, -3))
    for group in ends.values():
        if len(group) < 2:
            continue
        def slot_key(item):
            ei, i_end, i_lane, i_next = item
            pts = paths[ei]
            y, x_edge, x_lane, y_next = pts[i_end][1], pts[i_end][0], pts[i_lane][0], pts[i_next][1]
            dist = abs(x_lane - x_edge)
            return (0, dist) if y_next < y else (1, -dist)
        group.sort(key=slot_key)
        n = len(group)
        step = min(6.0, (ROW_H - 4) / (n - 1))
        for k, (ei, i_end, i_lane, _) in enumerate(group):
            off = (k - (n - 1) / 2) * step
            paths[ei][i_end][1] += off
            paths[ei][i_lane][1] += off

    # edges (drawn before tables so ends tuck under table borders)
    for ei, e in enumerate(edges):
        pts = paths[ei]
        d = "M" + " L".join(f"{px:.1f},{py:.1f}" for px, py in pts)
        a(f'<path d="{d}" fill="none" stroke="{LINE}" stroke-width="1.4" stroke-linejoin="round"/>')
        # end markers: direction = which way the line leaves the table
        s_dir = 1 if pts[1][0] > pts[0][0] else -1
        d_dir = 1 if pts[-2][0] > pts[-1][0] else -1
        a(marker(pts[0][0], pts[0][1], s_dir, "many" if e["kind"] == ">" else "one"))
        a(marker(pts[-1][0], pts[-1][1], d_dir, "one"))

    # tables
    for t in placed:
        x0, y0 = pos[t]
        w, h = size[t]
        color = GROUP_COLOR[TABLE_GROUP[t]]
        a(f'<g><rect x="{x0}" y="{y0}" width="{w:.0f}" height="{h}" rx="6" fill="#ffffff" '
          f'stroke="{color}" stroke-width="1.5"/>')
        a(f'<path d="M{x0},{y0 + HEAD_H} V{y0 + 6} a6,6 0 0 1 6,-6 H{x0 + w - 6:.1f} a6,6 0 0 1 6,6 '
          f'V{y0 + HEAD_H} Z" fill="{color}"/>')
        a(f'<text class="h" x="{x0 + 12}" y="{y0 + 20}">{t}</text>')
        for i, c in enumerate(tables[t]):
            ry = y0 + HEAD_H + ROW_H * i
            if i % 2 == 1:
                a(f'<rect x="{x0 + 1}" y="{ry}" width="{w - 2:.0f}" height="{ROW_H}" fill="#f5f7fa"/>')
            cls = "t pk" if c["pk"] else "t"
            a(f'<text class="{cls}" x="{x0 + 12}" y="{ry + 15.5}">{html.escape(c["name"])}</text>')
            ty = html.escape(c["type"])
            bd = badges(c)
            bx = x0 + w - 10
            a(f'<text class="b" x="{bx}" y="{ry + 15}" text-anchor="end">{bd}</text>')
            tx = bx - (len(bd) * 6.2 + (10 if bd else 0))
            if c["fk"] == "user":
                a(f'<text class="ty" x="{tx}" y="{ry + 15.5}" text-anchor="end">{ty} '
                  f'<tspan class="u">→user</tspan></text>')
            else:
                a(f'<text class="ty" x="{tx}" y="{ry + 15.5}" text-anchor="end">{ty}</text>')
        a("</g>")
    a("</svg>")
    open(OUT, "w", encoding="utf-8").write("\n".join(out))
    print(f"wrote {OUT} ({width:.0f}x{height:.0f}), {len(edges)} lines drawn")


def marker(x, y, direction, kind):
    """Crow's-foot marker at table edge (x, y); direction = +1 if the line leaves to the right."""
    s = direction
    p = []
    st = f'stroke="{LINE}" stroke-width="1.4" fill="none"'
    if kind == "many":
        p.append(f'<path d="M{x + 12 * s},{y} L{x},{y - 6} M{x + 12 * s},{y} L{x},{y + 6}" {st}/>')
    elif kind == "one":
        p.append(f'<line x1="{x + 10 * s}" y1="{y - 6}" x2="{x + 10 * s}" y2="{y + 6}" {st}/>')
    elif kind == "mand":
        for k in (7, 12):
            p.append(f'<line x1="{x + k * s}" y1="{y - 6}" x2="{x + k * s}" y2="{y + 6}" {st}/>')
    elif kind == "opt":
        p.append(f'<line x1="{x + 7 * s}" y1="{y - 6}" x2="{x + 7 * s}" y2="{y + 6}" {st}/>')
        p.append(f'<circle cx="{x + 16 * s}" cy="{y}" r="4" stroke="{LINE}" stroke-width="1.4" fill="#fff"/>')
    return "".join(p)


if __name__ == "__main__":
    main()
