"""Аудит v12 (G5): единые шаблоны «ВОПРОС»/«ОТВЕТ»/подсказки, поиск по всем
живым кадрам «Ленты» — подпись ровно одна, подсказка ровно одна и внутри
карточки (на обороте её быть не должно), дублей подписей нет.

Запуск: python review_visual/tools/v12_fixed_template.py <dir>
"""
import importlib.util
import json
import os
import sys

import cv2
import numpy as np

_here = os.path.dirname(os.path.abspath(__file__))
for name in ('v7_measure2', 'v12_text_dup'):
    spec = importlib.util.spec_from_file_location(name, os.path.join(_here, name + '.py'))
    mod = importlib.util.module_from_spec(spec)
    if name == 'v7_measure2':
        _v7m = mod
    else:
        _dup = mod
    spec.loader.exec_module(mod)

GRAY_DIR = sys.argv[1] if len(sys.argv) > 1 else 'review_visual/screenshots/v12'
INSET = 12


def load(path):
    img = cv2.imread(path)
    return img, cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)


def find_blocks(path):
    gray = load(path)[1]
    rect = _v7m.find_card(_v7m.Image.open(path).convert('RGB'))
    x0, y0, x1, y1 = rect
    bl = _dup.blocks(gray, x0 + INSET, y0 + INSET, x1 - INSET, y1 - INSET)
    return rect, bl


def template(gray, box, pad=4):
    x0, y0, x1, y1 = box
    return gray[max(0, y0 - pad):y1 + pad + 1, max(0, x0 - pad):x1 + pad + 1]


def count(gray, tpl):
    if tpl.shape[0] >= gray.shape[0] or tpl.shape[1] >= gray.shape[1]:
        return []
    res = cv2.matchTemplate(gray, tpl, cv2.TM_CCOEFF_NORMED)
    hits = []
    work = res.copy()
    h, w = tpl.shape
    while True:
        _, mx, _, loc = cv2.minMaxLoc(work)
        if mx < _dup.THRESH:
            break
        x, y = loc
        hits.append((int(x), int(y), round(float(mx), 3)))
        work[max(0, y - 12):y + 13, max(0, x - 12):x + 13] = -1.0
        if len(hits) > 30:
            break
    return hits


def main():
    q2 = os.path.join(GRAY_DIR, 'live_v12_sweep_02_Q_2560x1410.png')
    a2 = os.path.join(GRAY_DIR, 'live_v12_sweep_02_A_2560x1410.png')
    gq = load(q2)[1]
    _, bl_q = find_blocks(q2)
    label_tpl = template(gq, bl_q[0])
    hint_tpl = template(gq, bl_q[-1])
    ga = load(a2)[1]
    _, bl_a = find_blocks(a2)
    # На обороте: [ВОПРОС, эхо вопроса, ОТВЕТ, ответ].
    answer_label_tpl = template(ga, bl_a[2])
    print('TEMPLATES label=', bl_q[0], 'hint=', bl_q[-1],
          'answer_label=', bl_a[2], 'blocks_A=', bl_a)

    rows = []
    for name in sorted(os.listdir(GRAY_DIR)):
        if not name.startswith('live_v12_sweep_') or not name.endswith('.png'):
            continue
        path = os.path.join(GRAY_DIR, name)
        img, gray = load(path)
        rect = _v7m.find_card(_v7m.Image.open(path).convert('RGB'))
        x0, y0, x1, y1 = rect
        label_hits = count(gray, label_tpl)
        hint_hits = count(gray, hint_tpl)
        ans_hits = count(gray, answer_label_tpl)
        hh, hw = hint_tpl.shape
        hint_inside = [hx >= x0 and hx + hw <= x1 + 1 and hy >= y0 and hy + hh <= y1 + 1
                       for (hx, hy, _s) in hint_hits]
        rows.append({
            'file': name,
            'card': [int(x0), int(y0), int(x1), int(y1)],
            'vopros_count': len(label_hits),
            'vopros_hits': label_hits,
            'otvet_count': len(ans_hits),
            'otvet_hits': ans_hits,
            'hint_count': len(hint_hits),
            'hint_inside_card': hint_inside,
            'hint_hits': hint_hits,
        })
    print(json.dumps(rows, ensure_ascii=False, indent=1))


if __name__ == '__main__':
    main()
