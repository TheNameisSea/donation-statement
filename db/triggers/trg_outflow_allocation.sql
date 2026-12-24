-- db/triggers/trg_outflow_allocation.sql : enforce BR-29, BR-30, BR-32, BR-33 with locking reads (D-039 L6).
-- Concurrency: C-04, C-05 (locks parent bank_transaction row(s) in ascending txn_id order FOR UPDATE).
-- Re-runnable.

DROP TRIGGER IF EXISTS trg_outflow_allocation_before_insert;
DROP TRIGGER IF EXISTS trg_outflow_allocation_before_update;

DELIMITER //

CREATE TRIGGER trg_outflow_allocation_before_insert
BEFORE INSERT ON outflow_allocation
FOR EACH ROW
BEGIN
    DECLARE v_locked INT DEFAULT 0;  -- target of row-lock reads (so no result set is returned)
    DECLARE v_account_id       BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id      BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_txn_type         VARCHAR(16) DEFAULT NULL;
    DECLARE v_txn_amount       DECIMAL(15,0) DEFAULT 0;
    DECLARE v_existing_alloc   DECIMAL(15,0) DEFAULT 0;
    DECLARE v_proj_campaign_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_ref_account_id   BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_ref_type         VARCHAR(16) DEFAULT NULL;
    DECLARE v_ref_amount       DECIMAL(15,0) DEFAULT 0;
    DECLARE v_existing_refund  DECIMAL(15,0) DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    -- Lock bank_transaction row(s) in ascending txn_id order (L3, L6)
    IF NEW.purpose = 'REFUND' AND NEW.refunded_txn_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_locked
        FROM bank_transaction
        WHERE txn_id IN (NEW.txn_id, NEW.refunded_txn_id)
        FOR UPDATE;
    ELSE
        SELECT COUNT(*) INTO v_locked
        FROM bank_transaction
        WHERE txn_id = NEW.txn_id
        FOR UPDATE;
    END IF;

    SELECT bt.account_id, mba.campaign_id, bt.txn_type, bt.amount
      INTO v_account_id, v_campaign_id, v_txn_type, v_txn_amount
    FROM bank_transaction bt
    JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
    WHERE bt.txn_id = NEW.txn_id
    FOR UPDATE;

    -- Only enforce cross-row rules when the referenced row exists and CHECK fields are valid
    -- (so FK errno 1452 and CHECK errno 3819 still fire cleanly).
    IF v_txn_type IS NOT NULL THEN
        IF v_txn_type <> 'OUTFLOW' THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Allocations can only be added to OUTFLOW transactions';
        END IF;

        IF NEW.amount > 0 THEN
            SELECT COALESCE(SUM(amount), 0) INTO v_existing_alloc
            FROM outflow_allocation
            WHERE txn_id = NEW.txn_id;  -- own table: no FOR UPDATE (1442); the parent row lock above serializes writers

            IF v_existing_alloc + NEW.amount > v_txn_amount THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Total allocations would exceed the outflow amount';
            END IF;
        END IF;

        IF NEW.purpose = 'PROJECT_SPEND' AND NEW.project_id IS NOT NULL AND NEW.refunded_txn_id IS NULL THEN
            SELECT campaign_id INTO v_proj_campaign_id
            FROM project
            WHERE project_id = NEW.project_id
            FOR UPDATE;

            IF v_proj_campaign_id IS NOT NULL AND v_proj_campaign_id <> v_campaign_id THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Project not found in this campaign';
            END IF;
        ELSEIF NEW.purpose = 'REFUND' AND NEW.refunded_txn_id IS NOT NULL AND NEW.project_id IS NULL THEN
            SELECT account_id, txn_type, amount
              INTO v_ref_account_id, v_ref_type, v_ref_amount
            FROM bank_transaction
            WHERE txn_id = NEW.refunded_txn_id
            FOR UPDATE;

            IF v_ref_account_id IS NOT NULL THEN
                IF v_ref_account_id <> v_account_id
                   OR v_ref_type NOT IN ('DONATION', 'ANONYMOUS_IN') THEN
                    SIGNAL SQLSTATE '45000'
                        SET MESSAGE_TEXT = 'Refunded transaction must be a DONATION or ANONYMOUS_IN of the same campaign';
                END IF;

                IF NEW.amount > 0 THEN
                    SELECT COALESCE(SUM(amount), 0) INTO v_existing_refund
                    FROM outflow_allocation
                    WHERE refunded_txn_id = NEW.refunded_txn_id;  -- own table: no FOR UPDATE (1442); the parent row lock above serializes writers

                    IF v_existing_refund + NEW.amount > v_ref_amount THEN
                        SIGNAL SQLSTATE '45000'
                            SET MESSAGE_TEXT = 'Total refunds would exceed the original incoming transaction amount';
                    END IF;
                END IF;
            END IF;
        END IF;
    END IF;
END //

CREATE TRIGGER trg_outflow_allocation_before_update
BEFORE UPDATE ON outflow_allocation
FOR EACH ROW
BEGIN
    DECLARE v_locked INT DEFAULT 0;  -- target of row-lock reads (so no result set is returned)
    DECLARE v_account_id       BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id      BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_txn_type         VARCHAR(16) DEFAULT NULL;
    DECLARE v_txn_amount       DECIMAL(15,0) DEFAULT 0;
    DECLARE v_existing_alloc   DECIMAL(15,0) DEFAULT 0;
    DECLARE v_proj_campaign_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_ref_account_id   BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_ref_type         VARCHAR(16) DEFAULT NULL;
    DECLARE v_ref_amount       DECIMAL(15,0) DEFAULT 0;
    DECLARE v_existing_refund  DECIMAL(15,0) DEFAULT 0;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    -- Lock bank_transaction row(s) in ascending txn_id order (L3, L6)
    IF NEW.purpose = 'REFUND' AND NEW.refunded_txn_id IS NOT NULL THEN
        SELECT COUNT(*) INTO v_locked
        FROM bank_transaction
        WHERE txn_id IN (NEW.txn_id, NEW.refunded_txn_id)
        FOR UPDATE;
    ELSE
        SELECT COUNT(*) INTO v_locked
        FROM bank_transaction
        WHERE txn_id = NEW.txn_id
        FOR UPDATE;
    END IF;

    SELECT bt.account_id, mba.campaign_id, bt.txn_type, bt.amount
      INTO v_account_id, v_campaign_id, v_txn_type, v_txn_amount
    FROM bank_transaction bt
    JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
    WHERE bt.txn_id = NEW.txn_id
    FOR UPDATE;

    IF v_txn_type IS NOT NULL THEN
        IF v_txn_type <> 'OUTFLOW' THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Allocations can only be added to OUTFLOW transactions';
        END IF;

        IF NEW.amount > 0 THEN
            SELECT COALESCE(SUM(amount), 0) INTO v_existing_alloc
            FROM outflow_allocation
            WHERE txn_id = NEW.txn_id
              AND allocation_id <> OLD.allocation_id;  -- own table: no FOR UPDATE (1442); the parent row lock above serializes writers

            IF v_existing_alloc + NEW.amount > v_txn_amount THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Total allocations would exceed the outflow amount';
            END IF;
        END IF;

        IF NEW.purpose = 'PROJECT_SPEND' AND NEW.project_id IS NOT NULL AND NEW.refunded_txn_id IS NULL THEN
            SELECT campaign_id INTO v_proj_campaign_id
            FROM project
            WHERE project_id = NEW.project_id
            FOR UPDATE;

            IF v_proj_campaign_id IS NOT NULL AND v_proj_campaign_id <> v_campaign_id THEN
                SIGNAL SQLSTATE '45000'
                    SET MESSAGE_TEXT = 'Project not found in this campaign';
            END IF;
        ELSEIF NEW.purpose = 'REFUND' AND NEW.refunded_txn_id IS NOT NULL AND NEW.project_id IS NULL THEN
            SELECT account_id, txn_type, amount
              INTO v_ref_account_id, v_ref_type, v_ref_amount
            FROM bank_transaction
            WHERE txn_id = NEW.refunded_txn_id
            FOR UPDATE;

            IF v_ref_account_id IS NOT NULL THEN
                IF v_ref_account_id <> v_account_id
                   OR v_ref_type NOT IN ('DONATION', 'ANONYMOUS_IN') THEN
                    SIGNAL SQLSTATE '45000'
                        SET MESSAGE_TEXT = 'Refunded transaction must be a DONATION or ANONYMOUS_IN of the same campaign';
                END IF;

                IF NEW.amount > 0 THEN
                    SELECT COALESCE(SUM(amount), 0) INTO v_existing_refund
                    FROM outflow_allocation
                    WHERE refunded_txn_id = NEW.refunded_txn_id
                      AND allocation_id <> OLD.allocation_id;  -- own table: no FOR UPDATE (1442); the parent row lock above serializes writers

                    IF v_existing_refund + NEW.amount > v_ref_amount THEN
                        SIGNAL SQLSTATE '45000'
                            SET MESSAGE_TEXT = 'Total refunds would exceed the original incoming transaction amount';
                    END IF;
                END IF;
            END IF;
        END IF;
    END IF;
END //

DELIMITER ;
