from PIL import Image
import numpy as np

before_dir = r"Redesign/audit/final/integration/screenshots/B_classic"
after_dir = r"Redesign/audit/fixes/wave1/screenshots/latex"
pairs = [
    ("classic_formula_answer_320x720_150pct.png", "classic_formula_320x720_150pct.png"),
    ("classic_formula_answer_360x800_150pct.png", "classic_formula_360x800_150pct.png"),
    ("classic_formula_answer_390x844_100pct.png", "classic_formula_390x844_100pct.png"),
    ("classic_formula_answer_800x600_100pct.png", "classic_formula_800x600_100pct.png"),
    ("classic_formula_answer_1280x800_100pct.png", "classic_formula_1280x800_100pct.png"),
]
for b, a in pairs:
    ib = Image.open(f"{before_dir}/{b}").convert("RGBA")
    ia = Image.open(f"{after_dir}/{a}").convert("RGBA")
    if ib.size != ia.size:
        print(f"{a}: size differs {ib.size} vs {ia.size}")
        continue
    nb = np.asarray(ib, dtype=np.int16)
    na = np.asarray(ia, dtype=np.int16)
    diff = np.abs(nb - na).max(axis=2)
    count = int((diff > 0).sum())
    total = diff.size
    bbox = None
    if count:
        ys, xs = np.nonzero(diff)
        bbox = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
    print(f"{a}: differing_px={count}/{total} ({100.0*count/total:.4f}%) max_delta={int(diff.max())} bbox={bbox}")
