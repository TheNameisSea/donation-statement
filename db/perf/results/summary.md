Median of 5 runs in ms (one cold run discarded). MySQL 8.0.46; 1,015,496 bank transactions, 706,041 intents, 570,214 audit rows. Rows read = sum of Handler_read_* for one run.

| Query | before | 1 A3 idx | 2 covering | 3 views | 4 rewrites | 5 partitions | Speed-up | Rows read before → after |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| **Q1** Public statement, newest 20 rows of the biggest campaign | 377 | 263 | 329 | 1.3 | 1.6 | 1.4 | 277× | 400,324 → 109 |
| **Q2** Running balance of the biggest campaign, latest 20 (window over all its rows) | 272 | 364 | 283 | 232 | 204 | 246 | 1.1× | 345,551 → 345,551 |
| **Q3** Monthly in/out totals for 2025, live from the ledger (GROUP BY ... WITH ROLLUP) | 364 | 517 | 581 | 554 | 513 | 438 | 0.8× | 1,015,499 → 1,015,498 |
| **Q4** Monthly totals for 2025 from the summary table (sp_report_totals) | 20.2 | 27.6 | 39.8 | 32.6 | 36.4 | 20.8 | 1.0× | 52,743 → 19,450 |
| **Q5** Campaign list with balances (v_campaign_balance, the home page) | 1,051 | 1,104 | 506 | 655 | 676 | 588 | 1.8× | 1,169,051 → 1,170,538 |
| **Q6** Retention per owner, top 10 (v_owner_retention) | 1,250 | 1,273 | 889 | 713 | 761 | 658 | 1.9× | 1,169,823 → 1,169,823 |
| **Q7** Flex checker by ref code (v_flex_lookup) | 0.41 | 0.44 | 0.51 | 0.46 | 0.54 | 0.44 | 0.9× | 5 → 5 |
| **Q8** Flex checker by name, as the web app searches (substring, OR ref code) | 2,033 | 2,817 | 3,630 | 2,819 | 2,829 | 2,674 | 0.8× | 3,353,141 → 3,353,141 |
| **Q9** Donation trace from the biggest campaign (recursive CTE, sp_trace_donation) | 28.8 | 39.1 | 57.0 | 40.3 | 37.5 | 39.9 | 0.7× | 41,321 → 41,321 |
| **Q10** Rankings for 2025 (RANK / DENSE_RANK / ROW_NUMBER, sp_rankings) | 5,746 | 8,660 | 8,707 | 6,132 | 2,976 | 2,973 | 1.9× | 5,508,013 → 3,844,292 |
| **Q11** Red-flag detection over all campaigns (sp_detect_flags) | 7,604 | 10,911 | 9,521 | 9,111 | 5,232 | 3,862 | 2.0× | 7,223,746 → 6,151,787 |
| **Q12** Audit log of one year (partition pruning) | 65.5 | 82.3 | 114 | 115 | 110 | 47.0 | 1.4× | 303,252 → 100,931 |
| **Q13** Change history of one row (audit log) | 137 | 0.36 | 0.36 | 0.38 | 0.35 | 0.25 | 549× | 570,710 → 6 |
| **Q14** Flex checker by name prefix or exact ref code (sp_flex_lookup, A6) | – | – | – | – | 1.9 | 1.5 | 1.2× | 335 → 335 |
| **Q15** Home page campaign list as the web app builds it (donations summed from v_public_statement) | 6,058 | 8,069 | 4,693 | 4,273 | 4,005 | 3,034 | 2.0× | 7,992,769 → 7,765,300 |
| **Q16** Home page campaign list from v_campaign_balance.donations (A6) | – | – | – | 652 | 593 | 455 | 1.4× | 1,170,550 → 1,170,550 |

Write cost: 10,000 inserts into bank_transaction (500-row batches, rolled back), median of 3.

| Indexes | Indexes on bank_transaction | Time | Rows/s |
|---|---:|---:|---:|
| before | 6 | 0.43 s | 23,011 |
| final | 7 | 0.32 s | 30,954 |
