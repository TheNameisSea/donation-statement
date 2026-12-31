"""Build the design document (task A7) from the repository.

    python docs/design/build_design_doc.py          -> docs/design/design-document.md
    python docs/design/build_design_doc.py --pdf    -> also docs/design/design-document.pdf (needs `pip install markdown`
                                                       and Microsoft Edge or Google Chrome for headless printing)
    python docs/design/build_design_doc.py --tex    -> also docs/report/design-report.tex and, with Tectonic on PATH
                                                       or in TECTONIC, design-report.pdf (Edge/Chrome renders the Gantt)

The prose lives in design-document.src.md. Requirements, business rules, the entity catalog, the key/index tables,
the decision list, the task table, the DDL (tables, indexes, views, the reporting table) and the normalization proof
are copied from their source files at build time, and the Gantt chart is re-rendered (render_gantt.py), so the
document always matches the repository.
"""
import datetime
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))


def read(*parts):
    with open(os.path.join(ROOT, *parts), encoding="utf-8") as f:
        return f.read()


def section(text, heading_regex, shift=1, keep_heading=False):
    """Body of the markdown section whose heading matches heading_regex, headings shifted down by `shift` levels."""
    lines = text.splitlines()
    start = level = None
    for i, line in enumerate(lines):
        m = re.match(r"^(#+)\s+(.*)$", line)
        if m and start is None and re.search(heading_regex, m.group(2)):
            start, level = i, len(m.group(1))
            continue
        if m and start is not None and len(m.group(1)) <= level:
            end = i
            break
    else:
        end = len(lines)
    if start is None:
        raise SystemExit(f"section not found: {heading_regex}")
    body = lines[start if keep_heading else start + 1:end]
    out = []
    for line in body:
        m = re.match(r"^(#+)(\s+.*)$", line)
        if m:  # drop the source file's own numbering ("4.1 Identity" -> "Identity")
            line = "#" * (len(m.group(1)) + shift) + " " + re.sub(r"^\s*\d+(\.\d+)*\.?\s+", "", m.group(2).strip())
        out.append(line)
    text = "\n".join(out).strip()
    return re.sub(r"\n---\s*$", "", text).strip()


def keys_table(ddl, idx):
    """Table | PK | unique keys | foreign keys | secondary indexes, parsed from the DDL."""
    secondary = {}
    for m in re.finditer(r"CREATE INDEX (\w+) ON (\w+) \(([^)]*)\)", idx):
        secondary.setdefault(m.group(2), []).append(f"`{m.group(1)}` ({m.group(3)})")
    rows = ["| Table | Primary key | Unique keys | Foreign keys | Secondary indexes |", "|---|---|---|---|---|"]
    for m in re.finditer(r"CREATE TABLE (\w+) \((.*?)\n\)", ddl, re.S):
        t, body = m.groups()
        pk = re.search(r"PRIMARY KEY \(([^)]*)\)", body).group(1)
        uq = [f"({c})" for c in re.findall(r"CONSTRAINT \w+ UNIQUE \(([^)]*)\)", body)]
        fk = [f"{c} → {rt}" for c, rt in re.findall(r"FOREIGN KEY \(([^)]*)\) REFERENCES (\w+)", body)]
        gen = re.findall(r"^\s+(\w+)\s+[\w() ]+? AS \(", body, re.M)
        uq = [u + (" *(generated)*" if u.strip("()") in gen else "") for u in uq]
        rows.append(f"| `{t}` | ({pk}) | {'<br>'.join(uq) or '-'} | {'<br>'.join(fk) or '-'} | "
                    f"{'<br>'.join(secondary.get(t, [])) or '-'} |")
    return "\n".join(rows)


def decisions_table(text):
    rows = ["| ID | Decision | Status |", "|---|---|---|"]
    for m in re.finditer(r"^### (D-\d+)\s*[—:-]+\s*(.+?)\n- \*\*Status:\*\* ([^\n]+)", text, re.M):
        status = re.sub(r"\s*\(.*\)$", "", m.group(3).strip())
        rows.append(f"| {m.group(1)} | {m.group(2).strip()} | {status} |")
    return "\n".join(rows)


def tasks_table(text):
    body = section(text, r"^All tasks$", shift=0)
    return body.split("**Workload check")[0].strip()


def views_ddl():
    """Every view file, in the order db/build.sql loads them."""
    build = read("db", "build.sql")
    files = re.findall(r"^SOURCE (db/views/\S+\.sql);", build, re.M)
    return "\n\n".join(read(*f.split("/")).strip() for f in files), files


def report_table_ddl():
    """The event-refreshed reporting table (B4), cut out of its event file."""
    text = read("db", "events", "ev_refresh_reports.sql")
    # up to the first ";" after ENGINE: since A6 the table is partitioned by year (PARTITION BY ... ;)
    return re.search(r"CREATE TABLE IF NOT EXISTS report_daily_campaign \(.*?\) ENGINE = InnoDB.*?;", text, re.S).group(0)


def sql_block(title, sql):
    return f"### {title}\n\n```sql\n{sql.strip()}\n```"


def version():
    try:
        sha = subprocess.run(["git", "rev-parse", "--short", "HEAD"], cwd=ROOT, capture_output=True, text=True).stdout.strip()
    except OSError:
        sha = ""
    return f"{datetime.date.today():%Y-%m-%d}" + (f" (commit {sha})" if sha else "")


def build_markdown():
    src = read("docs", "design", "design-document.src.md")
    src = re.sub(r"\A---\n.*?\n---\n", "", src, flags=re.S)
    req = read("docs", "design", "requirements.md")
    erd = read("docs", "design", "erd.md")
    ddl = read("db", "schema", "01_tables.sql")
    req_ddl = read("db", "schema", "03_campaign_request.sql")
    idx = read("db", "schema", "02_indexes.sql")
    views, view_files = views_ddl()
    sys.path.insert(0, HERE)
    import render_gantt
    render_gantt.main()
    parts = {
        "VERSION": version(),
        "SCOPE": section(req, r"^1\. Scope", shift=1),
        "FR": section(req, r"^2\. Functional requirements", shift=1),
        "NFR": section(req, r"^3\. Non-functional", shift=1),
        "BR": section(req, r"^4\. Business rules", shift=1),
        "ASSUMPTIONS": section(req, r"^5\. Assumptions", shift=1),
        "ENTITY_CATALOG": section(erd, r"^2\. Entity catalog", shift=1),
        "KEYS": keys_table(ddl + "\n" + req_ddl, idx),
        "DECISIONS": decisions_table(read("DECISION.md")),
        "TASKS": tasks_table(read("docs", "guide", "README.md")),
        "DDL": "\n\n".join([
            sql_block("A.1 Tables: `db/schema/01_tables.sql`", ddl),
            sql_block("A.2 Campaign proposals (D-040): `db/schema/03_campaign_request.sql`", req_ddl),
            sql_block("A.3 Secondary indexes: `db/schema/02_indexes.sql`", idx),
            sql_block("A.4 Reporting summary table (B4): from `db/events/ev_refresh_reports.sql`", report_table_ddl()),
            sql_block(f"A.5 Views ({views.count('CREATE OR REPLACE VIEW')}): `"
                      + "`, `".join(f.split("/")[-1] for f in view_files) + "`", views),
        ]),
        "NORMALIZATION": section(read("docs", "design", "normalization.md"), r"^Normalization", shift=1),
    }
    for k, v in parts.items():
        src = src.replace("{{" + k + "}}", v)
    left = re.findall(r"\{\{\w+\}\}", src)
    assert not left, left
    banner = "<!-- GENERATED by docs/design/build_design_doc.py from design-document.src.md. Edit the source, not this file. -->\n\n"
    out = os.path.join(HERE, "design-document.md")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(banner + src.strip() + "\n")
    return out, src


CSS = """
@page { size: A4; margin: 16mm 14mm 16mm 14mm; }
@page wide { size: A4 landscape; margin: 10mm; }
body { font-family: 'Segoe UI', Arial, sans-serif; font-size: 10pt; line-height: 1.45; color: #1f2933; }
h1 { font-size: 22pt; margin: 0 0 4pt; color: #1f3a5f; }
h2 { font-size: 15pt; color: #1f3a5f; border-bottom: 1.5px solid #1f3a5f; padding-bottom: 2pt; margin-top: 18pt;
     break-before: page; }
h3 { font-size: 12pt; color: #2f5d8a; margin-top: 14pt; }
h4 { font-size: 10.5pt; margin-top: 10pt; }
h2, h3, h4 { break-after: avoid; }
table { border-collapse: collapse; width: 100%; margin: 6pt 0 10pt; font-size: 8.6pt; break-inside: auto; }
th, td { border: 1px solid #c5ced8; padding: 3pt 5pt; vertical-align: top; text-align: left; }
th { background: #eef2f6; }
tr { break-inside: avoid; }
code { font-family: Consolas, monospace; font-size: 8.6pt; background: #f3f5f8; padding: 0 2px; border-radius: 2px; }
pre { background: #f7f9fb; border: 1px solid #dde3ea; padding: 6pt; font-size: 7.4pt; line-height: 1.3;
      white-space: pre-wrap; word-break: break-word; }
pre code { background: none; padding: 0; font-size: inherit; }
blockquote { color: #52606d; border-left: 3px solid #c5ced8; margin: 8pt 0; padding: 2pt 10pt; font-size: 9pt; }
.wide { page: wide; break-before: page; break-after: page; text-align: center; }
.wide img { width: 100%; max-height: 180mm; object-fit: contain; }
.wide p { font-size: 8.5pt; color: #52606d; }
.wide h2 { break-before: auto; text-align: left; margin-top: 0; }
.toc ul { list-style: none; padding-left: 0; margin: 4pt 0; columns: 2; column-gap: 18pt; }
.toc li { margin: 1pt 0; break-inside: avoid; }
.toc li.toc2 { font-weight: 600; margin-top: 4pt; }
.toc li.toc3 { padding-left: 12pt; font-size: 9pt; }
.toc a { color: inherit; text-decoration: none; }
.cover p { margin: 2pt 0; }
"""


def find_browser():
    for p in (r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
              r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
              r"C:\Program Files\Google\Chrome\Application\chrome.exe",
              shutil.which("msedge") or "", shutil.which("google-chrome") or "", shutil.which("chromium") or ""):
        if p and os.path.exists(p):
            return p
    raise SystemExit("Edge/Chrome not found for PDF export")


def build_pdf(md_text):
    import markdown  # pip install markdown
    html_body = markdown.markdown(md_text, extensions=["tables", "fenced_code", "sane_lists"])
    # ERD on its own landscape page
    html_body = re.sub(r'<p><img alt="([^"]*)" src="erd.png" ?/?></p>',
                       r'<div class="wide"><img src="erd.png" alt="\1"><p>\1</p></div>', html_body)
    # keep the section heading on the landscape ERD page instead of alone on a portrait page
    html_body = re.sub(r'(<h2>[^<]*</h2>)\s*<div class="wide">', r'<div class="wide">\1', html_body)
    # table of contents (sections and subsections) on the cover page, before section 1
    toc, n = [], 0
    def anchor(m):
        nonlocal n
        n += 1
        level, title = m.group(1), m.group(2)
        toc.append(f'<li class="toc{level}"><a href="#s{n}">{title}</a></li>')
        return f'<h{level} id="s{n}">{title}</h{level}>'
    first = html_body.find("<h2")
    html_body = html_body[:first] + re.sub(r"<h([23])>(.*?)</h\1>", anchor, html_body[first:])
    html_body = (html_body[:first] + '<nav class="toc"><h3>Contents</h3><ul>' + "".join(toc) + "</ul></nav>"
                 + html_body[first:])
    base = "file:///" + HERE.replace("\\", "/") + "/"
    html = (f"<!doctype html><html><head><meta charset='utf-8'><base href='{base}'>"
            f"<title>Donation Statement — Design Document</title><style>{CSS}</style></head>"
            f"<body>{html_body}</body></html>")
    tmp = tempfile.mkdtemp()
    page = os.path.join(tmp, "design-document.html")
    with open(page, "w", encoding="utf-8") as f:
        f.write(html)
    pdf = os.path.join(HERE, "design-document.pdf")
    subprocess.run([find_browser(), "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
                    f"--print-to-pdf={pdf}", "file:///" + page.replace("\\", "/")],
                   check=True, capture_output=True)
    shutil.rmtree(tmp, ignore_errors=True)
    return pdf


def svg_to_png(svg, png, width, height):
    """Screenshot an SVG with the headless browser (LaTeX cannot include SVG)."""
    subprocess.run([find_browser(), "--headless=new", "--disable-gpu", "--hide-scrollbars",
                    "--force-device-scale-factor=2", f"--window-size={width},{height}", f"--screenshot={png}",
                    "file:///" + svg.replace("\\", "/")], check=True, capture_output=True)


def build_tex(md_text):
    """docs/report/design-report.tex (+ .pdf with Tectonic): the same content typeset with LaTeX."""
    sys.path.insert(0, os.path.join(ROOT, "docs", "report"))
    import md2tex
    svg = os.path.join(HERE, "gantt.svg")
    w, h = map(int, re.search(r'width="(\d+)" height="(\d+)"', read("docs", "design", "gantt.svg")).groups())
    svg_to_png(svg, os.path.join(HERE, "gantt.png"), w, h)
    # the title page carries the title, members and repository; the body starts at the generation note
    body_md = md_text[md_text.index("> This document is generated"):]
    body = md2tex.convert(body_md, images={"erd.png": ("erd.png", "wide"), "gantt.svg": ("gantt.png", "normal")})
    tex = md2tex.PREAMBLE + r"""\graphicspath{{../design/}}
\hypersetup{pdftitle={Donation Statement - Design Document},pdfauthor={Do Chi Hai, Pham Duy Phat, Nguyen Vu Nhat Minh}}
\begin{document}
\begin{titlepage}\centering
\vspace*{35mm}
{\Huge\bfseries Donation Statement\par}\vspace{4mm}
{\Large Charity cash-flow transparency platform\par}\vspace{2mm}
{\Large Design Document\par}\vspace{14mm}
{\large COMP3030 Database Systems --- Final Group Project, Fall 2026\par}\vspace{12mm}
\begin{tabular}{lll}\toprule
\textbf{Member} & \textbf{Role} & \textbf{GitHub}\\\midrule
Do Chi Hai & Database Architect & TheNameisSea\\
Pham Duy Phat & DB Logic \& Security & phamduyphat\\
Nguyen Vu Nhat Minh & Web \& Integration & garan1610\\\bottomrule
\end{tabular}\par\vspace{12mm}
\url{https://github.com/TheNameisSea/donation-statement}\par\vspace{4mm}
{\small Version """ + md2tex.esc(version()) + r"""\par}
\vfill
{\small Generated from the repository by \texttt{docs/design/build\_design\_doc.py --tex}\par}
\end{titlepage}
{\setlength{\parskip}{1pt}\tableofcontents}
\vspace{6mm}
""" + body + "\n\\end{document}\n"
    out = os.path.join(ROOT, "docs", "report", "design-report.tex")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(tex)
    tectonic = os.environ.get("TECTONIC") or shutil.which("tectonic")
    if not tectonic:
        print("Tectonic not found (set TECTONIC=path); wrote the .tex only")
        return out
    subprocess.run([tectonic, "-X", "compile", "design-report.tex"], cwd=os.path.dirname(out), check=True)
    return out[:-4] + ".pdf"


if __name__ == "__main__":
    out, md_text = build_markdown()
    print("wrote", out)
    if "--pdf" in sys.argv:
        print("wrote", build_pdf(md_text))
    if "--tex" in sys.argv:
        print("wrote", build_tex(md_text))
