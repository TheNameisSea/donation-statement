-- db/events/ev_refresh_reports.sql : reporting summary table ("materialized view") + scheduled refresh event (task B4, D-012, C-17).
-- No foreign keys on report_daily_campaign so task A6 can partition it by RANGE (YEAR(day)).
-- Requires event_scheduler = ON in my.ini/my.cnf for automatic execution.
-- Re-runnable.

CREATE TABLE IF NOT EXISTS report_daily_campaign (
    campaign_id  BIGINT UNSIGNED NOT NULL,
    day          DATE NOT NULL,
    total_in     DECIMAL(15,0) NOT NULL DEFAULT 0,
    total_out    DECIMAL(15,0) NOT NULL DEFAULT 0,
    n_donations  INT UNSIGNED NOT NULL DEFAULT 0,
    PRIMARY KEY (campaign_id, day)
) ENGINE = InnoDB
-- A6: one partition per year (the partition column `day` is in the primary key, and the table has no FKs, D-012);
-- sp_report_totals filters by a date range, so a yearly report reads only that year's partition.
PARTITION BY RANGE (YEAR(day)) (
    PARTITION p2024 VALUES LESS THAN (2025),
    PARTITION p2025 VALUES LESS THAN (2026),
    PARTITION p2026 VALUES LESS THAN (2027),
    PARTITION p2027 VALUES LESS THAN (2028),
    PARTITION pmax  VALUES LESS THAN MAXVALUE
);

DROP PROCEDURE IF EXISTS sp_refresh_reports;
DROP EVENT IF EXISTS ev_refresh_reports;

DELIMITER //

-- Concurrency: C-17 (GET_LOCK prevents overlapping refresh runs).
-- Pass p_days_back = NULL to rebuild all history; e.g. 2 for cheap incremental refresh.
CREATE PROCEDURE sp_refresh_reports(
    IN p_days_back INT
)
BEGIN
    DECLARE v_got_lock INT DEFAULT 0;
    DECLARE v_cutoff   DATE DEFAULT NULL;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        IF v_got_lock = 1 THEN
            DO RELEASE_LOCK('ev_refresh_reports');
        END IF;
        RESIGNAL;
    END;

    SET v_got_lock = GET_LOCK('ev_refresh_reports', 0);
    IF v_got_lock <> 1 THEN
        -- Another refresh is already running; skip gracefully (C-17).
        SELECT 'SKIPPED (lock held)' AS refresh_status;
    ELSE
        START TRANSACTION;
            IF p_days_back IS NULL OR p_days_back <= 0 THEN
                DELETE FROM report_daily_campaign;
                INSERT INTO report_daily_campaign (campaign_id, day, total_in, total_out, n_donations)
                SELECT mba.campaign_id,
                       DATE(bt.occurred_at)                                           AS day,
                       SUM(CASE WHEN bt.direction = 'IN'  THEN bt.amount ELSE 0 END)  AS total_in,
                       SUM(CASE WHEN bt.direction = 'OUT' THEN bt.amount ELSE 0 END)  AS total_out,
                       SUM(CASE WHEN bt.txn_type IN ('DONATION', 'ANONYMOUS_IN') THEN 1 ELSE 0 END) AS n_donations
                FROM bank_transaction bt
                JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
                GROUP BY mba.campaign_id, DATE(bt.occurred_at);
            ELSE
                SET v_cutoff = CURDATE() - INTERVAL p_days_back DAY;
                DELETE FROM report_daily_campaign WHERE day >= v_cutoff;
                INSERT INTO report_daily_campaign (campaign_id, day, total_in, total_out, n_donations)
                SELECT mba.campaign_id,
                       DATE(bt.occurred_at)                                           AS day,
                       SUM(CASE WHEN bt.direction = 'IN'  THEN bt.amount ELSE 0 END)  AS total_in,
                       SUM(CASE WHEN bt.direction = 'OUT' THEN bt.amount ELSE 0 END)  AS total_out,
                       SUM(CASE WHEN bt.txn_type IN ('DONATION', 'ANONYMOUS_IN') THEN 1 ELSE 0 END) AS n_donations
                FROM bank_transaction bt
                JOIN monitored_bank_account mba ON mba.account_id = bt.account_id
                WHERE DATE(bt.occurred_at) >= v_cutoff
                GROUP BY mba.campaign_id, DATE(bt.occurred_at);
            END IF;
        COMMIT;

        DO RELEASE_LOCK('ev_refresh_reports');
    END IF;
END //

CREATE EVENT ev_refresh_reports
ON SCHEDULE EVERY 10 MINUTE
DO
    CALL sp_refresh_reports(2) //

DELIMITER ;
