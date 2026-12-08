"""Независимые пиксельные замеры карточки сессии CardFlow (аудит v9).

Три метрики пустоты по PNG внутри прямоугольника карточки (как в GATES_V2.md):

  1. empty_bbox      -- пустота по bbox содержимого (метрика MEASUREMENTS.md,
                        которую растягивают надзаголовок и нижняя кнопка);
  2. ink_share       -- доля закрашенных (не белых) пикселей карточки;
  3. empty_rows     -- доля полностью пустых строк;
     longest_band    -- самая длинная сплошная полоса полностью пустых строк,
                        в px и в % высоты карточки (норма: <= 30 %).

Прямоугольник карточки берётся одним из двух способов:
  * `--rect x,y,w,h` (для widget-кадров: DPR = 1, пиксель = логический px,
    прямоугольник печатает харнесс audit_v9_test.dart строкой CARD);
  * автоматически — заливка белой внутренности карточки от центра
    (find_card из v7_measure2.py), для живых кадров.

Рамка карточки и скругления отсекаются полем --inset (по умолчанию 12 px).

Запуск:
  python review_visual/tools/v9_measure.py --rect 239,113,1229,527 <png>...
  python review_visual/tools/v9_measure.py <png>...
"""
import argparse
import importlib.util
import json
import os

import numpy as np
from PIL import Image

_here = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    "v7m", os.path.join(_here, "v7_measure2.py")
)
_v7m = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_v7m)


def bbox_of(mask):
    ys, xs = np.nonzero(mask)
    if len(ys) == 0:
        return None
    return int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())


def longest_run(flags):
    best = (0, 0)
    cur = 0
    start = 0
    for i, v in enumerate(flags):
        if v:
            if cur == 0:
                start = i
            cur += 1
            if cur > best[0]:
                best = (cur, start)
        else:
            cur = 0
    return best


def measure(path, rect=None, inset=12):
    img = Image.open(path).convert("RGB")
    arr = np.array(img).astype(int)
    h, w, _ = arr.shape
    out = {"file": os.path.basename(path), "viewport": f"{w}x{h}"}
    if rect is None:
        found = _v7m.find_card(img)
        if found is None:
            out["card"] = None
            out["error"] = "card not found"
            return out
        x0, y0, x1, y1 = found
        cw, ch = x1 - x0 + 1, y1 - y0 + 1
        out["card_rect_source"] = "auto"
    else:
        x0, y0, cw, ch = rect
        out["card_rect_source"] = "given"
    out["card"] = f"{cw}x{ch}"
    out["card_share_width"] = round(100.0 * cw / w, 1)
    out["card_share_height"] = round(100.0 * ch / h, 1)
    if cw <= 2 * inset or ch <= 2 * inset:
        out["error"] = "rect too small"
        return out
    inner = arr[y0 + inset : y0 + ch - inset, x0 + inset : x0 + cw - inset]
    ih, iw, _ = inner.shape
    diff = np.abs(inner - np.array([255, 255, 255])).max(axis=2)
    content = diff > 26

    lb = bbox_of(content)
    if lb is None:
        out["empty_bbox"] = 100.0
    else:
        bw, bh = lb[2] - lb[0] + 1, lb[3] - lb[1] + 1
        out["content_bbox"] = f"{bw}x{bh}"
        out["empty_bbox"] = round(100.0 * (1 - (bw * bh) / (iw * ih)), 1)

    out["ink_share"] = round(100.0 * float(content.mean()), 2)

    rows_has = content.any(axis=1)
    empty_rows = ~rows_has
    out["empty_rows_share"] = round(100.0 * float(empty_rows.mean()), 1)
    band, band_start = longest_run(empty_rows)
    out["longest_band_px"] = int(band)
    out["longest_band_share"] = round(100.0 * band / ih, 1)
    out["longest_band_start_pct"] = round(100.0 * band_start / ih, 1)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rect", default=None, help="x,y,w,h карточки")
    ap.add_argument("--inset", type=int, default=12)
    ap.add_argument("files", nargs="+")
    args = ap.parse_args()
    rect = None
    if args.rect:
        rect = tuple(int(v) for v in args.rect.split(","))
    print(
        json.dumps(
            [measure(p, rect, args.inset) for p in args.files],
            ensure_ascii=False,
            indent=1,
        )
    )


if __name__ == "__main__":
    main()
