"""Build the design document (task A7) from the repository.

    python docs/design/build_design_doc.py          -> docs/design/design-document.md
    python docs/design/build_design_doc.py --pdf    -> also docs/design/design-document.pdf (needs `pip install markdown`
                                                       and Microsoft Edge or Google Chrome for headless printing)

The prose lives in design-document.src.md. Requirements, business rules, the entity catalog, the key/index tables,
the decision list, the task table and the DDL are copied from their source files at build time, so the document
always matches the repository.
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
    idx = read("db", "schema", "02_indexes.sql")
    parts = {
        "VERSION": version(),
        "SCOPE": section(req, r"^1\. Scope", shift=1),
        "FR": section(req, r"^2\. Functional requirements", shift=1),
        "NFR": section(req, r"^3\. Non-functional", shift=1),
        "BR": section(req, r"^4\. Business rules", shift=1),
        "ASSUMPTIONS": section(req, r"^5\. Assumptions", shift=1),
        "ENTITY_CATALOG": section(erd, r"^2\. Entity catalog", shift=1),
        "KEYS": keys_table(ddl, idx),
        "DECISIONS": decisions_table(read("DECISION.md")),
        "TASKS": tasks_table(read("docs", "guide", "README.md")),
        "DDL": "### A.1 `db/schema/01_tables.sql`\n\n```sql\n" + ddl.strip() + "\n```\n\n"
               "### A.2 `db/schema/02_indexes.sql`\n\n```sql\n" + idx.strip() + "\n```",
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


if __name__ == "__main__":
    out, md_text = build_markdown()
    print("wrote", out)
    if "--pdf" in sys.argv:
        print("wrote", build_pdf(md_text))
