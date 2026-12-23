-- db/procedures/sp_cancel_campaign.sql : cancel a DRAFT or ACTIVE campaign with 0 held balance (BR-12, D-035).
-- Concurrency: C-06, C-09 (money lock on monitored_bank_account -> campaign -> locking balance read).
-- Called by: web_user, web_admin.

DROP PROCEDURE IF EXISTS sp_cancel_campaign;
DELIMITER //
CREATE PROCEDURE sp_cancel_campaign(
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
    IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id)
       AND NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to cancel this campaign';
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
        IF v_status IN ('CLOSED', 'CANCELLED') THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign is already closed or cancelled';
        END IF;

        IF v_account_id IS NOT NULL THEN
            SELECT COALESCE(SUM(CASE WHEN direction = 'IN' THEN amount ELSE -amount END), 0)
              INTO v_held
            FROM bank_transaction
            WHERE account_id = v_account_id
            FOR UPDATE;

            IF v_held <> 0 THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign can only be cancelled when the held balance is 0';
            END IF;
        END IF;

        UPDATE campaign
        SET status    = 'CANCELLED',
            closed_at = NOW()
        WHERE campaign_id = p_campaign_id;
    COMMIT;
END //
DELIMITER ;
