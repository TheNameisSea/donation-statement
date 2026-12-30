"""Mock bank (D-003, FR-X06): send one signed notification to the webhook.

    python -m web.mock_bank --account 0123456789 --bin 970422 --amount 500000 --content "DN8F3K2A9C ung ho"
    python -m web.mock_bank --account 0123456789 --bin 970422 --direction OUT --amount 2000000 \
        --counterparty-bin 970436 --counterparty-account 9876543210 --counterparty-name "CONG TY VAT TU"

WEBHOOK_SECRET is read from .env, the same secret the web app checks.
"""
import argparse
import json
import os
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from dotenv import load_dotenv

from .webhook import sign


def main():
    load_dotenv(Path(__file__).resolve().parents[1] / ".env")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--url", default="http://127.0.0.1:5000/webhook/bank")
    ap.add_argument("--account", required=True, help="monitored campaign account number")
    ap.add_argument("--bin", required=True, help="6-digit bank BIN of the monitored account")
    ap.add_argument("--direction", choices=("IN", "OUT"), default="IN")
    ap.add_argument("--amount", type=int, required=True)
    ap.add_argument("--content", default="")
    ap.add_argument("--counterparty-bin")
    ap.add_argument("--counterparty-account")
    ap.add_argument("--counterparty-name")
    ap.add_argument("--txn-id", help="bank transaction id; reuse one to see a DUPLICATE")
    a = ap.parse_args()

    payload = {
        "bank_txn_id": a.txn_id or "FT" + uuid.uuid4().hex[:12].upper(),
        "bank_bin": a.bin,
        "account_number": a.account,
        "direction": a.direction,
        "amount": a.amount,
        "content": a.content,
        "counterparty_bank_bin": a.counterparty_bin,
        "counterparty_account": a.counterparty_account,
        "counterparty_name": a.counterparty_name,
        "occurred_at": datetime.now(timezone(timedelta(hours=7))).isoformat(timespec="seconds"),
    }
    try:
        print(send_event(a.url, payload))
    except HTTPError as error:
        print(error.code, error.read().decode())
        raise SystemExit(1) from None


def send_event(url, payload):
    body = json.dumps(payload).encode()
    timestamp = str(int(time.time()))
    request = Request(url, data=body, method="POST", headers={
        "Content-Type": "application/json",
        "X-Webhook-Timestamp": timestamp,
        "X-Webhook-Signature": sign(os.environ["WEBHOOK_SECRET"], timestamp, body),
    })
    with urlopen(request, timeout=10) as response:
        return json.load(response)


if __name__ == "__main__":
    main()
