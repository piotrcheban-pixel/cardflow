"""Аудит v11: сколько карточек владельца попадают в зону «одна строка» (2K/G8).

Только чтение БД. Одна строка при 2K (карточка 1675 лог. px, вопрос 39,68 px):
эмпирически до ~78 знаков; карточки с формулой на лицевой стороне получают
внутри CardContentView кнопку «Следующий шаг» (latex_text.dart:106-111) и
поэтому выше — их полоса меньше. Печатается распределение по этим группам.
"""
import os
import sqlite3

DB = os.path.expandvars(r'%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite')


def main():
    con = sqlite3.connect('file:' + DB + '?mode=ro', uri=True)
    con.text_factory = str
    rows = con.execute(
        "select front from cards where card_type='basic' "
        "and front is not null and front<>''"
    ).fetchall()
    con.close()
    n = len(rows)
    one_line = [r[0] for r in rows if len(r[0]) <= 78]
    one_line_plain = [f for f in one_line if '$' not in f]
    one_line_math = [f for f in one_line if '$' in f]
    lines = [
        'n = ' + str(n),
        f'<=78 знаков: {len(one_line)} ({100.0 * len(one_line) / n:.1f} %)',
        f'  без формул: {len(one_line_plain)} '
        f'({100.0 * len(one_line_plain) / n:.1f} %)',
        f'  с формулами (кнопка «Следующий шаг»): {len(one_line_math)} '
        f'({100.0 * len(one_line_math) / n:.1f} %)',
        f'>78 знаков: {n - len(one_line)} '
        f'({100.0 * (n - len(one_line)) / n:.1f} %)',
    ]
    text = '\n'.join(lines)
    path = os.path.join('review_visual', 'raw_v11', 'len_share.txt')
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)
    print(text)


if __name__ == '__main__':
    main()
