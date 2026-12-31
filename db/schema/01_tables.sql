-- db/schema/01_tables.sql : core tables (task A3)
-- Source of truth: docs/design/data-dictionary.md (columns), erd.dbml (diagram), requirements.md (BR-xx).
-- Parents are created before children. Every constraint is named (conventions.md §2).
-- Re-runnable: drops all tables first. Rules that need other tables or NOW() are B's triggers/procedures.
-- All FKs use the default referential action (RESTRICT): nothing is ever cascade-deleted,
-- which also lets us put CHECKs on FK columns (MySQL forbids that only with CASCADE / SET NULL).

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS audit_log, system_config, flag, evidence, outflow_allocation, bank_transaction,
    payment_intent, budget_revision, project, monitored_bank_account, bank, campaign_period_history,
    campaign, org_member, kyc_request, organization, user_account, person, party;
SET FOREIGN_KEY_CHECKS = 1;

-- ───────────────────── Parties & identity ─────────────────────

CREATE TABLE party (
    party_id      BIGINT UNSIGNED AUTO_INCREMENT,
    party_type    ENUM('PERSON','ORGANIZATION') NOT NULL,
    display_name  VARCHAR(150) NOT NULL,
    created_at    DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_party PRIMARY KEY (party_id),
    CONSTRAINT uq_party_id_type UNIQUE (party_id, party_type),          -- target of the subtype FKs (BR-44)
    CONSTRAINT chk_party_display_name CHECK (CHAR_LENGTH(TRIM(display_name)) > 0)
) ENGINE = InnoDB;

CREATE TABLE person (
    party_id         BIGINT UNSIGNED,
    party_type       ENUM('PERSON','ORGANIZATION') NOT NULL DEFAULT 'PERSON',
    full_name        VARCHAR(150) NOT NULL,
    date_of_birth    DATE NULL,
    phone_enc        VARBINARY(80) NULL,      -- IV + AES-256-CBC ciphertext (D-029)
    national_id_enc  VARBINARY(80) NULL,
    national_id_hash CHAR(64) NULL,           -- SHA-256(pepper + normalized ID) (BR-03)
    CONSTRAINT pk_person PRIMARY KEY (party_id),
    CONSTRAINT uq_person_national_id_hash UNIQUE (national_id_hash),
    CONSTRAINT fk_person_party FOREIGN KEY (party_id, party_type) REFERENCES party (party_id, party_type),
    CONSTRAINT chk_person_type CHECK (party_type = 'PERSON'),                                  -- BR-44
    CONSTRAINT chk_person_id_pair CHECK ((national_id_enc IS NULL) = (national_id_hash IS NULL))
) ENGINE = InnoDB;

CREATE TABLE user_account (
    user_id          BIGINT UNSIGNED AUTO_INCREMENT,
    person_party_id  BIGINT UNSIGNED NOT NULL,
    email            VARCHAR(254) NOT NULL,
    password_salt    CHAR(32) NOT NULL,
    password_hash    CHAR(64) NOT NULL,       -- SHA2(salt + password, 256)
    role             ENUM('USER','AUDITOR','ADMIN') NOT NULL DEFAULT 'USER',   -- system roles only (D-027)
    status           ENUM('ACTIVE','LOCKED','DEACTIVATED') NOT NULL DEFAULT 'ACTIVE',
    created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    last_login_at    DATETIME NULL,
    CONSTRAINT pk_user_account PRIMARY KEY (user_id),
    CONSTRAINT uq_user_account_person UNIQUE (person_party_id),                                 -- BR-01
    CONSTRAINT uq_user_account_email UNIQUE (email),                                            -- BR-02
    CONSTRAINT fk_user_account_person FOREIGN KEY (person_party_id) REFERENCES person (party_id),
    CONSTRAINT chk_user_account_email CHECK (email LIKE '_%@_%._%'),
    CONSTRAINT chk_user_account_hash CHECK (REGEXP_LIKE(password_hash, '^[0-9a-f]{64}$', 'c'))
) ENGINE = InnoDB;

CREATE TABLE organization (
    party_id             BIGINT UNSIGNED,
    party_type           ENUM('PERSON','ORGANIZATION') NOT NULL DEFAULT 'ORGANIZATION',
    legal_name           VARCHAR(200) NOT NULL,
    registration_no      VARCHAR(50) NOT NULL,
    address              VARCHAR(300) NULL,
    contact_email        VARCHAR(254) NULL,
    created_by_user_id   BIGINT UNSIGNED NOT NULL,
    verified_by_user_id  BIGINT UNSIGNED NULL,          -- NULL = not verified yet (BR-05)
    verified_at          DATETIME NULL,
    rejection_reason     VARCHAR(500) NULL,
    CONSTRAINT pk_organization PRIMARY KEY (party_id),
    CONSTRAINT uq_organization_registration UNIQUE (registration_no),
    CONSTRAINT fk_organization_party FOREIGN KEY (party_id, party_type) REFERENCES party (party_id, party_type),
    CONSTRAINT fk_organization_created_by FOREIGN KEY (created_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT fk_organization_verified_by FOREIGN KEY (verified_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_organization_type CHECK (party_type = 'ORGANIZATION'),                      -- BR-44
    CONSTRAINT chk_organization_verified CHECK ((verified_by_user_id IS NULL) = (verified_at IS NULL)),
    CONSTRAINT chk_organization_rejection CHECK (verified_at IS NULL OR rejection_reason IS NULL),     -- D-042
    CONSTRAINT chk_organization_email CHECK (contact_email IS NULL OR contact_email LIKE '_%@_%._%')
) ENGINE = InnoDB;

CREATE TABLE kyc_request (
    request_id           BIGINT UNSIGNED AUTO_INCREMENT,
    person_party_id      BIGINT UNSIGNED NOT NULL,
    document_url         VARCHAR(500) NOT NULL,
    submitted_at         DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    status               ENUM('PENDING','APPROVED','REJECTED','REVOKED') NOT NULL DEFAULT 'PENDING',
    reviewed_by_user_id  BIGINT UNSIGNED NULL,
    reviewed_at          DATETIME NULL,
    review_note          VARCHAR(500) NULL,
    -- person_party_id while PENDING, else NULL; UNIQUE ignores NULLs => one pending request per person (BR-04)
    pending_person_id    BIGINT UNSIGNED AS (IF(status = 'PENDING', person_party_id, NULL)) STORED,
    CONSTRAINT pk_kyc_request PRIMARY KEY (request_id),
    CONSTRAINT uq_kyc_request_one_pending UNIQUE (pending_person_id),
    CONSTRAINT fk_kyc_request_person FOREIGN KEY (person_party_id) REFERENCES person (party_id),
    CONSTRAINT fk_kyc_request_reviewed_by FOREIGN KEY (reviewed_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_kyc_request_review CHECK ((status = 'PENDING') = (reviewed_at IS NULL)),
    CONSTRAINT chk_kyc_request_reviewer CHECK ((reviewed_at IS NULL) = (reviewed_by_user_id IS NULL)),
    CONSTRAINT chk_kyc_request_order CHECK (reviewed_at IS NULL OR reviewed_at >= submitted_at)
) ENGINE = InnoDB;

CREATE TABLE org_member (
    org_party_id     BIGINT UNSIGNED NOT NULL,
    person_party_id  BIGINT UNSIGNED NOT NULL,
    member_role      ENUM('MANAGER','MEMBER') NOT NULL DEFAULT 'MEMBER',
    added_at         DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_org_member PRIMARY KEY (org_party_id, person_party_id),
    CONSTRAINT fk_org_member_org FOREIGN KEY (org_party_id) REFERENCES organization (party_id),
    CONSTRAINT fk_org_member_person FOREIGN KEY (person_party_id) REFERENCES person (party_id)
) ENGINE = InnoDB;

-- ───────────────────── Campaigns & budgets ─────────────────────

CREATE TABLE campaign (
    campaign_id         BIGINT UNSIGNED AUTO_INCREMENT,
    owner_party_id      BIGINT UNSIGNED NOT NULL,      -- person or organization (BR-08)
    title               VARCHAR(200) NOT NULL,
    description         TEXT NULL,
    target_amount       DECIMAL(15,0) NULL,            -- NULL = no target
    collect_start       DATE NOT NULL,
    collect_end         DATE NOT NULL,
    disburse_deadline   DATE NOT NULL,
    status              ENUM('DRAFT','ACTIVE','CLOSED','CANCELLED') NOT NULL DEFAULT 'DRAFT',
    created_by_user_id  BIGINT UNSIGNED NOT NULL,
    created_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    activated_at        DATETIME NULL,
    closed_at           DATETIME NULL,
    CONSTRAINT pk_campaign PRIMARY KEY (campaign_id),
    CONSTRAINT fk_campaign_owner FOREIGN KEY (owner_party_id) REFERENCES party (party_id),
    CONSTRAINT fk_campaign_created_by FOREIGN KEY (created_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_campaign_title CHECK (CHAR_LENGTH(TRIM(title)) > 0),
    CONSTRAINT chk_campaign_target CHECK (target_amount IS NULL OR target_amount > 0),
    CONSTRAINT chk_campaign_dates CHECK (collect_start <= collect_end AND collect_end <= disburse_deadline),  -- BR-09
    -- timestamps agree with status: DRAFT never activated; ACTIVE/CLOSED were activated;
    -- closed_at set exactly when CLOSED or CANCELLED (CANCELLED may come from DRAFT, so activated_at is free)
    CONSTRAINT chk_campaign_activated CHECK (
        (status <> 'DRAFT' OR activated_at IS NULL) AND
        (status NOT IN ('ACTIVE','CLOSED') OR activated_at IS NOT NULL)),
    CONSTRAINT chk_campaign_closed CHECK ((closed_at IS NOT NULL) = (status IN ('CLOSED','CANCELLED')))
) ENGINE = InnoDB;

CREATE TABLE campaign_period_history (
    history_id             BIGINT UNSIGNED AUTO_INCREMENT,
    campaign_id            BIGINT UNSIGNED NOT NULL,
    old_collect_end        DATE NOT NULL,
    new_collect_end        DATE NOT NULL,
    old_disburse_deadline  DATE NOT NULL,
    new_disburse_deadline  DATE NOT NULL,
    reason                 VARCHAR(500) NOT NULL,
    changed_by_user_id     BIGINT UNSIGNED NOT NULL,
    changed_at             DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_campaign_period_history PRIMARY KEY (history_id),
    CONSTRAINT fk_campaign_period_history_campaign FOREIGN KEY (campaign_id) REFERENCES campaign (campaign_id),
    CONSTRAINT fk_campaign_period_history_changed_by FOREIGN KEY (changed_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_campaign_period_history_order CHECK (new_collect_end <= new_disburse_deadline),
    CONSTRAINT chk_campaign_period_history_change CHECK (
        new_collect_end <> old_collect_end OR new_disburse_deadline <> old_disburse_deadline),
    CONSTRAINT chk_campaign_period_history_reason CHECK (CHAR_LENGTH(TRIM(reason)) > 0)          -- BR-13
) ENGINE = InnoDB;

CREATE TABLE bank (
    bank_bin    CHAR(6),
    short_name  VARCHAR(30) NOT NULL,
    full_name   VARCHAR(200) NOT NULL,
    CONSTRAINT pk_bank PRIMARY KEY (bank_bin),
    CONSTRAINT uq_bank_short_name UNIQUE (short_name),
    CONSTRAINT chk_bank_bin CHECK (REGEXP_LIKE(bank_bin, '^[0-9]{6}$'))
) ENGINE = InnoDB;

CREATE TABLE monitored_bank_account (
    account_id           BIGINT UNSIGNED AUTO_INCREMENT,
    campaign_id          BIGINT UNSIGNED NOT NULL,
    bank_bin             CHAR(6) NOT NULL,
    account_number       VARCHAR(20) NOT NULL,
    holder_name          VARCHAR(150) NOT NULL,
    verified_by_user_id  BIGINT UNSIGNED NULL,
    verified_at          DATETIME NULL,
    rejection_reason     VARCHAR(500) NULL,
    CONSTRAINT pk_monitored_bank_account PRIMARY KEY (account_id),
    CONSTRAINT uq_monitored_bank_account_campaign UNIQUE (campaign_id),                           -- 1:1 (BR-10)
    CONSTRAINT uq_monitored_bank_account_never_reused UNIQUE (bank_bin, account_number),          -- BR-10
    CONSTRAINT fk_monitored_bank_account_campaign FOREIGN KEY (campaign_id) REFERENCES campaign (campaign_id),
    CONSTRAINT fk_monitored_bank_account_bank FOREIGN KEY (bank_bin) REFERENCES bank (bank_bin),
    CONSTRAINT fk_monitored_bank_account_verified_by FOREIGN KEY (verified_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_monitored_bank_account_number CHECK (REGEXP_LIKE(account_number, '^[0-9A-Z]{6,20}$', 'c')),
    CONSTRAINT chk_monitored_bank_account_verified CHECK ((verified_by_user_id IS NULL) = (verified_at IS NULL)),
    CONSTRAINT chk_monitored_bank_account_rejection CHECK (verified_at IS NULL OR rejection_reason IS NULL) -- D-042
) ENGINE = InnoDB;

CREATE TABLE project (
    project_id       BIGINT UNSIGNED AUTO_INCREMENT,
    campaign_id      BIGINT UNSIGNED NOT NULL,
    name             VARCHAR(200) NOT NULL,
    description      TEXT NULL,
    original_budget  DECIMAL(15,0) NOT NULL,
    status           ENUM('PLANNED','IN_PROGRESS','COMPLETED','CANCELLED') NOT NULL DEFAULT 'PLANNED',
    created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_project PRIMARY KEY (project_id),
    CONSTRAINT uq_project_campaign_name UNIQUE (campaign_id, name),                               -- BR-16
    CONSTRAINT fk_project_campaign FOREIGN KEY (campaign_id) REFERENCES campaign (campaign_id),
    CONSTRAINT chk_project_budget CHECK (original_budget > 0),
    CONSTRAINT chk_project_name CHECK (CHAR_LENGTH(TRIM(name)) > 0)
) ENGINE = InnoDB;

CREATE TABLE budget_revision (
    revision_id         BIGINT UNSIGNED AUTO_INCREMENT,
    project_id          BIGINT UNSIGNED NOT NULL,
    old_budget          DECIMAL(15,0) NOT NULL,
    new_budget          DECIMAL(15,0) NOT NULL,
    reason              VARCHAR(500) NOT NULL,
    revised_by_user_id  BIGINT UNSIGNED NOT NULL,
    revised_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_budget_revision PRIMARY KEY (revision_id),
    CONSTRAINT fk_budget_revision_project FOREIGN KEY (project_id) REFERENCES project (project_id),
    CONSTRAINT fk_budget_revision_revised_by FOREIGN KEY (revised_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_budget_revision_amounts CHECK (old_budget > 0 AND new_budget > 0 AND new_budget <> old_budget),
    CONSTRAINT chk_budget_revision_reason CHECK (CHAR_LENGTH(TRIM(reason)) > 0)                  -- BR-17
) ENGINE = InnoDB;

-- ───────────────────── Money ─────────────────────

CREATE TABLE payment_intent (
    intent_id        BIGINT UNSIGNED AUTO_INCREMENT,
    ref_code         CHAR(10) NOT NULL,             -- DN + 8 uppercase hex, e.g. DN8F3K2A9C (BR-20)
    campaign_id      BIGINT UNSIGNED NOT NULL,
    donor_user_id    BIGINT UNSIGNED NOT NULL,
    expected_amount  DECIMAL(15,0) NOT NULL,        -- informational only; the bank amount is recorded (D-004)
    is_anonymous     BOOLEAN NOT NULL DEFAULT FALSE,
    created_at       DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at       DATETIME NOT NULL,
    CONSTRAINT pk_payment_intent PRIMARY KEY (intent_id),
    CONSTRAINT uq_payment_intent_ref_code UNIQUE (ref_code),                                     -- BR-20
    CONSTRAINT fk_payment_intent_campaign FOREIGN KEY (campaign_id) REFERENCES campaign (campaign_id),
    CONSTRAINT fk_payment_intent_donor FOREIGN KEY (donor_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_payment_intent_ref_code CHECK (REGEXP_LIKE(ref_code, '^DN[0-9A-F]{8}$', 'c')),
    CONSTRAINT chk_payment_intent_amount CHECK (expected_amount > 0),                            -- BR-19
    CONSTRAINT chk_payment_intent_expiry CHECK (expires_at > created_at)
) ENGINE = InnoDB;

CREATE TABLE bank_transaction (
    txn_id                    BIGINT UNSIGNED AUTO_INCREMENT,
    account_id                BIGINT UNSIGNED NOT NULL,     -- monitored account = campaign
    bank_txn_id               VARCHAR(64) NOT NULL,
    direction                 ENUM('IN','OUT') NOT NULL,
    amount                    DECIMAL(15,0) NOT NULL,
    content                   VARCHAR(500) NULL,
    counterparty_bank_bin     CHAR(6) NULL,
    counterparty_account_enc  VARBINARY(80) NULL,            -- encrypted; plaintext only during ingestion
    counterparty_name         VARCHAR(150) NULL,
    counterparty_account_id   BIGINT UNSIGNED NULL,          -- set iff the counterparty is another monitored account
    occurred_at               DATETIME NOT NULL,
    received_at               DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    txn_type                  ENUM('DONATION','ANONYMOUS_IN','TRANSFER_IN','OUTFLOW','TRANSFER_OUT') NOT NULL,
    intent_id                 BIGINT UNSIGNED NULL,
    paired_txn_id             BIGINT UNSIGNED NULL,          -- set on the second half of a transfer to arrive
    CONSTRAINT pk_bank_transaction PRIMARY KEY (txn_id),
    CONSTRAINT uq_bank_transaction_idempotent UNIQUE (account_id, bank_txn_id),                  -- BR-23
    CONSTRAINT uq_bank_transaction_intent UNIQUE (intent_id),                                    -- BR-20
    CONSTRAINT uq_bank_transaction_pair UNIQUE (paired_txn_id),                                  -- BR-27
    CONSTRAINT fk_bank_transaction_account FOREIGN KEY (account_id) REFERENCES monitored_bank_account (account_id),
    CONSTRAINT fk_bank_transaction_counterparty FOREIGN KEY (counterparty_account_id) REFERENCES monitored_bank_account (account_id),
    CONSTRAINT fk_bank_transaction_cp_bank FOREIGN KEY (counterparty_bank_bin) REFERENCES bank (bank_bin),
    CONSTRAINT fk_bank_transaction_intent FOREIGN KEY (intent_id) REFERENCES payment_intent (intent_id),
    CONSTRAINT fk_bank_transaction_pair FOREIGN KEY (paired_txn_id) REFERENCES bank_transaction (txn_id),
    CONSTRAINT chk_bank_transaction_amount CHECK (amount > 0),
    CONSTRAINT chk_bank_transaction_type_dir CHECK (                                             -- BR-25
        (direction = 'IN'  AND txn_type IN ('DONATION','ANONYMOUS_IN','TRANSFER_IN')) OR
        (direction = 'OUT' AND txn_type IN ('OUTFLOW','TRANSFER_OUT'))),
    CONSTRAINT chk_bank_transaction_donation CHECK ((txn_type = 'DONATION') = (intent_id IS NOT NULL)),       -- BR-26
    CONSTRAINT chk_bank_transaction_transfer CHECK (                                             -- BR-27
        (txn_type IN ('TRANSFER_IN','TRANSFER_OUT')) = (counterparty_account_id IS NOT NULL)),
    CONSTRAINT chk_bank_transaction_not_self CHECK (counterparty_account_id IS NULL OR counterparty_account_id <> account_id),
    CONSTRAINT chk_bank_transaction_pair_type CHECK (paired_txn_id IS NULL OR txn_type IN ('TRANSFER_IN','TRANSFER_OUT'))
    -- "not paired with itself / pair is opposite type, same amount" needs the other row: trigger (B2).
    -- (MySQL also forbids CHECKs on the AUTO_INCREMENT column txn_id.)
) ENGINE = InnoDB;

CREATE TABLE outflow_allocation (
    allocation_id       BIGINT UNSIGNED AUTO_INCREMENT,
    txn_id              BIGINT UNSIGNED NOT NULL,       -- must be an OUTFLOW (BR-29, trigger)
    purpose             ENUM('PROJECT_SPEND','OPERATING_COST','REFUND') NOT NULL,
    project_id          BIGINT UNSIGNED NULL,
    refunded_txn_id     BIGINT UNSIGNED NULL,           -- a DONATION or ANONYMOUS_IN (BR-33, trigger)
    amount              DECIMAL(15,0) NOT NULL,         -- SUM per txn <= outflow amount (BR-30, trigger)
    description         VARCHAR(500) NULL,
    created_by_user_id  BIGINT UNSIGNED NOT NULL,
    created_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_outflow_allocation PRIMARY KEY (allocation_id),
    CONSTRAINT fk_outflow_allocation_txn FOREIGN KEY (txn_id) REFERENCES bank_transaction (txn_id),
    CONSTRAINT fk_outflow_allocation_project FOREIGN KEY (project_id) REFERENCES project (project_id),
    CONSTRAINT fk_outflow_allocation_refunded FOREIGN KEY (refunded_txn_id) REFERENCES bank_transaction (txn_id),
    CONSTRAINT fk_outflow_allocation_created_by FOREIGN KEY (created_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_outflow_allocation_amount CHECK (amount > 0),
    CONSTRAINT chk_outflow_allocation_purpose CHECK (                                            -- BR-31
        (purpose = 'PROJECT_SPEND'  AND project_id IS NOT NULL AND refunded_txn_id IS NULL) OR
        (purpose = 'OPERATING_COST' AND project_id IS NULL     AND refunded_txn_id IS NULL) OR
        (purpose = 'REFUND'         AND project_id IS NULL     AND refunded_txn_id IS NOT NULL))
) ENGINE = InnoDB;

CREATE TABLE evidence (
    evidence_id          BIGINT UNSIGNED AUTO_INCREMENT,
    txn_id               BIGINT UNSIGNED NOT NULL,      -- the outflow this supports (BR-34)
    evidence_type        ENUM('INVOICE','RECEIPT','PHOTO','CONTRACT','OTHER') NOT NULL,
    document_no          VARCHAR(64) NULL,
    url                  VARCHAR(500) NOT NULL,
    description          VARCHAR(300) NULL,
    uploaded_by_user_id  BIGINT UNSIGNED NOT NULL,
    uploaded_at          DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pk_evidence PRIMARY KEY (evidence_id),
    CONSTRAINT fk_evidence_txn FOREIGN KEY (txn_id) REFERENCES bank_transaction (txn_id),
    CONSTRAINT fk_evidence_uploaded_by FOREIGN KEY (uploaded_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_evidence_url CHECK (url LIKE 'http://%' OR url LIKE 'https://%')
) ENGINE = InnoDB;

-- ───────────────────── Oversight ─────────────────────

CREATE TABLE flag (
    flag_id              BIGINT UNSIGNED AUTO_INCREMENT,
    campaign_id          BIGINT UNSIGNED NULL,
    party_id             BIGINT UNSIGNED NULL,          -- owner-level flags (D-036)
    flag_type            ENUM('HIGH_RETENTION','OWNER_HIGH_RETENTION','REPEATED_EXTENSION','UNEXPLAINED_OUTFLOW',
                              'TRANSFER_MISMATCH','BUDGET_PATCHED','HIGH_OVERHEAD','MONEY_AFTER_CLOSE') NOT NULL,
    severity             ENUM('LOW','MEDIUM','HIGH') NOT NULL,
    details              VARCHAR(1000) NOT NULL,
    status               ENUM('OPEN','RESOLVED','DISMISSED') NOT NULL DEFAULT 'OPEN',
    created_at           DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved_by_user_id  BIGINT UNSIGNED NULL,
    resolved_at          DATETIME NULL,
    resolution_note      VARCHAR(500) NULL,
    -- 'TYPE:C<campaign_id>' or 'TYPE:P<party_id>' while OPEN, else NULL => one open flag per target and type (BR-37)
    open_key             VARCHAR(80) AS (IF(status = 'OPEN',
                             CONCAT(flag_type, ':', IF(campaign_id IS NULL, CONCAT('P', party_id), CONCAT('C', campaign_id))),
                             NULL)) STORED,
    CONSTRAINT pk_flag PRIMARY KEY (flag_id),
    CONSTRAINT uq_flag_open_key UNIQUE (open_key),
    CONSTRAINT fk_flag_campaign FOREIGN KEY (campaign_id) REFERENCES campaign (campaign_id),
    CONSTRAINT fk_flag_party FOREIGN KEY (party_id) REFERENCES party (party_id),
    CONSTRAINT fk_flag_resolved_by FOREIGN KEY (resolved_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_flag_target CHECK ((campaign_id IS NULL) <> (party_id IS NULL)),            -- BR-36
    CONSTRAINT chk_flag_resolution CHECK (
        (status = 'OPEN') = (resolved_at IS NULL) AND
        (resolved_at IS NULL) = (resolved_by_user_id IS NULL) AND
        (status = 'OPEN' OR (resolution_note IS NOT NULL AND CHAR_LENGTH(TRIM(resolution_note)) > 0)))                            -- BR-38
) ENGINE = InnoDB;

-- Append-only change log written by B's audit triggers. Partitioned by year (D-012), so no FKs in or out.
CREATE TABLE audit_log (
    log_id       BIGINT UNSIGNED AUTO_INCREMENT,
    table_name   VARCHAR(64) NOT NULL,
    row_pk       VARCHAR(100) NOT NULL,
    action       ENUM('INSERT','UPDATE','DELETE') NOT NULL,
    old_data     JSON NULL,
    new_data     JSON NULL,
    db_user      VARCHAR(100) NOT NULL,           -- CURRENT_USER()
    app_user_id  BIGINT UNSIGNED NULL,            -- @app_user_id set by the web app
    changed_at   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT pk_audit_log PRIMARY KEY (log_id, changed_at),   -- partition column must be in every unique key
    CONSTRAINT chk_audit_log_data CHECK (
        (action = 'INSERT' AND old_data IS NULL AND new_data IS NOT NULL) OR
        (action = 'UPDATE' AND old_data IS NOT NULL AND new_data IS NOT NULL) OR
        (action = 'DELETE' AND old_data IS NOT NULL AND new_data IS NULL))
) ENGINE = InnoDB
PARTITION BY RANGE (YEAR(changed_at)) (        -- one partition per year; add next year's before it starts (A6)
    PARTITION p2024 VALUES LESS THAN (2025),
    PARTITION p2025 VALUES LESS THAN (2026),
    PARTITION p2026 VALUES LESS THAN (2027),
    PARTITION p2027 VALUES LESS THAN (2028),
    PARTITION pmax  VALUES LESS THAN MAXVALUE
);

CREATE TABLE system_config (
    config_key          VARCHAR(64),
    config_value        VARCHAR(255) NOT NULL,
    value_type          ENUM('INT','DECIMAL','STRING') NOT NULL,
    description         VARCHAR(300) NULL,
    updated_by_user_id  BIGINT UNSIGNED NULL,
    updated_at          DATETIME NULL,
    CONSTRAINT pk_system_config PRIMARY KEY (config_key),
    CONSTRAINT fk_system_config_updated_by FOREIGN KEY (updated_by_user_id) REFERENCES user_account (user_id),
    CONSTRAINT chk_system_config_value CHECK (
        (value_type = 'INT'     AND REGEXP_LIKE(config_value, '^-?[0-9]+$')) OR
        (value_type = 'DECIMAL' AND REGEXP_LIKE(config_value, '^-?[0-9]+(\\.[0-9]+)?$')) OR
        value_type = 'STRING')
) ENGINE = InnoDB;
