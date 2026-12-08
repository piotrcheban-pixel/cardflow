"""Cards of one deck in list order with media info (read-only)."""
import json
import os
import sqlite3

p = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite")
c = sqlite3.connect("file:" + p + "?mode=ro", uri=True)
name = os.environ.get("DECK_NAME", "Вопросы для подготовки")
deck = c.execute("select id from decks where name=?", (name,)).fetchone()
print("DECK", name, deck)
rows = c.execute(
    "select id, front, back, card_type, media_json, created_at, state, "
    "coalesce(occlusion_json,'') from cards where deck_id=? "
    "order by created_at asc",
    (deck[0],),
).fetchall()
media_dir = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow")
for i, (cid, front, back, ctype, mj, created, state, occ) in enumerate(rows):
    ids = []
    try:
        data = json.loads(mj or "[]")
        if isinstance(data, list):
            ids = data
        elif isinstance(data, dict):
            ids = (data.get("question") or []) + (data.get("answer") or [])
    except Exception:  # noqa: BLE001
        pass
    kinds = []
    for mid in ids:
        for ext in ("png", "jpg", "jpeg", "webp"):
            meta = os.path.join(media_dir, "media", f"{mid}.{ext}.meta.json")
            if os.path.exists(meta):
                try:
                    kinds.append(json.load(open(meta, encoding="utf-8")).get("kind"))
                except Exception:  # noqa: BLE001
                    kinds.append("?")
                break
    print(
        f"{i:02d} {cid[:8]} type={ctype} media={len(ids)} kinds={kinds} "
        f"occ={len(occ)} state={state} front={front[:55]!r}"
    )
