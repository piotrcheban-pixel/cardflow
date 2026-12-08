import json
import os
import sqlite3
import sys

sys.stdout.reconfigure(encoding="utf-8")
db = os.path.join(os.environ["APPDATA"], "ru.example", "cardflow", "cardflow", "cardflow.sqlite")
con = sqlite3.connect("file:" + db.replace("\\", "/") + "?mode=ro", uri=True)
con.row_factory = sqlite3.Row
q = sys.argv[1] if len(sys.argv) > 1 else "Годунов"
for r in con.execute(
    "select id, substr(front,1,120) front, substr(back,1,80) back, state from cards where front like ?",
    (f"%{q}%",),
):
    print(json.dumps(dict(r), ensure_ascii=False))
