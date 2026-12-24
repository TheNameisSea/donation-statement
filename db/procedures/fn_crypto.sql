-- db/procedures/fn_crypto.sql : encryption & keyed-hash helpers (D-029, B1/B3).
-- Requires session settings:
--   SET SESSION block_encryption_mode = 'aes-256-cbc';
--   SET @aes_key     = UNHEX(SHA2('<AES_KEY>', 256));
--   SET @hash_pepper = '<ID_HASH_PEPPER>';
-- Re-runnable.

DROP FUNCTION IF EXISTS fn_encrypt;
DROP FUNCTION IF EXISTS fn_decrypt;
DROP FUNCTION IF EXISTS fn_hash_id;

DELIMITER //

CREATE FUNCTION fn_encrypt(p_plaintext VARCHAR(63))
RETURNS VARBINARY(80)
NOT DETERMINISTIC
NO SQL
BEGIN
    DECLARE v_iv VARBINARY(16);

    IF p_plaintext IS NULL THEN
        RETURN NULL;
    END IF;
    IF @aes_key IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Encryption key (@aes_key) is not set';
    END IF;
    IF OCTET_LENGTH(p_plaintext) > 63 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Value exceeds maximum encrypted length (63 bytes)';
    END IF;

    SET v_iv = RANDOM_BYTES(16);
    RETURN CONCAT(v_iv, AES_ENCRYPT(p_plaintext, @aes_key, v_iv));
END //

CREATE FUNCTION fn_decrypt(p_ciphertext VARBINARY(80))
RETURNS VARCHAR(63)
NOT DETERMINISTIC
NO SQL
BEGIN
    IF p_ciphertext IS NULL THEN
        RETURN NULL;
    END IF;
    IF @aes_key IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Encryption key (@aes_key) is not set';
    END IF;

    RETURN CAST(AES_DECRYPT(SUBSTRING(p_ciphertext, 17), @aes_key, SUBSTRING(p_ciphertext, 1, 16)) AS CHAR(63));
END //

CREATE FUNCTION fn_hash_id(p_national_id VARCHAR(32))
RETURNS CHAR(64)
NOT DETERMINISTIC
NO SQL
BEGIN
    DECLARE v_normalized VARCHAR(32);

    IF p_national_id IS NULL THEN
        RETURN NULL;
    END IF;
    IF @hash_pepper IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Hash pepper (@hash_pepper) is not set';
    END IF;

    SET v_normalized = REGEXP_REPLACE(UPPER(TRIM(p_national_id)), '[[:space:]-]+', '');
    IF v_normalized = '' THEN
        RETURN NULL;
    END IF;

    RETURN SHA2(CONCAT(@hash_pepper, v_normalized), 256);
END //

DELIMITER ;
