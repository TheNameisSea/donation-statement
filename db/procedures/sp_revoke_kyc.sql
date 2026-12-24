-- db/procedures/sp_revoke_kyc.sql : admin revokes an approved KYC request (BR-05, BR-06, D-033).
-- Concurrency: C-13 (locks kyc_request row FOR UPDATE).
-- Called by: web_admin.

DROP PROCEDURE IF EXISTS sp_revoke_kyc;
DELIMITER //
CREATE PROCEDURE sp_revoke_kyc(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_request_id    BIGINT UNSIGNED,
    IN p_review_note   VARCHAR(500)
)
BEGIN
    DECLARE v_person_party_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_status          VARCHAR(16) DEFAULT NULL;
    DECLARE v_actor_person_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    -- 1. Permission check
    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active admin can revoke KYC requests';
    END IF;

    -- 2. Validate input
    IF p_review_note IS NULL OR CHAR_LENGTH(TRIM(p_review_note)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A reason is required when revoking KYC';
    END IF;

    SET v_actor_person_id = fn_person_party_id(p_actor_user_id);

    -- 3. Lock and revoke atomically (C-13)
    START TRANSACTION;
        SELECT person_party_id, status
          INTO v_person_party_id, v_status
        FROM kyc_request
        WHERE request_id = p_request_id
        FOR UPDATE;

        IF v_person_party_id IS NULL THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'KYC request not found';
        END IF;
        IF v_person_party_id = v_actor_person_id THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Admins cannot revoke their own KYC request';
        END IF;
        IF v_status <> 'APPROVED' THEN
            ROLLBACK;
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only approved KYC requests can be revoked';
        END IF;

        UPDATE kyc_request
        SET status              = 'REVOKED',
            reviewed_by_user_id = p_actor_user_id,
            reviewed_at         = NOW(),
            review_note         = TRIM(p_review_note)
        WHERE request_id = p_request_id;
    COMMIT;
END //
DELIMITER ;
