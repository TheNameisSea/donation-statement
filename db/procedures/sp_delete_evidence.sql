-- db/procedures/sp_delete_evidence.sql : delete an evidence item belonging to an outflow (BR-34, BR-35).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_delete_evidence;
DELIMITER //
CREATE PROCEDURE sp_delete_evidence(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_evidence_id   BIGINT UNSIGNED
)
BEGIN
    DECLARE v_account_id  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_exists      BIGINT UNSIGNED DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SELECT bt.account_id INTO v_account_id
    FROM evidence e
    JOIN bank_transaction bt ON bt.txn_id = e.txn_id
    WHERE e.evidence_id = p_evidence_id
    LIMIT 1;

    IF v_account_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Evidence not found';
    END IF;

    START TRANSACTION;
        SELECT campaign_id INTO v_campaign_id
        FROM monitored_bank_account
        WHERE account_id = v_account_id
        FOR UPDATE;

        IF NOT fn_can_manage_campaign(p_actor_user_id, v_campaign_id) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
        END IF;

        SELECT evidence_id INTO v_exists
        FROM evidence
        WHERE evidence_id = p_evidence_id
        FOR UPDATE;

        IF v_exists IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Evidence not found';
        END IF;

        DELETE FROM evidence WHERE evidence_id = p_evidence_id;
    COMMIT;
END //
DELIMITER ;
