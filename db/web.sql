-- Public read models, accounts, campaign requests and donations for the Flask demo.
-- Apply to an existing donation_statement schema without reloading seed data.
SET NAMES utf8mb4;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_web_campaigns AS
SELECT c.campaign_id, c.title, c.description, c.status, c.target_amount,
       c.collect_start, c.collect_end, p.display_name AS owner,
       (c.status IN ('ACTIVE', 'CLOSED') AND c.collect_start <= CURDATE()) AS has_opened,
       (c.status = 'ACTIVE' AND CURDATE() BETWEEN c.collect_start AND c.collect_end) AS collecting,
       COALESCE(t.incoming, 0) AS incoming, COALESCE(t.outgoing, 0) AS outgoing,
       COALESCE(t.donations, 0) AS donations
FROM campaign c
JOIN party p ON p.party_id = c.owner_party_id
JOIN monitored_bank_account a ON a.campaign_id = c.campaign_id
LEFT JOIN (
    SELECT account_id,
           SUM(IF(direction = 'IN', amount, 0)) AS incoming,
           SUM(IF(direction = 'OUT', amount, 0)) AS outgoing,
           SUM(IF(txn_type IN ('DONATION', 'ANONYMOUS_IN'), amount, 0)) AS donations
    FROM bank_transaction
    GROUP BY account_id
) t ON t.account_id = a.account_id
WHERE c.status <> 'DRAFT' AND a.verified_at IS NOT NULL;

CREATE OR REPLACE SQL SECURITY DEFINER VIEW v_web_statement AS
SELECT a.campaign_id, t.txn_id, t.occurred_at, t.direction, t.txn_type, t.amount,
       CASE WHEN t.txn_type = 'DONATION' AND i.is_anonymous = 0 THEN p.display_name
            WHEN t.txn_type IN ('DONATION', 'ANONYMOUS_IN') THEN 'Anonymous'
       END AS donor
FROM bank_transaction t
JOIN monitored_bank_account a ON a.account_id = t.account_id
JOIN campaign c ON c.campaign_id = a.campaign_id
LEFT JOIN payment_intent i ON i.intent_id = t.intent_id
LEFT JOIN user_account u ON u.user_id = i.donor_user_id
LEFT JOIN party p ON p.party_id = u.person_party_id
WHERE c.status <> 'DRAFT' AND a.verified_at IS NOT NULL;

-- A proposal can be submitted before the organizer and bank account are verified.
-- Public campaign queries only read the separate campaign table.
CREATE TABLE IF NOT EXISTS campaign_request (
    request_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id BIGINT UNSIGNED NOT NULL,
    title VARCHAR(200) NOT NULL,
    description TEXT NOT NULL,
    target_amount DECIMAL(15,0) NOT NULL,
    organization_name VARCHAR(200) NULL,
    registration_no VARCHAR(50) NULL,
    document_url VARCHAR(500) NULL,
    status ENUM('PENDING','APPROVED','REJECTED') NOT NULL DEFAULT 'PENDING',
    submitted_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    pending_title VARCHAR(200) AS (IF(status = 'PENDING', title, NULL)) STORED,
    CONSTRAINT fk_campaign_request_user FOREIGN KEY (user_id) REFERENCES user_account(user_id),
    CONSTRAINT uq_campaign_request_pending UNIQUE (user_id, pending_title),
    CONSTRAINT chk_campaign_request_title CHECK (CHAR_LENGTH(TRIM(title)) > 0),
    CONSTRAINT chk_campaign_request_target CHECK (target_amount > 0)
) ENGINE = InnoDB;

DROP PROCEDURE IF EXISTS sp_web_register;
DROP PROCEDURE IF EXISTS sp_web_login_salt;
DROP PROCEDURE IF EXISTS sp_web_login;
DROP PROCEDURE IF EXISTS sp_web_profile;
DROP PROCEDURE IF EXISTS sp_web_request_campaign;
DROP PROCEDURE IF EXISTS sp_web_my_requests;
DELIMITER //
CREATE PROCEDURE sp_web_register(
    IN p_name VARCHAR(150), IN p_email VARCHAR(254),
    IN p_salt CHAR(32), IN p_hash CHAR(64)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_party BIGINT UNSIGNED;
    DECLARE v_user BIGINT UNSIGNED;
    DECLARE EXIT HANDLER FOR 1062
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'EMAIL_TAKEN';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
    INSERT INTO party (party_type, display_name) VALUES ('PERSON', p_name);
    SET v_party = LAST_INSERT_ID();
    INSERT INTO person (party_id, full_name) VALUES (v_party, p_name);
    INSERT INTO user_account (person_party_id, email, password_salt, password_hash, last_login_at)
    VALUES (v_party, p_email, p_salt, p_hash, NOW());
    SET v_user = LAST_INSERT_ID();
    COMMIT;
    SELECT v_user AS id, p_name AS name, p_email AS email, 'USER' AS role;
END //

CREATE PROCEDURE sp_web_login_salt(IN p_email VARCHAR(254))
SQL SECURITY DEFINER
BEGIN
    SELECT password_salt AS salt FROM user_account WHERE email = p_email;
END //

CREATE PROCEDURE sp_web_login(IN p_email VARCHAR(254), IN p_hash CHAR(64))
SQL SECURITY DEFINER
BEGIN
    DECLARE v_user BIGINT UNSIGNED;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;
    START TRANSACTION;
    SELECT user_id INTO v_user FROM user_account
    WHERE email = p_email AND password_hash = p_hash AND status = 'ACTIVE' FOR UPDATE;
    IF v_user IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'LOGIN_FAILED';
    END IF;
    SET @app_user_id = v_user;
    UPDATE user_account SET last_login_at = NOW() WHERE user_id = v_user;
    COMMIT;
    SELECT u.user_id AS id, p.display_name AS name, u.email, u.role
    FROM user_account u JOIN party p ON p.party_id = u.person_party_id
    WHERE u.user_id = v_user AND u.status = 'ACTIVE';
END //

CREATE PROCEDURE sp_web_profile(IN p_actor_user_id BIGINT UNSIGNED)
SQL SECURITY DEFINER
BEGIN
    SELECT u.user_id AS id, p.display_name AS name, u.email, u.role
    FROM user_account u JOIN party p ON p.party_id = u.person_party_id
    WHERE u.user_id = p_actor_user_id AND u.status = 'ACTIVE';
END //

CREATE PROCEDURE sp_web_request_campaign(
    IN p_actor_user_id BIGINT UNSIGNED, IN p_title VARCHAR(200), IN p_description TEXT,
    IN p_target DECIMAL(15,0), IN p_organization VARCHAR(200),
    IN p_registration VARCHAR(50), IN p_document VARCHAR(500)
)
SQL SECURITY DEFINER
BEGIN
    DECLARE EXIT HANDLER FOR 1062
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'REQUEST_PENDING';
    SET @app_user_id = p_actor_user_id;
    INSERT INTO campaign_request (user_id, title, description, target_amount,
                                  organization_name, registration_no, document_url)
    SELECT user_id, p_title, p_description, p_target, p_organization, p_registration, p_document
    FROM user_account WHERE user_id = p_actor_user_id AND status = 'ACTIVE';
    IF ROW_COUNT() = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SESSION_EXPIRED';
    END IF;
    SELECT LAST_INSERT_ID() AS id;
END //

CREATE PROCEDURE sp_web_my_requests(IN p_actor_user_id BIGINT UNSIGNED)
SQL SECURITY DEFINER
BEGIN
    SELECT r.request_id AS id, r.title, r.target_amount AS target, r.status,
           DATE_FORMAT(r.submitted_at, '%d/%m/%Y %H:%i') AS submitted
    FROM campaign_request r JOIN user_account u ON u.user_id = r.user_id
    WHERE r.user_id = p_actor_user_id AND u.status = 'ACTIVE'
    ORDER BY r.request_id DESC;
END //
DELIMITER ;

-- Only a bank event can turn an intent into a confirmed donation.
DROP PROCEDURE IF EXISTS sp_web_create_intent;
DELIMITER //
CREATE PROCEDURE sp_web_create_intent(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_campaign_id BIGINT UNSIGNED, IN p_amount DECIMAL(15,0), IN p_anonymous BOOLEAN
)
SQL SECURITY DEFINER
BEGIN
    DECLARE v_user BIGINT UNSIGNED;
    DECLARE v_campaign BIGINT UNSIGNED;
    DECLARE v_minutes INT;
    DECLARE v_ref CHAR(10);
    DECLARE v_expires DATETIME;
    DECLARE v_collision BOOLEAN;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;
    SELECT user_id INTO v_user FROM user_account
    WHERE user_id = p_actor_user_id AND status = 'ACTIVE' AND role = 'USER'
    FOR SHARE;
    IF v_user IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'DONOR_REQUIRED';
    END IF;
    SET @app_user_id = v_user;
    SELECT c.campaign_id INTO v_campaign
    FROM campaign c JOIN monitored_bank_account a ON a.campaign_id = c.campaign_id
    WHERE c.campaign_id = p_campaign_id AND c.status = 'ACTIVE'
      AND a.verified_at IS NOT NULL AND CURDATE() BETWEEN c.collect_start AND c.collect_end
    FOR SHARE;
    IF v_campaign IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'This campaign is currently closed to donations.';
    END IF;
    SELECT CAST(config_value AS SIGNED) INTO v_minutes FROM system_config
    WHERE config_key = 'intent_ttl_minutes';
    IF v_minutes IS NULL OR v_minutes < 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Donation requests are temporarily unavailable.';
    END IF;
    SET v_expires = NOW() + INTERVAL v_minutes MINUTE;
    REPEAT
        BEGIN
            DECLARE CONTINUE HANDLER FOR 1062 SET v_collision = TRUE;
            SET v_collision = FALSE;
            SET v_ref = CONCAT('DN', HEX(RANDOM_BYTES(4)));
            INSERT INTO payment_intent (ref_code, campaign_id, donor_user_id, expected_amount,
                                        is_anonymous, expires_at)
            VALUES (v_ref, v_campaign, v_user, p_amount, p_anonymous, v_expires);
        END;
    UNTIL NOT v_collision END REPEAT;
    COMMIT;
    SELECT v_ref AS ref_code, DATE_FORMAT(v_expires, '%d/%m/%Y %H:%i:%s') AS expires_at;
END //
DELIMITER ;
