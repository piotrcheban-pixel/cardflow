"""AUD-18-03 + AUD-18-05: попиксельное сравнение рендеров «до/после».

Проверяет паритет сценариев, которые не должны были измениться
(Practice, Feed End, Feed Time Up, non-compact 100 %), и фиксирует изменения
остальных. Запуск из корня пакета:
  python tool/audit23/compare_renders.py
"""

from pathlib import Path

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[2]
BASE = (
    ROOT
    / "Redesign"
    / "audit"
    / "fixes"
    / "wave1"
    / "AUD-18-03-05"
)
SHOTS = BASE / "screenshots"
OUT = BASE / "evidence" / "pixel-diff.tsv"

UNCHANGED = (
    "practice_",
    "feed_end_",
    "feed_timeup_",
    "classic_320x720_100",
    "classic_1280x800_100",
)

lines = ["scenario\tchanged_pixels\ttotal_pixels\tchanged_percent\tverdict"]
for path in sorted((SHOTS / "before").glob("*.png")):
    name = path.stem
    after_path = SHOTS / "after" / path.name
    if not after_path.exists():
        lines.append(f"{name}\t-\t-\t-\tmissing-after")
        continue
    before = Image.open(path).convert("RGB")
    after = Image.open(after_path).convert("RGB")
    if before.size != after.size:
        lines.append(f"{name}\t-\t-\t-\tsize-mismatch:{before.size}->{after.size}")
        continue
    diff = ImageChops.difference(before, after).convert("L")
    total = before.width * before.height
    # L-гистограмма: bin 0 — число полностью совпадающих пикселей.
    changed = total - diff.histogram()[0]
    expected_unchanged = name.startswith(UNCHANGED)
    verdict = "unchanged" if changed == 0 else "changed"
    if expected_unchanged and changed != 0:
        verdict = "CHANGED-BUT-EXPECTED-SAME"
    if not expected_unchanged and changed == 0:
        verdict = "SAME-BUT-EXPECTED-CHANGE"
    lines.append(
        f"{name}\t{changed}\t{total}\t{changed * 100 / total:.3f}\t{verdict}"
    )

OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text("\n".join(lines) + "\n", encoding="utf-8")
print("\n".join(lines))

