-- db/procedures/sp_get_intent_status.sql : poll a payment intent's derived status (D-035, FR-D03).
-- Allowed for: the donor who created the intent, managers of its campaign, auditors, or admins.
-- Called by: web_user, web_auditor, web_admin.

DROP PROCEDURE IF EXISTS sp_get_intent_status;
DELIMITER //
CREATE PROCEDURE sp_get_intent_status(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_intent_id     BIGINT UNSIGNED
)
BEGIN
    DECLARE v_donor_user_id BIGINT UNSIGNED DEFAULT NULL;
    DECLARE v_campaign_id   BIGINT UNSIGNED DEFAULT NULL;
    DECLARE CONTINUE HANDLER FOR NOT FOUND BEGIN END;

    SELECT donor_user_id, campaign_id
      INTO v_donor_user_id, v_campaign_id
    FROM payment_intent
    WHERE intent_id = p_intent_id
    LIMIT 1;

    IF v_donor_user_id IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Payment intent not found';
    END IF;

    IF p_actor_user_id <> v_donor_user_id
       AND NOT fn_can_manage_campaign(p_actor_user_id, v_campaign_id)
       AND NOT fn_is_auditor(p_actor_user_id)
       AND NOT fn_is_admin(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'You are not allowed to view this payment intent';
    END IF;

    SELECT pi.intent_id,
           pi.ref_code,
           pi.campaign_id,
           c.title AS campaign_title,
           pi.expected_amount,
           pi.is_anonymous,
           pi.created_at,
           pi.expires_at,
           CASE
               WHEN bt.txn_id IS NOT NULL THEN 'MATCHED'
               WHEN pi.expires_at < NOW() THEN 'EXPIRED'
               ELSE 'PENDING'
           END AS derived_status,
           bt.txn_id,
           bt.amount AS confirmed_amount,
           bt.occurred_at AS confirmed_at
    FROM payment_intent pi
    JOIN campaign c ON c.campaign_id = pi.campaign_id
    LEFT JOIN bank_transaction bt ON bt.intent_id = pi.intent_id
    WHERE pi.intent_id = p_intent_id;
END //
DELIMITER ;
