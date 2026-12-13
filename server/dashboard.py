"""The owner's page: money in, AI cost, margin per plan and the costliest users (SPEC 4.6)."""

import base64
import html
import secrets
from datetime import timedelta

from fastapi import APIRouter, Header, HTTPException
from fastapi.responses import HTMLResponse

import credits
from config import (INR_PER_USD, PADDLE_FEE, PADDLE_FEE_FIXED_USD, RAZORPAY_FEE, daily_spend_cap, env)
from db import connect, rows

router = APIRouter()


def dollars(minor: int, currency: str) -> float:
    return minor / 100 / (INR_PER_USD if currency == "inr" else 1)


def fee(payment: dict) -> float:
    amount = dollars(payment["amount_minor"], payment["currency"])
    if payment["provider"] == "razorpay":
        return amount * RAZORPAY_FEE
    return amount * PADDLE_FEE + PADDLE_FEE_FIXED_USD


def figures(db, days: int) -> dict:
    since = credits.now() - timedelta(days=days)
    plans = {name: {"payments": 0, "revenue": 0.0, "fees": 0.0, "ai": 0.0, "jobs": 0}
             for name in ("free", "creator", "pro", "institute", "pack")}
    for payment in rows(db, "select * from payments where created_at >= %s and refunded_at is null", since):
        row = plans[payment["sku"].split("_")[0]]
        row["payments"] += 1
        row["revenue"] += dollars(payment["amount_minor"], payment["currency"])
        row["fees"] += fee(payment)
    for job in rows(db, "select plan, count(*) as jobs, sum(cost_usd) as cost from ai_jobs "
                        "where created_at >= %s group by plan", since):
        plans[job["plan"]]["ai"] += float(job["cost"])
        plans[job["plan"]]["jobs"] += job["jobs"]
    users = rows(db, """
        select u.email, u.name, count(*) as jobs, sum(j.cost_usd) as cost,
               (select coalesce(sum(case when p.currency = 'inr' then p.amount_minor / %s else p.amount_minor end), 0) / 100
                from payments p where p.user_id = u.id and p.refunded_at is null and p.created_at >= %s) as paid
        from ai_jobs j join users u on u.id = j.user_id
        where j.created_at >= %s group by u.id order by cost desc limit 20
    """, INR_PER_USD, since, since)
    return {"days": days, "plans": plans, "users": users, "today": credits.spent_today(db), "cap": daily_spend_cap()}


def money(value: float) -> str:
    """Cents, or four places when the amount is under a cent."""
    places = 4 if 0 < abs(value) < 0.01 else 2
    return f"{'-' if value < 0 else ''}${abs(value):.{places}f}"


def table(headings: list[str], lines: list[list[str]]) -> str:
    head = "".join(f"<th>{h}</th>" for h in headings)
    body = "".join("<tr>" + "".join(f"<td>{html.escape(c)}</td>" for c in line) + "</tr>" for line in lines)
    return f"<table><thead><tr>{head}</tr></thead><tbody>{body or '<tr><td colspan=9>Nothing yet.</td></tr>'}</tbody></table>"


def render(data: dict) -> str:
    plans = data["plans"]
    total = {key: sum(p[key] for p in plans.values()) for key in ("revenue", "fees", "ai")}
    margin = total["revenue"] - total["fees"] - total["ai"]
    by_plan = [[name.capitalize() if name != "pack" else "Credit packs", str(p["payments"]), f"${p['revenue']:.2f}",
                f"${p['fees']:.2f}", str(p["jobs"]), f"${p['ai']:.4f}", money(p['revenue'] - p['fees'] - p['ai'])]
               for name, p in plans.items()]
    by_user = [[f"{u['name']} <{u['email']}>" if u["name"] else u["email"], str(u["jobs"]), f"${float(u['cost']):.4f}", f"${float(u['paid']):.2f}"] for u in data["users"]]
    cards = "".join(f"<div class=card><span>{label}</span><b>{value}</b></div>" for label, value in (
        ("Revenue", f"${total['revenue']:.2f}"), ("Payment fees", f"${total['fees']:.2f}"),
        ("AI cost", f"${total['ai']:.4f}"), ("Margin", money(margin)),
        ("AI spend today", f"${data['today']:.4f} of ${data['cap']:.2f}")))
    return f"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Boardlight owner dashboard</title>
<style>body{{font:15px/1.5 -apple-system,system-ui,sans-serif;background:#FFFBF0;color:#161616;max-width:60rem;
margin:2rem auto;padding:0 1rem}}.cards{{display:flex;flex-wrap:wrap;gap:.75rem}}.card{{border:2px solid #161616;
border-radius:12px;background:#fff;padding:.7rem 1rem}}.card span{{display:block;font-size:13px}}.card b{{font-size:22px}}
.scroll{{overflow-x:auto}}table{{border-collapse:collapse;width:100%;background:#fff}}th,td{{border-bottom:1px solid #ddd;
padding:.45rem .7rem;text-align:right;white-space:nowrap}}th:first-child,td:first-child{{text-align:left}}</style></head>
<body><h1>Owner dashboard</h1><p>Last {data['days']} days, in US dollars at ₹{INR_PER_USD:.0f} to the dollar.
Payment fees are estimates. Refunded payments are left out. AI cost is counted under the plan the user was on,
so classes paid for with a credit pack show under that plan, not under Credit packs.</p><div class=cards>{cards}</div>
<h2>By plan</h2><div class=scroll>{table(["Plan", "Payments", "Revenue", "Fees", "AI jobs", "AI cost", "Margin"], by_plan)}</div>
<h2>Top users by AI cost</h2><div class=scroll>{table(["User", "AI jobs", "AI cost", "Paid"], by_user)}</div>
</body></html>"""


@router.get("/owner", response_class=HTMLResponse)
def owner(authorization: str = Header(default=""), days: int = 30):
    password = env("OWNER_PASSWORD")
    if not password:
        raise HTTPException(404)
    try:
        _, given = base64.b64decode(authorization.removeprefix("Basic ")).decode().split(":", 1)
    except ValueError:
        given = ""
    if not secrets.compare_digest(given.encode(), password.encode()):
        raise HTTPException(401, "Sign in.", headers={"WWW-Authenticate": 'Basic realm="Boardlight owner"'})
    with connect() as db:
        return HTMLResponse(render(figures(db, max(1, min(days, 366)))), headers={"Cache-Control": "no-store"})
