"""Run a private, seeded MySQL demo alongside the existing local database."""
import os
import secrets
import subprocess
import time
from contextlib import contextmanager
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]


@contextmanager
def demo_database(folder, port):
    folder.mkdir(parents=True, exist_ok=True)
    data = folder / "data"
    config = folder / ".env"
    client = folder / "client.ini"
    roles = ("public", "user", "webhook", "admin", "auditor")
    if not config.exists():
        if data.exists():
            raise RuntimeError("Demo configuration is missing for an existing database")
        settings = {"DB_HOST": "127.0.0.1", "DB_PORT": port, "DB_NAME": "donation_statement"}
        for key in ("AES_KEY", "ID_HASH_PEPPER", "FLASK_SECRET_KEY", "WEBHOOK_SECRET"):
            settings[key] = secrets.token_hex(32)
        for role in roles:
            settings[f"DB_{role.upper()}_USER"] = "web_" + role
            settings[f"DB_{role.upper()}_PASSWORD"] = secrets.token_hex(20)
        config.write_text("".join(f"{k}={v}\n" for k, v in settings.items()))
        client.write_text(f"[client]\nhost=127.0.0.1\nport={port}\nuser=root\npassword={secrets.token_hex(32)}\n")
    load_dotenv(config, override=True)
    if int(os.environ["DB_PORT"]) != port:
        raise RuntimeError("Incorrect demo port")
    command = ["mysqld", "--no-defaults", f"--datadir={data}", "--innodb-flush-log-at-trx-commit=2"]
    bootstrap = folder / "bootstrap.sql"
    if not data.exists():
        subprocess.run(command + ["--initialize-insecure"], check=True)
        password = client.read_text().split("password=")[1].strip()
        bootstrap.write_text(f"ALTER USER 'root'@'localhost' IDENTIFIED BY '{password}';\n")
    if bootstrap.exists():
        command.append(f"--init-file={bootstrap}")
    proc = subprocess.Popen(command + [f"--port={port}", "--bind-address=127.0.0.1",
                                      "--mysqlx=OFF", "--secure-file-priv=NULL", "--skip-log-bin"])
    mysql = ["mysql", f"--defaults-file={client}", "--default-character-set=utf8mb4", "-Ns"]
    connected = False
    try:
        for _ in range(90):
            if proc.poll() is not None:
                raise RuntimeError(f"MySQL failed to start. See {data}")
            result = subprocess.run(mysql + ["-e", "SELECT @@datadir"], capture_output=True, text=True)
            if result.returncode == 0 and Path(result.stdout.strip().replace("\\\\", "\\")) == data:
                connected = True
                break
            time.sleep(0.5)
        if not connected:
            raise RuntimeError("Demo database did not start")
        bootstrap.unlink(missing_ok=True)
        marker = folder / "built"
        if not marker.exists():
            variables = [f"@pw_web_{role}='{os.environ['DB_' + role.upper() + '_PASSWORD']}'" for role in roles]
            variables.extend([f"@aes_key=UNHEX(SHA2('{os.environ['AES_KEY']}',256))",
                              f"@hash_pepper='{os.environ['ID_HASH_PEPPER']}'"])
            sql = "SET " + ", ".join(variables) + ";\nsource db/build.sql\n"
            run = subprocess.run(mysql, input=sql, text=True, capture_output=True, cwd=ROOT, encoding="utf8")
            if run.returncode or "ERROR" in run.stderr:
                raise RuntimeError(run.stderr)
            marker.touch()
        yield mysql
    finally:
        if proc.poll() is None:
            if connected:
                subprocess.run(mysql + ["-e", "SHUTDOWN"], capture_output=True)
            else:
                proc.terminate()
            proc.wait(timeout=30)


if __name__ == "__main__":
    from .app import create_app

    with demo_database(ROOT / ".mysql-demo" / "web", 3317):
        create_app().run(host="127.0.0.1", port=5000, threaded=True)
