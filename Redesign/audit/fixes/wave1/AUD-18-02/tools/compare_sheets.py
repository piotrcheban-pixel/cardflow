from PIL import Image, ImageDraw, ImageFont
import os

base = r"Redesign/audit/fixes/wave1/AUD-18-02"
pairs = [
    ("compare_classic_320x720_150pct.png", "classic_formula_320x720_150pct.png", "Classic 320x720 150%: before | after (AUD-18-02 repro)"),
    ("compare_classic_320x720_100pct.png", "classic_formula_320x720_100pct.png", "Classic 320x720 100%: before | after (fitting, parity)"),
    ("compare_classic_320x720_130pct.png", "classic_formula_320x720_130pct.png", "Classic 320x720 130%: before | after (fitting, parity)"),
    ("compare_classic_360x800_150pct.png", "classic_formula_360x800_150pct.png", "Classic 360x800 150%: before | after (fitting, parity)"),
    ("compare_classic_display_320x720_150pct.png", "classic_display_320x720_150pct.png", "Classic display 320x720 150%: before | after (local scroll)"),
    ("compare_feed_320x720_150pct.png", "feed_formula_320x720_150pct.png", "Feed 320x720 150%: before | after"),
    ("compare_study_test_320x720_150pct.png", "study_test_formula_320x720_150pct.png", "Study Test 320x720 150%: before | after"),
    ("compare_study_truefalse_320x720_150pct.png", "study_truefalse_formula_320x720_150pct.png", "Study True/False 320x720 150%: before | after"),
]
font = ImageFont.load_default(size=18)
for out, name, title in pairs:
    b = Image.open(f"{base}/before/{name}").convert("RGB")
    a = Image.open(f"{base}/after/{name}").convert("RGB")
    header = 76
    gap = 16
    sheet = Image.new("RGB", (b.width + a.width + gap * 3, max(b.height, a.height) + header + gap), (245, 244, 240))
    draw = ImageDraw.Draw(sheet)
    draw.text((gap, 8), title, fill=(30, 30, 30), font=font)
    draw.text((gap, 40), "BEFORE", fill=(150, 40, 40), font=font)
    draw.text((gap * 2 + b.width, 40), "AFTER", fill=(20, 100, 60), font=font)
    sheet.paste(b, (gap, header))
    sheet.paste(a, (gap * 2 + b.width, header))
    sheet.save(f"{base}/{out}")
    print(out, sheet.size)
