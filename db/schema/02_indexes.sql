-- db/schema/02_indexes.sql : secondary indexes (task A3, tuned in A6). Run after 01_tables.sql.
-- InnoDB already indexes every PK, UNIQUE and FK column. Every index below was measured on 1,000,000 generated
-- transactions with EXPLAIN ANALYZE, before and after (docs/design/performance.md, db/perf/).

-- Statement page, running balance, balances and retention. Covering: the statement and running balance read rows
-- in (occurred_at, txn_id) order straight from the index, and the balance views sum direction/amount per account
-- without touching the table rows. txn_id is listed explicitly right after occurred_at so the index order matches
-- ORDER BY occurred_at, txn_id (it is the primary key, so InnoDB does not store it twice).
CREATE INDEX idx_bank_transaction_account_occurred
    ON bank_transaction (account_id, occurred_at, txn_id, direction, txn_type, amount);

-- "Latest decided KYC request" per person (authorized = latest decided is APPROVED, BR-06).
-- Also serves the foreign key fk_kyc_request_person.
CREATE INDEX idx_kyc_request_person_submitted ON kyc_request (person_party_id, submitted_at);

-- Audit history of one row (the partitioned audit log has no FK indexes).
CREATE INDEX idx_audit_log_table_row ON audit_log (table_name, row_pk);

-- Public campaign list filtered by status.
CREATE INDEX idx_campaign_status ON campaign (status, collect_end);

-- Flex checker by the start of a donor's name (sp_flex_lookup). A prefix LIKE can use it; a substring search can't.
CREATE INDEX idx_party_display_name ON party (display_name);
