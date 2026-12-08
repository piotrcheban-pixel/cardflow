"""CF-07 spike: компактный контактный лист «длинное слово».

    python tool/cf07_spike/word_matrix.py

Из каждого `screenshots/compare/word_w*_s*.png` берутся панели «ИСХОДНО» и
«U+00AD + PAINTER» (между горизонтальными разделителями) и собираются в
сетку 5 ширин × 3 масштаба.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
CF07 = ROOT / "Redesign" / "audit" / "final" / "cf07"
SHOTS = CF07 / "screenshots"
OUT = CF07 / "contact_sheets"
OUT.mkdir(parents=True, exist_ok=True)

DIVIDER = (227, 230, 235)
CELL_W = 300
PAD = 8


def _divider_rows(image: Image.Image) -> list[int]:
    width, height = image.size
    rows: list[int] = []
    for y in range(height):
        hits = 0
        total = 0
        for x in range(0, width, 4):
            total += 1
            r, g, b = image.getpixel((x, y))
            if abs(r - DIVIDER[0]) < 8 and abs(g - DIVIDER[1]) < 8 and abs(b - DIVIDER[2]) < 8:
                hits += 1
        if total and hits / total > 0.6:
            rows.append(y)
    groups: list[list[int]] = []
    for y in rows:
        if groups and y - groups[-1][-1] <= 2:
            groups[-1].append(y)
        else:
            groups.append([y])
    return [group[len(group) // 2] for group in groups]


def _panels(path: Path) -> list[Image.Image]:
    image = Image.open(path).convert("RGB")
    height = image.height
    dividers = [y for y in _divider_rows(image) if y > 20]
    bounds = [0] + dividers + [height]
    panels: list[Image.Image] = []
    for index in range(len(bounds) - 1):
        top, bottom = bounds[index], bounds[index + 1]
        if bottom - top < 20:
            continue
        panels.append(image.crop((0, top, image.width, bottom)))
    return panels


def _cell(path: Path) -> Image.Image:
    panels = _panels(path)
    # panels[0] — заголовок + «ИСХОДНО», panels[1] — U+00AD без painter,
    # panels[2] — U+00AD + painter.
    baseline = panels[0] if panels else Image.new("RGB", (100, 100), "white")
    painter = panels[2] if len(panels) > 2 else baseline
    ratio = CELL_W / baseline.width
    baseline = baseline.resize((CELL_W, max(1, int(baseline.height * ratio))), Image.LANCZOS)
    painter = painter.resize((CELL_W, max(1, int(painter.height * ratio))), Image.LANCZOS)
    canvas = Image.new("RGB", (CELL_W, baseline.height + painter.height + 6), (255, 255, 255))
    canvas.paste(baseline, (0, 0))
    canvas.paste(painter, (0, baseline.height + 6))
    draw = ImageDraw.Draw(canvas)
    draw.line([(0, baseline.height + 2), (CELL_W, baseline.height + 2)], fill=(200, 200, 200))
    return canvas


def main() -> None:
    cells: list[Image.Image] = []
    for scale in (100, 130, 150):
        for width in (320, 360, 390, 430, 800):
            path = SHOTS / "compare" / f"word_w{width}_s{scale}.png"
            if path.exists():
                cells.append(_cell(path))
    cell_w = max(cell.width for cell in cells)
    cell_h = max(cell.height for cell in cells)
    columns = 5
    rows = (len(cells) + columns - 1) // columns
    sheet = Image.new(
        "RGB",
        (columns * (cell_w + PAD) + PAD, rows * (cell_h + PAD) + PAD),
        (245, 245, 245),
    )
    for index, cell in enumerate(cells):
        column = index % columns
        row = index // columns
        sheet.paste(cell, (PAD + column * (cell_w + PAD), PAD + row * (cell_h + PAD)))
    target = OUT / "word_matrix_compact.png"
    sheet.save(target)
    print(f"saved {target} ({sheet.width}x{sheet.height})")


if __name__ == "__main__":
    main()
