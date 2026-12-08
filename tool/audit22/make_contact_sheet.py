"""AUD-18-01 refinement: контактный лист «до/после» из Flutter-рендеров.

Запуск из корня пакета:
  <python> tool/audit22/make_contact_sheet.py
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
    / "AUD-18-01-refinement"
    / "screenshots"
)
OUT = BASE.parent / "contact_sheet_before_after.png"

THUMB_W = 250
LABEL_H = 24
PAD = 12

scenarios = sorted(p.stem for p in (BASE / "before").glob("*.png"))
columns = []
for name in scenarios:
    before = Image.open(BASE / "before" / f"{name}.png").convert("RGB")
    after = Image.open(BASE / "after" / f"{name}.png").convert("RGB")
    before = before.resize((THUMB_W, round(before.height * THUMB_W / before.width)))
    after = after.resize((THUMB_W, round(after.height * THUMB_W / after.width)))
    columns.append((name, before, after))

row_h = max(max(b.height, a.height) for _, b, a in columns)
sheet = Image.new(
    "RGB",
    (PAD + len(columns) * (THUMB_W * 2 + PAD + 6), LABEL_H * 2 + row_h + PAD * 2),
    (245, 245, 247),
)
draw = ImageDraw.Draw(sheet)
try:
    font = ImageFont.truetype("segoeui.ttf", 13)
except OSError:
    font = ImageFont.load_default()

x = PAD
for name, before, after in columns:
    draw.text((x, PAD), name, fill=(20, 20, 20), font=font)
    draw.text((x, PAD + LABEL_H), "BEFORE", fill=(150, 30, 30), font=font)
    draw.text(
        (x + THUMB_W + 6, PAD + LABEL_H),
        "AFTER",
        fill=(20, 120, 60),
        font=font,
    )
    sheet.paste(before, (x, PAD + LABEL_H * 2))
    sheet.paste(after, (x + THUMB_W + 6, PAD + LABEL_H * 2))
    x += THUMB_W * 2 + PAD + 6

sheet.save(OUT)
print(f"Wrote {OUT} ({sheet.width}x{sheet.height})")
