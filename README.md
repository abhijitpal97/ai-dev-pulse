# AI Dev Pulse (v1.0.0 â€” Frozen Baseline)

A **$0/month**, developer-focused Android AI learning and software architecture intelligence app powered by **GitHub Actions + GitHub Pages + Google Gemini Free Tier (`gemini-3.5-flash-lite`) + Flutter**.

---

## Core Capabilities

1. **Zero-Cost Cloud Backend (`backend/` + GitHub Pages):**
   - Scheduled daily via GitHub Actions (`daily_digest.yml`) at **12:00 UTC (5:30 PM IST)** before your **6:00 PM IST** mobile alert.
   - Scrapes curated engineering RSS feeds, deduplicates URLs, strips HTML/markdown noise, sorts **newest-to-oldest**, and uses batched Gemini calls to select up to **20 high-signal developer items** per category.
   - Auto-discovers trending AI companies from daily headlines and publishes `docs/feed.json` via GitHub Pages.
2. **4-Tab Daily Developer Feed (`flutter_app/`):**
   - **Models & Releases**, **Dev Hacks & Best Practices**, **Engineering Blogs**, and **Market & Infra**.
   - Single-tap opens the article in an in-app browser and auto-dims read items; long-press prompts **Summarize as Read** or **Summarize as Voice**.
3. **Lock-Screen TTS & Commute Audio Queue:**
   - Uses Android's built-in offline Google TTS (`flutter_tts`) wrapped in `audio_service` for lock-screen media controls, Bluetooth headset support, **Play All** tab queues, and `1.0x / 1.25x / 1.5x` speed control.
4. **Company AI Engineering Explorer:**
   - Pre-loaded + daily auto-discovered tech companies + persistent custom company search (`Hive`).
   - Lists recent company-specific AI initiatives (newest-to-oldest with verified URLs); tap to read or long-press for deep architecture breakdown.
5. **Surprise Me (Non-Repeating AI Insights):**
   - Topic filters (`All`, `Hacks`, `Architecture`, `Case Studies`) with local duplicate prevention (`seen_surprises`).
6. **External AI Discussion Handoff (Zero App API Cost):**
   - One-tap **Discuss with External AI** button on every card and breakdown sheet hands off compact context (`Title + URL + Summary`) to installed Android AI apps (**Gemini, ChatGPT, Perplexity, Claude, Copilot**) or Web UIs (**ChatGPT Web, Gemini Web**).
7. **WhatsApp Self-Chat, Messenger-Only Sharing & Auto-Expiring Bookmarks:**
   - One-tap `wa.me` self-chat sharing, Android `ACTION_SEND` messenger-only share sheet, and local `Hive` bookmarks with configurable auto-cleanup (default: **7 days**).

---

## Repository Layout

```text
ai-dev-pulse/
â”œâ”€â”€ .github/workflows/
â”‚   â”œâ”€â”€ ci_tests.yml                 # Runs pytest + flutter analyze & flutter test
â”‚   â”œâ”€â”€ daily_digest.yml             # Daily 5:30 PM IST scraper & feed.json publisher
â”‚   â””â”€â”€ build_apk.yml                # Builds deterministic-signed release APK in cloud
â”œâ”€â”€ backend/
â”‚   â”œâ”€â”€ scraper.py                   # RSS fetcher, cleaner, sorter & Gemini curator
â”‚   â”œâ”€â”€ sources.json                 # Curated developer RSS feeds & base company list
â”‚   â”œâ”€â”€ requirements.txt             # Python dependencies
â”‚   â””â”€â”€ tests/test_scraper.py        # Pytest unit test suite
â”œâ”€â”€ docs/
â”‚   â””â”€â”€ feed.json                    # Live daily JSON feed served via GitHub Pages
â”œâ”€â”€ flutter_app/
â”‚   â”œâ”€â”€ android/app/src/main/        # Custom AndroidManifest.xml (AudioService, queries)
â”‚   â”œâ”€â”€ lib/
â”‚   â”‚   â”œâ”€â”€ main.dart                # Full-screen UI shell, tabs, sheets & settings
â”‚   â”‚   â”œâ”€â”€ models/article_model.dart
â”‚   â”‚   â””â”€â”€ services/
â”‚   â”‚       â”œâ”€â”€ gemini_service.dart
â”‚   â”‚       â”œâ”€â”€ audio_queue_service.dart
â”‚   â”‚       â”œâ”€â”€ bookmark_and_share_service.dart
â”‚   â”‚       â””â”€â”€ speech_cleaner.dart
â”‚   â”œâ”€â”€ test/app_unit_test.dart      # Flutter unit tests
â”‚   â””â”€â”€ pubspec.yaml
â”œâ”€â”€ resources/
â”‚   â””â”€â”€ ARCHITECTURE_AND_HANDOFF.md  # Complete code-level blueprint for context handoff
â”œâ”€â”€ CHANGELOG.md                     # Complete chronological build & fix history
â””â”€â”€ README.md
```

---

## Quick Setup & Operations

1. **GitHub Secret:** Add `GEMINI_API_KEY` (free key from Google AI Studio) under **Settings â†’ Secrets and variables â†’ Actions**.
2. **GitHub Pages:** Deploy from branch `main` folder `/docs` (`https://abhijitpal97.github.io/ai-dev-pulse/feed.json`).
3. **Install Android APK:** Download `ai-dev-pulse-release-apk` from **Actions â†’ Build Android APK â†’ Artifacts**, install `app-release.apk`, and enter your `GEMINI_API_KEY`, WhatsApp number (`91...`), and notification time (**6:00 PM IST**) in **Settings**.
4. **Documentation:** See [`resources/ARCHITECTURE_AND_HANDOFF.md`](resources/ARCHITECTURE_AND_HANDOFF.md) for the complete code-level system specification and [`CHANGELOG.md`](CHANGELOG.md) for all version milestones.
