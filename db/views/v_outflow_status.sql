-- db/views/v_outflow_status.sql : allocation & evidence completeness per OUTFLOW (task B4, BR-30).
-- Publicly readable (r_public). Re-runnable.
-- A6 (docs/design/performance.md): allocations and evidence are summed per row with a LATERAL derived table
-- instead of whole-table GROUP BY derived tables, so a query for one campaign or one year no longer sums every
-- allocation and evidence row first. Same columns, same values (checksum over the 1M-row test data).

CREATE OR REPLACE VIEW v_outflow_status AS
SELECT bt.txn_id,
       mba.campaign_id,
       bt.account_id,
       bt.bank_txn_id,
       bt.occurred_at,
       bt.content,
       bt.amount,
       al.allocated_amount                                      AS allocated_amount,
       bt.amount - al.allocated_amount                          AS unallocated_amount,
       al.evidence_count                                        AS evidence_count,
       (al.allocated_amount = bt.amount AND al.evidence_count >= 1) AS is_fully_explained
FROM bank_transaction bt
JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
JOIN LATERAL (
    SELECT (SELECT COALESCE(SUM(oa.amount), 0) FROM outflow_allocation oa WHERE oa.txn_id = bt.txn_id) AS allocated_amount,
           (SELECT COUNT(*) FROM evidence e WHERE e.txn_id = bt.txn_id)                             AS evidence_count
) al ON TRUE
WHERE bt.txn_type = 'OUTFLOW';
