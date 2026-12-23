-- db/procedures/sp_create_organization.sql : authorized person creates an org and becomes first manager (BR-06, BR-44, FR-M01).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_create_organization;
DELIMITER //
CREATE PROCEDURE sp_create_organization(
    IN  p_actor_user_id BIGINT UNSIGNED,
    IN  p_legal_name    VARCHAR(200),
    IN  p_registration_no VARCHAR(50),
    IN  p_address       VARCHAR(300),
    IN  p_contact_email VARCHAR(254),
    OUT p_org_party_id  BIGINT UNSIGNED
)
BEGIN
    DECLARE v_person_party_id BIGINT UNSIGNED;
    DECLARE v_email           VARCHAR(254);
    DECLARE v_dup_reg         BOOLEAN DEFAULT FALSE;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_org_party_id = NULL;

    -- 1. Permission check
    IF NOT fn_is_authorized(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an authorized person can create an organization';
    END IF;

    -- 2. Validate input
    IF p_legal_name IS NULL OR CHAR_LENGTH(TRIM(p_legal_name)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Legal name is required';
    END IF;
    IF p_registration_no IS NULL OR CHAR_LENGTH(TRIM(p_registration_no)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Registration number is required';
    END IF;

    SET v_email = NULLIF(LOWER(TRIM(COALESCE(p_contact_email, ''))), '');
    IF v_email IS NOT NULL AND v_email NOT LIKE '_%@_%._%' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid contact email';
    END IF;

    SET v_person_party_id = fn_person_party_id(p_actor_user_id);

    -- 3. Create party + organization + initial MANAGER atomically
    START TRANSACTION;
        INSERT INTO party (party_type, display_name)
        VALUES ('ORGANIZATION', LEFT(TRIM(p_legal_name), 150));
        SET p_org_party_id = LAST_INSERT_ID();

        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_reg = TRUE;
            INSERT INTO organization (party_id, party_type, legal_name, registration_no, address, contact_email, created_by_user_id)
            VALUES (p_org_party_id, 'ORGANIZATION', TRIM(p_legal_name), TRIM(p_registration_no),
                    NULLIF(TRIM(p_address), ''), v_email, p_actor_user_id);
        END;

        IF v_dup_reg THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Registration number already exists';
        END IF;

        INSERT INTO org_member (org_party_id, person_party_id, member_role)
        VALUES (p_org_party_id, v_person_party_id, 'MANAGER');
    COMMIT;
END //
DELIMITER ;
