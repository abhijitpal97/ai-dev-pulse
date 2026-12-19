# AI Dev Pulse â€” Complete Code-Level Architecture & Context Handoff

> **Status:** Frozen Baseline (`v1.0.0`)  
> **Repository:** `https://github.com/abhijitpal97/ai-dev-pulse`  
> **Live Feed Endpoint:** `https://abhijitpal97.github.io/ai-dev-pulse/feed.json`  
> **Operating Cost:** `$0.00 / month`

This document captures the full system design, data contracts, file responsibilities, Android build mechanics, and extension points so any developer or AI assistant can immediately understand and resume work without prior conversation history.

---

## 1. System Architecture & Zero-Cost Design

The system splits heavy batch curation from lightweight mobile consumption so no background server or paid API is ever required:

1. **Batch Curation Layer (GitHub Actions + Python):**
   - Triggered daily at `0 12 * * *` UTC (`5:30 PM IST`) or manually via `workflow_dispatch`.
   - Fetches RSS feeds defined in `backend/sources.json`, parses timestamps, deduplicates URLs, strips HTML/markdown noise, and sorts strictly **newest-to-oldest**.
   - Sends up to 45 candidates per category in **1 batched API call per tab** (4 calls + 1 company discovery call = 5 calls/day total) to `gemini-3.5-flash-lite` using `response_mime_type="application/json"`.
   - Writes `docs/feed.json` and commits back to `main`, automatically updating GitHub Pages.
2. **Mobile Client Layer (Flutter Android APK):**
   - Stateless static JSON consumer for the 4 daily feed tabs (fast, offline-friendly via local caching).
   - Uses the user's own free-tier `GEMINI_API_KEY` (stored in `flutter_secure_storage`) **only on-demand** for:
     - Long-press **Deep Architecture Breakdowns** (paired with free Jina Reader `https://r.jina.ai/<url>` full-text extraction and cached locally in `Hive.box('deep_cache')`).
     - **Company AI Initiatives** (fetches real recent articles via Google News RSS first, then ranks/summarizes with Gemini).
     - **Surprise Me** non-repeating developer insights (`responseMimeType: 'application/json'`).
   - Uses Android's built-in offline TTS engine (`flutter_tts`) wrapped in `audio_service` for lock-screen playback at **$0 API cost**.
   - Hands off deep conversational Q&A to external installed AI apps or Web UIs via Android intents/URLs so **zero app API tokens** are spent on follow-up chat.

---

## 2. Data Contracts

### A. `docs/feed.json` Schema (Produced by `backend/scraper.py`)
```json
{
  "generated_at_utc": "2026-12-19T12:00:00+00:00",
  "categories": {
    "models_releases": [
      {
        "title": "Clean plain-text technical title",
        "url": "https://verified-source-url.com/article",
        "source": "Publisher Name",
        "published": "2026-12-19",
        "short_summary": "2-sentence plain-text developer takeaway.",
        "tags": ["Tag1", "Tag2", "Tag3"]
      }
    ],
    "dev_hacks": [],
    "engineering_blogs": [],
    "market_infra": []
  },
  "companies": ["OpenAI", "Anthropic", "..."]
}
```

### B. Local Hive Storage Boxes (On Android Device)
| Box Name | Purpose | Key / Value Format |
| :--- | :--- | :--- |
| `saved_articles` | Read-later bookmarks with auto-expiry | `url` -> `ArticleItem.toJson()` + `savedAt` (epoch ms) |
| `app_prefs` | User preferences & history | `waPhone`, `expiryDays` (default `7`), `notifyHour` (`18`), `notifyMinute` (`0`), `seen_surprises` (`List<String>`), `custom_companies` (`List<String>`) |
| `read_history` | Tracks opened/broken-down items for card dimming | `url` -> `true` |
| `deep_cache` | Caches Gemini deep breakdowns & company lists | `url` or `company_list_v3_<name>` -> `String` (JSON or markdown) |

---

## 3. Codebase Module Reference

### Backend (`backend/`)
- **`backend/sources.json`**: Configures RSS URLs for the 4 tabs (`models_releases`, `dev_hacks`, `engineering_blogs`, `market_infra`) and the seed `companies` list.
- **`backend/scraper.py`**:
  - `clean_header_text(raw_text)`: Unescapes HTML entities, strips HTML tags, removes markdown symbols (`**`, `##`, etc.), and normalizes whitespace.
  - `parse_entry_timestamp(entry)`: Converts `published_parsed` / `updated_parsed` / `created_parsed` into UTC epoch floats via `calendar.timegm`.
  - `fetch_raw_entries(feed_urls, limit_per_feed=15)`: Parses feeds, validates `http/https` URLs, deduplicates, and sorts newest-to-oldest.
  - `validate_curated_items(items, candidate_lookup=None, max_items=20)`: Enforces schema, preserves original timestamps, caps at 20 items and 3 tags, and sorts newest-to-oldest.
  - `discover_trending_companies(client, base_companies, curated_by_tab)`: Extracts up to 8 trending AI/tech companies from daily headlines and merges them into `companies`.
- **`backend/tests/test_scraper.py`**: `pytest` suite covering HTML stripping, header entity/markdown sanitization, URL validation, deduplication + reverse-chronological sorting, max-20 schema enforcement, and mocked Gemini curation.

### Flutter Android App (`flutter_app/`)
- **`flutter_app/lib/main.dart`**:
  - Bootstraps `Hive`, `FlutterLocalNotificationsPlugin`, bookmark auto-purge (`BookmarkService.purgeExpired`), `AudioService` (`TtsQueueHandler`), and `SystemUiMode.immersiveSticky` full-screen mode.
  - `HomeShell`: Bottom `NavigationBar` (`Daily Feed`, `Companies`, `Saved`, `Settings`) + `Surprise Me` FAB.
  - `FeedTabsScreen` & `ArticleCard`: 4-tab `TabBarView`, top-bar playback speed (`1.0x`, `1.25x`, `1.5x`) and **Play All** queue button, single-tap in-app browser with read dimming, long-press **Summarize as Read / Voice** dialog, WhatsApp self-chat, messenger-only share sheet, **Discuss with External AI** sheet, and toggleable bookmark button.
  - `CompaniesScreen` & `CompanyInitiativesScreen`: Merges persistent `custom_companies` from Hive with `feed.json` companies; tapping a company loads 6â€“8 newest-first AI initiatives (`company_list_v3_`), each supporting single-tap URL open, long-press Read/Voice summary, external AI discussion, and bookmarking.
  - `SurpriseMeSheet`: Topic filter chips (`All`, `Hacks`, `Architecture`, `Case Studies`), deduplicated via `seen_surprises`, supporting URL open, long-press Read/Voice choice, external AI chat, and bookmarking.
  - `SettingsScreen`: Encrypted `GEMINI_API_KEY` (`FlutterSecureStorage`), WhatsApp number, daily notification time picker (default `18:00` / 6:00 PM), and bookmark retention (`3`, `7`, `14`, `30` days, or `Never`).
- **`flutter_app/lib/services/gemini_service.dart`**:
  - Targets `gemini-3.5-flash-lite` via REST (`generateContent`).
  - `getDeepBreakdown`: Pulls clean article markdown from `https://r.jina.ai/<url>` (with snippet fallback) before generating a 4-section architecture breakdown.
  - `getCompanyAiInitiatives`: Queries Google News RSS (`news.google.com/rss/search`) for verified company AI URLs, parses RFC-822 dates, sorts newest-to-oldest, and ranks top 8 via Gemini JSON mode (with safe Google Search URL fallback so 404s never occur).
  - `getSurpriseInsight`: Uses `responseMimeType: 'application/json'` to prevent unterminated string errors.
- **`flutter_app/lib/services/audio_queue_service.dart`**: `TtsQueueHandler` extending `BaseAudioHandler` for lock-screen media controls, queue navigation, and speech rate mapping.
- **`flutter_app/lib/services/bookmark_and_share_service.dart`**: `BookmarkService` (toggle save + expiry purge), `MessengerShareService` (`wa.me` self-chat + targeted Android `ACTION_SEND`), and `ExternalAiChatService` (installed AI apps via `ACTION_SEND` + ChatGPT Web `?q=` + Gemini Web clipboard handoff).
- **`flutter_app/lib/services/speech_cleaner.dart`**: Strips URLs and markdown tokens before TTS synthesis.

---

## 4. CI/CD & Android APK Signing Mechanics

- **`.github/workflows/ci_tests.yml`**: Runs `python -m pytest backend/tests -v` and `flutter analyze` + `flutter test` on every push/PR to `main`.
- **`.github/workflows/build_apk.yml`**:
  - Replaces `mavenCentral()` in Gradle files with Google's Maven Central mirror (`maven-central.storage-download.googleapis.com/maven2/`) to avoid GitHub Actions HTTP `429` rate limits and `PREFER_SETTINGS` conflicts.
  - Bumps Kotlin Gradle plugin to `2.1.0` and `compileSdk` to `35` for compatibility with `flutter_tts-4.2.5`.
  - Generates a deterministic 512x512 PNG launcher icon using Python stdlib (`zlib` + `struct`) and applies it via `flutter_launcher_icons`.
  - Generates a deterministic `release-key.jks` keystore (`alias: aidevpulse`) and builds with `--build-number=${{ github.run_number }}` so sideloaded APK updates over WhatsApp install smoothly in-place without uninstalling.

---

## 5. Extension Guide (For Future Iterations)

- **Add/Edit RSS Feeds:** Update `backend/sources.json` under `tabs`.
- **Invalidate Cached Company Lists:** Increment the prefix `company_list_v3_` in `flutter_app/lib/main.dart` if the initiative JSON schema changes.
- **Add New External AI Apps:** Add package names to `ExternalAiChatService.installedAiApps` in `bookmark_and_share_service.dart` AND inside `<queries>` in `flutter_app/android/app/src/main/AndroidManifest.xml`.
