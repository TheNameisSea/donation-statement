-- db/procedures/sp_campaign_running_balance.sql : chronological running balance via SUM() OVER window function (task B4).
-- Called by: web_public (and higher roles via r_public).

DROP PROCEDURE IF EXISTS sp_campaign_running_balance;
DELIMITER //
CREATE PROCEDURE sp_campaign_running_balance(
    IN p_campaign_id BIGINT UNSIGNED
)
BEGIN
    IF p_campaign_id IS NULL OR NOT EXISTS (SELECT 1 FROM campaign WHERE campaign_id = p_campaign_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign not found';
    END IF;

    SELECT bt.txn_id,
           bt.occurred_at,
           bt.direction,
           bt.txn_type,
           bt.amount,
           SUM(IF(bt.direction = 'IN', bt.amount, -bt.amount))
               OVER (ORDER BY bt.occurred_at ASC, bt.txn_id ASC
                     ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW) AS running_balance
    FROM bank_transaction bt
    JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
    WHERE mba.campaign_id = p_campaign_id
    ORDER BY bt.occurred_at ASC, bt.txn_id ASC;
END //
DELIMITER ;
