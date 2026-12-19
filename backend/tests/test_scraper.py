import json
from types import SimpleNamespace
from unittest.mock import MagicMock, patch
from backend.scraper import clean_html, curate_with_gemini, fetch_raw_entries, is_valid_url, validate_curated_items


def test_clean_html_strips_tags():
    assert clean_html("<p>Hello <b>AI</b>   World</p>") == "Hello AI World"


def test_is_valid_url():
    assert is_valid_url("https://netflixtechblog.com") is True
    assert is_valid_url("javascript:alert(1)") is False


@patch("backend.scraper.feedparser.parse")
def test_fetch_raw_entries_deduplicates(mock_parse):
    mock_parse.return_value = SimpleNamespace(
        feed={"title": "Eng Blog"},
        entries=[
            {"title": "Post 1", "link": "https://example.com/1", "summary": "<p>Desc</p>"},
            {"title": "Dup", "link": "https://example.com/1", "summary": "Dup"},
        ],
    )
    items = fetch_raw_entries(["https://example.com/feed"])
    assert len(items) == 1


def test_validate_curated_items_enforces_max_20():
    raw = [
        {"title": f"T{i}", "url": f"https://a.com/{i}", "source": "B", "short_summary": "S", "tags": ["A", "B", "C", "D"]}
        for i in range(25)
    ]
    out = validate_curated_items(raw, max_items=20)
    assert len(out) == 20
    assert len(out[0]["tags"]) == 3


def test_curate_with_gemini():
    mock_client = MagicMock()
    mock_client.models.generate_content.return_value = SimpleNamespace(
        text=json.dumps([{"title": "vLLM", "url": "https://vllm.ai", "source": "Blog", "short_summary": "Fast.", "tags": ["LLM"]}])
    )
    res = curate_with_gemini(mock_client, "models_releases", [{"title": "vLLM", "url": "https://vllm.ai"}])
    assert len(res) == 1
