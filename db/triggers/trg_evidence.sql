-- db/triggers/trg_evidence.sql : evidence can only attach to OUTFLOW transactions (BR-34).
-- Re-runnable.

DROP TRIGGER IF EXISTS trg_evidence_before_insert;
DROP TRIGGER IF EXISTS trg_evidence_before_update;

DELIMITER //

CREATE TRIGGER trg_evidence_before_insert
BEFORE INSERT ON evidence
FOR EACH ROW
BEGIN
    DECLARE v_txn_type VARCHAR(16) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    SELECT txn_type INTO v_txn_type
    FROM bank_transaction
    WHERE txn_id = NEW.txn_id
    FOR UPDATE;

    -- Let FK constraint (errno 1452) handle non-existent txn_id.
    IF v_txn_type IS NOT NULL AND v_txn_type <> 'OUTFLOW' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Evidence can only be attached to OUTFLOW transactions';
    END IF;
END //

CREATE TRIGGER trg_evidence_before_update
BEFORE UPDATE ON evidence
FOR EACH ROW
BEGIN
    DECLARE v_txn_type VARCHAR(16) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    SELECT txn_type INTO v_txn_type
    FROM bank_transaction
    WHERE txn_id = NEW.txn_id
    FOR UPDATE;

    -- Let FK constraint (errno 1452) handle non-existent txn_id.
    IF v_txn_type IS NOT NULL AND v_txn_type <> 'OUTFLOW' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Evidence can only be attached to OUTFLOW transactions';
    END IF;
END //

DELIMITER ;
