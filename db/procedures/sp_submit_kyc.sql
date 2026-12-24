-- db/procedures/sp_submit_kyc.sql : submit identity verification request (BR-03, BR-04, D-029, D-033).
-- Concurrency: C-14 (UNIQUE on pending_person_id settles duplicate pending submissions via 1062).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_submit_kyc;
DELIMITER //
CREATE PROCEDURE sp_submit_kyc(
    IN  p_actor_user_id BIGINT UNSIGNED,
    IN  p_date_of_birth DATE,
    IN  p_phone         VARCHAR(20),
    IN  p_national_id   VARCHAR(32),
    IN  p_document_url  VARCHAR(500),
    OUT p_request_id    BIGINT UNSIGNED
)
BEGIN
    DECLARE v_person_party_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_id_hash         CHAR(64);
    DECLARE v_id_enc          VARBINARY(80);
    DECLARE v_phone_enc       VARBINARY(80);
    DECLARE v_dup_id          BOOLEAN DEFAULT FALSE;
    DECLARE v_dup_pending     BOOLEAN DEFAULT FALSE;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_request_id = NULL;

    -- 1. Permission check
    IF NOT fn_is_active_user(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active user can submit KYC';
    END IF;

    SET v_person_party_id = fn_person_party_id(p_actor_user_id);

    -- 2. Validate input
    IF p_national_id IS NULL OR CHAR_LENGTH(TRIM(p_national_id)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'National ID is required';
    END IF;
    IF p_document_url IS NULL OR (p_document_url NOT LIKE 'http://%' AND p_document_url NOT LIKE 'https://%') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Document URL must start with http:// or https://';
    END IF;

    SET SESSION block_encryption_mode = 'aes-256-cbc';
    SET v_id_hash   = fn_hash_id(p_national_id);
    IF v_id_hash IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'National ID is required';
    END IF;
    SET v_id_enc    = fn_encrypt(REGEXP_REPLACE(UPPER(TRIM(p_national_id)), '[[:space:]-]+', ''));
    SET v_phone_enc = IF(p_phone IS NULL OR CHAR_LENGTH(TRIM(p_phone)) = 0, NULL, fn_encrypt(TRIM(p_phone)));

    -- 3. Store encrypted identity data and create PENDING request atomically
    START TRANSACTION;
        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_id = TRUE;
            UPDATE person
            SET date_of_birth    = COALESCE(p_date_of_birth, date_of_birth),
                phone_enc        = COALESCE(v_phone_enc, phone_enc),
                national_id_enc  = v_id_enc,
                national_id_hash = v_id_hash
            WHERE party_id = v_person_party_id;
        END;

        IF v_dup_id THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This national ID is already registered to another person';
        END IF;

        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_pending = TRUE;
            INSERT INTO kyc_request (person_party_id, document_url, submitted_at, status)
            VALUES (v_person_party_id, TRIM(p_document_url), NOW(), 'PENDING');
            SET p_request_id = LAST_INSERT_ID();
        END;

        IF v_dup_pending THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You already have a pending KYC request';
        END IF;
    COMMIT;
END //
DELIMITER ;
