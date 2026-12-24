-- db/procedures/sp_close_campaign.sql : close an ACTIVE campaign only when held balance = 0 (BR-14, D-038).
-- Concurrency: C-06, C-09 (money lock on monitored_bank_account -> campaign -> locking balance read).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_close_campaign;
DELIMITER //
CREATE PROCEDURE sp_close_campaign(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_campaign_id   BIGINT UNSIGNED
)
BEGIN
    DECLARE v_account_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status     VARCHAR(16) DEFAULT NULL;
    DECLARE v_held       DECIMAL(15,0) DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission check
    IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
    END IF;

    -- 2. Lock in order: monitored_bank_account -> campaign (L1, L3, C-06, C-09)
    START TRANSACTION;
        SELECT account_id INTO v_account_id
        FROM monitored_bank_account
        WHERE campaign_id = p_campaign_id
        FOR UPDATE;

        SELECT status INTO v_status
        FROM campaign
        WHERE campaign_id = p_campaign_id
        FOR UPDATE;

        IF v_status IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign not found';
        END IF;
        IF v_status <> 'ACTIVE' THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only active campaigns can be closed';
        END IF;

        -- Locking read of held balance (L2)
        SELECT COALESCE(SUM(CASE WHEN direction = 'IN' THEN amount ELSE -amount END), 0)
          INTO v_held
        FROM bank_transaction
        WHERE account_id = v_account_id
        FOR UPDATE;

        IF v_held <> 0 THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign can only be closed when the held balance is 0';
        END IF;

        UPDATE campaign
        SET status    = 'CLOSED',
            closed_at = NOW()
        WHERE campaign_id = p_campaign_id;
    COMMIT;
END //
DELIMITER ;
