"""REDESIGN-15 WAVE 1: контактные листы «до/после» (audit-only).

Запуск:
  python tool/audit15/contact_sheet.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "Redesign" / "audit" / "fixes" / "wave1"

CELL_W = 300
PAD = 20
LABEL_H = 30
CAPTION_H = 26
BG = (247, 247, 245)
FG = (32, 36, 44)
MUTED = (100, 107, 120)
RED = (170, 40, 40)
GREEN = (20, 110, 70)

# (имя файла без расширения, подпись)
SCENARIOS: dict[str, list[tuple[str, str]]] = {
    "CF-01": [
        ("test_results_2of8_390x844", "Тест: 2 из 8"),
        ("typing_results_1of5_390x844", "Ввод: 1 из 5"),
        ("truefalse_results_1of5_390x844", "Верно/Неверно: 1 из 5"),
        ("match_completed_800x600", "Пары: собственный итог"),
        ("cases_2of8", "Случай 2 из 8"),
        ("cases_0of8", "Случай 0 из 8"),
        ("cases_8of8", "Случай 8 из 8"),
        ("cases_1of1", "Случай 1 из 1"),
    ],
    "CF-02": [
        ("classic_360x800_text100", "Classic 360×800, 100 %"),
        ("classic_360x800_text130", "Classic 360×800, 130 %"),
        ("classic_360x800_text150", "Classic 360×800, 150 %"),
        ("classic_390x844_text150", "Classic 390×844, 150 %"),
        ("classic_360x800_text150_longname", "Длинное имя колоды, 360/150"),
        ("classic_360x800_text150_longcounter", "Длинный счётчик 99 / 123"),
        ("classic_360x800_text150_with_undo", "Undo на 150 %"),
        ("classic_1280x800_text100_answer", "Десктоп 1280×800"),
    ],
    "CF-03": [
        ("preview_360x800_text100", "Предпросмотр 360×800, 100 %"),
        ("preview_360x800_text130", "Предпросмотр 360×800, 130 %"),
        ("preview_360x800_text150", "Предпросмотр 360×800, 150 %"),
        ("preview_390x844_text100", "Предпросмотр 390×844, 100 %"),
        ("preview_390x844_text150", "Предпросмотр 390×844, 150 %"),
        ("preview_360x800_text150_longtitle", "Длинное название карточки"),
        ("preview_360x800_text150_types", "Все типы, 360/150"),
        ("preview_360x800_text150_types_occlusion", "Occlusion, 360/150"),
        ("preview_360x800_text150_image", "Карточка с изображением"),
    ],
}

CF_TITLES = {
    "CF-01": "CF-01 · итог Study-режимов: «Верно: 2 из 8»",
    "CF-02": "CF-02 · шапка Classic: имя колоды отделено от счётчика",
    "CF-03": "CF-03 · предпросмотр: тип карточки не схлопывается",
}

MAIN_CASE = {
    "CF-01": ("test_results_2of8_390x844", "Тест, 2 из 8"),
    "CF-02": ("classic_360x800_text150", "Classic 360×800, 150 %"),
    "CF-03": ("preview_360x800_text150", "Предпросмотр 360×800, 150 %"),
}


def load_font(size: int):
    for name in ("segoeui.ttf", "arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def scaled(path: Path) -> Image.Image:
    image = Image.open(path).convert("RGB")
    ratio = CELL_W / image.width
    return image.resize(
        (CELL_W, max(1, int(image.height * ratio))), Image.LANCZOS
    )


def build_cf_sheet(cf: str) -> None:
    entries: list[tuple[Image.Image | None, Image.Image | None, str]] = []
    for stem, caption in SCENARIOS[cf]:
        before = BASE / cf / "before" / f"{stem}.png"
        after = BASE / cf / "after" / f"{stem}.png"
        if not before.exists() and not after.exists():
            print(f"skip missing: {cf}/{stem}")
            continue
        entries.append(
            (
                scaled(before) if before.exists() else None,
                scaled(after) if after.exists() else None,
                caption,
            )
        )
    if not entries:
        return

    cols = 2
    pair_w = CELL_W * 2 + 12
    block_w = pair_w
    rows = (len(entries) + cols - 1) // cols
    row_heights: list[int] = []
    for row in range(rows):
        chunk = entries[row * cols : (row + 1) * cols]
        row_heights.append(
            max(
                (e[0].height if e[0] is not None else 0) for e in chunk
            )
        )
    width = cols * (block_w + PAD) + PAD
    height = PAD * 2 + LABEL_H + sum(h + LABEL_H + 18 for h in row_heights)
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    title_font = load_font(22)
    label_font = load_font(14)
    caption_font = load_font(13)
    draw.text((PAD, PAD), CF_TITLES[cf], fill=FG, font=title_font)
    y = PAD + LABEL_H + 6
    for row in range(rows):
        chunk = entries[row * cols : (row + 1) * cols]
        for col, (before, after, caption) in enumerate(chunk):
            x = PAD + col * (block_w + PAD)
            draw.text((x, y), caption, fill=FG, font=label_font)
            img_y = y + LABEL_H
            if before is not None:
                sheet.paste(before, (x, img_y))
                draw.text(
                    (x, img_y + before.height + 4),
                    "ДО",
                    fill=RED,
                    font=caption_font,
                )
            if after is not None:
                sheet.paste(after, (x + CELL_W + 12, img_y))
                draw.text(
                    (x + CELL_W + 12, img_y + after.height + 4),
                    "ПОСЛЕ",
                    fill=GREEN,
                    font=caption_font,
                )
        y += row_heights[row] + LABEL_H + 18
    target = BASE / cf / "contact_sheet.png"
    sheet.save(target, optimize=True)
    print(f"{target.relative_to(ROOT)}  {sheet.width}x{sheet.height}")


def build_main_sheet() -> None:
    cell_w = 340
    pad = 24
    title_font = load_font(26)
    cf_font = load_font(19)
    label_font = load_font(14)
    entries: list[tuple[str, Image.Image, Image.Image, str]] = []
    for cf in ("CF-01", "CF-02", "CF-03"):
        stem, caption = MAIN_CASE[cf]
        before = BASE / cf / "before" / f"{stem}.png"
        after = BASE / cf / "after" / f"{stem}.png"
        if not before.exists() or not after.exists():
            continue
        b = Image.open(before).convert("RGB")
        a = Image.open(after).convert("RGB")
        rb = cell_w / b.width
        ra = cell_w / a.width
        b = b.resize((cell_w, int(b.height * rb)), Image.LANCZOS)
        a = a.resize((cell_w, int(a.height * ra)), Image.LANCZOS)
        entries.append((cf, b, a, caption))
    if not entries:
        return
    max_h = max(e[1].height for e in entries)
    width = pad * 2 + cell_w * 2 + 24
    height = pad + 40 + len(entries) * (max_h + 30 + 56) + pad
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    draw.text(
        (pad, pad),
        "REDESIGN-15 · WAVE 1: до / после",
        fill=FG,
        font=title_font,
    )
    draw.text(
        (pad, pad + 34),
        "Один ключевой случай на дефект; полные матрицы — в CF-01…CF-03/contact_sheet.png",
        fill=MUTED,
        font=label_font,
    )
    y = pad + 76
    for cf, before, after, caption in entries:
        draw.text((pad, y), f"{CF_TITLES[cf]} — {caption}", fill=FG, font=cf_font)
        img_y = y + 30
        sheet.paste(before, (pad, img_y))
        sheet.paste(after, (pad + cell_w + 24, img_y))
        draw.text((pad, img_y + before.height + 6), "ДО", fill=RED, font=label_font)
        draw.text(
            (pad + cell_w + 24, img_y + after.height + 6),
            "ПОСЛЕ",
            fill=GREEN,
            font=label_font,
        )
        y += max_h + 30 + 56
    target = BASE / "contact_sheet.png"
    sheet.save(target, optimize=True)
    print(f"{target.relative_to(ROOT)}  {sheet.width}x{sheet.height}")


def main() -> None:
    for cf in SCENARIOS:
        build_cf_sheet(cf)
    build_main_sheet()


if __name__ == "__main__":
    main()
