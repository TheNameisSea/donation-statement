-- db/views/v_public_statement.sql : public append-only ledger statement (task B4, FR-P02, BR-30, BR-40).
-- Never exposes counterparty_account_enc or anonymous donor names.
-- Publicly readable (r_public). Re-runnable.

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
       COALESCE(al.allocated_amount, 0)                                     AS allocated_amount,
       COALESCE(ev.evidence_count, 0)                                       AS evidence_count,
       CASE
           WHEN bt.txn_type = 'OUTFLOW' THEN
               (COALESCE(al.allocated_amount, 0) = bt.amount AND COALESCE(ev.evidence_count, 0) >= 1)
           ELSE NULL
       END                                                                  AS is_fully_explained
FROM bank_transaction bt
JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
LEFT JOIN monitored_bank_account cp_mba ON cp_mba.account_id = bt.counterparty_account_id
LEFT JOIN payment_intent pi ON pi.intent_id = bt.intent_id
LEFT JOIN user_account ua ON ua.user_id = pi.donor_user_id
LEFT JOIN party dp ON dp.party_id = ua.person_party_id
LEFT JOIN (
    SELECT txn_id, SUM(amount) AS allocated_amount
    FROM outflow_allocation
    GROUP BY txn_id
) al ON al.txn_id = bt.txn_id
LEFT JOIN (
    SELECT txn_id, COUNT(*) AS evidence_count
    FROM evidence
    GROUP BY txn_id
) ev ON ev.txn_id = bt.txn_id;
