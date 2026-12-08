import os
import sqlite3

p = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite")
con = sqlite3.connect("file:" + p + "?mode=ro", uri=True)
print([r[0] for r in con.execute("select name from sqlite_master where type='table'")])
print("cards columns:", [c[1] for c in con.execute("pragma table_info(cards)")])
