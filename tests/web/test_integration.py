"""Run as a separate process with python -m unittest discover -s tests/web."""
import csv
import os
from pathlib import Path
import tempfile
import threading
import unittest
from datetime import date, timedelta

from werkzeug.serving import make_server

from web.app import create_app
from web.demo import ROOT, demo_database


class WebIntegration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        parent = ROOT / ".mysql-demo"
        parent.mkdir(exist_ok=True)
        folder = cls.enterClassContext(tempfile.TemporaryDirectory(dir=parent))
        cls.enterClassContext(demo_database(Path(folder), 3319))
        cls.app = create_app()
        server = make_server("127.0.0.1", 0, cls.app, threaded=True)
        os.environ["DEMO_WEBHOOK_URL"] = f"http://127.0.0.1:{server.server_port}/webhook/bank"
        threading.Thread(target=server.serve_forever, daemon=True).start()
        cls.addClassCleanup(server.server_close)
        cls.addClassCleanup(server.shutdown)

    def client(self, username=None):
        client = self.app.test_client()
        client.token = client.get("/api/campaigns").json["csrf"]
        if username:
            login = self.post(client, "login", email=username+"@example.com", password="Demo@2026")
            client.token = login["csrf"]
        return client

    def post(self, client, path, expected=200, **form):
        response = client.post("/api/"+path, data=form, headers={"X-CSRFToken":client.token})
        self.assertEqual(response.status_code, expected, (path, response.json))
        return response.json

    def test_access(self):
        for username, admin, audit in [(None,401,401), ("an.nguyen",403,403),
                                       ("auditor",403,200), ("admin",200,403)]:
            client = self.client(username)
            review = min(admin, audit)
            for path, code in [("admin",admin),("admin/kyc/1",admin),("admin/transactions",review),
                               ("review/campaigns",review),("auditor",review)]:
                with self.subTest(username=username, path=path):
                    self.assertEqual(client.get("/api/"+path).status_code, code)
            if admin != 200:
                self.post(client,"admin/reject_verification",admin,kind="BANK",target_id=13,review_note="Test")
                self.post(client,"admin/delete_campaign",admin,campaign_id=13)
                self.post(client,"admin/cancel_campaign",admin,campaign_id=1)
                self.post(client,"admin/verify_bank_account",admin,account_id=13)
                self.post(client,"admin/simulator",admin,amount=1)
            if audit != 200:
                self.post(client,"auditor/detect",audit)
                self.post(client,"auditor/resolve_flag",audit)
                self.post(client,"auditor/correct_transaction",audit)
            self.assertEqual(client.post("/api/admin/update_user").status_code,400)
        self.post(self.client(),"login",400,email="' OR '1'='1",password="abc")
        self.assertEqual(self.client().get("/api/lookup",query_string={"q":"' OR '1'='1"}).json,[])
        self.assertEqual(self.client().get("/api/lookup",query_string={"q":"%"}).status_code,400)
        self.assertEqual(self.client().get("/api/lookup",query_string={"q":"%%"}).json,[])
        prefix = self.client().get("/api/lookup",query_string={"q":"nguyen van"}).json
        self.assertTrue(prefix)
        self.assertTrue(all(row["donor_display"] == "Nguyễn Văn An" for row in prefix))
        self.assertEqual(self.client().get("/api/lookup",query_string={"q":"Văn An"}).json,[])
        self.post(self.client("an.nguyen"),"me/update_campaign",400,campaign_id=1,title="forbidden")

    def test_admin_campaign_removal(self):
        admin = self.client("admin")
        self.post(admin, "admin/delete_campaign", 400, campaign_id=1)
        self.post(admin, "admin/cancel_campaign", 400, campaign_id=1)
        owner = self.client("lananh.vlog")
        today = date.today()
        draft = self.post(owner, "me/create_campaign", owner_party_id=4, title="Temporary draft",
                          collect_start=today, collect_end=today, disburse_deadline=today,
                          bank_bin="970436", account_number="9999812345", holder_name="TEST")
        cid = draft["campaign_id"]
        self.post(self.client("an.nguyen"), "me/delete_campaign", 400, campaign_id=cid)
        self.post(admin, "admin/delete_campaign", campaign_id=cid)
        self.assertNotIn(cid, {row["campaign_id"] for row in admin.get("/api/admin").json["accounts"]})
        self.assertNotIn(cid, {row["campaign_id"] for row in owner.get("/api/me").json["campaigns"]})

    def test_admin_rejections(self):
        admin = self.client("admin")
        owner = self.client("lananh.vlog")
        note = "Thiếu giấy tờ"
        proposal = self.post(owner, "campaign-requests", 201, title="Review", description="Review", target=1000)
        decision = dict(request_id=proposal["id"], decision="REJECTED")
        self.post(admin, "admin/review_campaign_request", 400, review_note="  ", **decision)
        self.post(admin, "admin/review_campaign_request", review_note=note, **decision)
        mine = owner.get("/api/campaign-requests").json["requests"][0]
        self.assertEqual(mine["review_note"], note)
        self.assertTrue(mine["reviewed"])
        reviewed = next(row for row in admin.get("/api/admin").json["proposals"] if row["request_id"] == proposal["id"])
        self.assertEqual((reviewed["status"], reviewed["reviewer_name"] is not None), ("REJECTED", True))
        org = self.post(owner, "me/create_organization", legal_name="Review", registration_no="TEST991")
        today = date.today()
        draft = self.post(owner, "me/create_campaign", owner_party_id=4, title="Review", collect_start=today,
                          collect_end=today, disburse_deadline=today, bank_bin="970436",
                          account_number="9900112244", holder_name="TEST")
        for kind, key, item, collection, action in [
                ("BANK", "account_id", draft, "campaigns", "verify_bank_account"),
                ("ORGANIZATION", "org_party_id", org, "organizations", "verify_organization")]:
            target = dict(kind=kind, target_id=item[key])
            self.post(admin, "admin/reject_verification", 400, review_note=" ", **target)
            self.post(admin, "admin/reject_verification", review_note=note, **target)
            rows = owner.get("/api/me").json[collection]
            self.assertEqual(next(r for r in rows if r[key] == item[key])["rejection_reason"], note)
            self.post(admin, "admin/"+action, **{key:item[key]})
            self.post(admin, "admin/reject_verification", 400, review_note=note, **target)
            rows = owner.get("/api/me").json[collection]
            self.assertIsNone(next(r for r in rows if r[key] == item[key])["rejection_reason"])

    def test_organization_roles(self):
        mai, long = self.client("mai.vo"), self.client("long.hoang")
        for client, person, managed, joined in [(mai,6,25,26), (long,7,26,25)]:
            data = client.get("/api/me").json
            roles = {r["org_party_id"]: r["my_role"] for r in data["organizations"]}
            self.assertEqual((roles[managed], roles[joined]), ("MANAGER", "MEMBER"))
            roster = {(r["org_party_id"], r["person_party_id"]): r["member_role"]
                      for r in data["members"] if r["org_party_id"] in (25,26)}
            self.assertEqual(roster, {(25,6):"MANAGER", (25,7):"MEMBER",
                                      (26,6):"MEMBER", (26,7):"MANAGER"})
            self.assertNotIn(28, roles)
            self.assertFalse(any(r["org_party_id"] == 28 for r in data["members"]))
            self.post(client, "me/update_organization", 400, org_party_id=joined, address="test")
            self.post(client, "me/add_org_member", 400, org_party_id=joined,
                      person_party_id=person, member_role="MANAGER")
            self.post(client, "me/remove_org_member", 400, org_party_id=joined, person_party_id=person)

    def test_admin_transactions(self):
        admin = self.client("admin")
        url = "/api/admin/transactions"

        def search(**filters):
            response = admin.get(url, query_string=filters)
            self.assertEqual(response.status_code, 200, response.json)
            return response.json

        first = search()
        auditor = self.client("auditor")
        self.assertEqual(auditor.get(url).json, first)
        self.assertEqual(set(auditor.get("/api/review/campaigns").json[0]), {"campaign_id", "title"})
        self.assertEqual(admin.get("/api/auditor").json, auditor.get("/api/auditor").json)
        self.assertTrue(first["more"])
        self.assertEqual(len(first["entries"]), 20)
        second = search(page=2)
        self.assertEqual(first["total"], second["total"])
        self.assertTrue({r["txn_id"] for r in first["entries"]}.isdisjoint(
            r["txn_id"] for r in second["entries"]))
        row = search(q="FT0200038373")["entries"][0]
        day = row["occurred_at"][:10]
        filters = dict(q="#" + str(row["txn_id"]), campaign=2, direction="IN", kind="DONATION",
                       start=day, end=day)
        self.assertEqual(search(**filters)["entries"], [row])
        for changes in [dict(direction="OUT"), dict(campaign=1), dict(kind="OUTFLOW"),
                        dict(start="2000-01-01", end="2000-01-01"), dict(q="' OR '1'='1")]:
            self.assertEqual(search(**(filters | changes))["entries"], [])
        for invalid in [dict(page=0), dict(campaign=-1), dict(start="invalid"),
                        dict(start="2026-02-01", end="2026-01-01"), dict(direction="other"),
                        dict(kind="other"), dict(q="x" * 501)]:
            self.assertEqual(admin.get(url, query_string=invalid).status_code, 400)

    def test_workflow(self):
        manager = self.client()
        admin = self.client("admin")
        donor = self.client("an.nguyen")
        auditor = self.client("auditor")
        account = self.post(manager,"register",201,name="Demo",email="new@example.com",
                            password="Test2026!",confirm="Test2026!")
        manager.token = account["csrf"]
        user = account["user"]
        self.post(manager,"campaign-requests",201,title="Library",description="For students",target=500000)
        proposal = admin.get("/api/admin").json["proposals"][0]
        self.post(admin,"admin/review_campaign_request",request_id=proposal["request_id"],decision="APPROVED")
        approved = manager.get("/api/campaign-requests").json["requests"][0]
        self.assertEqual(approved["status"], "APPROVED")
        self.assertEqual(approved["description"], "For students")
        self.assertIsNone(approved["registration_no"])
        identity = self.post(manager,"me/submit_kyc",national_id="998899100023",phone="0912345689",
                             date_of_birth="1990-01-01",document_url="https://example.com/id")
        detail = admin.get("/api/admin/kyc/"+str(identity["request_id"])).json
        self.assertEqual(detail["national_id"],"998899100023")
        self.post(admin,"admin/review_kyc",request_id=detail["request_id"],decision="APPROVED")
        org = self.post(manager,"me/create_organization",legal_name="Library group",registration_no="T123")
        self.post(admin,"admin/verify_organization",org_party_id=org["org_party_id"])
        self.post(manager,"me/update_organization",org_party_id=org["org_party_id"],address="Hanoi")
        today = date.today()
        campaign = self.post(manager,"me/create_campaign",owner_party_id=user["person_party_id"],
                             title=approved["title"], description=approved["description"], target_amount=approved["target"],
                             collect_start=today-timedelta(days=1),
                             collect_end=today+timedelta(days=10),disburse_deadline=today+timedelta(days=20),
                             bank_bin="970436",account_number="1999888777",holder_name="DEMO")
        cid = campaign["campaign_id"]
        self.post(admin,"admin/verify_bank_account",account_id=campaign["account_id"])
        self.post(manager,"me/activate_campaign",campaign_id=cid)
        project = self.post(manager,"me/create_project",campaign_id=cid,name="Books",budget=400000)
        self.post(manager,"me/update_project",project_id=project["project_id"],name="Books",status="IN_PROGRESS")
        self.post(manager,"me/revise_budget",project_id=project["project_id"],new_budget=500000,reason="More books")
        intent = self.post(donor,f"campaigns/{cid}/intents",201,amount=500000,anonymous="on")
        status = "/api/intents/"+str(intent["intent_id"])
        self.assertEqual(donor.get(status).json["derived_status"],"PENDING")
        self.assertEqual(self.client("tuan.travel").get(status).status_code,400)
        payment = dict(bank_bin="970436",account_number="1999888777",amount=450000,
                       content=intent["ref_code"],direction="IN")
        event = self.post(admin,"admin/simulator",**payment)
        self.assertEqual(event["result"],"CREATED")
        duplicate = self.post(admin,"admin/simulator",**{k:v for k,v in event["event"].items() if v is not None})
        self.assertEqual(duplicate["result"],"DUPLICATE")
        self.assertEqual(duplicate["txn_id"],event["txn_id"])
        matches = admin.get("/api/admin/transactions", query_string={"q":intent["ref_code"]}).json
        self.assertEqual(matches["total"], 1)
        self.assertEqual(matches["entries"][0]["donor_display"], "Anonymous")
        self.assertNotIn("counterparty_account_enc", matches["entries"][0])
        self.assertEqual(int(donor.get(status).json["confirmed_amount"]),450000)
        statement = f"/api/campaigns/{cid}/statement"
        entries = donor.get(statement).json["entries"]
        self.assertEqual(len(entries),1)
        self.assertEqual(entries[0], {"donor": "Anonymous", "amount": "450000"})
        exported = donor.get(statement+"?format=csv").data.decode("utf-8-sig")
        self.assertEqual(list(csv.reader(exported.splitlines()))[1], ["", "", "", "", "450000", "Ẩn danh", ""])
        self.assertEqual(donor.get("/api/lookup?q="+intent["ref_code"]).json,
                         [{"donor_display": "Anonymous", "amount": "450000"}])
        payment.update(direction="OUT",amount=250000,content="Books")
        txn = self.post(admin,"admin/simulator",**payment)["txn_id"]
        self.post(manager,"me/allocate_outflow",txn_id=txn,purpose="PROJECT_SPEND",
                  project_id=project["project_id"],amount=250000)
        self.post(manager,"me/add_evidence",txn_id=txn,evidence_type="PHOTO",url="https://example.com/photo")
        expense = f"/api/outflows/{txn}"
        self.assertEqual(self.client().get(expense).status_code, 401)
        self.assertEqual(donor.get(expense).status_code, 403)
        self.assertEqual(donor.get(f"/api/me/refunds/{cid}").status_code, 403)
        self.assertEqual(manager.get(f"/api/me/refunds/{cid}").status_code, 200)
        for reviewer in (manager, admin, auditor):
            self.assertEqual(reviewer.get(expense).json["evidence"][0]["url"], "https://example.com/photo")
        for reviewer in (admin, auditor):
            filtered = statement + "?txn=" + str(event["txn_id"])
            donation = reviewer.get(filtered).json["entries"][0]
            self.assertEqual(donation["txn_id"], event["txn_id"])
            self.assertEqual(donation["donor"], "Anonymous")
            exported = reviewer.get(filtered + "&format=csv").data.decode("utf-8-sig")
            self.assertEqual(list(csv.reader(exported.splitlines()))[1][0], str(event["txn_id"]))
            match = reviewer.get("/api/lookup?q=" + intent["ref_code"]).json[0]
            self.assertEqual(match["ref_code"], intent["ref_code"])
            self.assertEqual(match["campaign_id"], cid)
            self.assertTrue(reviewer.get(f"/api/reports?campaign={cid}").json["balances"])
        self.assertTrue(donor.get(statement+"?kind=OUTFLOW").json["entries"][0]["is_fully_explained"])
        self.post(auditor,"auditor/detect")
        flags = auditor.get("/api/auditor").json["flags"]
        self.assertIn("OWNER_HIGH_RETENTION",{flag["flag_type"] for flag in flags})
        self.post(auditor,"auditor/resolve_flag",flag_id=flags[0]["flag_id"],status="DISMISSED",note="Reviewed")
        self.assertTrue(donor.get(f"/api/trace/{cid}").json["projects"])
        self.assertEqual(donor.get("/api/reports").status_code, 404)
        self.post(admin,"admin/update_user",target_user_id=user["id"],role="USER",status="LOCKED")
        self.assertEqual(manager.get("/api/me").status_code,401)

    def test_transfers_refunds_and_admin(self):
        admin = self.client("admin")
        manager = self.client("mai.vo")
        overview = admin.get("/api/admin").json
        accounts = {row["campaign_id"]: row for row in overview["accounts"]}
        self.post(admin, "admin/update_config", config_key="intent_ttl_minutes", config_value=30)
        self.post(admin, "admin/update_user", target_user_id=1, role="USER", status="ACTIVE", expected=400)
        self.post(manager, "me/add_org_member", org_party_id=25, person_party_id=10, member_role="MEMBER")
        self.post(manager, "me/remove_org_member", org_party_id=25, person_party_id=10)

        def send(source, direction, other=None):
            payload = dict(bank_bin=accounts[source]["bank_bin"], account_number=accounts[source]["account_number"],
                           amount=10000, direction=direction)
            if other:
                payload.update(counterparty_bank_bin=accounts[other]["bank_bin"],
                               counterparty_account=accounts[other]["account_number"])
            return self.post(admin, "admin/simulator", **payload)["txn_id"]

        incoming = send(1, "IN")
        outgoing = send(1, "OUT")
        self.post(manager, "me/allocate_outflow", txn_id=outgoing, amount=10000,
                  purpose="REFUND", refunded_txn_id=incoming)
        self.post(manager, "me/add_evidence", txn_id=outgoing, evidence_type="RECEIPT",
                  url="https://example.com/receipt")
        transfer_out = send(1, "OUT", 11)
        transfer_in = send(11, "IN", 1)
        for txn, paired in [(transfer_out, transfer_in), (transfer_in, transfer_out)]:
            result = admin.get("/api/admin/transactions", query_string={"q":f"#{txn}"}).json
            self.assertEqual(result["entries"][0]["paired_txn_id"], paired)
        self.assertEqual(self.client().get(f"/api/campaigns/1/statement?txn={incoming}").json["entries"], [])
        self.assertEqual(admin.get(f"/api/campaigns/1/statement?txn={incoming}").json["entries"][0]["txn_type"],
                         "ANONYMOUS_IN")
        for campaign, txn, kind in [(1,transfer_out,"TRANSFER_OUT"),
                                    (11,transfer_in,"TRANSFER_IN")]:
            result = admin.get(f"/api/campaigns/{campaign}/statement?txn={txn}").json
            self.assertEqual(result["entries"][0]["txn_type"],kind)
