"""CF-07 spike: вырезки дефисов из рендера для пиксельного сравнения.

    python tool/cf07_spike/crops.py

Читает `Redesign/audit/final/cf07/data/clip_probe.json` и рендер
`screenshots/probe/clip_390_150_opendyslexic.png`, вырезает область каждого
дефиса в панелях «с ClipRect» и «без ClipRect», собирает сравнение.
"""

from __future__ import annotations

import json
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
CF07 = ROOT / "Redesign" / "audit" / "final" / "cf07"
DATA = CF07 / "data" / "clip_probe.json"
SHOT = CF07 / "screenshots" / "probe" / "clip_390_150_opendyslexic.png"
OUT = CF07 / "screenshots" / "probe"

ZOOM = 3.0
CROP_BEFORE = 90.0
CROP_AFTER = 90.0
CROP_TOP = 8.0
CROP_BOTTOM = 54.0


def main() -> None:
    data = json.loads(DATA.read_text(encoding="utf-8"))
    dpr = float(data["dpr"])
    image = Image.open(SHOT).convert("RGB")
    dash = float(data["dashAdvance"])
    clip_origin = data["clipOrigin"]
    noclip_origin = data["noClipOrigin"]

    tiles: list[Image.Image] = []
    for index, mark in enumerate(data["clipMarks"]):
        overhang = float(mark["overhang"])
        for label, origin in (("CLIP", clip_origin), ("NO CLIP", noclip_origin)):
            left = (origin[0] + float(mark["x"]) - CROP_BEFORE) * dpr
            top = (origin[1] + float(mark["top"]) - CROP_TOP) * dpr
            right = (origin[0] + float(mark["x"]) + CROP_AFTER) * dpr
            bottom = (origin[1] + float(mark["top"]) + CROP_BOTTOM) * dpr
            box = (
                max(0, int(left)),
                max(0, int(top)),
                min(image.width, int(right)),
                min(image.height, int(bottom)),
            )
            tile = image.crop(box)
            # Рамка и подпись.
            canvas = Image.new("RGB", (tile.width, tile.height + 26), (255, 255, 255))
            canvas.paste(tile, (0, 26))
            draw = ImageDraw.Draw(canvas)
            draw.text(
                (4, 6),
                f"#{index} {label} dash={dash:.1f}px overhang={overhang:.1f}px",
                fill=(180, 0, 0) if label == "CLIP" and overhang > 0 else (40, 40, 40),
            )
            draw.rectangle(
                [0, 0, canvas.width - 1, canvas.height - 1],
                outline=(220, 220, 220),
            )
            tiles.append(canvas)

    if not tiles:
        raise SystemExit("no marks to crop")

    width = max(tile.width for tile in tiles)
    total_height = sum(tile.height + 8 for tile in tiles)
    sheet = Image.new("RGB", (width, total_height), (255, 255, 255))
    y = 0
    for tile in tiles:
        sheet.paste(tile, (0, y))
        y += tile.height + 8
    target = OUT / "zoom_clip_vs_noclip.png"
    sheet.save(target)
    print(f"saved {target} ({sheet.width}x{sheet.height})")


if __name__ == "__main__":
    main()
