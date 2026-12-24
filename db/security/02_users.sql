-- db/security/02_users.sql : create least-privilege MySQL logins and attach roles (task B3, D-026).
-- NO PASSWORDS ARE COMMITTED. Pass passwords via session variables (see db/security/README.md):
--   @pw_web_public, @pw_web_user, @pw_web_auditor, @pw_web_admin, @pw_web_webhook, @pw_analyst
-- If a session variable is NULL, that account is skipped with a NOTE so db/build.sql stays runnable.
-- Re-runnable.

DROP PROCEDURE IF EXISTS tmp_provision_user;
DELIMITER //
CREATE PROCEDURE tmp_provision_user(
    IN p_user VARCHAR(32),
    IN p_host VARCHAR(64),
    IN p_role VARCHAR(32),
    IN p_pass VARCHAR(255)
)
BEGIN
    IF p_pass IS NULL OR CHAR_LENGTH(p_pass) = 0 THEN
        SELECT CONCAT('NOTE  skipped creating user ', p_user, '@', p_host, ' (password session variable not set; see db/security/README.md)') AS security_note;
    ELSE
        -- Using dynamic SQL inside this one-shot root provisioning helper only (identifiers are hardcoded below, password quoted).
        SET @sec_sql = CONCAT(
            'CREATE USER IF NOT EXISTS ', QUOTE(p_user), '@', QUOTE(p_host),
            ' IDENTIFIED BY ', QUOTE(p_pass)
        );
        PREPARE sec_stmt FROM @sec_sql;
        EXECUTE sec_stmt;
        DEALLOCATE PREPARE sec_stmt;

        SET @sec_sql = CONCAT(
            'ALTER USER ', QUOTE(p_user), '@', QUOTE(p_host),
            ' IDENTIFIED BY ', QUOTE(p_pass)
        );
        PREPARE sec_stmt FROM @sec_sql;
        EXECUTE sec_stmt;
        DEALLOCATE PREPARE sec_stmt;

        SET @sec_sql = CONCAT(
            'GRANT ', QUOTE(p_role), ' TO ', QUOTE(p_user), '@', QUOTE(p_host)
        );
        PREPARE sec_stmt FROM @sec_sql;
        EXECUTE sec_stmt;
        DEALLOCATE PREPARE sec_stmt;

        SET @sec_sql = CONCAT(
            'SET DEFAULT ROLE ALL TO ', QUOTE(p_user), '@', QUOTE(p_host)
        );
        PREPARE sec_stmt FROM @sec_sql;
        EXECUTE sec_stmt;
        DEALLOCATE PREPARE sec_stmt;

        SET @sec_sql = NULL;
    END IF;
END //
DELIMITER ;

CALL tmp_provision_user('web_public',  'localhost', 'r_public',   @pw_web_public);
CALL tmp_provision_user('web_user',    'localhost', 'r_user',     @pw_web_user);
CALL tmp_provision_user('web_auditor', 'localhost', 'r_auditor',  @pw_web_auditor);
CALL tmp_provision_user('web_admin',   'localhost', 'r_admin',    @pw_web_admin);
CALL tmp_provision_user('web_webhook', 'localhost', 'r_webhook',  @pw_web_webhook);
CALL tmp_provision_user('analyst',     'localhost', 'r_readonly', @pw_analyst);

DROP PROCEDURE IF EXISTS tmp_provision_user;
