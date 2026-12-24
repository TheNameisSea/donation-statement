-- db/procedures/sp_delete_allocation.sql : delete an outflow allocation line (BR-35).
-- Concurrency: C-04 (money lock on monitored_bank_account).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_delete_allocation;
DELIMITER //
CREATE PROCEDURE sp_delete_allocation(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_allocation_id BIGINT UNSIGNED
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
    FROM outflow_allocation oa
    JOIN bank_transaction bt ON bt.txn_id = oa.txn_id
    WHERE oa.allocation_id = p_allocation_id
    LIMIT 1;

    IF v_account_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Allocation not found';
    END IF;

    START TRANSACTION;
        SELECT account_id, campaign_id
          INTO v_account_id, v_campaign_id
        FROM monitored_bank_account
        WHERE account_id = v_account_id
        FOR UPDATE;

        IF NOT fn_can_manage_campaign(p_actor_user_id, v_campaign_id) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
        END IF;

        SELECT allocation_id INTO v_exists
        FROM outflow_allocation
        WHERE allocation_id = p_allocation_id
        FOR UPDATE;

        IF v_exists IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Allocation not found';
        END IF;

        DELETE FROM outflow_allocation WHERE allocation_id = p_allocation_id;
    COMMIT;
END //
DELIMITER ;
