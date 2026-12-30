-- db/procedures/sp_verify_bank_account.sql : admin verifies a campaign's dedicated bank account (BR-11, D-033, FR-X03).
-- Called by: web_admin.

DROP PROCEDURE IF EXISTS sp_verify_bank_account;
DELIMITER //
CREATE PROCEDURE sp_verify_bank_account(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_account_id    BIGINT UNSIGNED
)
BEGIN
    DECLARE v_existing_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_verified_at DATETIME DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission check
    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active admin can verify bank accounts';
    END IF;

    -- 2. Lock and verify atomically
    START TRANSACTION;
        SELECT account_id, verified_at
          INTO v_existing_id, v_verified_at
        FROM monitored_bank_account
        WHERE account_id = p_account_id
        FOR UPDATE;

        IF v_existing_id IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Monitored bank account not found';
        END IF;
        IF v_verified_at IS NOT NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bank account is already verified';
        END IF;

        UPDATE monitored_bank_account
        SET verified_by_user_id = p_actor_user_id,
            verified_at         = NOW(),
            rejection_reason    = NULL
        WHERE account_id = p_account_id;
    COMMIT;
END //
DELIMITER ;
