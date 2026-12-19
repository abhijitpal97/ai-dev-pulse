# Changelog

All notable changes, architecture decisions, and fixes for **AI Dev Pulse** (`abhijitpal97/ai-dev-pulse`) are documented in this file.

---

## [1.0.0] â€” 2026-12-19 (Frozen Baseline)

### Added
- **Zero-Cost Backend Pipeline (`backend/scraper.py`, `backend/sources.json`):**
  - Daily automated GitHub Actions workflow (`daily_digest.yml`) running at 12:00 UTC (5:30 PM IST) and publishing static `docs/feed.json` via GitHub Pages.
  - Batched Gemini curation (`gemini-3.5-flash-lite`) filtering up to 20 high-signal developer items per tab across 4 categories (`models_releases`, `dev_hacks`, `engineering_blogs`, `market_infra`).
  - Automatic daily discovery of trending AI companies merged into `docs/feed.json`.
- **Flutter Android Application (`flutter_app/`):**
  - 4-tab Daily Feed with in-app browser viewing, read-item auto-dimming, and pull-to-refresh.
  - Lock-screen audio readout (`flutter_tts` + `audio_service`) with **Play All** tab queues and `1.0x / 1.25x / 1.5x` speed controls.
  - Long-press **AI Summary Mode** dialog allowing users to choose **Summarize as Read** or **Summarize as Voice**, powered by Jina Reader (`r.jina.ai`) + Gemini deep architecture breakdowns.
  - **Companies** tab listing 6â€“8 newest-first AI initiatives per company (backed by verified Google News RSS URLs) plus persistent custom company search stored in `Hive`.
  - **Surprise Me** modal with topic filters (`All`, `Hacks`, `Architecture`, `Case Studies`), local deduplication (`seen_surprises`), URL opening, and Read/Voice summary options.
  - **Discuss with External AI** handoff across all cards and breakdown sheets supporting installed Android AI apps (**Gemini, ChatGPT, Perplexity, Claude, Copilot**) and Web UIs (**ChatGPT Web, Gemini Web**) with zero app API key usage.
  - **WhatsApp Self-Chat** (`wa.me`), **Messenger-Only Share Sheet**, and **Saved Bookmarks** with toggleable save/remove and configurable auto-expiry (default: 7 days).
  - Full-screen immersive layout (`SystemUiMode.immersiveSticky`) with `SafeArea` padding and custom neural-pulse launcher icon.
- **CI/CD & Test Suites:**
  - `pytest` unit test suite (`backend/tests/test_scraper.py`) and Flutter unit tests (`flutter_app/test/app_unit_test.dart`).
  - Cloud Android APK release workflow (`build_apk.yml`) with deterministic keystore signing (`release-key.jks`) and auto-incrementing build numbers for seamless in-place sideload updates.

### Fixed
- **CI Encoding & Module Resolution:** Eliminated UTF-8 BOM from generated JSON/source files and switched CI test runner to `python -m pytest`.
- **Gemini Model Migration:** Updated deprecated `gemini-2.5-flash` calls to `gemini-3.5-flash-lite` across backend and Flutter client.
- **Gradle & Kotlin CI Build:** Resolved Maven Central HTTP `429` rate limits and `RepositoriesMode.PREFER_SETTINGS` conflicts by routing `settings.gradle` and `build.gradle` through Google's Maven Central mirror; upgraded Kotlin Gradle plugin to `2.1.0` and `compileSdk` to `35` for `flutter_tts-4.2.5`.
- **Material Icons & Launcher Icon:** Enabled `uses-material-design: true` in `pubspec.yaml` to fix missing square-`X` icons and replaced Pillow dependency with pure Python stdlib (`zlib` + `struct`) PNG generation.
- **JSON Reliability & Link Accuracy:** Enabled Gemini native `responseMimeType: 'application/json'` to fix unterminated string errors in *Surprise Me*, stripped HTML entities/markdown symbols from all headers, enforced verified URLs (eliminating 404s in Company initiatives), and sorted all feeds and company lists strictly newest-to-oldest.
