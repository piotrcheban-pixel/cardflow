"""Сводная таблица метрик пустоты карточки для аудита v10 (G3/G5/G8).

Полоса печатается в двух нормировках:
  inner — % внутренней высоты (после inset 12 px, как v8_measure.py автора);
  card  — % полной высоты карточки (строгая норма гейта: <= 30 %).

Живые кадры — auto-прямоугольник белой внутренности (find_card); widget-кадры —
CARD/CARDVIS из логов независимых харнессов (DPR = 1, px = лог. px).
"""
import importlib.util
import os
import re

_HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "v9m", os.path.join(_HERE, "v9_measure.py")
)
_v9 = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_v9)

SHOTS = "review_visual/screenshots/v10"
LOGS = "review_visual/raw_v10"
CARD_RE = re.compile(
    r"^(CARD|CARDVIS) (\S+)-([QA]) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+) (-?[\d.]+)\s*$"
)

LIVE = [
    ("live_05_classic_Q_2560x1410.png", "Classic live 2K Q", (360, 388, 1840, 790)),
    ("live_06_classic_A_2560x1410.png", "Classic live 2K A", (360, 388, 1840, 790)),
    ("live_09_classic_Q_1920x1080.png", "Classic live FHD Q", (271, 294, 1378, 642)),
    ("live_07_classic_A_1920x1080.png", "Classic live FHD A", (271, 294, 1378, 642)),
    ("live_10_classic_Q_844x390phys.png", "Classic live 844x390 Q", (26, 98, 792, 278)),
    ("live_11_classic_A_844x390phys.png", "Classic live 844x390 A", (26, 98, 792, 278)),
    ("live_17_feed_Q_2560x1410.png", "Feed live 2K Q", (26, 301, 2508, 790)),
    ("live_18_feed_A_2560x1410.png", "Feed live 2K A", (26, 252, 2508, 790)),
    ("live_23_feed_longQ_844x390phys.png", "Feed live 844x390 Q", (14, 140, 816, 242)),
    ("live_25_feed_A_844x390phys.png", "Feed live 844x390 A", (14, 140, 816, 122)),
    ("live_33_practice_A_844x390phys.png", "Practice live 844x390 A", (26, 131, 792, 245)),
]

WIDGET_LOGS = [
    ("audit_v10.log", "classic", "CARD"),
    ("audit_v10_short.log", "short", "CARD"),
    ("audit_v10_feed.log", "feed", "CARDVIS"),
]

PRACTICE = [
    ("v10practice_562x260_A.png", "Practice widget 562x260 A", (16, 88, 530, 164)),
    ("v10practice_844x390_A.png", "Practice widget 844x390 A", (16, 134, 812, 248)),
    ("v10practice_533x400_A.png", "Practice widget 533x400 A", (16, 134, 501, 258)),
]


def rects_from_log(path, prefix):
    out = {}
    for line in open(path, encoding="utf-8", errors="replace"):
        m = CARD_RE.match(line.strip())
        if m:
            _, label, state = m.group(1), m.group(2), m.group(3)
            out[f"{label}-{state}"] = (
                round(float(m.group(4))),
                round(float(m.group(5))),
                round(float(m.group(6))),
                round(float(m.group(7))),
            )
    return out


def row(png, title, rect=None):
    path = os.path.join(SHOTS, png)
    m = _v9.measure(path, rect)
    if m.get("card") is None:
        return f"| {title} | — | — | — | — | — | карточка не найдена |"
    cw, ch = (int(v) for v in m["card"].split("x"))
    band = m["longest_band_px"]
    full = round(100.0 * band / ch, 1)
    marker = " **FAIL**" if full > 30 else ""
    return (
        f"| {title} | {m['card']} | {m['card_share_width']} % | "
        f"{m['empty_bbox']} % | {m['ink_share']} % | "
        f"{m['empty_rows_share']} % | "
        f"{band} px = {m['longest_band_share']} % / {full} %{marker} |"
    )


def main():
    print(
        "| Кадр | Карточка, px | Ширина окна | bx-пустота | Чернила | "
        "Пустых строк | Полоса (inner / card) |"
    )
    print("|---|---|---|---|---|---|---|")
    for name, title, rect in LIVE:
        print(row(name, title, rect))
    for log, prefix, kind in WIDGET_LOGS:
        rects = rects_from_log(os.path.join(LOGS, log), prefix)
        for key in sorted(rects):
            title = f"{prefix} widget {key}"
            if prefix == "classic":
                png = f"v10_{key.replace('-', '_')}.png"
            elif prefix == "short":
                png = f"v10short_{key.replace('-', '_')}.png"
            else:
                png = f"v10{key.replace('-', '_')}.png"
            print(row(png, title, rects[key]))
        print("|---|---|---|---|---|---|---|")
    for name, title, rect in PRACTICE:
        print(row(name, title, rect))


if __name__ == "__main__":
    main()
