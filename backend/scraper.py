import html
import json
import logging
import os
import re
import time
from calendar import timegm
from datetime import datetime, timezone
from typing import Any

import feedparser
from bs4 import BeautifulSoup
from google import genai
from google.genai import types

logging.basicConfig(level=logging.INFO, format="%(asctime)s [%(levelname)s] %(message)s")
logger = logging.getLogger(__name__)


def clean_header_text(raw_text: str) -> str:
    if not raw_text:
        return ""
    try:
        raw_text = raw_text.encode("latin1").decode("utf-8")
    except Exception:
        pass
    unescaped = html.unescape(raw_text)
    soup = BeautifulSoup(unescaped, "html.parser")
    text = soup.get_text(" ")
    text = re.sub(r"[\r\n\t]+", " ", text)
    text = re.sub(r"[*#`~_]{2,}", "", text)
    text = re.sub(r"\s+", " ", text).strip()
    return text


def clean_html(raw_html: str, max_len: int = 600) -> str:
    if not raw_html:
        return ""
    try:
        raw_html = raw_html.encode("latin1").decode("utf-8")
    except Exception:
        pass
    soup = BeautifulSoup(html.unescape(raw_html), "html.parser")
    return " ".join(soup.get_text().split())[:max_len]


def is_valid_url(url: str) -> bool:
    return bool(re.match(r"^https?://[^\s/$.?#].[^\s]*$", url.strip()))


def parse_entry_timestamp(entry: Any) -> float:
    for attr in ("published_parsed", "updated_parsed", "created_parsed"):
        parsed_struct = entry.get(attr)
        if parsed_struct:
            try:
                return float(timegm(parsed_struct))
            except Exception:
                continue
    return 0.0


def fetch_raw_entries(feed_urls: list[str], limit_per_feed: int = 15) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    seen_urls: set[str] = set()

    for url in feed_urls:
        try:
            parsed = feedparser.parse(url)
            raw_feed_title = parsed.feed.get("title", url) if hasattr(parsed, "feed") else url
            feed_title = clean_header_text(raw_feed_title) or url

            for entry in parsed.entries[:limit_per_feed]:
                link = entry.get("link", "").strip()
                if not link or not is_valid_url(link) or link in seen_urls:
                    continue
                seen_urls.add(link)
                ts = parse_entry_timestamp(entry)
                iso_date = (
                    datetime.fromtimestamp(ts, tz=timezone.utc).strftime("%Y-%m-%d")
                    if ts > 0
                    else ""
                )
                items.append({
                    "title": clean_header_text(entry.get("title", "")),
                    "url": link,
                    "source": feed_title,
                    "published": iso_date,
                    "_ts": ts,
                    "snippet": clean_html(entry.get("summary", entry.get("description", ""))),
                })
        except Exception as exc:
            logger.warning("Failed parsing feed %s: %s", url, exc)

    items.sort(key=lambda x: x.get("_ts", 0.0), reverse=True)
    return items


def validate_curated_items(
    items: Any,
    candidate_lookup: dict[str, dict[str, Any]] | None = None,
    max_items: int = 20,
) -> list[dict[str, Any]]:
    if not isinstance(items, list):
        return []
    lookup = candidate_lookup or {}
    valid: list[dict[str, Any]] = []
    seen_urls: set[str] = set()

    for item in items:
        if not isinstance(item, dict):
            continue
        url = str(item.get("url", "")).strip()
        if not is_valid_url(url) or url in seen_urls:
            continue
        seen_urls.add(url)

        orig = lookup.get(url, {})
        title = clean_header_text(str(item.get("title", ""))) or orig.get("title", "")
        summary = clean_header_text(str(item.get("short_summary", "")))
        if not title or not summary:
            continue

        tags = item.get("tags", [])
        if not isinstance(tags, list):
            tags = []

        valid.append({
            "title": title,
            "url": url,
            "source": clean_header_text(str(item.get("source", orig.get("source", "Tech Blog")))),
            "published": orig.get("published", ""),
            "_ts": orig.get("_ts", 0.0),
            "short_summary": summary,
            "tags": [clean_header_text(str(t)) for t in tags[:3] if clean_header_text(str(t))],
        })
        if len(valid) >= max_items:
            break

    valid.sort(key=lambda x: x.get("_ts", 0.0), reverse=True)
    for entry in valid:
        entry.pop("_ts", None)
    return valid


def curate_with_gemini(
    client: Any, category: str, raw_items: list[dict[str, Any]], max_items: int = 20
) -> list[dict[str, Any]]:
    if not raw_items:
        return []

    candidate_lookup = {item["url"]: item for item in raw_items}
    prompt_candidates = [
        {k: v for k, v in item.items() if not k.startswith("_")}
        for item in raw_items[:45]
    ]

    prompt = (
        f"You are a principal AI engineer curating a daily developer feed for category: '{category}'.\n"
        "The candidates are already ordered from newest to oldest.\n"
        "Filter OUT generic hype, marketing fluff, and basic beginner listicles.\n"
        f"Select up to {max_items} highest-signal items with real architectural, coding, model, or infrastructure value.\n"
        "Preserve the exact candidate URLs and keep titles clean plain text without markdown symbols or HTML entities.\n\n"
        "Return ONLY a valid JSON array of objects with exact keys:\n"
        '- "title": crisp clean technical title (plain text, no markdown or junk characters)\n'
        '- "url": exact original URL from candidate\n'
        '- "source": publisher name\n'
        '- "short_summary": 2-sentence developer takeaway (plain text, no markdown symbols)\n'
        '- "tags": list of 2-3 technical tags (e.g. ["RAG", "Latency", "vLLM"])\n\n'
        f"Candidates:\n{json.dumps(prompt_candidates, ensure_ascii=False)}"
    )
    response = client.models.generate_content(
        model="gemini-3.5-flash-lite",
        contents=prompt,
        config=types.GenerateContentConfig(
            response_mime_type="application/json",
            temperature=0.2,
        ),
    )
    try:
        parsed = json.loads(response.text)
        return validate_curated_items(parsed, candidate_lookup=candidate_lookup, max_items=max_items)
    except Exception as exc:
        logger.error("Gemini JSON parse error for %s: %s", category, exc)
        return []


def discover_trending_companies(
    client: Any, base_companies: list[str], curated_by_tab: dict[str, list[dict[str, Any]]]
) -> list[str]:
    headlines = []
    for items in curated_by_tab.values():
        for it in items[:15]:
            headlines.append(it.get("title", ""))

    if not headlines:
        return base_companies

    prompt = (
        "From these recent AI engineering headlines, extract up to 8 notable tech/AI companies actively shipping or publishing AI work.\n"
        'Return ONLY a JSON array of clean company names (e.g. ["Mistral AI", "Perplexity", "Cohere"]).\n\n'
        f"Headlines:\n{json.dumps(headlines, ensure_ascii=False)}"
    )
    try:
        response = client.models.generate_content(
            model="gemini-3.5-flash-lite",
            contents=prompt,
            config=types.GenerateContentConfig(
                response_mime_type="application/json",
                temperature=0.1,
            ),
        )
        discovered = json.loads(response.text)
        if not isinstance(discovered, list):
            return base_companies
        merged = list(base_companies)
        seen_lower = {c.lower() for c in merged}
        for name in discovered:
            clean_name = clean_header_text(str(name))
            if clean_name and len(clean_name) <= 35 and clean_name.lower() not in seen_lower:
                merged.append(clean_name)
                seen_lower.add(clean_name.lower())
        return merged
    except Exception as exc:
        logger.warning("Company auto-discovery skipped: %s", exc)
        return base_companies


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

    output["companies"] = discover_trending_companies(
        client, config.get("companies", []), output["categories"]
    )

    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(output, f, indent=2, ensure_ascii=False)
    logger.info("Successfully generated %s", output_path)
    return output


if __name__ == "__main__":
    run_pipeline()
