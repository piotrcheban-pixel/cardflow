"""REDESIGN-27: контактные листы «до/после» и матрица вьюпортов.

    python tool/redesign27/make_sheets.py

Собирает:
* `contact_sheet_r27_matrix_before.png` / `..._after.png` — 5 вьюпортов × 3 масштаба;
* `contact_sheet_r27_before_after.png` — мобильный 100/150 % и desktop 100 %;
* `contact_sheet_r27_badges_zoom.png` — крупные фрагменты счётчиков (до/после).
"""

from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))

from badge_metrics import (  # noqa: E402
    badges_in_band,
    blue_mask,
    row_groups,
)

ROOT = Path(__file__).resolve().parents[2]
SHOTS = ROOT / "Redesign" / "audit" / "final" / "home" / "r27"

MOBILE = [("320x720", 320), ("360x800", 360), ("390x844", 390), ("430x932", 430)]
DESKTOP = [("1280x800", 1280)]
SCALES = [100, 130, 150]

BG = (255, 255, 255)
INK = (37, 42, 53)
MUTED = (100, 107, 120)
ACCENT = (49, 93, 235)
BORDER = (223, 224, 228)
RED = (178, 60, 40)
GREEN = (12, 113, 87)


def font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    candidates = (
        ["C:/Windows/Fonts/segoeuib.ttf", "C:/Windows/Fonts/arialbd.ttf", "DejaVuSans-Bold.ttf"]
        if bold
        else ["C:/Windows/Fonts/segoeui.ttf", "C:/Windows/Fonts/arial.ttf", "DejaVuSans.ttf"]
    )
    for path in candidates:
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def text(
    draw: ImageDraw.ImageDraw,
    xy: tuple[int, int],
    value: str,
    *,
    bold: bool = False,
    color: tuple[int, int, int] = INK,
    size: int = 22,
) -> None:
    draw.text(xy, value, fill=color, font=font(size, bold))


def detect(image: Image.Image) -> tuple[int, int, list[dict[str, float]]]:
    a = np.array(image.convert("RGB"))
    dpr = 2 if image.width < 1200 else 1
    band_min, band_max = (60, 76) if dpr == 2 else (28, 40)
    blue = blue_mask(a)
    found: list[tuple[int, int, list[dict[str, float]]]] = []
    for top, bottom in row_groups(np.where(blue.sum(axis=1) > 20)[0]):
        if not (band_min <= bottom - top + 1 <= band_max):
            continue
        badges = badges_in_band(a[top : bottom + 1])
        if len(badges) < 2:
            continue
        largest = max(b["w"] * b["h"] for b in badges)
        badges = [b for b in badges if b["w"] * b["h"] >= largest * 0.4]
        for badge in badges:
            badge["y"] += top
        found.append((int(top), int(bottom), badges))
    if not found:
        raise RuntimeError(f"filter band not found: {image}")
    return max(found, key=lambda item: len(item[2]))


def load(path: Path) -> Image.Image:
    return Image.open(path).convert("RGB")


def band_crop(path: Path, *, pad: int = 12, width: int | None = None) -> Image.Image:
    image = load(path)
    top, bottom, _ = detect(image)
    left = 240 if image.width >= 1200 else 0
    crop = image.crop(
        (left, max(0, top - pad), image.width, min(image.height, bottom + pad))
    )
    if width is None:
        return crop
    ratio = width / crop.width
    return crop.resize(
        (width, max(1, round(crop.height * ratio))),
        Image.Resampling.LANCZOS,
    )


def badge_tile(path: Path, index: int, *, size: int = 240) -> Image.Image:
    image = load(path)
    _, _, badges = detect(image)
    badge = badges[index]
    dpr = 2 if image.width < 1200 else 1
    side = max(badge["w"], badge["h"]) + 12 * dpr
    cx, cy = badge["x"], badge["y"]
    crop = image.crop(
        (
            round(cx - side / 2),
            round(cy - side / 2),
            round(cx + side / 2),
            round(cy + side / 2),
        )
    )
    ratio = size / max(crop.width, crop.height)
    crop = crop.resize(
        (max(1, round(crop.width * ratio)), max(1, round(crop.height * ratio))),
        Image.Resampling.LANCZOS,
    )
    canvas = Image.new("RGB", (size, size), BG)
    canvas.paste(crop, ((size - crop.width) // 2, (size - crop.height) // 2))
    return canvas


def matrix_sheet(phase: str, out: Path) -> None:
    pad = 24
    cell_w = 620
    title_h = 124
    row_label_w = 136
    head_h = 42
    blocks: list[tuple[str, list[Image.Image]]] = []
    for name, _ in MOBILE + DESKTOP:
        crops = [
            band_crop(SHOTS / phase / f"home_{name}_text{scale}.png", width=cell_w)
            for scale in SCALES
        ]
        blocks.append((name, crops))
    total_w = row_label_w + len(SCALES) * (cell_w + pad) + pad
    total_h = title_h + sum(head_h + max(c.height for c in crops) + pad for _, crops in blocks) + pad
    sheet = Image.new("RGB", (total_w, total_h), BG)
    draw = ImageDraw.Draw(sheet)
    text(draw, (pad, 22), f"REDESIGN-27 · фильтры, {phase}", bold=True, size=34)
    text(draw, (pad, 68), "5 вьюпортов × 100 / 130 / 150 % · реальные Flutter-рендеры", color=MUTED, size=19)

    x0 = row_label_w
    for col, scale in enumerate(SCALES):
        text(draw, (x0 + col * (cell_w + pad), title_h - 8), f"{scale} %", bold=True, size=22, color=ACCENT)

    y = title_h + 16
    for name, crops in blocks:
        text(draw, (pad, y + 10), name, bold=True, size=21)
        row_h = max(c.height for c in crops)
        for col, crop in enumerate(crops):
            x = x0 + col * (cell_w + pad)
            sheet.paste(crop, (x, y))
            draw.rectangle((x, y, x + crop.width - 1, y + crop.height - 1), outline=BORDER)
        y += row_h + head_h
    sheet.save(out)
    print("saved", out, sheet.size)


def compare_sheet(out: Path) -> None:
    pad = 26
    width = 860
    cases = [
        ("360x800", 100, "Мобильный · 360×800 · 100 %"),
        ("360x800", 150, "Мобильный · 360×800 · 150 %"),
        ("1280x800", 100, "Desktop · 1280×800 · 100 %"),
    ]
    rows: list[tuple[str, Image.Image, Image.Image]] = []
    for name, scale, title in cases:
        before = band_crop(SHOTS / "before" / f"home_{name}_text{scale}.png", width=width)
        after = band_crop(SHOTS / "after" / f"home_{name}_text{scale}.png", width=width)
        rows.append((title, before, after))
    head = 150
    row_label = 40
    total_w = pad * 2 + 2 * width + pad
    total_h = head + sum(row_label + max(b.height, a.height) + pad for _, b, a in rows) + pad
    sheet = Image.new("RGB", (total_w, total_h), BG)
    draw = ImageDraw.Draw(sheet)
    text(draw, (pad, 20), "REDESIGN-27 · счётчики фильтров: до и после", bold=True, size=34)
    text(
        draw,
        (pad, 66),
        "Было: овал 17,5 × 34 px, растянутый по высоте чипа. Стало: круг 24 × 24 px; диаметр растёт только под длинное число.",
        color=MUTED,
        size=18,
    )
    text(draw, (pad, head - 28), "ДО", bold=True, size=24, color=RED)
    text(draw, (pad + width + pad, head - 28), "ПОСЛЕ", bold=True, size=24, color=GREEN)
    y = head
    for title, before, after in rows:
        text(draw, (pad, y), title, bold=True, size=20)
        y += row_label
        for col, crop in enumerate((before, after)):
            x = pad + col * (width + pad)
            sheet.paste(crop, (x, y))
            draw.rectangle((x, y, x + crop.width - 1, y + crop.height - 1), outline=BORDER)
        y += max(before.height, after.height) + pad
    sheet.save(out)
    print("saved", out, sheet.size)


def zoom_sheet(out: Path) -> None:
    pad = 24
    tile = 240
    cases = [
        ("360x800", 100, "360×800 · 100 %"),
        ("360x800", 150, "360×800 · 150 %"),
        ("1280x800", 100, "1280×800 · 100 %"),
    ]
    title_h = 130
    head_h = 46
    total_w = pad * 2 + 3 * (2 * tile + pad) + 2 * (pad * 2)
    total_h = title_h + head_h + 3 * (tile + 34 + pad) + pad
    sheet = Image.new("RGB", (total_w, total_h), BG)
    draw = ImageDraw.Draw(sheet)
    text(draw, (pad, 20), "REDESIGN-27 · счётчики крупным планом", bold=True, size=34)
    text(
        draw,
        (pad, 66),
        "До: белый овал с borderRadius 999. После: BoxShape.circle, одинаковые width и height, число по центру.",
        color=MUTED,
        size=18,
    )

    for case_index, (name, scale, title) in enumerate(cases):
        x_case = pad + case_index * (2 * tile + pad + pad * 2)
        text(draw, (x_case, title_h - 10), title, bold=True, size=20)
        for col_index, (phase_label, phase) in enumerate((("ДО", "before"), ("ПОСЛЕ", "after"))):
            x = x_case + col_index * (tile + pad)
            text(draw, (x, title_h + 18), phase_label, bold=True, size=18, color=ACCENT if phase == "after" else RED)
            for row_index in range(2):
                tile_img = badge_tile(
                    SHOTS / phase / f"home_{name}_text{scale}.png",
                    row_index,
                    size=tile,
                )
                y = title_h + head_h + row_index * (tile + 34)
                sheet.paste(tile_img, (x, y))
                draw.rectangle((x, y, x + tile - 1, y + tile - 1), outline=BORDER)
                text(draw, (x + 8, y + tile + 4), f"бейдж {row_index + 1}", size=15, color=MUTED)
    sheet.save(out)
    print("saved", out, sheet.size)


def main() -> int:
    for phase in ("before", "after"):
        matrix_sheet(phase, SHOTS / f"contact_sheet_r27_matrix_{phase}.png")
    compare_sheet(SHOTS / "contact_sheet_r27_before_after.png")
    zoom_sheet(SHOTS / "contact_sheet_r27_badges_zoom.png")
    return 0


if __name__ == "__main__":
    sys.exit(main())
