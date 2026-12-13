"""SPEC Milestone 7: buy Pro, process a lecture, see a credit deducted, run out of credits,
buy a pack, and cancel.

The server is real, with a real database. Claude, email and the two payment providers are
stand-ins; the providers' webhooks are signed the way the real ones are. The same journey has
to be repeated against Razorpay's and Paddle's test modes once their keys exist.
"""

import time
import uuid

import pytest

from db import connect, one


def razorpay_events(providers, user):
    def buy_pro():
        providers.razorpay("subscription.charged", {
            "subscription": {"id": "sub_1", "current_start": int(time.time()),
                             "current_end": int(time.time()) + 30 * 86400,
                             "notes": {"user_id": user, "sku": "pro_monthly"}},
            "payment": {"id": "pay_pro", "amount": 29900}})

    def buy_pack():
        providers.razorpay("payment_link.paid", {
            "payment_link": {"notes": {"user_id": user, "sku": "pack"}},
            "payment": {"id": "pay_pack", "amount": 14900}})

    def cancelled():
        providers.razorpay("subscription.cancelled", {"subscription": {"id": "sub_1"}})

    return "inr", buy_pro, buy_pack, cancelled


def paddle_events(providers, user):
    def transaction(identifier, sku, sub):
        providers.paddle("transaction.completed", {
            "id": identifier, "subscription_id": sub, "customer_id": "ctm_1", "currency_code": "USD",
            "custom_data": {"user_id": user, "sku": sku}, "items": [{"price": {"id": f"pri_{sku}"}}],
            "billing_period": {"starts_at": "2000-01-01T00:00:00Z", "ends_at": "2099-01-01T00:00:00Z"} if sub else None,
            "details": {"totals": {"total": "700" if sub else "300"}}})

    return ("usd", lambda: transaction("txn_pro", "pro_monthly", "sub_1"),
            lambda: transaction("txn_pack", "pack", None),
            lambda: providers.paddle("subscription.canceled", {"id": "sub_1"}))


@pytest.mark.parametrize("events", [razorpay_events, paddle_events], ids=["razorpay", "paddle"])
def test_buy_use_run_out_top_up_and_cancel(events, teacher, claude, providers, clock):
    with connect() as db:
        user = str(one(db, "select id from users")["id"])
    currency, buy_pro, buy_pack, cancelled = events(providers, user)
    lecture = lambda: str(uuid.uuid4())

    # Buy Pro.
    assert teacher.post("/v1/billing/checkout", json={"sku": "pro_monthly", "currency": currency}).status_code == 200
    assert teacher.account()["plan"] == "free", "nothing changes until the provider says it was paid"
    buy_pro()
    account = teacher.account()
    assert (account["plan"], account["creditsLeft"]) == ("pro", 60)

    # Process a lecture: notes and reels for one credit.
    first = lecture()
    assert teacher.notes(first).status_code == 200
    assert teacher.reels(first).status_code == 200
    assert teacher.account()["creditsLeft"] == 59

    # Run out. The daily limit is 10 classes, so this takes six days.
    for n in range(59):
        if n % 9 == 0:
            clock(days=1)
        assert teacher.notes(lecture()).status_code == 200
    assert teacher.account()["creditsLeft"] == 0
    refused = teacher.notes(lecture())
    assert refused.status_code == 402 and refused.json()["detail"]["code"] == "no_credits"

    # Buy a pack and carry on.
    assert teacher.post("/v1/billing/checkout", json={"sku": "pack", "currency": currency}).status_code == 200
    buy_pack()
    assert teacher.account()["creditsLeft"] == 25
    assert teacher.notes(lecture()).status_code == 200
    assert teacher.account()["creditsLeft"] == 24

    # Cancel: the plan lasts to the end of what was paid for, and the pack stays.
    account = teacher.post("/v1/billing/cancel").json()
    assert account["plan"] == "pro" and account["renewsAt"] is None
    cancelled()
    assert teacher.account()["plan"] == "pro"
    if events is razorpay_events:
        clock(days=30)
        account = teacher.account()
        assert (account["plan"], account["packCredits"]) == ("free", 24)
