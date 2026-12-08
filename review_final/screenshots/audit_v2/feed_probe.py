from PIL import Image
import numpy as np
from scipy import ndimage


def card_region(path):
    a = np.asarray(Image.open(path).convert('RGB')).astype(np.int32)
    m = np.all(a >= 250, axis=2)
    lab, n = ndimage.label(m)
    sizes = ndimage.sum(m, lab, range(1, n + 1))
    idx = int(np.argmax(sizes))
    ys, xs = np.where(lab == idx + 1)
    return a, (int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max()))


def report(path, crop=None):
    a = np.asarray(Image.open(path).convert('RGB')).astype(np.int32)
    if crop is None:
        a, (x0, y0, x1, y1) = card_region(path)
    else:
        x0, y0, x1, y1 = crop
    cw, ch = x1 - x0 + 1, y1 - y0 + 1
    sub = a[y0 + 12:y1 - 11, x0 + 12:x1 - 11]
    ink = np.max(np.abs(sub - np.array([255, 255, 255])), axis=2) > 18
    rows = ink.sum(axis=1)
    rows = np.where(rows >= 3, rows, 0)  # drop antialiasing noise
    nz = np.nonzero(rows)[0]
    bands = []
    if len(nz):
        s = pr = nz[0]
        for i in nz[1:]:
            if i != pr + 1:
                bands.append((s, pr))
                s = i
            pr = i
        bands.append((s, pr))
    gaps = [(b0 - a1 - 1, a1 + 1) for (a0, a1), (b0, b1) in zip(bands, bands[1:])]
    gaps.sort(reverse=True)
    print(
        path.split('/')[-1],
        f'card={cw}x{ch}@{x0},{y0}',
        f'inkRows={len(nz)}',
        'topGap=', int(nz[0]) if len(nz) else None,
        'bottomGap=', int(ch - 1 - nz[-1]) if len(nz) else None,
        'gapPx%=', [(int(g), round(100 * g / ch, 1)) for g, _ in gaps[:4]],
        'ink%=', round(100 * ink.mean(), 1),
    )


if __name__ == '__main__':
    base = 'review_final/screenshots/audit_v2/rendered/'
    for name in [
        'card_feed_Q_2k150.png', 'card_feed_A_2k150.png', 'card_feed_Q_m390.png',
        'card_feed_A_m390.png', 'card_feed_Q_1440.png', 'card_feed_A_1440.png',
        'card_feed_Q_1366.png', 'card_feed_Q_1024.png', 'card_classic_Q_2k150.png',
        'card_classic_A_2k150.png', 'card_classic_Q_1706x.png',
    ]:
        try:
            report(base + name)
        except FileNotFoundError:
            pass
