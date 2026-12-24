-- db/seed/01_reference.sql : reference data needed by every build (task A3). Re-runnable.

-- NAPAS bank identification numbers (BIN) used by VietQR.
INSERT INTO bank (bank_bin, short_name, full_name) VALUES
    ('970436', 'Vietcombank', 'Ngân hàng TMCP Ngoại thương Việt Nam'),
    ('970415', 'VietinBank',  'Ngân hàng TMCP Công thương Việt Nam'),
    ('970418', 'BIDV',        'Ngân hàng TMCP Đầu tư và Phát triển Việt Nam'),
    ('970405', 'Agribank',    'Ngân hàng Nông nghiệp và Phát triển Nông thôn Việt Nam'),
    ('970407', 'Techcombank', 'Ngân hàng TMCP Kỹ thương Việt Nam'),
    ('970422', 'MBBank',      'Ngân hàng TMCP Quân đội'),
    ('970416', 'ACB',         'Ngân hàng TMCP Á Châu'),
    ('970432', 'VPBank',      'Ngân hàng TMCP Việt Nam Thịnh Vượng'),
    ('970423', 'TPBank',      'Ngân hàng TMCP Tiên Phong'),
    ('970403', 'Sacombank',   'Ngân hàng TMCP Sài Gòn Thương Tín')
AS new
ON DUPLICATE KEY UPDATE short_name = new.short_name, full_name = new.full_name;

-- Red-flag thresholds and other tunables (BR-39, idea.md §6.2). Read by A5 / B1; no magic numbers in SQL.
INSERT INTO system_config (config_key, config_value, value_type, description) VALUES
    ('retention_max_pct',          '30', 'DECIMAL', 'HIGH_RETENTION: more than this % of received money still held ...'),
    ('retention_grace_days',       '30', 'INT',     '... this many days after disburse_deadline (also used for OWNER_HIGH_RETENTION)'),
    ('extension_max_count',        '2',  'INT',     'REPEATED_EXTENSION: disbursement deadline extended more than this many times'),
    ('unexplained_outflow_days',   '7',  'INT',     'UNEXPLAINED_OUTFLOW: outflow not fully explained (allocations + evidence) after this many days'),
    ('transfer_unpaired_days',     '3',  'INT',     'TRANSFER_MISMATCH: TRANSFER_OUT with no paired TRANSFER_IN after this many days'),
    ('overhead_max_pct',           '15', 'DECIMAL', 'HIGH_OVERHEAD: operating cost above this % of total outflow'),
    ('intent_ttl_minutes',         '30', 'INT',     'A payment intent (QR) expires this many minutes after creation'),
    ('transfer_pair_window_days',  '3',  'INT',     'Ingestion pairs the two halves of a transfer only within this many days'),
    ('flag_reopen_days',           '30', 'INT',     'After an auditor resolves or dismisses a flag, the same flag is not raised again for this many days')
AS new
ON DUPLICATE KEY UPDATE config_value = new.config_value, value_type = new.value_type, description = new.description;
