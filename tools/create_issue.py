#!/usr/bin/env python3
"""
Create a standardized GitHub issue on rohant02/innerfrench-player using the
exact section schema enforced by .github/ISSUE_TEMPLATE/ and CI.

Usage:
    python tools/create_issue.py \
      --type feature \
      --title "Add sleep timer to Now Playing sheet" \
      --priority medium \
      --area audio \
      --summary "Allow listeners to auto-pause after 15m/30m/45m or end of episode." \
      --root-cause "Listeners playing episodes at night have no auto-pause timer." \
      --expected-outcome "NowPlayingSheet exposes a sleep timer selector with countdown." \
      --ac "Presets 15m, 30m, 45m, and End of episode pause playback" \
      --ac "Works in both Spotify Midnight (Dark) and innerFrench Cream (Light) themes" \
      --scope "lib/services/audio_handler.dart" \
      --scope "lib/ui/now_playing_sheet.dart" \
      --verify "flutter analyze reports 0 issues" \
      --verify "flutter test passes 100%"
"""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TYPE_CONFIG = {
    "bug": {"prefix": "[Bug]: ", "label": "bug"},
    "feature": {"prefix": "[Feature]: ", "label": "enhancement"},
    "chore": {"prefix": "[Chore]: ", "label": "chore"},
}

PRIORITY_TEXT = {
    "high": "High",
    "medium": "Medium",
    "low": "Low",
}

AREA_TEXT = {
    "audio": "Audio & Playback",
    "transcripts": "Transcripts & Sync",
    "ui": "UI & Theme",
    "offline": "Offline & Downloads",
    "infra": "Build & Infra",
}

DEFAULT_VERIFY = [
    "flutter analyze reports 0 issues",
    "flutter test passes 100%",
]


def format_checklist(items: list[str]) -> str:
    lines: list[str] = []
    for raw in items:
        item = raw.strip()
        if not item:
            continue
        if re.match(r"^- \[[ xX]\] ", item):
            lines.append(item)
        elif item.startswith("- "):
            lines.append(f"- [ ] {item[2:].strip()}")
        else:
            lines.append(f"- [ ] {item}")
    return "\n".join(lines)


def format_bullets(items: list[str]) -> str:
    if not items:
        return "_TBD_"
    lines: list[str] = []
    for raw in items:
        item = raw.strip()
        if not item:
            continue
        lines.append(item if item.startswith("- ") else f"- {item}")
    return "\n".join(lines) if lines else "_TBD_"


def build_issue(args: argparse.Namespace) -> tuple[str, str, list[str]]:
    cfg = TYPE_CONFIG[args.type]
    title = args.title.strip()
    if not title:
        raise ValueError("--title cannot be empty.")
    full_title = title if title.startswith("[") else f"{cfg['prefix']}{title}"

    if args.type == "bug" and not (args.steps and args.steps.strip()):
        raise ValueError("Bug issues require --steps (Steps to reproduce).")

    ac_block = format_checklist(args.ac)
    if not ac_block:
        raise ValueError("At least one non-empty --ac (acceptance criterion) is required.")

    verify_items = args.verify if args.verify else DEFAULT_VERIFY
    verify_block = format_checklist(verify_items)
    if not verify_block:
        raise ValueError("At least one non-empty --verify item is required.")

    sections = [
        f"### Priority\n\n{PRIORITY_TEXT[args.priority]}",
        f"### Area\n\n{AREA_TEXT[args.area]}",
        f"### What is the issue?\n\n{args.summary.strip()}",
    ]

    if args.type == "bug":
        sections.append(f"### Steps to reproduce\n\n{args.steps.strip()}")

    sections.extend(
        [
            f"### Root cause\n\n{args.root_cause.strip()}",
            f"### Expected outcome\n\n{args.expected_outcome.strip()}",
            f"### Acceptance criteria\n\n{ac_block}",
            f"### Affected files / scope\n\n{format_bullets(args.scope)}",
            f"### Verification plan\n\n{verify_block}",
        ]
    )

    body = "\n\n".join(sections) + "\n"
    labels = [
        cfg["label"],
        f"priority: {args.priority}",
        f"area: {args.area}",
    ]
    return full_title, body, labels


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Create a standardized GitHub issue for innerFrench Player."
    )
    parser.add_argument("--type", required=True, choices=["bug", "feature", "chore"])
    parser.add_argument("--title", required=True, help="Concise issue title")
    parser.add_argument("--priority", required=True, choices=["high", "medium", "low"])
    parser.add_argument(
        "--area",
        required=True,
        choices=["audio", "transcripts", "ui", "offline", "infra"],
    )
    parser.add_argument("--summary", required=True, help="What is the issue?")
    parser.add_argument(
        "--steps", default="", help="Steps to reproduce (required for --type bug)"
    )
    parser.add_argument("--root-cause", required=True, help="Technical root cause or motivation")
    parser.add_argument(
        "--expected-outcome", required=True, help="Expected outcome / proposed solution"
    )
    parser.add_argument(
        "--ac",
        action="append",
        required=True,
        help="Acceptance criterion (repeatable; formatted as - [ ] checklist)",
    )
    parser.add_argument(
        "--scope",
        action="append",
        default=[],
        help="Affected file or scope note (repeatable)",
    )
    parser.add_argument(
        "--verify",
        action="append",
        default=[],
        help="Verification step (repeatable; defaults to flutter analyze & flutter test)",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print formatted title, labels, and Markdown body without creating the issue",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    try:
        full_title, body, labels = build_issue(args)
    except ValueError as exc:
        print(f"Validation error: {exc}", file=sys.stderr)
        return 2

    if args.dry_run:
        print("=== DRY RUN ===")
        print(f"Title:  {full_title}")
        print(f"Labels: {', '.join(labels)}")
        print("--- Body ---")
        print(body, end="")
        return 0

    env = os.environ.copy()
    extra_bins = [r"C:\Users\omgit\dev\gh\bin", r"C:\Users\omgit\dev\git\cmd"]
    path_parts = [p for p in extra_bins if Path(p).exists()]
    if path_parts:
        env["PATH"] = os.pathsep.join(path_parts + [env.get("PATH", "")])

    gh_exe = shutil.which("gh", path=env.get("PATH"))
    if not gh_exe:
        print(
            "Error: 'gh' CLI not found in PATH or C:\\Users\\omgit\\dev\\gh\\bin.",
            file=sys.stderr,
        )
        return 1

    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", suffix=".md", delete=False
    ) as tmp:
        tmp.write(body)
        tmp_path = tmp.name

    try:
        cmd = [gh_exe, "issue", "create", "--title", full_title, "--body-file", tmp_path]
        for label in labels:
            cmd.extend(["--label", label])
        result = subprocess.run(cmd, env=env, check=False)
        return result.returncode
    finally:
        try:
            os.remove(tmp_path)
        except OSError:
            pass


if __name__ == "__main__":
    raise SystemExit(main())
