"""WCAG 2.1 contrast checks on audit_v2 renders, using measured button rects."""
import numpy as np
from PIL import Image


def lum(c):
    c = np.array(c, dtype=float) / 255.0
    c = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def ratio(a, b):
    la, lb = lum(a), lum(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)


def hx(c):
    return '#%02X%02X%02X' % c


def analyze(path, rects, card_sample, tag):
    img = np.asarray(Image.open(path).convert('RGB')).astype(int)
    print(f'--- {tag}: {path}')
    card = tuple(np.median(img[card_sample[1]:card_sample[3], card_sample[0]:card_sample[2]].reshape(-1, 3), axis=0).astype(int))
    print(f'  card bg = {hx(card)}')
    for name, (x, y, w, h) in rects.items():
        inner = img[y + 6:y + h - 6, x + 8:x + w - 8].reshape(-1, 3)
        vals, counts = np.unique(inner, axis=0, return_counts=True)
        fill = tuple(int(v) for v in vals[np.argmax(counts)])
        # text: pixels far from fill in luminance
        lf = lum(fill)
        lums = np.abs(np.array([lum(v) for v in inner]) - lf)
        idx = np.argsort(lums)[-max(30, len(lums) // 200):]
        text = tuple(int(v) for v in np.median(inner[idx], axis=0))
        print(
            f'  {name:6s} fill={hx(fill)} text={hx(text)} '
            f'text/fill={ratio(text, fill):.2f} fill/card={ratio(fill, card):.2f} '
            f'text/card={ratio(text, card):.2f}'
        )


def intervals(path, xs, y, tag):
    img = np.asarray(Image.open(path).convert('RGB')).astype(int)
    print(f'  interval labels {tag}:', end=' ')
    for x in xs:
        sub = img[y:y + 20, x:x + 120].reshape(-1, 3)
        vals, counts = np.unique(sub, axis=0, return_counts=True)
        # darkest colour present (text glyphs)
        cand = sorted(vals.tolist(), key=lambda v: sum(v))[:3]
        cols = [tuple(c) for c in cand]
        print(' / '.join(hx(c) + ':' + f'{ratio(c, (255,255,255)):.1f}' for c in cols), end=' | ')
    print()


LIGHT = 'review_final/screenshots/audit_v2/rendered/card_classic_A_2k150.png'
DARK = 'review_final/screenshots/audit_v2/rendered/card_classic_A_dark_2k150.png'
FEED = 'review_final/screenshots/audit_v2/rendered/card_feed_A_2k150.png'

analyze(
    LIGHT,
    {
        'again': (270, 694, 277, 68),
        'hard': (566, 694, 277, 68),
        'good': (862, 694, 277, 68),
        'easy': (1158, 694, 277, 68),
    },
    (500, 300, 900, 340),
    'light classic A 2k150',
)
intervals(LIGHT, [300, 596, 892, 1188], 668, 'light classic')

analyze(
    DARK,
    {
        'again': (270, 694, 277, 68),
        'hard': (566, 694, 277, 68),
        'good': (862, 694, 277, 68),
        'easy': (1158, 694, 277, 68),
    },
    (500, 300, 900, 340),
    'dark classic A 2k150',
)
intervals(DARK, [300, 596, 892, 1188], 668, 'dark classic')

analyze(
    FEED,
    {
        'again': (252, 771, 286, 68),
        'hard': (557, 771, 286, 68),
        'good': (862, 771, 286, 68),
        'easy': (1167, 771, 286, 68),
    },
    (500, 200, 900, 260),
    'feed A 2k150',
)
intervals(FEED, [262, 567, 872, 1177], 747, 'feed')
