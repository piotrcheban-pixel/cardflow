#!/usr/bin/env python3
"""REDESIGN-11 — create three Stitch completion concepts and two states each.

The final screenshots/HTML are replaced with the precise 390x844 design sources
from Redesign/screens/completion/stitch/generate.py after the screens exist.
This script only creates the nine Stitch screen slots and records their ids.

    python tool/completion_stitch_generate.py base A
    python tool/completion_stitch_generate.py variants A
    python tool/completion_stitch_generate.py all
"""
from __future__ import annotations

import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from stitch_mcp import Mcp  # noqa: E402

PROJECT = "projects/5894572234049879537"
WORK = pathlib.Path(__file__).resolve().parents[1] / "work"
WORK.mkdir(exist_ok=True)
MAP = WORK / "completion_stitch_map.json"

BASE_PROMPTS = {
    "A": (
        "TEZO mobile app, session completion screen, concept A \"Calm Achievement\", "
        "390x844 phone, light theme, Friendly Premium design system. Warm paper background "
        "#F8F7F2, one white summary surface, no illustration. Calm vertical composition: a "
        "small 64px mint-soft circle with a thin mint check at the top; Manrope 700 26px "
        "heading \"Сессия завершена\"; a single huge result \"12\" in Manrope 700 64px cobalt "
        "#315DEB with the label \"карточек повторено\"; a compact white stats block with "
        "\"Время 4 мин 12 с\" and \"Уверенно 58%\" plus a quiet four-column rating breakdown "
        "(Не знаю 3, Затрудняюсь 2, Знаю 5, Легко 2) in Inter 12–13px; one primary 48px "
        "button \"К колоде\" at the bottom. No confetti, no trophies, no gamification, no "
        "bottom navigation. Everything comfortably fits 360x800 too, and text may scale."
    ),
    "B": (
        "TEZO mobile app, session completion screen, concept B \"Progress Summary\", "
        "390x844 phone, light theme, Friendly Premium. Warm paper background #F8F7F2, a "
        "structured, data-forward but compact layout, no giant empty spaces. Left aligned "
        "top overline \"ИТОГ СЕССИИ\" in Inter 11px, then Manrope 700 26px \"Сессия "
        "завершена\". One white panel with a clear result: large \"12\" and \"карточек "
        "повторено\" on the left, \"58%\" and \"уверенно\" on the right. Under it a slim "
        "segmented rating bar (3 again, 2 hard, 5 good, 2 easy) and a compact four-column "
        "legend with counts. A three-column metrics row \"Время 4:12\", \"Сложные 5\", "
        "\"Серия 6 дней\" is not allowed — use only \"Время 4:12\" and \"Оценено 12\". "
        "A short note \"Расписание повторений обновлено\". One filled 48px button \"К "
        "колоде\" fixed at the bottom. No charts without a direct rating basis, no cards "
        "nested in cards, no bottom navigation."
    ),
    "C": (
        "TEZO mobile app, session completion screen, concept C \"Motivational Finish\", "
        "390x844 phone, light theme, Friendly Premium. Warm paper background #F8F7F2 with a "
        "soft mint band #E7F7F0 in the top third; restrained blue #315DEB and mint #A8E6CD "
        "accents, no childish gamification. A refined 84px completion seal (white circle, "
        "mint ring, blue check mark) as the visual symbol; Manrope 700 26px \"Сессия "
        "завершена\"; a large 64px \"12\" with \"карточек повторено\". A white rounded stats "
        "sheet overlaps the mint band with a compact three-column row \"4:12\", \"58%\", "
        "\"5 сложных\" and a thin four-part rating strip below. One calm supportive line "
        "\"Расписание обновлено\". One primary 48px button \"К колоде\" at the bottom. "
        "Expressive but quiet: no confetti, no trophy, no stars, no badges, no large "
        "decorative illustration, no bottom navigation."
    ),
}

VARIANT_PROMPTS = {
    "A": (
        "Create two additional 390x844 states of this same Calm Achievement completion "
        "concept, same tokens and composition: (1) low success — 8 rated cards, rating "
        "counts 4/2/2/0, value 25% confidence, no red alarm and no motivational scolding; "
        "(2) session ended by time limit — 7 of 20 cards rated, title \"Время сессии "
        "истекло\", remaining 13 cards shown as a plain secondary fact, one button "
        "\"Готово\". No new actions, no gamification."
    ),
    "B": (
        "Create two additional 390x844 states of this same Progress Summary completion "
        "concept: (1) low success — 8 rated cards, counts 4/2/2/0, 25% confidence, same "
        "neutral structure; (2) time limit reached — 7 of 20 rated, \"Время сессии "
        "истекло\", a clear \"7 из 20\" progress reading and \"Осталось 13 карточек\", "
        "with one \"Готово\" button. No new actions, no celebratory effects."
    ),
    "C": (
        "Create two additional 390x844 states of this same Motivational Finish completion "
        "concept: (1) low success — 8 rated cards, 4/2/2/0 ratings, 25% confidence, the "
        "mint seal stays calm and supportive, no red warning; (2) time limit reached — "
        "7 of 20 rated, \"Время сессии истекло\", remaining 13 cards and one \"Готово\" "
        "button. No gamification, no new actions."
    ),
}


def screens_from(value, out=None):
    """Find screen dicts in the raw MCP result (schema-agnostic)."""
    if out is None:
        out = []
    if isinstance(value, dict):
        if (
            isinstance(value.get("id"), str)
            and ("title" in value or "screenshot" in value or "htmlCode" in value)
        ):
            out.append(value)
        for child in value.values():
            screens_from(child, out)
    elif isinstance(value, list):
        for child in value:
            screens_from(child, out)
    return out


def call_screen(mcp: Mcp, prompt: str, label: str) -> dict:
    last = None
    for attempt in range(1, 4):
        try:
            raw = mcp.call(
                "generate_screen_from_text",
                {
                    "projectId": "5894572234049879537",
                    "prompt": prompt,
                    "deviceType": "MOBILE",
                    "modelId": "GEMINI_3_8_FLASH",
                },
            )
            (WORK / f"stitch_completion_{label}.json").write_text(
                json.dumps(raw, ensure_ascii=False, indent=1), encoding="utf-8"
            )
            return raw
        except Exception as exc:  # noqa: BLE001 - retried gateway flakes
            last = exc
            print(f"  {label} attempt {attempt}: {type(exc).__name__}", flush=True)
    raise RuntimeError(f"{label} failed: {last}")


def base(mcp: Mcp, concept: str) -> dict:
    print(f"generating base {concept} …", flush=True)
    raw = call_screen(mcp, BASE_PROMPTS[concept], f"{concept}_base")
    screens = screens_from(raw)
    if not screens:
        raise RuntimeError(f"no screens in {concept} base response")
    chosen = screens[0]
    mapping = (
        json.loads(MAP.read_text(encoding="utf-8"))
        if MAP.exists()
        else {}
    )
    mapping[f"{concept}_standard"] = chosen["id"]
    MAP.write_text(json.dumps(mapping, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"  {concept}_standard -> {chosen['id']}  {chosen.get('title', '')}", flush=True)
    return chosen


def variants(mcp: Mcp, concept: str) -> None:
    mapping = json.loads(MAP.read_text(encoding="utf-8"))
    base_id = mapping.get(f"{concept}_standard")
    if not base_id:
        raise SystemExit(f"base {concept} missing")
    print(f"generating variants {concept} …", flush=True)
    last = None
    for attempt in range(1, 4):
        try:
            raw = mcp.call(
                "generate_variants",
                {
                    "projectId": "5894572234049879537",
                    "selectedScreenIds": [base_id],
                    "prompt": VARIANT_PROMPTS[concept],
                    "variantOptions": {
                        "variantCount": 2,
                        "creativeRange": "REFINE",
                        "aspects": ["TEXT_CONTENT"],
                    },
                    "deviceType": "MOBILE",
                },
            )
            (WORK / f"stitch_completion_{concept}_variants.json").write_text(
                json.dumps(raw, ensure_ascii=False, indent=1), encoding="utf-8"
            )
            screens = screens_from(raw)
            new = [s for s in screens if s["id"] != base_id]
            if not new:
                raise RuntimeError("no new screens in variants response")
            mapping[f"{concept}_low"] = new[0]["id"]
            if len(new) > 1:
                mapping[f"{concept}_timeup"] = new[1]["id"]
            MAP.write_text(
                json.dumps(mapping, ensure_ascii=False, indent=2), encoding="utf-8"
            )
            for key in ("low", "timeup"):
                sid = mapping.get(f"{concept}_{key}")
                if sid:
                    print(f"  {concept}_{key} -> {sid}", flush=True)
            return
        except Exception as exc:  # noqa: BLE001
            last = exc
            print(f"  {concept} variants attempt {attempt}: {type(exc).__name__}", flush=True)
    raise RuntimeError(f"{concept} variants failed: {last}")


def finish_variants(mcp: Mcp, concept: str) -> None:
    """Generate one missing state as a full screen if variant response had one."""
    mapping = json.loads(MAP.read_text(encoding="utf-8"))
    for key in ("low", "timeup"):
        if mapping.get(f"{concept}_{key}"):
            continue
        label = f"{concept}_{key}"
        prompt = (
            BASE_PROMPTS[concept]
            + "\n\nState override: "
            + (
                "low success, 8 rated cards with 4/2/2/0 ratings and 25% confidence."
                if key == "low"
                else "time limit reached: 7 of 20 cards rated, title \"Время сессии истекло\", "
                "remaining 13 cards, one \"Готово\" button."
            )
        )
        print(f"generating single state {label} …", flush=True)
        raw = call_screen(mcp, prompt, label)
        screens = screens_from(raw)
        if screens:
            mapping[label] = screens[0]["id"]
            MAP.write_text(
                json.dumps(mapping, ensure_ascii=False, indent=2), encoding="utf-8"
            )
            print(f"  {label} -> {screens[0]['id']}", flush=True)


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    mcp = Mcp()
    mcp.initialize()
    mode = sys.argv[1]
    if mode == "base":
        base(mcp, sys.argv[2])
        return
    if mode == "variants":
        variants(mcp, sys.argv[2])
        return
    if mode == "single":
        finish_variants(mcp, sys.argv[2])
        return
    if mode == "all":
        for concept in ("A", "B", "C"):
            base(mcp, concept)
            variants(mcp, concept)
        return
    raise SystemExit(f"unknown mode {mode}")


if __name__ == "__main__":
    main()
