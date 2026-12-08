"""Аудит v11: таблица замеров пустоты из JSON v11_measure.py.

Запуск: python review_visual/tools/v11_table.py <json> [...]
"""
import json
import sys


def main():
    rows = []
    for path in sys.argv[1:]:
        with open(path, encoding='utf-8') as f:
            rows.extend(json.load(f))
    head = ('file', 'card', 'W%', 'band_px', 'inner%', 'card%', 'ink%', 'bbox%')
    print(f'{head[0]:34s} {head[1]:10s} {head[2]:>5s} {head[3]:>7s} '
          f'{head[4]:>6s} {head[5]:>6s} {head[6]:>5s} {head[7]:>6s}')
    for r in rows:
        if r.get('card') is None:
            print(f"{r['file']:34s} {'NO CARD':10s}")
            continue
        print(
            f"{r['file']:34s} {r['card']:10s} "
            f"{r.get('card_share_width', 0):5.1f} "
            f"{r.get('longest_empty_band_px', -1):7d} "
            f"{r.get('longest_empty_band_share', 0):6.1f} "
            f"{r.get('longest_empty_band_card_share', 0):6.1f} "
            f"{r.get('ink_share', 0):5.2f} "
            f"{r.get('empty_bbox', 0):6.1f}"
        )


if __name__ == '__main__':
    main()
