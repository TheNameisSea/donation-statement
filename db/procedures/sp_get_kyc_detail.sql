-- db/procedures/sp_get_kyc_detail.sql : admin-only decrypted KYC identity view (BR-41, D-029, FR-X01).
-- This is the ONLY procedure that decrypts national_id_enc and phone_enc.
-- Called by: web_admin ONLY.

DROP PROCEDURE IF EXISTS sp_get_kyc_detail;
DELIMITER //
CREATE PROCEDURE sp_get_kyc_detail(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_request_id    BIGINT UNSIGNED
)
BEGIN
    DECLARE v_exists BIGINT UNSIGNED DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    IF NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active admin can view decrypted KYC details';
    END IF;

    SELECT request_id INTO v_exists
    FROM kyc_request
    WHERE request_id = p_request_id
    LIMIT 1;

    IF v_exists IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'KYC request not found';
    END IF;

    SET SESSION block_encryption_mode = 'aes-256-cbc';

    SELECT k.request_id,
           k.person_party_id,
           p.full_name,
           p.date_of_birth,
           fn_decrypt(p.phone_enc)       AS phone,
           fn_decrypt(p.national_id_enc) AS national_id,
           k.document_url,
           k.status,
           k.submitted_at,
           k.reviewed_by_user_id,
           k.reviewed_at,
           k.review_note
    FROM kyc_request k
    JOIN person p ON p.party_id = k.person_party_id
    WHERE k.request_id = p_request_id;
END //
DELIMITER ;
