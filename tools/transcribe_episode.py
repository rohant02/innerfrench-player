#!/usr/bin/env python3
"""
Generate word-level synced transcripts for innerFrench episodes using faster-whisper.

Usage:
  pip install faster-whisper
  python tools/transcribe_episode.py 1              # Transcribe Episode 01 -> transcripts/e01.json
  python tools/transcribe_episode.py 1 --push       # Also push straight to Android emulator/phone via adb
  python tools/transcribe_episode.py 1 5 --model medium
"""

import argparse
import json
import os
import re
import subprocess
import tempfile
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

FEED_URL = "https://podcast.innerfrench.com/feed.xml"
APP_PACKAGE = "com.example.innerfrench_player"


def fetch_episodes():
    print(f"Fetching RSS feed from {FEED_URL}...")
    with urllib.request.urlopen(FEED_URL, timeout=30) as resp:
        xml_bytes = resp.read()
    root = ET.fromstring(xml_bytes)
    items = list(root.findall(".//item"))
    items.reverse()  # E01 first

    episodes = {}
    for idx, item in enumerate(items, start=1):
        title = (item.findtext("title") or "").strip()
        enc = item.find("enclosure")
        url = enc.attrib.get("url", "").strip() if enc is not None else ""
        if not url:
            continue
        m = re.match(r"^E(\d+)\b", title, re.IGNORECASE)
        num = int(m.group(1)) if m else idx
        episodes[num] = {
            "id": f"e{num:02d}",
            "number": num,
            "title": title,
            "url": url,
        }
    return episodes


def transcribe_episode(ep, model, out_dir: Path):
    ep_id = ep["id"]
    out_file = out_dir / f"{ep_id}.json"

    with tempfile.TemporaryDirectory() as tmpdir:
        mp3_path = Path(tmpdir) / f"{ep_id}.mp3"
        print(f"Downloading {ep['title']}...")
        urllib.request.urlretrieve(ep["url"], mp3_path)

        print(f"Transcribing {ep_id} with word-level timestamps (French)...")
        segments_iter, _ = model.transcribe(
            str(mp3_path),
            language="fr",
            word_timestamps=True,
            vad_filter=True,
        )

        segments = []
        for seg in segments_iter:
            words = []
            if seg.words:
                for w in seg.words:
                    text = (w.word or "").strip()
                    if text:
                        words.append(
                            {
                                "word": text,
                                "startMs": int(round(w.start * 1000)),
                                "endMs": int(round(w.end * 1000)),
                            }
                        )
            segments.append(
                {
                    "startMs": int(round(seg.start * 1000)),
                    "endMs": int(round(seg.end * 1000)),
                    "text": seg.text.strip(),
                    "words": words,
                }
            )

    payload = {
        "episodeId": ep_id,
        "offsetMs": 0,
        "source": "whisper",
        "segments": segments,
    }
    out_dir.mkdir(parents=True, exist_ok=True)
    out_file.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Saved {len(segments)} synced segments to {out_file}")
    return out_file


def push_to_device(json_file: Path):
    """Pushes the generated transcript JSON directly into the debug app's documents directory."""
    ep_file = json_file.name
    remote_tmp = f"/data/local/tmp/{ep_file}"
    subprocess.run(["adb", "push", str(json_file), remote_tmp], check=True)
    subprocess.run(
        [
            "adb",
            "shell",
            f"run-as {APP_PACKAGE} sh -c 'mkdir -p app_flutter/transcripts && cp {remote_tmp} app_flutter/transcripts/{ep_file}'",
        ],
        check=True,
    )
    subprocess.run(["adb", "shell", "rm", remote_tmp], check=False)
    print(f"Pushed {ep_file} to connected Android device!")


def main():
    parser = argparse.ArgumentParser(description="Generate word-synced innerFrench transcripts")
    parser.add_argument("episodes", nargs="+", type=int, help="Episode number(s), e.g. 1 or 1 2 3")
    parser.add_argument("--model", default="medium", help="Whisper model (small, medium, large-v3)")
    parser.add_argument("--device", default="auto", help="auto, cuda, or cpu")
    parser.add_argument("--out", default="transcripts", help="Output directory for JSON files")
    parser.add_argument("--push", action="store_true", help="Push directly to Android emulator/phone via adb")
    args = parser.parse_args()

    from faster_whisper import WhisperModel

    device = args.device
    compute_type = "float16" if device == "cuda" else "auto"
    print(f"Loading faster-whisper model '{args.model}' (device={device})...")
    model = WhisperModel(args.model, device=device, compute_type=compute_type)

    catalog = fetch_episodes()
    out_dir = Path(args.out)

    for num in args.episodes:
        if num not in catalog:
            print(f"Episode {num} not found in RSS feed.")
            continue
        out_file = transcribe_episode(catalog[num], model, out_dir)
        if args.push:
            push_to_device(out_file)


if __name__ == "__main__":
    main()
