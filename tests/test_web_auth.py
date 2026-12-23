"""Exercise web session boundaries without connecting to MySQL."""

import unittest
from unittest.mock import patch

from web.app import create_app


class AuthTests(unittest.TestCase):
    user = {"id": 7, "name": "Minh", "email": "minh@example.com", "role": "USER"}

    def setUp(self):
        with patch.dict("os.environ", FLASK_SECRET_KEY="test-only"):
            app = create_app()
        app.testing = True
        self.client = app.test_client()
        self.accounts = self.enterContext(patch("web.app.accounts"))
        self.campaigns = self.enterContext(patch("web.app.campaigns"))
        self.accounts.profile.return_value = self.user
        self.campaigns.list_campaigns.return_value = []
        self.csrf = self.client.get("/api/campaigns").json["csrf"]

    def post(self, path, **data):
        return self.client.post(path, data=data, headers={"X-CSRFToken": self.csrf})

    def login(self):
        self.accounts.login.return_value = self.user
        result = self.post("/api/login", email=self.user["email"], password="example1")
        self.assertEqual(result.status_code, 200)
        self.assertNotEqual(result.json["csrf"], self.csrf)
        self.csrf = result.json["csrf"]

    def test_guest_cannot_act_as_an_account(self):
        self.assertEqual(self.client.get("/api/campaign-requests").status_code, 401)
        self.assertEqual(self.post("/api/campaign-requests", user_id=7).status_code, 401)
        self.assertEqual(self.post("/api/campaigns/1/intents", user_id=7, amount=1).status_code, 401)
        self.campaigns.request_campaign.assert_not_called()
        self.campaigns.create_intent.assert_not_called()

    def test_registration_confirms_password_and_signs_in(self):
        form = dict(name="Minh", email="Minh@Example.com", password="example1")
        self.assertEqual(self.post("/api/register", **form, confirm="wrong").status_code, 400)
        self.accounts.register.assert_not_called()
        self.accounts.register.return_value = self.user
        result = self.post("/api/register", **form, confirm="example1")
        self.assertEqual(result.status_code, 201)
        self.accounts.register.assert_called_once_with("Minh", "minh@example.com", "example1")
        self.assertEqual(self.client.get("/api/campaigns").json["user"], self.user)
        self.accounts.profile.assert_called_once_with(7)

    def test_session_identifies_requester_and_donor(self):
        self.login()
        self.campaigns.request_campaign.return_value = {"id": 1}
        result = self.post("/api/campaign-requests", title="Áo ấm", description="Cho học sinh",
                           target=500000, user_id=8, status="APPROVED")
        self.assertEqual(result.status_code, 201)
        self.campaigns.request_campaign.assert_called_once_with(
            7, "Áo ấm", "Cho học sinh", 500000, None, None, None
        )
        self.campaigns.my_requests.return_value = []
        self.client.get("/api/campaign-requests?user_id=8")
        self.campaigns.my_requests.assert_called_once_with(7)
        self.campaigns.create_intent.return_value = {"ref_code": "demo"}
        result = self.post("/api/campaigns/2/intents", amount=100000, user_id=8)
        self.assertEqual(result.status_code, 201)
        self.campaigns.create_intent.assert_called_once_with(7, 2, 100000, False)

    def test_logout_requires_csrf_and_ends_session(self):
        self.login()
        self.assertEqual(self.client.post("/api/logout").status_code, 400)
        self.assertEqual(self.post("/api/logout").status_code, 200)
        self.assertEqual(self.client.get("/api/campaign-requests").status_code, 401)

    def test_disabled_account_loses_access(self):
        self.login()
        self.accounts.profile.return_value = None
        self.assertEqual(self.client.get("/api/campaign-requests").status_code, 401)
        self.assertIsNone(self.client.get("/api/campaigns").json["user"])
        self.accounts.profile.assert_called_once_with(7)
