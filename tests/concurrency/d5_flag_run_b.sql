-- Demo 5, session B: the next scheduled run starts while A is still running; it must skip, not double-raise (C-16).
DO SLEEP(0.5);
SET time_zone = '+07:00';
CALL sp_detect_flags();
