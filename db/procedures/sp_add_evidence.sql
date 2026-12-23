-- db/procedures/sp_add_evidence.sql : attach supporting evidence to an OUTFLOW transaction (BR-34, BR-35).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_add_evidence;
DELIMITER //
CREATE PROCEDURE sp_add_evidence(
    IN  p_actor_user_id BIGINT UNSIGNED,
    IN  p_txn_id        BIGINT UNSIGNED,
    IN  p_evidence_type VARCHAR(16),
    IN  p_document_no   VARCHAR(64),
    IN  p_url           VARCHAR(500),
    IN  p_description   VARCHAR(300),
    OUT p_evidence_id   BIGINT UNSIGNED
)
BEGIN
    DECLARE v_account_id  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_txn_type    VARCHAR(16) DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_evidence_id = NULL;

    -- 1. Validate inputs
    IF p_evidence_type IS NULL OR p_evidence_type NOT IN ('INVOICE', 'RECEIPT', 'PHOTO', 'CONTRACT', 'OTHER') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid evidence type';
    END IF;
    IF p_url IS NULL OR (p_url NOT LIKE 'http://%' AND p_url NOT LIKE 'https://%') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Evidence URL must start with http:// or https://';
    END IF;

    SELECT account_id INTO v_account_id
    FROM bank_transaction
    WHERE txn_id = p_txn_id
    LIMIT 1;

    IF v_account_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Transaction not found';
    END IF;

    -- 2. Lock account -> bank_transaction and insert evidence atomically
    START TRANSACTION;
        SELECT campaign_id INTO v_campaign_id
        FROM monitored_bank_account
        WHERE account_id = v_account_id
        FOR UPDATE;

        IF NOT fn_can_manage_campaign(p_actor_user_id, v_campaign_id) THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to manage this campaign';
        END IF;

        SELECT txn_type INTO v_txn_type
        FROM bank_transaction
        WHERE txn_id = p_txn_id
        FOR UPDATE;

        IF v_txn_type <> 'OUTFLOW' THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Evidence can only be attached to OUTFLOW transactions';
        END IF;

        INSERT INTO evidence (txn_id, evidence_type, document_no, url, description, uploaded_by_user_id, uploaded_at)
        VALUES (
            p_txn_id, p_evidence_type, NULLIF(TRIM(p_document_no), ''),
            TRIM(p_url), NULLIF(TRIM(p_description), ''), p_actor_user_id, NOW()
        );
        SET p_evidence_id = LAST_INSERT_ID();
    COMMIT;
END //
DELIMITER ;
