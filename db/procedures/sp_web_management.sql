-- Dashboard reads return only the signed-in person's memberships and campaigns.
DROP PROCEDURE IF EXISTS sp_my_workspace;
DROP PROCEDURE IF EXISTS sp_review_campaign_request;
DROP PROCEDURE IF EXISTS sp_reject_verification;
DROP PROCEDURE IF EXISTS sp_update_organization;

DELIMITER //
CREATE PROCEDURE sp_my_workspace(IN p_actor_user_id BIGINT UNSIGNED)
READS SQL DATA
BEGIN
    IF NOT fn_is_active_user(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'SESSION_EXPIRED';
    END IF;

    SELECT request_id, status, submitted_at, reviewed_at, review_note
    FROM kyc_request WHERE person_party_id = fn_person_party_id(p_actor_user_id)
    ORDER BY request_id DESC;

    SELECT o.*, mine.member_role AS my_role,
           IF(mine.member_role = 'MANAGER', org.rejection_reason, NULL) AS rejection_reason
    FROM v_organization_list o
    JOIN organization org ON org.party_id = o.org_party_id
    JOIN org_member mine ON mine.org_party_id = o.org_party_id
    WHERE mine.person_party_id = fn_person_party_id(p_actor_user_id)
    ORDER BY o.org_party_id;

    SELECT m.org_party_id, m.person_party_id, p.display_name, m.member_role
    FROM org_member m JOIN party p ON p.party_id = m.person_party_id
    JOIN org_member mine ON mine.org_party_id = m.org_party_id
    WHERE mine.person_party_id = fn_person_party_id(p_actor_user_id)
    ORDER BY m.org_party_id, m.member_role = 'MANAGER' DESC, m.person_party_id;

    SELECT b.*, a.rejection_reason FROM v_campaign_balance b
    JOIN monitored_bank_account a ON a.account_id = b.account_id
    WHERE fn_can_manage_campaign(p_actor_user_id, b.campaign_id)
    ORDER BY b.campaign_id DESC;
END //

CREATE PROCEDURE sp_review_campaign_request(
    IN p_actor_user_id BIGINT UNSIGNED, IN p_request_id BIGINT UNSIGNED, IN p_decision VARCHAR(16),
    IN p_review_note VARCHAR(500)
)
BEGIN
    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only admins can review proposals';
    END IF;
    IF p_decision IS NULL OR p_decision NOT IN ('APPROVED','REJECTED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid proposal decision';
    END IF;
    IF p_decision = 'REJECTED' AND NULLIF(TRIM(p_review_note), '') IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A rejection reason is required';
    END IF;
    SET @app_user_id = p_actor_user_id;
    -- C-18: one UPDATE guarded by status = 'PENDING'. If two admins decide at once, the second waits on the row
    -- lock, then re-reads the committed row (no longer PENDING), changes 0 rows and gets the error below.
    UPDATE campaign_request
    SET status = p_decision, review_note = NULLIF(TRIM(p_review_note), ''),
        reviewed_by_user_id = p_actor_user_id, reviewed_at = NOW()
    WHERE request_id = p_request_id AND status = 'PENDING' AND user_id <> p_actor_user_id;
    IF ROW_COUNT() <> 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only another user’s pending proposal can be reviewed';
    END IF;
END //

CREATE PROCEDURE sp_reject_verification(
    IN p_actor_user_id BIGINT UNSIGNED, IN p_kind VARCHAR(16),
    IN p_target_id BIGINT UNSIGNED, IN p_review_note VARCHAR(500)
)
BEGIN
    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only admins can reject verification';
    END IF;
    IF NULLIF(TRIM(p_review_note), '') IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A rejection reason is required';
    END IF;
    SET @app_user_id = p_actor_user_id;
    -- C-20: guarded UPDATE (still unverified, not yet rejected); a verify that commits first makes this change 0 rows.
    IF p_kind = 'BANK' THEN
        UPDATE monitored_bank_account SET rejection_reason = TRIM(p_review_note)
        WHERE account_id = p_target_id AND verified_at IS NULL AND rejection_reason IS NULL;
    ELSEIF p_kind = 'ORGANIZATION' THEN
        UPDATE organization SET rejection_reason = TRIM(p_review_note)
        WHERE party_id = p_target_id AND verified_at IS NULL AND rejection_reason IS NULL;
    ELSE
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid verification type';
    END IF;
    IF ROW_COUNT() <> 1 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Verification is no longer pending';
    END IF;
END //

-- Editors can change contact details. The verified identity remains tied to the registration.
CREATE PROCEDURE sp_update_organization(
    IN p_actor_user_id BIGINT UNSIGNED, IN p_org_party_id BIGINT UNSIGNED,
    IN p_address VARCHAR(300), IN p_contact_email VARCHAR(254)
)
BEGIN
    IF NOT fn_is_org_manager(p_actor_user_id, p_org_party_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only a manager can update this organization';
    END IF;
    IF p_contact_email IS NOT NULL AND p_contact_email NOT LIKE '_%@_%._%' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid contact email';
    END IF;
    UPDATE organization SET address = p_address, contact_email = p_contact_email
    WHERE party_id = p_org_party_id;
END //
DELIMITER ;
