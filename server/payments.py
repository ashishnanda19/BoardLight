"""Razorpay (India) and Paddle (everywhere else): checkout, cancelling and webhooks.

The app never says what somebody bought: the provider's signed webhook does, and the
amount or price identifier decides what is granted.
"""

import hashlib
import hmac
import json
import logging
import time
import uuid
from datetime import datetime, timedelta, timezone

import httpx

from config import base_url, env, plan, prices
from credits import add_months, grant, grant_subscription_month, lock, now, refuse, revoke
from db import connect, one

log = logging.getLogger("boardlight")

# What can be bought. Subscriptions carry their period.
SKUS = ("creator", "pack", "pro_monthly", "pro_yearly", "institute_monthly", "institute_yearly")


def is_subscription(sku: str) -> bool:
    return sku.startswith(("pro_", "institute_"))


def split(sku: str) -> tuple[str, str]:
    name, period = sku.split("_")
    return name, period


def amount(sku: str, currency: str) -> float:
    if sku == "pack":
        return prices()["creditPack"][currency]
    if sku == "creator":
        return plan("creator")[currency]["once"]
    name, period = split(sku)
    return plan(name)[currency][period]


def title(sku: str) -> str:
    if sku == "pack":
        return f"Boardlight {prices()['creditPack']['credits']} AI lecture credits"
    if sku == "creator":
        return "Boardlight Creator licence"
    name, period = split(sku)
    return f"Boardlight {plan(name)['name']}, {period}"


def setting(name: str) -> str:
    value = env(name)
    if not value:
        refuse(503, "payments_off", "Paid plans aren't open yet. The free plan keeps working.")
    return value


def call(method: str, url: str, **options) -> dict:
    try:
        response = httpx.request(method, url, timeout=20, **options)
    except httpx.HTTPError as error:
        log.warning("payment provider unreachable: %s", error)
        refuse(503, "provider_down", "The payment service can't be reached.")
    if response.status_code >= 300:
        log.warning("payment provider %s %s: %s %s", method, url, response.status_code, response.text[:500])
        refuse(502, "provider_refused", "The payment service refused the request.")
    return response.json()


# MARK: Razorpay

def razorpay(method: str, path: str, body: dict) -> dict:
    keys = (setting("RAZORPAY_KEY_ID"), setting("RAZORPAY_KEY_SECRET"))
    return call(method, f"https://api.razorpay.com/v1/{path}", json=body, auth=keys)


def razorpay_checkout(user: dict, sku: str) -> str:
    notes = {"user_id": str(user["id"]), "sku": sku}
    if is_subscription(sku):
        body = {
            "plan_id": setting(f"RAZORPAY_PLAN_{sku.upper()}"),
            # Razorpay wants an end: ten years, either way.
            "total_count": 120 if sku.endswith("monthly") else 10,
            "notes": notes,
        }
        return razorpay("POST", "subscriptions", body)["short_url"]
    body = {
        "amount": round(amount(sku, "inr") * 100),
        "currency": "INR",
        "description": title(sku),
        "customer": {"email": user["email"]},
        "notes": notes,
        "callback_url": f"{base_url()}/paid",
        "callback_method": "get",
    }
    return razorpay("POST", "payment_links/", body)["short_url"]


def verify_razorpay(body: bytes, signature: str) -> bool:
    secret = env("RAZORPAY_WEBHOOK_SECRET")
    expected = hmac.new(secret.encode(), body, hashlib.sha256).hexdigest()
    return bool(secret) and hmac.compare_digest(expected, signature)


# MARK: Paddle

def paddle(method: str, path: str, body: dict) -> dict:
    live = env("PADDLE_ENVIRONMENT") == "live"
    host = "https://api.paddle.com" if live else "https://sandbox-api.paddle.com"
    headers = {"Authorization": f"Bearer {setting('PADDLE_API_KEY')}"}
    return call(method, f"{host}/{path}", json=body, headers=headers)["data"]


def paddle_price(sku: str) -> str:
    return setting(f"PADDLE_PRICE_{sku.upper()}")


def paddle_sku(price_id: str) -> str | None:
    return next((sku for sku in SKUS if env(f"PADDLE_PRICE_{sku.upper()}") == price_id), None)


def paddle_checkout(user: dict, sku: str) -> str:
    body = {
        "items": [{"price_id": paddle_price(sku), "quantity": 1}],
        "custom_data": {"user_id": str(user["id"]), "sku": sku},
    }
    url = (paddle("POST", "transactions", body).get("checkout") or {}).get("url")
    if not url:
        refuse(503, "payments_off", "Paddle has no default payment link set.")
    return url


def verify_paddle(body: bytes, signature: str, at: float | None = None) -> bool:
    secret = env("PADDLE_WEBHOOK_SECRET")
    parts = dict(p.split("=", 1) for p in signature.split(";") if "=" in p)
    stamp, given = parts.get("ts", ""), parts.get("h1", "")
    if not secret or not stamp.isdigit() or abs((at or time.time()) - int(stamp)) > 300:
        return False
    expected = hmac.new(secret.encode(), stamp.encode() + b":" + body, hashlib.sha256).hexdigest()
    return hmac.compare_digest(expected, given)


# MARK: Cancelling and the billing portal

def cancel(subscription: dict) -> None:
    """Stops the next renewal; what is paid for stays."""
    if subscription["provider"] == "razorpay":
        razorpay("POST", f"subscriptions/{subscription['provider_sub_id']}/cancel", {"cancel_at_cycle_end": True})
    else:
        paddle("POST", f"subscriptions/{subscription['provider_sub_id']}/cancel",
               {"effective_from": "next_billing_period"})


def portal(subscription: dict) -> str | None:
    """Paddle hosts a billing page; Razorpay has none."""
    if subscription["provider"] != "paddle" or not subscription["provider_customer_id"]:
        return None
    session = paddle("POST", f"customers/{subscription['provider_customer_id']}/portal-sessions",
                     {"subscription_ids": [subscription["provider_sub_id"]]})
    return session["urls"]["general"]["overview"]


# MARK: Applying what happened

def buyer(db, user_id: str | None) -> dict | None:
    try:
        return one(db, "select * from users where id = %s", uuid.UUID(str(user_id)))
    except ValueError:
        return None


def record_payment(db, user_id, provider: str, ref: str, sku: str, minor: int, currency: str) -> None:
    db.execute("insert into payments (user_id, provider, provider_ref, sku, amount_minor, currency) "
               "values (%s, %s, %s, %s, %s, %s) on conflict (provider, provider_ref) do nothing",
               (user_id, provider, ref, sku, minor, currency.lower()))


def bought_once(db, user: dict, provider: str, ref: str, sku: str) -> None:
    lock(db, user["id"])
    if sku == "creator":
        db.execute("insert into licenses (user_id, provider, provider_ref) values (%s, %s, %s) "
                   "on conflict (provider, provider_ref) do nothing", (user["id"], provider, ref))
        # The included credits come once per person, not once per purchase.
        grant(db, user["id"], plan("creator")["credits"], "creator", f"creator:{user['id']}")
    elif sku == "pack":
        pack = prices()["creditPack"]
        grant(db, user["id"], pack["credits"], "pack", f"pack:{provider}:{ref}",
              add_months(now(), pack["validityMonths"]))


def paid_period(db, user_id, provider: str, sub_id: str, sku: str, start: datetime, end: datetime,
                customer: str | None = None) -> None:
    """A subscription was paid for, from `start` to `end`."""
    name, period = split(sku)
    lock(db, user_id)
    subscription = one(db, """
        insert into subscriptions (user_id, plan, period, provider, provider_sub_id, provider_customer_id,
                                   anchor_at, paid_until)
        values (%s, %s, %s, %s, %s, %s, %s, %s)
        on conflict (provider, provider_sub_id) do update set
            plan = excluded.plan, period = excluded.period,
            provider_customer_id = coalesce(excluded.provider_customer_id, subscriptions.provider_customer_id),
            paid_until = greatest(subscriptions.paid_until, excluded.paid_until),
            status = case when subscriptions.status = 'cancelled' then 'cancelled' else 'active' end
        returning *""", user_id, name, period, provider, sub_id, customer, start, end)
    grant_subscription_month(db, subscription, now())


def set_status(db, provider: str, sub_id: str, status: str) -> None:
    db.execute("update subscriptions set status = %s where provider = %s and provider_sub_id = %s",
               (status, provider, sub_id))


def refunded(db, provider: str, ref: str) -> None:
    """Takes back what the payment bought. Anything already made with it stays on the Mac."""
    payment = one(db, "update payments set refunded_at = now() where provider = %s and provider_ref = %s "
                      "and refunded_at is null returning *", provider, ref)
    if not payment:
        return
    lock(db, payment["user_id"])
    if payment["sku"] == "creator":
        db.execute("update licenses set status = 'refunded' where provider = %s and provider_ref = %s",
                   (provider, ref))
        revoke(db, f"creator:{payment['user_id']}")
    elif payment["sku"] == "pack":
        revoke(db, f"pack:{provider}:{ref}")
    else:
        name, _ = split(payment["sku"])
        for s in db.execute("select * from subscriptions where user_id = %s and plan = %s and provider = %s",
                            (payment["user_id"], name, provider)).fetchall():
            db.execute("update subscriptions set paid_until = now(), status = 'cancelled' where id = %s", (s["id"],))
            for row in db.execute("select key from credit_ledger where key like %s and expires_at > now()",
                                  (f"plan:{s['id']}:%",)).fetchall():
                revoke(db, row["key"])


def moment(seconds) -> datetime:
    return datetime.fromtimestamp(seconds, timezone.utc)


def apply_razorpay(db, event: str, payload: dict) -> None:
    def entity(name: str) -> dict:
        return (payload.get(name) or {}).get("entity") or {}

    if event == "payment_link.paid":
        link, payment = entity("payment_link"), entity("payment")
        notes = link.get("notes") or payment.get("notes") or {}
        sku, user = notes.get("sku"), buyer(db, notes.get("user_id"))
        if not user or sku not in ("creator", "pack") or payment.get("amount", 0) < round(amount(sku, "inr") * 100):
            log.warning("razorpay %s ignored: %s", event, payment.get("id"))
            return
        record_payment(db, user["id"], "razorpay", payment["id"], sku, payment["amount"], "inr")
        bought_once(db, user, "razorpay", payment["id"], sku)
    elif event.startswith("subscription."):
        sub = entity("subscription")
        if event == "subscription.charged":
            notes, payment = sub.get("notes") or {}, entity("payment")
            sku, user = notes.get("sku"), buyer(db, notes.get("user_id"))
            if not user or sku not in SKUS or not is_subscription(sku):
                log.warning("razorpay %s ignored: %s", event, sub.get("id"))
                return
            record_payment(db, user["id"], "razorpay", payment["id"], sku, payment["amount"], "inr")
            paid_period(db, user["id"], "razorpay", sub["id"], sku, moment(sub["current_start"]),
                        moment(sub["current_end"]), sub.get("customer_id"))
        elif event in ("subscription.pending", "subscription.halted"):
            set_status(db, "razorpay", sub["id"], "payment_failed")
        elif event == "subscription.cancelled":
            set_status(db, "razorpay", sub["id"], "cancelled")
    elif event == "refund.processed":
        refunded(db, "razorpay", entity("refund").get("payment_id", ""))


def apply_paddle(db, event: str, data: dict) -> None:
    def date(text: str) -> datetime:
        return datetime.fromisoformat(text.replace("Z", "+00:00"))

    if event == "transaction.completed":
        item = (data.get("items") or [{}])[0]
        sku = paddle_sku((item.get("price") or {}).get("id", ""))
        sub_id = data.get("subscription_id")
        known = sub_id and one(db, "select user_id from subscriptions where provider = 'paddle' "
                                   "and provider_sub_id = %s", sub_id)
        user = buyer(db, known["user_id"] if known else (data.get("custom_data") or {}).get("user_id"))
        if not user or not sku:
            log.warning("paddle %s ignored: %s", event, data.get("id"))
            return
        total = int(((data.get("details") or {}).get("totals") or {}).get("total") or 0)
        record_payment(db, user["id"], "paddle", data["id"], sku, total, data.get("currency_code", "usd"))
        if not is_subscription(sku):
            bought_once(db, user, "paddle", data["id"], sku)
            return
        period = data.get("billing_period") or {}
        start = date(period["starts_at"]) if period else now()
        end = date(period["ends_at"]) if period else add_months(start, 1 if sku.endswith("monthly") else 12)
        paid_period(db, user["id"], "paddle", sub_id, sku, start, end, data.get("customer_id"))
    elif event == "transaction.payment_failed" and data.get("subscription_id"):
        set_status(db, "paddle", data["subscription_id"], "payment_failed")
    elif event == "subscription.canceled":
        set_status(db, "paddle", data["id"], "cancelled")
    elif event == "subscription.updated":
        scheduled = (data.get("scheduled_change") or {}).get("action") == "cancel"
        db.execute("update subscriptions set cancel_at_period_end = %s where provider = 'paddle' "
                   "and provider_sub_id = %s", (scheduled, data["id"]))
    elif event in ("adjustment.created", "adjustment.updated"):
        if data.get("action") == "refund" and data.get("status") == "approved":
            refunded(db, "paddle", data.get("transaction_id", ""))


def handle(provider: str, event_id: str, event: str, content: dict) -> None:
    """Applies a verified webhook exactly once. A failure rolls back, so the provider retries."""
    with connect() as db:
        new = one(db, "insert into webhook_events (provider, event_id, type) values (%s, %s, %s) "
                      "on conflict do nothing returning event_id", provider, event_id, event)
        if new:
            (apply_razorpay if provider == "razorpay" else apply_paddle)(db, event, content)
