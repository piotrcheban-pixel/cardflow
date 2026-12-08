"""Independent pixel measurements for the CardFlow V1-V12 re-audit (audit_v2).

Measures directly on PNG renders produced by the production-widget harnesses in
review_final/tools_audit_v2/ (same code as review_final/tools/, output dir only
changed). Not the author's tooling.

Usage:
    python analyze_v2.py <png> [more pngs...]
"""

import sys
from collections import Counter

import numpy as np
from PIL import Image
from scipy import ndimage


def load(path):
    img = Image.open(path).convert("RGB")
    return np.asarray(img).astype(np.int32)


def top_colors(arr, n=8):
    flat = arr.reshape(-1, 3).astype(np.int64)
    packed = (flat[:, 0] << 16) | (flat[:, 1] << 8) | flat[:, 2]
    cnt = Counter(packed.tolist())
    total = flat.shape[0]
    return [
        ((k >> 16) & 255, (k >> 8) & 255, k & 255, c / total)
        for k, c in cnt.most_common(n)
    ]


def largest_region(mask, min_area=3000):
    lab, num = ndimage.label(mask)
    if num == 0:
        return None
    sizes = ndimage.sum(mask, lab, range(1, num + 1))
    idx = int(np.argmax(sizes))
    if sizes[idx] < min_area:
        return None
    ys, xs = np.where(lab == idx + 1)
    bbox = (int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max()))
    return int(sizes[idx]), bbox


def analyze(path, bbox_override=None):
    arr = load(path)
    h, w, _ = arr.shape
    print(f"=== {path}  {w}x{h}")
    print(
        "  COLORStop "
        + " ".join(f"#{r:02X}{g:02X}{b:02X}:{s*100:.1f}%" for r, g, b, s in top_colors(arr))
    )
    bg = np.array(top_colors(arr, 1)[0][:3])
    non_bg = np.max(np.abs(arr - bg), axis=2) > 6
    found = largest_region(non_bg)
    if not found:
        print("  no panel found")
        return
    area, (x0, y0, x1, y1) = found
    cw, ch = x1 - x0 + 1, y1 - y0 + 1
    bodyH = h - 56
    print(
        f"  MAINREGION {cw}x{ch}@{x0},{y0} areaShareScreen={100*area/(w*h):.1f}% "
        f"shareW={100*cw/w:.1f}% shareBodyH={100*ch/bodyH:.1f}% bboxArea={100*cw*ch/(w*h):.1f}%"
    )
    inset = 3
    sub = arr[y0 + inset : y1 - inset + 1, x0 + inset : x1 - inset + 1]
    # local backgrounds: the two dominant flat colours inside the region
    in_colors = top_colors(sub, 4)
    bgs = [np.array(c[:3]) for c in in_colors if c[3] > 0.08]
    # ink = differs from every flat background by > 18 (text/lines/glyphs/buttons)
    ink = np.ones(sub.shape[:2], dtype=bool)
    for b in bgs:
        ink &= np.max(np.abs(sub - b), axis=2) > 18
    print("  backgrounds=" + " ".join(f"#{r:02X}{g:02X}{b:02X}" for r, g, b in bgs))
    rows = ink.sum(axis=1)
    nz = np.nonzero(rows)[0]
    strip_color = None
    for c in in_colors:
        r, g, b, share = c
        if share > 0.08 and (b - r) > 8 and abs(g - 244) < 6:
            strip_color = (r, g, b)
    print(
        f"  INK {100*ink.mean():.1f}% of region; firstInkRow={nz[0] if len(nz) else None} "
        f"lastInkRow={nz[-1] if len(nz) else None} regionH={ch}"
    )
    if len(nz) == 0:
        return
    # bands of ink rows
    bands = []
    start = prev = nz[0]
    for i in nz[1:]:
        if i != prev + 1:
            bands.append((start, prev))
            start = i
        prev = i
    bands.append((start, prev))
    # content bounding box = bbox of ink columns/rows between first/last ink
    cols = np.nonzero(ink.any(axis=0))[0]
    content_bbox = (cols[0], nz[0], cols[-1], nz[-1])
    bw = content_bbox[2] - content_bbox[0] + 1
    bh = content_bbox[3] - content_bbox[1] + 1
    print(
        f"  CONTENTBBOX {bw}x{bh}@{content_bbox[0]},{content_bbox[1]} "
        f"areaOfRegion={100*bw*bh/(cw*ch):.1f}%"
    )
    gaps = []
    for (a0, a1), (b0, b1) in zip(bands, bands[1:]):
        gaps.append((b0 - a1 - 1, a1 + 1, b0 - 1))
    top_gap = nz[0]
    bottom_gap = ch - 1 - nz[-1]
    print(
        f"  TOPGAP={top_gap}px ({100*top_gap/ch:.1f}% of region height) "
        f"BOTTOMGAP={bottom_gap}px ({100*bottom_gap/ch:.1f}%)"
    )
    if gaps:
        for g, s, e in sorted(gaps, reverse=True)[:3]:
            print(f"  GAP {g}px ({100*g/ch:.1f}%) rows {s}..{e}")
    print(f"  BANDS n={len(bands)} " + " ".join(f"{a}-{b}" for a, b in bands[:12]))
    print(f"  stripColorGuess={strip_color}")


if __name__ == "__main__":
    for p in sys.argv[1:]:
        analyze(p)
