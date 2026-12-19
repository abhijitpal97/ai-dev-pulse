import json
from types import SimpleNamespace
from unittest.mock import MagicMock, patch
from backend.scraper import (
    clean_header_text,
    clean_html,
    curate_with_gemini,
    fetch_raw_entries,
    is_valid_url,
    validate_curated_items,
)


def test_clean_html_strips_tags():
    assert clean_html("<p>Hello <b>AI</b>   World</p>") == "Hello AI World"


def test_clean_header_text_strips_entities_and_markdown():
    assert clean_header_text("## **Uber&#39;s** AI &amp; ML <i>Platform</i>") == "Uber's AI & ML Platform"


def test_is_valid_url():
    assert is_valid_url("https://netflixtechblog.com/post") is True
    assert is_valid_url("javascript:alert(1)") is False


@patch("backend.scraper.feedparser.parse")
def test_fetch_raw_entries_deduplicates_and_sorts_newest_first(mock_parse):
    mock_parse.return_value = SimpleNamespace(
        feed={"title": "Eng Blog"},
        entries=[
            {
                "title": "Older Post",
                "link": "https://example.com/old",
                "summary": "<p>Old</p>",
                "published_parsed": (2026, 12, 10, 10, 0, 0, 3, 344, 0),
            },
            {
                "title": "Newer Post",
                "link": "https://example.com/new",
                "summary": "<p>New</p>",
                "published_parsed": (2026, 12, 19, 10, 0, 0, 5, 353, 0),
            },
            {
                "title": "Dup",
                "link": "https://example.com/new",
                "summary": "Dup",
            },
        ],
    )
    items = fetch_raw_entries(["https://example.com/rss"])
    assert len(items) == 2
    assert items[0]["title"] == "Newer Post"
    assert items[1]["title"] == "Older Post"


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
