"""Settings come from environment variables; .env.example lists their names."""

import json
import os
from functools import lru_cache
from pathlib import Path

HERE = Path(__file__).parent

# What one AI class is assumed to cost and what the payment providers keep (SPEC 4.6).
# Used by the margin test and the owner dashboard.
AI_COST_PER_CREDIT_USD = 0.01
INR_PER_USD = 90.0
RAZORPAY_FEE = 0.0236  # 2% plus 18% GST on the fee
PADDLE_FEE = 0.05
PADDLE_FEE_FIXED_USD = 0.50


def env(name: str, default: str = "") -> str:
    return os.environ.get(name, "").strip() or default


@lru_cache
def prices() -> dict:
    return json.loads((HERE / "price_config.json").read_text())


def plan(plan_id: str) -> dict:
    return next(p for p in prices()["plans"] if p["id"] == plan_id)


def base_url() -> str:
    return env("BOARDLIGHT_BASE_URL", "http://127.0.0.1:8787").rstrip("/")


def daily_spend_cap() -> float:
    return float(env("DAILY_SPEND_CAP_USD", "5"))
