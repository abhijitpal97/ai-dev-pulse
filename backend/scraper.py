import json
import logging
import os
import re
import time
from datetime import datetime, timezone
from typing import Any

import feedparser
from bs4 import BeautifulSoup
from google import genai
from google.genai import types

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger(__name__)


def clean_html(raw_html: str, max_len: int = 600) -> str:
    if not raw_html:
        return ""
    soup = BeautifulSoup(raw_html, "html.parser")
    return " ".join(soup.get_text().split())[:max_len]


def is_valid_url(url: str) -> bool:
    return bool(re.match(r"^https?://[^\s/$.?#].[^\s]*$", url.strip()))


def fetch_raw_entries(feed_urls: list[str], limit_per_feed: int = 12) -> list[dict[str, str]]:
    items: list[dict[str, str]] = []
    seen_urls: set[str] = set()
    for url in feed_urls:
        try:
            parsed = feedparser.parse(url)
            feed_title = parsed.feed.get("title", url) if hasattr(parsed, "feed") else url
            for entry in parsed.entries[:limit_per_feed]:
                link = entry.get("link", "").strip()
                if not link or not is_valid_url(link) or link in seen_urls:
                    continue
                seen_urls.add(link)
                items.append({
                    "title": entry.get("title", "").strip(),
                    "url": link,
                    "source": feed_title,
                    "published": entry.get("published", ""),
                    "snippet": clean_html(entry.get("summary", entry.get("description", ""))),
                })
        except Exception as exc:
            logger.warning("Failed parsing feed %s: %s", url, exc)
    return items


def validate_curated_items(items: Any, max_items: int) -> list[dict[str, Any]]:
    if not isinstance(items, list):
        return []
    valid: list[dict[str, Any]] = []
    for item in items:
        if not isinstance(item, dict):
            continue
        title = str(item.get("title", "")).strip()
        url = str(item.get("url", "")).strip()
        summary = str(item.get("short_summary", "")).strip()
        if not title or not is_valid_url(url) or not summary:
            continue
        tags = item.get("tags", [])
        if not isinstance(tags, list):
            tags = []
        valid.append({
            "title": title,
            "url": url,
            "source": str(item.get("source", "Tech Blog")).strip(),
            "short_summary": summary,
            "tags": [str(t).strip() for t in tags[:3]],
        })
        if len(valid) >= max_items:
            break
    return valid


def curate_with_gemini(
    client: Any, category: str, raw_items: list[dict[str, str]], max_items: int = 20
) -> list[dict[str, Any]]:
    if not raw_items:
        return []
    prompt = f"""
You are a principal AI engineer curating a daily developer feed for category: '{category}'.
Filter OUT generic hype, marketing fluff, and basic beginner listicles.
Select up to {max_items} highest-signal items with real architectural, coding, model, or infrastructure value.

Return ONLY a valid JSON array of objects with exact keys:
- "title": crisp technical title
- "url": exact original URL from candidate
- "source": publisher name
- "short_summary": 2-sentence developer takeaway (plain text, no markdown symbols)
- "tags": list of 2-3 technical tags (e.g. ["RAG", "Latency", "vLLM"])

Candidates:
{json.dumps(raw_items[:45], ensure_ascii=False)}
"""
    response = client.models.generate_content(
        model="gemini-2.5-flash",
        contents=prompt,
        config=types.GenerateContentConfig(
            response_mime_type="application/json",
            temperature=0.2,
        ),
    )
    try:
        return validate_curated_items(json.loads(response.text), max_items=max_items)
    except Exception as exc:
        logger.error("Gemini JSON parse error for %s: %s", category, exc)
        return []


def run_pipeline(sources_path: str = "backend/sources.json", output_path: str = "docs/feed.json") -> dict[str, Any]:
    api_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not api_key:
        raise RuntimeError("GEMINI_API_KEY environment variable is required.")

    client = genai.Client(api_key=api_key)
    with open(sources_path, "r", encoding="utf-8") as f:
        config = json.load(f)

    output: dict[str, Any] = {
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "categories": {},
        "companies": config.get("companies", []),
    }

    for tab_key, urls in config.get("tabs", {}).items():
        logger.info("Fetching category: %s", tab_key)
        raw = fetch_raw_entries(urls)
        output["categories"][tab_key] = curate_with_gemini(client, tab_key, raw, max_items=20)
        time.sleep(4)

    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(output, f, indent=2, ensure_ascii=False)
    logger.info("Saved %s", output_path)
    return output


if __name__ == "__main__":
    run_pipeline()
