# Donation Statement design report

Open [design-report.pdf](design-report.pdf) to read the report. Edit
[design-report.tex](design-report.tex) to change the text.

## Rebuild with pdfLaTeX

Run these commands in PowerShell from the repository root. The second pass
updates the table of contents and appendix references.

~~~powershell
Set-Location .\docs\report
pdflatex -interaction=nonstopmode -halt-on-error design-report.tex
pdflatex -interaction=nonstopmode -halt-on-error design-report.tex
~~~

The report builds from this folder alone. Keep the figures and SQL subfolders
beside the main source. Building the PDF does not connect to MySQL.

## Sources

- The text adapts [the design document](../design/design-document.md) to the
  four assignment sections. The schedule combines the team's planned dates
  with the course deadlines through 1 January 2027.
- [The ER diagram](figures/core-schema.png) uses the layout of
  [the original](../design/erd.svg) with black labels and lighter table headers.
  [The timeline](figures/activity-timeline.tex) is a separate TikZ figure.
- [Tables](sql/tables.sql) includes the 19 core definitions from
  [01_tables.sql](../../db/schema/01_tables.sql), the proposed
  [campaign request](../../db/schema/03_campaign_request.sql) and the
  [daily summary](../../db/events/ev_refresh_reports.sql).
- [Indexes](sql/indexes.sql) and [views](sql/views.sql) come from
  [02_indexes.sql](../../db/schema/02_indexes.sql) and [the view files](../../db/views/).
  The appendix includes the SQL definitions directly from these local snapshots.
  If the schema changes, update the snapshots before rebuilding.
