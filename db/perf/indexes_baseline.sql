-- db/perf/indexes_baseline.sql : the "before" state for task A6. Removes every secondary index of
-- db/schema/02_indexes.sql, so only PRIMARY, UNIQUE and FOREIGN KEY indexes remain. Run on a normal build.
-- Not part of the build. db/perf/run_all.sh re-creates the indexes step by step.
--
-- idx_kyc_request_person_submitted also serves the foreign key fk_kyc_request_person (MySQL dropped the automatic
-- FK index when the composite one was created), so a plain index on the FK column is created first; otherwise
-- the DROP fails with error 1553.

CREATE INDEX fk_kyc_request_person ON kyc_request (person_party_id);
DROP INDEX idx_kyc_request_person_submitted ON kyc_request;
DROP INDEX idx_bank_transaction_account_occurred ON bank_transaction;
DROP INDEX idx_audit_log_table_row ON audit_log;
DROP INDEX idx_campaign_status ON campaign;
DROP INDEX idx_party_display_name ON party;
ANALYZE TABLE kyc_request, bank_transaction, audit_log, campaign, party;
