"""Контактные листы аудита REDESIGN-14 (audit-only, вне продукта).

Запуск:
  python tool/audit14/contact_sheets.py
"""

from __future__ import annotations

import os
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
SHOTS = ROOT / "Redesign" / "audit" / "final" / "screenshots"
OUT = SHOTS / "contact_sheets"

CELL_W = 340
PAD = 16
LABEL_H = 26
BG = (248, 248, 246)
FG = (32, 36, 44)

SHEETS: dict[str, list[str]] = {
    "01_home": [
        "home/home_360x800_5decks.png",
        "home/home_390x844_5decks.png",
        "home/home_430x932_5decks.png",
        "home/home_800x600_5decks.png",
        "home/home_1280x800_5decks.png",
        "home/home_1536x1152_5decks.png",
        "home/home_390x844_empty.png",
        "home/home_390x844_loading.png",
        "home/home_390x844_error.png",
        "home/home_390x844_text130.png",
        "home/home_390x844_text150.png",
        "home/home_360x800_text150.png",
        "home/home_390x844_dark.png",
        "home/home_390x844_search.png",
        "home/home_390x844_filter_due.png",
        "home/home_390x844_list.png",
        "home/home_390x844_actions_sheet.png",
        "home/home_390x844_deck_menu.png",
        "home/deck_390x844.png",
        "home/deck_1280x800.png",
        "home/deck_390x844_text150.png",
        "home/card_form_390x844.png",
        "home/card_form_390x844_text150.png",
        "home/archive_390x844.png",
        "home/archive_390x844_empty.png",
    ],
    "02_generation_import": [
        "generation/generation_390x844_initial.png",
        "generation/generation_390x844_not_configured.png",
        "generation/generation_390x844_document.png",
        "generation/generation_390x844_progress.png",
        "generation/generation_390x844_error.png",
        "generation/generation_1280x800_initial.png",
        "generation/generation_preview_390x844.png",
        "generation/generation_preview_800x600.png",
        "generation/generation_preview_1280x800.png",
        "generation/generation_preview_360x800_text130.png",
        "generation/generation_preview_360x800_text150.png",
    ],
    "03_classic": [
        "classic/classic_390x844_question.png",
        "classic/classic_390x844_answer.png",
        "classic/classic_360x800_text150_question.png",
        "classic/classic_360x800_text150_answer.png",
        "classic/classic_390x844_image_question.png",
        "classic/classic_390x844_image_answer.png",
        "classic/classic_390x844_formula_answer.png",
        "classic/classic_390x844_cloze_answer.png",
        "classic/classic_1280x800_answer.png",
        "classic/classic_390x844_exit_dialog.png",
        "classic/classic_390x844_why_sheet.png",
    ],
    "04_feed": [
        "feed/feed_390x844_question.png",
        "feed/feed_390x844_answer.png",
        "feed/feed_390x844_image.png",
        "feed/feed_360x800_text150.png",
        "feed/feed_1280x800.png",
        "feed/feed_390x844_empty.png",
        "feed/feed_390x844_reader_sheet.png",
    ],
    "05_practice": [
        "practice/practice_390x844_question.png",
        "practice/practice_390x844_answer.png",
        "practice/practice_360x800_text150_answer.png",
    ],
    "06_study_modes": [
        "study_modes/test_390x844_question.png",
        "study_modes/test_390x844_answered.png",
        "study_modes/test_800x600_results.png",
        "study_modes/test_360x800_text150.png",
        "study_modes/typing_390x844_question.png",
        "study_modes/typing_390x844_answered.png",
        "study_modes/true_false_390x844_answered.png",
        "study_modes/match_390x844_question.png",
        "study_modes/match_390x844_selected.png",
    ],
    "07_completion": [
        "completion/completion_classic_390x844.png",
        "completion/completion_classic_timeup_390x844.png",
        "completion/completion_practice_390x844.png",
        "completion/completion_feed_end_390x844.png",
        "completion/completion_feed_timeup_390x844.png",
        "completion/completion_classic_empty_390x844.png",
        "completion/completion_empty_daily_limit_390x844.png",
    ],
    "08_settings_statistics": [
        "settings/settings_390x844_top.png",
        "settings/settings_390x844_learning.png",
        "settings/settings_390x844_appearance.png",
        "settings/settings_390x844_accessibility.png",
        "settings/settings_390x844_about.png",
        "settings/settings_390x844_text150.png",
        "settings/settings_1280x800.png",
        "settings/generation_settings_390x844.png",
        "settings/generation_settings_1280x800.png",
        "settings/statistics_390x844.png",
        "settings/statistics_390x844_text150.png",
        "settings/statistics_390x844_empty.png",
        "settings/statistics_1280x800.png",
    ],
    "09_dialogs": [
        "dialogs/dialog_create_deck_390x844.png",
        "dialogs/dialog_rename_deck_390x844.png",
        "dialogs/dialog_delete_deck_390x844.png",
        "dialogs/sheet_deck_modes_390x844.png",
        "dialogs/sheet_deck_overflow_390x844.png",
        "dialogs/unknown_route_390x844.png",
    ],
}


def load_font(size: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for name in ("segoeui.ttf", "arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def build(name: str, rels: list[str]) -> None:
    entries: list[tuple[Image.Image, str]] = []
    for rel in rels:
        path = SHOTS / rel
        if not path.exists():
            print(f"skip missing: {rel}")
            continue
        image = Image.open(path).convert("RGB")
        ratio = CELL_W / image.width
        image = image.resize((CELL_W, max(1, int(image.height * ratio))), Image.LANCZOS)
        entries.append((image, Path(rel).stem))
    if not entries:
        return
    cols = 4
    rows = (len(entries) + cols - 1) // cols
    cell_heights = [PAD + LABEL_H + e[0].height + PAD for e in entries]
    row_heights = [
        max(cell_heights[r * cols : (r + 1) * cols], default=PAD * 2 + LABEL_H)
        for r in range(rows)
    ]
    width = cols * (CELL_W + PAD) + PAD
    height = sum(row_heights) + PAD
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    font = load_font(12)
    y = PAD
    for row in range(rows):
        x = PAD
        for col in range(cols):
            index = row * cols + col
            if index >= len(entries):
                break
            image, label = entries[index]
            draw.text((x, y), label[:52], fill=FG, font=font)
            sheet.paste(image, (x, y + LABEL_H))
            x += CELL_W + PAD
        y += row_heights[row]
    OUT.mkdir(parents=True, exist_ok=True)
    target = OUT / f"{name}.png"
    sheet.save(target, optimize=True)
    print(f"{target.relative_to(ROOT)}  {sheet.width}x{sheet.height}")


def main() -> None:
    for name, rels in SHEETS.items():
        build(name, rels)


if __name__ == "__main__":
    main()
