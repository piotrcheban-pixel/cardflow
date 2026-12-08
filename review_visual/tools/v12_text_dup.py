"""Аудит v12 (G5): сколько раз на живом кадре встречаются подпись «ВОПРОС»
и подсказка о свайпах — пиксельный поиск шаблоном (OpenCV), без дерева виджетов.

Алгоритм:
  1) карточка находится тем же flood-fill, что в v8_measure (v7_measure2);
  2) внутри карточки строки с «чернилами» группируются в текстовые блоки;
  3) первый блок — подпись стороны («ВОПРОС»/«ОТВЕТ»), последний — подсказка;
  4) cv2.matchTemplate (TM_CCOEFF_NORMED) по всему кадру считает все вхождения
     каждого шаблона; пики подавляются в радиусе 12 px.

Запуск: python review_visual/tools/v12_text_dup.py <png>...
"""
import importlib.util
import json
import os
import sys

import cv2
import numpy as np

_here = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location(
    'v7m', os.path.join(_here, 'v7_measure2.py'))
_v7m = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_v7m)

INSET = 12
DARK = 200          # порог «чернил» по яркости
BLOCK_GAP = 6       # строки ближе — один текстовый блок
THRESH = 0.86       # порог корреляции шаблона
NMS_PX = 12


def blocks(gray, x0, y0, x1, y1):
    """Текстовые блоки (y0,y1,x0,x1) внутри прямоугольника."""
    sub = gray[y0:y1, x0:x1]
    ink = sub < DARK
    rows = ink.any(axis=1)
    out = []
    start = None
    gap = 0
    for i, v in enumerate(rows):
        if v:
            if start is None:
                start = i
            gap = 0
        elif start is not None:
            gap += 1
            if gap >= BLOCK_GAP:
                end = i - gap
                out.append((start, end))
                start = None
                gap = 0
    if start is not None:
        out.append((start, len(rows) - 1))
    res = []
    for (a, b) in out:
        if b - a + 1 < 6:
            continue
        cols = np.nonzero(ink[a:b + 1].any(axis=0))[0]
        if len(cols) == 0:
            continue
        ax, bx = int(cols.min()), int(cols.max())
        res.append((x0 + ax, y0 + a, x0 + bx, y0 + b))
    return res


def count_matches(img_gray, template):
    """Все вхождения шаблона: список (x, y, score) после NMS."""
    if template.shape[0] >= img_gray.shape[0] or template.shape[1] >= img_gray.shape[1]:
        return []
    res = cv2.matchTemplate(img_gray, template, cv2.TM_CCOEFF_NORMED)
    hits = []
    work = res.copy()
    h, w = template.shape
    while True:
        _, mx, _, loc = cv2.minMaxLoc(work)
        if mx < THRESH:
            break
        x, y = loc
        hits.append((x, y, round(float(mx), 3)))
        x0 = max(0, x - NMS_PX)
        y0 = max(0, y - NMS_PX)
        work[y0:y + NMS_PX + 1, x0:x + NMS_PX + 1] = -1.0
        if len(hits) > 50:
            break
    return hits


def measure(path):
    img = cv2.imread(path)
    gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
    h, w = gray.shape
    pil = _v7m.Image.open(path).convert('RGB')
    rect = _v7m.find_card(pil)
    out = {'file': os.path.basename(path), 'viewport': f'{w}x{h}',
           'card': None}
    if rect is None:
        return out
    x0, y0, x1, y1 = rect
    out['card'] = [int(x0), int(y0), int(x1), int(y1)]
    inner = (x0 + INSET, y0 + INSET, x1 - INSET, y1 - INSET)
    bl = blocks(gray, *inner)
    out['blocks'] = bl
    if not bl:
        return out
    # Первый блок — подпись стороны, последний — подсказка (нижняя строка).
    label = bl[0]
    pad = 4
    lt = gray[label[1] - pad:label[3] + pad + 1,
              label[0] - pad:label[2] + pad + 1]
    label_hits = count_matches(gray, lt)
    out['label_rect'] = label
    out['label_matches'] = label_hits
    out['label_count'] = len(label_hits)
    last = bl[-1]
    if last != label and (last[3] - last[1] + 1) < (label[3] - label[1] + 1) * 2.2:
        ht = gray[last[1] - pad:last[3] + pad + 1,
                  max(0, last[0] - pad):last[2] + pad + 1]
        hint_hits = count_matches(gray, ht)
        out['hint_rect'] = last
        out['hint_matches'] = hint_hits
        out['hint_count'] = len(hint_hits)
        out['hint_inside_card'] = all(
            y0 <= hy and hy + ht.shape[0] <= y1 and x0 <= hx and hx + ht.shape[1] <= x1
            for (hx, hy, _s) in hint_hits)
    return out


def main():
    print(json.dumps([measure(p) for p in sys.argv[1:]], ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
