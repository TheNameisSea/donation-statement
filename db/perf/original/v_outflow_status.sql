-- db/views/v_outflow_status.sql : allocation & evidence completeness per OUTFLOW (task B4, BR-30).
-- Publicly readable (r_public). Re-runnable.

CREATE OR REPLACE VIEW v_outflow_status AS
SELECT bt.txn_id,
       mba.campaign_id,
       bt.account_id,
       bt.bank_txn_id,
       bt.occurred_at,
       bt.content,
       bt.amount,
       COALESCE(al.allocated_amount, 0)                              AS allocated_amount,
       bt.amount - COALESCE(al.allocated_amount, 0)                  AS unallocated_amount,
       COALESCE(ev.evidence_count, 0)                                AS evidence_count,
       (COALESCE(al.allocated_amount, 0) = bt.amount
        AND COALESCE(ev.evidence_count, 0) >= 1)                     AS is_fully_explained
FROM bank_transaction bt
JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
LEFT JOIN (
    SELECT txn_id, SUM(amount) AS allocated_amount
    FROM outflow_allocation
    GROUP BY txn_id
) al ON al.txn_id = bt.txn_id
LEFT JOIN (
    SELECT txn_id, COUNT(*) AS evidence_count
    FROM evidence
    GROUP BY txn_id
) ev ON ev.txn_id = bt.txn_id
WHERE bt.txn_type = 'OUTFLOW';
