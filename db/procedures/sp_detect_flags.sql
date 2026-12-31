-- db/procedures/sp_detect_flags.sql : red-flag detection (task A5; idea.md §6.2; docs/design/red-flags.md).
-- D-013 (retention vs. own deadline), D-014 (extensions), D-016 (transfer pairs), D-017 (budget increases),
-- D-019 (operating cost), D-036 (owner-level flags), D-038 (money after close); BR-36, BR-37.
-- Called by: ev_detect_flags (hourly) and, on demand, web_auditor / web_admin. Runs with definer rights.
-- Concurrency: C-16. GET_LOCK('ev_detect_flags', 0) stops two runs overlapping; UNIQUE (open_key) is the safety net
--   against sp_ingest_bank_event raising MONEY_AFTER_CLOSE at the same moment (1062 is caught per rule).
-- Re-raise rule: a flag is not raised while one of the same type is OPEN for the same target, nor within
--   flag_reopen_days after an auditor RESOLVED or DISMISSED one. Every threshold comes from system_config.
-- Returns one row: flags_raised (or 'SKIPPED' if another run holds the lock). Re-runnable.

DROP PROCEDURE IF EXISTS sp_detect_flags;

DELIMITER //

CREATE PROCEDURE sp_detect_flags()
BEGIN
    DECLARE v_got_lock      INT DEFAULT 0;
    DECLARE v_raised        INT DEFAULT 0;
    DECLARE v_conflicts     INT DEFAULT 0;
    DECLARE v_attempt       INT DEFAULT 0;
    DECLARE v_retention_pct DECIMAL(9,2);
    DECLARE v_grace_days    INT;
    DECLARE v_max_ext       INT;
    DECLARE v_unexpl_days   INT;
    DECLARE v_unpaired_days INT;
    DECLARE v_overhead_pct  DECIMAL(9,2);
    DECLARE v_reopen_days   INT;

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        IF v_got_lock = 1 THEN
            DO RELEASE_LOCK('ev_detect_flags');
        END IF;
        RESIGNAL;
    END;

    SET v_got_lock = GET_LOCK('ev_detect_flags', 0);
    IF v_got_lock <> 1 THEN
        SELECT 'SKIPPED' AS flags_raised;          -- the previous run is still going (C-16)
    ELSE
        SET v_retention_pct = fn_config_decimal('retention_max_pct');
        SET v_grace_days    = fn_config_int('retention_grace_days');
        SET v_max_ext       = fn_config_int('extension_max_count');
        SET v_unexpl_days   = fn_config_int('unexplained_outflow_days');
        SET v_unpaired_days = fn_config_int('transfer_unpaired_days');
        SET v_overhead_pct  = fn_config_decimal('overhead_max_pct');
        SET v_reopen_days   = fn_config_int('flag_reopen_days');

        -- Candidate flags of this run; one row per target and type.
        DROP TEMPORARY TABLE IF EXISTS tmp_flag_candidate;
        CREATE TEMPORARY TABLE tmp_flag_candidate (
            campaign_id BIGINT UNSIGNED NULL,
            party_id    BIGINT UNSIGNED NULL,
            flag_type   VARCHAR(32) NOT NULL,
            severity    VARCHAR(8) NOT NULL,
            details     VARCHAR(1000) NOT NULL
        ) ENGINE = MEMORY;

        -- F1 HIGH_RETENTION: an active campaign still holds > retention_max_pct of what it received,
        --    retention_grace_days after its own disbursement deadline (D-013).
        INSERT INTO tmp_flag_candidate (campaign_id, flag_type, severity, details)
        SELECT b.campaign_id, 'HIGH_RETENTION', 'HIGH',
               CONCAT('Holds ', ROUND(100 * b.held / b.received), '% of received money (', FORMAT(b.held, 0), ' of ',
                      FORMAT(b.received, 0), ' VND) ', DATEDIFF(CURDATE(), b.disburse_deadline),
                      ' days after the disbursement deadline ', b.disburse_deadline)
        FROM v_campaign_balance b
        WHERE b.status = 'ACTIVE'
          AND b.received > 0
          AND 100 * b.held / b.received > v_retention_pct
          AND CURDATE() > b.disburse_deadline + INTERVAL v_grace_days DAY;

        -- F2 OWNER_HIGH_RETENTION (D-036): the same test over all of an owner's campaigns that are past deadline + grace,
        --    with transfers between the owner's OWN campaigns ignored, so moving money to a newer campaign does not count
        --    as spending it. Raised only when such internal transfers exist: without them the owner's ratio can never
        --    exceed its worst campaign's, which F1 already reports. "Held" is capped by what the owner really still holds
        --    across all campaigns, so money moved on and then genuinely spent clears the flag.
        INSERT INTO tmp_flag_candidate (party_id, flag_type, severity, details)
        WITH past AS (
            SELECT c.owner_party_id, c.campaign_id, mba.account_id
            FROM campaign c
            JOIN monitored_bank_account mba ON mba.campaign_id = c.campaign_id
            WHERE c.status IN ('ACTIVE', 'CLOSED')
              AND CURDATE() > c.disburse_deadline + INTERVAL v_grace_days DAY
        ),
        -- A6: totals come from the covering index; internal transfers are read separately through the
        -- counterparty index (only transfers have counterparty_account_id, chk_bank_transaction_transfer),
        -- instead of joining every transaction to its counterparty campaign.
        totals AS (
            SELECT p.owner_party_id,
                   SUM(IF(bt.direction = 'IN', bt.amount, 0))                AS total_in,
                   SUM(IF(bt.direction = 'IN', bt.amount, -bt.amount))       AS total_net
            FROM past p
            JOIN bank_transaction bt ON bt.account_id = p.account_id
            GROUP BY p.owner_party_id
        ),
        internal AS (
            SELECT p.owner_party_id,
                   SUM(IF(bt.direction = 'IN', bt.amount, 0))                AS internal_in,
                   SUM(IF(bt.direction = 'OUT', bt.amount, 0))               AS internal_out
            FROM bank_transaction bt
            JOIN past p ON p.account_id = bt.account_id
            JOIN monitored_bank_account cpa ON cpa.account_id = bt.counterparty_account_id
            JOIN campaign cpc ON cpc.campaign_id = cpa.campaign_id AND cpc.owner_party_id = p.owner_party_id
            WHERE bt.counterparty_account_id IS NOT NULL
            GROUP BY p.owner_party_id
        ),
        per_owner AS (
            SELECT t.owner_party_id,
                   t.total_in - COALESCE(i.internal_in, 0)                                       AS received,
                   t.total_net - COALESCE(i.internal_in, 0) + COALESCE(i.internal_out, 0)         AS held_past,
                   COALESCE(i.internal_out, 0)                                                   AS moved_out
            FROM totals t
            LEFT JOIN internal i ON i.owner_party_id = t.owner_party_id
        ),
        owner_now AS (
            SELECT owner_party_id, SUM(held) AS held_all
            FROM v_campaign_balance
            WHERE status IN ('ACTIVE', 'CLOSED')
            GROUP BY owner_party_id
        )
        SELECT o.owner_party_id, 'OWNER_HIGH_RETENTION', 'HIGH',
               CONCAT('Across campaigns past their deadline, the owner still holds ',
                      ROUND(100 * LEAST(o.held_past, n.held_all) / o.received), '% of donor money (',
                      FORMAT(LEAST(o.held_past, n.held_all), 0), ' of ', FORMAT(o.received, 0), ' VND); ',
                      FORMAT(o.moved_out, 0), ' VND was moved to the owner''s own campaigns')
        FROM per_owner o
        JOIN owner_now n ON n.owner_party_id = o.owner_party_id
        WHERE o.received > 0
          AND o.moved_out > 0
          AND 100 * LEAST(o.held_past, n.held_all) / o.received > v_retention_pct;

        -- F3 REPEATED_EXTENSION: the disbursement deadline was pushed later more than extension_max_count times (D-014).
        INSERT INTO tmp_flag_candidate (campaign_id, flag_type, severity, details)
        SELECT h.campaign_id, 'REPEATED_EXTENSION', 'MEDIUM',
               CONCAT('Disbursement deadline extended ', COUNT(*), ' times (limit ', v_max_ext, '), from ',
                      MIN(h.old_disburse_deadline), ' to ', MAX(h.new_disburse_deadline))
        FROM campaign_period_history h
        JOIN campaign c ON c.campaign_id = h.campaign_id
        WHERE c.status IN ('DRAFT', 'ACTIVE')
          AND h.new_disburse_deadline > h.old_disburse_deadline
        GROUP BY h.campaign_id
        HAVING COUNT(*) > v_max_ext;

        -- F4 UNEXPLAINED_OUTFLOW: an outgoing payment older than unexplained_outflow_days is not fully explained
        --    (allocations must equal the amount and at least one evidence item must exist, BR-30, BR-34).
        INSERT INTO tmp_flag_candidate (campaign_id, flag_type, severity, details)
        SELECT s.campaign_id, 'UNEXPLAINED_OUTFLOW', 'MEDIUM',
               CONCAT(COUNT(*), ' outgoing payment(s) totalling ', FORMAT(SUM(s.amount), 0), ' VND (',
                      FORMAT(SUM(s.unallocated_amount), 0), ' VND unallocated) not fully explained after ',
                      v_unexpl_days, ' days; oldest on ', DATE(MIN(s.occurred_at)))
        FROM v_outflow_status s
        WHERE NOT s.is_fully_explained
          AND s.occurred_at < NOW() - INTERVAL v_unexpl_days DAY
        GROUP BY s.campaign_id;

        -- F5 TRANSFER_MISMATCH: a TRANSFER_OUT older than transfer_unpaired_days has no matching TRANSFER_IN (D-016).
        --    Ingestion stores the pair link on the second half, so check both directions of the link.
        INSERT INTO tmp_flag_candidate (campaign_id, flag_type, severity, details)
        SELECT mba.campaign_id, 'TRANSFER_MISMATCH', 'HIGH',
               CONCAT(COUNT(*), ' transfer(s) out totalling ', FORMAT(SUM(o.amount), 0),
                      ' VND never arrived at the receiving campaign within ', v_unpaired_days,
                      ' days; first on ', DATE(MIN(o.occurred_at)))
        FROM bank_transaction o
        JOIN monitored_bank_account mba ON mba.account_id = o.account_id
        WHERE o.txn_type = 'TRANSFER_OUT'
          AND o.counterparty_account_id IS NOT NULL    -- always true for transfers; lets the counterparty index find them (A6)
          AND o.paired_txn_id IS NULL
          AND NOT EXISTS (SELECT 1 FROM bank_transaction i WHERE i.paired_txn_id = o.txn_id)
          AND o.occurred_at < NOW() - INTERVAL v_unpaired_days DAY
        GROUP BY mba.campaign_id;

        -- F6 BUDGET_PATCHED: a project's budget was raised after the money already spent on it exceeded the old budget
        --    (D-017). Spending counts from when the money left the account, so explaining it late does not hide it.
        INSERT INTO tmp_flag_candidate (campaign_id, flag_type, severity, details)
        SELECT x.campaign_id, 'BUDGET_PATCHED', 'MEDIUM',
               CONCAT('Budget of project "', x.name, '" raised from ', FORMAT(x.old_budget, 0), ' to ',
                      FORMAT(x.new_budget, 0), ' VND on ', DATE(x.revised_at), ', after ', FORMAT(x.spent_before, 0),
                      ' VND had already been spent on it')
        FROM (
            SELECT p.campaign_id, p.name, r.old_budget, r.new_budget, r.revised_at,
                   (SELECT COALESCE(SUM(a.amount), 0)
                    FROM outflow_allocation a
                    JOIN bank_transaction t ON t.txn_id = a.txn_id
                    WHERE a.project_id = r.project_id AND a.purpose = 'PROJECT_SPEND'
                      AND t.occurred_at < r.revised_at)                                 AS spent_before,
                   ROW_NUMBER() OVER (PARTITION BY p.campaign_id ORDER BY r.revised_at DESC, r.revision_id DESC) AS rn
            FROM budget_revision r
            JOIN project p ON p.project_id = r.project_id
            WHERE r.new_budget > r.old_budget
              AND (SELECT COALESCE(SUM(a.amount), 0)
                   FROM outflow_allocation a
                   JOIN bank_transaction t ON t.txn_id = a.txn_id
                   WHERE a.project_id = r.project_id AND a.purpose = 'PROJECT_SPEND'
                     AND t.occurred_at < r.revised_at) > r.old_budget
        ) x
        WHERE x.rn = 1;                                   -- one flag per campaign: describe the latest patch

        -- F7 HIGH_OVERHEAD: operating cost is more than overhead_max_pct of the money spent (project spend + operating
        --    cost; refunds are not spending, unexplained money is F4's job) (D-019).
        INSERT INTO tmp_flag_candidate (campaign_id, flag_type, severity, details)
        SELECT mba.campaign_id, 'HIGH_OVERHEAD', 'LOW',
               CONCAT('Operating cost is ', ROUND(100 * SUM(IF(a.purpose = 'OPERATING_COST', a.amount, 0)) / SUM(a.amount)),
                      '% of spending (', FORMAT(SUM(IF(a.purpose = 'OPERATING_COST', a.amount, 0)), 0), ' of ',
                      FORMAT(SUM(a.amount), 0), ' VND; limit ', 0 + v_overhead_pct, '%)')
        FROM outflow_allocation a
        JOIN bank_transaction t ON t.txn_id = a.txn_id
        JOIN monitored_bank_account mba ON mba.account_id = t.account_id
        WHERE a.purpose IN ('PROJECT_SPEND', 'OPERATING_COST')
        GROUP BY mba.campaign_id
        HAVING 100 * SUM(IF(a.purpose = 'OPERATING_COST', a.amount, 0)) / SUM(a.amount) > v_overhead_pct;

        -- F8 MONEY_AFTER_CLOSE (D-038): money arrived at a closed or cancelled campaign. Ingestion raises it at once;
        --    this pass also covers data loaded without the procedure (A6 bulk load).
        INSERT INTO tmp_flag_candidate (campaign_id, flag_type, severity, details)
        SELECT c.campaign_id, 'MONEY_AFTER_CLOSE', 'HIGH',
               CONCAT(COUNT(*), ' incoming transaction(s) totalling ', FORMAT(SUM(t.amount), 0),
                      ' VND arrived after the campaign was ', LOWER(c.status))
        FROM campaign c
        JOIN monitored_bank_account mba ON mba.campaign_id = c.campaign_id
        JOIN bank_transaction t ON t.account_id = mba.account_id
        WHERE c.status IN ('CLOSED', 'CANCELLED')
          AND t.direction = 'IN'
          AND (c.closed_at IS NULL OR t.occurred_at > c.closed_at)
        GROUP BY c.campaign_id, c.status;

        -- Raise the candidates that are new: no OPEN flag of the same type and target, and none closed recently.
        -- If ingestion inserts the same open flag between our check and our insert, UNIQUE (open_key) gives 1062 and the
        -- statement is undone; the retry then skips that flag because it now exists.
        retry: LOOP
            SET v_attempt = v_attempt + 1;
            SET v_conflicts = 0;
            BEGIN
                DECLARE CONTINUE HANDLER FOR 1062 SET v_conflicts = 1;
                INSERT INTO flag (campaign_id, party_id, flag_type, severity, details)
                SELECT n.campaign_id, n.party_id, n.flag_type, n.severity, n.details
                FROM tmp_flag_candidate n
                WHERE NOT EXISTS (
                    SELECT 1 FROM flag f
                    WHERE f.flag_type = n.flag_type
                      AND f.campaign_id <=> n.campaign_id
                      AND f.party_id <=> n.party_id
                      AND (f.status = 'OPEN' OR f.resolved_at > NOW() - INTERVAL v_reopen_days DAY));
                IF v_conflicts = 0 THEN
                    SET v_raised = ROW_COUNT();
                END IF;
            END;
            IF v_conflicts = 0 OR v_attempt >= 3 THEN
                LEAVE retry;                    -- after 3 conflicts give up; the next hourly run raises the rest
            END IF;
        END LOOP;

        DROP TEMPORARY TABLE IF EXISTS tmp_flag_candidate;
        DO RELEASE_LOCK('ev_detect_flags');
        SELECT v_raised AS flags_raised;
    END IF;
END //

DELIMITER ;
