# Web verification

From the repository root on Python 3.11+ with MySQL 8 (`mysql` and `mysqld` on PATH), install `web/requirements.txt` in the project environment. Run the two suites in separate processes.

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests -v
.\.venv\Scripts\python.exe -m unittest discover -s tests/web -v
```

The first command runs the Flask auth and webhook tests with mocked data access. The second initializes a temporary MySQL server on loopback port 3319, builds the schema and demo data from `db/build.sql` with all five role accounts, and starts a threaded webhook server on an available port. Each invocation builds a fresh database under `.mysql-demo` and removes the temporary directory on exit. Allow about two minutes on Windows.

The integration tests check protected reads and writes, CSRF, login and lookup inputs, identity review, campaign proposals, organization membership, campaign activation, project changes, payment status, duplicate notifications, anonymous CSV and public data, refund allocations, evidence, transfers, reporting, flag resolution and account lockout.

For the browser walkthrough, follow [the demo script](../../docs/demo-script.md). The report totals come from a summary refreshed every ten minutes. Payment status, statements and running balances use live rows.
