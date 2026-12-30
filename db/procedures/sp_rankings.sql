-- db/procedures/sp_rankings.sql : campaign & non-anonymous donor rankings using RANK(), DENSE_RANK(), ROW_NUMBER() (task B4, BR-40).
-- A6: the year filter is a date range, not YEAR(occurred_at) = p_year, so the indexes on occurred_at can be used.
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
        -- A6: aggregate the transactions per account first (the covering index gives them in account order),
        -- then join the 500 campaign rows; grouping 300k joined rows by wide title/name columns was the slow part.
        SELECT c.campaign_id,
               c.title,
               p.display_name AS owner_name,
               c.status,
               COALESCE(t.received, 0)  AS received,
               COALESCE(t.disbursed, 0) AS disbursed,
               COALESCE(t.held, 0)      AS held
        FROM campaign c
        JOIN party p ON p.party_id = c.owner_party_id
        JOIN monitored_bank_account mba ON mba.campaign_id = c.campaign_id
        LEFT JOIN (
            SELECT bt.account_id,
                   SUM(CASE WHEN bt.direction = 'IN'  THEN bt.amount ELSE 0 END)          AS received,
                   SUM(CASE WHEN bt.direction = 'OUT' THEN bt.amount ELSE 0 END)          AS disbursed,
                   SUM(CASE WHEN bt.direction = 'IN'  THEN bt.amount ELSE -bt.amount END) AS held
            FROM bank_transaction bt
            WHERE (p_year IS NULL OR (bt.occurred_at >= MAKEDATE(p_year, 1) AND bt.occurred_at < MAKEDATE(p_year + 1, 1)))
            GROUP BY bt.account_id
        ) t ON t.account_id = mba.account_id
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
         AND (p_year IS NULL OR (os.occurred_at >= MAKEDATE(p_year, 1) AND os.occurred_at < MAKEDATE(p_year + 1, 1)))
        GROUP BY c.campaign_id, c.title
    ) er
    ORDER BY rank_explained ASC, er.campaign_id ASC;

    -- Result set 3: top 20 non-anonymous donors (ROW_NUMBER, BR-40 strictly respected)
    -- A6: totals per donor id first, names joined afterwards (grouping by the name column was the slow part).
    SELECT ROW_NUMBER() OVER (ORDER BY d.total_donated DESC, d.donor_user_id ASC) AS donor_rank,
           d.donor_user_id,
           dp.display_name AS donor_name,
           d.donation_count,
           d.total_donated
    FROM (
        SELECT pi.donor_user_id,
               COUNT(*) AS donation_count,
               SUM(bt.amount) AS total_donated
        FROM bank_transaction bt
        JOIN payment_intent pi ON pi.intent_id = bt.intent_id
        WHERE bt.txn_type = 'DONATION'
          AND pi.is_anonymous = FALSE
          AND (p_year IS NULL OR (bt.occurred_at >= MAKEDATE(p_year, 1) AND bt.occurred_at < MAKEDATE(p_year + 1, 1)))
        GROUP BY pi.donor_user_id
    ) d
    JOIN user_account ua ON ua.user_id = d.donor_user_id
    JOIN party dp ON dp.party_id = ua.person_party_id
    ORDER BY donor_rank ASC
    LIMIT 20;
END //
DELIMITER ;
