-- db/schema/03_campaign_request.sql : campaign proposals from not-yet-verified users (web, task C2).
-- D-040: a proposal is not a campaign; nothing public reads it and it never holds money.
-- D-042: an admin approves or rejects it; who reviewed it and when is stored and audited.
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
    reviewed_by_user_id BIGINT UNSIGNED NULL,           -- D-042: the admin who decided; NULL while PENDING
    reviewed_at DATETIME NULL,
    -- title while PENDING, else NULL => one pending proposal per user and title (C-19, same technique as flag.open_key)
    pending_title VARCHAR(200) AS (IF(status = 'PENDING', title, NULL)) STORED,
    CONSTRAINT fk_campaign_request_user FOREIGN KEY (user_id) REFERENCES user_account(user_id),
    CONSTRAINT fk_campaign_request_reviewed_by FOREIGN KEY (reviewed_by_user_id) REFERENCES user_account(user_id),
    -- PENDING <=> not reviewed; a decided proposal always names its reviewer and time
    CONSTRAINT chk_campaign_request_review CHECK (
        (status = 'PENDING') = (reviewed_by_user_id IS NULL) AND (status = 'PENDING') = (reviewed_at IS NULL)),
    CONSTRAINT chk_campaign_request_not_self CHECK (reviewed_by_user_id IS NULL OR reviewed_by_user_id <> user_id),
    CONSTRAINT chk_campaign_request_review_after CHECK (reviewed_at IS NULL OR reviewed_at >= submitted_at),
    CONSTRAINT chk_campaign_request_reject_note CHECK (status <> 'REJECTED' OR review_note IS NOT NULL),
    CONSTRAINT uq_campaign_request_pending UNIQUE (user_id, pending_title),
    CONSTRAINT chk_campaign_request_title CHECK (CHAR_LENGTH(TRIM(title)) > 0),
    CONSTRAINT chk_campaign_request_target CHECK (target_amount > 0),
    -- both set when proposed on behalf of an organization
    CONSTRAINT chk_campaign_request_org CHECK ((organization_name IS NULL) = (registration_no IS NULL)),
    CONSTRAINT chk_campaign_request_url CHECK (document_url IS NULL OR document_url LIKE 'http://%' OR document_url LIKE 'https://%')
) ENGINE = InnoDB;
