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
    return '#%02X%02X%02X' % tuple(int(v) for v in c)


def row(path, y, x0, x1, label, card):
    img = np.asarray(Image.open(path).convert('RGB')).astype(int)
    print(f'  {label} row{y}:')
    prev = None
    for x in range(x0, x1):
        c = tuple(int(v) for v in img[y, x])
        if c != prev:
            print(f'    x={x} {hx(c)} vsCard={ratio(c, card):.2f}')
            prev = c


base = 'review_final/screenshots/audit_v2/rendered/'
light = base + 'card_classic_A_2k150.png'
dark = base + 'card_classic_A_dark_2k150.png'

print('=== LIGHT rating button left edge (again @270,694, 277x68)')
row(light, 730, 262, 290, 'light', (255, 255, 255))
print('=== LIGHT footer band boundary (band top ~649)')
row(light, 660, 230, 250, 'light', (255, 255, 255))
print('=== DARK rating button left edge')
row(dark, 730, 262, 292, 'dark', (17, 24, 39))
print('=== LIGHT card border at left edge (card x=239, y=400)')
img = np.asarray(Image.open(light).convert('RGB')).astype(int)
for x in range(232, 246):
    print(f'    x={x} {hx(img[400, x])} vsPage={ratio(tuple(img[400, x]), (248, 249, 255)):.2f}')
print('=== DARK card border at left edge')
img = np.asarray(Image.open(dark).convert('RGB')).astype(int)
for x in range(232, 246):
    print(f'    x={x} {hx(img[400, x])} vsPage={ratio(tuple(img[400, x]), (248, 249, 255)):.2f}')
