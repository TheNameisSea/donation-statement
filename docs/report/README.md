# Reports (LaTeX)

| File | What | Source |
|---|---|---|
| [design-report.pdf](design-report.pdf) | Design document: requirements, ERD, 3NF, DDL, physical design, performance, plan | **generated**: `design-report.tex` is written by `docs/design/build_design_doc.py --tex` from [`design-document.src.md`](../design/design-document.src.md) and the repository files it copies (requirements, ERD, DDL, decisions, tasks, normalization). Edit the source, not the `.tex`. |
| [final-report.pdf](final-report.pdf) | Final report summary | hand-written [`final-report.tex`](final-report.tex) |

## Build

Both compile with [Tectonic](https://tectonic-typesetting.github.io/) (a single executable that downloads the LaTeX
packages it needs on first use) or any XeLaTeX installation, for example on Overleaf (set the compiler to XeLaTeX).
From the repository root:

```bash
# design document: regenerate the Markdown and the .tex, then compile (Edge or Chrome renders the Gantt chart)
TECTONIC=/path/to/tectonic python docs/design/build_design_doc.py --tex
# final report
cd docs/report && tectonic -X compile final-report.tex
```

The design document reads its figures from `docs/design/` (`erd.png`, `gantt.png`). `md2tex.py` converts the
generated Markdown to LaTeX; it supports only the Markdown the build script produces.
