"""Аудит v12: схема интересующих таблиц БД (read-only)."""
import os
import sqlite3

DB = os.path.expandvars(r'%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite')
con = sqlite3.connect('file:' + DB + '?mode=ro', uri=True)
cur = con.cursor()
for name, sql in cur.execute(
    "select name, sql from sqlite_master where type='table' "
    "and name in ('app_settings','cards','review_logs') order by name"
).fetchall():
    print(name)
    print(sql)
    print('---')
con.close()
