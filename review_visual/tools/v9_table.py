"""Сводная таблица метрик пустоты карточки для аудита v9 (G3/G8).

Собирает:
  * живые кадры (прямоугольник карточки — автозаливка белой внутренности);
  * widget-кадры (прямоугольник из логов харнессов, DPR = 1);
и печатает markdown-таблицу с тремя метриками и полосой в двух нормировках:
  inner — % от внутренней высоты карточки (после inset 12 px, как v8_measure.py);
  card  — % от полной высоты карточки.
"""
import importlib.util
import json
import os
import re

_here = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "v9m", os.path.join(_here, "v9_measure.py")
)
_v9 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_v9)

SHOTS = "review_visual/screenshots/v9"
CARD_RE = re.compile(
    r"^CARD (\S+)-([QA]) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+)\s*$"
)

LIVE = [
    ("live_04_classic_Q_2560x1410.png", "2K живой 2560×1410, вопрос"),
    ("live_05_classic_A_2560x1410.png", "2K живой 2560×1410, ответ"),
    ("live_06_classic_Q_1920x1080.png", "FullHD живой, вопрос"),
    ("live_07_classic_A_1920x1080.png", "FullHD живой, ответ"),
    ("live_11_classic_A_844x390phys.png", "844×390 физ. (562×260 лог.), ответ"),
    ("live_22_A_844x390phys.png", "844×390 физ., ответ (текст, 2 строки)"),
]


def rects_from_log(path, prefix):
    out = {}
    for line in open(path, encoding="utf-8", errors="replace"):
        m = CARD_RE.match(line.strip())
        if m:
            cfg, state = m.group(1), m.group(2)
            out[f"{prefix}{cfg}_{state}"] = tuple(
                round(float(m.group(i))) for i in (3, 4, 5, 6)
            )
    return out


def row(name, title, rect=None):
    png = os.path.join(SHOTS, name)
    m = _v9.measure(png, rect)
    if m.get("card") is None:
        return f"| {title} | — | — | — | — | карточка не найдена |"
    ch = int(m["card"].split("x")[1])
    band = m["longest_band_px"]
    full = round(100.0 * band / ch, 1)
    return (
        f"| {title} | {m['card']} | {m['card_share_width']} % | "
        f"{m['empty_bbox']} % | {m['ink_share']} % | "
        f"{m['empty_rows_share']} % | {band} px = {m['longest_band_share']} % / "
        f"{full} % |"
    )


def main():
    print(
        "| Кадр | Карточка, px | Ширина окна | bx-пустота | Чернила | Пустых строк | Полоса (inner / card) |"
    )
    print("|---|---|---|---|---|---|---|")
    for name, title in LIVE:
        print(row(name, title))
    for log, prefix, label in (
        ("review_visual/raw_v9/audit_v9.log", "v9_", "2-строчный вопрос"),
        ("review_visual/raw_v9/audit_v9_short.log", "v9short_", "короткая карточка"),
    ):
        for key in sorted(rects_from_log(log, prefix)):
            size = key.split("_")[1]
            state = "ответ" if key.endswith("_A") else "вопрос"
            print(row(key + ".png", f"{size} widget, {label}, {state}", rects_from_log(log, prefix)[key]))
        print("|---|---|---|---|---|---|---|")


if __name__ == "__main__":
    main()
