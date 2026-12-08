"""REDESIGN-27: измерение счётчиков фильтров на реальных Flutter-рендерах.

Находит полосу фильтров (строка синего выбранного чипа) и белые бейджи-счётчики
внутри неё. Печатает физический и логический размер каждого бейджа, высоту чипа
и смещение центра бейджа от центра чипа.

    python tool/redesign27/badge_metrics.py
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SHOTS = ROOT / "Redesign" / "audit" / "final" / "home" / "r27"


def blue_mask(a: np.ndarray) -> np.ndarray:
    return (
        (np.abs(a[:, :, 0].astype(int) - 0x31) < 10)
        & (np.abs(a[:, :, 1].astype(int) - 0x5D) < 10)
        & (np.abs(a[:, :, 2].astype(int) - 0xEB) < 10)
    )


def row_groups(rows: np.ndarray) -> list[tuple[int, int]]:
    if len(rows) == 0:
        return []
    groups: list[tuple[int, int]] = []
    start = prev = int(rows[0])
    for row in rows[1:]:
        row = int(row)
        if row - prev > 3:
            groups.append((start, prev))
            start = row
        prev = row
    groups.append((start, prev))
    return groups


def white_runs(mask: np.ndarray, min_white: int = 3) -> list[tuple[int, int]]:
    cols = np.where(mask.sum(axis=0) > min_white)[0]
    if len(cols) == 0:
        return []
    runs: list[tuple[int, int]] = []
    start = prev = int(cols[0])
    for col in cols[1:]:
        col = int(col)
        if col - prev > 2:
            runs.append((start, prev))
            start = col
        prev = col
    runs.append((start, prev))
    return runs


def badges_in_band(band: np.ndarray) -> list[dict[str, float]]:
    white = (
        (band[:, :, 0] > 248) & (band[:, :, 1] > 248) & (band[:, :, 2] > 248)
    )
    found: list[dict[str, float]] = []
    for x0, x1 in white_runs(white):
        if not (16 <= x1 - x0 + 1 <= 60):
            continue
        sub = white[:, x0 : x1 + 1]
        rows = np.where(sub.sum(axis=1) > 0)[0]
        if len(rows) == 0:
            continue
        y0, y1 = int(rows.min()), int(rows.max())
        w, h = x1 - x0 + 1, y1 - y0 + 1
        if not (16 <= w <= 60 and 18 <= h <= 80):
            continue
        found.append(
            {
                "x": (x0 + x1) / 2,
                "y": (y0 + y1) / 2,
                "w": w,
                "h": h,
            }
        )
    return found


def measure(path: Path) -> dict[str, object]:
    img = Image.open(path).convert("RGB")
    a = np.array(img)
    height, width = a.shape[:2]
    logical_width = int(path.stem.split("_")[1].split("x")[0])
    dpr = 2 if logical_width < 800 else 1
    chip_band_min = 60 if dpr == 2 else 28
    chip_band_max = 76 if dpr == 2 else 40

    blue = blue_mask(a)
    groups = row_groups(np.where(blue.sum(axis=1) > 20)[0])
    best: dict[str, object] | None = None
    for top, bottom in groups:
        if not (chip_band_min <= bottom - top + 1 <= chip_band_max):
            continue
        band = a[top : bottom + 1]
        badges = badges_in_band(band)
        if len(badges) < 2:
            continue
        largest = max(b["w"] * b["h"] for b in badges)
        badges = [b for b in badges if b["w"] * b["h"] >= largest * 0.4]
        chip_h = bottom - top + 1
        centers = [b["y"] + top for b in badges]
        offset = max(abs(c - (top + bottom) / 2) for c in centers)
        if best is None or len(badges) > len(best["badges"]):
            best = {
                "chip_band_px": chip_h,
                "chip_band_logical": round(chip_h / dpr, 1),
                "badges": badges,
                "max_center_offset_px": round(offset, 1),
            }
    if best is None:
        return {"file": path.name, "error": "filter band not found"}
    badges = best["badges"]
    return {
        "file": path.name,
        "dpr": dpr,
        "chip_band_px": best["chip_band_px"],
        "chip_band_logical": best["chip_band_logical"],
        "badges_px": [
            {
                "w": b["w"],
                "h": b["h"],
                "w_logical": round(b["w"] / dpr, 2),
                "h_logical": round(b["h"] / dpr, 2),
                "aspect": round(b["w"] / b["h"], 2),
            }
            for b in badges
        ],
        "max_center_offset_px": best["max_center_offset_px"],
    }


def main() -> int:
    result: dict[str, list[dict[str, object]]] = {}
    for phase in ("before", "after"):
        folder = SHOTS / phase
        if not folder.exists():
            continue
        result[phase] = [measure(p) for p in sorted(folder.glob("*.png"))]
    print(json.dumps(result, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
