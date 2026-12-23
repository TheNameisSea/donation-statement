-- db/procedures/fn_helpers.sql : authorization & configuration helper functions (task B1).
-- All functions declare READS SQL DATA (required when binary logging is enabled, error 1418).
-- Re-runnable.

DROP FUNCTION IF EXISTS fn_config_int;
DROP FUNCTION IF EXISTS fn_config_decimal;
DROP FUNCTION IF EXISTS fn_is_active_user;
DROP FUNCTION IF EXISTS fn_is_admin;
DROP FUNCTION IF EXISTS fn_is_auditor;
DROP FUNCTION IF EXISTS fn_person_party_id;
DROP FUNCTION IF EXISTS fn_is_authorized;
DROP FUNCTION IF EXISTS fn_is_org_manager;
DROP FUNCTION IF EXISTS fn_can_manage_campaign;

DELIMITER //

CREATE FUNCTION fn_config_int(p_key VARCHAR(64))
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE v_val  VARCHAR(255);
    DECLARE v_type VARCHAR(16);

    SELECT config_value, value_type INTO v_val, v_type
    FROM system_config
    WHERE config_key = p_key
    LIMIT 1;

    IF v_val IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'System config key not found';
    END IF;
    IF v_type <> 'INT' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'System config key is not an INT';
    END IF;

    RETURN CAST(v_val AS SIGNED);
END //

CREATE FUNCTION fn_config_decimal(p_key VARCHAR(64))
RETURNS DECIMAL(15,4)
READS SQL DATA
BEGIN
    DECLARE v_val  VARCHAR(255);
    DECLARE v_type VARCHAR(16);

    SELECT config_value, value_type INTO v_val, v_type
    FROM system_config
    WHERE config_key = p_key
    LIMIT 1;

    IF v_val IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'System config key not found';
    END IF;
    IF v_type NOT IN ('DECIMAL', 'INT') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'System config key is not a DECIMAL';
    END IF;

    RETURN CAST(v_val AS DECIMAL(15,4));
END //

CREATE FUNCTION fn_is_active_user(p_user_id BIGINT UNSIGNED)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    IF p_user_id IS NULL THEN
        RETURN FALSE;
    END IF;
    RETURN EXISTS (
        SELECT 1
        FROM user_account
        WHERE user_id = p_user_id
          AND status = 'ACTIVE'
    );
END //

CREATE FUNCTION fn_is_admin(p_user_id BIGINT UNSIGNED)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    IF p_user_id IS NULL THEN
        RETURN FALSE;
    END IF;
    RETURN EXISTS (
        SELECT 1
        FROM user_account
        WHERE user_id = p_user_id
          AND role = 'ADMIN'
          AND status = 'ACTIVE'
    );
END //

CREATE FUNCTION fn_is_auditor(p_user_id BIGINT UNSIGNED)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    IF p_user_id IS NULL THEN
        RETURN FALSE;
    END IF;
    RETURN EXISTS (
        SELECT 1
        FROM user_account
        WHERE user_id = p_user_id
          AND role = 'AUDITOR'
          AND status = 'ACTIVE'
    );
END //

CREATE FUNCTION fn_person_party_id(p_user_id BIGINT UNSIGNED)
RETURNS BIGINT UNSIGNED
READS SQL DATA
BEGIN
    DECLARE v_person_party_id BIGINT UNSIGNED DEFAULT NULL;

    IF p_user_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT person_party_id INTO v_person_party_id
    FROM user_account
    WHERE user_id = p_user_id
    LIMIT 1;

    RETURN v_person_party_id;
END //

-- BR-06 / D-027 / D-033: authorized iff latest decided kyc_request is APPROVED.
CREATE FUNCTION fn_is_authorized(p_user_id BIGINT UNSIGNED)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    DECLARE v_person_party_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status          VARCHAR(16) DEFAULT NULL;

    IF NOT fn_is_active_user(p_user_id) THEN
        RETURN FALSE;
    END IF;

    SET v_person_party_id = fn_person_party_id(p_user_id);
    IF v_person_party_id IS NULL THEN
        RETURN FALSE;
    END IF;

    SELECT status INTO v_status
    FROM kyc_request
    WHERE person_party_id = v_person_party_id
      AND status <> 'PENDING'
    ORDER BY reviewed_at DESC, request_id DESC
    LIMIT 1;

    RETURN COALESCE(v_status = 'APPROVED', FALSE);
END //

CREATE FUNCTION fn_is_org_manager(p_user_id BIGINT UNSIGNED, p_org_party_id BIGINT UNSIGNED)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    DECLARE v_person_party_id BIGINT UNSIGNED DEFAULT NULL;

    IF p_org_party_id IS NULL OR NOT fn_is_active_user(p_user_id) THEN
        RETURN FALSE;
    END IF;

    SET v_person_party_id = fn_person_party_id(p_user_id);
    IF v_person_party_id IS NULL THEN
        RETURN FALSE;
    END IF;

    RETURN EXISTS (
        SELECT 1
        FROM org_member
        WHERE org_party_id = p_org_party_id
          AND person_party_id = v_person_party_id
          AND member_role = 'MANAGER'
    );
END //

CREATE FUNCTION fn_can_manage_campaign(p_user_id BIGINT UNSIGNED, p_campaign_id BIGINT UNSIGNED)
RETURNS BOOLEAN
READS SQL DATA
BEGIN
    DECLARE v_person_party_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_owner_party_id  BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_owner_type      VARCHAR(16) DEFAULT NULL;

    IF p_campaign_id IS NULL OR NOT fn_is_active_user(p_user_id) THEN
        RETURN FALSE;
    END IF;

    SET v_person_party_id = fn_person_party_id(p_user_id);
    IF v_person_party_id IS NULL THEN
        RETURN FALSE;
    END IF;

    SELECT c.owner_party_id, p.party_type
      INTO v_owner_party_id, v_owner_type
    FROM campaign c
    JOIN party p ON p.party_id = c.owner_party_id
    WHERE c.campaign_id = p_campaign_id
    LIMIT 1;

    IF v_owner_party_id IS NULL THEN
        RETURN FALSE;
    END IF;

    IF v_owner_type = 'PERSON' THEN
        RETURN v_owner_party_id = v_person_party_id;
    END IF;

    RETURN EXISTS (
        SELECT 1
        FROM org_member
        WHERE org_party_id = v_owner_party_id
          AND person_party_id = v_person_party_id
          AND member_role = 'MANAGER'
    );
END //

DELIMITER ;
