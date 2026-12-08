"""Аудит v12: кнопки оценок на живом кадре — размеры, зазоры, число рядов.

Ищет заливки четырёх ролей темы по всему кадру (не только внутри карточки), но
берёт САМУЮ БОЛЬШУЮ прямоугольную область каждого цвета: тот же тон встречается
и в треке прогресса/чипах, а кнопка — самый крупный блок заливки.
Печатает физические px и логические px (DPI 150 % -> 1,5).

Запуск: python review_visual/tools/v12_buttons.py <png>...
"""
import json
import os
import sys

import numpy as np
from PIL import Image

FILLS = {
    'again': (255, 218, 214),
    'hard': (229, 238, 255),
    'good': (108, 248, 187),
    'easy': (226, 223, 255),
}
ORDER = ['again', 'hard', 'good', 'easy']


def runs(flags, min_len):
    out = []
    start = None
    for i, v in enumerate(flags):
        if v and start is None:
            start = i
        elif not v and start is not None:
            if i - start >= min_len:
                out.append((start, i - 1))
            start = None
    if start is not None and len(flags) - start >= min_len:
        out.append((start, len(flags) - 1))
    return out


def largest_block(mask):
    """Крупнейший прямоугольник кнопки: полоса строк 40–170 px + её колонки.

    Абсолютные пороги, а не доли: заливка кнопки занимает всю её ширину
    (≥160 px), поэтому строка с ≥100 залитыми px — строка кнопки. Тёмный текст
    внутри разрезает колонки, поэтому колонки считаются с порогом 0,3 высоты,
    а bbox берётся по крайним подходящим колонкам.
    """
    h, w = mask.shape
    row_counts = mask.sum(axis=1)
    best = None
    for y0, y1 in runs(row_counts >= 100, 40):
        if y1 - y0 + 1 > 170:
            continue
        band = mask[y0 : y1 + 1]
        col_counts = band.sum(axis=0)
        need = 0.3 * (y1 - y0 + 1)
        cols = np.nonzero(col_counts >= need)[0]
        if len(cols) == 0:
            continue
        x0, x1 = int(cols.min()), int(cols.max())
        if x1 - x0 + 1 < 100:
            continue
        area = (x1 - x0 + 1) * (y1 - y0 + 1)
        if best is None or area > best[0]:
            best = (area, x0, y0, x1, y1)
    return None if best is None else best[1:]


def measure(path, dpr=1.5):
    img = Image.open(path).convert('RGB')
    arr = np.array(img).astype(int)
    out = {'file': os.path.basename(path), 'viewport': f'{img.size[0]}x{img.size[1]}'}
    boxes = {}
    for name, rgb in FILLS.items():
        mask = np.abs(arr - np.array(rgb)).max(axis=2) <= 4
        boxes[name] = largest_block(mask)
    out['boxes'] = boxes
    present = {k: v for k, v in boxes.items() if v}
    if len(present) == 4:
        heights = {k: present[k][3] - present[k][1] + 1 for k in ORDER}
        widths = {k: present[k][2] - present[k][0] + 1 for k in ORDER}
        gaps = [
            present[ORDER[i + 1]][0] - present[ORDER[i]][2] - 1
            for i in range(3)
        ]
        out['button_px'] = f'{widths["good"]}x{heights["good"]}'
        out['height_px'] = heights
        out['width_px'] = widths
        out['gap_px'] = gaps
        out['button_logical'] = f'{widths["good"] / dpr:.1f}x{heights["good"] / dpr:.1f}'
        out['height_logical'] = {k: round(v / dpr, 1) for k, v in heights.items()}
        out['gap_logical'] = [round(g / dpr, 1) for g in gaps]
        out['rows'] = len({present[k][1] for k in ORDER})
    else:
        out['button_px'] = None
    return out


def main():
    print(json.dumps([measure(p) for p in sys.argv[1:]], ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
