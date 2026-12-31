-- tests/sql/test_performance.sql : the A6 changes keep their meaning (docs/design/performance.md).
-- Runs after a fresh db/build.sql and 00_helpers.sql. Read-only.
SET time_zone = '+07:00';

-- ─── Rewritten views give the same values as the base tables (LATERAL per-row sums, A6 step 3) ───
CALL t_assert('perf: v_public_statement allocated_amount / evidence_count equal the base tables for every outflow',
  (SELECT COUNT(*) FROM v_public_statement WHERE txn_type = 'OUTFLOW') > 0 AND
  NOT EXISTS (SELECT 1 FROM v_public_statement s WHERE s.txn_type = 'OUTFLOW' AND (
      s.allocated_amount <> (SELECT COALESCE(SUM(amount), 0) FROM outflow_allocation WHERE txn_id = s.txn_id)
   OR s.evidence_count <> (SELECT COUNT(*) FROM evidence WHERE txn_id = s.txn_id)
   OR s.is_fully_explained <> (s.allocated_amount = s.amount AND s.evidence_count >= 1))));
CALL t_assert('perf: v_public_statement shows 0 / 0 / NULL explanation for non-outflows',
  NOT EXISTS (SELECT 1 FROM v_public_statement WHERE txn_type <> 'OUTFLOW'
              AND (allocated_amount <> 0 OR evidence_count <> 0 OR is_fully_explained IS NOT NULL)));
CALL t_assert('perf: v_public_statement has one row per bank transaction',
  (SELECT COUNT(*) FROM v_public_statement) = (SELECT COUNT(*) FROM bank_transaction));
CALL t_assert('perf: v_outflow_status matches the base tables and lists exactly the outflows',
  (SELECT COUNT(*) FROM v_outflow_status) = (SELECT COUNT(*) FROM bank_transaction WHERE txn_type = 'OUTFLOW') AND
  NOT EXISTS (SELECT 1 FROM v_outflow_status o WHERE
      o.allocated_amount <> (SELECT COALESCE(SUM(amount), 0) FROM outflow_allocation WHERE txn_id = o.txn_id)
   OR o.unallocated_amount <> o.amount - o.allocated_amount
   OR o.evidence_count <> (SELECT COUNT(*) FROM evidence WHERE txn_id = o.txn_id)
   OR o.is_fully_explained <> (o.allocated_amount = o.amount AND o.evidence_count >= 1)));

CALL t_assert('perf: v_campaign_balance.donations = DONATION + ANONYMOUS_IN of each campaign (home page column)',
  NOT EXISTS (SELECT 1 FROM v_campaign_balance b WHERE b.donations <>
      (SELECT COALESCE(SUM(t.amount), 0) FROM bank_transaction t
       WHERE t.account_id = b.account_id AND t.txn_type IN ('DONATION', 'ANONYMOUS_IN'))));

-- ─── Indexes and partitions are the tuned ones (A6 steps 2, 4, 5) ───
CALL t_assert('perf: covering statement index has columns (account_id, occurred_at, txn_id, direction, txn_type, amount)',
  (SELECT GROUP_CONCAT(column_name ORDER BY seq_in_index) FROM information_schema.statistics
   WHERE table_schema = DATABASE() AND table_name = 'bank_transaction'
     AND index_name = 'idx_bank_transaction_account_occurred') = 'account_id,occurred_at,txn_id,direction,txn_type,amount');
CALL t_assert('perf: name-prefix index on party.display_name exists',
  EXISTS (SELECT 1 FROM information_schema.statistics WHERE table_schema = DATABASE() AND table_name = 'party'
          AND index_name = 'idx_party_display_name' AND column_name = 'display_name'));
CALL t_assert('perf: audit_log has one partition per year from 2024 (p2024, p2025, p2026, p2027, pmax)',
  (SELECT GROUP_CONCAT(partition_name ORDER BY partition_ordinal_position) FROM information_schema.partitions
   WHERE table_schema = DATABASE() AND table_name = 'audit_log') = 'p2024,p2025,p2026,p2027,pmax');
CALL t_assert('perf: report_daily_campaign is partitioned by year',
  (SELECT COUNT(*) FROM information_schema.partitions WHERE table_schema = DATABASE()
   AND table_name = 'report_daily_campaign' AND partition_method = 'RANGE') = 5);
CALL t_assert('perf: report_daily_campaign still holds every day with money (partitioning lost no rows)',
  (SELECT COUNT(*) FROM report_daily_campaign) =
  (SELECT COUNT(DISTINCT mba.campaign_id, DATE(bt.occurred_at)) FROM bank_transaction bt
   JOIN monitored_bank_account mba ON mba.account_id = bt.account_id));

-- ─── sp_flex_lookup: grant and input check (results are checked in tests/perf/test_flex_lookup.py) ───
CALL t_assert('grants: r_public may run sp_flex_lookup',
  EXISTS (SELECT 1 FROM mysql.procs_priv WHERE Db = DATABASE() AND User = 'r_public' AND Routine_name = 'sp_flex_lookup'));
CALL t_expect_errno('lookup: a 1-character term is refused', 1644, 'CALL sp_flex_lookup(''a'')');
