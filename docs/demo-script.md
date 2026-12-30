# Web demonstration · Person C

Run `.\web\start.cmd` from the repository root on the configured Windows machine, or run `python -m web.demo` for the isolated seed database. Open [the website](http://127.0.0.1:5000/) in four separate browser profiles. Sign in before the demo. All four fictional accounts use `Demo@2026`.

| Window | Account | Starting page |
|---|---|---|
| Donor | an.nguyen@example.com | [Lookup](http://127.0.0.1:5000/#lookup) |
| Admin | admin@example.com | [Home](http://127.0.0.1:5000/) |
| Owner | lananh.vlog@example.com | [Campaign 4](http://127.0.0.1:5000/#manage/4) |
| Auditor | auditor@example.com | [Flags](http://127.0.0.1:5000/#auditor) |

## Five-minute walkthrough

| Time | Action and explanation |
|---|---|
| 0:00–0:40 | In the donor window, search for a fictional claim such as `DN00000000`. Open [campaign 1](http://127.0.0.1:5000/#donate/1), choose 500,000 ₫ and **Ủng hộ ẩn danh**, then create a payment request. Copy the reference. The QR and countdown are a request for payment. The transfer will be simulated. |
| 0:40–1:35 | In the admin window, open the account name → **Quản trị hệ thống**. Point out the bank and identity review queues, then open **Giả lập ngân hàng**. Select the new reference. **Gửi giao dịch** returns CREATED. **Gửi lại lần cuối** returns DUPLICATE with the same transaction ID. Both calls pass through the signed HTTP webhook. |
| 1:35–2:15 | Return to the donor. The receipt appears through three-second polling. Choose **Xem trên sao kê** and show the single anonymous entry. Export CSV. Search the copied reference in **Tra cứu** and follow **Theo dõi**. Explain that campaign 1 transferred money to campaign 11. This traces pooled funds. |
| 2:15–3:20 | In the owner window select **Thêm dự án**. Create a uniquely named project with a 1,500,000 ₫ budget. Read the row, edit the status to IN_PROGRESS, and delete the unspent project. Open a **Giải trình** link. Show how **Phân bổ mới** and **Thêm chứng từ** record the purpose and proof of an outflow. |
| 3:20–4:05 | In the auditor window search for RETENTION. Explain why transfers between campaigns 8, 9 and 10 still leave an owner-level flag. Open **Xử lý** to show the required note, then cancel to preserve the example. Open **Nhật ký**. Member B can demonstrate ledger immutability here. |
| 4:05–5:00 | Open **Báo cáo**. Show daily, monthly and annual reports, select campaign 1, and scroll to its running balance and the owner retention ranking. The summary refreshes every ten minutes. The statement and running balance read live transactions. |

The [silent backup recording](web-demo.mp4) follows the browser steps at demonstration speed. The [presentation slides](web-slides.pdf) include the access checks and test results.

## Questions

- **How does the server enforce access?** Flask reloads the account from the session ID and checks its current system role. Each operation uses a specific MySQL pool. Procedures independently enforce ownership and permissions.
- **Can a user change a ledger amount?** The simulator sends signed events through a dedicated MySQL account. The ledger rejects changes to bank facts. Auditors can correct links with a reason.
- **How does sorting work?** The browser sorts known table fields. SQL filters bind values as parameters. Browser input never becomes an SQL column name.
