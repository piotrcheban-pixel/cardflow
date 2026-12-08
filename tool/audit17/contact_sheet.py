"""REDESIGN-17 WAVE 3: контактные листы реальных Flutter-рендеров (audit-only).

Запуск:
  python tool/audit17/contact_sheet.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "Redesign" / "audit" / "fixes" / "wave3"
SHOTS = BASE / "screenshots"

CELL_W = 300
PAD = 18
LABEL_H = 26
CAPTION_H = 30
BG = (247, 247, 245)
FG = (32, 36, 44)
MUTED = (100, 107, 120)
RULE = (214, 214, 208)


def load_font(size: int):
    for name in ("segoeui.ttf", "arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def load(path: Path, width: int, crop_top: int | None = None) -> Image.Image | None:
    if not path.exists():
        return None
    image = Image.open(path).convert("RGB")
    if crop_top is not None:
        image = image.crop((0, 0, image.width, min(crop_top, image.height)))
    ratio = width / image.width
    return image.resize((width, max(1, round(image.height * ratio))))


def cell(mode: str, state: str, case: str, caption: str) -> tuple[Image.Image | None, str]:
    path = SHOTS / mode / state / f"{case}.png"
    return load(path, CELL_W), caption


def raw_cell(path: Path, caption: str) -> tuple[Image.Image | None, str]:
    return load(path, CELL_W), caption


def grid_sheet(
    title: str,
    cells: list[tuple[Image.Image | None, str]],
    columns: int,
    path: Path,
    cell_width: int = CELL_W,
) -> Path:
    rows = (len(cells) + columns - 1) // columns
    cell_w = cell_width
    cell_h = 0
    for image, _ in cells:
        if image is not None:
            cell_h = max(cell_h, image.height)
    cell_h = max(cell_h, 240)
    width = PAD + columns * (cell_w + PAD)
    height = 64 + rows * (LABEL_H + cell_h + CAPTION_H + PAD)
    sheet = Image.new("RGB", (width, height), BG)
    draw = ImageDraw.Draw(sheet)
    draw.text((PAD, 16), title, font=load_font(24), fill=FG)
    for index, (image, caption) in enumerate(cells):
        row = index // columns
        col = index % columns
        x = PAD + col * (cell_w + PAD)
        y = 64 + row * (LABEL_H + cell_h + CAPTION_H + PAD)
        draw.rectangle(
            (x, y, x + cell_w, y + LABEL_H + cell_h + CAPTION_H),
            outline=RULE,
            width=1,
        )
        if image is not None:
            image_x = x + max(0, (cell_w - image.width) // 2)
            sheet.paste(image, (image_x, y + LABEL_H))
        draw.text((x + 4, y + 6), f"{index + 1:02d}", font=load_font(13), fill=MUTED)
        draw.text(
            (x + 4, y + LABEL_H + cell_h + 6),
            caption,
            font=load_font(13),
            fill=FG,
        )
    path.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(path)
    return path


def main() -> None:
    # 1. Мастер-лист: все режимы, ключевые состояния, 390 × 844 / 100 %.
    master_cells = [
        cell("practice", "question", "390x844_100", "Практика · вопрос"),
        cell("practice", "answer", "390x844_100", "Практика · ответ + оценки в карточке"),
        cell("practice", "progress", "390x844_100", "Практика · прогресс после 1 оценки"),
        cell("practice", "completion", "390x844_100", "Практика · завершение (общий C)"),
        cell("test", "question", "390x844_100", "Тест · вопрос"),
        cell("test", "feedback_wrong", "390x844_100", "Тест · неверный ответ"),
        cell("test", "feedback_correct", "390x844_100", "Тест · верный ответ"),
        cell("test", "next_question", "390x844_100", "Тест · следующий вопрос"),
        cell("test", "results", "390x844_100", "Тест · итоги"),
        cell("typing", "field", "390x844_100", "Ввод · вопрос + пустое поле"),
        cell("typing", "typed", "390x844_100", "Ввод · ответ введён"),
        cell("typing", "check", "390x844_100", "Ввод · верный ответ"),
        cell("typing", "comparison", "390x844_100", "Ввод · «Почти!» + сравнение"),
        cell("typing", "wrong", "390x844_100", "Ввод · неверный + сравнение"),
        cell("typing", "gave_up", "390x844_100", "Ввод · «Показать ответ»"),
        cell("typing", "next_question", "390x844_100", "Ввод · следующий вопрос"),
        cell("match", "initial", "390x844_100", "Пары · начало"),
        cell("match", "selected_first", "390x844_100", "Пары · выбрана плитка"),
        cell("match", "matched", "390x844_100", "Пары · пара найдена"),
        cell("match", "mismatch", "390x844_100", "Пары · ошибка"),
        cell("match", "matched_many", "390x844_100", "Пары · 3 пары, статистика"),
        cell("match", "completed", "390x844_100", "Пары · завершение"),
        cell("true_false", "question", "390x844_100", "Верно/Неверно · вопрос"),
        cell(
            "true_false",
            "selected_wrong",
            "390x844_100",
            "Верно/Неверно · неверный ответ",
        ),
        cell("practice", "long_words", "360x800_150", "Практика · 360/150 · переносы по символам"),
    ]
    print(grid_sheet("REDESIGN-17 · Wave 3 — Practice и Study-режимы (390 × 844, 100 %)", master_cells, 4, BASE / "contact_sheet.png"))

    # 2. Масштабы: 100 / 130 / 150 % на 360 × 800.
    scale_cells: list[tuple[Image.Image | None, str]] = []
    for mode, state, label in (
        ("practice", "answer", "Практика · ответ"),
        ("practice", "question", "Практика · вопрос"),
        ("test", "question", "Тест · вопрос"),
        ("test", "feedback_wrong", "Тест · неверный ответ"),
        ("test", "feedback_correct", "Тест · верный ответ"),
        ("typing", "field", "Ввод · поле"),
        ("typing", "wrong", "Ввод · сравнение"),
        ("match", "initial", "Пары · начало"),
        ("match", "selected_first", "Пары · выбор"),
        ("match", "completed", "Пары · завершение"),
        ("true_false", "question", "Верно/Неверно · вопрос"),
        ("true_false", "selected_wrong", "Верно/Неверно · неверный ответ"),
    ):
        for case, sign in (
            ("360x800_100", "100 %"),
            ("360x800_130", "130 %"),
            ("360x800_150", "150 %"),
        ):
            scale_cells.append(cell(mode, state, case, f"{label} · {sign}"))
    print(grid_sheet("Масштаб текста 100 / 130 / 150 % (360 × 800)", scale_cells, 3, BASE / "contact_sheet_scale.png"))

    # 3. Адаптивность: 800 × 600 и 1280 × 800.
    desktop_cells: list[tuple[Image.Image | None, str]] = []
    for mode, state, label in (
        ("practice", "question", "Практика · вопрос"),
        ("practice", "answer", "Практика · ответ"),
        ("test", "question", "Тест · вопрос"),
        ("test", "feedback_wrong", "Тест · неверный ответ"),
        ("test", "results", "Тест · итоги"),
        ("typing", "field", "Ввод · поле"),
        ("typing", "wrong", "Ввод · сравнение"),
        ("match", "initial", "Пары · начало"),
        ("match", "completed", "Пары · завершение"),
        ("true_false", "question", "Верно/Неверно · вопрос"),
        ("true_false", "selected_wrong", "Верно/Неверно · неверный ответ"),
    ):
        for case, sign in (("800x600_100", "800×600"), ("1280x800_100", "1280×800")):
            desktop_cells.append(cell(mode, state, case, f"{label} · {sign}"))
    print(grid_sheet("Адаптивность: 800 × 600 и 1280 × 800", desktop_cells, 4, BASE / "contact_sheet_desktop.png"))

    # 4. CF-07: переносы в Practice.
    cf07_cells = [
        cell("practice", "long_words", "360x800_100", "Практика, длинные слова, 100 %"),
        cell("practice", "long_words", "360x800_130", "Практика, длинные слова, 130 %"),
        cell("practice", "long_words", "360x800_150", "Практика, длинные слова, 150 %"),
        cell("practice", "answer", "360x800_150", "Практика, ответ, 150 %"),
    ]
    print(
        grid_sheet(
            "CF-07 · русские переносы: Practice на 360 × 800",
            cf07_cells,
            2,
            BASE / "contact_sheet_typography.png",
        )
    )

    # 5. Проба soft hyphen (plain / soft / zwsp / hard) — отдельный лист.
    probe_100 = load(
        SHOTS / "typography" / "soft_hyphen_100.png", 900, crop_top=300
    )
    probe_150 = load(
        SHOTS / "typography" / "soft_hyphen_150.png", 900, crop_top=420
    )
    probe_cells = [
        (probe_100, "100 %: plain / soft (U+00AD) / zero-width space / hard hyphen"),
        (probe_150, "150 %: plain / soft (U+00AD) / zero-width space / hard hyphen"),
    ]
    print(
        grid_sheet(
            "CF-07 · проба переноса на Flutter 3.47.9 (Manrope 20 px)",
            probe_cells,
            1,
            BASE / "contact_sheet_hyphen_probe.png",
            cell_width=900,
        )
    )


    # 6. CF-17: «Тест» до и после — реальные рендеры, не макеты.
    before = BASE / "evidence" / "before" / "study" / "test"
    after = SHOTS / "test"
    pairs = [
        ("question", "390x844_100", "Тест · вопрос"),
        ("feedback_wrong", "390x844_100", "Тест · неверный ответ"),
        ("question", "360x800_150", "Тест · 360 × 800, 150 %"),
        ("question", "800x600_100", "Тест · 800 × 600"),
        ("results", "390x844_100", "Тест · итоги"),
    ]
    test_cells: list[tuple[Image.Image | None, str]] = []
    for state, case, label in pairs:
        test_cells.append(
            raw_cell(before / state / f"{case}.png", f"{label} · ДО")
        )
        test_cells.append(
            raw_cell(after / state / f"{case}.png", f"{label} · ПОСЛЕ")
        )
    print(
        grid_sheet(
            "CF-17 · «Тест»: до и после (реальные Flutter-рендеры)",
            test_cells,
            2,
            BASE / "contact_sheet_test_before_after.png",
        )
    )

    # 7. CF-17: «Ввод ответа» — галерея состояний (390 × 844 / 100 %).
    typing_states = [
        cell("typing", "field", "390x844_100", "Вопрос + пустое поле «Ваш ответ»"),
        cell("typing", "typed", "390x844_100", "Ответ введён, «Проверить»"),
        cell("typing", "check", "390x844_100", "Верно: зелёная панель"),
        cell("typing", "comparison", "390x844_100", "Почти: «Ваш ответ» / «Правильный ответ»"),
        cell("typing", "wrong", "390x844_100", "Неверно: две подписанные строки"),
        cell("typing", "gave_up", "390x844_100", "Сдался: «Ответ не введён» + ответ"),
        cell("typing", "next_question", "390x844_100", "Следующий вопрос: 2 / 6"),
        cell("typing", "comparison", "360x800_150", "360 × 800, 150 %: «Почти»"),
        cell("typing", "wrong", "360x800_150", "360 × 800, 150 %: «Неверно»"),
        cell("typing", "wrong", "800x600_100", "800 × 600: сравнение"),
        cell("typing", "empty", "390x844_100", "Пусто: нет карточек для ввода"),
        cell("typing", "field", "1280x800_100", "1280 × 800: поле в колонке 880"),
    ]
    print(
        grid_sheet(
            "CF-17 · «Ввод ответа» (Typing): Study-каркас и сравнение ответов",
            typing_states,
            3,
            BASE / "contact_sheet_typing_states.png",
        )
    )

    # 8. CF-17: «Ввод ответа» до и после — реальные рендеры, не макеты.
    typing_before = BASE / "evidence" / "before" / "study" / "typing"
    typing_after = SHOTS / "typing"
    typing_pairs = [
        ("field", "390x844_100", "Вопрос и поле"),
        ("check", "390x844_100", "Верный ответ"),
        ("wrong", "390x844_100", "Неверный ответ (diff)"),
        ("field", "360x800_150", "360 × 800, 150 %"),
        ("field", "800x600_100", "800 × 600"),
    ]
    typing_cells: list[tuple[Image.Image | None, str]] = []
    for state, case, label in typing_pairs:
        typing_cells.append(
            raw_cell(typing_before / state / f"{case}.png", f"{label} · ДО")
        )
        typing_cells.append(
            raw_cell(typing_after / state / f"{case}.png", f"{label} · ПОСЛЕ")
        )
    print(
        grid_sheet(
            "CF-17 · «Ввод ответа»: до и после",
            typing_cells,
            2,
            BASE / "contact_sheet_typing_before_after.png",
        )
    )


    # 9. CF-17: «Подбор пар» (Match) — галерея состояний и сетки.
    match_states = [
        cell("match", "initial", "390x844_100", "Начало: статистика и сетка 2 колонки"),
        cell("match", "selected_first", "390x844_100", "Выбрана первая плитка (mint)"),
        cell("match", "selected_first", "360x800_150", "360 × 800, 150 %: две колонки"),
        cell("match", "matched", "390x844_100", "Правильная пара найдена"),
        cell("match", "matched_many", "390x844_100", "3 пары: статистика 3 из 6"),
        cell("match", "mismatch", "390x844_100", "Несовпавшая пара (error-тинт)"),
        cell("match", "scrolled", "360x800_150", "Прокрутка: плитки не теряются"),
        cell("match", "completed", "390x844_100", "Завершение: панель и лучшее"),
        cell("match", "completed", "360x800_150", "360 × 800, 150 %: завершение"),
        cell("match", "initial", "800x600_100", "800 × 600: 4 колонки, все 12 плиток"),
        cell("match", "initial", "1280x800_100", "1280 × 800: колонка 880, 5 колонок"),
        cell("match", "empty", "390x844_100", "Пусто: мало карточек для пар"),
    ]
    print(
        grid_sheet(
            "CF-17 · «Подбор пар» (Match): Study-каркас, сетка, статистика",
            match_states,
            3,
            BASE / "contact_sheet_match_states.png",
        )
    )

    # 10. CF-17: «Подбор пар» до и после — реальные рендеры, не макеты.
    match_before = BASE / "evidence" / "before" / "study" / "match"
    match_after = SHOTS / "match"
    match_pairs = [
        ("initial", "390x844_100", "Начало"),
        ("initial", "360x800_150", "360 × 800, 150 %"),
        ("initial", "800x600_100", "800 × 600"),
        ("initial", "1280x800_100", "1280 × 800"),
        ("matched", "390x844_100", "После пары"),
        ("mismatch", "390x844_100", "Ошибка"),
        ("empty", "390x844_100", "Пусто"),
    ]
    match_cells: list[tuple[Image.Image | None, str]] = []
    for state, case, label in match_pairs:
        match_cells.append(
            raw_cell(match_before / state / f"{case}.png", f"{label} · ДО")
        )
        match_cells.append(
            raw_cell(match_after / state / f"{case}.png", f"{label} · ПОСЛЕ")
        )
    print(
        grid_sheet(
            "CF-17 · «Подбор пар»: до и после",
            match_cells,
            2,
            BASE / "contact_sheet_match_before_after.png",
        )
    )


    # 11. CF-17: «Верно/Неверно» — все состояния и адаптив (после).
    tf_states = [
        cell("true_false", "question", "390x844_100", "Вопрос: нейтральные кнопки"),
        cell("true_false", "selected_correct", "390x844_100", "Верно: выбранная кнопка + панель"),
        cell("true_false", "selected_wrong", "390x844_100", "Неверно: выбранная и верная кнопки"),
        cell("true_false", "feedback_correct", "390x844_100", "Верно: обратная связь"),
        cell("true_false", "feedback_wrong", "390x844_100", "Неверно: «Неверно» + ответ"),
        cell("true_false", "next_question", "390x844_100", "Следующий вопрос: 2 / 6"),
        cell("true_false", "completion", "390x844_100", "Завершение: итог 6 из 6"),
        cell("true_false", "question", "360x800_150", "360 × 800, 150 %: кнопки в колонке"),
        cell("true_false", "selected_wrong", "360x800_150", "360 × 800, 150 %: выбранный ответ"),
        cell("true_false", "feedback_wrong", "360x800_150", "360 × 800, 150 %: «Неверно»"),
        cell("true_false", "question", "800x600_100", "800 × 600: вопрос и ряд"),
        cell("true_false", "question", "1280x800_100", "1280 × 800: колонка 880"),
        cell("true_false", "selected_wrong", "800x600_100", "800 × 600: неверный ответ"),
        cell("true_false", "completion", "360x800_150", "360 × 800, 150 %: завершение"),
    ]
    print(
        grid_sheet(
            "CF-17 · «Верно/Неверно» (True/False): Study-каркас и состояния",
            tf_states,
            3,
            BASE / "contact_sheet_true_false_states.png",
        )
    )

    # 12. CF-17: «Верно/Неверно» — масштабы 100/130/150 % на 360 × 800.
    tf_scale_cells: list[tuple[Image.Image | None, str]] = []
    for state, label in (
        ("question", "Вопрос"),
        ("selected_wrong", "Неверный ответ"),
        ("feedback_wrong", "Обратная связь"),
    ):
        for case, sign in (
            ("360x800_100", "100 %"),
            ("360x800_130", "130 %"),
            ("360x800_150", "150 %"),
        ):
            tf_scale_cells.append(
                cell("true_false", state, case, f"{label} · {sign}")
            )
    print(
        grid_sheet(
            "CF-17 · «Верно/Неверно»: масштаб 100 / 130 / 150 % (360 × 800)",
            tf_scale_cells,
            3,
            BASE / "contact_sheet_true_false_scale.png",
        )
    )

    # 13. CF-17: «Верно/Неверно» до и после — реальные Flutter-рендеры.
    tf_before = BASE / "evidence" / "before" / "study" / "true_false"
    tf_after = SHOTS / "true_false"
    tf_pairs = [
        ("selection", "question", "390x844_100", "Вопрос и кнопки"),
        ("feedback", "selected_wrong", "390x844_100", "Ответ и обратная связь"),
        ("selection", "question", "360x800_150", "360 × 800, 150 %"),
        ("feedback", "selected_wrong", "360x800_150", "360 × 800, 150 %: ответ"),
        ("selection", "question", "800x600_100", "800 × 600"),
        ("feedback", "selected_wrong", "1280x800_100", "1280 × 800: ответ"),
    ]
    tf_cells: list[tuple[Image.Image | None, str]] = []
    for before_state, after_state, case, label in tf_pairs:
        tf_cells.append(
            raw_cell(
                tf_before / before_state / f"{case}.png",
                f"{label} · ДО",
            )
        )
        tf_cells.append(
            raw_cell(
                tf_after / after_state / f"{case}.png",
                f"{label} · ПОСЛЕ",
            )
        )
    print(
        grid_sheet(
            "CF-17 · «Верно/Неверно»: до и после (реальные Flutter-рендеры)",
            tf_cells,
            2,
            BASE / "contact_sheet_true_false_before_after.png",
        )
    )

    # 14. CF-19: рейка 640–1024 — свёрнутая и раскрытая, границы адаптивности.
    cf19_cells: list[tuple[Image.Image | None, str]] = []
    for case, label in (
        ("640x600_100", "640 × 600"),
        ("800x600_100", "800 × 600"),
        ("1000x700_100", "1000 × 700"),
    ):
        cf19_cells.append(cell("cf19", "rail_collapsed", case, f"{label} · свёрнута"))
    for case, label in (
        ("640x600_100", "640 × 600"),
        ("800x600_100", "800 × 600"),
        ("1000x700_100", "1000 × 700"),
    ):
        cf19_cells.append(cell("cf19", "rail_expanded", case, f"{label} · раскрыта"))
    for case, label in (
        ("1024x768_100", "1024 × 768 · боковая панель"),
        ("1280x800_100", "1280 × 800 · боковая панель"),
    ):
        cf19_cells.append(cell("cf19", "sidebar_unchanged", case, label))
    print(
        grid_sheet(
            "CF-19 · Навигационная рейка 640–1024: свёрнутая, раскрытая, границы",
            cf19_cells,
            3,
            BASE / "contact_sheet_cf19_rail.png",
        )
    )

    # 15. CF-19: масштаб 100/130/150 % в раскрытой рейке.
    cf19_scale: list[tuple[Image.Image | None, str]] = []
    for case, label in (
        ("800x600_100", "800 × 600 · 100 %"),
        ("800x600_130", "800 × 600 · 130 %"),
        ("800x600_150", "800 × 600 · 150 %"),
        ("640x600_150", "640 × 600 · 150 %"),
    ):
        cf19_scale.append(cell("cf19", "rail_expanded", case, label))
    print(
        grid_sheet(
            "CF-19 · Рейка: масштаб 100 / 130 / 150 %",
            cf19_scale,
            2,
            BASE / "contact_sheet_cf19_scale.png",
        )
    )

    # 16. CF-20: состояния предпросмотра (после).
    cf20_states: list[tuple[Image.Image | None, str]] = []
    for mode, label in (
        ("prompt_only", "Без источника и картинок"),
        ("with_source", "Источник без картинок"),
        ("with_images", "С изображением"),
        ("mixed", "Смешанный предпросмотр"),
        ("image_error", "Ошибка загрузки картинки"),
    ):
        cf20_states.append(cell("cf20", mode, "390x844_100", label))
    for case, label in (
        ("360x800_150", "360 × 800 · 150 %"),
        ("800x600_100", "800 × 600"),
    ):
        cf20_states.append(cell("cf20", "prompt_only", case, label))
    print(
        grid_sheet(
            "CF-20 · Предпросмотр: пустые блоки убраны, реальные данные на месте",
            cf20_states,
            3,
            BASE / "contact_sheet_cf20_states.png",
        )
    )

    # 17. CF-20: до и после — реальные Flutter-рендеры.
    cf20_before = BASE / "evidence" / "cf19-cf20" / "before" / "cf20"
    cf20_after = SHOTS / "cf20"
    cf20_cells: list[tuple[Image.Image | None, str]] = []
    for mode, case, label in (
        ("prompt_only", "390x844_100", "Prompt-only · 390 × 844"),
        ("prompt_only", "360x800_150", "Prompt-only · 360 × 800, 150 %"),
        ("prompt_only", "800x600_100", "Prompt-only · 800 × 600"),
        ("mixed", "390x844_100", "Смешанный · 390 × 844"),
    ):
        cf20_cells.append(
            raw_cell(cf20_before / mode / f"{case}.png", f"{label} · ДО")
        )
        cf20_cells.append(
            raw_cell(cf20_after / mode / f"{case}.png", f"{label} · ПОСЛЕ")
        )
    print(
        grid_sheet(
            "CF-20 · Предпросмотр: до и после (реальные Flutter-рендеры)",
            cf20_cells,
            2,
            BASE / "contact_sheet_cf20_before_after.png",
        )
    )


if __name__ == "__main__":
    main()
