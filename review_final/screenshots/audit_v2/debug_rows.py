from PIL import Image
import numpy as np

path = 'review_final/screenshots/audit_v2/rendered/card_feed_Q_2k150.png'
a = np.asarray(Image.open(path).convert('RGB')).astype(np.int32)
for y in [208, 209, 210, 211, 212, 213, 214, 215, 216, 220, 230]:
    row = a[y]
    d = np.max(np.abs(row - 255), axis=1)
    cols = np.nonzero(d > 18)[0]
    print(y, 'inkcols', len(cols), cols[:6], cols[-6:] if len(cols) else '', 'sample', row[600].tolist())
