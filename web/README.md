# Bản thử nghiệm Sao kê thiện nguyện

Mở [trang web trên máy tính](http://127.0.0.1:5000/) khi Flask đang chạy. Trên máy Windows đã được cấu hình, chạy lệnh sau tại thư mục gốc của dự án để khởi động lại trang web.

```powershell
.\web\start.cmd
```

Lệnh này chạy được trong PowerShell và Command Prompt. Tệp `start.cmd` cho phép chạy tập lệnh khởi động trong tiến trình PowerShell riêng, không thay đổi chính sách thực thi của hệ thống.

Tập lệnh sẽ khởi động MySQL cục bộ nếu thư mục dữ liệu thử nghiệm đã tồn tại và cổng 3307 đang trống. Flask chạy trong cửa sổ dòng lệnh. Nhấn Ctrl+C để dừng Flask. Sử dụng lệnh sau để dừng cơ sở dữ liệu thử nghiệm riêng biệt.

```powershell
mysqladmin --defaults-file=".\.mysql-demo\local.ini" shutdown
```

## Tài khoản và chiến dịch

Trang [Tin tức](http://127.0.0.1:5000/#blog) hiển thị 5 chiến dịch công khai đã mở gần nhất, trừ các chiến dịch đã hủy. Ngày mở quỹ (`collect_start`) và ngày đóng quỹ (`collect_end`) là ngày đầu và ngày cuối nhận ủng hộ, hiển thị theo định dạng `dd/mm/yyyy`. Nếu trùng ngày mở, chiến dịch có mã lớn hơn được xếp trước.

- Chọn [Đăng ký](http://127.0.0.1:5000/#register) để tạo tài khoản hoặc [Đăng nhập](http://127.0.0.1:5000/#login) bằng tài khoản mẫu `an.nguyen@example.com` với mật khẩu `Demo@2026`. Chọn **Ghi nhớ đăng nhập** để duy trì phiên khi đóng trình duyệt. Để đăng xuất, mở trình đơn tên tài khoản ở đầu trang.
- Chọn **Ủng hộ** ở một chiến dịch đang quyên góp. Trang web sử dụng tài khoản đã đăng nhập. MySQL lưu mã tham chiếu duy nhất cùng thời điểm hết hạn. Sao kê hiển thị các giao dịch ngân hàng đã ghi nhận.
- Chọn [Mở chiến dịch](http://127.0.0.1:5000/#request) để gửi đề xuất. Nếu bạn chưa đăng nhập, trang web sẽ đưa bạn trở lại biểu mẫu sau khi đăng nhập hoặc đăng ký. Mục **Yêu cầu của tôi** hiển thị trạng thái các đề xuất của tài khoản hiện tại. Đề xuất mới được lưu trong bảng `campaign_request` với trạng thái `PENDING`. Bản thử nghiệm chưa có màn hình quản trị để duyệt và công khai chiến dịch.

Biểu mẫu liên hệ chỉ được xử lý trong trình duyệt.

## Giả lập ngân hàng (webhook)

Ngân hàng báo giao dịch qua `POST /webhook/bank`. Mỗi lời gọi phải được ký bằng HMAC-SHA256 với `WEBHOOK_SECRET` trong `.env` (D-041, xem [interface-contract.md §5](../docs/design/interface-contract.md)). Chữ ký sai, nội dung bị sửa hoặc dấu thời gian quá 5 phút đều bị từ chối với mã `401`; khi `WEBHOOK_SECRET` vẫn là `change-me`, mọi lời gọi bị từ chối. Webhook kết nối bằng người dùng MySQL `web_webhook`, chỉ được chạy `sp_ingest_bank_event`.

Khi Flask đang chạy, gửi một giao dịch đã ký từ thư mục gốc của dự án. Ghi mã tham chiếu `DN…` của lượt ủng hộ vào `--content` để giao dịch khớp với lượt ủng hộ đó.

```powershell
python -m web.mock_bank --bin 970436 --account 1031000001 --amount 500000 --content "DN453E4C6C ung ho"
python -m web.mock_bank --bin 970436 --account 1031000001 --direction OUT --amount 300000 --counterparty-bin 970422 --counterparty-account 5550001111 --counterparty-name "CONG TY VAT TU"
```

Gửi lại cùng `--txn-id` sẽ nhận `DUPLICATE`: giao dịch chỉ được ghi một lần (D-005).

## Kiểm tra cơ sở dữ liệu bằng terminal

Khi MySQL đang chạy, mở một terminal khác tại thư mục gốc của dự án và kết nối bằng lệnh sau. Lệnh dùng được trong cả PowerShell và Command Prompt (CMD).

```bat
mysql --defaults-file=".\.mysql-demo\local.ini" donation_statement
```

Sau khi thấy dấu nhắc `mysql>`, nhập các câu lệnh SQL dưới đây. Thay giá trị `1` trong `WHERE` bằng mã chiến dịch muốn kiểm tra.

### Xem các bảng và cấu trúc

```sql
SHOW DATABASES;
SHOW TABLES;
DESCRIBE campaign;
SHOW CREATE TABLE campaign;
SELECT * FROM campaign LIMIT 5;
```

### Xem người dùng

```sql
SELECT u.user_id, p.display_name, u.email, u.role, u.status,
       u.created_at, u.last_login_at
FROM user_account AS u
JOIN party AS p ON p.party_id = u.person_party_id
ORDER BY u.user_id DESC;
```

### Xem các chiến dịch từ thiện

```sql
SELECT campaign_id, title, collect_start, collect_end,
       target_amount, status
FROM campaign
ORDER BY collect_start DESC, campaign_id DESC;

-- Xem chi tiết một chiến dịch
SELECT * FROM campaign WHERE campaign_id = 1;

-- Tổng số tiền ủng hộ, tiền nhận, tiền chi và số dư của các chiến dịch công khai
SELECT campaign_id, title, received, total_out, refunded, held
FROM v_campaign_balance;
```

### Xem các khoản ủng hộ đã được ngân hàng ghi nhận

```sql
SELECT campaign_id, txn_id, donor_display, amount, occurred_at
FROM v_public_statement
WHERE txn_type IN ('DONATION', 'ANONYMOUS_IN')
ORDER BY occurred_at DESC, txn_id DESC
LIMIT 20;
```

### Xem yêu cầu thanh toán

Mỗi yêu cầu có mã tham chiếu, số tiền dự kiến và thời hạn thanh toán. Cột `confirmed_txn_id` có giá trị khi đã có giao dịch ngân hàng khớp với yêu cầu.

```sql
SELECT i.intent_id, i.ref_code, i.campaign_id, i.donor_user_id,
       i.expected_amount, i.created_at, i.expires_at,
       t.txn_id AS confirmed_txn_id
FROM payment_intent AS i
LEFT JOIN bank_transaction AS t ON t.intent_id = i.intent_id
ORDER BY i.created_at DESC, i.intent_id DESC
LIMIT 20;
```

### Xem sao kê của một chiến dịch

```sql
SELECT txn_id, occurred_at, txn_type, direction, amount, donor_display
FROM v_public_statement
WHERE campaign_id = 1
ORDER BY occurred_at DESC, txn_id DESC
LIMIT 50;
```

### Xem yêu cầu mở chiến dịch

```sql
SELECT request_id, user_id, title, target_amount, status, submitted_at
FROM campaign_request
ORDER BY submitted_at DESC, request_id DESC;
```

### Thoát MySQL

```sql
EXIT;
```

## Cài đặt trên bản sao khác của dự án

Sau khi cài đặt Python 3.11 trở lên và MySQL 8, chạy các lệnh sau từ thư mục gốc của dự án.

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r web/requirements.txt
Copy-Item .env.example .env
```

Cấu hình địa chỉ máy chủ MySQL, cổng, tên cơ sở dữ liệu, mật khẩu của các tài khoản `web_public` và `web_user`, cùng khóa `FLASK_SECRET_KEY` ngẫu nhiên trong tệp `.env` mới.

Trang web chỉ gọi các view và thủ tục của phần cơ sở dữ liệu (B): `v_campaign_balance`, `v_public_statement`, `sp_register_user`, `sp_login`, `sp_get_my_profile`, `sp_create_payment_intent`, cùng `sp_request_campaign` và `sp_my_campaign_requests` cho đề xuất chiến dịch (D-040, đang đề xuất). Mật khẩu được băm trong MySQL (B3), ứng dụng không băm hay lưu mật khẩu.

Lệnh sau xóa và tạo lại toàn bộ `donation_statement` (bảng, thủ tục, trigger, view, quyền và dữ liệu mẫu), đồng thời tạo các tài khoản MySQL với mật khẩu giống trong `.env`. Không cần chạy thêm tệp cấp quyền nào khác: quyền được cấp qua các role trong `db/security/01_roles.sql`.

```powershell
mysql -u root -p --init-command="SET @pw_web_public='<DB_PUBLIC_PASSWORD>', @pw_web_user='<DB_USER_PASSWORD>', @aes_key=UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper='<ID_HASH_PEPPER>'" -e "source db/build.sql"
```

Xem thêm `db/security/README.md` (các tài khoản khác) và `db/seed/README.md` (tài khoản mẫu, kịch bản dữ liệu).

Khi MySQL đang chạy, khởi động Flask bằng lệnh `.\.venv\Scripts\python.exe -m flask --app web.app run`.

Trang web sử dụng ảnh minh họa từ các bài viết về hoạt động thiện nguyện tại Việt Nam. Đường dẫn ảnh, bài viết gốc và tên nguồn được lưu trong `static/photos.js`. Các ảnh WebP trong `static/images/vn-*.webp` được dùng khi ảnh trực tuyến không tải được. Các chiến dịch trong cơ sở dữ liệu là giả định.
