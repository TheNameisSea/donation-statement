-- db/procedures/sp_ingest_bank_event.sql : idempotent bank webhook ingestion & classification (D-004, D-005, D-031, BR-20..BR-28).
-- Concurrency: C-01 (idempotent 1062 on (account_id, bank_txn_id)),
--              C-02 (money lock + locking intent lookup),
--              C-03 (lock both accounts in ascending id order + locking transfer pair lookup),
--              C-06 (shares money lock with sp_close_campaign / sp_cancel_campaign).
-- Called by: web_webhook ONLY (BR-22).

DROP PROCEDURE IF EXISTS sp_ingest_bank_event;
DELIMITER //
CREATE PROCEDURE sp_ingest_bank_event(
    IN  p_bank_txn_id          VARCHAR(64),
    IN  p_bank_bin             CHAR(6),
    IN  p_account_number       VARCHAR(20),
    IN  p_direction            VARCHAR(3),
    IN  p_amount               DECIMAL(15,0),
    IN  p_content              VARCHAR(500),
    IN  p_counterparty_bank_bin CHAR(6),
    IN  p_counterparty_account VARCHAR(32),
    IN  p_counterparty_name    VARCHAR(150),
    IN  p_occurred_at          DATETIME,
    OUT p_result               VARCHAR(16),
    OUT p_txn_id               BIGINT UNSIGNED
)
BEGIN
    DECLARE v_locked INT DEFAULT 0;  -- target of row-lock reads (so no result set is returned)
    DECLARE v_bank_txn_id      VARCHAR(64);
    DECLARE v_norm_acct        VARCHAR(20);
    DECLARE v_cp_bin           CHAR(6);
    DECLARE v_cp_acct_plain    VARCHAR(32);
    DECLARE v_cp_acct_enc      VARBINARY(80) DEFAULT NULL;
    DECLARE v_account_id       BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id      BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_cp_account_id    BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_status  VARCHAR(16) DEFAULT NULL;
    DECLARE v_existing_txn_id  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_ref_code         VARCHAR(10) DEFAULT NULL;
    DECLARE v_intent_id        BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_txn_type         VARCHAR(16) DEFAULT NULL;
    DECLARE v_paired_txn_id    BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_pair_type        VARCHAR(16) DEFAULT NULL;
    DECLARE v_pair_window_days INT;
    DECLARE v_dup_insert       BOOLEAN DEFAULT FALSE;
    DECLARE v_dup_flag         BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_result = NULL;
    SET p_txn_id = NULL;

    -- 1. Validate webhook payload
    SET v_bank_txn_id = TRIM(COALESCE(p_bank_txn_id, ''));
    IF v_bank_txn_id = '' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bank transaction ID is required';
    END IF;
    IF p_direction IS NULL OR p_direction NOT IN ('IN', 'OUT') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Direction must be IN or OUT';
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Amount must be positive';
    END IF;
    IF p_occurred_at IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Occurred timestamp is required';
    END IF;

    SET v_norm_acct     = UPPER(TRIM(COALESCE(p_account_number, '')));
    SET v_cp_bin        = NULLIF(TRIM(COALESCE(p_counterparty_bank_bin, '')), '');
    SET v_cp_acct_plain = NULLIF(UPPER(TRIM(COALESCE(p_counterparty_account, ''))), '');

    -- 2. Locate the monitored account and campaign
    SELECT account_id, campaign_id
      INTO v_account_id, v_campaign_id
    FROM monitored_bank_account
    WHERE bank_bin = p_bank_bin
      AND account_number = v_norm_acct
    LIMIT 1;

    IF v_account_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unknown monitored bank account';
    END IF;

    -- Fast-path idempotency check before encryption (C-01: UNIQUE constraint below is the real guarantee)
    SELECT txn_id INTO v_existing_txn_id
    FROM bank_transaction
    WHERE account_id = v_account_id
      AND bank_txn_id = v_bank_txn_id
    LIMIT 1;

    IF v_existing_txn_id IS NOT NULL THEN
        SET p_result = 'DUPLICATE';
        SET p_txn_id = v_existing_txn_id;
    ELSE
        -- 3. Detect inter-campaign counterparty while plaintext, then encrypt (erd.md §3.4, D-029)
        IF v_cp_bin IS NOT NULL AND v_cp_acct_plain IS NOT NULL THEN
            SELECT account_id INTO v_cp_account_id
            FROM monitored_bank_account
            WHERE bank_bin = v_cp_bin
              AND account_number = v_cp_acct_plain
              AND account_id <> v_account_id
            LIMIT 1;
        END IF;

        SET SESSION block_encryption_mode = 'aes-256-cbc';
        IF v_cp_acct_plain IS NOT NULL THEN
            SET v_cp_acct_enc = fn_encrypt(v_cp_acct_plain);
        END IF;
        -- Plaintext counterparty account is no longer used beyond this point.
        SET v_cp_acct_plain = NULL;

        SET v_pair_window_days = fn_config_int('transfer_pair_window_days');

        -- 4. Begin transaction and lock account(s) in ascending account_id order (L1, L3, C-02, C-03, C-06)
        START TRANSACTION;
            IF v_cp_account_id IS NOT NULL THEN
                SELECT COUNT(*) INTO v_locked
                FROM monitored_bank_account
                WHERE account_id IN (v_account_id, v_cp_account_id)
                FOR UPDATE;
            ELSE
                SELECT COUNT(*) INTO v_locked
                FROM monitored_bank_account
                WHERE account_id = v_account_id
                FOR UPDATE;
            END IF;

            -- Lock campaign row to read authoritative status (L2, C-06)
            SELECT status INTO v_campaign_status
            FROM campaign
            WHERE campaign_id = v_campaign_id
            FOR UPDATE;

            -- Re-check idempotency after acquiring the lock (C-01, L2)
            SET v_existing_txn_id = NULL;
            SELECT txn_id INTO v_existing_txn_id
            FROM bank_transaction
            WHERE account_id = v_account_id
              AND bank_txn_id = v_bank_txn_id
            LIMIT 1
            FOR UPDATE;

            IF v_existing_txn_id IS NOT NULL THEN
                SET p_result = 'DUPLICATE';
                SET p_txn_id = v_existing_txn_id;
                COMMIT;
            ELSE
                -- 5. Classify transaction (D-031, BR-21, BR-25..BR-27)
                IF p_direction = 'IN' THEN
                    IF v_cp_account_id IS NOT NULL THEN
                        SET v_txn_type  = 'TRANSFER_IN';
                        SET v_pair_type = 'TRANSFER_OUT';
                    ELSE
                        SET v_ref_code = REGEXP_SUBSTR(UPPER(COALESCE(p_content, '')), 'DN[0-9A-F]{8}');
                        IF v_ref_code IS NOT NULL THEN
                            SELECT pi.intent_id INTO v_intent_id
                            FROM payment_intent pi
                            WHERE pi.ref_code = v_ref_code
                              AND pi.campaign_id = v_campaign_id
                              AND pi.expires_at >= p_occurred_at
                              AND NOT EXISTS (
                                  SELECT 1
                                  FROM bank_transaction bt
                                  WHERE bt.intent_id = pi.intent_id
                              )
                            LIMIT 1
                            FOR UPDATE;
                        END IF;

                        IF v_intent_id IS NOT NULL THEN
                            SET v_txn_type = 'DONATION';
                        ELSE
                            SET v_txn_type = 'ANONYMOUS_IN';
                        END IF;
                    END IF;
                ELSE
                    IF v_cp_account_id IS NOT NULL THEN
                        SET v_txn_type  = 'TRANSFER_OUT';
                        SET v_pair_type = 'TRANSFER_IN';
                    ELSE
                        SET v_txn_type = 'OUTFLOW';
                    END IF;
                END IF;

                -- 6. Pair transfers (second half sets paired_txn_id to the first unpaired opposite half)
                IF v_cp_account_id IS NOT NULL THEN
                    SELECT bt.txn_id INTO v_paired_txn_id
                    FROM bank_transaction bt
                    WHERE bt.account_id = v_cp_account_id
                      AND bt.counterparty_account_id = v_account_id
                      AND bt.txn_type = v_pair_type
                      AND bt.amount = p_amount
                      AND bt.paired_txn_id IS NULL
                      AND bt.occurred_at BETWEEN p_occurred_at - INTERVAL v_pair_window_days DAY
                                             AND p_occurred_at + INTERVAL v_pair_window_days DAY
                      AND NOT EXISTS (
                          SELECT 1
                          FROM bank_transaction b2
                          WHERE b2.paired_txn_id = bt.txn_id
                      )
                    ORDER BY bt.occurred_at ASC, bt.txn_id ASC
                    LIMIT 1
                    FOR UPDATE;
                END IF;

                -- 7. Insert bank_transaction with idempotent 1062 handling (C-01)
                BEGIN
                    DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_insert = TRUE;
                    INSERT INTO bank_transaction (
                        account_id, bank_txn_id, direction, amount, content,
                        counterparty_bank_bin, counterparty_account_enc, counterparty_name,
                        counterparty_account_id, occurred_at, received_at,
                        txn_type, intent_id, paired_txn_id
                    ) VALUES (
                        v_account_id, v_bank_txn_id, p_direction, p_amount, NULLIF(TRIM(p_content), ''),
                        v_cp_bin, v_cp_acct_enc, NULLIF(TRIM(p_counterparty_name), ''),
                        v_cp_account_id, p_occurred_at, NOW(),
                        v_txn_type, v_intent_id, v_paired_txn_id
                    );
                    SET p_txn_id = LAST_INSERT_ID();
                END;

                IF v_dup_insert THEN
                    SET v_existing_txn_id = NULL;
                    SELECT txn_id INTO v_existing_txn_id
                    FROM bank_transaction
                    WHERE account_id = v_account_id
                      AND bank_txn_id = v_bank_txn_id
                    LIMIT 1;

                    IF v_existing_txn_id IS NOT NULL THEN
                        SET p_result = 'DUPLICATE';
                        SET p_txn_id = v_existing_txn_id;
                        COMMIT;
                    ELSE
                        ROLLBACK;
                        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Unique constraint conflict while ingesting bank transaction';
                    END IF;
                ELSE
                    -- 8. If campaign is CLOSED or CANCELLED, still keep the bank fact and raise MONEY_AFTER_CLOSE (BR-28)
                    IF v_campaign_status IN ('CLOSED', 'CANCELLED') THEN
                        BEGIN
                            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_flag = TRUE;
                            INSERT INTO flag (campaign_id, flag_type, severity, details, status, created_at)
                            VALUES (
                                v_campaign_id,
                                'MONEY_AFTER_CLOSE',
                                'HIGH',
                                CONCAT('Bank transaction ', v_bank_txn_id, ' (', p_direction, ' ', p_amount, ' VND) arrived while campaign is ', v_campaign_status),
                                'OPEN',
                                NOW()
                            );
                        END;
                    END IF;

                    SET p_result = 'CREATED';
                    COMMIT;
                END IF;
            END IF;
    END IF;
END //
DELIMITER ;
