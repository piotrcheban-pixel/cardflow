"""Kind census of media metadata (read-only)."""
import glob
import json
import os
import sqlite3
from collections import Counter

base = os.path.expandvars(r"%APPDATA%\ru.example\cardflow\cardflow")
p = os.path.join(base, "cardflow.sqlite")
c = sqlite3.connect("file:" + p + "?mode=ro", uri=True)
kinds = {}
for meta in glob.glob(os.path.join(base, "media", "*.meta.json")):
    mid = os.path.basename(meta).split(".")[0]
    try:
        data = json.load(open(meta, encoding="utf-8"))
    except Exception:  # noqa: BLE001
        continue
    kinds[mid] = (data.get("kind"), data.get("provider"), data.get("isPlaceholder"))
print("KIND COUNTS:", Counter(k[0] for k in kinds.values()))
print("--- decks: kinds of their media ---")
decks = {r[0]: r[1] for r in c.execute("select id, name from decks")}
per_deck = {}
for cid, deck_id, front, mj in c.execute("select id, deck_id, front, media_json from cards"):
    ids = []
    try:
        data = json.loads(mj or "[]")
        if isinstance(data, list):
            ids = data
        elif isinstance(data, dict):
            ids = (data.get("question") or []) + (data.get("answer") or [])
    except Exception:  # noqa: BLE001
        pass
    for mid in ids:
        kind = kinds.get(mid, (None,))[0]
        per_deck.setdefault((decks.get(deck_id, "?"), kind), 0)
        per_deck[(decks.get(deck_id, "?"), kind)] += 1
for (deck, kind), n in sorted(per_deck.items()):
    print(f"{deck!r} kind={kind} n={n}")
print("--- first non-diagram cards ---")
shown = 0
for cid, deck_id, front, mj in c.execute("select id, deck_id, front, media_json from cards"):
    ids = []
    try:
        data = json.loads(mj or "[]")
        if isinstance(data, list):
            ids = data
        elif isinstance(data, dict):
            ids = (data.get("question") or []) + (data.get("answer") or [])
    except Exception:  # noqa: BLE001
        pass
    ks = [kinds.get(m, (None,))[0] for m in ids]
    if any(k in ("photo", "illustration") for k in ks):
        print(f"{cid[:8]} deck={decks.get(deck_id)!r} kinds={ks} front={front[:60]!r}")
        shown += 1
        if shown >= 12:
            break
