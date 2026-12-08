"""REDESIGN-17 WAVE 3: манифест реальных Flutter-рендеров (audit-only).

Запуск:
  python tool/audit17/manifest.py

Пишет `Redesign/audit/fixes/wave3/screenshots/manifest.tsv`:
mode / state / case / bytes / file. Порядок — mode, state, case.
"""

from __future__ import annotations

import csv
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SHOTS = ROOT / "Redesign" / "audit" / "fixes" / "wave3" / "screenshots"


def row_for(path: Path) -> tuple[str, str, str, int, str]:
    relative = path.relative_to(SHOTS).as_posix()
    parts = relative.split("/")
    if parts[0] == "typography":
        mode, state, case = "typography", "probe", path.stem
    elif len(parts) == 3:
        mode, state, case = parts[0], parts[1], path.stem
    else:
        raise SystemExit(f"Неожиданный путь рендера: {relative}")
    return mode, state, case, path.stat().st_size, relative


def main() -> None:
    rows = sorted(
        (row_for(path) for path in SHOTS.rglob("*.png")),
        key=lambda row: (row[0], row[1], row[2]),
    )
    target = SHOTS / "manifest.tsv"
    with target.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", quoting=csv.QUOTE_ALL)
        writer.writerow(["mode", "state", "case", "bytes", "file"])
        writer.writerows(rows)
    print(f"{target} — {len(rows)} рендеров")


if __name__ == "__main__":
    main()
