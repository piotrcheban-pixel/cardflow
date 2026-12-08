#!/usr/bin/env python3
"""Build the REDESIGN-11 review sheets from the rendered concept sources."""
from __future__ import annotations

import pathlib

from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[4]
OUT = pathlib.Path(__file__).resolve().parent
STATES = OUT / "states"
ADAPTIVE = OUT / "adaptive"
CURRENT = OUT.parent / "current"

INK = (37, 42, 53)
MUTED = (100, 107, 120)
CANVAS = (248, 247, 242)
PAPER = (255, 255, 255)
MINT = (15, 138, 107)
PRIMARY = (49, 93, 235)
BORDER = (228, 229, 235)

MANROPE = ROOT / "assets/fonts/Manrope-Variable.ttf"
INTER = ROOT / "assets/fonts/Inter-Variable.ttf"

CONCEPTS = {
    "A": "A · Calm Achievement",
    "B": "B · Progress Summary",
    "C": "C · Motivational Finish",
}
STATE_LABELS = {
    "standard": "Успешное завершение · 12",
    "low": "Низкая успешность · 8",
    "high": "Высокая успешность · 16",
    "small": "Короткая сессия · 2",
    "large": "Длинная сессия · 120",
    "timeup": "Время истекло · 7 из 20",
    "feed": "Конец ленты · без оценок",
    "empty": "Пустая сессия",
}


def font(path: pathlib.Path, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(path), size)


def text_size(draw: ImageDraw.ImageDraw, text: str, fnt: ImageFont.FreeTypeFont) -> tuple[int, int]:
    box = draw.textbbox((0, 0), text, font=fnt)
    return box[2] - box[0], box[3] - box[1]


def label(
    draw: ImageDraw.ImageDraw,
    xy: tuple[int, int],
    text: str,
    fnt: ImageFont.FreeTypeFont,
    color: tuple[int, int, int] = INK,
) -> None:
    draw.text(xy, text, font=fnt, fill=color)


def demo_banner(draw: ImageDraw.ImageDraw, width: int, y: int = 12) -> None:
    fnt = font(INTER, 14)
    text = "ДЕМОНСТРАЦИОННЫЕ ДАННЫЕ · REDESIGN-11"
    tw, th = text_size(draw, text, fnt)
    draw.rounded_rectangle(
        (width - tw - 34, y, width - 16, y + th + 14),
        radius=8,
        fill=(251, 233, 231),
    )
    draw.text((width - tw - 25, y + 5), text, font=fnt, fill=(179, 38, 30))


def contact_sheet() -> None:
    cols = 3
    thumb_w = 228
    thumb_h = round(thumb_w * 1688 / 780)
    pad = 18
    label_h = 30
    header_h = 54
    top = 146
    width = pad + cols * (thumb_w + pad)
    row_h = thumb_h + label_h + pad
    height = top + len(STATE_LABELS) * row_h + 40
    sheet = Image.new("RGB", (width, height), CANVAS)
    draw = ImageDraw.Draw(sheet)
    title_font = font(MANROPE, 26)
    sub_font = font(INTER, 14)
    concept_font = font(MANROPE, 17)
    label_font = font(INTER, 13)
    label(draw, (pad, 22), "CardFlow · завершение сессии", title_font, INK)
    label(draw, (pad, 56), "24 состояния: 3 концепции × 8 сценариев", sub_font, MUTED)
    demo_banner(draw, width, 18)

    for index, (concept, name) in enumerate(CONCEPTS.items()):
        x = pad + index * (thumb_w + pad)
        draw.rounded_rectangle(
            (x, top - header_h + 4, x + thumb_w, top - 12),
            radius=10,
            fill=(255, 255, 255),
            outline=BORDER,
        )
        name_w, _ = text_size(draw, name, concept_font)
        label(draw, (x + (thumb_w - name_w) // 2, top - header_h + 17), name, concept_font, INK)

    for row, (state, state_label) in enumerate(STATE_LABELS.items()):
        y = top + row * row_h
        for col, concept in enumerate(CONCEPTS):
            x = pad + col * (thumb_w + pad)
            image_path = STATES / f"{concept}_{state}.png"
            image = Image.open(image_path).convert("RGB")
            image = image.resize((thumb_w, thumb_h), Image.LANCZOS)
            sheet.paste(image, (x, y))
            draw.rounded_rectangle(
                (x, y, x + thumb_w, y + thumb_h),
                radius=12,
                outline=BORDER,
            )
            label(draw, (x + 2, y + thumb_h + 7), state_label, label_font, MUTED)
    sheet.save(OUT / "contact_sheet.png", optimize=True)
    print("contact_sheet.png", sheet.size)


def comparison_sheet() -> None:
    items = [
        ("Сейчас · классика", CURRENT / "classic_completed_390x844_demo.png"),
        ("A · Calm Achievement", STATES / "A_standard.png"),
        ("B · Progress Summary", STATES / "B_standard.png"),
        ("C · Motivational Finish", STATES / "C_standard.png"),
    ]
    thumb_w = 300
    thumb_h = round(thumb_w * 1688 / 780)
    pad = 18
    width = pad + len(items) * (thumb_w + pad)
    height = 130 + thumb_h
    sheet = Image.new("RGB", (width, height), CANVAS)
    draw = ImageDraw.Draw(sheet)
    title_font = font(MANROPE, 24)
    sub_font = font(INTER, 13)
    cell_font = font(MANROPE, 14)
    label(draw, (pad, 20), "Текущий экран и три концепции", title_font, INK)
    label(
        draw,
        (pad, 54),
        "390 × 844 · одинаковые демонстрационные данные; текущий экран — реальный Flutter-рендер.",
        sub_font,
        MUTED,
    )
    demo_banner(draw, width, 18)
    for index, (name, path) in enumerate(items):
        x = pad + index * (thumb_w + pad)
        image = Image.open(path).convert("RGB").resize((thumb_w, thumb_h), Image.LANCZOS)
        sheet.paste(image, (x, 94))
        draw.rounded_rectangle((x, 94, x + thumb_w, 94 + thumb_h), radius=14, outline=BORDER)
        name_w, _ = text_size(draw, name, cell_font)
        label(draw, (x + max(0, (thumb_w - name_w) // 2), 66), name, cell_font, INK)
    sheet.save(OUT / "comparison.png", optimize=True)
    print("comparison.png", sheet.size)


def adaptive_sheet() -> None:
    variants = (
        ("360 × 800", "360x800"),
        ("390 × 844", "390x844"),
        ("430 × 932", "430x932"),
        ("130 %", "390x844_text130"),
        ("150 %", "390x844_text150"),
        ("360 / 150 %", "360x800_text150"),
    )
    thumb_w = 172
    thumb_h = round(thumb_w * 844 / 390)
    pad = 14
    width = pad + len(variants) * (thumb_w + pad)
    height = 250 + len(CONCEPTS) * (thumb_h + 40)
    sheet = Image.new("RGB", (width, height), CANVAS)
    draw = ImageDraw.Draw(sheet)
    title_font = font(MANROPE, 24)
    sub_font = font(INTER, 12)
    label(draw, (pad, 20), "Адаптивность концепций", title_font, INK)
    label(draw, (pad, 52), "Один и тот же состав, разные окна и системный кегль", sub_font, MUTED)
    demo_banner(draw, width, 18)
    for index, (name, key) in enumerate(variants):
        x = pad + index * (thumb_w + pad)
        name_w, _ = text_size(draw, name, sub_font)
        label(draw, (x + max(0, (thumb_w - name_w) // 2), 84), name, sub_font, MUTED)
    for r, concept in enumerate(CONCEPTS):
        y = 112 + r * (thumb_h + 40)
        concept_font = font(MANROPE, 15)
        label(draw, (pad, y), CONCEPTS[concept], concept_font, INK)
        for c, (_, key) in enumerate(variants):
            x = pad + c * (thumb_w + pad)
            path = ADAPTIVE / f"{concept}_{key}.png"
            if not path.exists():
                continue
            image = Image.open(path).convert("RGB")
            image = image.resize((thumb_w, thumb_h), Image.LANCZOS)
            sheet.paste(image, (x, y + 26))
            draw.rounded_rectangle(
                (x, y + 26, x + thumb_w, y + 26 + thumb_h),
                radius=10,
                outline=BORDER,
            )
    sheet.save(OUT / "adaptive_sheet.png", optimize=True)
    print("adaptive_sheet.png", sheet.size)


def current_sheet() -> None:
    items = (
        ("Классика · 390", "classic_completed_390x844_demo.png"),
        ("Низкая успешность · 25 %", "classic_completed_low_390x844_demo.png"),
        ("Высокая успешность · 94 %", "classic_completed_high_390x844_demo.png"),
        ("Мало карточек · 2", "classic_completed_small_390x844_demo.png"),
        ("Time-up · 7/20", "classic_timeup_390x844_demo.png"),
        ("Классика · 360 × 800", "classic_completed_360x800_demo.png"),
        ("Классика · 430 × 932", "classic_completed_430x932_demo.png"),
        ("Классика · 130 %", "classic_completed_390x844_text130_demo.png"),
        ("Классика · 150 %", "classic_completed_390x844_text150_demo.png"),
        ("Тренировка", "practice_completed_390x844.png"),
        ("Лента · конец", "feed_end_390x844.png"),
        ("Лента · time-up", "feed_timeup_390x844.png"),
        ("Пустая сессия", "classic_empty_390x844.png"),
        ("Досрочный выход", "classic_exit_dialog_390x844.png"),
    )
    cols = 4
    thumb_w = 202
    thumb_h = round(thumb_w * 1688 / 780)
    pad = 14
    label_h = 28
    header_h = 92
    rows = (len(items) + cols - 1) // cols
    width = pad + cols * (thumb_w + pad)
    height = header_h + rows * (thumb_h + label_h + pad) + 20
    sheet = Image.new("RGB", (width, height), CANVAS)
    draw = ImageDraw.Draw(sheet)
    title_font = font(MANROPE, 24)
    sub_font = font(INTER, 12)
    label_font = font(INTER, 12)
    label(draw, (pad, 20), "Текущее завершение сессии в CardFlow", title_font, INK)
    label(
        draw,
        (pad, 52),
        "Реальные Flutter-рендеры; числа в кадрах demo — демонстрационные.",
        sub_font,
        MUTED,
    )
    demo_banner(draw, width, 16)
    for index, (name, filename) in enumerate(items):
        row, col = divmod(index, cols)
        x = pad + col * (thumb_w + pad)
        y = header_h + row * (thumb_h + label_h + pad)
        path = CURRENT / filename
        if not path.exists():
            continue
        image = Image.open(path).convert("RGB").resize((thumb_w, thumb_h), Image.LANCZOS)
        sheet.paste(image, (x, y))
        draw.rounded_rectangle((x, y, x + thumb_w, y + thumb_h), radius=10, outline=BORDER)
        label(draw, (x + 1, y + thumb_h + 6), name, label_font, MUTED)
    sheet.save(CURRENT / "contact_sheet.png", optimize=True)
    print("current/contact_sheet.png", sheet.size)


if __name__ == "__main__":
    contact_sheet()
    comparison_sheet()
    adaptive_sheet()
    current_sheet()
