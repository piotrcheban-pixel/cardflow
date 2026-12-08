"""Аудит v12: метрики v8_measure для кадра, где flood-fill не находит карточку
(например, узкий экран «Классики»: затравка попадает в текст).

Запуск: python review_visual/tools/v12_measure_rect.py <png> x0 y0 x1 y1
"""
import json
import os
import sys

import numpy as np
from PIL import Image


def longest_band(empty_rows):
    best = cur = 0
    for flag in empty_rows:
        cur = cur + 1 if flag else 0
        best = max(best, cur)
    return best


def measure(path, x0, y0, x1, y1):
    img = Image.open(path).convert('RGB')
    arr = np.array(img).astype(int)
    h, w, _ = arr.shape
    cw, ch = x1 - x0 + 1, y1 - y0 + 1
    inner = arr[y0 + 12:y1 - 11, x0 + 12:x1 - 11]
    ih, iw, _ = inner.shape
    diff = np.abs(inner - np.array([255, 255, 255])).max(axis=2)
    content = diff > 26
    ys, xs = np.nonzero(content)
    if len(ys) == 0:
        bbox_empty = 100.0
    else:
        bw = int(xs.max() - xs.min() + 1)
        bh = int(ys.max() - ys.min() + 1)
        bbox_empty = round(100.0 * (1 - bw * bh / (iw * ih)), 1)
    rows = content.any(axis=1)
    empty_rows = ~rows
    band = longest_band(empty_rows)
    return {
        'file': os.path.basename(path),
        'viewport': f'{w}x{h}',
        'card': f'{cw}x{ch}',
        'card_share_width': round(100.0 * cw / w, 1),
        'empty_bbox': bbox_empty,
        'ink_share': round(100.0 * content.mean(), 2),
        'empty_rows_share': round(100.0 * empty_rows.mean(), 1),
        'longest_empty_band_px': int(band),
        'longest_empty_band_share': round(100.0 * band / ih, 1),
        'longest_empty_band_card_share': round(100.0 * band / ch, 1),
    }


def main():
    path = sys.argv[1]
    x0, y0, x1, y1 = (int(v) for v in sys.argv[2:6])
    print(json.dumps(measure(path, x0, y0, x1, y1), ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
