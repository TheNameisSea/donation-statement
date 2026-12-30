"""Bank webhook: signature check and payload validation (interface-contract.md §5, D-041 proposed).

The bank signs every call with the shared WEBHOOK_SECRET:

    X-Webhook-Timestamp: 1766563391                      (Unix seconds)
    X-Webhook-Signature: sha256=<hex HMAC-SHA256(secret, "<timestamp>." + raw body)>

The secret itself never travels, so a captured request cannot be altered or used to forge new events.
A replayed request inside the 5-minute window is harmless: ingestion is idempotent (D-005).
"""
import hashlib
import hmac
import json
import re
from datetime import datetime, timedelta, timezone

MAX_SKEW_SECONDS = 300
VN = timezone(timedelta(hours=7))


class Rejected(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status = status
        self.message = message


def sign(secret, timestamp, body):
    """The signature header value for a raw body (also used by the mock bank)."""
    mac = hmac.new(secret.encode(), str(timestamp).encode() + b"." + body, hashlib.sha256)
    return "sha256=" + mac.hexdigest()


def verify(secret, timestamp, signature, body, now):
    """Raise Rejected(401) unless the request is signed with the secret and recent."""
    if not secret or secret == "change-me":
        raise Rejected(503, "Webhook secret is not configured")
    if not timestamp or not signature or not re.fullmatch(r"\d{1,12}", timestamp):
        raise Rejected(401, "Missing or invalid webhook signature")
    if abs(now - int(timestamp)) > MAX_SKEW_SECONDS:
        raise Rejected(401, "Webhook timestamp is outside the allowed window")
    if not signature.isascii() or not hmac.compare_digest(sign(secret, timestamp, body), signature):
        raise Rejected(401, "Missing or invalid webhook signature")


def _text(payload, key, pattern=None, max_len=None, required=False):
    value = payload.get(key)
    if value is None or value == "":
        if required:
            raise Rejected(400, f"{key} is required")
        return None
    if not isinstance(value, str):
        raise Rejected(400, f"{key} must be a string")
    if max_len and len(value) > max_len:
        raise Rejected(400, f"{key} is too long")
    if pattern and not re.fullmatch(pattern, value):
        raise Rejected(400, f"{key} has an invalid format")
    return value


def parse(body):
    """Validate the JSON body; return the arguments of sp_ingest_bank_event (without the OUT parameters)."""
    try:
        payload = json.loads(body)
    except (ValueError, UnicodeDecodeError):
        raise Rejected(400, "Body must be JSON") from None
    if not isinstance(payload, dict):
        raise Rejected(400, "Body must be a JSON object")

    amount = payload.get("amount")
    if isinstance(amount, bool) or not isinstance(amount, int) or not 0 < amount < 10**15:
        raise Rejected(400, "amount must be a positive integer (VND)")
    if payload.get("direction") not in ("IN", "OUT"):
        raise Rejected(400, "direction must be IN or OUT")
    occurred = _text(payload, "occurred_at", required=True, max_len=40)
    try:
        occurred_at = datetime.fromisoformat(occurred)
    except ValueError:
        raise Rejected(400, "occurred_at must be an ISO-8601 datetime") from None
    if occurred_at.tzinfo is None:
        raise Rejected(400, "occurred_at must include a UTC offset")

    return (
        _text(payload, "bank_txn_id", required=True, max_len=64),
        _text(payload, "bank_bin", r"\d{6}", required=True),
        _text(payload, "account_number", r"[0-9A-Za-z]{6,20}", required=True),
        payload["direction"],
        amount,
        _text(payload, "content", max_len=500),
        _text(payload, "counterparty_bank_bin", r"\d{6}"),
        _text(payload, "counterparty_account", r"[0-9A-Za-z]{1,32}"),
        _text(payload, "counterparty_name", max_len=150),
        # the database works in +07:00 (interface-contract.md §1); DATETIME has no offset
        occurred_at.astimezone(VN).replace(tzinfo=None),
    )
