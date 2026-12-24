-- db/procedures/sp_allocate_outflow.sql : add an allocation line to an OUTFLOW transaction (BR-29..BR-33, BR-35).
-- Concurrency: C-04 (money lock + locking sum of outflow allocations),
--              C-05 (money lock + locking sum of refunds against the refunded incoming txn).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_allocate_outflow;
DELIMITER //
CREATE PROCEDURE sp_allocate_outflow(
    IN  p_actor_user_id   BIGINT UNSIGNED,
    IN  p_txn_id          BIGINT UNSIGNED,
    IN  p_purpose         VARCHAR(16),
    IN  p_project_id      BIGINT UNSIGNED,
    IN  p_refunded_txn_id BIGINT UNSIGNED,
    IN  p_amount          DECIMAL(15,0),
    IN  p_description     VARCHAR(500),
    OUT p_allocation_id   BIGINT UNSIGNED
)
BEGIN
    DECLARE v_locked INT DEFAULT 0;  -- target of row-lock reads (so no result set is returned)
    DECLARE v_account_id       BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id      BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_txn_type         VARCHAR(16) DEFAULT NULL;
    DECLARE v_txn_amount       DECIMAL(15,0) DEFAULT 0;
    DECLARE v_allocated        DECIMAL(15,0) DEFAULT 0;
    DECLARE v_proj_campaign_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_ref_account_id   BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_ref_type         VARCHAR(16) DEFAULT NULL;
    DECLARE v_ref_amount       DECIMAL(15,0) DEFAULT 0;
    DECLARE v_refunded_total   DECIMAL(15,0) DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_allocation_id = NULL;

    -- 1. Validate inputs (BR-31)
    IF p_amount IS NULL OR p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Amount must be positive';
    END IF;
    IF p_purpose IS NULL OR p_purpose NOT IN ('PROJECT_SPEND', 'OPERATING_COST', 'REFUND') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid allocation purpose';
    END IF;
    IF NOT (
        (p_purpose = 'PROJECT_SPEND'  AND p_project_id IS NOT NULL AND p_refunded_txn_id IS NULL) OR
        (p_purpose = 'OPERATING_COST' AND p_project_id IS NULL     AND p_refunded_txn_id IS NULL) OR
        (p_purpose = 'REFUND'         AND p_project_id IS NULL     AND p_refunded_txn_id IS NOT NULL)
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid purpose fields for allocation';
    END IF;

    -- Discover account_id to acquire the money lock first (L1, L3)
    SELECT account_id INTO v_account_id
    FROM bank_transaction
    WHERE txn_id = p_txn_id
    LIMIT 1;

    IF v_account_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Transaction not found';
    END IF;

    -- 2. Lock account -> bank_transaction(s) in ascending order (L1, L3, C-04, C-05)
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

        IF p_purpose = 'REFUND' THEN
            SELECT COUNT(*) INTO v_locked
            FROM bank_transaction
            WHERE txn_id IN (p_txn_id, p_refunded_txn_id)
            FOR UPDATE;
        ELSE
            SELECT COUNT(*) INTO v_locked
            FROM bank_transaction
            WHERE txn_id = p_txn_id
            FOR UPDATE;
        END IF;

        -- Locking reads of transaction facts (L2)
        SELECT txn_type, amount
          INTO v_txn_type, v_txn_amount
        FROM bank_transaction
        WHERE txn_id = p_txn_id
        FOR UPDATE;

        IF v_txn_type <> 'OUTFLOW' THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Allocations can only be added to OUTFLOW transactions';
        END IF;

        SELECT COALESCE(SUM(amount), 0) INTO v_allocated
        FROM outflow_allocation
        WHERE txn_id = p_txn_id
        FOR UPDATE;

        IF v_allocated + p_amount > v_txn_amount THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Total allocations would exceed the outflow amount';
        END IF;

        -- Purpose-specific cross-row checks (BR-32, BR-33)
        IF p_purpose = 'PROJECT_SPEND' THEN
            SELECT campaign_id INTO v_proj_campaign_id
            FROM project
            WHERE project_id = p_project_id
            FOR UPDATE;

            IF v_proj_campaign_id IS NULL OR v_proj_campaign_id <> v_campaign_id THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Project not found in this campaign';
            END IF;
        ELSEIF p_purpose = 'REFUND' THEN
            SELECT account_id, txn_type, amount
              INTO v_ref_account_id, v_ref_type, v_ref_amount
            FROM bank_transaction
            WHERE txn_id = p_refunded_txn_id
            FOR UPDATE;

            IF v_ref_account_id IS NULL
               OR v_ref_account_id <> v_account_id
               OR v_ref_type NOT IN ('DONATION', 'ANONYMOUS_IN') THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Refunded transaction must be a DONATION or ANONYMOUS_IN of the same campaign';
            END IF;

            SELECT COALESCE(SUM(amount), 0) INTO v_refunded_total
            FROM outflow_allocation
            WHERE refunded_txn_id = p_refunded_txn_id
            FOR UPDATE;

            IF v_refunded_total + p_amount > v_ref_amount THEN
                ROLLBACK;
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Total refunds would exceed the original incoming transaction amount';
            END IF;
        END IF;

        INSERT INTO outflow_allocation (
            txn_id, purpose, project_id, refunded_txn_id, amount, description, created_by_user_id, created_at
        ) VALUES (
            p_txn_id, p_purpose, p_project_id, p_refunded_txn_id, p_amount, NULLIF(TRIM(p_description), ''), p_actor_user_id, NOW()
        );
        SET p_allocation_id = LAST_INSERT_ID();
    COMMIT;
END //
DELIMITER ;
