"""Аудит v12: найти cloze/basic карточку по подстроке (read-only) — для сверки
длины вопроса живой карточки «Ленты» с БД владельца.
"""
import os
import sqlite3
import sys

DB = os.path.expandvars(r'%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite')
needle = sys.argv[1] if len(sys.argv) > 1 else 'Сопротивления'
con = sqlite3.connect('file:' + DB + '?mode=ro', uri=True)
con.text_factory = str
rows = con.execute(
    "select card_type, length(front), front, back from cards where front like ? "
    "order by length(front)",
    ('%' + needle + '%',),
).fetchall()
out = [f'needle={needle} rows={len(rows)}']
for t, n, f, b in rows:
    out.append(f'[{t}] len={n} front={f!r} back={b!r}')
con.close()
text = '\n'.join(out)
with open(os.path.join('review_visual', 'raw_v12', 'find_card.txt'), 'w',
          encoding='utf-8') as fh:
    fh.write(text)
print(f'rows={len(rows)} written')
