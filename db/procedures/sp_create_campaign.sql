-- db/procedures/sp_create_campaign.sql : create campaign + dedicated bank account atomically (BR-08, BR-09, BR-10).
-- Called by: web_user.

DROP PROCEDURE IF EXISTS sp_create_campaign;
DELIMITER //
CREATE PROCEDURE sp_create_campaign(
    IN  p_actor_user_id     BIGINT UNSIGNED,
    IN  p_owner_party_id    BIGINT UNSIGNED,
    IN  p_title             VARCHAR(200),
    IN  p_description       TEXT,
    IN  p_target_amount     DECIMAL(15,0),
    IN  p_collect_start     DATE,
    IN  p_collect_end       DATE,
    IN  p_disburse_deadline DATE,
    IN  p_bank_bin          CHAR(6),
    IN  p_account_number    VARCHAR(20),
    IN  p_holder_name       VARCHAR(150),
    OUT p_campaign_id       BIGINT UNSIGNED,
    OUT p_account_id        BIGINT UNSIGNED
)
BEGIN
    DECLARE v_actor_person_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_owner_type      VARCHAR(16) DEFAULT NULL;
    DECLARE v_org_verified_at DATETIME DEFAULT NULL;
    DECLARE v_norm_acct       VARCHAR(20);
    DECLARE v_dup_acct        BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    SET p_campaign_id = NULL;
    SET p_account_id  = NULL;

    -- 1. Validate caller & inputs
    IF NOT fn_is_active_user(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active user can create a campaign';
    END IF;
    IF p_title IS NULL OR CHAR_LENGTH(TRIM(p_title)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Campaign title is required';
    END IF;
    IF p_target_amount IS NOT NULL AND p_target_amount <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Target amount must be positive';
    END IF;
    IF p_collect_start IS NULL OR p_collect_end IS NULL OR p_disburse_deadline IS NULL
       OR p_collect_start > p_collect_end OR p_collect_end > p_disburse_deadline THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid campaign dates: collect_start <= collect_end <= disburse_deadline required';
    END IF;
    IF p_holder_name IS NULL OR CHAR_LENGTH(TRIM(p_holder_name)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bank account holder name is required';
    END IF;

    SET v_norm_acct = UPPER(TRIM(COALESCE(p_account_number, '')));
    IF NOT REGEXP_LIKE(v_norm_acct, '^[0-9A-Z]{6,20}$', 'c') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bank account number must be 6 to 20 alphanumeric characters';
    END IF;

    IF p_bank_bin IS NULL OR NOT EXISTS (SELECT 1 FROM bank WHERE bank_bin = p_bank_bin) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Bank BIN is not supported';
    END IF;

    -- 2. Verify owner eligibility (BR-08)
    SET v_actor_person_id = fn_person_party_id(p_actor_user_id);
    SELECT party_type INTO v_owner_type
    FROM party
    WHERE party_id = p_owner_party_id
    LIMIT 1;

    IF v_owner_type IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Owner party not found';
    END IF;

    IF v_owner_type = 'PERSON' THEN
        IF p_owner_party_id <> v_actor_person_id OR NOT fn_is_authorized(p_actor_user_id) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an authorized person can create a personal campaign';
        END IF;
    ELSE
        IF NOT fn_is_org_manager(p_actor_user_id, p_owner_party_id) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only a manager of this organization can create its campaign';
        END IF;
        SELECT verified_at INTO v_org_verified_at
        FROM organization
        WHERE party_id = p_owner_party_id
        LIMIT 1;
        IF v_org_verified_at IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Organization must be verified before creating a campaign';
        END IF;
    END IF;

    -- 3. Insert campaign + monitored_bank_account atomically (BR-10)
    START TRANSACTION;
        INSERT INTO campaign (
            owner_party_id, title, description, target_amount,
            collect_start, collect_end, disburse_deadline,
            status, created_by_user_id
        ) VALUES (
            p_owner_party_id, TRIM(p_title), NULLIF(TRIM(p_description), ''), p_target_amount,
            p_collect_start, p_collect_end, p_disburse_deadline,
            'DRAFT', p_actor_user_id
        );
        SET p_campaign_id = LAST_INSERT_ID();

        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_dup_acct = TRUE;
            INSERT INTO monitored_bank_account (campaign_id, bank_bin, account_number, holder_name)
            VALUES (p_campaign_id, p_bank_bin, v_norm_acct, TRIM(p_holder_name));
            SET p_account_id = LAST_INSERT_ID();
        END;

        IF v_dup_acct THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This bank account is already registered to another campaign';
        END IF;
    COMMIT;
END //
DELIMITER ;
