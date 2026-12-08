#!/usr/bin/env python3
"""Build the 3 x 8 contact sheet for the REDESIGN-09 Feed concepts."""
from __future__ import annotations

import pathlib

from PIL import Image, ImageDraw, ImageFont

OUT = pathlib.Path(__file__).resolve().parent
ROOT = OUT.parents[3]
STATES = [
    ("q_text", "Вопрос"),
    ("q_image", "Вопрос + фото"),
    ("answer", "Ответ"),
    ("answer_image", "Ответ + фото"),
    ("long", "Длинный текст"),
    ("formula", "Формула"),
    ("transition", "Переход"),
    ("end", "Конец ленты"),
]
CONCEPTS = [
    ("A", "A · Immersive Feed"),
    ("B", "B · Smart Feed"),
    ("C", "C · Visual Feed"),
]

SCALE = 0.46  # 390 -> 179 px
THUMB_W, THUMB_H = round(390 * SCALE), round(844 * SCALE)
LABEL_H = 22
ROW_GAP = 18
LEFT = 150
TOP = 32
MARGIN = 18


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    path = ROOT / "assets/fonts" / (
        "Manrope-Variable.ttf" if bold else "Inter-Variable.ttf"
    )
    return ImageFont.truetype(str(path), size)


def main() -> None:
    width = LEFT + len(STATES) * (THUMB_W + 10) + MARGIN
    height = TOP + len(CONCEPTS) * (THUMB_H + LABEL_H + ROW_GAP) + MARGIN
    sheet = Image.new("RGB", (width, height), "#F8F7F2")
    draw = ImageDraw.Draw(sheet)
    title = font(16, bold=True)
    label = font(11)
    caption = font(10)
    draw.text((MARGIN, 8), "CardFlow · Feed Mode · REDESIGN-09", font=title, fill="#252A35")
    for row, (key, name) in enumerate(CONCEPTS):
        y = TOP + row * (THUMB_H + LABEL_H + ROW_GAP)
        draw.text((MARGIN, y + 4), name, font=title, fill="#252A35")
        for col, (state, state_label) in enumerate(STATES):
            x = LEFT + col * (THUMB_W + 10)
            png = OUT / f"{key}_{state}.png"
            img = Image.open(png).convert("RGB")
            img = img.resize((THUMB_W, THUMB_H), Image.LANCZOS)
            sheet.paste(img, (x, y))
            draw.rectangle(
                [x, y, x + THUMB_W - 1, y + THUMB_H - 1],
                outline="#E8E2D8",
                width=1,
            )
            draw.text(
                (x, y + THUMB_H + 4),
                state_label,
                font=caption,
                fill="#646B78",
            )
            if col == 0:
                draw.text(
                    (LEFT - 22, y + 2),
                    "390×844",
                    font=label,
                    fill="#8B919C",
                    anchor="ra",
                )
    out = OUT / "contact_sheet.png"
    sheet.save(out)
    print(f"{out}  {sheet.size[0]}x{sheet.size[1]}")


if __name__ == "__main__":
    main()
