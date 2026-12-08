"""Cards with media + image dimensions for the v7 audit (read-only)."""
import os
import sqlite3

from PIL import Image

db = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite")
con = sqlite3.connect("file:" + db + "?mode=ro", uri=True)
print("media rows", con.execute("select count(*) from media").fetchone()[0])
rows = con.execute(
    "select m.card_id, m.path, m.size, m.mime_type, c.deck_id, c.front, c.back, "
    "coalesce(c.media_json,'') from media m join cards c on c.id = m.card_id "
    "order by m.size desc limit 25"
).fetchall()
for card_id, path, size, mime, deck_id, front, back, media_json in rows:
    dims = "?"
    if os.path.exists(path):
        try:
            with Image.open(path) as im:
                dims = f"{im.width}x{im.height} ar={im.width / im.height:.3f}"
        except Exception as exc:  # noqa: BLE001
            dims = f"ERR {exc}"
    else:
        dims = "MISSING_FILE"
    print(
        f"CARD {card_id[:8]} deck={deck_id[:8]} size={size} {mime} dims={dims}\n"
        f"   front={front[:60]!r}\n   back={back[:40]!r}\n   media_json={media_json[:120]}"
    )
print("--- media per deck ---")
for row in con.execute(
    "select c.deck_id, count(*) from media m join cards c on c.id=m.card_id "
    "group by c.deck_id order by 2 desc"
):
    print("DECKMEDIA", row)
