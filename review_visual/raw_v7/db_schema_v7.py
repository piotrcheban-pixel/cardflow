"""Schema + card type/media overview (read-only)."""
import sqlite3, os

p = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite")
c = sqlite3.connect("file:" + p + "?mode=ro", uri=True)
print("TABLES:", [r[0] for r in c.execute("select name from sqlite_master where type='table' order by name")])
print("MEDIA COLS:", [r[1] for r in c.execute("pragma table_info(media)")])
print("CARDS COLS:", [r[1] for r in c.execute("pragma table_info(cards)")])
print("--- decks with media: card types and occlusion ---")
for row in c.execute(
    "select c.deck_id, d.name, c.id, c.card_type, "
    "length(coalesce(c.occlusion_json,'')) as occ, substr(coalesce(c.media_json,''),1,90) "
    "from cards c join decks d on d.id=c.deck_id "
    "where c.media_json not in ('[]','') order by d.name limit 40"
):
    print(row)
print("--- kinematika cards ---")
for row in c.execute(
    "select c.id, c.card_type, c.front, length(coalesce(c.occlusion_json,'')), substr(coalesce(c.media_json,''),1,80) "
    "from cards c join decks d on d.id=c.deck_id where d.name='Кинематика' limit 16"
):
    print(row)
