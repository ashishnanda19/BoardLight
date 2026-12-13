"""Sign-in, devices, plans, the credit ledger, the limits and the webhooks."""

import time
import uuid

import pytest

import accounts
import dashboard
import jobs
from conftest import Mac
from db import connect, one, rows


def lecture():
    return str(uuid.uuid4())


def stamp(days=0):
    return int(time.time() + days * 86400)


def charged(providers, account_id, sku="pro_monthly", sub="sub_1", start=0, end=30, payment="pay_1", amount=29900):
    return providers.razorpay("subscription.charged", {
        "subscription": {"id": sub, "current_start": stamp(start), "current_end": stamp(end),
                         "notes": {"user_id": account_id, "sku": sku}},
        "payment": {"id": payment, "amount": amount}})


def bought_pack(providers, account_id, payment="pay_pack", amount=14900, sku="pack", event_id=None):
    return providers.razorpay("payment_link.paid", {
        "payment_link": {"id": "plink_1", "notes": {"user_id": account_id, "sku": sku}},
        "payment": {"id": payment, "amount": amount}}, event_id=event_id)


def user_id(mac):
    with connect() as db:
        return str(one(db, "select id from users where email = %s", mac.email)["id"])


# MARK: Sign-in and Macs

def test_a_link_works_once_and_only_on_the_mac_that_asked(client, mail):
    mac = Mac(client, mail)
    token = mac.request_link()
    other = Mac(client, mail)
    assert other.exchange(token).json()["detail"]["code"] == "wrong_device"
    assert mac.exchange(token).status_code == 200
    assert mac.exchange(token).status_code == 401


def test_a_link_expires(client, mail, clock):
    mac = Mac(client, mail)
    token = mac.request_link()
    clock(minutes=16)
    assert mac.exchange(token).status_code == 401


def test_sign_in_emails_are_limited(client, mail):
    mac = Mac(client, mail)
    for _ in range(accounts.LINKS_PER_HOUR):
        mac.request_link()
    assert client.post("/v1/auth/request", json={"email": mac.email, "deviceId": mac.device}).status_code == 429


def test_only_two_macs_at_a_time(client, mail):
    first = Mac(client, mail, name="Studio Mac").sign_in()
    Mac(client, mail, name="Laptop").sign_in()
    third = Mac(client, mail, name="Class Mac")
    token = third.request_link()
    refused = third.exchange(token)
    assert refused.status_code == 409
    assert [d["name"] for d in refused.json()["detail"]["devices"]] == ["Studio Mac", "Laptop"]
    # Signing the first one out frees the place, with the same link.
    assert third.exchange(token, replaceDeviceId=first.device).status_code == 200
    assert client.get("/v1/account", headers=first.headers).status_code == 401


def test_a_session_lasts_while_it_is_used(teacher, clock):
    for _ in range(3):
        clock(days=100)
        assert teacher.account()
    clock(days=181)
    assert teacher.client.get("/v1/account", headers=teacher.headers).status_code == 401


def test_signing_out_ends_the_session(teacher):
    assert teacher.post("/v1/auth/signout").status_code == 200
    assert teacher.client.get("/v1/account", headers=teacher.headers).status_code == 401


# MARK: Credits

def test_one_credit_covers_notes_and_reels_and_two_redos_of_each(claude, teacher):
    first = lecture()
    assert teacher.account()["creditsLeft"] == 3
    assert teacher.notes(first).status_code == 200
    assert teacher.reels(first).status_code == 200
    assert teacher.account()["creditsLeft"] == 2
    for _ in range(2):
        assert teacher.notes(first).status_code == 200
    assert teacher.account()["creditsLeft"] == 2
    assert teacher.notes(first).status_code == 200
    assert teacher.account()["creditsLeft"] == 1


def test_a_long_class_takes_two_credits(claude, teacher):
    assert teacher.notes(lecture(), seconds=91 * 60).status_code == 200
    assert teacher.account()["creditsLeft"] == 1
    refused = teacher.notes(lecture(), seconds=91 * 60)
    assert refused.status_code == 402 and refused.json()["detail"]["code"] == "no_credits"


def test_another_class_under_the_same_identifier_is_charged(claude, teacher):
    first = lecture()
    teacher.notes(first, seconds=600)
    teacher.reels(first, seconds=2400)
    assert teacher.account()["creditsLeft"] == 1


def test_a_failed_job_costs_no_credit_but_its_cost_is_kept(claude, teacher):
    claude.stop_reason = "refusal"
    assert teacher.notes(lecture()).status_code == 502
    assert teacher.account()["creditsLeft"] == 3
    with connect() as db:
        job = one(db, "select * from ai_jobs")
    assert job["status"] == "failed" and job["cost_usd"] > 0 and job["input_tokens"] == 1000


def test_no_credits_means_claude_is_never_called(claude, teacher):
    for _ in range(3):
        teacher.notes(lecture())
    calls = len(claude.calls)
    assert teacher.notes(lecture()).status_code == 402
    assert len(claude.calls) == calls


def test_free_credits_come_back_next_month_and_do_not_pile_up(claude, teacher, clock):
    teacher.notes(lecture())
    clock(days=32)
    assert teacher.account()["creditsLeft"] == 3


def test_a_second_address_on_the_same_mac_gets_no_more_free_credits(client, mail):
    mac = Mac(client, mail).sign_in()
    assert mac.account()["creditsLeft"] == 3
    again = Mac(client, mail, email="other@example.com", device=mac.device).sign_in()
    assert again.account()["creditsLeft"] == 0


def test_ten_classes_a_day(claude, teacher, providers):
    charged(providers, user_id(teacher))
    for _ in range(10):
        assert teacher.notes(lecture()).status_code == 200
    refused = teacher.notes(lecture())
    assert refused.status_code == 429


def test_the_daily_spending_cap_queues_new_jobs_and_tells_the_owner_once(claude, teacher, mail, monkeypatch):
    monkeypatch.setenv("DAILY_SPEND_CAP_USD", "0.0001")
    monkeypatch.setenv("OWNER_EMAIL", "owner@example.com")
    assert teacher.notes(lecture()).status_code == 200
    for _ in range(2):
        refused = teacher.notes(lecture())
        assert refused.status_code == 503 and refused.json()["detail"]["code"] == "queued"
    assert [to for to, subject, _ in mail if "cap" in subject] == ["owner@example.com"]
    assert teacher.account()["creditsLeft"] == 2


# MARK: Plans

def test_a_pro_payment_gives_the_plan_and_its_credits_once(teacher, providers):
    assert charged(providers, user_id(teacher)).status_code == 200
    charged(providers, user_id(teacher))
    account = teacher.account()
    assert account["plan"] == "pro" and account["creditsLeft"] == 60 and account["billing"] == "razorpay"


def test_a_year_is_credited_month_by_month(teacher, providers, clock):
    charged(providers, user_id(teacher), sku="pro_yearly", end=365, amount=249900)
    assert teacher.account()["creditsLeft"] == 60
    clock(days=32)
    assert jobs.monthly_grants() == 1
    with connect() as db:
        assert len(rows(db, "select * from credit_ledger where source = 'plan'")) == 2
    assert teacher.account()["creditsLeft"] == 60, "last month's don't carry over"


def test_a_period_that_runs_a_little_over_a_month_does_not_grant_the_next(claude, teacher, providers, clock):
    charged(providers, user_id(teacher), end=32)
    teacher.notes(lecture())
    clock(days=31, hours=6)
    assert teacher.account()["creditsLeft"] == 0, "the next month is not paid for yet"


def test_a_failed_renewal_keeps_the_plan_for_a_week_without_new_credits(claude, teacher, providers, clock):
    charged(providers, user_id(teacher))
    teacher.notes(lecture())
    providers.razorpay("subscription.pending", {"subscription": {"id": "sub_1"}})
    clock(days=33)
    account = teacher.account()
    assert account["plan"] == "pro" and account["status"] == "paymentFailed" and account["creditsLeft"] == 0
    clock(days=5)
    account = teacher.account()
    assert account["plan"] == "free" and account["status"] == "expired" and account["creditsLeft"] == 3


def test_cancelling_keeps_what_was_paid_for(teacher, providers, clock):
    charged(providers, user_id(teacher))
    account = teacher.post("/v1/billing/cancel").json()
    assert account["plan"] == "pro" and account["renewsAt"] is None and account["endsAt"]
    assert providers.sent[-1] == ("https://api.razorpay.com/v1/subscriptions/sub_1/cancel", {"cancel_at_cycle_end": True})
    providers.razorpay("subscription.cancelled", {"subscription": {"id": "sub_1"}})
    assert teacher.account()["plan"] == "pro"
    clock(days=31)
    assert teacher.account()["plan"] == "free"


def test_packs_add_to_any_plan_and_are_spent_after_the_months_own(claude, teacher, providers, clock):
    assert bought_pack(providers, user_id(teacher)).status_code == 200
    assert teacher.account()["creditsLeft"] == 28
    for _ in range(4):
        teacher.notes(lecture())
    account = teacher.account()
    assert account["creditsLeft"] == 24 and account["packCredits"] == 24
    clock(days=366)
    teacher.sign_in()
    assert teacher.account()["creditsLeft"] == 3, "packs last 12 months"


def test_the_creator_licence_brings_twenty_credits_and_a_refund_takes_them_back(teacher, providers):
    bought_pack(providers, user_id(teacher), payment="pay_c", amount=99900, sku="creator")
    account = teacher.account()
    assert account["plan"] == "creator" and account["creditsLeft"] == 20
    providers.razorpay("refund.processed", {"refund": {"id": "rfnd_1", "payment_id": "pay_c"}})
    account = teacher.account()
    assert account["plan"] == "free" and account["creditsLeft"] == 3


def test_paying_too_little_buys_nothing(teacher, providers):
    bought_pack(providers, user_id(teacher), amount=100)
    assert teacher.account()["creditsLeft"] == 3


def test_an_institute_shares_its_credits_with_five_teachers(claude, client, mail, providers):
    owner = Mac(client, mail, email="owner@school.in").sign_in()
    charged(providers, user_id(owner), sku="institute_monthly", amount=199900)
    for n in range(4):
        assert owner.post("/v1/members", json={"email": f"t{n}@school.in"}).status_code == 200
    assert owner.post("/v1/members", json={"email": "sixth@school.in"}).status_code == 409
    teacher = Mac(client, mail, email="t0@school.in").sign_in()
    assert teacher.notes(lecture()).status_code == 200
    account = teacher.account()
    assert account["plan"] == "institute" and account["creditsLeft"] == 399 and account["billing"] is None
    assert account["members"] == []
    assert teacher.post("/v1/members", json={"email": "x@school.in"}).status_code == 403
    assert teacher.post("/v1/billing/cancel").status_code == 404
    owner.post("/v1/members", json={"email": "t0@school.in", "remove": True})
    assert teacher.account()["plan"] == "free"


# MARK: Webhooks and checkout

def test_unsigned_and_old_webhooks_are_refused(teacher, providers, client):
    pack = {"payment_link": {"notes": {"user_id": user_id(teacher), "sku": "pack"}},
            "payment": {"id": "p", "amount": 14900}}
    assert providers.razorpay("payment_link.paid", pack, secret="wrong").status_code == 401
    assert client.post("/webhooks/razorpay", json={}).status_code == 401
    assert providers.paddle("transaction.completed", {}, secret="wrong").status_code == 401
    assert providers.paddle("transaction.completed", {}, age=600).status_code == 401
    assert teacher.account()["creditsLeft"] == 3


def test_nothing_is_accepted_without_a_webhook_secret(client):
    assert client.post("/webhooks/razorpay", content=b"{}", headers={"x-razorpay-signature": ""}).status_code == 401


def test_the_same_event_is_applied_once(teacher, providers):
    for _ in range(2):
        bought_pack(providers, user_id(teacher), event_id="evt_same")
    assert teacher.account()["creditsLeft"] == 28


def paddle_charge(providers, account_id, sku, transaction="txn_1", sub="sub_p1", custom=True):
    return providers.paddle("transaction.completed", {
        "id": transaction, "subscription_id": sub, "customer_id": "ctm_1", "currency_code": "USD",
        "custom_data": {"user_id": account_id, "sku": sku} if custom else None,
        "items": [{"price": {"id": f"pri_{sku}"}, "quantity": 1}],
        "billing_period": {"starts_at": "2000-01-01T00:00:00Z", "ends_at": "2099-01-01T00:00:00Z"} if sub else None,
        "details": {"totals": {"total": "700"}}})


def test_paddle_subscriptions_renew_and_open_their_portal(teacher, providers):
    paddle_charge(providers, user_id(teacher), "pro_monthly")
    assert teacher.account()["plan"] == "pro"
    # A renewal carries no custom data; the subscription says whose it is.
    paddle_charge(providers, user_id(teacher), "pro_monthly", transaction="txn_2", custom=False)
    with connect() as db:
        assert len(rows(db, "select * from payments")) == 2
    assert teacher.post("/v1/billing/portal").json()["url"] == "https://paddle.test/portal"


def test_a_paddle_refund_counts_only_once_approved(teacher, providers):
    paddle_charge(providers, user_id(teacher), "pack", sub=None)
    assert teacher.account()["creditsLeft"] == 28
    refund = {"action": "refund", "status": "pending_approval", "transaction_id": "txn_1"}
    providers.paddle("adjustment.created", refund)
    assert teacher.account()["creditsLeft"] == 28
    providers.paddle("adjustment.updated", {**refund, "status": "approved"})
    assert teacher.account()["creditsLeft"] == 3


def test_what_was_bought_comes_from_the_price_not_from_the_buyers_words(teacher, providers):
    providers.paddle("transaction.completed", {
        "id": "txn_x", "custom_data": {"user_id": user_id(teacher), "sku": "institute_yearly"},
        "items": [{"price": {"id": "pri_pack"}}]})
    account = teacher.account()
    assert account["plan"] == "free" and account["creditsLeft"] == 28


def test_checkout_asks_the_right_provider(teacher, providers):
    url = teacher.post("/v1/billing/checkout", json={"sku": "pack", "currency": "inr"}).json()["url"]
    assert url == "https://rzp.io/i/test"
    sent = providers.sent[-1][1]
    assert sent["amount"] == 14900 and sent["notes"]["sku"] == "pack"
    teacher.post("/v1/billing/checkout", json={"sku": "pro_yearly", "currency": "inr"})
    assert providers.sent[-1][1]["plan_id"] == "plan_pro_yearly" and providers.sent[-1][1]["total_count"] == 10
    url = teacher.post("/v1/billing/checkout", json={"sku": "creator", "currency": "usd"}).json()["url"]
    assert url.endswith("_ptxn=txn_1")
    assert providers.sent[-1][1]["items"] == [{"price_id": "pri_creator", "quantity": 1}]
    assert teacher.post("/v1/billing/checkout", json={"sku": "gold", "currency": "inr"}).status_code == 422


def test_no_second_subscription_while_one_renews(teacher, providers):
    charged(providers, user_id(teacher))
    refused = teacher.post("/v1/billing/checkout", json={"sku": "pro_yearly", "currency": "inr"})
    assert refused.status_code == 409


def test_checkout_says_so_when_payments_are_not_set_up(teacher):
    refused = teacher.post("/v1/billing/checkout", json={"sku": "pack", "currency": "inr"})
    assert refused.status_code == 503 and refused.json()["detail"]["code"] == "payments_off"


# MARK: Owner dashboard and web pages

def test_the_dashboard_needs_the_owners_password(client, teacher, claude, providers, monkeypatch):
    assert client.get("/owner").status_code == 404
    monkeypatch.setenv("OWNER_PASSWORD", "open sesame")
    assert client.get("/owner").status_code == 401
    assert client.get("/owner", auth=("owner", "wrong")).status_code == 401
    charged(providers, user_id(teacher))
    teacher.notes(lecture())
    page = client.get("/owner", auth=("owner", "open sesame"))
    assert page.status_code == 200
    assert "teacher@example.com" in page.text and "$3.32" in page.text  # ₹299 at ₹90


def test_the_dashboard_writes_losses_with_the_sign_first():
    assert dashboard.money(-0.0036) == "-$0.0036" and dashboard.money(0) == "$0.00" and dashboard.money(-12.5) == "-$12.50"


def test_the_dashboard_escapes_what_users_typed(client, mail, claude, monkeypatch):
    monkeypatch.setenv("OWNER_PASSWORD", "pw")
    mac = Mac(client, mail, email="a&b@example.com").sign_in()
    mac.notes(lecture())
    assert "a&amp;b@example.com" in client.get("/owner", auth=("owner", "pw")).text


def test_the_sign_in_page_links_to_the_app_and_refuses_odd_tokens(client):
    assert 'href="boardlight://signin?token=abc_-123"' in client.get("/signin?token=abc_-123").text
    assert client.get('/signin?token="><script>').status_code == 400


def test_prices_come_from_the_server(client):
    assert client.get("/v1/prices").json()["plans"][2]["inr"]["monthly"] == 299


def test_a_creator_has_a_name_that_can_be_changed(client, mail):
    mac = Mac(client, mail, email="asha@school.in")
    response = client.post("/v1/auth/request", json={"email": mac.email, "deviceId": mac.device, "name": "  Asha Rao "})
    assert response.status_code == 200, response.text
    signed_in = mac.exchange(mail[-1][2].split("token=")[1].split()[0])
    assert signed_in.json()["account"]["name"] == "Asha Rao"

    # Signing in again without one keeps it.
    mac.sign_in()
    assert mac.account()["name"] == "Asha Rao"

    assert mac.post("/v1/profile", json={"name": "Asha R."}).json()["name"] == "Asha R."
    assert mac.post("/v1/profile", json={"name": "x" * 61}).status_code == 422
    assert mac.post("/v1/profile", json={"name": "two\nlines"}).status_code == 422
    assert client.post("/v1/profile", json={"name": "Nobody"}).status_code == 401
    assert mac.account()["name"] == "Asha R."


def test_the_development_server_can_open_the_link_instead_of_emailing_it(client, monkeypatch):
    opened = []
    monkeypatch.setattr(accounts.webbrowser, "open", opened.append)
    monkeypatch.delenv("SMTP_HOST", raising=False)
    monkeypatch.setenv("BOARDLIGHT_DEV", "1")
    body = {"email": "asha@school.in", "deviceId": str(uuid.uuid4())}

    assert client.post("/v1/auth/request", json=body).status_code == 200
    assert opened == []  # only when asked for

    monkeypatch.setenv("BOARDLIGHT_DEV_OPEN_LINKS", "1")
    assert client.post("/v1/auth/request", json=body).status_code == 200
    assert len(opened) == 1 and "/signin?token=" in opened[0]

    monkeypatch.delenv("BOARDLIGHT_DEV")
    assert client.post("/v1/auth/request", json=body).status_code == 503
    assert len(opened) == 1
