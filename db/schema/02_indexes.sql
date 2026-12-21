-- db/schema/02_indexes.sql : secondary indexes (task A3). Run after 01_tables.sql.
-- InnoDB already indexes every PK, UNIQUE and FK column, so only lookups the app obviously
-- needs are added here. Real tuning (EXPLAIN before/after) is task A6.

-- Statement page and running balance: one account's transactions in time order.
CREATE INDEX idx_bank_transaction_account_occurred ON bank_transaction (account_id, occurred_at);

-- "Latest decided KYC request" per person (authorized = latest decided is APPROVED, BR-06).
CREATE INDEX idx_kyc_request_person_submitted ON kyc_request (person_party_id, submitted_at);

-- Audit history of one row.
CREATE INDEX idx_audit_log_table_row ON audit_log (table_name, row_pk);

-- Public campaign list filtered by status.
CREATE INDEX idx_campaign_status ON campaign (status, collect_end);
