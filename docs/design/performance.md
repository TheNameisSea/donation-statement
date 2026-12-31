# Performance tuning (task A6)

The platform's busiest pages read one campaign's statement, list every campaign with its balance, and run hourly
red-flag checks over all money. This document measures 16 representative queries (plus Q17–Q18 for the web statement page, §7) on **1,015,496 bank transactions**
before and after tuning, explains each change with its execution plan, and records what was tried and rejected.

Everything here can be reproduced (§8). Raw plans and timings are in [`db/perf/results/`](../../db/perf/results/).

## 1. Summary

| Query (on 1M transactions) | Before | After | Speed-up* | Rows read before → after | Main change |
|---|---:|---:|---:|---|---|
| Q1 Public statement, newest 20 rows of the biggest campaign | 353 ms | 1.4 ms | **360×** | 400,324 → 109 | covering index + LATERAL view |
| Q13 Change history of one row (audit log) | 145 ms | 0.37 ms | **560×** | 570,710 → 6 | index `(table_name, row_pk)` |
| Q14/Q8 Flex checker by name | 1,982 ms | 1.9 ms | **1,500×** | 3,353,141 → 335 | `sp_flex_lookup` + name index |
| Q16/Q15 Home page campaign list | 4,373 ms | 632 ms | **10×** | 7,992,769 → 1,170,550 | `donations` column in `v_campaign_balance` |
| Q5 Campaign list with balances | 1,053 ms | 620 ms | 2.4× | 1,170,538 (index only) | covering index |
| Q6 Retention per owner | 1,276 ms | 689 ms | 2.7× | 1,169,823 (index only) | covering index |
| Q10 Rankings for a year | 5,852 ms | 3,111 ms | 2.7× | 5,508,013 → 3,844,292 | date range + aggregate before join |
| Q11 Red-flag detection | 7,729 ms | 5,424 ms | 2.0× | 7,223,746 → 6,160,210 | covering index + detector rewrite |
| Q2 Running balance (window function) | 244 ms | 190 ms | 1.8× | 345,551 (index only) | covering index |
| Q12 Audit log of one year | 71.8 ms | 65.2 ms | 1.6× | 303,252 → 100,931 | one partition per year |
| Q4 Monthly report from the summary table | 20.7 ms | 21.4 ms | 1.4× | 52,743 → 19,450 | summary table partitioned by year |
| Write cost: 10,000 inserts | 20,407 rows/s | 19,824 rows/s | −3 % | | the covering index |

\* **Adjusted for machine drift** (Q14/Q8 and Q16/Q15 compare the new query with the old one). The laptop ran about 1.44× slower during the "after" run than during the "before"
run, even though they were measured back to back. Three control queries whose plans and tables A6 did not change
(Q7, Q8, Q9) all show this factor (1.47, 1.41, 1.43). Q8's plan is identical in both runs and every operator in it,
including a plain table scan, is 1.4× slower. The adjusted speed-up is the raw speed-up × 1.44; the raw times are in
the Before / After columns and in [`paired.md`](../../db/perf/results/paired.md). Rows read do not drift, so that
column is the exact evidence. Write cost was measured A/B/A/B within a few minutes (§6), so it needs no adjustment.

## 2. Test setup

| | |
|---|---|
| Server | MySQL 8.0.46 on Windows 11 (laptop), `innodb_buffer_pool_size = 1G` (the 620 MB database fits in memory, as it would on a production server), `local_infile = ON` for loading |
| Data | normal build (demo data) + [`db/perf/bulk_data.py`](../../db/perf/bulk_data.py): 1,015,221 bank transactions over 2024–2026, 705,796 payment intents, 150,475 allocations, 76,946 evidence items, 20,000 donors, 50 organizations, 500 campaigns, 312,000 audit rows over three years |
| Realism | campaign sizes follow a Zipf-like law (the biggest campaign has 172,774 transactions); donations peak after three disasters; 76 % donations with an intent, 24 % anonymous; outflows never exceed the balance; 90 % of outflows fully explained; transfers between campaigns, mostly of the same owner |
| Reproducible | fixed random seed (2026); same rows on every fresh build |
| Loading | tab-separated files + `LOAD DATA LOCAL INFILE` (≈ 90 s for everything, ~100× faster than calling procedures). The insert triggers still run on every row. Not part of `db/build.sql`. |
| Measurement | [`db/perf/run_bench.py`](../../db/perf/run_bench.py): one cold run discarded, then the **median of 5**; rows read = the session's `Handler_read_*` counters for one run; `EXPLAIN FORMAT=TREE` and `EXPLAIN ANALYZE` saved for every SELECT; the event scheduler is off while measuring |

Parameters are picked from the data the same way every time: the campaign with the most transactions (172,774), a
real ref code, a real donor name, the year 2025.

## 3. Method

The starting point ("before") is the schema as built in A3/B4 with **only primary, unique and foreign-key indexes**,
the original views and procedures, `audit_log` without a 2024 partition and the report table not partitioned.
[`db/perf/run_all.sh`](../../db/perf/run_all.sh) then applies one change at a time and benchmarks after each step;
[`summary.md`](../../db/perf/results/summary.md) has every step. Each rewrite was checked to return exactly the same
result as the original:

- views: a checksum over every column of every row (1,015,496 and 85,414 rows) before and after;
- `sp_rankings`: all 2,096 output rows identical for 2025 and for all years;
- `sp_detect_flags`: the same 496 flags with the same details on the 1M-row data;
- `sp_flex_lookup`: the same rows as a plain query, and never an anonymous donation (`tests/perf/test_flex_lookup.py`).

## 4. The changes, one by one

### 4.1 Step 1: the A3 indexes, and why one of them was not enough

The four indexes designed in A3 fixed the lookups they were made for. Q13 (one row's audit history) went from a
scan of 570,710 audit rows to an index lookup:

```
before: -> Table scan on audit_log  (actual time=0.04..170 rows=570702)
after:  -> Index lookup on audit_log using idx_audit_log_table_row (table_name='campaign', row_pk='1')  (rows=1)
```

But `idx_bank_transaction_account_occurred (account_id, occurred_at)` made the balance queries (Q2, Q5, Q6)
**slower**. MySQL now read one account's rows through that index and then fetched each row from the table in
random order to get `direction` and `amount`, instead of reading them in primary-key order.

### 4.2 Step 2: one covering index instead

```sql
CREATE INDEX idx_bank_transaction_account_occurred
    ON bank_transaction (account_id, occurred_at, txn_id, direction, txn_type, amount);
```

Every column the statement, the running balance and the balance views need is in the index, so they never touch
the table rows ("covering index"). Reading one campaign's sum in `v_campaign_balance` dropped from 2.0 ms to 1.0 ms (×511
campaigns). Two details matter:

- **`txn_id` is listed right after `occurred_at`.** It is the primary key and InnoDB adds it to every secondary
  index anyway, but only at the end. Without it there, the index order is `(occurred_at, direction, txn_type,
  amount, txn_id)`, which no longer matches `ORDER BY occurred_at, txn_id`, and Q1 went back to sorting all
  172,774 rows (measured during tuning: 302 → 534 ms).
- It **replaces** the A3 index rather than adding a second one, so it costs one index on every insert (§6).

### 4.3 Step 3: views that don't add up the whole database

After step 2, Q1 already read its 20 rows straight from the index, but still spent 257 ms because the view
`v_public_statement` joined two derived tables that sum **all** allocations and **all** evidence in the database
(81,144 and 76,963 groups) before the 20 rows were picked:

```
-> Index lookup on bt using idx_bank_transaction_account_occurred (account_id='369') (reverse)   -- 20 rows
...
-> Materialize  (actual time=257..257 rows=81144)        -- every allocation of every campaign
```

The rewrite sums them per row with a `LATERAL` derived table, so they are computed only for the rows actually read:

```sql
JOIN LATERAL (
    SELECT IF(bt.txn_type = 'OUTFLOW',
              (SELECT COALESCE(SUM(oa.amount), 0) FROM outflow_allocation oa WHERE oa.txn_id = bt.txn_id), 0) AS allocated_amount,
           IF(bt.txn_type = 'OUTFLOW',
              (SELECT COUNT(*) FROM evidence e WHERE e.txn_id = bt.txn_id), 0)                             AS evidence_count
) al ON TRUE
```

```
-> Index lookup on bt using idx_bank_transaction_account_occurred (account_id='369') (reverse)  (actual rows=20)
-> Materialize (invalidate on row from bt)  (actual time=0.0036 rows=1 loops=20)                 -- 20 lookups
```

Q1 dropped from 329 ms to 1.3 ms in this step. `v_outflow_status` got the same rewrite.

`v_campaign_balance` also gained a `donations` column (donations plus anonymous income) from the per-account sum it
already does over the covering index. The web home page used to get that number by scanning the whole statement
view (Q15, 4.4 s); reading the column instead (Q16) takes 0.6 s and returns the same totals.

### 4.4 Step 4: queries the optimizer can use indexes for

- **Date ranges instead of `YEAR(col) = y`** in `sp_rankings` and `sp_report_totals`. A function around the column
  hides it from every index and from partition pruning; `col >= MAKEDATE(y, 1) AND col < MAKEDATE(y + 1, 1)` is the
  same condition and uses both.
- **Aggregate before joining** (`sp_rankings`). The campaign ranking joined 334,315 transactions to their campaigns
  and grouped them by title, owner name and status, wide text columns that made the temporary table the slowest part
  (1.3 s of 1.7 s). Summing per `account_id` first and joining the 514 results afterwards gives the same ranking.
  The donor ranking was changed the same way (sum per donor id, then join the names).
- **The detector's owner-retention rule** (`sp_detect_flags`) joined every transaction to its counterparty's
  campaign to find transfers between an owner's own campaigns. Only transfers have a `counterparty_account_id`
  (guaranteed by `chk_bank_transaction_transfer`), so they are now read separately through the existing foreign-key
  index on that column, and the totals come from the covering index. The transfer-mismatch rule states
  `counterparty_account_id IS NOT NULL` explicitly for the same reason.
- **`sp_flex_lookup(term)`** for the flex checker: an exact ref code (unique index) or the start of a donor's name
  (new `idx_party_display_name`), combined with `UNION`. The web's current search,
  `ref_code = ? OR LOCATE(?, donor_display) > 0`, can use no index: the name is a computed `CASE` expression and the
  `OR` disables even the ref-code index, so it reads 3.35 million rows (2.0 s). The procedure reads 335 (1.9 ms).
  Anonymous intents are excluded before the name is compared, so a search can't reveal that a named person donated
  anonymously.

Q10 went from 6.1 s to 3.0 s and Q11 from 9.1 s to 5.2 s in this step.

### 4.5 Step 5: one partition per year

`audit_log` was already partitioned `RANGE (YEAR(changed_at))`, but its first partition held both 2024 and 2025.
With a `p2024` partition, a one-year audit query reads one year:

```
EXPLAIN ... WHERE changed_at >= '2025-01-01' AND changed_at < '2026-01-01'
   partitions: p2025            -- rows read 303,252 → 100,931
```

`report_daily_campaign` (the summary table refreshed by the event scheduler) is now partitioned the same way. It has
no foreign keys and its primary key `(campaign_id, day)` contains the partition column, so D-012 allows it. With the
date range of step 4, a yearly report reads one partition (52,743 → 19,450 rows).

Partitioning is not applied to the core tables: InnoDB doesn't allow foreign keys on partitioned tables (D-012),
and the queries that matter already reach their rows through indexes. A new partition must be added before each
year starts (`ALTER TABLE ... REORGANIZE PARTITION pmax INTO (PARTITION p2028 ..., PARTITION pmax ...)`); until then,
rows land in `pmax` and nothing breaks.

## 5. Tried and rejected

| Attempt | Result | Why |
|---|---|---|
| Scalar subqueries in the select list of `v_public_statement` | Q1 337 ms → **1,380 ms** | MySQL can't merge a view with subqueries in its select list, so it materialized all 172,774 rows of the campaign before sorting. `LATERAL` keeps the view mergeable. |
| `LATERAL` without `IF(txn_type = 'OUTFLOW', ...)` | full scans of the view **50 % slower** (3.7 s → 5.8 s) | The lateral lookup ran for every one of the 1M rows. With the `IF`, the 92 % of rows that are not outflows skip it (3.1 s, faster than the original). |
| Second index `(txn_type, occurred_at, amount, intent_id)` | donor ranking 2.0 s → **4.4 s** | The optimizer used it to find 2025's donations, then fetched each matching row from the table. Dropped; the aggregate-before-join rewrite did better without it. |
| The narrow A3 index `(account_id, occurred_at)` | Q2, Q5, Q6 slower than with no index | Random row lookups (§4.1); replaced by the covering index. |
| Live monthly totals from the ledger (Q3) | no change possible | It must read a whole year of transactions (334,041 rows). That is why the event-refreshed summary table exists: the same report from `report_daily_campaign` (Q4) takes about 20 ms instead of 360 ms. |

## 6. The cost on writes

Every secondary index must be updated on each insert. [`db/perf/write_cost_ab.sh`](../../db/perf/write_cost_ab.sh)
inserted 10,000 bank transactions (500-row batches, then rolled back) three times without and three times with the
covering index, alternating, so the machine's drift can't bias one side:

| Round | Without the index | With the index |
|---|---:|---:|
| 1 | 20,502 rows/s | 19,836 rows/s |
| 2 | 19,623 rows/s | 19,330 rows/s |
| 3 | 21,096 rows/s | 20,307 rows/s |
| **Mean** | **20,407 rows/s** | **19,824 rows/s (−3 %)** |

The index made writes slower in every round, by about 3 %. A busy webhook receives a few transactions per second, so
this is negligible next to 2–560× faster reads. The other new index (`party.display_name`) is only written when an
account is created.

## 7. The web application's queries (applied in task S2)

A6 found three web queries that were slow on the 1M-row data, although invisible with the demo data. Task S2 changed
the web app to use the tuned objects. Measured in one run (`--label s2-web`, [`s2-web.json`](../../db/perf/results/s2-web.json)),
old query and new query back to back, so no drift adjustment is needed:

| Page | Before S2 | After S2 | Rows read before → after | Change in `web/data/` |
|---|---:|---:|---|---|
| Statement page, newest 20 rows of the biggest campaign (Q17 → Q18) | 1,380 ms | 1.3 ms | 2,806,390 → 117 | visibility check from the new view `v_campaign_visibility` instead of joining `v_campaign_balance`, which adds up every campaign's money on each page load |
| Home page campaign list (Q15 → Q16) | 4,713 ms | 465 ms | 7,763,810 → 1,169,060 | read `v_campaign_balance.donations` instead of a second pass over `v_public_statement` |
| Flex checker by name (Q8 → Q14) | 2,494 ms | 2.2 ms | 3,353,131 → 335 | call `sp_flex_lookup(term)` instead of `LOCATE` on `v_flex_lookup` |

- **Statement page:** the public MySQL user may only read views, so the check needs a view. `v_campaign_visibility`
  reads one `campaign` row and one `monitored_bank_account` row by key; `tests/sql/test_web_management.sql` checks
  it returns the same status and verification as `v_campaign_balance` for every campaign.
- **Flex checker: a visible change.** The search now matches the **start** of a donor's name (accent-insensitive:
  `nguyen van` finds *Nguyễn Văn An*), or an exact ref code; a word in the middle of a name (`Văn An`) no longer
  matches. The term needs at least 2 characters (the page shows *Nhập ít nhất 2 ký tự.*), and at most 50 matches are
  returned, newest first. A substring search cannot use a B-tree index; it would need a full-text index, which is
  not worth it for a lookup whose purpose is to confirm one named donation.
- **Paging:** keep `LIMIT 20` with the `(occurred_at, txn_id)` order; that is what the covering index serves directly.

## 8. Reproduce

On a throwaway MySQL 8 server, from the repository root in Git Bash, after a fresh `db/build.sql`:

```bash
MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/run_all.sh        # every step, ~20 min
MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/paired.sh         # headline, ~10 min
MYSQL="mysql -h127.0.0.1 -P3307 -uroot" PY=python ARGS="--port 3307" bash db/perf/write_cost_ab.sh  # write cost, ~3 min
```

| File | What |
|---|---|
| `db/perf/bulk_data.py` | generates and loads the 1M-row data set |
| `db/perf/run_bench.py` | the 18 queries; saves plans and timings |
| `db/perf/indexes_baseline.sql`, `db/perf/original/` | the "before" state |
| `db/perf/results/summary.md` | every step; `paired.md` the headline; `<label>/Q*.txt` every plan |
| `tests/sql/test_performance.sql`, `tests/perf/test_flex_lookup.py` | the tuned objects still mean the same thing |

The final indexes are in [`db/schema/02_indexes.sql`](../../db/schema/02_indexes.sql) and the partitions in
`db/schema/01_tables.sql` (`audit_log`) and `db/events/ev_refresh_reports.sql` (`report_daily_campaign`), so a normal
build already has the tuned state.
