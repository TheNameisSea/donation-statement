-- db/procedures/sp_update_campaign.sql : update campaign text/target fields only; dates use sp_extend_period (BR-13).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_update_campaign;
DELIMITER //
CREATE PROCEDURE sp_update_campaign(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_campaign_id   BIGINT UNSIGNED,
    IN p_title         VARCHAR(200),
    IN p_description   TEXT,
    IN p_target_amount DECIMAL(15,0)
)
BEGIN
    DECLARE v_status VARCHAR(16) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Validate input
    IF p_title IS NULL OR CHAR_LENGTH(TRIM(p_title)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign title is required';
    END IF;
    IF p_target_amount IS NOT NULL AND p_target_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Target amount must be positive';
    END IF;

    -- 2. Lock and update atomically
    START TRANSACTION;
        SELECT status INTO v_status
        FROM campaign
        WHERE campaign_id = p_campaign_id
        FOR UPDATE;

        IF v_status IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign not found';
        END IF;
        IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
        END IF;
        IF v_status IN ('CLOSED', 'CANCELLED') THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Closed or cancelled campaigns cannot be edited';
        END IF;

        UPDATE campaign
        SET title         = TRIM(p_title),
            description   = NULLIF(TRIM(p_description), ''),
            target_amount = p_target_amount
        WHERE campaign_id = p_campaign_id;
    COMMIT;
END //
DELIMITER ;
