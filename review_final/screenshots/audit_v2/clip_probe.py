from PIL import Image
import numpy as np

base = 'review_final/screenshots/audit_v2/rendered/'
fill = np.array([236, 240, 250])

for name, tag in [
    ('img_2k150_photo_1200x900.png', 'photo2k'),
    ('img_2k150_tall_960x1371.png', 'tall2k'),
    ('img_2k150_wide_1500x511.png', 'wide2k'),
]:
    a = np.asarray(Image.open(base + name).convert('RGB')).astype(int)
    m = np.max(np.abs(a - fill), axis=2) < 6
    ys, xs = np.nonzero(m)
    # ignore regions outside the card content (y<200 header)
    keep = ys > 300
    ys, xs = ys[keep], xs[keep]
    print(
        f'{tag}: visible pattern bbox={xs.max()-xs.min()+1}x{ys.max()-ys.min()+1} '
        f'@{xs.min()},{ys.min()}..{xs.max()},{ys.max()}'
    )
    # scan column at the centre of the pattern to find where the fill ends
    cx = (xs.min() + xs.max()) // 2
    col = m[:, cx]
    rows = np.nonzero(col)[0]
    rows = rows[rows > 300]
    print(f'   centre column x={cx}: fill rows {rows.min()}..{rows.max()} ({len(rows)} px)')
    # what colour is right below
    y = rows.max()
    print('   below:', a[y + 1, cx].tolist(), ' at y+8:', a[y + 8, cx].tolist())
