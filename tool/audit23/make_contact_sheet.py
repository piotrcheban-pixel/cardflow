"""AUD-18-03 + AUD-18-05: контактный лист «до/после» из Flutter-рендеров.

Запуск из корня пакета:
  python tool/audit23/make_contact_sheet.py
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
BASE = (
    ROOT
    / "Redesign"
    / "audit"
    / "fixes"
    / "wave1"
    / "AUD-18-03-05"
    / "screenshots"
)
OUT = BASE.parent / "contact_sheet_before_after.png"

THUMB_W = 220
LABEL_H = 20
PAD = 14
PER_ROW = 4

scenarios = sorted(p.stem for p in (BASE / "before").glob("*.png"))
blocks = []
for name in scenarios:
    before = Image.open(BASE / "before" / f"{name}.png").convert("RGB")
    after = Image.open(BASE / "after" / f"{name}.png").convert("RGB")
    before = before.resize((THUMB_W, round(before.height * THUMB_W / before.width)))
    after = after.resize((THUMB_W, round(after.height * THUMB_W / after.width)))
    blocks.append((name, before, after))

row_h = max(max(b.height, a.height) for _, b, a in blocks) + LABEL_H * 2
rows = (len(blocks) + PER_ROW - 1) // PER_ROW
block_w = THUMB_W * 2 + 6
sheet = Image.new(
    "RGB",
    (PAD * 2 + min(len(blocks), PER_ROW) * (block_w + PAD), PAD * 2 + rows * row_h),
    (245, 245, 247),
)
draw = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype("segoeui.ttf", 13)
except OSError:
    font = ImageFont.load_default()

for index, (name, before, after) in enumerate(blocks):
    column = index % PER_ROW
    row = index // PER_ROW
    x = PAD + column * (block_w + PAD)
    y = PAD + row * row_h
    draw.text((x, y), name, fill=(20, 20, 20), font=font)
    draw.text((x, y + LABEL_H), "BEFORE", fill=(150, 30, 30), font=font)
    draw.text((x + THUMB_W + 6, y + LABEL_H), "AFTER", fill=(20, 120, 60), font=font)
    sheet.paste(before, (x, y + LABEL_H * 2))
    sheet.paste(after, (x + THUMB_W + 6, y + LABEL_H * 2))

sheet.save(OUT)
print(f"Wrote {OUT} ({sheet.width}x{sheet.height}), scenarios={len(blocks)}")
