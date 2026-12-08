"""Read-only dump of the CardFlow app database for the v7 visual audit."""
import os
import sqlite3

path = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite")
print("DB", path, os.path.exists(path))
con = sqlite3.connect("file:" + path + "?mode=ro", uri=True)
print("--- decks ---")
for row in con.execute("select id, name from decks order by name"):
    print("DECK", row)
print("--- counts ---")
for t in ("cards", "review_logs", "media", "decks"):
    try:
        print(t, con.execute(f"select count(*) from {t}").fetchone()[0])
    except Exception as exc:  # noqa: BLE001
        print(t, "ERR", exc)
print("--- cards ---")
q = (
    "select id, deck_id, substr(front,1,70), substr(back,1,50), card_type, "
    "coalesce(media_json,''), coalesce(occlusion_json,''), state "
    "from cards order by rowid limit 40"
)
for row in con.execute(q):
    print("CARD", row)
print("--- app_settings ---")
for row in con.execute("select key, substr(value,1,300) from app_settings"):
    print("SET", row)
print("--- media ---")
for row in con.execute("select id, card_id, path, mime from media limit 20"):
    print("MEDIA", row)
