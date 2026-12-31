"""Collect db/perf/results/*.json into db/perf/results/summary.md, or with --paired into paired.md (task A6)."""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
R = os.path.join(HERE, "results")
STEPS = ["before", "step1-a3-indexes", "step2-covering", "step3-views", "step4-queries", "step5-partitions"]
SHORT = {"before": "before", "step1-a3-indexes": "1 A3 idx", "step2-covering": "2 covering",
         "step3-views": "3 views", "step4-queries": "4 rewrites", "step5-partitions": "5 partitions"}


def fmt(ms):
    return f"{ms:,.0f}" if ms >= 100 else (f"{ms:.1f}" if ms >= 1 else f"{ms:.2f}")


def main():
    runs = {}
    for s in STEPS:
        path = os.path.join(R, f"{s}.json")
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                runs[s] = json.load(f)
    steps = [s for s in STEPS if s in runs]
    meta = runs[steps[0]]["meta"]
    order = [r["id"] for r in runs[steps[-1]]["results"]]
    titles = {r["id"]: r["title"] for s in steps for r in runs[s]["results"]}
    get = lambda s, q: next((r for r in runs[s]["results"] if r["id"] == q), None)
    lines = [f"Median of {meta['runs']} runs in ms (one cold run discarded). MySQL {meta['mysql']}; "
             f"{meta['sizes']['bank_transaction']:,} bank transactions, {meta['sizes']['payment_intent']:,} intents, "
             f"{meta['sizes']['audit_log']:,} audit rows. Rows read = sum of Handler_read_* for one run.", "",
             "| Query | " + " | ".join(SHORT[s] for s in steps) + " | Speed-up | Rows read before → after |",
             "|---|" + "---:|" * len(steps) + "---:|---|"]
    for q in order:
        cells = []
        for s in steps:
            r = get(s, q)
            cells.append(fmt(r["median_ms"]) if r else "–")
        first = next((get(s, q) for s in steps if get(s, q)), None)
        last = get(steps[-1], q)
        ratio = first["median_ms"] / last["median_ms"] if first and last and last["median_ms"] else None
        speed = "" if ratio is None else (f"{ratio:,.0f}×" if ratio >= 10 else f"{ratio:.1f}×")
        reads = f"{first['handler_reads']:,} → {last['handler_reads']:,}" if first and last else ""
        lines.append(f"| **{q}** {titles[q]} | " + " | ".join(cells) + f" | {speed} | {reads} |")
    writes = []
    for label in ("before", "final"):
        path = os.path.join(R, f"write-{label}.json")
        if os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                w = json.load(f)
            writes.append(f"| {label} | {len(w['indexes'])} | {w['median_s']:.2f} s | {w['rows_per_s']:,} |")
    if writes:
        lines += ["", "Write cost: 10,000 inserts into bank_transaction (500-row batches, rolled back), median of 3.", "",
                  "| Indexes | Indexes on bank_transaction | Time | Rows/s |", "|---|---:|---:|---:|"] + writes
    out = os.path.join(R, "summary.md")
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print("wrote", out)


def paired():
    load = lambda name: json.load(open(os.path.join(R, name), encoding="utf-8"))
    b, f = load("paired-before.json"), load("paired-final.json")
    meta = f["meta"]
    fin = {r["id"]: r for r in f["results"]}
    lines = [f"Original vs. final state measured back to back (db/perf/paired.sh). Median of {meta['runs']} runs in ms; "
             f"MySQL {meta['mysql']}; {meta['sizes']['bank_transaction']:,} bank transactions.", "",
             "| Query | Before | After | Speed-up | Rows read before → after |", "|---|---:|---:|---:|---|"]
    for r in b["results"]:
        a = fin.get(r["id"])
        if not a:
            continue
        ratio = r["median_ms"] / a["median_ms"] if a["median_ms"] else 0
        speed = f"{ratio:,.0f}×" if ratio >= 10 else f"{ratio:.1f}×"
        lines.append(f"| **{r['id']}** {r['title']} | {fmt(r['median_ms'])} | {fmt(a['median_ms'])} | {speed} | "
                     f"{r['handler_reads']:,} → {a['handler_reads']:,} |")
    new = [a for q, a in fin.items() if q not in {r["id"] for r in b["results"]}]
    for a in new:
        lines.append(f"| **{a['id']}** {a['title']} | – | {fmt(a['median_ms'])} | new | {a['handler_reads']:,} |")
    wb, wf = load("write-paired-before.json"), load("write-paired-final.json")
    lines += ["", "| Write cost (10,000 inserts, rolled back) | Indexes on bank_transaction | Time | Rows/s |",
              "|---|---:|---:|---:|",
              f"| before | {len(wb['indexes'])} | {wb['median_s']:.2f} s | {wb['rows_per_s']:,} |",
              f"| after | {len(wf['indexes'])} | {wf['median_s']:.2f} s | {wf['rows_per_s']:,} |"]
    out = os.path.join(R, "paired.md")
    with open(out, "w", encoding="utf-8", newline="\n") as fh:
        fh.write("\n".join(lines) + "\n")
    print("wrote", out)


if __name__ == "__main__":
    paired() if "--paired" in sys.argv else main()
