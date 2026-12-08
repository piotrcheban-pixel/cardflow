"""Read-only inspection of the live CardFlow SQLite DB (audit evidence only)."""
import json
import os
import sqlite3
import sys

sys.stdout.reconfigure(encoding="utf-8")
DB = os.path.join(os.environ["APPDATA"], "ru.example", "cardflow", "cardflow", "cardflow.sqlite")


def connect():
    uri = "file:" + DB.replace("\\", "/") + "?mode=ro"
    con = sqlite3.connect(uri, uri=True)
    con.row_factory = sqlite3.Row
    return con


def dump(con, sql, title, limit=100):
    print(f"\n## {title}")
    try:
        rows = con.execute(sql).fetchall()
    except Exception as e:  # noqa: BLE001
        print("ERR", e)
        return
    for r in rows[:limit]:
        print(json.dumps(dict(r), ensure_ascii=False))


def main():
    con = connect()
    print("DB:", DB, "size:", os.path.getsize(DB))
    dump(con, "select name from sqlite_master where type='table' order by name", "TABLES")
    dump(con, "select name, sql from sqlite_master where type='table' order by name", "SCHEMA", 30)
    dump(con, "select id, name, archived_at, created_at from decks order by created_at", "DECKS")
    dump(con, "select deck_id, count(*) n, sum(case when state='new' then 1 else 0 end) new_n, "
              "sum(case when state='learning' then 1 else 0 end) learn_n, "
              "sum(case when state='review' then 1 else 0 end) rev_n from cards group by deck_id", "CARD COUNTS")
    dump(con, "select id, deck_id, provider, status, cards_count, error_code, created_at, finished_at "
              "from generation_jobs order by created_at desc limit 8", "GENERATION JOBS")
    dump(con, "select * from app_settings", "SETTINGS")
    dump(con, "select id, deck_id, card_type, front, back, media_json, occlusion_json from cards "
              "where deck_id='91af5425-f61b-4a40-9aa7-bee4ff54d0eb' order by rowid limit 6", "CARD SAMPLE")
    dump(con, "select count(*) n, min(created_at), max(created_at) from review_logs", "REVIEW LOGS")
    con.close()


if __name__ == "__main__":
    main()
