-- db/procedures/sp_resolve_flag.sql : an auditor closes an open red flag (task A5, BR-38, FR for auditors).
-- RESOLVED = the owner fixed it (e.g. explained the outflow); DISMISSED = not a real problem. A note is required.
-- The flag row is kept (flags are never deleted, trg_flag_before_delete) and the audit trigger logs the change.
-- sp_detect_flags will not raise the same type for the same target again for flag_reopen_days.
-- Called by: web_auditor. Concurrency: C-16 (locking read of the flag row; a second auditor gets 'Flag is not open').
-- Re-runnable.

DROP PROCEDURE IF EXISTS sp_resolve_flag;

DELIMITER //

CREATE PROCEDURE sp_resolve_flag(
    IN p_actor_user_id BIGINT UNSIGNED,
    IN p_flag_id       BIGINT UNSIGNED,
    IN p_status        VARCHAR(16),
    IN p_note          VARCHAR(500)
)
BEGIN
    DECLARE v_status VARCHAR(16) DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    IF NOT fn_is_auditor(p_actor_user_id) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only an active auditor can resolve flags';
    END IF;
    IF p_status IS NULL OR p_status NOT IN ('RESOLVED', 'DISMISSED') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Status must be RESOLVED or DISMISSED';
    END IF;
    IF p_note IS NULL OR CHAR_LENGTH(TRIM(p_note)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A resolution note is required';
    END IF;

    START TRANSACTION;
        SELECT status INTO v_status FROM flag WHERE flag_id = p_flag_id FOR UPDATE;
        IF v_status IS NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Flag not found';
        END IF;
        IF v_status <> 'OPEN' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Flag is not open';
        END IF;

        UPDATE flag
        SET status = p_status,
            resolved_by_user_id = p_actor_user_id,
            resolved_at = NOW(),
            resolution_note = TRIM(p_note)
        WHERE flag_id = p_flag_id;
    COMMIT;
END //

DELIMITER ;
