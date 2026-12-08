"""Read-only: распределение длин вопроса/ответа в БД владельца (аудит v9).

Нужно, чтобы понять, насколько типична КОРОТКАЯ карточка (одна строка вопроса
на 2K при кегле 39,7 px ≈ до ~60 знаков в колонке 1116 px, при 90 % — до ~67).
Ничего не пишет: соединение открыто в режиме mode=ro.
"""
import os
import sqlite3

PATH = os.path.expandvars(
    r"%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite"
)
con = sqlite3.connect("file:" + PATH + "?mode=ro", uri=True)
cur = con.cursor()
rows = cur.execute(
    "select front, back, card_type from cards where suspended = 0"
).fetchall()
print("cards:", len(rows))
rows = [r for r in rows if r[2] in (None, "", "basic") and (r[0] or "").strip()]
print("basic with front:", len(rows))
fl = sorted(len(r[0].strip()) for r in rows)
bl = sorted(len((r[1] or "").strip()) for r in rows)


def pct(values, q):
    if not values:
        return 0
    idx = min(len(values) - 1, int(q * len(values)))
    return values[idx]


for label, vals in (("front", fl), ("back", bl)):
    n = len(vals)
    print(
        f"{label}: n={n} median={pct(vals,0.5)} p25={pct(vals,0.25)} "
        f"p75={pct(vals,0.75)} max={vals[-1] if vals else 0}"
    )
    for limit in (40, 50, 60, 67, 80, 100):
        share = 100.0 * sum(1 for v in vals if v <= limit) / n if n else 0
        print(f"  <= {limit:3d} chars: {share:5.1f} %")
con.close()
