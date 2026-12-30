-- db/schema/03_campaign_request.sql : campaign proposals from not-yet-verified users (web, task C2).
-- PROPOSED in D-040 (not yet accepted): an extra entity outside the A1 ERD. Built by Minh in the web branch, moved
-- here so it is part of the normal build and grants. Remove this file and its two procedures if D-040 is rejected.
-- Re-runnable.

DROP TABLE IF EXISTS campaign_request;
-- A proposal can be submitted before the organizer and bank account are verified.
-- Public campaign queries only read the separate campaign table.
CREATE TABLE IF NOT EXISTS campaign_request (
    request_id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id BIGINT UNSIGNED NOT NULL,
    title VARCHAR(200) NOT NULL,
    description TEXT NOT NULL,
    target_amount DECIMAL(15,0) NOT NULL,
    organization_name VARCHAR(200) NULL,
    registration_no VARCHAR(50) NULL,
    document_url VARCHAR(500) NULL,
    review_note VARCHAR(500) NULL,
    status ENUM('PENDING','APPROVED','REJECTED') NOT NULL DEFAULT 'PENDING',
    submitted_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    pending_title VARCHAR(200) AS (IF(status = 'PENDING', title, NULL)) STORED,
    CONSTRAINT fk_campaign_request_user FOREIGN KEY (user_id) REFERENCES user_account(user_id),
    CONSTRAINT uq_campaign_request_pending UNIQUE (user_id, pending_title),
    CONSTRAINT chk_campaign_request_title CHECK (CHAR_LENGTH(TRIM(title)) > 0),
    CONSTRAINT chk_campaign_request_target CHECK (target_amount > 0)
) ENGINE = InnoDB;
