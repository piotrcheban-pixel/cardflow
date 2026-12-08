"""Аудит v11: репрезентативные карточки владельца (только чтение) для G8.

Печатает распределение длин вопросов basic-карточек и подбирает реальные
вопросы/ответы около заданных длин — их использует widget-харнесс
audit_v11_len_test.dart, чтобы мерить «типичную» карточку, а не выдуманную.
"""
import os
import sqlite3
import statistics

DB = os.path.expandvars(r'%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite')

TARGETS = (48, 73, 100, 140)


def main():
    con = sqlite3.connect('file:' + DB + '?mode=ro', uri=True)
    con.text_factory = str
    rows = con.execute(
        "select front, back, length(front) from cards "
        "where card_type='basic' and front is not null and front<>'' "
        "order by length(front)"
    ).fetchall()
    con.close()
    ls = [r[2] for r in rows]
    print('n =', len(ls))
    print('median =', statistics.median(ls))
    print('p25 =', ls[int(0.25 * len(ls))], 'p75 =', ls[int(0.75 * len(ls))])
    print('share<=60 =', round(100 * sum(1 for x in ls if x <= 60) / len(ls), 1), '%')
    print('share<=75 =', round(100 * sum(1 for x in ls if x <= 75) / len(ls), 1), '%')
    for t in TARGETS:
        f, b, n = min(rows, key=lambda r: abs(r[2] - t))
        print('--- target', t, 'actual', n)
        print('FRONT:', f)
        print('BACK :', b)


if __name__ == '__main__':
    main()
