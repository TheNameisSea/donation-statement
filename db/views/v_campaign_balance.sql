-- db/views/v_campaign_balance.sql : per-campaign cash-flow totals & metadata (task B4, FR-P01, FR-P03).
-- Uses pre-aggregated subqueries to avoid fan-out and satisfy ONLY_FULL_GROUP_BY.
-- Publicly readable (r_public). Re-runnable.

CREATE OR REPLACE VIEW v_campaign_balance AS
SELECT c.campaign_id,
       c.owner_party_id,
       p.display_name                                            AS owner_name,
       p.party_type                                              AS owner_type,
       c.title,
       c.description,
       c.status,
       c.target_amount,
       c.collect_start,
       c.collect_end,
       c.disburse_deadline,
       c.created_at,
       c.activated_at,
       c.closed_at,
       mba.account_id,
       mba.bank_bin,
       mba.account_number,
       mba.holder_name,
       (mba.verified_at IS NOT NULL)                             AS is_account_verified,
       COALESCE(tx.received, 0)                                  AS received,
       COALESCE(tx.total_out, 0)                                 AS total_out,
       COALESCE(rf.refunded, 0)                                  AS refunded,
       COALESCE(tx.total_out, 0) - COALESCE(rf.refunded, 0)      AS disbursed,
       COALESCE(tx.received, 0) - COALESCE(tx.total_out, 0)      AS held,
       COALESCE(ext.extension_count, 0)                          AS extension_count,
       COALESCE(fl.open_flag_count, 0)                           AS open_flag_count
FROM campaign c
JOIN party p ON p.party_id = c.owner_party_id
JOIN monitored_bank_account mba ON mba.campaign_id = c.campaign_id
LEFT JOIN (
    SELECT account_id,
           SUM(CASE WHEN direction = 'IN'  THEN amount ELSE 0 END) AS received,
           SUM(CASE WHEN direction = 'OUT' THEN amount ELSE 0 END) AS total_out
    FROM bank_transaction
    GROUP BY account_id
) tx ON tx.account_id = mba.account_id
LEFT JOIN (
    SELECT bt.account_id,
           SUM(oa.amount) AS refunded
    FROM outflow_allocation oa
    JOIN bank_transaction bt ON bt.txn_id = oa.txn_id
    WHERE oa.purpose = 'REFUND'
    GROUP BY bt.account_id
) rf ON rf.account_id = mba.account_id
LEFT JOIN (
    SELECT campaign_id, COUNT(*) AS extension_count
    FROM campaign_period_history
    GROUP BY campaign_id
) ext ON ext.campaign_id = c.campaign_id
LEFT JOIN (
    SELECT campaign_id, COUNT(*) AS open_flag_count
    FROM flag
    WHERE status = 'OPEN' AND campaign_id IS NOT NULL
    GROUP BY campaign_id
) fl ON fl.campaign_id = c.campaign_id;
