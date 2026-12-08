from PIL import Image
import numpy as np

base = 'review_final/screenshots/audit_v2/rendered/'
violet = np.array([53, 37, 205])
red = np.array([186, 26, 26])

cards = {
    'img_2k150_photo_1200x900.png': (1229, 541),
    'img_2k150_tall_960x1371.png': (1229, 541),
    'img_2k150_wide_1500x511.png': (1229, 541),
    'img_4k100_photo_1200x900.png': (2600, 1298),
    'img_m390_photo_1200x900.png': (358, 489),
    'img_fhd150_photo_1200x900.png': (922, 412),
}

for name, (cw, ch) in cards.items():
    a = np.asarray(Image.open(base + name).convert('RGB')).astype(np.int32)
    dv = np.max(np.abs(a - violet), axis=2) < 30
    rowc = dv.sum(axis=1)
    colc = dv.sum(axis=0)
    # border lines: long runs of violet (the pattern's 6px frame)
    hrows = np.nonzero(rowc > 150)[0]
    vcols = np.nonzero(colc > 100)[0]
    # diagonals are red; find red bbox to detect whether both diagonals meet corners
    dr = np.max(np.abs(a - red), axis=2) < 45
    rys, rxs = np.nonzero(dr)
    print(f'--- {name} card={cw}x{ch}')
    print(f'   violet long rows={hrows[:6].tolist()} ... {hrows[-6:].tolist() if len(hrows) else ""}')
    print(f'   violet long cols={vcols[:4].tolist()} ... {vcols[-4:].tolist() if len(vcols) else ""}')
    if len(hrows) and len(vcols):
        ih = hrows[-1] - hrows[0] + 1
        iw = vcols[-1] - vcols[0] + 1
        print(f'   imageFrame = {iw}x{ih} at ({vcols[0]},{hrows[0]}) shareCard={100*iw*ih/(cw*ch):.1f}%')
        # does the frame have a bottom edge? rows must contain a long violet run near bottom
        bottom_line = np.count_nonzero(dv[hrows[-1], vcols[0]:vcols[-1] + 1])
        print(f'   bottomEdge violet px={bottom_line} of {iw}')
    print(f'   red diag bbox={rxs.max()-rxs.min()+1}x{rys.max()-rys.min()+1}@({rxs.min()},{rys.min()})')
