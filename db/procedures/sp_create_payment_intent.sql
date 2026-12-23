-- db/procedures/sp_create_payment_intent.sql : create a donation intent with unique ref code (BR-19, BR-20).
-- Concurrency: C-08 (UNIQUE on ref_code; retries up to 5 times on 1062 collision).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_create_payment_intent;
DELIMITER //
CREATE PROCEDURE sp_create_payment_intent(
    IN  p_actor_user_id BIGINT UNSIGNED,
    IN  p_campaign_id   BIGINT UNSIGNED,
    IN  p_amount        DECIMAL(15,0),
    IN  p_is_anonymous  BOOLEAN,
    OUT p_intent_id     BIGINT UNSIGNED,
    OUT p_ref_code      CHAR(10),
    OUT p_expires_at    DATETIME
)
BEGIN
    DECLARE v_status       VARCHAR(16) DEFAULT NULL;
    DECLARE v_start        DATE DEFAULT NULL;
    DECLARE v_end          DATE DEFAULT NULL;
    DECLARE v_ttl_minutes  INT;
    DECLARE v_attempt      INT DEFAULT 0;
    DECLARE v_inserted     BOOLEAN DEFAULT FALSE;
    DECLARE v_dup_ref      BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_intent_id  = NULL;
    SET p_ref_code   = NULL;
    SET p_expires_at = NULL;

    -- 1. Validate caller & inputs (BR-19)
    IF NOT fn_is_active_user(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active user can create a payment intent';
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Amount must be positive';
    END IF;

    SELECT status, collect_start, collect_end
      INTO v_status, v_start, v_end
    FROM campaign
    WHERE campaign_id = p_campaign_id
    LIMIT 1;

    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign not found';
    END IF;
    IF v_status <> 'ACTIVE' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign is not accepting donations';
    END IF;
    IF CURDATE() < v_start OR CURDATE() > v_end THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign collection period is not open';
    END IF;

    SET v_ttl_minutes = fn_config_int('intent_ttl_minutes');
    SET p_expires_at  = NOW() + INTERVAL v_ttl_minutes MINUTE;

    -- 2. Generate unique ref code with retry on collision (C-08)
    START TRANSACTION;
        retry_loop: WHILE v_attempt < 5 AND NOT v_inserted DO
            SET v_attempt = v_attempt + 1;
            SET p_ref_code = CONCAT('DN', UPPER(HEX(RANDOM_BYTES(4))));
            SET v_dup_ref = FALSE;

            BEGIN
                DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_ref = TRUE;
                INSERT INTO payment_intent (
                    ref_code, campaign_id, donor_user_id, expected_amount, is_anonymous, created_at, expires_at
                ) VALUES (
                    p_ref_code, p_campaign_id, p_actor_user_id, p_amount, COALESCE(p_is_anonymous, FALSE), NOW(), p_expires_at
                );
                SET p_intent_id = LAST_INSERT_ID();
            END;

            IF NOT v_dup_ref THEN
                SET v_inserted = TRUE;
            END IF;
        END WHILE retry_loop;

        IF NOT v_inserted THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Could not generate a unique reference code; please try again';
        END IF;
    COMMIT;
END //
DELIMITER ;
