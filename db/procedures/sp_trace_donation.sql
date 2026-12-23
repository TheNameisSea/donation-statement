-- db/procedures/sp_trace_donation.sql : recursive CTE walking inter-campaign TRANSFER_OUT flow (task B4, FR-P07, D-016).
-- Money is fungible: shows which campaigns received transfers from this campaign and which projects they funded.
-- Called by: web_public (and higher roles via r_public).

DROP PROCEDURE IF EXISTS sp_trace_donation;
DELIMITER //
CREATE PROCEDURE sp_trace_donation(
    IN p_campaign_id BIGINT UNSIGNED
)
BEGIN
    IF p_campaign_id IS NULL OR NOT EXISTS (SELECT 1 FROM campaign WHERE campaign_id = p_campaign_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign not found';
    END IF;

    -- Result set 1: reachable campaigns along TRANSFER_OUT edges (depth <= 5, cycle-safe)
    WITH RECURSIVE flow (account_id, depth, path) AS (
        SELECT mba.account_id,
               0 AS depth,
               CAST(mba.account_id AS CHAR(500)) AS path
        FROM monitored_bank_account mba
        WHERE mba.campaign_id = p_campaign_id

        UNION ALL

        SELECT bt.counterparty_account_id,
               f.depth + 1,
               CONCAT(f.path, ',', bt.counterparty_account_id)
        FROM flow f
        JOIN bank_transaction bt
          ON bt.account_id = f.account_id
         AND bt.txn_type = 'TRANSFER_OUT'
         AND bt.counterparty_account_id IS NOT NULL
        WHERE f.depth < 5
          AND FIND_IN_SET(bt.counterparty_account_id, f.path) = 0
    )
    SELECT DISTINCT
           mba.campaign_id,
           c.title AS campaign_title,
           p.display_name AS owner_name,
           c.status,
           f.depth,
           f.path
    FROM flow f
    JOIN monitored_bank_account mba ON mba.account_id = f.account_id
    JOIN campaign c ON c.campaign_id = mba.campaign_id
    JOIN party p ON p.party_id = c.owner_party_id
    ORDER BY f.depth ASC, mba.campaign_id ASC;

    -- Result set 2: project spending funded across those reachable campaigns
    WITH RECURSIVE flow (account_id, depth, path) AS (
        SELECT mba.account_id,
               0 AS depth,
               CAST(mba.account_id AS CHAR(500)) AS path
        FROM monitored_bank_account mba
        WHERE mba.campaign_id = p_campaign_id

        UNION ALL

        SELECT bt.counterparty_account_id,
               f.depth + 1,
               CONCAT(f.path, ',', bt.counterparty_account_id)
        FROM flow f
        JOIN bank_transaction bt
          ON bt.account_id = f.account_id
         AND bt.txn_type = 'TRANSFER_OUT'
         AND bt.counterparty_account_id IS NOT NULL
        WHERE f.depth < 5
          AND FIND_IN_SET(bt.counterparty_account_id, f.path) = 0
    ),
    reachable AS (
        SELECT DISTINCT account_id, MIN(depth) AS min_depth
        FROM flow
        GROUP BY account_id
    )
    SELECT mba.campaign_id,
           c.title AS campaign_title,
           r.min_depth AS hop_depth,
           pr.project_id,
           pr.name AS project_name,
           COALESCE(SUM(oa.amount), 0) AS total_project_spend
    FROM reachable r
    JOIN monitored_bank_account mba ON mba.account_id = r.account_id
    JOIN campaign c ON c.campaign_id = mba.campaign_id
    JOIN project pr ON pr.campaign_id = c.campaign_id
    LEFT JOIN outflow_allocation oa
      ON oa.project_id = pr.project_id
     AND oa.purpose = 'PROJECT_SPEND'
    GROUP BY mba.campaign_id, c.title, r.min_depth, pr.project_id, pr.name
    ORDER BY r.min_depth ASC, mba.campaign_id ASC, total_project_spend DESC;
END //
DELIMITER ;
