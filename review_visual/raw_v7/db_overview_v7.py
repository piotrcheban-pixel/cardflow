"""Deck/card/media overview for the v7 audit."""
import os
import sqlite3

from PIL import Image

base = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow")
db = os.path.join(base, "cardflow.sqlite")
con = sqlite3.connect("file:" + db + "?mode=ro", uri=True)
print("--- decks ---")
for did, name in con.execute("select id, name from decks order by name"):
    total = con.execute("select count(*) from cards where deck_id=?", (did,)).fetchone()[0]
    withmedia = con.execute(
        "select count(distinct c.id) from cards c join media m on m.card_id=c.id "
        "where c.deck_id=?",
        (did,),
    ).fetchone()[0]
    due = con.execute(
        "select count(*) from cards where deck_id=? and state<>'new'", (did,)
    ).fetchone()[0]
    new = con.execute(
        "select count(*) from cards where deck_id=? and state='new'", (did,)
    ).fetchone()[0]
    print(f"{did[:8]} {name!r} total={total} withmedia={withmedia} review={due} new={new}")

print("--- image dimensions (first 18 media) ---")
rows = con.execute(
    "select m.id, m.path, m.size, c.deck_id, c.front from media m "
    "join cards c on c.id=m.card_id order by m.size desc limit 18"
).fetchall()
for mid, rel, size, deck, front in rows:
    p = os.path.join(base, rel.replace("/", os.sep))
    if os.path.exists(p):
        with Image.open(p) as im:
            print(
                f"{mid[:8]} {size:>8} {im.width}x{im.height} ar={im.width / im.height:.3f} "
                f"{im.mode} deck={deck[:8]} front={front[:50]!r}"
            )
    else:
        print(mid[:8], "MISSING", p)
