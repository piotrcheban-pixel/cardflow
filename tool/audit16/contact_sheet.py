"""REDESIGN-16 WAVE 2: контактные листы «до/после» (audit-only).

Запуск:
  python tool/audit16/contact_sheet.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "Redesign" / "audit" / "fixes" / "wave2"

CELL_W = 300
PAD = 20
LABEL_H = 30
CAPTION_H = 26
BG = (247, 247, 245)
FG = (32, 36, 44)
MUTED = (100, 107, 120)
RED = (170, 40, 40)
GREEN = (20, 110, 70)

SCENARIOS: dict[str, list[tuple[str, str, str]]] = {
    "CF-04": [
        ("unknown_route_390x844", "unknown_route_390x844", "404, 390×844"),
        ("unknown_route_390x844", "unknown_route_360x800_text150", "404, 360×800, 150 %"),
    ],
    "CF-05": [
        ("settings_390x844_text100", "settings_390x844_text100", "Настройки, 390×844"),
        ("settings_390x844_text150", "settings_360x800_text150", "Настройки, 150 %"),
        ("settings_390x844_text150", "settings_390x844_text100_menu", "Все разделы (меню)"),
    ],
    "CF-06": [
        ("deck_390x844_text150", "deck_390x844_text150", "Колода, 390×844, 150 %"),
        ("deck_390x844_text150", "deck_360x800_text150", "Колода, 360×800, 150 %"),
    ],
    "CF-08": [
        ("generation_390x844_document", "generation_390x844_document", "Генерация + файл, 390"),
        (
            "generation_390x844_document",
            "generation_360x800_text150_document",
            "Генерация + файл, 360/150",
        ),
    ],
    "CF-09": [
        (
            "preview_390x844_text100_type",
            "preview_390x844_text100_type",
            "Тип карточки, 390×844",
        ),
    ],
    "CF-10": [
        (
            "preview_390x844_text100_header",
            "preview_390x844_text100_header",
            "Заголовок, 390×844",
        ),
        (
            "preview_360x800_text150_image",
            "preview_360x800_text150_image",
            "«Изображение 1», 360×150",
        ),
        (
            "preview_360x800_text150_image",
            "preview_360x800_text150_auto_images",
            "Баннер авто-изображений",
        ),
    ],
    "CF-11": [
        (
            "statistics_390x844_text150",
            "statistics_390x844_text150",
            "KPI, 390×844, 150 %",
        ),
        (
            "statistics_390x844_text150",
            "statistics_360x800_text150",
            "KPI, 360×800, 150 %",
        ),
    ],
    "CF-12": [
        (
            "statistics_heatmap_390x844",
            "statistics_heatmap_390x844",
            "Heatmap, подписи месяцев",
        ),
    ],
    "CF-13": [
        ("archive_390x844_text100", "archive_390x844_text100", "Архив, 390×844"),
        ("archive_390x844_text100", "archive_390x844_text150", "Архив, 390×844, 150 %"),
    ],
    "CF-14": [
        ("feed_answer_fits_390x844", "feed_answer_fits_390x844", "Текст помещается"),
        (
            "feed_answer_fits_390x844",
            "feed_answer_overflow_390x844",
            "Текст не помещается — ссылка",
        ),
    ],
    "CF-15": [
        ("deck_modes_390x844", "deck_modes_390x844", "Лист режимов, 390×844"),
    ],
    "CF-18": [
        ("study_results_800x600", "study_results_800x600", "Итоги, 800×600"),
        ("study_results_800x600", "study_results_360x800_text150", "Итоги, 360/150"),
    ],
    "CF-21": [
        ("generation_390x800_bottom", "generation_390x800_bottom", "Генерация, низ формы"),
    ],
}

CF_TITLES = {
    "CF-04": "CF-04 · русская страница неизвестного маршрута",
    "CF-05": "CF-05 · навигация настроек: все разделы очевидны",
    "CF-06": "CF-06 · «Прогресс изучения» не рассыпается по слогам",
    "CF-08": "CF-08 · заголовок секции с прикреплённым файлом",
    "CF-09": "CF-09 · тип карточки не сокращается",
    "CF-10": "CF-10 · заголовок, «Изображение 1» и баннер",
    "CF-11": "CF-11 · KPI не рвут слова на 150 %",
    "CF-12": "CF-12 · подписи месяцев heatmap не обрезаны",
    "CF-13": "CF-13 · полная дата архивации",
    "CF-14": "CF-14 · «Читать целиком» только при переполнении",
    "CF-15": "CF-15 · описание Classic без «прогноза интервала»",
    "CF-18": "CF-18 · действия итогов закреплены снизу",
    "CF-21": "CF-21 · контент не уходит под панель генерации",
}

MAIN_CASE = {
    "CF-04": ("unknown_route_390x844", "unknown_route_390x844", "404, 390"),
    "CF-05": (
        "settings_390x844_text100",
        "settings_390x844_text100_menu",
        "настройки: меню",
    ),
    "CF-06": ("deck_390x844_text150", "deck_390x844_text150", "колода, 150 %"),
    "CF-08": (
        "generation_390x844_document",
        "generation_390x844_document",
        "генерация + файл",
    ),
    "CF-09": (
        "preview_390x844_text100_type",
        "preview_390x844_text100_type",
        "тип карточки",
    ),
    "CF-10": (
        "preview_360x800_text150_image",
        "preview_360x800_text150_image",
        "«Изображение 1»",
    ),
    "CF-11": (
        "statistics_390x844_text150",
        "statistics_390x844_text150",
        "KPI, 150 %",
    ),
    "CF-12": (
        "statistics_heatmap_390x844",
        "statistics_heatmap_390x844",
        "heatmap",
    ),
    "CF-13": ("archive_390x844_text100", "archive_390x844_text100", "архив"),
    "CF-14": (
        "feed_answer_fits_390x844",
        "feed_answer_fits_390x844",
        "лента: текст помещается",
    ),
    "CF-15": ("deck_modes_390x844", "deck_modes_390x844", "лист режимов"),
    "CF-18": ("study_results_800x600", "study_results_800x600", "итоги, 800×600"),
    "CF-21": (
        "generation_390x800_bottom",
        "generation_390x800_bottom",
        "низ формы генерации",
    ),
}


def load_font(size: int):
    for name in ("segoeui.ttf", "arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def load(path: Path, width: int) -> Image.Image:
    image = Image.open(path).convert("RGB")
    ratio = width / image.width
    return image.resize((width, max(1, round(image.height * ratio))))


def pair_image(cf: str, before: str, after: str, caption: str) -> Image.Image:
    before_path = BASE / cf / "before" / f"{before}.png"
    after_path = BASE / cf / "after" / f"{after}.png"
    images = []
    for path in (before_path, after_path):
        images.append(load(path, CELL_W) if path.exists() else None)
    height = max(img.height for img in images if img is not None) if any(images) else 200
    width = CELL_W * 2 + PAD * 3
    sheet = Image.new("RGB", (width, LABEL_H + height + CAPTION_H), BG)
    draw = ImageDraw.Draw(sheet)
    label_font = load_font(14)
    caption_font = load_font(13)
    draw.text((PAD, 6), "До", font=label_font, fill=RED)
    draw.text((PAD * 2 + CELL_W, 6), "После", font=label_font, fill=GREEN)
    for index, image in enumerate(images):
        if image is None:
            continue
        sheet.paste(image, (PAD + index * (CELL_W + PAD), LABEL_H))
    draw.text((PAD, LABEL_H + height + 4), caption, font=caption_font, fill=MUTED)
    return sheet


def build_cf(cf: str) -> Path:
    pairs = SCENARIOS[cf]
    sheets = [pair_image(cf, b, a, cap) for b, a, cap in pairs]
    title_font = load_font(24)
    width = max(sheet.width for sheet in sheets)
    height = sum(sheet.height for sheet in sheets) + 60 + PAD * len(sheets)
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    draw.text((PAD, 16), CF_TITLES[cf], font=title_font, fill=FG)
    y = 60
    for item in sheets:
        sheet.paste(item, (0, y))
        y += item.height + PAD
    path = BASE / cf / "contact_sheet.png"
    sheet.save(path)
    return path


def build_main() -> Path:
    cells = []
    for cf in SCENARIOS:
        before, after, caption = MAIN_CASE[cf]
        cell = pair_image(cf, before, after, f"{cf} · {caption}")
        cells.append(cell)
    title_font = load_font(26)
    width = max(cell.width for cell in cells)
    column_height = sum(cell.height for cell in cells) + PAD * len(cells) + 60
    sheet = Image.new("RGB", (width, column_height), BG)
    draw = ImageDraw.Draw(sheet)
    draw.text((PAD, 16), "REDESIGN-16 · Wave 2 — до/после", font=title_font, fill=FG)
    y = 60
    for cell in cells:
        sheet.paste(cell, (0, y))
        y += cell.height + PAD
    path = BASE / "contact_sheet.png"
    sheet.save(path)
    return path


def main() -> None:
    for cf in SCENARIOS:
        print(build_cf(cf))
    print(build_main())


if __name__ == "__main__":
    main()
