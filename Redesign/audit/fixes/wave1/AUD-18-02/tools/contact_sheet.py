from PIL import Image, ImageDraw, ImageFont
import os

base = r"Redesign/audit/fixes/wave1/AUD-18-02"
rows = [
    ("Classic 320x720 100%", "classic_formula_320x720_100pct.png"),
    ("Classic 320x720 130%", "classic_formula_320x720_130pct.png"),
    ("Classic 320x720 150% (repro)", "classic_formula_320x720_150pct.png"),
    ("Classic 360x800 150%", "classic_formula_360x800_150pct.png"),
    ("Classic display 320x720 150%", "classic_display_320x720_150pct.png"),
    ("Feed 320x720 150%", "feed_formula_320x720_150pct.png"),
    ("Study Test 320x720 150%", "study_test_formula_320x720_150pct.png"),
    ("Study True/False 320x720 150%", "study_truefalse_formula_320x720_150pct.png"),
]
target_h = 360
pad = 12
label_h = 26
font = ImageFont.load_default(size=16)
try:
    title_font = ImageFont.load_default(size=18)
except Exception:
    title_font = font

thumbs = []
for label, name in rows:
    b = Image.open(f"{base}/before/{name}").convert("RGB")
    a = Image.open(f"{base}/after/{name}").convert("RGB")
    scale = target_h / b.height
    bw, bh = int(b.width * scale), target_h
    aw, ah = int(a.width * scale), target_h
    b = b.resize((bw, bh), Image.LANCZOS)
    a = a.resize((aw, ah), Image.LANCZOS)
    thumbs.append((label, b, a))

col_w_before = max(t[1].width for t in thumbs)
col_w_after = max(t[2].width for t in thumbs)
header_h = 34
width = pad + col_w_before + pad * 2 + col_w_after + pad
height = header_h + len(thumbs) * (target_h + label_h + pad) + pad
sheet = Image.new("RGB", (width, height), (245, 244, 240))
draw = ImageDraw.Draw(sheet)
draw.text((pad, 8), "AUD-18-02: before (legacy Math in WidgetSpan)", fill=(140, 30, 30), font=title_font)
draw.text((pad + col_w_before + pad * 2, 8), "after (MathFormulaView)", fill=(20, 90, 60), font=title_font)
y = header_h
for label, b, a in thumbs:
    draw.text((pad, y), label, fill=(30, 30, 30), font=font)
    y += label_h
    sheet.paste(b, (pad, y))
    sheet.paste(a, (pad + col_w_before + pad * 2, y))
    y += target_h + pad
sheet.save(f"{base}/contact_sheet_before_after.png")
print("sheet", sheet.size)

# Прокрутка: начало и конец (after)
start = Image.open(f"{base}/after/classic_long_formula_320x720_150pct_start.png").convert("RGB")
end = Image.open(f"{base}/after/classic_long_formula_320x720_150pct_end.png").convert("RGB")
h = 640
start = start.resize((int(start.width * h / start.height), h), Image.LANCZOS)
end = end.resize((int(end.width * h / end.height), h), Image.LANCZOS)
sheet = Image.new("RGB", (start.width * 2 + 12 * 3, h + 60), (245, 244, 240))
draw = ImageDraw.Draw(sheet)
draw.text((12, 10), "long formula: scroll start", fill=(30, 30, 30), font=font)
draw.text((start.width + 36, 10), "long formula: scroll end", fill=(30, 30, 30), font=font)
sheet.paste(start, (12, 44))
sheet.paste(end, (start.width + 36, 44))
sheet.save(f"{base}/contact_sheet_long_formula_scroll.png")
print("scroll sheet", sheet.size)
