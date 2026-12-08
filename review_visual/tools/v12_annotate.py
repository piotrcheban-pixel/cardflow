"""Аудит v12: аннотированные кадры (полоса пустоты, G5-фрагменты).

Пишет только в review_visual/screenshots/v12. Полоса считается той же маской,
что в v8_measure.py (внутренняя область 12 px, дифф >26 от белого), и рисуется
вместе с числом px и % ПОЛНОЙ высоты карточки (норма гейта ≤30 %).
"""
import importlib.util
import os

import numpy as np
from PIL import Image, ImageDraw

_here = os.path.dirname(os.path.abspath(__file__))


def _load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(_here, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


v7m = _load("v7_measure2")
SHOTS = os.path.join("review_visual", "screenshots", "v12")


def band_of(path):
    img = Image.open(path).convert("RGB")
    arr = np.array(img).astype(int)
    rect = v7m.find_card(img)
    x0, y0, x1, y1 = rect
    ch = y1 - y0 + 1
    inner = arr[y0 + 12 : y1 - 11, x0 + 12 : x1 - 11]
    diff = np.abs(inner - np.array([255, 255, 255])).max(axis=2)
    content = diff > 26
    rows_has = content.any(axis=1)
    best = cur = 0
    best_start = start = 0
    for i, has in enumerate(rows_has):
        if has:
            cur = 0
            start = i + 1
        else:
            cur += 1
            if cur > best:
                best = cur
                best_start = start
    return (x0, y0, x1 - x0 + 1, ch), best, best_start


def annotate(src, out, title, color=(0, 120, 0)):
    rect, band, start = band_of(src)
    im = Image.open(src).convert("RGB")
    d = ImageDraw.Draw(im)
    x, y, w, h = rect
    d.rectangle([x, y, x + w - 1, y + h - 1], outline=color, width=4)
    by = y + 12 + start
    d.rectangle([x + 12, by, x + w - 13, by + band - 1], outline=(220, 0, 0), width=4)
    label = '{0}: {1}px = {2:.1f}% card / {3:.1f}% inner'.format(
        title, band, 100.0 * band / h, 100.0 * band / (h - 23)
    )
    d.rectangle([x + 8, by + 4, x + 8 + 9 * len(label), by + 26], fill=(255, 255, 255))
    d.text((x + 14, by + 8), label, fill=(180, 0, 0))
    im.save(out)
    print(out, label)


annotate(
    os.path.join(SHOTS, "live_v12_sweep_01_Q_2560x1410.png"),
    os.path.join(SHOTS, "annot_v12_feed_Q_2k_card1_band.png"),
    "live 2K feed Q card 1",
)
annotate(
    os.path.join(SHOTS, "live_v12_sweep_02_Q_2560x1410.png"),
    os.path.join(SHOTS, "annot_v12_feed_Q_2k_card2_band.png"),
    "live 2K feed Q card 2",
)
annotate(
    os.path.join(SHOTS, "v12len_73_2k150_Q.png"),
    os.path.join(SHOTS, "annot_v12_median73_band.png"),
    "widget 2K feed Q, median 73",
)
annotate(
    os.path.join(SHOTS, "live_v12_18_classic_Q_2560x1410.png"),
    os.path.join(SHOTS, "annot_v12_classic_Q_2k_band.png"),
    "live 2K classic Q",
)
annotate(
    os.path.join(SHOTS, "live_v12_19_classic_A_2560x1410.png"),
    os.path.join(SHOTS, "annot_v12_classic_A_2k_band.png"),
    "live 2K classic A",
)

# G5: фрагменты лицевой стороны «Ленты» — одна подпись «ВОПРОС», одна подсказка.
Image.open(os.path.join(SHOTS, "live_v12_sweep_02_Q_2560x1410.png")).crop(
    (26, 470, 1300, 600)
).save(os.path.join(SHOTS, "crop_v12_feed_2k_label_once.png"))
Image.open(os.path.join(SHOTS, "live_v12_sweep_02_Q_2560x1410.png")).crop(
    (700, 850, 1870, 930)
).save(os.path.join(SHOTS, "crop_v12_feed_2k_hint_inside.png"))
Image.open(os.path.join(SHOTS, "live_v12_sweep_02_Q_2560x1410.png")).crop(
    (26, 383, 2534, 1054)
).save(os.path.join(SHOTS, "crop_v12_feed_2k_card.png"))
# Оборот карточки: «ВОПРОС»-эхо, «ОТВЕТ», панель оценок.
Image.open(os.path.join(SHOTS, "live_v12_sweep_01_A_2560x1410.png")).crop(
    (26, 312, 2534, 983)
).save(os.path.join(SHOTS, "crop_v12_feed_2k_card_back.png"))
print("done")
