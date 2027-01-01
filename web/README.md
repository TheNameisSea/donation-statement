# Bản thử nghiệm Sao kê thiện nguyện

Mở [trang web trên máy tính](http://127.0.0.1:5000/) khi Flask đang chạy. Trên máy Windows đã được cấu hình, chạy lệnh sau tại thư mục gốc của dự án để khởi động lại trang web.

```powershell
.\web\start.cmd
```

Lệnh này chạy được trong PowerShell và Command Prompt. Tệp `start.cmd` cho phép chạy tập lệnh khởi động trong tiến trình PowerShell riêng, không thay đổi chính sách thực thi của hệ thống.

Khi chưa có `.env` hoặc thiếu `DB_ADMIN_USER`, lệnh trên chạy `python -m web.demo`. Bản demo cần MySQL 8 với `mysqld` và `mysql` trên PATH. Lần đầu tự khởi tạo dữ liệu và năm tài khoản MySQL trong `.mysql-demo/web` trên cổng 3317. Các lần sau dùng lại dữ liệu đã lưu. Nhấn Ctrl+C để dừng. Kết nối bằng `mysql --defaults-file=".\.mysql-demo\web\client.ini" donation_statement`.

Khi dùng cấu hình riêng, lệnh đọc `.env` tại thư mục gốc. Với cấu hình cũ dùng cổng 3307, lệnh sau dừng máy chủ cũ.

```powershell
mysqladmin --defaults-file=".\.mysql-demo\local.ini" shutdown
```

## Tài khoản mẫu

Mở [Đăng nhập](http://127.0.0.1:5000/#login). Các tài khoản dưới đây dùng chung mật khẩu `Demo@2026` trong cơ sở dữ liệu mẫu. Chọn **Ghi nhớ đăng nhập** để duy trì phiên khi đóng trình duyệt. Để đăng xuất, mở menu tên tài khoản ở đầu trang.

| Tài khoản | Vai trò hoặc trạng thái | Nên thử |
|---|---|---|
| `an.nguyen@example.com` | Người ủng hộ | [Ủng hộ chiến dịch #1](http://127.0.0.1:5000/#donate/1), chọn ẩn danh và kiểm tra kết quả thanh toán. |
| `lananh.vlog@example.com` | Chủ chiến dịch đã xác minh | Mở [quản lý chiến dịch #4](http://127.0.0.1:5000/#manage/4) để thêm dự án, giải trình khoản chi và đính kèm chứng từ. Tài khoản này cũng quản lý chiến dịch #7 và #14. |
| `mai.vo@example.com` | Quản lý Quỹ Từ thiện Ánh Dương | Mở [quản lý chiến dịch #1](http://127.0.0.1:5000/#manage/1) để xem cách quản lý chiến dịch của tổ chức. |
| `tam.bui@example.com`, `trang.dang@example.com` | Hồ sơ xác minh danh tính đang chờ | Xem [trạng thái hồ sơ](http://127.0.0.1:5000/#me/kyc). Dùng tài khoản quản trị để duyệt hồ sơ. |
| `admin@example.com` | Quản trị viên | Mở [Quản trị hệ thống](http://127.0.0.1:5000/#admin) từ menu tài khoản để duyệt hồ sơ và đề xuất, xác minh tổ chức và ngân hàng, quản lý người dùng, điều chỉnh ngưỡng cảnh báo hoặc [giả lập giao dịch](http://127.0.0.1:5000/#admin/bank). |
| `auditor@example.com` | Kiểm toán viên | Mở [Kiểm toán](http://127.0.0.1:5000/#auditor) để xử lý cảnh báo, xem nhật ký hoặc chọn [Giao dịch](http://127.0.0.1:5000/#auditor/transactions) để điều chỉnh liên kết và ghi lý do. |
| `huy.ta@example.com` | Tài khoản bị khóa | Kiểm tra việc đăng nhập bị từ chối hoặc xem trạng thái trong [danh sách người dùng](http://127.0.0.1:5000/#admin/users) bằng tài khoản quản trị. |

Dùng các hồ sơ trình duyệt riêng để đăng nhập đồng thời với nhiều vai trò. Có thể xem [danh sách chiến dịch](http://127.0.0.1:5000/#causes) và [tra cứu khoản ủng hộ](http://127.0.0.1:5000/#lookup) khi chưa đăng nhập. Xem thêm [danh sách tài khoản mẫu](../db/seed/README.md) và [kịch bản trình diễn](../docs/demo-script.md).

## Chiến dịch và giao dịch

Trang [Tin tức](http://127.0.0.1:5000/#blog) hiển thị 5 chiến dịch công khai đã mở gần nhất, trừ các chiến dịch đã hủy. Ngày mở quỹ (`collect_start`) và ngày đóng quỹ (`collect_end`) là ngày đầu và ngày cuối nhận ủng hộ, hiển thị theo định dạng `dd/mm/yyyy`. Nếu trùng ngày mở, chiến dịch có mã lớn hơn được xếp trước.

- Chọn [Đăng ký](http://127.0.0.1:5000/#register) nếu muốn thử quy trình bằng tài khoản mới.
- Chọn **Ủng hộ** ở một chiến dịch đang quyên góp. Trang web sử dụng tài khoản đã đăng nhập. MySQL lưu mã tham chiếu duy nhất cùng thời điểm hết hạn. Sao kê hiển thị các giao dịch ngân hàng đã ghi nhận.
- Chọn [Mở chiến dịch](http://127.0.0.1:5000/#request) hoặc **Tạo chiến dịch** trong **Quản lý chiến dịch** để đến cùng một biểu mẫu. Chọn chủ quỹ đã xác minh, nhập thời gian quyên góp và tài khoản ngân hàng riêng để tạo bản nháp. Sau khi quản trị viên xác minh tài khoản, chọn **Kích hoạt** trên trang quản lý bản nháp.
- Nếu chủ quỹ chưa được xác minh, bạn có thể gửi đề xuất và theo dõi trong **Yêu cầu của tôi**. Khi đề xuất được duyệt và chủ quỹ đã được xác minh, chọn **Dùng đề xuất** để điền sẵn thông tin.
- Trong mục [Giao dịch](http://127.0.0.1:5000/#admin/transactions), quản trị viên có thể tra cứu toàn bộ giao dịch đã ghi nhận. Nhập mã giao dịch (ví dụ `#125`), mã giao dịch ngân hàng, mã ủng hộ, tên người ủng hộ, nội dung, tên chiến dịch, số tài khoản quỹ hoặc số tiền bằng chữ số. Lọc theo chiến dịch, dòng tiền, loại và khoảng ngày. Chọn **Chi tiết** để xem thông tin giao dịch, chứng từ khoản chi hoặc giao dịch đối ứng.

- Trong **Quản trị hệ thống → Chiến dịch**, lọc tài khoản ngân hàng theo **Chờ xác minh** để duyệt hoặc từ chối. Quản trị viên có thể xem cảnh báo và nhật ký. Chỉ kiểm toán viên có thể chạy kiểm tra, xử lý cảnh báo và điều chỉnh liên kết giao dịch.
- Trang [Tổ chức](http://127.0.0.1:5000/#me/organizations) hiển thị vai trò của bạn và danh sách thành viên theo từng quỹ. Mai quản lý Quỹ Từ thiện Ánh Dương và Long quản lý Quỹ Vì Trẻ Em Vùng Cao. Mỗi người là thành viên của quỹ còn lại. Chỉ quản lý của từng quỹ được sửa liên hệ, thêm hoặc gỡ thành viên, đổi vai trò và mở chiến dịch cho quỹ.
- Với cơ sở dữ liệu cũ đã cập nhật `admin_review_reasons.sql`, chạy `SOURCE db/migrations/organization_memberships.sql` trong MySQL từ thư mục gốc và khởi động lại web. Bản cài mới đã bao gồm thay đổi này.
- Khi cập nhật từ bản chưa có cột `campaign_request.reviewed_at`, chạy thêm `SOURCE db/migrations/campaign_request_review.sql` một lần trên cơ sở dữ liệu mà web đang dùng. Bản cập nhật này bổ sung thông tin xét duyệt, danh sách chiến dịch, sao kê và tra cứu khoản ủng hộ. Với bản demo, dùng `mysql --defaults-file=".mysql-demo/web/client.ini" -e "source db/migrations/campaign_request_review.sql"` từ thư mục gốc khi máy chủ demo đang chạy.

Biểu mẫu liên hệ chỉ được xử lý trong trình duyệt.

## Giả lập ngân hàng (webhook)

Ngân hàng báo giao dịch qua `POST /webhook/bank`. Mỗi lời gọi phải được ký bằng HMAC-SHA256 với `WEBHOOK_SECRET` trong `.env` (D-041, xem [interface-contract.md §5](../docs/design/interface-contract.md)). Chữ ký sai, nội dung bị sửa hoặc dấu thời gian quá 5 phút đều bị từ chối với mã `401`; khi `WEBHOOK_SECRET` vẫn là `change-me`, mọi lời gọi bị từ chối. Webhook kết nối bằng người dùng MySQL `web_webhook`, chỉ được chạy `sp_ingest_bank_event`.

Dùng hai hồ sơ trình duyệt riêng. Tạo yêu cầu ủng hộ ở cửa sổ người dùng. Trong cửa sổ quản trị, mở **Giả lập ngân hàng**, chọn đúng mã, gửi và thử gửi lại. Nếu dùng cổng khác 5000, đặt `DEMO_WEBHOOK_URL` cho Flask trỏ tới đường dẫn `/webhook/bank` của máy chủ đó.

Với CLI dùng cấu hình riêng, chạy từ thư mục gốc. Ghi mã tham chiếu vào `--content`.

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

Cấu hình địa chỉ MySQL, cổng, tên cơ sở dữ liệu và mật khẩu cho cả năm tài khoản trong `.env`. Tạo giá trị riêng cho `FLASK_SECRET_KEY`, `AES_KEY`, `ID_HASH_PEPPER` và `WEBHOOK_SECRET`.

Các bảng điều khiển dùng view và thủ tục mới trong `db/build.sql`. Xem [hợp đồng giao diện](../docs/design/interface-contract.md) và [kịch bản trình diễn](../docs/demo-script.md).

Lệnh sau xóa và tạo lại toàn bộ `donation_statement` (bảng, thủ tục, trigger, view, quyền và dữ liệu mẫu), đồng thời tạo các tài khoản MySQL với mật khẩu giống trong `.env`. Không cần chạy thêm tệp cấp quyền nào khác: quyền được cấp qua các role trong `db/security/01_roles.sql`.

```powershell
mysql -u root -p --init-command="SET @pw_web_public='<DB_PUBLIC_PASSWORD>', @pw_web_user='<DB_USER_PASSWORD>', @pw_web_admin='<DB_ADMIN_PASSWORD>', @pw_web_auditor='<DB_AUDITOR_PASSWORD>', @pw_web_webhook='<DB_WEBHOOK_PASSWORD>', @aes_key=UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper='<ID_HASH_PEPPER>'" -e "source db/build.sql"
```

Xem thêm `db/security/README.md` (các tài khoản khác) và `db/seed/README.md` (tài khoản mẫu, kịch bản dữ liệu).

Khi MySQL đang chạy, khởi động Flask bằng lệnh `.\.venv\Scripts\python.exe -m flask --app web.app run`.

Trang web sử dụng ảnh minh họa từ các bài viết về hoạt động thiện nguyện tại Việt Nam. Đường dẫn ảnh, bài viết gốc và tên nguồn được lưu trong `static/photos.js`. Các ảnh WebP trong `static/images/vn-*.webp` được dùng khi ảnh trực tuyến không tải được. Các chiến dịch trong cơ sở dữ liệu là giả định.
