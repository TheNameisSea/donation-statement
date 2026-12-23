-- db/views/v_owner_retention.sql : retention aggregated per owner across all campaigns (task B4, D-013).
-- Excludes internal inter-campaign transfers from received/disbursed so owners cannot disguise held funds by moving them.
-- Publicly readable (r_public). Re-runnable.

CREATE OR REPLACE VIEW v_owner_retention AS
SELECT p.party_id                                                              AS owner_party_id,
       p.display_name                                                          AS owner_name,
       p.party_type                                                            AS owner_type,
       COUNT(c.campaign_id)                                                    AS campaign_count,
       COALESCE(SUM(tx.external_in), 0)                                        AS external_received,
       COALESCE(SUM(tx.external_out), 0) - COALESCE(SUM(rf.refunded), 0)       AS external_disbursed,
       COALESCE(SUM(tx.total_in), 0) - COALESCE(SUM(tx.total_out), 0)          AS total_held,
       CASE
           WHEN COALESCE(SUM(tx.external_in), 0) = 0 THEN 0.00
           ELSE ROUND(
               (COALESCE(SUM(tx.total_in), 0) - COALESCE(SUM(tx.total_out), 0)) * 100.0
               / SUM(tx.external_in),
               2
           )
       END                                                                     AS retention_pct
FROM party p
JOIN campaign c ON c.owner_party_id = p.party_id
JOIN monitored_bank_account mba ON mba.campaign_id = c.campaign_id
LEFT JOIN (
    SELECT account_id,
           SUM(CASE WHEN txn_type IN ('DONATION', 'ANONYMOUS_IN') THEN amount ELSE 0 END) AS external_in,
           SUM(CASE WHEN txn_type = 'OUTFLOW' THEN amount ELSE 0 END)                     AS external_out,
           SUM(CASE WHEN direction = 'IN'  THEN amount ELSE 0 END)                        AS total_in,
           SUM(CASE WHEN direction = 'OUT' THEN amount ELSE 0 END)                        AS total_out
    FROM bank_transaction
    GROUP BY account_id
) tx ON tx.account_id = mba.account_id
LEFT JOIN (
    SELECT bt.account_id, SUM(oa.amount) AS refunded
    FROM outflow_allocation oa
    JOIN bank_transaction bt ON bt.txn_id = oa.txn_id
    WHERE oa.purpose = 'REFUND'
    GROUP BY bt.account_id
) rf ON rf.account_id = mba.account_id
GROUP BY p.party_id, p.display_name, p.party_type;
