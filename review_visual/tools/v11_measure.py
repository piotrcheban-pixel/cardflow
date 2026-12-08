"""Аудит v11: замеры пустоты карточки и перевод полосы в % полной высоты.

Использует ровно те же метрики, что v8_measure.py (bbox, чернила, доля пустых
строк, самая длинная сплошная пустая полоса), и дополнительно печатает полосу
в % ПОЛНОЙ высоты карточки (норма гейта ≤30 %), как в GATES_V4.md.

Запуск: python review_visual/tools/v11_measure.py <png>...
"""
import importlib.util
import json
import os
import sys

_here = os.path.dirname(os.path.abspath(__file__))


def _load(name):
    spec = importlib.util.spec_from_file_location(name, os.path.join(_here, name + ".py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


v8 = _load("v8_measure")


def measure(path):
    out = v8.measure(path)
    card = out.get("card")
    if card and out.get("longest_empty_band_px") is not None:
        ch = int(card.split("x")[1])
        band = out["longest_empty_band_px"]
        out["longest_empty_band_card_share"] = round(100.0 * band / ch, 1)
        out["card_h"] = ch
    return out


def main():
    rows = [measure(p) for p in sys.argv[1:]]
    print(json.dumps(rows, ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
