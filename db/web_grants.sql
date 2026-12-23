-- Run after db/web.sql and creation of the two web accounts.
GRANT SELECT ON donation_statement.v_web_campaigns TO 'web_public'@'localhost';
GRANT SELECT ON donation_statement.v_web_statement TO 'web_public'@'localhost';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_web_register TO 'web_public'@'localhost';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_web_login_salt TO 'web_public'@'localhost';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_web_login TO 'web_public'@'localhost';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_web_profile TO 'web_user'@'localhost';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_web_request_campaign TO 'web_user'@'localhost';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_web_my_requests TO 'web_user'@'localhost';
GRANT EXECUTE ON PROCEDURE donation_statement.sp_web_create_intent TO 'web_user'@'localhost';
