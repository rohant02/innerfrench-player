# Architecture & Technical Reference

This document details the internal architecture, state flow, local storage layout, and transcript schema of **innerFrench Player**.

---

## 1. High-Level Architecture

The app uses lightweight Flutter-native state management (`ChangeNotifier` + `ValueNotifier` + `StreamBuilder`) initialized once in `lib/main.dart` and passed explicitly down the widget tree.

```text
main()
 ├── DownloadService (ChangeNotifier)   ──> <appDocs>/episodes/<id>.mp3
 ├── ProgressService (ChangeNotifier)   ──> SharedPreferences (pos, dur, done, theme, whisper)
 ├── TranscriptService (ChangeNotifier) ──> <appDocs>/transcripts/<id>.json + assets/transcripts/
 ├── FeedService                        ──> Dio GET feed.xml <-> <appDocs>/innerfrench_feed_cache.xml
 └── AudioService.init()
      └── PodcastAudioHandler           ──> just_audio AudioPlayer + Android MediaSession
           ├── checks DownloadService.getLocalFilePath() first (offline-first)
           ├── restores saved position from ProgressService
           └── persists progress every 3s while playing + on pause/seek/stop
```

---

## 2. RSS Feed Parsing (`lib/models/episode.dart`)

- **Source:** `https://podcast.innerfrench.com/feed.xml` (Podbean RSS 2.0, ~890 KB, 201 items).
- **Ordering:** Items in the feed are newest-first (`E200` → `E01`). `parseEpisodesXml()` reverses the list so `E01` is index `0`.
- **Stable Episode IDs:** Extracted from the `E(\d+)` title prefix (e.g., `e01`, `e02`, `e200`), with a deterministic hash fallback (`ep_<hash>`) for non-numbered bonus episodes.
- **Artwork Fallback:** Reads episode-level `<itunes:image href="..." />` and falls back to the channel `<itunes:image>` (`kDefaultChannelArtwork`).
- **Known Feed Quirks Handled:**
  - Some episode descriptions contain malformed duplicate hosts in transcript links (e.g., `https://innerfrench.com/https://innerfrench.com/200-...//?utm_source=...`). `_extractTranscriptUrl()` strips the duplicate prefix and normalizes `//?` to `/?`.
  - `<itunes:duration>` may be raw seconds (`3659`) or `MM:SS` / `HH:MM:SS`; `_parseDuration()` handles all three.

---

## 3. On-Device Storage Layout

Inside Android app private storage (`/data/user/0/com.example.innerfrench_player/app_flutter/` via `getApplicationDocumentsDirectory()`):

| Path | Owner | Purpose |
|---|---|---|
| `innerfrench_feed_cache.xml` | `FeedService` | Cached copy of `feed.xml` used for offline startup |
| `episodes/<episodeId>.mp3` | `DownloadService` | Completed offline podcast audio files (`.part` while downloading) |
| `transcripts/<episodeId>.json` | `TranscriptService` | Persisted synced transcript JSON per episode |

### `SharedPreferences` Keys (`lib/services/progress_service.dart`)

| Key Pattern | Type | Description |
|---|---|---|
| `pos_<episodeId>` | `int` | Last playback position in milliseconds (reset to `0` on completion) |
| `dur_<episodeId>` | `int` | Cached duration in milliseconds |
| `done_<episodeId>` | `bool` | Marked `true` automatically once `position >= 96%` of duration |
| `last_played_episode_id` | `String` | Drives the Home Hero **"Resume E##"** button |
| `app_theme_mode` | `String` | `'dark'` (Spotify Midnight) or `'light'` (innerFrench Paper Cream) |
| `whisper_api_url` | `String` | OpenAI/Groq-compatible `/audio/transcriptions` endpoint |
| `whisper_api_model` | `String` | Model ID (default `whisper-large-v3-turbo`) |
| `whisper_api_key` | `String` | Bearer token (optional for local `10.0.2.2` / `localhost` servers) |

---

## 4. Live Synced Transcript Engine (`lib/models/transcript.dart`)

### Canonical Storage & Interchange JSON Schema

Both `TranscriptService` and `tools/transcribe_episode.py` read/write this JSON format (and `EpisodeTranscript.fromWhisperJson()` also accepts raw OpenAI / Groq `verbose_json` responses with float `start`/`end` seconds):

```json
{
  "episodeId": "e01",
  "offsetMs": 0,
  "source": "whisper",
  "segments": [
    {
      "startMs": 10000,
      "endMs": 12400,
      "text": "Bonjour à tous et bienvenue",
      "words": [
        { "word": "Bonjour", "startMs": 10000, "endMs": 10600 },
        { "word": "à",       "startMs": 10600, "endMs": 10800 },
        { "word": "tous",    "startMs": 10800, "endMs": 11300 },
        { "word": "et",      "startMs": 11300, "endMs": 11500 },
        { "word": "bienvenue","startMs": 11500, "endMs": 12400 }
      ]
    }
  ]
}
```

### How Sync & Highlighting Work
- **Binary Search Lookup (`O(log N)`):** On every `positionStream` tick, `activeSegmentIndex(pos)` and `activeWordIndex(segIdx, pos)` subtract `offsetMs` from `pos.inMilliseconds` and binary-search `segments` and `words`.
- **Word Synthesis Fallback:** If an `.srt`, `.vtt`, or segment-only JSON lacks per-word timestamps, `TranscriptSegment.synthesizeWords()` distributes timestamps across tokens proportionally by character weight so karaoke word highlighting still works smoothly.
- **Plain-Text Auto-Sync:** `EpisodeTranscript.fromPlainText()` splits pasted French text on sentence boundaries (and long clauses `>130` chars), reserves a 12s intro / 10s outro anchor, and assigns proportional segment + word timings. Users can fine-tune drift live via the `-5s / -1s / +1s / +5s` timing bar in `FullTranscriptSheet`.
- **Auto-Scroll Behavior:** `FullTranscriptSheet` tracks `GlobalKey`s per segment and calls `Scrollable.ensureVisible(alignment: 0.35)` on segment change. Manual user scrolling pauses auto-scroll and shows a floating **"Sync to audio"** chip.

---

## 5. Companion GPU Transcription Script (`tools/transcribe_episode.py`)

Uses `faster-whisper` (automatically utilizing CUDA GPU when available) to download episodes directly from `feed.xml`, transcribe in French with `word_timestamps=True` and `vad_filter=True`, and emit the exact JSON schema above. Passing `--push` copies the JSON straight into the debug app via `adb shell run-as com.example.innerfrench_player`.

---

## 6. Suggested Future Enhancements

- **Release Keystore Signing:** Replace the debug signing config in `android/app/build.gradle.kts` with an upload keystore if publishing to Google Play.
- **Bundled Cover Fallback Asset:** Bundle the official innerFrench cover image under `assets/images/` so cover art renders instantly with zero network latency even on cold offline launch.
- **Playback Queue / Auto-Next:** Add an optional "Auto-play next episode" toggle inside `PodcastAudioHandler` when `ProcessingState.completed` fires.
- **Tap-a-Word French Dictionary / Vocabulary Bookmarks:** In `_SyncedSegmentText`, wrap individual words with `TapGestureRecognizer` to save unfamiliar French vocabulary or open a quick translation sheet.
- **Sleep Timer:** Add a countdown timer (`15m / 30m / End of episode`) in `NowPlayingSheet`.
