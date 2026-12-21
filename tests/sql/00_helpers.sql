-- tests/sql/00_helpers.sql : tiny test framework (conventions.md §4). Re-runnable.
-- Output: one row per test, "PASS  <name>" or "FAIL  <name> ...". Any FAIL = PR not ready.

DROP PROCEDURE IF EXISTS t_assert;
DROP PROCEDURE IF EXISTS t_expect_error;
DROP PROCEDURE IF EXISTS t_expect_errno;
DROP PROCEDURE IF EXISTS t_expect_ok;

DELIMITER //

CREATE PROCEDURE t_assert(IN p_test VARCHAR(255), IN p_ok BOOLEAN)
BEGIN
    SELECT IF(p_ok, CONCAT('PASS  ', p_test), CONCAT('FAIL  ', p_test)) AS result;
END //

-- Passes if p_sql raises any error. Beware: a typo is an error too; prefer t_expect_errno.
CREATE PROCEDURE t_expect_error(IN p_test VARCHAR(255), IN p_sql TEXT)
BEGIN
    DECLARE v_failed BOOLEAN DEFAULT FALSE;
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION, SQLWARNING SET v_failed = TRUE;
    SET @t_sql = p_sql;
    PREPARE t_stmt FROM @t_sql;
    EXECUTE t_stmt;
    DEALLOCATE PREPARE t_stmt;
    CALL t_assert(p_test, v_failed);
END //

-- Passes only if p_sql fails with MySQL error number p_errno, e.g.
--   3819 CHECK violated · 1062 duplicate key · 1452 FK child has no parent
--   1451 FK parent still referenced · 1048 NOT NULL · 1265 bad ENUM value (strict mode)
CREATE PROCEDURE t_expect_errno(IN p_test VARCHAR(255), IN p_errno INT, IN p_sql TEXT)
BEGIN
    DECLARE v_errno INT DEFAULT 0;
    DECLARE v_msg TEXT DEFAULT '';
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION, SQLWARNING
        GET DIAGNOSTICS CONDITION 1 v_errno = MYSQL_ERRNO, v_msg = MESSAGE_TEXT;
    SET @t_sql = p_sql;
    PREPARE t_stmt FROM @t_sql;
    EXECUTE t_stmt;
    DEALLOCATE PREPARE t_stmt;
    IF v_errno = p_errno THEN
        CALL t_assert(p_test, TRUE);
    ELSEIF v_errno = 0 THEN
        SELECT CONCAT('FAIL  ', p_test, '  (no error, expected ', p_errno, ')') AS result;
    ELSE
        SELECT CONCAT('FAIL  ', p_test, '  (got ', v_errno, ': ', v_msg, ')') AS result;
    END IF;
END //

-- Passes if p_sql runs without error (positive cases).
CREATE PROCEDURE t_expect_ok(IN p_test VARCHAR(255), IN p_sql TEXT)
BEGIN
    DECLARE v_errno INT DEFAULT 0;
    DECLARE v_msg TEXT DEFAULT '';
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION, SQLWARNING
        GET DIAGNOSTICS CONDITION 1 v_errno = MYSQL_ERRNO, v_msg = MESSAGE_TEXT;
    SET @t_sql = p_sql;
    PREPARE t_stmt FROM @t_sql;
    EXECUTE t_stmt;
    DEALLOCATE PREPARE t_stmt;
    IF v_errno = 0 THEN
        CALL t_assert(p_test, TRUE);
    ELSE
        SELECT CONCAT('FAIL  ', p_test, '  (', v_errno, ': ', v_msg, ')') AS result;
    END IF;
END //

DELIMITER ;
