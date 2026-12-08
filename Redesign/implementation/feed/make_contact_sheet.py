#!/usr/bin/env python3
"""Contact sheet for REDESIGN-10 implementation screenshots."""
from __future__ import annotations

import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[3]
OUT = pathlib.Path(__file__).resolve().parent / "screenshots"
FONT_TEXT = ROOT / "assets/fonts/Inter-Variable.ttf"
FONT_TITLE = ROOT / "assets/fonts/Manrope-Variable.ttf"
SCALE = 0.36
COLUMNS = 4
PAD = 12
LABEL_H = 22


def main() -> None:
    files = sorted(OUT.glob("*.png"))
    files = [p for p in files if p.name != "contact_sheet.png"]
    if not files:
        raise SystemExit("no screenshots")
    thumb_w = round(390 * SCALE)
    thumb_h = round(844 * SCALE)
    rows = (len(files) + COLUMNS - 1) // COLUMNS
    width = COLUMNS * (thumb_w + PAD) + PAD
    height = rows * (thumb_h + LABEL_H + PAD) + PAD + 28
    sheet = Image.new("RGB", (width, height), "#F8F7F2")
    draw = ImageDraw.Draw(sheet)
    title = ImageFont.truetype(str(FONT_TITLE), 16)
    label = ImageFont.truetype(str(FONT_TEXT), 10)
    draw.text((PAD, 6), "CardFlow · Feed C+ · REDESIGN-10", font=title, fill="#252A35")
    for index, path in enumerate(files):
        row, col = divmod(index, COLUMNS)
        x = PAD + col * (thumb_w + PAD)
        y = 28 + PAD + row * (thumb_h + LABEL_H + PAD)
        image = Image.open(path).convert("RGB")
        image = image.resize((thumb_w, thumb_h), Image.LANCZOS)
        sheet.paste(image, (x, y))
        draw.rectangle(
            [x, y, x + thumb_w - 1, y + thumb_h - 1],
            outline="#E8E2D8",
            width=1,
        )
        draw.text(
            (x, y + thumb_h + 5),
            path.stem,
            font=label,
            fill="#646B78",
        )
    out = OUT / "contact_sheet.png"
    sheet.save(out)
    print(f"{out} {sheet.size[0]}x{sheet.size[1]} ({len(files)} states)")


if __name__ == "__main__":
    main()
