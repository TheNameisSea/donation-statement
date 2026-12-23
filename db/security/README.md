# Database Security Provisioning (B3)

No passwords, AES keys, or hash peppers are committed to this repository.

## Files

| File | Purpose |
|---|---|
| `01_roles.sql` | Creates MySQL roles (`r_public`, `r_user`, `r_auditor`, `r_admin`, `r_webhook`, `r_readonly`) and grants least-privilege `SELECT` on views / `EXECUTE` on procedures. |
| `02_users.sql` | Creates local login accounts (`web_public`, `web_user`, `web_auditor`, `web_admin`, `web_webhook`, `analyst`) from session variables and sets their default roles. |

## Provisioning with passwords

Create a local, git-ignored SQL file (e.g. `db/security/local_passwords.sql` — never commit it) or pass `--init-command`:

```sql
-- Example local_passwords.sql (DO NOT COMMIT)
SET @pw_web_public  = '<DB_PUBLIC_PASSWORD>';
SET @pw_web_user    = '<DB_USER_PASSWORD>';
SET @pw_web_auditor = '<DB_AUDITOR_PASSWORD>';
SET @pw_web_admin   = '<DB_ADMIN_PASSWORD>';
SET @pw_web_webhook = '<DB_WEBHOOK_PASSWORD>';
SET @pw_analyst     = '<ANALYST_PASSWORD>';
```

Then run:

```bash
# Git Bash / macOS / Linux
mysql -u root -p --init-command="SOURCE db/security/local_passwords.sql; SET @aes_key = UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper = '<ID_HASH_PEPPER>';" < db/build.sql
```

```powershell
# Windows PowerShell
mysql -u root -p --init-command="SOURCE db/security/local_passwords.sql; SET @aes_key = UNHEX(SHA2('<AES_KEY>', 256)), @hash_pepper = '<ID_HASH_PEPPER>';" -e "source db/build.sql"
```

Put the matching credentials in your local `.env` (see `.env.example`).

## Verifying privileges

```bash
python tests/security/test_privileges.py
```

Note: If your Flask app connects via `127.0.0.1` instead of `localhost` on TCP, MySQL treats `'user'@'127.0.0.1'` and `'user'@'localhost'` separately on some platforms; adjust `p_host` in a local copy or connect with `DB_HOST=localhost`.
