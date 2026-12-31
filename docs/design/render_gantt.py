"""Render the project timeline (Activities 1-5 of the course brief) to docs/design/gantt.svg.

Run: python docs/design/render_gantt.py   (build_design_doc.py also runs it). Edit SCHEDULE below.
Days are counted from 1 December 2026 (Jan 1, 2027 = 32). Status as of the final submission (Jan 1, 2027):
done, active (in progress) or planned.
"""
import datetime as dt
import os

HERE = os.path.dirname(os.path.abspath(__file__))
BASE = dt.date(2026, 11, 30)                       # day n = BASE + n days, so 1 = Dec 1
FIRST, LAST = 13, 46                               # Dec 13 .. Jan 15
JAN = 31                                           # day 31 + n = January n

# (label, owner, first day, last day, status); a row with owner None is an activity header
SCHEDULE = [
    ("Activity 1: Conceptual & logical design", None, 13, 25, "done"),
    ("A1 Requirements & ERD", "A", 13, 14, "done"),
    ("A2 3NF schema & data dictionary", "A", 15, 15, "done"),
    ("B0 Interface contract", "B", 16, 16, "done"),
    ("A3 DDL & concurrency design", "A", 16, 21, "done"),
    ("A7 Design document", "A", 24, 25, "done"),
    ("Activity 2: Physical implementation", None, 17, 31, "done"),
    ("A4 Sample data (entities, money)", "A", 19, 21, "done"),
    ("B1/B2 Procedures & triggers", "B", 18, 21, "done"),
    ("B3 Roles, grants, encryption", "B", 21, 21, "done"),
    ("B4 Views & analytics", "B", 22, 22, "done"),
    ("A5 Red-flag detection", "A", 23, 24, "done"),
    ("C1-C4 Web app, VietQR, webhook", "C", 17, 24, "done"),
    ("C5 Admin/auditor pages, integration", "C", 25, 30, "done"),
    ("S2 Review tracking, web query fixes", "A", 31, 31, "done"),
    ("Activity 3: Verification & validation", None, 17, 31, "done"),
    ("SQL tests (constraints to web admin)", "all", 17, 31, "done"),
    ("Two-session concurrency demos", "A", 21, 24, "done"),
    ("C5 End-to-end web tests", "C", 26, 30, "done"),
    ("Activity 4: Performance testing", None, 24, 31, "done"),
    ("A6 1M rows, EXPLAIN before/after", "A", 26, 30, "done"),
    ("S2 Web queries on 1M rows", "A", 31, 31, "done"),
    ("Activity 5: Final presentation", None, 18, JAN + 15, "active"),
    ("Peer review in, feedback applied", "all", 18, 24, "done"),
    ("Report & slides", "all", 31, JAN + 1, "done"),
    ("Demo rehearsal", "all", JAN + 2, JAN + 10, "planned"),
    ("Presentation & live demo", "all", JAN + 11, JAN + 15, "planned"),
]
MILESTONES = [(13, "Topic"), (18, "Peer review"), (25, "Design doc"), (JAN + 1, "Final submission"),
              (JAN + 11, "Presentation"), (JAN + 15, "Presentation")]

LABEL_W, DAY_W, ROW_H, TOP, PAD = 250, 22, 19, 62, 10
COLOR = {"done": "#2e7d5b", "active": "#c47a1d", "planned": "#9aa5b1"}
OWNER_COLOR = {"A": "#2f5d8a", "B": "#6b4f9e", "C": "#a8571a", "all": "#52606d"}


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def main():
    days = LAST - FIRST + 1
    width = LABEL_W + days * DAY_W + PAD
    height = TOP + len(SCHEDULE) * ROW_H + 40
    x_of = lambda d: LABEL_W + (d - FIRST) * DAY_W
    o = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" '
         f'font-family="Segoe UI, Arial, sans-serif" font-size="11">',
         f'<rect width="100%" height="100%" fill="#fff"/>']
    # day grid and header
    for i in range(days):
        d = BASE + dt.timedelta(days=FIRST + i)
        x = LABEL_W + i * DAY_W
        weekend = d.weekday() >= 5
        if weekend:
            o.append(f'<rect x="{x}" y="{TOP - 4}" width="{DAY_W}" height="{len(SCHEDULE) * ROW_H + 8}" fill="#f4f6f8"/>')
        o.append(f'<line x1="{x}" y1="{TOP - 4}" x2="{x}" y2="{TOP + len(SCHEDULE) * ROW_H + 4}" stroke="#e1e6eb"/>')
        o.append(f'<text x="{x + DAY_W / 2}" y="{TOP - 10}" text-anchor="middle" fill="#52606d">{d.day}</text>')
        o.append(f'<text x="{x + DAY_W / 2}" y="{TOP - 23}" text-anchor="middle" fill="#9aa5b1" font-size="9">'
                 f'{"MTWTFSS"[d.weekday()]}</text>')
    o.append(f'<text x="{LABEL_W}" y="16" font-weight="600" fill="#1f3a5f">December 2026</text>')
    o.append(f'<text x="{x_of(JAN + 1)}" y="16" font-weight="600" fill="#1f3a5f">January 2027</text>')
    # milestones
    for day, label in MILESTONES:
        x = x_of(day) + DAY_W / 2
        o.append(f'<line x1="{x}" y1="{TOP - 4}" x2="{x}" y2="{TOP + len(SCHEDULE) * ROW_H + 4}" '
                 f'stroke="#c0392b" stroke-dasharray="3,3" opacity="0.55"/>')
    # rows
    for r, (label, owner, d0, d1, status) in enumerate(SCHEDULE):
        y = TOP + r * ROW_H
        header = owner is None
        if header:
            o.append(f'<rect x="0" y="{y}" width="{width}" height="{ROW_H}" fill="#eef2f6" opacity="0.7"/>')
        weight = ' font-weight="600"' if header else ""
        o.append(f'<text x="{6 if header else 18}" y="{y + 13.5}" fill="#1f2933"{weight}>{esc(label)}</text>')
        if not header:
            o.append(f'<text x="{LABEL_W - 8}" y="{y + 13.5}" text-anchor="end" font-size="9.5" font-weight="600" '
                     f'fill="{OWNER_COLOR[owner]}">{owner}</text>')
        x0, x1 = x_of(d0) + 2, x_of(d1) + DAY_W - 2
        h = 7 if header else 11
        yy = y + (ROW_H - h) / 2
        fill = COLOR[status]
        dash = ' stroke="#6b7785" stroke-dasharray="3,2" fill-opacity="0.35"' if status == "planned" else ""
        o.append(f'<rect x="{x0}" y="{yy}" width="{x1 - x0}" height="{h}" rx="2" fill="{fill}"{dash}/>')
    # milestone diamonds at the bottom, names on one line below them
    yb = TOP + len(SCHEDULE) * ROW_H + 14
    for day, label in MILESTONES:
        x = x_of(day) + DAY_W / 2
        o.append(f'<path d="M{x} {yb - 6} L{x + 6} {yb} L{x} {yb + 6} L{x - 6} {yb} Z" fill="#c0392b"/>')
    names = " · ".join(f"{(BASE + dt.timedelta(days=day)).strftime('%b')} {(BASE + dt.timedelta(days=day)).day} "
                       f"{label.lower()}" for day, label in MILESTONES)
    o.append(f'<text x="6" y="{yb + 4}" font-size="10" font-weight="600" fill="#c0392b">Milestones</text>')
    o.append(f'<text x="6" y="{yb + 24}" font-size="10" fill="#c0392b">{esc(names)}</text>')
    # legend
    lx = 6
    for name, key in (("done", "done"), ("in progress", "active"), ("planned", "planned")):
        dash = ' stroke="#6b7785" stroke-dasharray="3,2" fill-opacity="0.35"' if key == "planned" else ""
        o.append(f'<rect x="{lx}" y="30" width="16" height="9" rx="2" fill="{COLOR[key]}"{dash}/>')
        o.append(f'<text x="{lx + 21}" y="38.5" fill="#52606d">{name}</text>')
        lx += 85
    o.append(f'<text x="6" y="16" font-weight="600" fill="#1f3a5f">Owner: A Hai · B Phat · C Minh</text>')
    o.append("</svg>")
    height_fix = yb + 32
    svg = "\n".join(o).replace(f'height="{height}" viewBox="0 0 {width} {height}"',
                               f'height="{height_fix}" viewBox="0 0 {width} {height_fix}"', 1)
    out = os.path.join(HERE, "gantt.svg")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(svg + "\n")
    return out


if __name__ == "__main__":
    print("wrote", main())
