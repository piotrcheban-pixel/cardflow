#!/usr/bin/env python3
"""Upload the REDESIGN-09 concept HTML/PNG into the existing Stitch screens.

The screen ids are read from work/feed_stitch_map.json, for example:

    {
      "A_q_text": "8a8f3faea5e8494da1c32581d5aca7bc",
      "A_answer": "40228aee90e8437f8b777d495a2c14cb"
    }

Run:
    python tool/feed_stitch_upload.py            # all mapped screens
    python tool/feed_stitch_upload.py A_q_text   # one screen
"""
from __future__ import annotations

import base64
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from stitch_mcp import Mcp  # noqa: E402

PROJECT = "projects/5894572234049879537"
ROOT = pathlib.Path(__file__).resolve().parents[1]
ART = ROOT / "Redesign/screens/feed/stitch"
MAP = ROOT / "work/feed_stitch_map.json"


def main() -> None:
    mapping: dict[str, str] = json.loads(MAP.read_text(encoding="utf-8"))
    screenshots_only = "--screenshots" in sys.argv
    only = set(arg for arg in sys.argv[1:] if not arg.startswith("--"))
    items = [(name, sid) for name, sid in mapping.items() if not only or name in only]
    if not items:
        raise SystemExit("nothing to upload")
    mcp = Mcp()
    mcp.initialize()
    for name, screen_id in items:
        html_path = ART / "html" / f"{name}.html"
        png_path = ART / f"{name}.png"
        # Stitch gets a 1x copy for upload stability; the 2x source stays local.
        upload_png = ART / "upload" / f"{name}.png"
        if upload_png.exists():
            png_path = upload_png
        if not html_path.exists() or not png_path.exists():
            raise SystemExit(f"missing design source: {name}")
        html = html_path.read_bytes()
        png = png_path.read_bytes()
        result = None
        for attempt in range(1, 4):
            try:
                payload = {
                    "name": f"{PROJECT}/screens/{screen_id}",
                    "screenshotBase64": base64.b64encode(png).decode(),
                    "updateMask": ["screenshot"],
                }
                if not screenshots_only:
                    payload["htmlCodeBase64"] = base64.b64encode(html).decode()
                    payload["updateMask"] = ["html_code", "screenshot"]
                result = mcp.call("update_screen", payload)
                break
            except Exception as exc:  # network flake / gateway timeout
                print(
                    f"{name:16} attempt {attempt} failed: {type(exc).__name__}",
                    flush=True,
                )
                if attempt == 3:
                    raise
        text = (result or {}).get("content") or []
        note = ""
        for part in text:
            if part.get("type") == "text":
                note = part["text"][:100].replace("\n", " ")
                break
        print(f"{name:16} updated {screen_id} ({len(png)} B png) {note}", flush=True)


if __name__ == "__main__":
    main()
