-- db/procedures/sp_register_user.sql : register a new person + user account (BR-01, BR-02, BR-44).
-- Concurrency: C-15 (UNIQUE on email settles concurrent sign-ups via 1062 handler).
-- Called by: web_public.

DROP PROCEDURE IF EXISTS sp_register_user;
DELIMITER //
CREATE PROCEDURE sp_register_user(
    IN  p_full_name    VARCHAR(150),
    IN  p_display_name VARCHAR(150),
    IN  p_email        VARCHAR(254),
    IN  p_password     VARCHAR(255),
    OUT p_user_id      BIGINT UNSIGNED,
    OUT p_party_id     BIGINT UNSIGNED
)
BEGIN
    DECLARE v_email        VARCHAR(254);
    DECLARE v_display_name VARCHAR(150);
    DECLARE v_salt         CHAR(32);
    DECLARE v_hash         CHAR(64);
    DECLARE v_dup_email    BOOLEAN DEFAULT FALSE;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_user_id  = NULL;
    SET p_party_id = NULL;

    -- 1. Validate input
    IF p_full_name IS NULL OR CHAR_LENGTH(TRIM(p_full_name)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Full name is required';
    END IF;

    SET v_email = LOWER(TRIM(COALESCE(p_email, '')));
    IF v_email = '' OR v_email NOT LIKE '_%@_%._%' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Valid email address is required';
    END IF;

    IF p_password IS NULL OR CHAR_LENGTH(p_password) < 8 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Password must be at least 8 characters';
    END IF;

    SET v_display_name = IF(p_display_name IS NULL OR CHAR_LENGTH(TRIM(p_display_name)) = 0,
                            TRIM(p_full_name), TRIM(p_display_name));

    SET v_salt = HEX(RANDOM_BYTES(16));
    SET v_hash = SHA2(CONCAT(v_salt, p_password), 256);

    -- 2. Create party + person + user_account atomically (BR-44)
    START TRANSACTION;
        INSERT INTO party (party_type, display_name)
        VALUES ('PERSON', v_display_name);
        SET p_party_id = LAST_INSERT_ID();

        INSERT INTO person (party_id, party_type, full_name)
        VALUES (p_party_id, 'PERSON', TRIM(p_full_name));

        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_email = TRUE;
            INSERT INTO user_account (person_party_id, email, password_salt, password_hash, role, status)
            VALUES (p_party_id, v_email, v_salt, v_hash, 'USER', 'ACTIVE');
            SET p_user_id = LAST_INSERT_ID();
        END;

        IF v_dup_email THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Email is already registered';
        END IF;
    COMMIT;
END //
DELIMITER ;
