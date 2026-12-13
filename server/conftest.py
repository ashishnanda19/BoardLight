"""A throwaway PostgreSQL for the tests, and stand-ins for Claude, email and the clock.

Set TEST_DATABASE_URL to use a database you already have (it is wiped); otherwise one is
started in a temporary folder with initdb and removed afterwards.
"""

import hashlib
import hmac
import json
import os
import shutil
import subprocess
import tempfile
import time
import uuid
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

import accounts
import ai
import app as server
import credits
import db
import jobs
import payments


@pytest.fixture(scope="session")
def database_url():
    if url := os.environ.get("TEST_DATABASE_URL"):
        yield url
        return
    if not (shutil.which("initdb") and shutil.which("pg_ctl")):
        pytest.fail("PostgreSQL isn't installed; set TEST_DATABASE_URL.")
    folder = tempfile.mkdtemp(prefix="bl")
    data = f"{folder}/data"
    subprocess.run(["initdb", "-D", data, "-A", "trust", "-U", "test", "-E", "UTF8"],
                   check=True, capture_output=True)
    subprocess.run(["pg_ctl", "-D", data, "-o", f"-c listen_addresses='' -k {folder}", "-l", f"{folder}/log",
                    "-w", "start"], check=True, capture_output=True)
    try:
        yield f"host={folder} user=test dbname=postgres"
    finally:
        subprocess.run(["pg_ctl", "-D", data, "-m", "immediate", "stop"], check=True, capture_output=True)
        shutil.rmtree(folder, ignore_errors=True)


@pytest.fixture(autouse=True)
def fresh(database_url, monkeypatch):
    for name in list(os.environ):
        if name.startswith(("RAZORPAY_", "PADDLE_", "SMTP_", "OWNER_", "BOARDLIGHT_", "DAILY_", "VERCEL")):
            monkeypatch.delenv(name)
    monkeypatch.setenv("DATABASE_URL", database_url)
    with db.connect() as connection:
        connection.execute("drop schema public cascade")
        connection.execute("create schema public")
    db.migrate()
    yield
    server.app.dependency_overrides.clear()


@pytest.fixture
def clock(monkeypatch):
    """Moves the server's clock forward: clock(days=31)."""
    from datetime import timedelta

    real, offset = credits.now, [timedelta()]

    def now():
        return real() + offset[0]

    for module in (accounts, credits, jobs, payments):
        monkeypatch.setattr(module, "now", now)

    def advance(**by):
        offset[0] += timedelta(**by)

    return advance


@pytest.fixture
def mail(monkeypatch):
    sent = []
    monkeypatch.setattr(accounts, "send_mail", lambda to, subject, body: sent.append((to, subject, body)))
    return sent


class FakeClaude:
    """Answers notes and reels requests without an API."""

    def __init__(self):
        self.calls = []
        self.messages = self
        self.stop_reason = "end_turn"
        self.extra = 0

    def parse(self, **request):
        self.calls.append(request)
        content = request["messages"][0]["content"]
        if request["output_format"] is ai.Notes:
            count = content.count("<section number=") + self.extra
            output = ai.Notes(sections=[ai.Written(heading=f"Heading {n}", key_points=["a", "b", "c"])
                                        for n in range(count)])
        else:
            numbers = [int(line[1:line.index(" ")]) for line in content.splitlines() if line.startswith("[")]
            output = ai.Clips(clips=[ai.Clip(first=numbers[0], last=numbers[-1], title="Base case"),
                                     ai.Clip(first=9999, last=10000, title="Not there")])
        usage = SimpleNamespace(input_tokens=1000, output_tokens=200,
                                cache_creation_input_tokens=0, cache_read_input_tokens=None)
        return SimpleNamespace(stop_reason=self.stop_reason, usage=usage, parsed_output=output)


@pytest.fixture
def claude():
    fake = FakeClaude()
    server.app.dependency_overrides[server.claude_client] = lambda: (lambda: fake)
    return fake


class Mac:
    """One person signed in on one Mac."""

    def __init__(self, client, mail, email="teacher@example.com", device=None, name="Studio Mac"):
        self.client, self.email, self.device, self.name = client, email, device or str(uuid.uuid4()), name
        self.headers = {}
        self.mail = mail

    def request_link(self):
        response = self.client.post("/v1/auth/request", json={"email": self.email, "deviceId": self.device})
        assert response.status_code == 200, response.text
        return self.mail[-1][2].split("token=")[1].split()[0]

    def exchange(self, token, **extra):
        response = self.client.post("/v1/auth/exchange", json={
            "token": token, "deviceId": self.device, "deviceName": self.name, **extra})
        if response.status_code == 200:
            self.headers = {"Authorization": f"Bearer {response.json()['session']}"}
        return response

    def sign_in(self):
        response = self.exchange(self.request_link())
        assert response.status_code == 200, response.text
        return self

    def account(self):
        response = self.client.get("/v1/account", headers=self.headers)
        assert response.status_code == 200, response.text
        return response.json()

    def post(self, path, **options):
        return self.client.post(path, headers=self.headers, **options)

    def notes(self, lecture, text="bubble sort", seconds=60):
        return self.post("/v1/notes", json={
            "lectureId": lecture, "title": "Sorting", "script": "hinglish",
            "sections": [{"start": 0, "end": seconds, "text": text}]})

    def reels(self, lecture, text="base case", seconds=60):
        return self.post("/v1/reels", json={
            "lectureId": lecture, "title": "Sorting", "script": "hinglish", "count": 3,
            "sentences": [{"start": 0, "end": seconds, "text": text}]})


@pytest.fixture
def client():
    return TestClient(server.app, base_url="http://127.0.0.1")


@pytest.fixture
def teacher(client, mail):
    return Mac(client, mail).sign_in()


# MARK: Webhooks signed the way the providers sign them

SECRETS = {"RAZORPAY_WEBHOOK_SECRET": "rzp-test-secret", "PADDLE_WEBHOOK_SECRET": "pdl-test-secret"}


@pytest.fixture
def providers(monkeypatch, client):
    """Test-mode settings, and a record of what would have been sent to Razorpay and Paddle."""
    for name, value in SECRETS.items():
        monkeypatch.setenv(name, value)
    for name in ("RAZORPAY_KEY_ID", "RAZORPAY_KEY_SECRET", "PADDLE_API_KEY"):
        monkeypatch.setenv(name, "test")
    for sku in payments.SKUS:
        monkeypatch.setenv(f"PADDLE_PRICE_{sku.upper()}", f"pri_{sku}")
        monkeypatch.setenv(f"RAZORPAY_PLAN_{sku.upper()}", f"plan_{sku}")
    calls = []

    def call(method, url, **options):
        calls.append((url, options.get("json")))
        if "razorpay" in url:
            return {"short_url": "https://rzp.io/i/test"}
        if url.endswith("portal-sessions"):
            return {"data": {"urls": {"general": {"overview": "https://paddle.test/portal"}}}}
        return {"data": {"checkout": {"url": "https://paddle.test/pay?_ptxn=txn_1"}}}

    monkeypatch.setattr(payments, "call", call)

    class Providers:
        sent = calls

        def razorpay(self, event, payload, event_id=None, secret=None):
            body = json.dumps({"event": event, "payload": {k: {"entity": v} for k, v in payload.items()}}).encode()
            signature = hmac.new((secret or SECRETS["RAZORPAY_WEBHOOK_SECRET"]).encode(), body, hashlib.sha256)
            return client.post("/webhooks/razorpay", content=body, headers={
                "x-razorpay-signature": signature.hexdigest(), "x-razorpay-event-id": event_id or str(uuid.uuid4())})

        def paddle(self, event, data, event_id=None, secret=None, age=0):
            body = json.dumps({"event_id": event_id or f"evt_{uuid.uuid4().hex}", "event_type": event,
                               "data": data}).encode()
            stamp = str(int(time.time()) - age)
            signature = hmac.new((secret or SECRETS["PADDLE_WEBHOOK_SECRET"]).encode(),
                                 stamp.encode() + b":" + body, hashlib.sha256)
            return client.post("/webhooks/paddle", content=body,
                               headers={"paddle-signature": f"ts={stamp};h1={signature.hexdigest()}"})

    return Providers()
