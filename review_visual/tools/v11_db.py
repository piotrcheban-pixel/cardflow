"""Аудит v11: снимок БД владельца ТОЛЬКО НА ЧТЕНИЕ (counts + последние review_logs).

Запуск: python review_visual/tools/v11_db.py [tag]
Пишет review_visual/raw_v11/db_<tag>.txt и печатает то же в stdout.
"""
import os
import sqlite3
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
    out.append('--- last review_logs ---')
    try:
        rows = cur.execute(
            "select id, card_id, rated_at, rating, mode, scheduled_days, actual_days "
            "from review_logs order by id desc limit 8"
        ).fetchall()
        for r in rows:
            out.append(' | '.join(str(x) for x in r))
    except sqlite3.Error as e:
        out.append(f'ERR {e}')
    out.append('--- app.settings ---')
    for row in cur.execute("select * from app_settings where key like 'app.settings%'").fetchall():
        out.append(f'{row[0]} = {row[1]}')
    con.close()
    text = '\n'.join(out)
    path = os.path.join('review_visual', 'raw_v11', f'db_{tag}.txt')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)
    print(text)


if __name__ == '__main__':
    main()
