"""Dimensions of media belonging to a card (read-only)."""
import json
import os
import sqlite3

from PIL import Image

base = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow")
con = sqlite3.connect("file:" + os.path.join(base, "cardflow.sqlite") + "?mode=ro", uri=True)
card = os.environ.get("CARD_ID", "176b23ea")
rows = con.execute(
    "select id, card_id, path, mime_type, size from media where card_id like ?", (card + "%",)
).fetchall()
for mid, cid, rel, mime, size in rows:
    p = os.path.join(base, rel.replace("/", os.sep))
    dims = "?"
    if os.path.exists(p):
        with Image.open(p) as im:
            dims = f"{im.width}x{im.height} ar={im.width / im.height:.3f} {im.mode}"
    meta = p + ".meta.json"
    kind = None
    if os.path.exists(meta):
        kind = json.load(open(meta, encoding="utf-8")).get("kind")
    print(f"{mid} {mime} {size} {dims} kind={kind} path={rel}")
