-- db/procedures/sp_correct_transaction.sql : auditor corrects transaction interpretation only (D-031, BR-24, BR-27).
-- Never modifies bank fact columns (enforced by B2 trigger as well).
-- Concurrency: C-07 (locks account(s) in ascending id order, then bank_transaction rows in ascending txn_id order).
-- Called by: web_auditor.

DROP PROCEDURE IF EXISTS sp_correct_transaction;
DELIMITER //
CREATE PROCEDURE sp_correct_transaction(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_txn_id        BIGINT UNSIGNED,
    IN p_action        VARCHAR(20),
    IN p_intent_id     BIGINT UNSIGNED,
    IN p_paired_txn_id BIGINT UNSIGNED,
    IN p_reason        VARCHAR(500)
)
BEGIN
    DECLARE v_locked INT DEFAULT 0;  -- target of row-lock reads (so no result set is returned)
    DECLARE v_account_id      BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_account_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id     BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_txn_type        VARCHAR(16) DEFAULT NULL;
    DECLARE v_amount          DECIMAL(15,0) DEFAULT 0;
    DECLARE v_cp_account_id   BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_intent_camp_id  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_intent_taken    BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_type       VARCHAR(16) DEFAULT NULL;
    DECLARE v_pair_amount     DECIMAL(15,0) DEFAULT 0;
    DECLARE v_pair_cp_acct    BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_linked_to  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_other_pair_ref  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission & basic validation
    IF NOT fn_is_auditor(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active auditor can correct transactions';
    END IF;
    IF p_reason IS NULL OR CHAR_LENGTH(TRIM(p_reason)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A reason is required to correct a transaction';
    END IF;
    IF p_action IS NULL OR p_action NOT IN ('LINK_INTENT', 'UNLINK_INTENT', 'SET_PAIR', 'CLEAR_PAIR') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid correction action';
    END IF;
    IF p_action = 'LINK_INTENT' AND p_intent_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Intent ID is required';
    END IF;
    IF p_action = 'SET_PAIR' AND p_paired_txn_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Paired transaction ID is required';
    END IF;

    -- Discover lock target account(s) before acquiring locks (L3)
    SELECT account_id INTO v_account_id
    FROM bank_transaction
    WHERE txn_id = p_txn_id
    LIMIT 1;

    IF v_account_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Transaction not found';
    END IF;

    IF p_action = 'SET_PAIR' THEN
        SELECT account_id INTO v_pair_account_id
        FROM bank_transaction
        WHERE txn_id = p_paired_txn_id
        LIMIT 1;

        IF v_pair_account_id IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Paired transaction not found';
        END IF;
    END IF;

    -- Store reason in session variable so B2 audit triggers can inspect it
    SET @audit_reason = TRIM(p_reason);

    -- 2. Lock account(s) in ascending order, then bank_transaction row(s) in ascending order (L1, L3, C-07)
    START TRANSACTION;
        IF v_pair_account_id IS NOT NULL AND v_pair_account_id <> v_account_id THEN
            SELECT COUNT(*) INTO v_locked
            FROM monitored_bank_account
            WHERE account_id IN (v_account_id, v_pair_account_id)
            FOR UPDATE;
        ELSE
            SELECT COUNT(*) INTO v_locked
            FROM monitored_bank_account
            WHERE account_id = v_account_id
            FOR UPDATE;
        END IF;

        SELECT campaign_id INTO v_campaign_id
        FROM monitored_bank_account
        WHERE account_id = v_account_id
        FOR UPDATE;

        IF p_action = 'SET_PAIR' AND p_paired_txn_id <> p_txn_id THEN
            SELECT COUNT(*) INTO v_locked
            FROM bank_transaction
            WHERE txn_id IN (p_txn_id, p_paired_txn_id)
            FOR UPDATE;
        ELSE
            SELECT COUNT(*) INTO v_locked
            FROM bank_transaction
            WHERE txn_id = p_txn_id
            FOR UPDATE;
        END IF;

        -- Locking read of target transaction (L2)
        SELECT txn_type, amount, counterparty_account_id
          INTO v_txn_type, v_amount, v_cp_account_id
        FROM bank_transaction
        WHERE txn_id = p_txn_id
        FOR UPDATE;

        IF p_action = 'LINK_INTENT' THEN
            IF v_txn_type NOT IN ('ANONYMOUS_IN', 'DONATION') THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only ANONYMOUS_IN or DONATION transactions can be linked to an intent';
            END IF;

            SELECT campaign_id INTO v_intent_camp_id
            FROM payment_intent
            WHERE intent_id = p_intent_id
            FOR UPDATE;

            IF v_intent_camp_id IS NULL OR v_intent_camp_id <> v_campaign_id THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment intent not found in this campaign';
            END IF;

            SELECT txn_id INTO v_intent_taken
            FROM bank_transaction
            WHERE intent_id = p_intent_id
              AND txn_id <> p_txn_id
            LIMIT 1
            FOR UPDATE;

            IF v_intent_taken IS NOT NULL THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment intent is already matched to another transaction';
            END IF;

            UPDATE bank_transaction
            SET txn_type  = 'DONATION',
                intent_id = p_intent_id
            WHERE txn_id = p_txn_id;

        ELSEIF p_action = 'UNLINK_INTENT' THEN
            IF v_txn_type <> 'DONATION' THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only DONATION transactions can be unlinked';
            END IF;

            UPDATE bank_transaction
            SET txn_type  = 'ANONYMOUS_IN',
                intent_id = NULL
            WHERE txn_id = p_txn_id;

        ELSEIF p_action = 'SET_PAIR' THEN
            IF v_txn_type NOT IN ('TRANSFER_IN', 'TRANSFER_OUT') THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only transfer transactions can be paired';
            END IF;

            IF p_paired_txn_id = p_txn_id THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Transfer pair must be opposite directions, swapped accounts, and same amount';
            END IF;

            SELECT txn_type, amount, counterparty_account_id, paired_txn_id
              INTO v_pair_type, v_pair_amount, v_pair_cp_acct, v_pair_linked_to
            FROM bank_transaction
            WHERE txn_id = p_paired_txn_id
            FOR UPDATE;

            IF v_pair_type IS NULL THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Paired transaction not found';
            END IF;

            IF NOT (
                v_pair_account_id <> v_account_id
                AND v_pair_account_id = v_cp_account_id
                AND v_pair_cp_acct = v_account_id
                AND v_pair_amount = v_amount
                AND ((v_txn_type = 'TRANSFER_OUT' AND v_pair_type = 'TRANSFER_IN')
                     OR (v_txn_type = 'TRANSFER_IN' AND v_pair_type = 'TRANSFER_OUT'))
            ) THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Transfer pair must be opposite directions, swapped accounts, and same amount';
            END IF;

            SELECT txn_id INTO v_other_pair_ref
            FROM bank_transaction
            WHERE paired_txn_id = p_paired_txn_id
              AND txn_id <> p_txn_id
            LIMIT 1
            FOR UPDATE;

            IF v_other_pair_ref IS NOT NULL OR (v_pair_linked_to IS NOT NULL AND v_pair_linked_to <> p_txn_id) THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Transfer transaction is already paired with another transaction';
            END IF;

            UPDATE bank_transaction
            SET paired_txn_id = p_paired_txn_id
            WHERE txn_id = p_txn_id;

        ELSEIF p_action = 'CLEAR_PAIR' THEN
            IF v_txn_type NOT IN ('TRANSFER_IN', 'TRANSFER_OUT') THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only transfer transactions can be paired';
            END IF;

            UPDATE bank_transaction
            SET paired_txn_id = NULL
            WHERE txn_id = p_txn_id;
        END IF;
    COMMIT;
END //
DELIMITER ;
