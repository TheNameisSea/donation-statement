-- db/procedures/sp_activate_campaign.sql : transition DRAFT -> ACTIVE once bank account is verified (BR-11, BR-12).
-- Concurrency: C-09 (locks monitored_bank_account then campaign FOR UPDATE per L3).
-- Called by: web_user, web_admin.

DROP PROCEDURE IF EXISTS sp_activate_campaign;
DELIMITER //
CREATE PROCEDURE sp_activate_campaign(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_campaign_id   BIGINT UNSIGNED
)
BEGIN
    DECLARE v_account_id  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_verified_at DATETIME DEFAULT NULL;
    DECLARE v_status      VARCHAR(16) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission check
    IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id)
       AND NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to activate this campaign';
    END IF;

    -- 2. Lock in order: monitored_bank_account -> campaign (L3, C-09)
    START TRANSACTION;
        SELECT account_id, verified_at
          INTO v_account_id, v_verified_at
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
        IF v_status <> 'DRAFT' THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only draft campaigns can be activated';
        END IF;
        IF v_account_id IS NULL OR v_verified_at IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bank account must be verified by an admin before activating the campaign';
        END IF;

        UPDATE campaign
        SET status       = 'ACTIVE',
            activated_at = NOW()
        WHERE campaign_id = p_campaign_id;
    COMMIT;
END //
DELIMITER ;
