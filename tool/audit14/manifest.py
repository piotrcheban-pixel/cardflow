"""Манифест скриншотов аудита REDESIGN-14 (audit-only)."""

from __future__ import annotations

import hashlib
import csv
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SHOTS = ROOT / "Redesign" / "audit" / "final" / "screenshots"
OUT = ROOT / "Redesign" / "audit" / "final" / "evidence" / "screenshots_manifest.csv"


def main() -> None:
    rows = []
    for path in sorted(SHOTS.rglob("*.png")):
        with Image.open(path) as image:
            width, height = image.size
        digest = hashlib.sha256(path.read_bytes()).hexdigest()[:16]
        rows.append(
            {
                "path": path.relative_to(ROOT).as_posix(),
                "width": width,
                "height": height,
                "bytes": path.stat().st_size,
                "sha256_16": digest,
            }
        )
    OUT.parent.mkdir(parents=True, exist_ok=True)
    with OUT.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0]))
        writer.writeheader()
        writer.writerows(rows)
    print(f"{OUT.relative_to(ROOT)}: {len(rows)} PNG")


if __name__ == "__main__":
    main()
