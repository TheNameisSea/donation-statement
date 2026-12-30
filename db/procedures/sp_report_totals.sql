-- db/procedures/sp_report_totals.sql : daily / monthly / yearly totals from report_daily_campaign (task B4, FR-P09).
-- A6: the year filter is a date range on r.day, so it can use the key and prune report_daily_campaign's year partitions.
-- Uses GROUP BY ... WITH ROLLUP and LAG() window function (month-over-month change for MONTHLY).
-- Called by: web_public (and higher roles via r_public).

DROP PROCEDURE IF EXISTS sp_report_totals;
DELIMITER //
CREATE PROCEDURE sp_report_totals(
    IN p_granularity VARCHAR(10),
    IN p_year        INT,
    IN p_campaign_id BIGINT UNSIGNED
)
BEGIN
    DECLARE v_gran VARCHAR(10);

    SET v_gran = UPPER(TRIM(COALESCE(p_granularity, 'MONTHLY')));
    IF v_gran NOT IN ('DAILY', 'MONTHLY', 'YEARLY') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Granularity must be DAILY, MONTHLY, or YEARLY';
    END IF;

    IF v_gran = 'DAILY' THEN
        SELECT r.day                                  AS period_key,
               SUM(r.total_in)                        AS total_in,
               SUM(r.total_out)                       AS total_out,
               SUM(r.total_in) - SUM(r.total_out)     AS net_flow,
               SUM(r.n_donations)                     AS n_donations,
               GROUPING(r.day)                        AS is_total
        FROM report_daily_campaign r
        WHERE (p_year IS NULL OR (r.day >= MAKEDATE(p_year, 1) AND r.day < MAKEDATE(p_year + 1, 1)))
          AND (p_campaign_id IS NULL OR r.campaign_id = p_campaign_id)
        GROUP BY r.day WITH ROLLUP;

    ELSEIF v_gran = 'MONTHLY' THEN
        SELECT m.yr,
               m.mo,
               m.total_in,
               m.total_out,
               m.total_in - m.total_out               AS net_flow,
               m.n_donations,
               CASE
                   WHEN m.is_subtotal = 0 THEN
                       LAG(m.total_in) OVER (ORDER BY m.yr, m.mo)
                   ELSE NULL
               END                                    AS prev_month_in,
               CASE
                   WHEN m.is_subtotal = 0 THEN
                       m.total_in - COALESCE(LAG(m.total_in) OVER (ORDER BY m.yr, m.mo), 0)
                   ELSE NULL
               END                                    AS mom_in_change,
               m.is_subtotal
        FROM (
            SELECT YEAR(r.day)                        AS yr,
                   MONTH(r.day)                       AS mo,
                   SUM(r.total_in)                    AS total_in,
                   SUM(r.total_out)                   AS total_out,
                   SUM(r.n_donations)                 AS n_donations,
                   (GROUPING(YEAR(r.day)) OR GROUPING(MONTH(r.day))) AS is_subtotal
            FROM report_daily_campaign r
            WHERE (p_year IS NULL OR (r.day >= MAKEDATE(p_year, 1) AND r.day < MAKEDATE(p_year + 1, 1)))
              AND (p_campaign_id IS NULL OR r.campaign_id = p_campaign_id)
            GROUP BY YEAR(r.day), MONTH(r.day) WITH ROLLUP
        ) m
        ORDER BY m.is_subtotal ASC, m.yr ASC, m.mo ASC;

    ELSE
        SELECT YEAR(r.day)                            AS yr,
               SUM(r.total_in)                        AS total_in,
               SUM(r.total_out)                       AS total_out,
               SUM(r.total_in) - SUM(r.total_out)     AS net_flow,
               SUM(r.n_donations)                     AS n_donations,
               GROUPING(YEAR(r.day))                  AS is_total
        FROM report_daily_campaign r
        WHERE (p_campaign_id IS NULL OR r.campaign_id = p_campaign_id)
        GROUP BY YEAR(r.day) WITH ROLLUP;
    END IF;
END //
DELIMITER ;
