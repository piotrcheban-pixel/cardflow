"""Аудит v12: снимок БД владельца ТОЛЬКО НА ЧТЕНИЕ.

Печатает счётчики таблиц, настройки приложения, распределение длин вопросов
basic-карточек и последние review_logs (доказательство, что аудит не писал в БД).

Запуск: python review_visual/tools/v12_db.py [tag]
Пишет review_visual/raw_v12/db_<tag>.txt.
"""
import os
import sqlite3
import statistics
import sys

DB = os.path.expandvars(r'%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite')


def main():
    tag = sys.argv[1] if len(sys.argv) > 1 else 'snap'
    out = []
    con = sqlite3.connect('file:' + DB + '?mode=ro', uri=True)
    con.text_factory = str
    cur = con.cursor()
    for t in ('decks', 'cards', 'review_logs', 'media', 'session_presets'):
        try:
            n = cur.execute(f'select count(*) from {t}').fetchone()[0]
            out.append(f'{t}: {n}')
        except sqlite3.Error as e:
            out.append(f'{t}: ERR {e}')

    out.append('--- app.settings ---')
    for row in cur.execute('select key, value_json from app_settings order by key').fetchall():
        out.append(f'{row[0]} = {str(row[1])[:300]}')

    out.append('--- basic front lengths ---')
    rows = cur.execute(
        "select length(front), front, back from cards "
        "where card_type='basic' and front is not null and front<>'' "
        "order by length(front)"
    ).fetchall()
    ls = [r[0] for r in rows]
    if ls:
        out.append(
            f'n={len(ls)} median={statistics.median(ls)} '
            f'p25={ls[int(0.25 * len(ls))]} p75={ls[int(0.75 * len(ls))]} '
            f'<=75={round(100 * sum(1 for x in ls if x <= 75) / len(ls), 1)}%'
        )
    out.append('--- nearest to 73 chars, without $ formulas ---')
    plain = [r for r in rows if '$' not in r[1] and '$' not in (r[2] or '')]
    for r in sorted(plain, key=lambda r: abs(r[0] - 73))[:6]:
        out.append(f'LEN={r[0]}: {r[1]}')
        out.append(f'   BACK: {r[2]}')

    out.append('--- last review_logs ---')
    try:
        for r in cur.execute(
            "select id, card_id, reviewed_at, rating, mode, scheduled_days, actual_days "
            "from review_logs order by reviewed_at desc limit 8"
        ):
            out.append(' | '.join(str(x) for x in r))
    except sqlite3.Error as e:
        out.append(f'ERR {e}')
    con.close()

    text = '\n'.join(out)
    path = os.path.join('review_visual', 'raw_v12', f'db_{tag}.txt')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)
    print(text)


if __name__ == '__main__':
    main()
