"""Аудит v12: реальные карточки владельца (read-only) для «медианного» гейта.

Печатает распределение длин вопросов basic-карточек и подбирает реальные
вопросы/ответы около заданных длин — их использует widget-харнесс
audit_v12_len_test.dart. Формул (символ `$`) в вопросе и ответе нет.
"""
import os
import sqlite3
import statistics

DB = os.path.expandvars(r'%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite')
TARGETS = (48, 73, 100, 139)


def main():
    con = sqlite3.connect('file:' + DB + '?mode=ro', uri=True)
    con.text_factory = str
    rows = con.execute(
        "select front, back, length(front) from cards "
        "where card_type='basic' and front is not null and front<>'' "
        "order by length(front)"
    ).fetchall()
    con.close()
    out = []
    ls = [r[2] for r in rows]
    out.append(f'n = {len(ls)}')
    out.append(f'median = {statistics.median(ls)}')
    out.append(f'p25 = {ls[int(0.25 * len(ls))]} p75 = {ls[int(0.75 * len(ls))]}')
    plain = [r for r in rows if '$' not in r[0] and '$' not in (r[1] or '')]
    out.append(f'no-formula cards = {len(plain)}')
    for t in TARGETS:
        f, b, n = min(plain, key=lambda r: abs(r[2] - t))
        out.append(f'--- target {t} actual {n}')
        out.append(f'FRONT: {f}')
        out.append(f'BACK : {b}')
    text = '\n'.join(out)
    os.makedirs(os.path.join('review_visual', 'raw_v12'), exist_ok=True)
    with open(os.path.join('review_visual', 'raw_v12', 'real_cards.txt'), 'w',
              encoding='utf-8') as fh:
        fh.write(text)
    print(len(text), 'bytes written')



if __name__ == '__main__':
    main()
