# innerFrench Player (Android / Flutter)

A Spotify-inspired Android podcast player built specifically for the **innerFrench** archive (201 episodes, `E01`–`E200`), styled with the official innerFrench website & artwork palette.

## Features

- **Spotify-Style Player UX & innerFrench Palette:** Collapsing cobalt-gradient hero header, floating bottom mini-player, full-screen Now Playing sheet, and 1-tap switching between **Spotify Midnight (Dark)** and **innerFrench Paper Cream (Light)**.
- **Full Chronological Archive:** Streams directly from `https://podcast.innerfrench.com/feed.xml` (ordered `E01` first by default, with search, filters, and sort toggle) and caches the RSS feed for offline browsing.
- **Offline Downloads:** Download `.mp3` episodes locally with live progress rings, cancellation, storage management, and automatic offline-first playback.
- **Background & Lock-Screen Audio:** Powered by `just_audio` + `audio_service` with lock-screen artwork, `-10s` / `-5s` / `+10s` seeking, playback speed (`0.75x`–`1.5x`), and saved listening progress.
- **Live Word-Synced Transcripts:** Spotify-Lyrics-style inline preview card and expandable full-screen karaoke transcript view (auto-scroll, tap-any-line to seek, font sizing, and live `±1s / ±5s` timing offset controls). Supports:
  - **Paste & Auto-Sync** (with 1-tap link to the episode's `innerfrench.com` page)
  - **File Import** (`.json`, `.srt`, `.vtt`, `.txt`)
  - **In-App Whisper Auto-Transcribe** (Groq, OpenAI, or local `faster-whisper` server)
  - **Local GPU Batch Generator** via [`tools/transcribe_episode.py`](./tools/transcribe_episode.py)

## Quick Start

```powershell
# Analyze & run unit tests
flutter analyze
flutter test

# Run on a connected Android device or emulator
flutter run

# Export standalone release APK (build/app/outputs/flutter-apk/app-release.apk)
flutter build apk --release

# Optional: smaller per-ABI release APKs (~20 MB for arm64 phones)
flutter build apk --release --split-per-abi
```

## Generating Word-Level Synced Transcripts Locally (GPU)

If you have Python + an NVIDIA GPU (or CPU), you can generate exact word-level synced transcripts and push them straight to your connected emulator or phone:

```powershell
pip install faster-whisper
python tools/transcribe_episode.py 1 --push
```

## Documentation for Developers & AI Agents

- [`AGENTS.md`](./AGENTS.md) — Onboarding guide, tech stack, key invariants, and verification commands.
- [`docs/ARCHITECTURE.md`](./docs/ARCHITECTURE.md) — Service wiring, storage layout, RSS quirks, and transcript JSON schema.
