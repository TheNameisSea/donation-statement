"""Bank webhook: only correctly signed, recent, well-formed calls reach sp_ingest_bank_event (no MySQL needed)."""

import json
import time
import unittest
from datetime import datetime
from unittest.mock import patch

from mysql.connector import Error

from web.app import create_app
from web.webhook import sign

SECRET = "test-webhook-secret"
EVENT = {
    "bank_txn_id": "FT26350123456",
    "bank_bin": "970422",
    "account_number": "0123456789",
    "direction": "IN",
    "amount": 500000,
    "content": "DN8F3K2A9C ung ho mien trung",
    "counterparty_bank_bin": "970436",
    "counterparty_account": "9876543210",
    "counterparty_name": "NGUYEN VAN A",
    "occurred_at": "2026-12-20T07:03:11+00:00",
}


class WebhookTests(unittest.TestCase):
    def setUp(self):
        with patch.dict("os.environ", FLASK_SECRET_KEY="test-only"):
            app = create_app()
        app.testing = True
        self.client = app.test_client()
        self.enterContext(patch.dict("os.environ", WEBHOOK_SECRET=SECRET))
        self.campaigns = self.enterContext(patch("web.app.campaigns"))
        self.campaigns.ingest_bank_event.return_value = {"result": "CREATED", "txn_id": 42}

    def send(self, event=EVENT, secret=SECRET, timestamp=None, body=None, signature=None):
        body = body if body is not None else json.dumps(event).encode()
        timestamp = str(timestamp if timestamp is not None else int(time.time()))
        headers = {"Content-Type": "application/json", "X-Webhook-Timestamp": timestamp,
                   "X-Webhook-Signature": signature or sign(secret, timestamp, body)}
        return self.client.post("/webhook/bank", data=body, headers=headers)

    def test_signed_event_is_ingested_in_vietnam_time(self):
        response = self.send()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json, {"result": "CREATED", "txn_id": 42})
        args = self.campaigns.ingest_bank_event.call_args.args[0]
        self.assertEqual(args[:5], ("FT26350123456", "970422", "0123456789", "IN", 500000))
        self.assertEqual(args[9], datetime(2026, 12, 20, 14, 3, 11))  # 07:03 UTC = 14:03 +07:00

    def test_duplicate_delivery_is_still_200(self):
        self.campaigns.ingest_bank_event.return_value = {"result": "DUPLICATE", "txn_id": 42}
        self.assertEqual(self.send().json["result"], "DUPLICATE")

    def test_wrong_secret_missing_headers_and_old_timestamp_are_401(self):
        self.assertEqual(self.send(secret="guessed").status_code, 401)
        self.assertEqual(self.client.post("/webhook/bank", json=EVENT).status_code, 401)
        self.assertEqual(self.send(timestamp=int(time.time()) - 600).status_code, 401)
        self.campaigns.ingest_bank_event.assert_not_called()

    def test_body_changed_after_signing_is_401(self):
        timestamp = str(int(time.time()))
        signature = sign(SECRET, timestamp, json.dumps(EVENT).encode())
        forged = json.dumps({**EVENT, "amount": 50_000_000}).encode()
        self.assertEqual(self.send(body=forged, timestamp=timestamp, signature=signature).status_code, 401)
        self.campaigns.ingest_bank_event.assert_not_called()

    def test_unconfigured_secret_refuses_everything(self):
        with patch.dict("os.environ", WEBHOOK_SECRET="change-me"):
            self.assertEqual(self.send(secret="change-me").status_code, 503)
        self.campaigns.ingest_bank_event.assert_not_called()

    def test_malformed_payloads_are_400(self):
        for bad in ({**EVENT, "amount": -5}, {**EVENT, "amount": "500000"}, {**EVENT, "amount": True},
                    {**EVENT, "direction": "SIDEWAYS"}, {**EVENT, "bank_bin": "97042"},
                    {**EVENT, "occurred_at": "2026-12-20 14:03:11"}, {k: v for k, v in EVENT.items()
                                                                     if k != "bank_txn_id"}):
            with self.subTest(bad=bad):
                self.assertEqual(self.send(bad).status_code, 400)
        self.assertEqual(self.send(body=b"not json").status_code, 400)
        self.campaigns.ingest_bank_event.assert_not_called()

    def test_procedure_errors(self):
        self.campaigns.ingest_bank_event.side_effect = Error(msg="Unknown monitored bank account", sqlstate="45000")
        self.assertEqual(self.send().status_code, 400)
        self.campaigns.ingest_bank_event.side_effect = Error(msg="Lost connection", errno=2013)
        self.assertEqual(self.send().status_code, 500)  # the bank will retry


if __name__ == "__main__":
    unittest.main()
