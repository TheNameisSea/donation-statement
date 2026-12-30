-- db/events/ev_detect_flags.sql : hourly red-flag detection (task A5, C-16).
-- Requires event_scheduler = ON (conventions.md §1). For the live demo: ALTER EVENT ev_detect_flags ON SCHEDULE EVERY 1 MINUTE;
-- The event runs in the server's global time zone, so it switches to Vietnam time first (interface-contract.md §1).
-- Re-runnable.

DROP EVENT IF EXISTS ev_detect_flags;

DELIMITER //

CREATE EVENT ev_detect_flags
ON SCHEDULE EVERY 1 HOUR
DO
BEGIN
    SET time_zone = '+07:00';
    CALL sp_detect_flags();
END //

DELIMITER ;
