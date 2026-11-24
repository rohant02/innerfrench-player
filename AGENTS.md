# AGENTS.md — innerFrench Android Podcast Player

This document provides complete onboarding context, architecture conventions, technical constraints, and verification steps for AI coding agents working on **innerFrench Player** (`innerfrench_player`).

## 1. Project Overview

**innerFrench Player** is a dedicated Android podcast player for the [innerFrench](https://innerfrench.com) French-learning podcast archive (201 episodes, `E01`–`E200`).

### Core Product Goals & UX Direction
- **Spotify-style tactile experience** paired with the **authentic innerFrench website & cover-art color palette** (French Cobalt Blue, Warm Paper Cream, Periwinkle, Dusty Rose, and Mint Teal).
- **Dual themes** persisted via `SharedPreferences`:
  - **Spotify Midnight (Dark, default):** Deep midnight-ink canvas (`#0D1018`) + Cobalt hero gradients + Mint active indicators.
  - **innerFrench Paper Cream (Light):** Warm paper cream (`#F6F5F0`) + Cobalt Blue (`#093493`) branding.
- **Chronological Archive:** Fetches `https://podcast.innerfrench.com/feed.xml`, caches XML locally for offline boot, and reverses items so **Episode 01** appears first (with a sort toggle for newest-first).
- **Background & Lock-Screen Playback:** Full Android foreground media service (`AudioServiceActivity` + `AudioService` + `MediaButtonReceiver`) with lock-screen artwork and controls.
- **Offline Downloads:** Per-episode `.mp3` downloads via `dio.download()` with live progress ring, cancellation, deletion, storage stats, and automatic offline-first playback.
- **Live Word-Synced Transcripts:** Spotify-Lyrics-style inline card + full-screen auto-scrolling karaoke view with word-by-word highlight, tap-to-seek, font sizing, and live `±1s / ±5s` sync offset fine-tuning.

---

## 2. Tech Stack & Dependencies

- **Framework:** Flutter `3.50.1` (stable channel) / Dart `3.14.0`
- **Target Platform:** Android (`minSdk = maxOf(flutter.minSdkVersion, 21)`, compiled with Android SDK 36, Java 17 / JDK 21 host)
- **Packages (`pubspec.yaml`):**
  - `material_ui: ^1.1.0` — Material 3 UI components (replaces deprecated `package:flutter/material.dart` in Flutter 3.47+)
  - `just_audio: ^0.10.6` — Audio playback engine (HTTP streaming + local file playback)
  - `audio_service: ^0.18.19` — Android foreground media playback service & lock-screen/notification controls
  - `dio: ^5.11.1` — RSS feed fetching, chunked `.mp3` downloading with progress/cancellation, and optional Whisper multipart uploads
  - `xml: ^7.1.0` — RSS 2.0 / iTunes XML feed parsing
  - `path_provider: ^2.1.6` — App documents directory for offline `.mp3` files, cached feed XML, and local `.json` transcripts
  - `shared_preferences: ^2.5.6` — Persisting playback positions, completed flags, last played episode, theme mode, and optional Whisper API config
  - `file_picker: ^13.4.1` — Importing `.json`, `.srt`, `.vtt`, and `.txt` transcript files from Android storage
  - `url_launcher: ^6.3.3` — Opening official `innerfrench.com` episode transcript links in the external browser

---

## 3. Repository Structure

```text
innerfrench_player/
├── AGENTS.md                         # This file (AI agent onboarding & rules)
├── README.md                         # Human-facing project overview & usage
├── docs/
│   └── ARCHITECTURE.md               # Data flow, storage paths, transcript JSON schema
├── pubspec.yaml                      # Flutter/Dart dependencies
├── analysis_options.yaml             # flutter_lints ^6.0.0 rules
├── android/app/
│   ├── build.gradle.kts              # minSdk >= 21, namespace com.example.innerfrench_player
│   └── src/main/AndroidManifest.xml  # AudioServiceActivity, AudioService, MediaButtonReceiver, permissions, https query
├── lib/
│   ├── main.dart                     # App bootstrap, service init, AudioService.init, ThemeMode wiring
│   ├── theme/
│   │   └── innerfrench_theme.dart    # InnerFrenchColors + InnerFrenchTheme.dark / .light
│   ├── models/
│   │   ├── episode.dart              # Episode model + parseEpisodesXml()
│   │   └── transcript.dart           # TranscriptWord, TranscriptSegment, EpisodeTranscript (Whisper/SRT/VTT/PlainText)
│   ├── services/
│   │   ├── audio_handler.dart        # PodcastAudioHandler (BaseAudioHandler + SeekHandler)
│   │   ├── download_service.dart     # Offline .mp3 downloader & local storage manager
│   │   ├── feed_service.dart         # Network RSS loader + local XML cache fallback
│   │   ├── progress_service.dart     # SharedPreferences persistence (progress, theme, Whisper config)
│   │   └── transcript_service.dart   # Local transcript persistence, file import, paste auto-sync, Whisper API client
│   └── ui/
│       ├── home_page.dart            # Collapsing hero header, search/filters, episode cards, floating mini-player
│       ├── now_playing_sheet.dart    # Full-screen Spotify-style player, scrubber, speed, show notes
│       ├── transcript_views.dart     # InlineTranscriptCard, FullTranscriptSheet, PasteTranscriptSheet
│       └── settings_sheet.dart       # Theme switch, offline storage manager, Whisper API settings
├── test/
│   └── widget_test.dart              # Unit tests for RSS parsing & transcript parsers/sync
├── .github/
│   └── ISSUE_TEMPLATE/               # Enforced GitHub Issue Forms (bug, feature, chore; blank disabled)
└── tools/
    ├── create_issue.py               # Validated gh CLI helper enforcing standard issue template
    └── transcribe_episode.py         # Companion faster-whisper (CUDA/CPU) word-timestamp generator + adb push
```

---

## 4. Critical Gotchas & Invariants (Read Before Editing)

1. **Use `package:material_ui/material_ui.dart` (NOT `package:flutter/material.dart`)**
   - Flutter `3.50.1` deprecated `package:flutter/material.dart` (lint `deprecated_member_use`). All UI/theme files must import `package:material_ui/material_ui.dart`.
   - Avoid redundant `package:flutter/foundation.dart` imports in files that already import `material_ui.dart`.

2. **`file_picker` v13+ Breaking API**
   - `FilePicker.platform` does **not** exist in `file_picker ^13.4.1`.
   - Always use the static method `FilePicker.pickFiles(...)` which returns `Future<List<PlatformFile>>`, and read contents via `await picked.readAsBytes()`.

3. **Never `await _player.play()` Before UI Navigation**
   - In `just_audio`, `AudioPlayer.play()` returns a `Future` that does **not** resolve until playback stops or completes.
   - Always start playback with `unawaited(_player.play())` (see `lib/services/audio_handler.dart`) so tapping an episode card opens `NowPlayingSheet` immediately.

4. **Android Background Playback Manifest Invariants**
   - `AndroidManifest.xml` must keep:
     - `android:name=".MainActivity"` where `MainActivity` extends `com.ryanheise.audioservice.AudioServiceActivity` (and requests `POST_NOTIFICATIONS` at runtime on Android 13+)
     - `android:configChanges` using **`fontScale`** (never `fontLayoutScale`, which fails `aapt2`)
     - `<service android:name="com.ryanheise.audioservice.AudioService" android:foregroundServiceType="mediaPlayback" ... />`
     - `<receiver android:name="com.ryanheise.audioservice.MediaButtonReceiver" ... />`
     - Permissions: `INTERNET`, `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, `POST_NOTIFICATIONS`
     - `<queries>` entry for `android.intent.action.VIEW` with `https` scheme so `url_launcher` works on Android 11+.
   - In `PodcastAudioHandler`, keep `@override Future<void> rewind() => rewind5s();`, `fastForward()`, and `stop()` implemented so lock-screen/notification controls actually trigger actions, and broadcast `playbackState` on `playingStream` + `processingStateStream` + `playbackEventStream` (never `playbackEventStream` alone).

5. **innerFrench Transcript Access Constraints**
   - `https://podcast.innerfrench.com/feed.xml` does **not** include `<podcast:transcript>` tags or `.srt`/`.vtt` enclosures.
   - `https://innerfrench.com` uses Cloudflare protection and requires a free user account to read transcripts. **Never** implement scraping or Cloudflare bypasses.
   - Supported transcript paths are strictly user-supplied/opt-in:
     1. Paste plain text (with 1-tap external browser link to the episode's `innerfrench.com` page) → proportional Auto-Sync + live `offsetMs` nudge.
     2. Import `.json` (Whisper), `.srt`, `.vtt`, or `.txt` via `FilePicker`.
     3. Optional Whisper API (`Groq`, `OpenAI`, or local `faster-whisper` server configured in Settings).
     4. Local GPU batch generation via `tools/transcribe_episode.py <ep_num> --push`.

6. **innerFrench Brand Palette (`lib/theme/innerfrench_theme.dart`)**
   - Sampled directly from the official innerFrench artwork:
     - Cobalt Blue: `#093493` (`InnerFrenchColors.cobalt`) / Deep Cobalt: `#072163`
     - Warm Paper Cream: `#F6F5F0` (`InnerFrenchColors.cream`)
     - Periwinkle: `#8498CA` (`InnerFrenchColors.periwinkle`)
     - Dusty Rose: `#CE808D` (`InnerFrenchColors.rose`)
     - Mint Teal: `#6DCBA9` (`InnerFrenchColors.mint`)
     - Warm Amber: `#E0A458` (`InnerFrenchColors.amber`)
     - Midnight Dark Canvas: `#0D1018` (`InnerFrenchColors.midnight`)

7. **Windows Emulator / Lockfile Notes**
   - If a Flutter command hangs on `Waiting for another flutter command to release the startup lock...`, check for an abandoned `flutter run` process (`dart.exe` / `dartvm.exe`) or stale `C:\Users\omgit\dev\flutter\bin\cache\lockfile`.
   - Launching `emulator.exe` from a non-interactive background agent shell may boot headless (`MainWindowHandle == 0`). For interactive user testing, launch `Medium_Phone_API_37.0` from **Android Studio → Device Manager** or mirror via **Android Device Hub**.

---

## 5. Build, Test, & Release Workflow

Run all commands from `innerfrench_player/`:

```powershell
# 1. Static analysis (must report 0 issues)
flutter analyze

# 2. Unit tests (must pass 100%)
flutter test

# 3. Debug APK (fast incremental build for emulator/testing)
flutter build apk --debug

# 4. Install & launch on connected device/emulator
adb install -r build\app\outputs\flutter-apk\app-debug.apk
adb shell am start -n com.example.innerfrench_player/.MainActivity

# 5. Standalone Release APK (universal ~53 MB, or --split-per-abi for ~20 MB arm64)
flutter build apk --release
```

### Verification Bar Before Finishing Any Change
- [ ] `flutter analyze` exits `0` with **No issues found**.
- [ ] `flutter test` passes all tests (add/update unit tests in `test/widget_test.dart` for model/parser changes).
- [ ] `flutter build apk --debug` succeeds whenever native Android files (`AndroidManifest.xml`, `build.gradle.kts`, or plugins in `pubspec.yaml`) are modified.
- [ ] When testing on emulator/device, verify `adb logcat -d -s flutter:E AndroidRuntime:E` is clean.

---

## 6. GitHub Issues & Tracking Standards

All issues on [`rohant02/innerfrench-player`](https://github.com/rohant02/innerfrench-player) **must** follow the repository's standardized template. Never file freeform or unstructured issues.

### How Enforcement Works
1. **GitHub Web UI:** `.github/ISSUE_TEMPLATE/` (`bug_report.yml`, `feature_request.yml`, `chore.yml`) with `blank_issues_enabled: false` in `config.yml`.
2. **CLI / AI Agents:** Always create issues via `python tools/create_issue.py` (which validates required fields, formats checklists, prefixes titles `[Bug]:` / `[Feature]:` / `[Chore]:`, and applies standard labels).

### Required Sections (Every Issue)
- `### Priority` (`High`, `Medium`, or `Low`)
- `### Area` (`Audio & Playback`, `Transcripts & Sync`, `UI & Theme`, `Offline & Downloads`, or `Build & Infra`)
- `### What is the issue?`
- `### Steps to reproduce` *(required for bugs)*
- `### Root cause` *(technical cause, hypothesis, or user problem/motivation)*
- `### Expected outcome`
- `### Acceptance criteria` *(verifiable `- [ ]` checklist)*
- `### Affected files / scope`
- `### Verification plan` *(exact commands/checks as `- [ ]` items)*

### Standard Labels
- **Type:** `bug`, `enhancement`, `chore`
- **Priority:** `priority: high`, `priority: medium`, `priority: low`
- **Area:** `area: audio`, `area: transcripts`, `area: ui`, `area: offline`, `area: infra`
- **Process:** `needs-format` (for flagging issues missing standard sections)

### Example CLI Usage
```powershell
python tools/create_issue.py `
  --type feature `
  --title "Add sleep timer to Now Playing sheet" `
  --priority medium `
  --area audio `
  --summary "Allow listeners to auto-pause after 15m/30m/45m or end of episode." `
  --root-cause "Listeners playing episodes at night have no auto-pause timer and lose their place." `
  --expected-outcome "NowPlayingSheet includes a sleep timer selector with live countdown." `
  --ac "Timer presets pause audio cleanly" `
  --ac "Works in Dark and Cream themes" `
  --scope "lib/services/audio_handler.dart" `
  --scope "lib/ui/now_playing_sheet.dart" `
  --verify "flutter analyze reports 0 issues" `
  --verify "flutter test passes 100%"
```
