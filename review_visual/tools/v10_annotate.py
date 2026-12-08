"""Annotated crops for audit v10 (G3/G5/G8 evidence) — writes only review_visual."""
import importlib.util
import os

from PIL import Image, ImageDraw

_spec = importlib.util.spec_from_file_location(
    "v9m", os.path.join("review_visual", "tools", "v9_measure.py")
)
v = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(v)


def annotate(src, out, rect, color):
    im = Image.open(src).convert("RGB")
    d = ImageDraw.Draw(im)
    x, y, w, h = rect
    d.rectangle([x, y, x + w - 1, y + h - 1], outline=color, width=4)
    res = v.measure(src, rect)
    band = res["longest_band_px"]
    start = res["longest_band_start_pct"] / 100.0 * (h - 24)
    by = y + 12 + round(start)
    d.rectangle([x + 12, by, x + w - 13, by + band - 1], outline=(220, 0, 0), width=4)
    d.text(
        (x + 20, by + 6),
        "{0}px = {1:.1f}% card (inner {2}%)".format(
            band, 100.0 * band / h, res["longest_band_share"]
        ),
        fill=(180, 0, 0),
    )
    im.save(out)


annotate(
    "review_visual/screenshots/v10/live_17_feed_Q_2560x1410.png",
    "review_visual/screenshots/v10/annot_feed_Q_2k_band.png",
    (26, 301, 2508, 790),
    (0, 120, 0),
)
annotate(
    "review_visual/screenshots/v10/live_05_classic_Q_2560x1410.png",
    "review_visual/screenshots/v10/annot_classic_Q_2k_band.png",
    (360, 388, 1840, 790),
    (0, 120, 0),
)
Image.open(
    "review_visual/screenshots/v10/live_17_feed_Q_2560x1410.png"
).crop((20, 280, 1450, 700)).save(
    "review_visual/screenshots/v10/crop_feed_2k_Q_dup.png"
)
Image.open(
    "review_visual/screenshots/v10/live_17_feed_Q_2560x1410.png"
).crop((20, 280, 2560, 900)).save(
    "review_visual/screenshots/v10/crop_feed_2k_Q_card.png"
)
print("done")
