-- db/triggers/trg_bank_transaction.sql : immutable bank facts (D-006, D-031, BR-24) and transfer pair integrity (BR-27).
-- Re-runnable.

DROP TRIGGER IF EXISTS trg_bank_transaction_before_insert;
DROP TRIGGER IF EXISTS trg_bank_transaction_before_update;
DROP TRIGGER IF EXISTS trg_bank_transaction_before_delete;

DELIMITER //

CREATE TRIGGER trg_bank_transaction_before_insert
BEFORE INSERT ON bank_transaction
FOR EACH ROW
BEGIN
    DECLARE v_pair_acct    BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_cp_acct BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_type    VARCHAR(16) DEFAULT NULL;
    DECLARE v_pair_amount  DECIMAL(15,0) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    IF NEW.paired_txn_id IS NOT NULL THEN
        SELECT account_id, counterparty_account_id, txn_type, amount
          INTO v_pair_acct, v_pair_cp_acct, v_pair_type, v_pair_amount
        FROM bank_transaction
        WHERE txn_id = NEW.paired_txn_id;
        -- No FOR UPDATE here: a trigger may not take locking reads on its own table (error 1442).
        -- The calling procedure already holds the money lock on both accounts (D-039 L1, L3).

        IF v_pair_type IS NULL
           OR v_pair_acct = NEW.account_id
           OR v_pair_acct <> NEW.counterparty_account_id
           OR v_pair_cp_acct <> NEW.account_id
           OR v_pair_amount <> NEW.amount
           OR NOT ((NEW.txn_type = 'TRANSFER_OUT' AND v_pair_type = 'TRANSFER_IN')
                   OR (NEW.txn_type = 'TRANSFER_IN' AND v_pair_type = 'TRANSFER_OUT')) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid transfer pair: must be opposite type, same amount, and swapped monitored accounts';
        END IF;
    END IF;
END //

CREATE TRIGGER trg_bank_transaction_before_update
BEFORE UPDATE ON bank_transaction
FOR EACH ROW
BEGIN
    DECLARE v_pair_acct    BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_cp_acct BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_type    VARCHAR(16) DEFAULT NULL;
    DECLARE v_pair_amount  DECIMAL(15,0) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    -- All bank fact columns are strictly immutable (NULL-safe comparison with <=>)
    IF NOT (NEW.account_id <=> OLD.account_id
        AND NEW.bank_txn_id <=> OLD.bank_txn_id
        AND NEW.direction <=> OLD.direction
        AND NEW.amount <=> OLD.amount
        AND NEW.content <=> OLD.content
        AND NEW.counterparty_bank_bin <=> OLD.counterparty_bank_bin
        AND NEW.counterparty_account_enc <=> OLD.counterparty_account_enc
        AND NEW.counterparty_name <=> OLD.counterparty_name
        AND NEW.counterparty_account_id <=> OLD.counterparty_account_id
        AND NEW.occurred_at <=> OLD.occurred_at
        AND NEW.received_at <=> OLD.received_at) THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Bank transaction facts are immutable; only the intent link or transfer pair can be corrected';
    END IF;

    -- Validate transfer pair when changed (BR-27)
    IF NEW.paired_txn_id IS NOT NULL AND NOT (NEW.paired_txn_id <=> OLD.paired_txn_id) THEN
        IF NEW.paired_txn_id = OLD.txn_id THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'A transaction cannot be paired with itself';
        END IF;

        SELECT account_id, counterparty_account_id, txn_type, amount
          INTO v_pair_acct, v_pair_cp_acct, v_pair_type, v_pair_amount
        FROM bank_transaction
        WHERE txn_id = NEW.paired_txn_id;
        -- No FOR UPDATE here: a trigger may not take locking reads on its own table (error 1442).
        -- The calling procedure already holds the money lock on both accounts (D-039 L1, L3).

        IF v_pair_type IS NULL
           OR v_pair_acct = NEW.account_id
           OR v_pair_acct <> NEW.counterparty_account_id
           OR v_pair_cp_acct <> NEW.account_id
           OR v_pair_amount <> NEW.amount
           OR NOT ((NEW.txn_type = 'TRANSFER_OUT' AND v_pair_type = 'TRANSFER_IN')
                   OR (NEW.txn_type = 'TRANSFER_IN' AND v_pair_type = 'TRANSFER_OUT')) THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT = 'Invalid transfer pair: must be opposite type, same amount, and swapped monitored accounts';
        END IF;
    END IF;
END //

CREATE TRIGGER trg_bank_transaction_before_delete
BEFORE DELETE ON bank_transaction
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Bank transactions cannot be deleted (append-only ledger)';
END //

DELIMITER ;
