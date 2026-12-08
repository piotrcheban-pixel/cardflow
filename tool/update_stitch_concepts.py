#!/usr/bin/env python3
"""Upload the REDESIGN-07 concept HTML/screenshots into the existing Stitch project.

Run:  python tool/update_stitch_concepts.py
"""
from __future__ import annotations

import base64
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from stitch_mcp import Mcp  # noqa: E402

PROJECT = "projects/5894572234049879537"
ROOT = pathlib.Path(__file__).resolve().parents[1]
ART = ROOT / "Redesign/screens/classic/stitch"

# The screens were created in Stitch (generation + variants) and are replaced
# with the precise 390x844 design sources for the review.
SCREENS = {
    "A_question": "e0c9c60749264cee84e4371037b9d206",
    "A_answer": "a6b1628295934067858c563bca36f0ab",
    "A_image": "a80b33c1a54e4a64b6e00f54ca066bb5",
    "A_long": "0dee5c27a4294e5f90a52555387869b1",
    "A_ratings": "6cfe526d8d194d51ad25e21db2b3b5e1",
    "B_question": "eda06d7b069540e9a766103ccb578d1f",
    "B_answer": "e3a5a006d13447508469b7b5060bd9d8",
    "B_image": "c0913cc8ffb348c8a531a129cacae7c0",
    "B_long": "31ddbe9013974dc78e061dd041da2165",
    "B_ratings": "405d59fc5df54dfa8922fff4653e2723",
    "C_question": "10ba1793066145ccae218e7a4d42a6d0",
    "C_answer": "c9a158862c764fa5bb8f8b0adee90cfd",
    "C_image": "e1a6591582874fdba94c31894da95e72",
    "C_long": "f09dd0de77444e4a9d0baa33435a7efc",
    "C_ratings": "c53de01d505a4ba483d1a74179f0f1c6",
}


def main() -> None:
    argv = sys.argv[1:]
    screenshots_only = "--screenshots" in argv
    only = set(arg for arg in argv if not arg.startswith("--"))
    mcp = Mcp()
    mcp.initialize()
    items = list(SCREENS.items())
    if only:
        items = [(name, sid) for name, sid in items if name in only]
    for name, screen_id in items:
        html_path = ART / "html" / f"{name}.html"
        png_path = ART / f"{name}.png"
        if not html_path.exists() or not png_path.exists():
            raise SystemExit(f"missing design source: {name}")
        payload = {
            "name": f"{PROJECT}/screens/{screen_id}",
            "screenshotBase64": base64.b64encode(png_path.read_bytes()).decode(),
            "updateMask": ["screenshot"],
        }
        if not screenshots_only:
            payload["htmlCodeBase64"] = base64.b64encode(
                html_path.read_bytes()
            ).decode()
            payload["updateMask"] = ["html_code", "screenshot"]
        result = None
        for attempt in range(1, 4):
            try:
                result = mcp.call("update_screen", payload)
                break
            except Exception as exc:  # network flake / gateway timeout
                print(f"{name:12} attempt {attempt} failed: {type(exc).__name__}",
                      flush=True)
                if attempt == 3:
                    raise
        text = result.get("content") or []
        print(f"{name:12} updated ({len(html_path.read_bytes())} B html, "
              f"{len(png_path.read_bytes())} B png)", flush=True)
        for part in text:
            if part.get("type") == "text":
                print("  ", part["text"][:180].replace("\n", " "), flush=True)


if __name__ == "__main__":
    main()
