"""CF-22: контактные листы «до/после» и таблица пиксельной неизменности.

Запуск (из корня репозитория):

    python tool/cf22_contact_sheet.py

Вход:  Redesign/audit/fixes/wave3/evidence/cf22/{before,after}/*.png
Выход: Redesign/audit/fixes/wave3/evidence/cf22/parity-hashes.tsv
       Redesign/audit/fixes/wave3/contact_sheet_cf22_before_after.png
       Redesign/audit/fixes/wave3/contact_sheet_cf22_matrix.png
"""

from __future__ import annotations

import hashlib
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
EVIDENCE = ROOT / "Redesign/audit/fixes/wave3/evidence/cf22"
WAVE3 = ROOT / "Redesign/audit/fixes/wave3"
OUTPUT = EVIDENCE

# Сценарии, которые CF-22 намеренно меняет (короткое текстовое содержимое).
CHANGED = {
    "short_question__390x844@100",
    "short_answer__390x844@100",
    "latex_question__390x844@100",
    "latex_answer__390x844@100",
    "cloze_question__390x844@100",
    "cloze_answer__390x844@100",
    "short_question_p360_100__360x800@100",
    "short_question_p360_130__360x800@130",
    "short_question_p360_150__360x800@150",
    "short_question_p430__430x932@100",
    "short_question_800x600__800x600@100",
    "short_question_1280x800__1280x800@100",
}

# Почти полная область: запас меньше 2 × отступа, поэтому сохраняется прежнее
# центрирование — это и есть отсутствие скачка на границе «короткое/длинное».
NEAR_FULL = {
    "short_answer_p360_150__360x800@150",
}

# Сценарии, которые обязаны остаться пиксельно прежними.
UNCHANGED = {
    "long_question__390x844@100",
    "long_answer__390x844@100",
    "image_question__390x844@100",
    "image_answer__390x844@100",
    "practice_short_question_p390__390x844@100",
    "practice_short_question_p360_150__360x800@150",
    "practice_short_answer_p360_150__360x800@150",
}

PAIRS = [
    ("short_question__390x844@100", "короткий вопрос"),
    ("short_answer__390x844@100", "короткий ответ"),
    ("latex_question__390x844@100", "LaTeX — вопрос"),
    ("cloze_question__390x844@100", "cloze — вопрос"),
    ("long_question__390x844@100", "длинный вопрос"),
    ("long_answer__390x844@100", "длинный ответ"),
    ("image_question__390x844@100", "изображение — вопрос"),
    ("image_answer__390x844@100", "изображение — ответ"),
    ("short_question_800x600__800x600@100", "800×600"),
    ("short_question_1280x800__1280x800@100", "1280×800"),
    ("practice_short_question_p390__390x844@100", "Practice (не меняется)"),
]

MATRIX = [
    ("short_question_p360_100__360x800@100", "360×800 · 100%"),
    ("short_question_p360_130__360x800@130", "360×800 · 130%"),
    ("short_question_p360_150__360x800@150", "360×800 · 150%"),
    ("short_answer_p360_150__360x800@150", "360×800 · 150% · ответ"),
    ("short_question_p430__430x932@100", "430×932 · 100%"),
    ("short_question_800x600__800x600@100", "800×600 · 100%"),
    ("short_question_1280x800__1280x800@100", "1280×800 · 100%"),
    ("short_question__390x844@100", "390×844 · 100%"),
]

TILE_W = 230
LABEL_H = 26
HEADER_H = 34
PAD = 10
BG = (246, 245, 241)
INK = (32, 32, 30)


def write_parity_table() -> list[tuple[str, str, str]]:
    rows: list[tuple[str, str, str]] = []
    for name in sorted(UNCHANGED | CHANGED | NEAR_FULL):
        before = EVIDENCE / "before" / f"{name}.png"
        after = EVIDENCE / "after" / f"{name}.png"
        if not before.exists() or not after.exists():
            continue
        same = before.read_bytes() == after.read_bytes()
        if name in UNCHANGED:
            expected = "unchanged"
        elif name in NEAR_FULL:
            expected = "near-full(unchanged)"
        else:
            expected = "changed"
        state = "same" if same else "diff"
        rows.append((name, expected, state))
    lines = ["scenario\texpected\tbytes"]
    for name, expected, state in rows:
        lines.append(f"{name}\t{expected}\t{state}")
    (OUTPUT / "parity-hashes.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    return rows


def font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for path in (
        "C:/Windows/Fonts/segoeui.ttf",
        "C:/Windows/Fonts/arial.ttf",
    ):
        if Path(path).exists():
            return ImageFont.truetype(path, size)
    return ImageFont.load_default()


def load(name: str) -> Image.Image:
    image = Image.open(EVIDENCE / "after" / f"{name}.png").convert("RGB")
    scale = TILE_W / image.width
    return image.resize((TILE_W, round(image.height * scale)), Image.LANCZOS)


def pair_sheet() -> None:
    label_font = font(15)
    rows: list[tuple[str, Image.Image, Image.Image]] = []
    for name, label in PAIRS:
        before = EVIDENCE / "before" / f"{name}.png"
        after = EVIDENCE / "after" / f"{name}.png"
        if not before.exists() or not after.exists():
            continue
        rows.append((label, load_pair(name, "before"), load_pair(name, "after")))
    height = HEADER_H + sum(PAD + LABEL_H + image.height for _, image, _ in rows)
    width = PAD * 3 + TILE_W * 2
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    draw.text((PAD, 8), "CF-22 · до (слева) — после (справа)", font=font(17), fill=INK)
    y = HEADER_H
    for label, before, after in rows:
        draw.text((PAD, y), label, font=label_font, fill=INK)
        y += LABEL_H
        sheet.paste(before, (PAD, y))
        sheet.paste(after, (PAD * 2 + TILE_W, y))
        y += before.height + PAD
    sheet.save(WAVE3 / "contact_sheet_cf22_before_after.png")
    print(f"before/after: {sheet.size} rows={len(rows)}")


def load_pair(name: str, phase: str) -> Image.Image:
    image = Image.open(EVIDENCE / phase / f"{name}.png").convert("RGB")
    scale = TILE_W / image.width
    return image.resize((TILE_W, round(image.height * scale)), Image.LANCZOS)


def matrix_sheet() -> None:
    label_font = font(14)
    tiles = [(label, load(name)) for name, label in MATRIX if (EVIDENCE / "after" / f"{name}.png").exists()]
    cols = 4
    rows = (len(tiles) + cols - 1) // cols
    tile_h = max(image.height for _, image in tiles) if tiles else 0
    width = PAD + cols * (TILE_W + PAD)
    height = HEADER_H + rows * (LABEL_H + tile_h + PAD)
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    draw.text((PAD, 8), "CF-22 · после: масштабы, ширины, ответ", font=font(17), fill=INK)
    for index, (label, image) in enumerate(tiles):
        col = index % cols
        row = index // cols
        x = PAD + col * (TILE_W + PAD)
        y = HEADER_H + row * (LABEL_H + tile_h + PAD)
        draw.text((x, y), label, font=label_font, fill=INK)
        sheet.paste(image, (x, y + LABEL_H))
    sheet.save(WAVE3 / "contact_sheet_cf22_matrix.png")
    print(f"matrix: {sheet.size} tiles={len(tiles)}")


def main() -> None:
    rows = write_parity_table()
    stable = [
        (expected, state)
        for _, expected, state in rows
        if expected in ("unchanged", "near-full(unchanged)")
    ]
    identical = sum(1 for _, state in stable if state == "same")
    print(f"parity: {identical}/{len(stable)} stable scenarios byte-identical")
    for name, expected, state in rows:
        print(f"  {name}: expected={expected} bytes={state}")
    pair_sheet()
    matrix_sheet()


if __name__ == "__main__":
    main()
