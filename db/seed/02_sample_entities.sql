-- db/seed/02_sample_entities.sql : sample entities, task A4 part 1. DEMO DATA ONLY (see db/seed/README.md).
-- Loaded by db/build.sql into a fresh database. Plain INSERTs; money comes later through B's procedures (part 2).
--
-- Dates are relative to the build day (@d0), so the scenarios (retention after the deadline, active collection, ...)
-- stay valid whenever the database is rebuilt.
--
-- Sensitive fields (national ID, phone) are encrypted exactly as B does it (D-029, member-b guide B3 §2):
--   value = IV(16 bytes) + AES_ENCRYPT(text, @aes_key, IV), aes-256-cbc;  hash = SHA2(@hash_pepper + id, 256).
-- The key and pepper are never in a committed file. Pass the same values as your .env:
--   mysql -u root -p --init-command="SET @aes_key = UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper = '<ID_HASH_PEPPER>'" < db/build.sql
-- Without them the build still works, but persons have no encrypted ID/phone (a NOTE row says so).
--
-- Ids are explicit so part 2, the tests and the demo script can refer to them:
--   persons 1-24 (user_id = party_id), organizations 25-28, campaigns 1-14 (account_id = campaign_id), projects 1-24.

-- Guard: refuse to load twice (rebuild with db/build.sql instead of duplicating).
DROP PROCEDURE IF EXISTS tmp_seed_guard;
DELIMITER //
CREATE PROCEDURE tmp_seed_guard()
BEGIN
    IF EXISTS (SELECT 1 FROM party WHERE party_id = 1) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Sample data already loaded; rebuild with db/build.sql';
    END IF;
END //
DELIMITER ;
CALL tmp_seed_guard();
DROP PROCEDURE tmp_seed_guard;

SET @d0 = CURDATE();
SET SESSION block_encryption_mode = 'aes-256-cbc';

-- ───────────────────── Parties ─────────────────────
INSERT INTO party (party_id, party_type, display_name, created_at) VALUES
    -- staff
    ( 1, 'PERSON', 'Trần Quốc Bảo',            @d0 - INTERVAL 400 DAY),   -- admin
    ( 2, 'PERSON', 'Lê Thị Thu Hà',            @d0 - INTERVAL 400 DAY),   -- auditor
    -- authorized persons (KYC approved)
    ( 3, 'PERSON', 'Tuấn Travel',              @d0 - INTERVAL 300 DAY),   -- KOL A: retention, extensions, draft
    ( 4, 'PERSON', 'Lan Anh Vlog',             @d0 - INTERVAL 300 DAY),   -- KOL B: unexplained, overhead, cancelled
    ( 5, 'PERSON', 'Khánh Thiện Nguyện',       @d0 - INTERVAL 300 DAY),   -- KOL C: 3 campaigns (owner retention)
    ( 6, 'PERSON', 'Võ Thị Mai',               @d0 - INTERVAL 380 DAY),   -- manager of org 25
    ( 7, 'PERSON', 'Hoàng Đức Long',           @d0 - INTERVAL 380 DAY),   -- manager of orgs 26, 27
    -- pending KYC
    ( 8, 'PERSON', 'Bùi Thanh Tâm',            @d0 - INTERVAL 10 DAY),
    ( 9, 'PERSON', 'Đặng Thu Trang',           @d0 - INTERVAL 5 DAY),
    -- donors
    (10, 'PERSON', 'Nguyễn Văn An',            @d0 - INTERVAL 250 DAY),
    (11, 'PERSON', 'Trần Thị Bích Ngọc',       @d0 - INTERVAL 245 DAY),
    (12, 'PERSON', 'Lê Hoàng Nam',             @d0 - INTERVAL 240 DAY),
    (13, 'PERSON', 'Phạm Thị Hồng Nhung',      @d0 - INTERVAL 230 DAY),
    (14, 'PERSON', 'Huỳnh Minh Khoa',          @d0 - INTERVAL 220 DAY),
    (15, 'PERSON', 'Phan Thị Kim Oanh',        @d0 - INTERVAL 210 DAY),
    (16, 'PERSON', 'Vũ Đình Phúc',             @d0 - INTERVAL 200 DAY),
    (17, 'PERSON', 'Đỗ Thị Quỳnh',             @d0 - INTERVAL 180 DAY),
    (18, 'PERSON', 'Ngô Quang Sơn',            @d0 - INTERVAL 160 DAY),
    (19, 'PERSON', 'Dương Thị Thảo',           @d0 - INTERVAL 140 DAY),
    (20, 'PERSON', 'Lý Văn Thịnh',             @d0 - INTERVAL 120 DAY),
    (21, 'PERSON', 'Trịnh Thị Uyên',           @d0 - INTERVAL 100 DAY),
    (22, 'PERSON', 'Mai Xuân Vinh',            @d0 - INTERVAL 80 DAY),
    (23, 'PERSON', 'Cao Thị Yến',              @d0 - INTERVAL 60 DAY),
    (24, 'PERSON', 'Tạ Quang Huy',             @d0 - INTERVAL 30 DAY),
    -- organizations (fictional)
    (25, 'ORGANIZATION', 'Quỹ Từ thiện Ánh Dương',          @d0 - INTERVAL 370 DAY),
    (26, 'ORGANIZATION', 'Quỹ Vì Trẻ Em Vùng Cao',          @d0 - INTERVAL 360 DAY),
    (27, 'ORGANIZATION', 'Nhóm Thiện Nguyện Mái Ấm',        @d0 - INTERVAL 350 DAY),
    (28, 'ORGANIZATION', 'CLB Thiện Nguyện Hướng Dương',    @d0 - INTERVAL 3 DAY);   -- not verified yet

INSERT INTO person (party_id, full_name, date_of_birth)
SELECT party_id, full_name, dob FROM (
    SELECT  1 party_id, 'Trần Quốc Bảo' full_name,        DATE '1985-03-12' dob UNION ALL
    SELECT  2, 'Lê Thị Thu Hà',            DATE '1988-07-25' UNION ALL
    SELECT  3, 'Nguyễn Hoàng Minh Tuấn',   DATE '1992-01-08' UNION ALL
    SELECT  4, 'Phạm Ngọc Lan Anh',        DATE '1995-11-30' UNION ALL
    SELECT  5, 'Đỗ Văn Khánh',             DATE '1990-05-17' UNION ALL
    SELECT  6, 'Võ Thị Mai',               DATE '1979-09-02' UNION ALL
    SELECT  7, 'Hoàng Đức Long',           DATE '1983-12-20' UNION ALL
    SELECT  8, 'Bùi Thanh Tâm',            DATE '1998-04-14' UNION ALL
    SELECT  9, 'Đặng Thu Trang',           DATE '2000-08-09' UNION ALL
    SELECT 10, 'Nguyễn Văn An',            NULL UNION ALL
    SELECT 11, 'Trần Thị Bích Ngọc',       NULL UNION ALL
    SELECT 12, 'Lê Hoàng Nam',             NULL UNION ALL
    SELECT 13, 'Phạm Thị Hồng Nhung',      NULL UNION ALL
    SELECT 14, 'Huỳnh Minh Khoa',          NULL UNION ALL
    SELECT 15, 'Phan Thị Kim Oanh',        NULL UNION ALL
    SELECT 16, 'Vũ Đình Phúc',             NULL UNION ALL
    SELECT 17, 'Đỗ Thị Quỳnh',             NULL UNION ALL
    SELECT 18, 'Ngô Quang Sơn',            NULL UNION ALL
    SELECT 19, 'Dương Thị Thảo',           NULL UNION ALL
    SELECT 20, 'Lý Văn Thịnh',             NULL UNION ALL
    SELECT 21, 'Trịnh Thị Uyên',           NULL UNION ALL
    SELECT 22, 'Mai Xuân Vinh',            NULL UNION ALL
    SELECT 23, 'Cao Thị Yến',              NULL UNION ALL
    SELECT 24, 'Tạ Quang Huy',             NULL
) p;

-- ───────────────────── Accounts (demo password for everyone: Demo@2026) ─────────────────────
INSERT INTO user_account (user_id, person_party_id, email, password_salt, password_hash, role, created_at, last_login_at)
SELECT p.party_id, p.party_id, e.email, REPEAT('0', 32), REPEAT('0', 64),
       CASE p.party_id WHEN 1 THEN 'ADMIN' WHEN 2 THEN 'AUDITOR' ELSE 'USER' END,
       pa.created_at, @d0 - INTERVAL (p.party_id % 7) DAY + INTERVAL 9 HOUR
FROM person p
JOIN party pa ON pa.party_id = p.party_id
JOIN (
    SELECT  1 id, 'admin@example.com' email UNION ALL SELECT  2, 'auditor@example.com' UNION ALL
    SELECT  3, 'tuan.travel@example.com'    UNION ALL SELECT  4, 'lananh.vlog@example.com' UNION ALL
    SELECT  5, 'khanh.thiennguyen@example.com' UNION ALL SELECT 6, 'mai.vo@example.com' UNION ALL
    SELECT  7, 'long.hoang@example.com'     UNION ALL SELECT  8, 'tam.bui@example.com' UNION ALL
    SELECT  9, 'trang.dang@example.com'     UNION ALL SELECT 10, 'an.nguyen@example.com' UNION ALL
    SELECT 11, 'ngoc.tran@example.com'      UNION ALL SELECT 12, 'nam.le@example.com' UNION ALL
    SELECT 13, 'nhung.pham@example.com'     UNION ALL SELECT 14, 'khoa.huynh@example.com' UNION ALL
    SELECT 15, 'oanh.phan@example.com'      UNION ALL SELECT 16, 'phuc.vu@example.com' UNION ALL
    SELECT 17, 'quynh.do@example.com'       UNION ALL SELECT 18, 'son.ngo@example.com' UNION ALL
    SELECT 19, 'thao.duong@example.com'     UNION ALL SELECT 20, 'thinh.ly@example.com' UNION ALL
    SELECT 21, 'uyen.trinh@example.com'     UNION ALL SELECT 22, 'vinh.mai@example.com' UNION ALL
    SELECT 23, 'yen.cao@example.com'        UNION ALL SELECT 24, 'huy.ta@example.com'
) e ON e.id = p.party_id;

-- Salted SHA-256, same scheme as B3 / sp_login: hash = SHA2(salt + password, 256). Two steps so salt and hash agree.
UPDATE user_account SET password_salt = HEX(RANDOM_BYTES(16)) WHERE user_id BETWEEN 1 AND 24;
UPDATE user_account SET password_hash = SHA2(CONCAT(password_salt, 'Demo@2026'), 256) WHERE user_id BETWEEN 1 AND 24;
UPDATE user_account SET status = 'LOCKED' WHERE user_id = 24;   -- one locked account for the admin user page

-- ───────────────────── KYC: national ID + phone (encrypted), request history ─────────────────────
CREATE TEMPORARY TABLE tmp_kyc (party_id BIGINT UNSIGNED PRIMARY KEY, national_id CHAR(12), phone VARCHAR(15));
INSERT INTO tmp_kyc VALUES
    (3, '001092001234', '0912345601'), (4, '079195004321', '0912345602'), (5, '036090007788', '0912345603'),
    (6, '001179002468', '0912345604'), (7, '038083001357', '0912345605'), (8, '040098009876', '0912345606'),
    (9, '001300005555', '0912345607');

-- Step 1 writes the IV (and the hash, so the enc/hash pair CHECK holds); step 2 appends the ciphertext made with that IV.
UPDATE person p JOIN tmp_kyc k ON k.party_id = p.party_id
SET p.national_id_enc  = RANDOM_BYTES(16),
    p.national_id_hash = SHA2(CONCAT(@hash_pepper, k.national_id), 256),
    p.phone_enc        = RANDOM_BYTES(16)
WHERE @aes_key IS NOT NULL AND @hash_pepper IS NOT NULL;
UPDATE person p JOIN tmp_kyc k ON k.party_id = p.party_id
SET p.national_id_enc = CONCAT(p.national_id_enc, AES_ENCRYPT(k.national_id, @aes_key, p.national_id_enc)),
    p.phone_enc       = CONCAT(p.phone_enc, AES_ENCRYPT(k.phone, @aes_key, p.phone_enc))
WHERE @aes_key IS NOT NULL AND @hash_pepper IS NOT NULL;
DROP TEMPORARY TABLE tmp_kyc;
SELECT IF(@aes_key IS NULL OR @hash_pepper IS NULL,
          'NOTE  sample persons have no encrypted national ID / phone: @aes_key / @hash_pepper not set (see db/seed/README.md)',
          'OK    sample national IDs and phones encrypted') AS seed_note;

INSERT INTO kyc_request (person_party_id, document_url, submitted_at, status, reviewed_by_user_id, reviewed_at, review_note) VALUES
    (3, 'https://files.example.com/kyc/3-cccd.jpg',   @d0 - INTERVAL 290 DAY, 'APPROVED', 1, @d0 - INTERVAL 289 DAY, NULL),
    (4, 'https://files.example.com/kyc/4-cccd.jpg',   @d0 - INTERVAL 290 DAY, 'APPROVED', 1, @d0 - INTERVAL 288 DAY, NULL),
    (5, 'https://files.example.com/kyc/5-cccd-a.jpg', @d0 - INTERVAL 295 DAY, 'REJECTED', 1, @d0 - INTERVAL 294 DAY, 'Ảnh CCCD bị mờ, không đọc được số'),
    (5, 'https://files.example.com/kyc/5-cccd-b.jpg', @d0 - INTERVAL 292 DAY, 'APPROVED', 1, @d0 - INTERVAL 291 DAY, NULL),
    (6, 'https://files.example.com/kyc/6-cccd.jpg',   @d0 - INTERVAL 375 DAY, 'APPROVED', 1, @d0 - INTERVAL 374 DAY, NULL),
    (7, 'https://files.example.com/kyc/7-cccd.jpg',   @d0 - INTERVAL 375 DAY, 'APPROVED', 1, @d0 - INTERVAL 373 DAY, NULL),
    (8, 'https://files.example.com/kyc/8-cccd.jpg',   @d0 - INTERVAL 2 DAY,   'PENDING',  NULL, NULL, NULL),
    (9, 'https://files.example.com/kyc/9-cccd.jpg',   @d0 - INTERVAL 1 DAY,   'PENDING',  NULL, NULL, NULL);

-- ───────────────────── Organizations & members ─────────────────────
INSERT INTO organization (party_id, legal_name, registration_no, address, contact_email,
                          created_by_user_id, verified_by_user_id, verified_at) VALUES
    (25, 'Quỹ Từ thiện Ánh Dương',          'QTT-2019-0457', '12 Lê Lợi, Quận 1, TP. Hồ Chí Minh',  'lienhe@anhduong.example.com',   6, 1, @d0 - INTERVAL 365 DAY),
    (26, 'Quỹ Vì Trẻ Em Vùng Cao',          'QTT-2020-0912', '45 Trần Phú, TP. Hà Giang',            'contact@treemvungcao.example.com', 7, 1, @d0 - INTERVAL 355 DAY),
    (27, 'Nhóm Thiện Nguyện Mái Ấm',        'NTN-2021-0133', '8 Nguyễn Huệ, TP. Huế',               'maiam@example.com',             7, 1, @d0 - INTERVAL 345 DAY),
    (28, 'CLB Thiện Nguyện Hướng Dương',    'CLB-2026-0021', '102 Bạch Mai, Hà Nội',                'huongduong@example.com',        4, NULL, NULL);

INSERT INTO org_member (org_party_id, person_party_id, member_role, added_at) VALUES
    (25, 6, 'MANAGER', @d0 - INTERVAL 370 DAY),
    (25, 7, 'MEMBER',  @d0 - INTERVAL 200 DAY),
    (26, 7, 'MANAGER', @d0 - INTERVAL 360 DAY),
    (26, 6, 'MEMBER',  @d0 - INTERVAL 150 DAY),
    (27, 7, 'MANAGER', @d0 - INTERVAL 350 DAY),
    (28, 4, 'MANAGER', @d0 - INTERVAL 3 DAY);

-- ───────────────────── Campaigns ─────────────────────
-- Scenario column = what part 2 (money) and A5 (flags) will make visible; see db/seed/README.md.
INSERT INTO campaign (campaign_id, owner_party_id, title, description, target_amount,
                      collect_start, collect_end, disburse_deadline, status, created_by_user_id, created_at, activated_at, closed_at)
SELECT c.id, c.owner, c.title, c.descr, c.target,
       @d0 + INTERVAL c.cs DAY, @d0 + INTERVAL c.ce DAY, @d0 + INTERVAL c.dd DAY,
       c.st, c.creator, @d0 + INTERVAL LEAST(c.cs - 5, -3) DAY,   -- never created in the future
       IF(c.st IN ('ACTIVE','CLOSED'), TIMESTAMP(@d0 + INTERVAL (c.cs - 1) DAY, '10:00:00'), NULL),
       IF(c.st IN ('CLOSED','CANCELLED'), TIMESTAMP(@d0 + INTERVAL c.cs DAY, '15:00:00'), NULL)
FROM (
    --       id owner title                                   description                                                         target       cs    ce    dd  status     creator
    SELECT  1 id, 25 owner, 'Lũ miền Trung 2026' title, 'Cứu trợ khẩn cấp và tái thiết sau lũ cho các tỉnh miền Trung: gạo, nước, sửa nhà, học bổng.' descr,
            800000000 target, -60 cs, 20 ce, 90 dd, 'ACTIVE' st, 6 creator UNION ALL
    SELECT  2, 3,  'Áo ấm cho em vùng cao 2026',     'Áo ấm, chăn, giày cho học sinh các điểm trường vùng cao phía Bắc.',                                  250000000, -200, -120, -60, 'ACTIVE', 3 UNION ALL
    SELECT  3, 3,  'Xây cầu dân sinh bản Nà Ngần',   'Xây cây cầu bê tông thay cầu khỉ cho 120 hộ dân qua suối.',                                          500000000, -160,   20,  50, 'ACTIVE', 3 UNION ALL
    SELECT  4, 4,  'Bữa cơm 0 đồng Sài Gòn',         'Duy trì bếp ăn 0 đồng cho người lao động nghèo và bệnh nhân.',                                       150000000,  -90,   30,  60, 'ACTIVE', 4 UNION ALL
    SELECT  5, 26, 'Trường học cho em Hà Giang',     'Xây 2 phòng học bán trú và mua bàn ghế cho điểm trường Lũng Cú.',                                    600000000, -100,   15,  80, 'ACTIVE', 7 UNION ALL
    SELECT  6, 27, 'Tủ sách cộng đồng',              'Tủ sách thiếu nhi cho 10 nhà văn hoá thôn.',                                                          80000000,  -80,  -20,  30, 'ACTIVE', 7 UNION ALL
    SELECT  7, 4,  'Hỗ trợ bệnh nhi ung thư',        'Chi phí điều trị và dinh dưỡng cho bệnh nhi tại khoa Nhi.',                                          350000000,  -70,   30,  90, 'ACTIVE', 4 UNION ALL
    SELECT  8, 5,  'Mùa đông ấm 2026 - Đợt 1',       'Chăn ấm cho người già neo đơn, đợt 1.',                                                               100000000, -180, -120, -70, 'ACTIVE', 5 UNION ALL
    SELECT  9, 5,  'Mùa đông ấm 2026 - Đợt 2',       'Chăn ấm cho người già neo đơn, đợt 2.',                                                               100000000, -150, -100, -50, 'ACTIVE', 5 UNION ALL
    SELECT 10, 5,  'Mùa đông ấm 2026 - Đợt 3',       'Chăn ấm cho người già neo đơn, đợt 3.',                                                               100000000,  -60,   60, 150, 'ACTIVE', 5 UNION ALL
    SELECT 11, 26, 'Quỹ học bổng Ươm Mầm',           'Học bổng năm học 2026-2027 cho học sinh dân tộc thiểu số.',                                          350000000, -120,   45, 120, 'ACTIVE', 7 UNION ALL
    SELECT 12, 25, 'Nước sạch cho bản Phìn Hồ',      'Bể chứa và đường ống dẫn nước sạch cho 60 hộ dân.',                                                   230000000, -120,  -60, -20, 'ACTIVE', 6 UNION ALL
    SELECT 13, 3,  'Tết ấm 2027',                    'Quà Tết cho hộ nghèo (đang soạn, chưa kích hoạt).',                                                   100000000,   20,   60,  90, 'DRAFT',  3 UNION ALL
    SELECT 14, 4,  'Mổ tim cho bé Na',               'Đã huỷ trước khi kích hoạt: gia đình nhận được tài trợ của bệnh viện.',                              200000000,  -40,   20,  50, 'CANCELLED', 4
) c;

-- One dedicated, public account per campaign (BR-10); verified by the admin before activation (BR-11).
INSERT INTO monitored_bank_account (account_id, campaign_id, bank_bin, account_number, holder_name, verified_by_user_id, verified_at)
SELECT a.id, a.id, a.bin, a.num, a.holder,
       IF(c.status = 'DRAFT', NULL, 1),
       IF(c.status = 'DRAFT', NULL, c.created_at + INTERVAL 2 DAY)
FROM (
    SELECT  1 id, '970436' bin, '1031000001' num, 'QUY TU THIEN ANH DUONG' holder UNION ALL
    SELECT  2, '970422', '0801000002', 'NGUYEN HOANG MINH TUAN' UNION ALL
    SELECT  3, '970407', '1903000003', 'NGUYEN HOANG MINH TUAN' UNION ALL
    SELECT  4, '970418', '2151000004', 'PHAM NGOC LAN ANH' UNION ALL
    SELECT  5, '970405', '3100000005', 'QUY VI TRE EM VUNG CAO' UNION ALL
    SELECT  6, '970415', '1080000006', 'NHOM THIEN NGUYEN MAI AM' UNION ALL
    SELECT  7, '970432', '2280000007', 'PHAM NGOC LAN ANH' UNION ALL
    SELECT  8, '970416', '1610000008', 'DO VAN KHANH' UNION ALL
    SELECT  9, '970416', '1610000009', 'DO VAN KHANH' UNION ALL
    SELECT 10, '970416', '1610000010', 'DO VAN KHANH' UNION ALL
    SELECT 11, '970423', '0400000011', 'QUY VI TRE EM VUNG CAO' UNION ALL
    SELECT 12, '970436', '1031000012', 'QUY TU THIEN ANH DUONG' UNION ALL
    SELECT 13, '970403', '0600000013', 'NGUYEN HOANG MINH TUAN' UNION ALL
    SELECT 14, '970422', '0801000014', 'PHAM NGOC LAN ANH'
) a JOIN campaign c ON c.campaign_id = a.id;

-- ───────────────────── Projects (sub-budgets) ─────────────────────
INSERT INTO project (project_id, campaign_id, name, description, original_budget, status, created_at)
SELECT p.id, p.cid, p.name, p.descr, p.budget, p.st, c.created_at + INTERVAL 1 DAY
FROM (
    SELECT  1 id,  1 cid, 'Gạo và nước uống' name, 'Phát gạo, nước đóng chai cho hộ bị cô lập' descr, 300000000 budget, 'IN_PROGRESS' st UNION ALL
    SELECT  2,  1, 'Sửa nhà sau lũ',            'Hỗ trợ vật liệu sửa nhà bị hư hỏng',              200000000, 'IN_PROGRESS' UNION ALL
    SELECT  3,  1, 'Học bổng vùng lũ',          'Học bổng cho học sinh có nhà bị ảnh hưởng',        100000000, 'PLANNED' UNION ALL
    SELECT  4,  2, 'Áo ấm và chăn',             NULL,                                               150000000, 'IN_PROGRESS' UNION ALL
    SELECT  5,  2, 'Giày và mũ len',            NULL,                                                50000000, 'PLANNED' UNION ALL
    SELECT  6,  3, 'Vật liệu xây cầu',          'Xi măng, thép, đá',                                400000000, 'IN_PROGRESS' UNION ALL
    SELECT  7,  3, 'Nhân công',                 NULL,                                               100000000, 'PLANNED' UNION ALL
    SELECT  8,  4, 'Gạo và thực phẩm',          NULL,                                               120000000, 'IN_PROGRESS' UNION ALL
    SELECT  9,  4, 'Gas và dụng cụ bếp',        NULL,                                                30000000, 'IN_PROGRESS' UNION ALL
    SELECT 10,  5, 'Xây phòng học bán trú',     '2 phòng học, mái tôn chống nóng',                  500000000, 'IN_PROGRESS' UNION ALL
    SELECT 11,  5, 'Bàn ghế học sinh',          NULL,                                                80000000, 'PLANNED' UNION ALL
    SELECT 12,  6, 'Sách thiếu nhi',            NULL,                                                60000000, 'IN_PROGRESS' UNION ALL
    SELECT 13,  6, 'Kệ sách',                   NULL,                                                20000000, 'PLANNED' UNION ALL
    SELECT 14,  7, 'Chi phí điều trị',          NULL,                                               300000000, 'IN_PROGRESS' UNION ALL
    SELECT 15,  7, 'Dinh dưỡng',                NULL,                                                50000000, 'IN_PROGRESS' UNION ALL
    SELECT 16,  8, 'Chăn ấm đợt 1',             NULL,                                               100000000, 'COMPLETED' UNION ALL
    SELECT 17,  9, 'Chăn ấm đợt 2',             NULL,                                               100000000, 'IN_PROGRESS' UNION ALL
    SELECT 18, 10, 'Chăn ấm đợt 3',             NULL,                                               100000000, 'PLANNED' UNION ALL
    SELECT 19, 11, 'Học bổng năm học 2026-2027', NULL,                                              300000000, 'IN_PROGRESS' UNION ALL
    SELECT 20, 11, 'Đồ dùng học tập',           NULL,                                                50000000, 'PLANNED' UNION ALL
    SELECT 21, 12, 'Bể chứa nước',              NULL,                                               150000000, 'COMPLETED' UNION ALL
    SELECT 22, 12, 'Đường ống dẫn nước',        NULL,                                                80000000, 'COMPLETED' UNION ALL
    SELECT 23, 13, 'Quà Tết',                   NULL,                                               100000000, 'PLANNED' UNION ALL
    SELECT 24, 14, 'Chi phí phẫu thuật',        NULL,                                               200000000, 'CANCELLED'
) p JOIN campaign c ON c.campaign_id = p.cid;

-- Normal budget revisions (with reasons). The "budget patched after overspending" one is created in part 2,
-- after the outflows exist, so its timing is real.
INSERT INTO budget_revision (project_id, old_budget, new_budget, reason, revised_by_user_id, revised_at) VALUES
    ( 2, 200000000, 250000000, 'Thêm 5 hộ có nhà bị sập hoàn toàn sau đợt lũ thứ hai', 6, @d0 - INTERVAL 30 DAY),
    (19, 300000000, 280000000, 'Nhận thêm học bổng tài trợ từ doanh nghiệp, giảm phần quỹ chi', 7, @d0 - INTERVAL 40 DAY);

-- ───────────────────── Period extensions ─────────────────────
-- Campaign 3 was extended 4 times (REPEATED_EXTENSION scenario). Each row moves both dates 30 days later and was
-- made before the old date passed (BR-13). The last new_* values equal the campaign's current dates.
INSERT INTO campaign_period_history (campaign_id, old_collect_end, new_collect_end, old_disburse_deadline, new_disburse_deadline,
                                     reason, changed_by_user_id, changed_at)
SELECT 3, @d0 + INTERVAL e.oc DAY, @d0 + INTERVAL (e.oc + 30) DAY, @d0 + INTERVAL e.od DAY, @d0 + INTERVAL (e.od + 30) DAY,
       e.reason, 3, TIMESTAMP(@d0 + INTERVAL e.at DAY, '20:00:00')
FROM (
    SELECT -100 oc, -70 od, -105 at, 'Chưa đủ tiền mua vật liệu, kéo dài thêm 1 tháng' reason UNION ALL
    SELECT  -70, -40,  -75, 'Mùa mưa, chưa thi công được' UNION ALL
    SELECT  -40, -10,  -45, 'Chờ giấy phép của xã' UNION ALL
    SELECT  -10,  20,  -15, 'Nhà thầu đổi lịch'
) e;
-- Campaign 11: one ordinary extension.
INSERT INTO campaign_period_history (campaign_id, old_collect_end, new_collect_end, old_disburse_deadline, new_disburse_deadline,
                                     reason, changed_by_user_id, changed_at)
VALUES (11, @d0 + INTERVAL 15 DAY, @d0 + INTERVAL 45 DAY, @d0 + INTERVAL 90 DAY, @d0 + INTERVAL 120 DAY,
        'Kéo dài để kịp đợt xét học bổng học kỳ 2', 7, TIMESTAMP(@d0 - INTERVAL 10 DAY, '09:30:00'));
