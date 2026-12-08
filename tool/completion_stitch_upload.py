#!/usr/bin/env python3
"""Upload REDESIGN-11 exact HTML/PNG into the nine Stitch completion screens.

The screen ids live in work/completion_stitch_map.json. Stitch receives the
precise 390x844 sources; local 2x PNGs remain the review artifacts.

    python tool/completion_stitch_upload.py
    python tool/completion_stitch_upload.py A_standard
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
ART = ROOT / "Redesign/screens/completion/stitch"
MAP = ROOT / "work/completion_stitch_map.json"


def main() -> None:
    mapping: dict[str, str] = json.loads(MAP.read_text(encoding="utf-8"))
    only = set(arg for arg in sys.argv[1:] if not arg.startswith("--"))
    items = [(name, sid) for name, sid in mapping.items() if not only or name in only]
    if not items:
        raise SystemExit("nothing to upload")
    mcp = Mcp()
    mcp.initialize()
    for name, screen_id in items:
        html_path = ART / "html" / f"{name}.html"
        png_path = ART / "states" / f"{name}.png"
        if not html_path.exists() or not png_path.exists():
            raise SystemExit(f"missing design source: {name}")
        last = None
        for attempt in range(1, 4):
            try:
                result = mcp.call(
                    "update_screen",
                    {
                        "name": f"{PROJECT}/screens/{screen_id}",
                        "htmlCodeBase64": base64.b64encode(
                            html_path.read_bytes()
                        ).decode(),
                        "screenshotBase64": base64.b64encode(
                            png_path.read_bytes()
                        ).decode(),
                        "updateMask": ["html_code", "screenshot"],
                    },
                )
                text = ""
                for part in (result or {}).get("content") or []:
                    if part.get("type") == "text":
                        text = part["text"][:120].replace("\n", " ")
                        break
                print(f"{name:12} updated {screen_id}  {text}", flush=True)
                last = None
                break
            except Exception as exc:  # noqa: BLE001 - gateway flake
                last = exc
                print(f"{name:12} attempt {attempt}: {type(exc).__name__}", flush=True)
        if last is not None:
            raise RuntimeError(f"{name} failed: {last}")


if __name__ == "__main__":
    main()
