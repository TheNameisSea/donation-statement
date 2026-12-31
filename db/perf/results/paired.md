Original vs. final state measured back to back (db/perf/paired.sh). Median of 5 runs in ms; MySQL 8.0.46; 1,015,496 bank transactions.

| Query | Before | After | Speed-up | Rows read before → after |
|---|---:|---:|---:|---|
| **Q1** Public statement, newest 20 rows of the biggest campaign | 353 | 1.4 | 258× | 400,324 → 109 |
| **Q2** Running balance of the biggest campaign, latest 20 (window over all its rows) | 244 | 190 | 1.3× | 345,551 → 345,551 |
| **Q3** Monthly in/out totals for 2025, live from the ledger (GROUP BY ... WITH ROLLUP) | 357 | 538 | 0.7× | 1,015,499 → 1,015,498 |
| **Q4** Monthly totals for 2025 from the summary table (sp_report_totals) | 20.7 | 21.4 | 1.0× | 52,743 → 19,450 |
| **Q5** Campaign list with balances (v_campaign_balance, the home page) | 1,053 | 620 | 1.7× | 1,170,538 → 1,170,538 |
| **Q6** Retention per owner, top 10 (v_owner_retention) | 1,276 | 689 | 1.9× | 1,169,823 → 1,169,823 |
| **Q7** Flex checker by ref code (v_flex_lookup) | 0.32 | 0.47 | 0.7× | 5 → 5 |
| **Q8** Flex checker by name, as the web app searches (substring, OR ref code) | 1,982 | 2,801 | 0.7× | 3,353,141 → 3,353,141 |
| **Q9** Donation trace from the biggest campaign (recursive CTE, sp_trace_donation) | 27.6 | 39.5 | 0.7× | 41,321 → 41,321 |
| **Q10** Rankings for 2025 (RANK / DENSE_RANK / ROW_NUMBER, sp_rankings) | 5,852 | 3,111 | 1.9× | 5,508,013 → 3,844,292 |
| **Q11** Red-flag detection over all campaigns (sp_detect_flags) | 7,729 | 5,424 | 1.4× | 7,223,746 → 6,160,210 |
| **Q12** Audit log of one year (partition pruning) | 71.8 | 65.2 | 1.1× | 303,252 → 100,931 |
| **Q13** Change history of one row (audit log) | 145 | 0.37 | 392× | 570,710 → 6 |
| **Q15** Home page campaign list as the web app builds it (donations summed from v_public_statement) | 4,373 | 4,263 | 1.0× | 7,992,769 → 7,765,300 |
| **Q14** Flex checker by name prefix or exact ref code (sp_flex_lookup, A6) | – | 1.9 | new | 335 |
| **Q16** Home page campaign list from v_campaign_balance.donations (A6) | – | 632 | new | 1,170,550 |

| Write cost (10,000 inserts, rolled back) | Indexes on bank_transaction | Time | Rows/s |
|---|---:|---:|---:|
| before | 6 | 0.32 s | 31,692 |
| after | 7 | 0.44 s | 22,611 |
