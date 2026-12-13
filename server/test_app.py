"""Uses a stand-in for Claude, so it costs nothing and needs no key."""

from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

import app as server


class FakeClaude:
    def __init__(self, stop_reason="end_turn", extra=0):
        self.calls = []
        self.stop_reason = stop_reason
        self.extra = extra
        self.messages = self

    def parse(self, **request):
        self.calls.append(request)
        count = request["messages"][0]["content"].count("<section number=") + self.extra
        sections = [server.Written(heading=f"Heading {n}", key_points=["a", "b", "c"]) for n in range(count)]
        usage = SimpleNamespace(input_tokens=1000, output_tokens=200,
                                cache_creation_input_tokens=0, cache_read_input_tokens=None)
        return SimpleNamespace(stop_reason=self.stop_reason, usage=usage,
                               parsed_output=server.Notes(sections=sections))


@pytest.fixture
def make_client():
    def make(fake):
        server.app.dependency_overrides[server.claude] = lambda: fake
        return TestClient(server.app, base_url="http://127.0.0.1")
    yield make
    server.app.dependency_overrides.clear()


def body(*texts, script="hinglish"):
    return {"title": "Sorting", "script": script,
            "sections": [{"start": i, "end": i + 1, "text": text} for i, text in enumerate(texts)]}


def test_returns_one_entry_per_section(make_client):
    fake = FakeClaude()
    response = make_client(fake).post("/v1/notes", json=body("bubble sort", "binary tree"))
    assert response.status_code == 200
    assert response.json()["sections"][1] == {"heading": "Heading 1", "keyPoints": ["a", "b", "c"]}
    request = fake.calls[0]
    assert request["model"] == "claude-haiku-5-5"
    assert request["system"][0]["cache_control"] == {"type": "ephemeral"}
    assert "Notes language: hinglish" in request["messages"][0]["content"]


def test_long_classes_are_split_into_several_requests(make_client):
    fake = FakeClaude()
    long = "x" * 40_000
    response = make_client(fake).post("/v1/notes", json=body(long, long, long))
    assert response.status_code == 200
    assert len(fake.calls) == 3
    assert len(response.json()["sections"]) == 3


@pytest.mark.parametrize("fake", [FakeClaude(stop_reason="refusal"), FakeClaude(stop_reason="max_tokens"),
                                  FakeClaude(extra=1)])
def test_an_unusable_answer_is_an_error(make_client, fake):
    assert make_client(fake).post("/v1/notes", json=body("text")).status_code == 502


def test_says_so_when_there_is_no_key(monkeypatch, tmp_path):
    for name in ("ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "ANTHROPIC_PROFILE"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("HOME", str(tmp_path))  # ignore any sign-in on this Mac
    server.claude.cache_clear()
    response = TestClient(server.app, base_url="http://127.0.0.1").post("/v1/notes", json=body("text"))
    assert response.status_code == 503


def test_rejects_what_it_should(make_client):
    client = make_client(FakeClaude())
    assert client.post("/v1/notes", json=body("x" * 700_000)).status_code == 413
    assert client.post("/v1/notes", json=body("x", script="french")).status_code == 422
    assert client.post("/v1/notes", json={"title": "", "script": "hindi", "sections": []}).status_code == 422
    assert client.post("/v1/notes", json=body("x"), headers={"host": "evil.example"}).status_code == 400
    plain = client.post("/v1/notes", content='{"title":"","script":"hindi","sections":[]}',
                        headers={"content-type": "text/plain"})
    assert plain.status_code in (415, 422)


class FakeReelClaude(FakeClaude):
    """Answers every request with the first and last sentence it was shown, plus one made-up pair."""

    def parse(self, **request):
        self.calls.append(request)
        numbers = [int(line[1:line.index(" ")]) for line in request["messages"][0]["content"].splitlines()
                   if line.startswith("[")]
        clips = [server.Clip(first=numbers[0], last=numbers[-1], title="Base case"),
                 server.Clip(first=9999, last=10000, title="Not there")]
        usage = SimpleNamespace(input_tokens=1000, output_tokens=200,
                                cache_creation_input_tokens=0, cache_read_input_tokens=0)
        return SimpleNamespace(stop_reason=self.stop_reason, usage=usage, parsed_output=server.Clips(clips=clips))


def reels_body(*texts, count=3):
    return {"title": "Recursion", "script": "hinglish", "count": count,
            "sentences": [{"start": i * 10, "end": i * 10 + 8, "text": text} for i, text in enumerate(texts)]}


def test_picks_reels_and_drops_sentences_that_do_not_exist(make_client):
    fake = FakeReelClaude()
    response = make_client(fake).post("/v1/reels", json=reels_body("base case", "recursive case"))
    assert response.status_code == 200
    assert response.json() == {"clips": [{"first": 0, "last": 1, "title": "Base case"}]}
    content = fake.calls[0]["messages"][0]["content"]
    assert "[1 | 10-18] recursive case" in content and "Clips: 3" in content


def test_a_long_class_is_asked_for_in_parts_with_the_same_numbering(make_client):
    fake = FakeReelClaude()
    long = "x" * 40_000
    response = make_client(fake).post("/v1/reels", json=reels_body(long, long, long))
    assert [(c["first"], c["last"]) for c in response.json()["clips"]] == [(0, 0), (1, 1), (2, 2)]


def test_reels_reject_the_same_things(make_client):
    client = make_client(FakeReelClaude(stop_reason="refusal"))
    assert client.post("/v1/reels", json=reels_body("text")).status_code == 502
    assert client.post("/v1/reels", json=reels_body("x" * 700_000)).status_code == 413
    assert client.post("/v1/reels", json=reels_body("x", count=50)).status_code == 422
