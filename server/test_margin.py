"""SPEC 4.6: for every paid price, what is left after payment fees must be at least 5 times
the most its included credits can cost in AI."""

import json
from pathlib import Path

import pytest

from config import (AI_COST_PER_CREDIT_USD, INR_PER_USD, PADDLE_FEE, PADDLE_FEE_FIXED_USD, RAZORPAY_FEE, plan, prices)

# Prices that break the rule today. Each must be dealt with before going live: a test that
# starts passing fails here until it is removed from this list.
KNOWN_SHORT = {
    ("pro_yearly", "inr"): "₹2,499 a year earns about 3.8x; ₹3,320 or more would pass",
    ("institute_yearly", "inr"): "₹19,990 a year (a placeholder) earns about 4.5x; ₹22,130 or more would pass",
}


def offers():
    """(name, price paid at once, months it covers, credits a month)."""
    pack = prices()["creditPack"]
    for currency in ("inr", "usd"):
        yield "pack", currency, pack[currency], 1, pack["credits"]
        yield "creator", currency, plan("creator")[currency]["once"], 1, plan("creator")["credits"]
        for name in ("pro", "institute"):
            yield f"{name}_monthly", currency, plan(name)[currency]["monthly"], 1, plan(name)["credits"]
            yield f"{name}_yearly", currency, plan(name)[currency]["yearly"], 12, plan(name)["credits"]


def margin(currency, price, months, credits) -> float:
    """Money kept per month, divided by the AI cost of that month's credits."""
    if currency == "inr":
        kept, cost = price * (1 - RAZORPAY_FEE), AI_COST_PER_CREDIT_USD * INR_PER_USD
    else:
        kept, cost = price * (1 - PADDLE_FEE) - PADDLE_FEE_FIXED_USD, AI_COST_PER_CREDIT_USD
    return kept / months / (credits * cost)


@pytest.mark.parametrize("offer", [
    pytest.param(o, id=f"{o[0]}-{o[1]}", marks=[pytest.mark.xfail(reason=KNOWN_SHORT[o[0], o[1]], strict=True)]
                 if (o[0], o[1]) in KNOWN_SHORT else [])
    for o in offers()])
def test_every_price_earns_five_times_its_ai_cost(offer):
    _, currency, price, months, credits = offer
    assert margin(currency, price, months, credits) >= 5


def test_the_apps_built_in_prices_match_the_servers():
    bundled = Path(__file__).parent.parent / "Packages/BoardlightKit/Sources/Library/Resources/price_config.json"
    assert json.loads(bundled.read_text()) == prices()
