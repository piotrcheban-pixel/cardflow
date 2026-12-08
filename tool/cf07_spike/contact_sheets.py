"""CF-07 spike: контактные листы для отчёта.

    python tool/cf07_spike/contact_sheets.py

Собирает обзорные листы из PNG в `Redesign/audit/final/cf07/screenshots/`.
Подписи — латиницей (шрифт PIL по умолчанию без кириллицы).
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
CF07 = ROOT / "Redesign" / "audit" / "final" / "cf07"
SHOTS = CF07 / "screenshots"
OUT = CF07 / "contact_sheets"
OUT.mkdir(parents=True, exist_ok=True)

CELL_W = 300
PAD = 10
CAPTION = 22


def _cell(path: Path, width: int = CELL_W) -> Image.Image:
    image = Image.open(path).convert("RGB")
    ratio = width / image.width
    height = max(1, int(image.height * ratio))
    scaled = image.resize((width, height), Image.LANCZOS)
    canvas = Image.new("RGB", (width, height + CAPTION), (255, 255, 255))
    canvas.paste(scaled, (0, CAPTION))
    draw = ImageDraw.Draw(canvas)
    draw.text((4, 5), path.stem, fill=(60, 60, 60))
    draw.rectangle([0, 0, width - 1, canvas.height - 1], outline=(210, 210, 210))
    return canvas


def grid(cells: list[Image.Image], columns: int, name: str) -> None:
    if not cells:
        return
    cell_w = max(cell.width for cell in cells)
    cell_h = max(cell.height for cell in cells)
    rows = (len(cells) + columns - 1) // columns
    sheet = Image.new(
        "RGB",
        (columns * (cell_w + PAD) + PAD, rows * (cell_h + PAD) + PAD),
        (245, 245, 245),
    )
    for index, cell in enumerate(cells):
        column = index % columns
        row = index // columns
        sheet.paste(
            cell,
            (PAD + column * (cell_w + PAD), PAD + row * (cell_h + PAD)),
        )
    target = OUT / f"{name}.png"
    sheet.save(target)
    print(f"saved {target} ({sheet.width}x{sheet.height})")


def main() -> None:
    # 1. Матрица «длинное слово»: ширины × масштабы.
    cells = []
    for scale in (100, 130, 150):
        for width in (320, 360, 390, 430, 800):
            path = SHOTS / "compare" / f"word_w{width}_s{scale}.png"
            if path.exists():
                cells.append(_cell(path))
    grid(cells, 5, "word_matrix")

    # 2. Шрифты.
    cells = []
    for family in ("manrope", "inter", "opendyslexic"):
        for scale in (100, 150):
            path = SHOTS / "fonts" / f"{family}_s{scale}.png"
            if path.exists():
                cells.append(_cell(path))
    grid(cells, 2, "fonts")

    # 3. Типы содержимого 390@100.
    cells = []
    for item in (
        "plain",
        "long-word",
        "long-words",
        "mixed-latin",
        "numbers-units",
        "existing-hyphens",
        "urls",
        "mixed",
        "long-question",
        "long-answer",
        "emphasis",
        "latex",
        "cloze",
    ):
        path = SHOTS / "content" / f"{item}_390_100.png"
        if path.exists():
            cells.append(_cell(path))
    grid(cells, 4, "content_390_100")

    # 4. Типы содержимого 360@150.
    cells = []
    for item in (
        "plain",
        "long-word",
        "long-words",
        "mixed-latin",
        "numbers-units",
        "existing-hyphens",
        "urls",
        "mixed",
        "long-question",
        "long-answer",
        "emphasis",
        "latex",
        "cloze",
    ):
        path = SHOTS / "content" / f"{item}_360_150.png"
        if path.exists():
            cells.append(_cell(path))
    grid(cells, 4, "content_360_150")

    # 5. Реальные карточки Classic.
    cells = []
    for name in (
        "classic_390_100_question",
        "classic_390_100_answer",
        "classic_360_150_question",
        "classic_360_150_answer",
    ):
        path = SHOTS / "real" / f"{name}.png"
        if path.exists():
            cells.append(_cell(path, 220))
    grid(cells, 4, "real_classic")


if __name__ == "__main__":
    main()
