"""The two AI endpoints. A stand-in replaces Claude, so it costs nothing and needs no key."""

import uuid

import pytest
from fastapi.testclient import TestClient

import ai
import app as server
import config


@pytest.fixture
def post(teacher):
    def send(path, body, **headers):
        return teacher.client.post(path, json=body, headers={**teacher.headers, **headers})
    return send


def body(*texts, script="hinglish"):
    return {"lectureId": str(uuid.uuid4()), "title": "Sorting", "script": script,
            "sections": [{"start": i, "end": i + 1, "text": text} for i, text in enumerate(texts)]}


def reels_body(*texts, count=3):
    return {"lectureId": str(uuid.uuid4()), "title": "Recursion", "script": "hinglish", "count": count,
            "sentences": [{"start": i * 10, "end": i * 10 + 8, "text": text} for i, text in enumerate(texts)]}


def test_returns_one_entry_per_section(claude, post):
    response = post("/v1/notes", body("bubble sort", "binary tree"))
    assert response.status_code == 200
    assert response.json()["sections"][1] == {"heading": "Heading 1", "keyPoints": ["a", "b", "c"]}
    request = claude.calls[0]
    assert request["model"] == "claude-haiku-5-5"
    assert request["system"][0]["cache_control"] == {"type": "ephemeral"}
    assert "Notes language: hinglish" in request["messages"][0]["content"]


def test_long_classes_are_split_into_several_requests(claude, post):
    long = "x" * 40_000
    response = post("/v1/notes", body(long, long, long))
    assert response.status_code == 200
    assert len(claude.calls) == 3
    assert len(response.json()["sections"]) == 3


@pytest.mark.parametrize("stop_reason, extra", [("refusal", 0), ("max_tokens", 0), ("end_turn", 1)])
def test_an_unusable_answer_is_an_error(claude, post, stop_reason, extra):
    claude.stop_reason, claude.extra = stop_reason, extra
    assert post("/v1/notes", body("text")).status_code == 502


def test_says_so_when_there_is_no_key(monkeypatch, tmp_path, post):
    for name in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_PROFILE"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("HOME", str(tmp_path))  # ignore any sign-in on this Mac
    ai.claude.cache_clear()
    assert post("/v1/notes", body("text")).status_code == 503


def test_rejects_what_it_should(claude, post, teacher):
    assert post("/v1/notes", body("x" * 200_000)).status_code == 413
    assert post("/v1/notes", body("x", script="french")).status_code == 422
    assert post("/v1/notes", {**body("x"), "sections": []}).status_code == 422
    assert post("/v1/notes", body("x"), host="evil.example").status_code == 400
    plain = teacher.client.post("/v1/notes", content="{}",
                                headers={**teacher.headers, "content-type": "text/plain"})
    assert plain.status_code in (415, 422)
    assert teacher.client.post("/v1/notes", json=body("x")).status_code == 401
    assert claude.calls == []


def test_picks_reels_and_drops_sentences_that_do_not_exist(claude, post):
    response = post("/v1/reels", reels_body("base case", "recursive case"))
    assert response.status_code == 200
    assert response.json() == {"clips": [{"first": 0, "last": 1, "title": "Base case"}]}
    content = claude.calls[0]["messages"][0]["content"]
    assert "[1 | 10-18] recursive case" in content and "Clips: 3" in content


def test_a_long_class_is_asked_for_in_parts_with_the_same_numbering(claude, post):
    long = "x" * 40_000
    response = post("/v1/reels", reels_body(long, long, long))
    assert [(c["first"], c["last"]) for c in response.json()["clips"]] == [(0, 0), (1, 1), (2, 2)]


def test_reels_reject_the_same_things(claude, post):
    claude.stop_reason = "refusal"
    assert post("/v1/reels", reels_body("text")).status_code == 502
    assert post("/v1/reels", reels_body("x" * 200_000)).status_code == 413
    assert post("/v1/reels", reels_body("x", count=50)).status_code == 422


def test_addresses_on_vercel(monkeypatch):
    assert config.base_url() == "http://127.0.0.1:8787"
    assert config.allowed_hosts() == ["127.0.0.1", "localhost"]
    monkeypatch.setenv("VERCEL", "1")
    monkeypatch.setenv("VERCEL_PROJECT_PRODUCTION_URL", "boardlight.example")
    assert config.base_url() == "https://boardlight.example"
    assert config.allowed_hosts() == ["*"]
    monkeypatch.setenv("BOARDLIGHT_BASE_URL", "https://mine.example/")
    assert config.base_url() == "https://mine.example"


def test_no_database_is_a_clear_answer(monkeypatch):
    monkeypatch.setenv("DATABASE_URL", "host=/nowhere dbname=none")
    reply = TestClient(server.app, base_url="http://localhost").get(
        "/v1/account", headers={"Authorization": "Bearer x"})
    assert reply.status_code == 503
    assert reply.json()["detail"]["code"] == "unavailable"
