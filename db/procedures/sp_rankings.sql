-- db/procedures/sp_rankings.sql : campaign & non-anonymous donor rankings using RANK(), DENSE_RANK(), ROW_NUMBER() (task B4, BR-40).
-- Called by: web_public (and higher roles via r_public).

DROP PROCEDURE IF EXISTS sp_rankings;
DELIMITER //
CREATE PROCEDURE sp_rankings(
    IN p_year INT
)
BEGIN
    -- Result set 1: campaigns ranked by total received (RANK)
    SELECT RANK() OVER (ORDER BY received DESC) AS rank_raised,
           cb.campaign_id,
           cb.title,
           cb.owner_name,
           cb.status,
           cb.received,
           cb.disbursed,
           cb.held
    FROM (
        SELECT c.campaign_id,
               c.title,
               p.display_name AS owner_name,
               c.status,
               COALESCE(SUM(CASE WHEN bt.direction = 'IN'  THEN bt.amount ELSE 0 END), 0) AS received,
               COALESCE(SUM(CASE WHEN bt.direction = 'OUT' THEN bt.amount ELSE 0 END), 0) AS disbursed,
               COALESCE(SUM(CASE WHEN bt.direction = 'IN'  THEN bt.amount ELSE -bt.amount END), 0) AS held
        FROM campaign c
        JOIN party p ON p.party_id = c.owner_party_id
        JOIN monitored_bank_account mba ON mba.campaign_id = c.campaign_id
        LEFT JOIN bank_transaction bt
          ON bt.account_id = mba.account_id
         AND (p_year IS NULL OR YEAR(bt.occurred_at) = p_year)
        GROUP BY c.campaign_id, c.title, p.display_name, c.status
    ) cb
    ORDER BY rank_raised ASC, cb.campaign_id ASC;

    -- Result set 2: campaigns ranked by explained-outflow ratio (DENSE_RANK)
    SELECT DENSE_RANK() OVER (ORDER BY explained_ratio_pct DESC) AS rank_explained,
           er.campaign_id,
           er.title,
           er.outflow_count,
           er.explained_count,
           er.explained_ratio_pct
    FROM (
        SELECT c.campaign_id,
               c.title,
               COUNT(os.txn_id) AS outflow_count,
               COALESCE(SUM(CASE WHEN os.is_fully_explained THEN 1 ELSE 0 END), 0) AS explained_count,
               CASE
                   WHEN COUNT(os.txn_id) = 0 THEN 100.00
                   ELSE ROUND(SUM(CASE WHEN os.is_fully_explained THEN 1 ELSE 0 END) * 100.0 / COUNT(os.txn_id), 2)
               END AS explained_ratio_pct
        FROM campaign c
        LEFT JOIN v_outflow_status os
          ON os.campaign_id = c.campaign_id
         AND (p_year IS NULL OR YEAR(os.occurred_at) = p_year)
        GROUP BY c.campaign_id, c.title
    ) er
    ORDER BY rank_explained ASC, er.campaign_id ASC;

    -- Result set 3: top 20 non-anonymous donors (ROW_NUMBER, BR-40 strictly respected)
    SELECT ROW_NUMBER() OVER (ORDER BY total_donated DESC, donor_user_id ASC) AS donor_rank,
           donor_user_id,
           donor_name,
           donation_count,
           total_donated
    FROM (
        SELECT pi.donor_user_id,
               dp.display_name AS donor_name,
               COUNT(*) AS donation_count,
               SUM(bt.amount) AS total_donated
        FROM bank_transaction bt
        JOIN payment_intent pi ON pi.intent_id = bt.intent_id
        JOIN user_account ua ON ua.user_id = pi.donor_user_id
        JOIN party dp ON dp.party_id = ua.person_party_id
        WHERE bt.txn_type = 'DONATION'
          AND pi.is_anonymous = FALSE
          AND (p_year IS NULL OR YEAR(bt.occurred_at) = p_year)
        GROUP BY pi.donor_user_id, dp.display_name
    ) d
    ORDER BY donor_rank ASC
    LIMIT 20;
END //
DELIMITER ;
