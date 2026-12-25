CREATE INDEX idx_bank_transaction_account_occurred ON bank_transaction (account_id, occurred_at);

CREATE INDEX idx_kyc_request_person_submitted ON kyc_request (person_party_id, submitted_at);

CREATE INDEX idx_audit_log_table_row ON audit_log (table_name, row_pk);

CREATE INDEX idx_campaign_status ON campaign (status, collect_end);
