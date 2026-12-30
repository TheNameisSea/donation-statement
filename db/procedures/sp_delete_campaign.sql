-- db/procedures/sp_delete_campaign.sql : delete a DRAFT campaign with no financial history (BR-15).
-- Concurrency: C-09 (locks monitored_bank_account then campaign FOR UPDATE).
-- Called by: web_user, web_admin.

DROP PROCEDURE IF EXISTS sp_delete_campaign;
DELIMITER //
CREATE PROCEDURE sp_delete_campaign(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_campaign_id   BIGINT UNSIGNED
)
BEGIN
    DECLARE v_account_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status     VARCHAR(16) DEFAULT NULL;
    DECLARE v_cnt        INT DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission check
    IF NOT fn_can_manage_campaign(p_actor_user_id, p_campaign_id)
       AND NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
    END IF;

    -- 2. Lock in order: monitored_bank_account -> campaign (L3, C-09)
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
        IF v_status <> 'DRAFT' THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only draft campaigns can be deleted; close or cancel active campaigns instead';
        END IF;

        IF v_account_id IS NOT NULL THEN
            SELECT COUNT(*) INTO v_cnt
            FROM bank_transaction
            WHERE account_id = v_account_id
            FOR UPDATE;
            IF v_cnt > 0 THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot delete a campaign that has bank transactions';
            END IF;
        END IF;

        SELECT COUNT(*) INTO v_cnt
        FROM payment_intent
        WHERE campaign_id = p_campaign_id
        FOR UPDATE;
        IF v_cnt > 0 THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot delete a campaign that has payment intents';
        END IF;
        IF EXISTS (SELECT 1 FROM campaign_period_history WHERE campaign_id = p_campaign_id)
           OR EXISTS (SELECT 1 FROM flag WHERE campaign_id = p_campaign_id)
           OR EXISTS (
                SELECT 1
                FROM budget_revision br
                JOIN project pr ON pr.project_id = br.project_id
                WHERE pr.campaign_id = p_campaign_id
           ) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Cannot delete a campaign that has budget revisions or period history';
        END IF;

        DELETE FROM project WHERE campaign_id = p_campaign_id;
        DELETE FROM monitored_bank_account WHERE campaign_id = p_campaign_id;
        DELETE FROM campaign WHERE campaign_id = p_campaign_id;
    COMMIT;
END //
DELIMITER ;
