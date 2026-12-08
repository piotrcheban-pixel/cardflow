#!/usr/bin/env python3
"""Build contact sheets for REDESIGN-25 from exact Playwright renders."""
from __future__ import annotations

import pathlib
from PIL import Image, ImageDraw, ImageFont

ROOT = pathlib.Path(__file__).resolve().parents[1]
RENDERS = ROOT / "renders"
OUT = ROOT
FONT_REG = pathlib.Path(r"C:\Windows\Fonts\segoeui.ttf")
FONT_BOLD = pathlib.Path(r"C:\Windows\Fonts\segoeuib.ttf")
BG = (248, 247, 242)
INK = (37, 42, 53)
MUTED = (100, 107, 120)
ACCENT = (49, 93, 235)
MINT = (15, 138, 107)
LINE = (236, 235, 230)

CONCEPTS = {
    "A": ("A · Compact Library", ACCENT),
    "B": ("B · Study First", (12, 112, 87)),
    "C": ("C · Balanced Library", (36, 71, 196)),
}
STATES = {"0": "0 колод", "1": "1 колода", "5": "5 колод"}


def font(path: pathlib.Path, size: int) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(str(path), size)


def rounded_card(size: tuple[int, int], radius: int = 16) -> Image.Image:
    img = Image.new("RGBA", size, (255, 255, 255, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius=radius, fill=(255, 255, 255, 255))
    return img


def fit(img: Image.Image, box: tuple[int, int]) -> Image.Image:
    ratio = min(box[0] / img.width, box[1] / img.height)
    size = (max(1, int(img.width * ratio)), max(1, int(img.height * ratio)))
    return img.resize(size, Image.LANCZOS)


def paste_shot(canvas: Image.Image, path: pathlib.Path, box: tuple[int, int], xy: tuple[int, int]) -> None:
    shot = Image.open(path).convert("RGB")
    small = fit(shot, box)
    x, y = xy
    frame = rounded_card((small.width + 2, small.height + 2), 14)
    canvas.paste(frame, (x - 1, y - 1), frame)
    canvas.paste(small, (x, y))


def label(d: ImageDraw.ImageDraw, text: str, xy: tuple[int, int], size: int = 24,
          color: tuple[int, int, int] = INK, bold: bool = True) -> None:
    f = font(FONT_BOLD if bold else FONT_REG, size)
    d.text(xy, text, font=f, fill=color)


def sheet_mobile() -> pathlib.Path:
    cell_w, cell_h = 300, 667
    pad, gap = 28, 22
    label_h = 78
    W = pad * 2 + cell_w * 3 + gap * 2
    H = 92 + (cell_h + label_h) * 3 + gap * 2 + pad
    canvas = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(canvas)
    label(d, "CardFlow · REDESIGN-25 — мобильная главная 360×800", (pad, 26), 30)
    label(d, "Три концепции · три состояния · одинаковые данные", (pad, 62), 18, MUTED, False)
    top = 100
    for row, state in enumerate(("0", "1", "5")):
        y = top + row * (cell_h + label_h + gap)
        for col, concept in enumerate(("A", "B", "C")):
            x = pad + col * (cell_w + gap)
            name, color = CONCEPTS[concept]
            label(d, f"{name}", (x, y), 21, color)
            label(d, STATES[state], (x, y + 27), 16, MUTED, False)
            paste_shot(canvas, RENDERS / f"{concept}_mobile_{state}.png", (cell_w, cell_h), (x, y + 52))
    d.text((pad, H - 24), "360×800 logical · 2× PNG · source: source/home.html", font=font(FONT_REG, 15), fill=MUTED)
    path = OUT / "contact_sheet_mobile.png"
    canvas.save(path)
    return path


def sheet_desktop() -> pathlib.Path:
    cell_w, cell_h = 480, 300
    pad, gap = 28, 22
    label_h = 72
    W = pad * 2 + cell_w * 3 + gap * 2
    H = 92 + (cell_h + label_h) * 3 + gap * 2 + pad
    canvas = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(canvas)
    label(d, "CardFlow · REDESIGN-25 — desktop 1280×800", (pad, 26), 30)
    label(d, "Боковая навигация 240 px · контент 992 px · 2 колонки на 1280", (pad, 62), 18, MUTED, False)
    top = 100
    for row, state in enumerate(("0", "1", "5")):
        y = top + row * (cell_h + label_h + gap)
        for col, concept in enumerate(("A", "B", "C")):
            x = pad + col * (cell_w + gap)
            name, color = CONCEPTS[concept]
            label(d, f"{name}", (x, y), 21, color)
            label(d, STATES[state], (x, y + 26), 16, MUTED, False)
            paste_shot(canvas, RENDERS / f"{concept}_desktop_{state}.png", (cell_w, cell_h), (x, y + 48))
    d.text((pad, H - 24), "1280×800 logical · 1× PNG · source: source/home.html", font=font(FONT_REG, 15), fill=MUTED)
    path = OUT / "contact_sheet_desktop.png"
    canvas.save(path)
    return path


def sheet_five() -> pathlib.Path:
    pad, gap = 28, 22
    mob_w, mob_h = 300, 667
    desk_w, desk_h = 480, 300
    W = pad * 2 + desk_w * 3 + gap * 2
    col_h = 32 + mob_h + 18 + 30 + desk_h + 28
    H = 92 + col_h + pad
    canvas = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(canvas)
    label(d, "Пять колод — сравнение концепций", (pad, 26), 30)
    label(d, "Сверху 360×800, снизу 1280×800 · одинаковые данные из ТЗ", (pad, 62), 18, MUTED, False)
    top = 100
    for col, concept in enumerate(("A", "B", "C")):
        x = pad + col * (desk_w + gap)
        name, color = CONCEPTS[concept]
        label(d, name, (x, top), 24, color)
        label(d, "360×800", (x, top + 30), 16, MUTED, False)
        paste_shot(canvas, RENDERS / f"{concept}_mobile_5.png", (mob_w, mob_h), (x, top + 52))
        dy = top + 52 + mob_h + 26
        label(d, "1280×800", (x, dy), 16, MUTED, False)
        paste_shot(canvas, RENDERS / f"{concept}_desktop_5.png", (desk_w, desk_h), (x, dy + 24))
    path = OUT / "contact_sheet_five_decks.png"
    canvas.save(path)
    return path


def sheet_current_vs_new() -> pathlib.Path:
    pad, gap = 28, 22
    desk_w, desk_h = 560, 350
    mob_w, mob_h = 240, 533
    W = pad * 2 + desk_w * 2 + gap
    H = 100 + 22 + desk_h + 24 + 22 + mob_h + 34 + pad
    canvas = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(canvas)
    label(d, "До / после: текущая главная и концепция C", (pad, 24), 30)
    label(d, "Слева текущий Flutter-экран, справа C — Balanced Library; сверху 1280×800, снизу 360×800", (pad, 60), 17, MUTED, False)
    top = 100
    columns = [
        ("Сейчас", MUTED,
         ROOT.parents[2] / "audit/final/screenshots/home/home_1280x800_5decks.png",
         ROOT.parents[2] / "audit/final/screenshots/home/home_360x800_5decks.png"),
        ("C — Balanced Library", CONCEPTS["C"][1],
         RENDERS / "C_desktop_5.png", RENDERS / "C_mobile_5.png"),
    ]
    for i, (title, color, desktop, mobile) in enumerate(columns):
        x = pad + i * (desk_w + gap)
        label(d, f"{title} · 1280×800", (x, top), 19, color)
        paste_shot(canvas, desktop, (desk_w, desk_h), (x, top + 26))
        y2 = top + 26 + desk_h + 22
        label(d, f"{title} · 360×800", (x, y2), 19, color)
        paste_shot(canvas, mobile, (mob_w, mob_h), (x, y2 + 24))
    path = OUT / "contact_sheet_current_vs_new.png"
    canvas.save(path)
    return path


def sheet_adaptation() -> pathlib.Path:
    files = [
        ("C_320x720_5.png", "320×720 · 2 колонки метрик", 380, 300),
        ("C_mobile_5.png", "360×800 · эталон", 300, 667),
        ("C_390x844_5.png", "390×844", 320, 692),
        ("C_430x932_5.png", "430×932", 340, 736),
        ("C_800x600_5.png", "800×600 · рейка 72", 380, 285),
        ("C_1600x900_5.png", "1600×900 · 3 колонки", 380, 214),
        ("C_360x800_5_text130.png", "360×800 · 130 %", 300, 667),
        ("C_360x800_5_text150.png", "360×800 · 150 %", 300, 667),
    ]
    cols = 4
    cell_w, cell_h = 380, 300
    pad, gap = 28, 18
    W = pad * 2 + cols * cell_w + (cols - 1) * gap
    rows = 2
    H = 92 + rows * (cell_h + 44) + (rows - 1) * gap + pad
    canvas = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(canvas)
    label(d, "Адаптация: одна логика на всех размерах", (pad, 24), 30)
    label(d, "C — Balanced Library; 320/360/390/430/800/1600 и 130–150 % системного кегля", (pad, 60), 18, MUTED, False)
    for i, (file, label_text, _w, _h) in enumerate(files):
        row, col = divmod(i, cols)
        x = pad + col * (cell_w + gap)
        y = 100 + row * (cell_h + 44 + gap)
        label(d, label_text, (x, y), 19, INK)
        paste_shot(canvas, RENDERS / file, (cell_w, cell_h - 8), (x, y + 28))
    path = OUT / "contact_sheet_adaptation.png"
    canvas.save(path)
    return path


if __name__ == "__main__":
    for fn in (sheet_mobile, sheet_desktop, sheet_five, sheet_current_vs_new, sheet_adaptation):
        print(fn())
