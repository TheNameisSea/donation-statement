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

CREATE OR REPLACE VIEW v_flex_lookup AS
SELECT bt.txn_id,
       pi.ref_code,
       CASE WHEN pi.is_anonymous THEN 'Anonymous' ELSE dp.display_name END AS donor_display,
       pi.is_anonymous,
       c.campaign_id,
       c.title                                                             AS campaign_title,
       bt.amount,
       bt.occurred_at
FROM bank_transaction bt
JOIN payment_intent pi ON pi.intent_id = bt.intent_id
JOIN campaign c ON c.campaign_id = pi.campaign_id
JOIN user_account ua ON ua.user_id = pi.donor_user_id
JOIN party dp ON dp.party_id = ua.person_party_id
WHERE bt.txn_type = 'DONATION';

CREATE OR REPLACE VIEW v_budget_vs_actual AS
SELECT pr.project_id,
       pr.campaign_id,
       pr.name,
       pr.description,
       pr.status,
       pr.original_budget,
       COALESCE(lr.new_budget, pr.original_budget)                                        AS current_budget,
       COALESCE(sp.spent, 0)                                                              AS spent,
       COALESCE(lr.new_budget, pr.original_budget) - COALESCE(sp.spent, 0)                AS remaining_budget,
       ROUND(COALESCE(sp.spent, 0) * 100.0 / COALESCE(lr.new_budget, pr.original_budget), 2) AS pct_used,
       COALESCE(rc.revision_count, 0)                                                     AS revision_count
FROM project pr
LEFT JOIN (
    SELECT project_id, new_budget
    FROM (
        SELECT project_id,
               new_budget,
               ROW_NUMBER() OVER (PARTITION BY project_id ORDER BY revised_at DESC, revision_id DESC) AS rn
        FROM budget_revision
    ) ranked
    WHERE rn = 1
) lr ON lr.project_id = pr.project_id
LEFT JOIN (
    SELECT project_id, COUNT(*) AS revision_count
    FROM budget_revision
    GROUP BY project_id
) rc ON rc.project_id = pr.project_id
LEFT JOIN (
    SELECT project_id, SUM(amount) AS spent
    FROM outflow_allocation
    WHERE purpose = 'PROJECT_SPEND'
    GROUP BY project_id
) sp ON sp.project_id = pr.project_id;

CREATE OR REPLACE VIEW v_campaign_history AS
SELECT h.campaign_id,
       'PERIOD_EXTENSION'                                                     AS event_type,
       h.history_id                                                           AS source_id,
       h.changed_at                                                           AS event_time,
       CONCAT('Collect end: ', h.old_collect_end, ' -> ', h.new_collect_end,
              '; Disburse: ', h.old_disburse_deadline, ' -> ', h.new_disburse_deadline) AS summary,
       CONCAT(h.old_collect_end, ' / ', h.old_disburse_deadline)              AS old_value,
       CONCAT(h.new_collect_end, ' / ', h.new_disburse_deadline)              AS new_value,
       h.reason,
       p.display_name                                                         AS changed_by_name
FROM campaign_period_history h
JOIN user_account ua ON ua.user_id = h.changed_by_user_id
JOIN party p ON p.party_id = ua.person_party_id
UNION ALL
SELECT pr.campaign_id,
       'BUDGET_REVISION'                                                      AS event_type,
       br.revision_id                                                         AS source_id,
       br.revised_at                                                          AS event_time,
       CONCAT('Project "', pr.name, '": ', br.old_budget, ' -> ', br.new_budget, ' VND') AS summary,
       CAST(br.old_budget AS CHAR)                                            AS old_value,
       CAST(br.new_budget AS CHAR)                                            AS new_value,
       br.reason,
       p.display_name                                                         AS changed_by_name
FROM budget_revision br
JOIN project pr ON pr.project_id = br.project_id
JOIN user_account ua ON ua.user_id = br.revised_by_user_id
JOIN party p ON p.party_id = ua.person_party_id;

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

CREATE OR REPLACE VIEW v_flags_open_public AS
SELECT f.flag_id,
       f.campaign_id,
       c.title        AS campaign_title,
       f.party_id,
       p.display_name AS party_name,
       f.flag_type,
       f.severity,
       f.created_at
FROM flag f
LEFT JOIN campaign c ON c.campaign_id = f.campaign_id
LEFT JOIN party p ON p.party_id = f.party_id
WHERE f.status = 'OPEN';

CREATE OR REPLACE VIEW v_flags_open AS
SELECT f.flag_id,
       f.campaign_id,
       c.title        AS campaign_title,
       f.party_id,
       p.display_name AS party_name,
       f.flag_type,
       f.severity,
       f.details,
       f.status,
       f.created_at
FROM flag f
LEFT JOIN campaign c ON c.campaign_id = f.campaign_id
LEFT JOIN party p ON p.party_id = f.party_id
WHERE f.status = 'OPEN';

CREATE OR REPLACE VIEW v_organization_list AS
SELECT o.party_id                     AS org_party_id,
       o.legal_name,
       o.registration_no,
       o.address,
       o.contact_email,
       (o.verified_at IS NOT NULL)    AS is_verified,
       o.verified_at,
       COALESCE(mc.member_count, 0)   AS member_count
FROM organization o
LEFT JOIN (
    SELECT org_party_id, COUNT(*) AS member_count
    FROM org_member
    GROUP BY org_party_id
) mc ON mc.org_party_id = o.party_id;

CREATE OR REPLACE VIEW v_audit_log AS
SELECT a.log_id,
       a.table_name,
       a.row_pk,
       a.action,
       a.old_data,
       a.new_data,
       a.db_user,
       a.app_user_id,
       p.display_name AS actor_name,
       a.changed_at
FROM audit_log a
LEFT JOIN user_account ua ON ua.user_id = a.app_user_id
LEFT JOIN party p ON p.party_id = ua.person_party_id;
