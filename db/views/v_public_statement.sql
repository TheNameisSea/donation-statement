-- db/views/v_public_statement.sql : public append-only ledger statement (task B4, FR-P02, BR-30, BR-40).
-- Never exposes counterparty_account_enc or anonymous donor names.
-- Publicly readable (r_public). Re-runnable.
-- A6 (docs/design/performance.md): allocations and evidence are summed per row with LATERAL derived tables
-- instead of LEFT JOINs to whole-table GROUP BY derived tables, which were materialized in full (every allocation
-- and evidence row of every campaign) even when a page shows 20 rows. Scalar subqueries in the select list would
-- not work: MySQL cannot merge such a view, so it would materialize every row of the campaign. Same columns, same
-- values (checked with a checksum over 1M rows).

CREATE OR REPLACE VIEW v_public_statement AS
SELECT bt.txn_id,
       mba.campaign_id,
       bt.account_id,
       bt.bank_txn_id,
       bt.occurred_at,
       bt.direction,
       bt.txn_type,
       bt.amount,
       bt.content,
       CASE
           WHEN bt.txn_type = 'DONATION' AND pi.is_anonymous = TRUE  THEN 'Anonymous'
           WHEN bt.txn_type = 'DONATION' AND pi.is_anonymous = FALSE THEN dp.display_name
           WHEN bt.txn_type = 'ANONYMOUS_IN'                         THEN 'Anonymous'
           ELSE NULL
       END                                                                  AS donor_display,
       CASE
           WHEN bt.txn_type = 'DONATION' THEN pi.ref_code
           ELSE NULL
       END                                                                  AS ref_code,
       cp_mba.campaign_id                                                   AS counterparty_campaign_id,
       bt.paired_txn_id,
       al.allocated_amount                                                  AS allocated_amount,
       al.evidence_count                                                    AS evidence_count,
       CASE
           WHEN bt.txn_type = 'OUTFLOW' THEN (al.allocated_amount = bt.amount AND al.evidence_count >= 1)
           ELSE NULL
       END                                                                  AS is_fully_explained
FROM bank_transaction bt
JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
LEFT JOIN monitored_bank_account cp_mba ON cp_mba.account_id = bt.counterparty_account_id
LEFT JOIN payment_intent pi ON pi.intent_id = bt.intent_id
LEFT JOIN user_account ua ON ua.user_id = pi.donor_user_id
LEFT JOIN party dp ON dp.party_id = ua.person_party_id
JOIN LATERAL (
    -- only an OUTFLOW can have allocations or evidence (BR-29, BR-34), so other rows skip both lookups
    SELECT IF(bt.txn_type = 'OUTFLOW',
              (SELECT COALESCE(SUM(oa.amount), 0) FROM outflow_allocation oa WHERE oa.txn_id = bt.txn_id), 0) AS allocated_amount,
           IF(bt.txn_type = 'OUTFLOW',
              (SELECT COUNT(*) FROM evidence e WHERE e.txn_id = bt.txn_id), 0)                             AS evidence_count
) al ON TRUE;
