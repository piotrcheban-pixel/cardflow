"""Аудит v12: компактная выгрузка метрик v11_measure.py в одну строку на кадр."""
import json
import sys

KEYS = ('file', 'card', 'longest_empty_band_px', 'longest_empty_band_share',
        'longest_empty_band_card_share', 'ink_share', 'empty_bbox',
        'empty_rows_share', 'card_share_width')

for path in sys.argv[1:]:
    with open(path, encoding='utf-8') as fh:
        rows = json.load(fh)
    for r in rows:
        vals = [r.get(k) for k in KEYS]
        print('|'.join('' if v is None else str(v) for v in vals))
