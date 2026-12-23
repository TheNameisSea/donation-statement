-- db/procedures/sp_login.sql : authenticate a user by email and password (D-026, B3).
-- Called by: web_public.

DROP PROCEDURE IF EXISTS sp_login;
DELIMITER //
CREATE PROCEDURE sp_login(
    IN  p_email           VARCHAR(254),
    IN  p_password        VARCHAR(255),
    OUT p_user_id         BIGINT UNSIGNED,
    OUT p_person_party_id BIGINT UNSIGNED,
    OUT p_role            VARCHAR(16),
    OUT p_is_authorized   BOOLEAN
)
BEGIN
    DECLARE v_email         VARCHAR(254);
    DECLARE v_salt          CHAR(32);
    DECLARE v_stored_hash   CHAR(64);
    DECLARE v_status        VARCHAR(16);
    DECLARE v_computed_hash CHAR(64);
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_user_id         = NULL;
    SET p_person_party_id = NULL;
    SET p_role            = NULL;
    SET p_is_authorized   = FALSE;

    SET v_email = LOWER(TRIM(COALESCE(p_email, '')));
    IF v_email = '' OR p_password IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid email or password';
    END IF;

    SELECT user_id, person_party_id, password_salt, password_hash, role, status
      INTO p_user_id, p_person_party_id, v_salt, v_stored_hash, p_role, v_status
    FROM user_account
    WHERE email = v_email
    LIMIT 1;

    IF p_user_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid email or password';
    END IF;

    SET v_computed_hash = SHA2(CONCAT(v_salt, p_password), 256);
    IF v_computed_hash <> v_stored_hash THEN
        SET p_user_id         = NULL;
        SET p_person_party_id = NULL;
        SET p_role            = NULL;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid email or password';
    END IF;

    IF v_status <> 'ACTIVE' THEN
        SET p_user_id         = NULL;
        SET p_person_party_id = NULL;
        SET p_role            = NULL;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Account is not active';
    END IF;

    START TRANSACTION;
        UPDATE user_account
        SET last_login_at = NOW()
        WHERE user_id = p_user_id;
    COMMIT;

    SET p_is_authorized = fn_is_authorized(p_user_id);
END //
DELIMITER ;
