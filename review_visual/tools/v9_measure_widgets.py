"""Прогон трёх метрик пустоты по всем widget-кадрам аудита v9.

Берёт прямоугольники карточки из лога харнесса (`CARD <cfg>-<Q|A> x y w h`,
device px = логические px, потому что DPR = 1) и меряет каждый PNG тем же
кодом, что и живые кадры (v9_measure.py).

Запуск:
  python review_visual/tools/v9_measure_widgets.py review_visual/raw_v9/audit_v9.log
"""
import importlib.util
import json
import os
import re
import sys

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


def main(path, prefix="v9_"):
    rects = {}
    for line in open(path, encoding="utf-8", errors="replace"):
        m = CARD_RE.match(line.strip())
        if not m:
            continue
        cfg, state = m.group(1), m.group(2)
        x, y, w, h = (float(m.group(i)) for i in (3, 4, 5, 6))
        rects[f"{prefix}{cfg}_{state}"] = (
            round(x),
            round(y),
            round(w),
            round(h),
        )
    rows = []
    for name in sorted(rects):
        png = os.path.join(SHOTS, name + ".png")
        if not os.path.exists(png):
            rows.append({"file": name, "error": "missing"})
            continue
        row = _v9.measure(png, rects[name])
        row["band_over_card"] = round(
            100.0 * row.get("longest_band_px", 0) / rects[name][3], 1
        )
        rows.append(row)
    print(json.dumps(rows, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main(
        sys.argv[1] if len(sys.argv) > 1 else "review_visual/raw_v9/audit_v9.log",
        sys.argv[2] if len(sys.argv) > 2 else "v9_",
    )
