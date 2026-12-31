"""Convert the generated design document (docs/design/design-document.md) to a LaTeX body.

Only the Markdown that build_design_doc.py produces is supported: ATX headings, paragraphs, '-' and '1.' lists,
'>' quotes, pipe tables, fenced code blocks, images on their own line, and inline **bold**, *italic*, `code`,
[links](url), <url> and <br>. The output compiles with XeLaTeX (Tectonic) and pdfLaTeX-free packages only.
"""
import re

# Characters the fonts may lack, or that LaTeX treats specially outside math.
SYMBOLS = {
    "→": r"$\rightarrow$", "←": r"$\leftarrow$", "↔": r"$\leftrightarrow$", "⇒": r"$\Rightarrow$",
    "≥": r"$\geq$", "≤": r"$\leq$", "≠": r"$\neq$", "×": r"$\times$", "≈": r"$\approx$", "…": r"\ldots{}",
    "✓": r"$\checkmark$", "−": r"$-$", "·": r"\textperiodcentered{}", "§": r"\S{}", "°": r"\textdegree{}",
    "─": "-", "│": "|", "\u00a0": "~",
}
SPECIAL = {"\\": r"\textbackslash{}", "&": r"\&", "%": r"\%", "$": r"\$", "#": r"\#", "_": r"\_",
           "{": r"\{", "}": r"\}", "~": r"\textasciitilde{}", "^": r"\textasciicircum{}",
           "<": r"\textless{}", ">": r"\textgreater{}"}


def esc(text):
    out = []
    for ch in text:
        if ch in SPECIAL:
            out.append(SPECIAL[ch])
        elif ch in SYMBOLS:
            out.append(SYMBOLS[ch])
        else:
            out.append(ch)
    return "".join(out)


def code_inline(text):
    """`code` -> monospace that may break after _ . , ( / so long identifiers fit narrow table cells."""
    s = esc(text)
    s = re.sub(r"(\\_|\.|,|\(|/|=)", lambda m: m.group(1) + r"\allowbreak{}", s)
    return r"\texttt{" + s + "}"


def inline(text):
    """Inline Markdown -> LaTeX. Code spans are cut out first so nothing inside them is interpreted."""
    parts = re.split(r"(`[^`]+`)", text)
    out = []
    for part in parts:
        if part.startswith("`") and part.endswith("`") and len(part) > 1:
            out.append(code_inline(part[1:-1]))
            continue
        tokens = []

        def keep(latex):
            tokens.append(latex)
            return f"\x00{len(tokens) - 1}\x00"

        part = re.sub(r"<br\s*/?>", lambda m: keep(r"\newline{}"), part)
        part = re.sub(r"<(https?://[^>]+)>", lambda m: keep(r"\url{" + m.group(1) + "}"), part)
        part = re.sub(r"\[([^\]]+)\]\(([^)]+)\)",
                      lambda m: keep(r"\href{" + m.group(2).replace("%", r"\%").replace("#", r"\#") + "}{"
                                     + inline(m.group(1)) + "}") if m.group(2).startswith("http")
                      else keep(inline(m.group(1))), part)
        part = esc(part)
        part = re.sub(r'"([^"\n]*)"', r"``\1''", part)          # typographic quotes
        part = re.sub(r"\*\*(.+?)\*\*", r"\\textbf{\1}", part)
        part = re.sub(r"(?<![\w*])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])", r"\\emph{\1}", part)
        part = re.sub(r"\x00(\d+)\x00", lambda m: tokens[int(m.group(1))], part)
        out.append(part)
    return "".join(out)


def split_row(line):
    line = line.strip()
    if line.startswith("|"):
        line = line[1:]
    if line.endswith("|"):
        line = line[:-1]
    cells, cur, in_code = [], "", False
    for ch in line:
        if ch == "`":
            in_code = not in_code
        if ch == "|" and not in_code:
            cells.append(cur.strip())
            cur = ""
        else:
            cur += ch
    cells.append(cur.strip())
    return cells


def table(rows):
    header, align, body = split_row(rows[0]), split_row(rows[1]), [split_row(r) for r in rows[2:]]
    n = len(header)
    body = [r + [""] * (n - len(r)) for r in body]
    # column widths proportional to the typical cell length, with a floor so short columns stay readable
    def plain(c):
        return len(re.sub(r"[`*]|\[([^\]]*)\]\([^)]*\)", r"\1", c))
    weights = []
    for i in range(n):
        lengths = sorted(plain(r[i]) for r in body + [header])
        typical = lengths[int(len(lengths) * 0.8)] if lengths else 1
        weights.append(max(4, min(typical, 90)))
    total = sum(weights)
    usable = 1.0 - 0.012 * n
    widths = [max(0.07, w / total * usable) for w in weights]
    scale = usable / sum(widths)
    widths = [w * scale for w in widths]
    right = [a.strip().endswith(":") and not a.strip().startswith(":") for a in align]
    cols = "".join((r">{\raggedleft\arraybackslash}p{%.3f\linewidth}" if right[i]
                    else r">{\raggedright\arraybackslash}p{%.3f\linewidth}") % widths[i] for i in range(n))
    size = r"\footnotesize" if n <= 4 else r"\scriptsize"
    lines = [r"{" + size, r"\begin{longtable}{@{}" + cols + "@{}}", r"\toprule",
             " & ".join(r"\textbf{" + inline(c) + "}" for c in header) + r" \\", r"\midrule", r"\endhead"]
    for r in body:
        lines.append(" & ".join(inline(c) for c in r) + r" \\")
    lines += [r"\bottomrule", r"\end{longtable}", "}"]
    return "\n".join(lines)


def heading(level, title, numbered_appendix=False):
    title_tex = inline(title)
    plain = re.sub(r"\\[a-z]+\{([^}]*)\}", r"\1", title_tex)
    cmd = {2: "section", 3: "subsection", 4: "subsubsection", 5: "paragraph"}[level]
    toc = {2: "section", 3: "subsection"}.get(level)
    out = rf"\{cmd}*{{{title_tex}}}"
    if toc:
        out += rf"\addcontentsline{{toc}}{{{toc}}}{{{plain}}}"
    if level == 2:
        out = r"\clearpage" + "\n" + out
    return out


def convert(md, images=None):
    """images: {markdown src: (latex path, 'wide' | 'normal')}"""
    images = images or {}
    lines = md.splitlines()
    out, i = [], 0
    para = []

    def flush():
        if para:
            out.append(inline(" ".join(s.strip() for s in para)))
            out.append("")
            para.clear()

    while i < len(lines):
        line = lines[i]
        if line.startswith("<!--"):
            i += 1
            continue
        m = re.match(r"^(#{1,5})\s+(.*)$", line)
        if m:
            flush()
            level = len(m.group(1))
            if level > 1:          # the title comes from the LaTeX title page
                out.append(heading(level, m.group(2).strip()))
                out.append("")
            i += 1
            continue
        if line.startswith("```"):
            flush()
            lang = line[3:].strip()
            i += 1
            code = []
            while i < len(lines) and not lines[i].startswith("```"):
                code.append(lines[i])
                i += 1
            i += 1
            out.append(r"\begin{Verbatim}[fontsize=\scriptsize,breaklines,breakanywhere,frame=single,"
                       r"framerule=0.3pt,rulecolor=\color{black!25}" + ("" if lang else "") + "]")
            out.extend(code)
            out.append(r"\end{Verbatim}")
            out.append("")
            continue
        if line.startswith("|") and i + 1 < len(lines) and re.match(r"^\|?\s*:?-{2,}", lines[i + 1]):
            flush()
            rows = []
            while i < len(lines) and lines[i].startswith("|"):
                rows.append(lines[i])
                i += 1
            out.append(table(rows))
            out.append("")
            continue
        m = re.match(r"^!\[([^\]]*)\]\(([^)]+)\)\s*$", line)
        if m:
            flush()
            caption, src = m.groups()
            path, kind = images.get(src, (src, "normal"))
            if kind == "wide":
                # a heading right before the diagram goes onto the landscape page with it
                moved = []
                while out and (not out[-1] or out[-1].startswith((r"\section", r"\subsection", r"\clearpage"))):
                    moved.insert(0, out.pop())
                moved = [m for m in moved if m and m != r"\clearpage"]
                heading_tex = "\n".join(x.replace(r"\clearpage" + "\n", "") for x in moved)
                out += [r"\begin{landscape}", heading_tex, r"\begin{center}",
                        rf"\includegraphics[width=\linewidth,height=0.78\textheight,keepaspectratio]{{{path}}}",
                        r"\end{center}", rf"\captionof*{{figure}}{{\small {inline(caption)}}}",
                        r"\end{landscape}", ""]
            else:
                out += [r"\begin{figure}[h!]\centering",
                        rf"\includegraphics[width=\linewidth]{{{path}}}",
                        rf"\caption*{{\small {inline(caption)}}}", r"\end{figure}", ""]
            i += 1
            continue
        if line.startswith(">"):
            flush()
            quote = []
            while i < len(lines) and lines[i].startswith(">"):
                quote.append(lines[i].lstrip(">").strip())
                i += 1
            out += [r"\begin{quote}\small\color{black!70}", inline(" ".join(quote)), r"\end{quote}", ""]
            continue
        m = re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)$", line)
        if m:
            flush()
            env = "enumerate" if m.group(2)[0].isdigit() else "itemize"
            out.append(rf"\begin{{{env}}}[leftmargin=*,itemsep=1pt,topsep=2pt]")
            item = None
            while i < len(lines):
                mm = re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)$", lines[i])
                if mm:
                    if item is not None:
                        out.append(r"\item " + inline(" ".join(item)))
                    item = [mm.group(3)]
                elif lines[i].startswith("  ") and lines[i].strip() and item is not None:
                    item.append(lines[i].strip())
                else:
                    break
                i += 1
            if item is not None:
                out.append(r"\item " + inline(" ".join(item)))
            out += [rf"\end{{{env}}}", ""]
            continue
        if not line.strip():
            flush()
            i += 1
            continue
        if re.match(r"^-{3,}\s*$", line):
            flush()
            i += 1
            continue
        para.append(line)
        i += 1
    flush()
    return "\n".join(out)


PREAMBLE = r"""\documentclass[10pt,a4paper]{article}
\usepackage[margin=18mm,top=20mm,bottom=20mm,headheight=14pt]{geometry}
\usepackage{fontspec}
\setmainfont{texgyretermes}[Extension=.otf,UprightFont=*-regular,BoldFont=*-bold,ItalicFont=*-italic,BoldItalicFont=*-bolditalic]
\setsansfont{texgyreheros}[Extension=.otf,UprightFont=*-regular,BoldFont=*-bold,ItalicFont=*-italic,BoldItalicFont=*-bolditalic]
\setmonofont{DejaVuSansMono}[Extension=.ttf,BoldFont=*-Bold,Scale=0.86]
\usepackage{amssymb}
\usepackage{graphicx,booktabs,longtable,array,xcolor,enumitem,fancyhdr,pdflscape,caption,fvextra}
\usepackage[hidelinks]{hyperref}
\usepackage{xurl}
\setlength{\parindent}{0pt}
\setlength{\parskip}{4pt}
\setlength{\LTpre}{4pt}
\setlength{\LTpost}{6pt}
\setlength{\tabcolsep}{4pt}
\renewcommand{\arraystretch}{1.15}
\setcounter{tocdepth}{2}
\pagestyle{fancy}
\fancyhf{}
\fancyhead[L]{\small COMP3030 --- Database Systems}
\fancyhead[R]{\small\itshape Donation Statement}
\fancyfoot[C]{\small\thepage}
\renewcommand{\headrulewidth}{0.4pt}
\raggedbottom
\emergencystretch=2em
"""
