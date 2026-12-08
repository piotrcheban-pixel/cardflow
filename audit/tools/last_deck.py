import json
import os
import sqlite3
import sys

sys.stdout.reconfigure(encoding="utf-8")
db = os.path.join(os.environ["APPDATA"], "ru.example", "cardflow", "cardflow", "cardflow.sqlite")
con = sqlite3.connect("file:" + db.replace("\\", "/") + "?mode=ro", uri=True)
con.row_factory = sqlite3.Row
print("DECKS (latest):")
for r in con.execute("select id,name,created_at from decks order by created_at desc limit 3"):
    print(json.dumps(dict(r), ensure_ascii=False))
deck = con.execute("select id,name from decks order by created_at desc limit 1").fetchone()
if deck:
    print("CARDS of", deck["name"], deck["id"])
    for r in con.execute(
        "select id, substr(front,1,70) front, media_json from cards where deck_id=? order by created_at",
        (deck["id"],),
    ):
        print(json.dumps(dict(r), ensure_ascii=False))
    print("MEDIA rows:")
    for r in con.execute(
        "select m.id,m.card_id,m.path,m.size from media m join cards c on c.id=m.card_id where c.deck_id=?",
        (deck["id"],),
    ):
        print(json.dumps(dict(r), ensure_ascii=False))
