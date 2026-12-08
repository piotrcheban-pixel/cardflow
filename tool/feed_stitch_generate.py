#!/usr/bin/env python3
"""Create Stitch screens for REDESIGN-09 and save the raw responses.

    python tool/feed_stitch_generate.py base B
    python tool/feed_stitch_generate.py variants A 2 transition,end
    python tool/feed_stitch_generate.py variants B 5 answer,q_image,answer_image,long,formula

The raw MCP response is saved under work/ (not in git); only concise screen ids
and titles are printed so the agent context stays small.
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

BASE_PROMPTS = {
    "A": (
        "TEZO mobile app, Feed Mode concept A \"Immersive Feed\", 390x844 phone screen, "
        "light theme, Friendly Premium. Warm paper background #F8F7F2. A 3px mint progress "
        "line at the very top, minimal 48px top bar with a back chevron, deck name "
        "\"Биология клетки\" in Manrope 700 15px, position \"1 / 9\" in Inter 12px muted "
        "right. A single white card with 26px radius and soft shadow, 12px side margins, from "
        "60px to 12px above the bottom, almost filling the screen. Inside a mint \"ВОПРОС\" "
        "label with a dot and a large centered Manrope 700 question at 34/46px; at the bottom "
        "a subtle text hint \"Тап — показать ответ\" with a tap icon, no filled button. No "
        "rating buttons, no bottom navigation."
    ),
    "B": (
        "TEZO mobile app, Feed Mode concept B \"Smart Feed\", 390x844 phone screen, "
        "light theme, Friendly Premium design system. Warm paper background #F8F7F2. "
        "Compact 56px top bar: back chevron left, deck name \"Биология клетки\" in Manrope 700 "
        "17px centered, position \"1 / 9\" in Inter 12px muted right. A thin segmented progress "
        "row of nine 4px segments below the top bar (first segment primary #315DEB, rest #ECEBE6). "
        "One white structured card with 20px radius and soft shadow, 20px side margins, from below "
        "the progress row to 20px above the bottom: a small mint chip \"ВОПРОС\" with a dot, a large "
        "left-aligned Manrope 700 question \"Что такое митохондрия?\" at 30px/42px, and at the "
        "bottom a full-width tonal \"Показать ответ\" button with an eye icon plus the caption "
        "\"или тапните по карточке · свайп ↑↓ — листать\". No rating buttons, no bottom navigation, "
        "clean educational layout."
    ),
    "C": (
        "TEZO mobile app, Feed Mode concept C \"Visual Feed\", 390x844 phone screen, light theme, "
        "Friendly Premium. Warm paper background #F8F7F2. Minimal top bar: back chevron left, "
        "uppercase deck name \"БИОЛОГИЯ КЛЕТКИ\" in Inter 11px spaced muted centered, position "
        "\"01 / 09\" in Manrope 14px at right. A thin vertical progress rail with nine dots along "
        "the right edge, first dot active in #315DEB. A white poster card with 28px radius, 14px "
        "left margin and 22px right margin, from 60px to 16px above the bottom. Inside: a tiny "
        "mint rule and uppercase \"ВОПРОС\" label, a large pale index \"01\" at the top right, "
        "and a huge left-aligned Manrope 700 question \"Что такое митохондрия?\" at 36px/48px. "
        "At the bottom left a small caption \"Тап по карточке — ответ\" and at the bottom right "
        "a 54px primary circular eye button. Expressive editorial typography, generous white "
        "space, no rating buttons, no bottom navigation."
    ),
}

VARIANT_PROMPTS = {
    "tail": (
        "Create two additional full-screen states of this TEZO Feed concept, same design "
        "system and 390x844 mobile size: (1) a transition between cards — the current card is "
        "shifted slightly up, a rounded handle and the top of the next card with its \"ВОПРОС\" "
        "label and next question are visible below, progress shows position 2 of 9; "
        "(2) the end of the feed — a calm completion state with a mint check, \"Лента пройдена\", "
        "the number 9 / 9 cards viewed, \"Расписание повторений не изменилось\", and one primary "
        "\"Готово\" button. No new actions, no rating buttons, no bottom navigation."
    ),
    "five": (
        "Create five additional full-screen states of this TEZO Feed concept, same design "
        "system and 390x844 mobile size, keeping the same chrome: (1) answer revealed, only the "
        "answer text with a mint \"ОТВЕТ\" label; (2) question with a large cell diagram image, "
        "short question below; (3) answer with an image and a short answer; (4) long answer text "
        "with a fade and a \"Читать целиком\" affordance; (5) an answer that is a formula "
        "E₀ = mc² with a caption. No rating buttons, no bottom navigation."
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


def summarize(raw: dict, label: str) -> None:
    path = WORK / f"stitch_{label}.json"
    path.write_text(json.dumps(raw, ensure_ascii=False, indent=1), encoding="utf-8")
    screens = screens_from(raw)
    # De-duplicate by id, keep first title.
    seen: dict[str, str] = {}
    for screen in screens:
        sid = screen["id"]
        seen.setdefault(sid, str(screen.get("title") or ""))
    print(f"{label}: {len(seen)} screens -> {path}")
    for sid, title in seen.items():
        print(f"  {sid}  {title}")


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    mcp = Mcp()
    mcp.initialize()
    mode = sys.argv[1]
    if mode == "base":
        concept = sys.argv[2]
        result = mcp.call(
            "generate_screen_from_text",
            {
                "projectId": "5894572234049879537",
                "prompt": BASE_PROMPTS[concept],
                "deviceType": "MOBILE",
                "modelId": "GEMINI_3_8_FLASH",
            },
        )
        summarize(result, f"{concept}_base")
        return

    if mode == "variants":
        concept = sys.argv[2]
        count = int(sys.argv[3])
        kind = "five" if count == 5 else "tail"
        base = sys.argv[4] if len(sys.argv) > 4 else ""
        if not base:
            raise SystemExit("base screen id required")
        result = mcp.call(
            "generate_variants",
            {
                "projectId": "5894572234049879537",
                "selectedScreenIds": [base],
                "prompt": VARIANT_PROMPTS[kind],
                "variantOptions": {
                    "variantCount": count,
                    "creativeRange": "REFINE",
                    "aspects": ["LAYOUT", "IMAGES", "TEXT_CONTENT"],
                },
                "deviceType": "MOBILE",
            },
        )
        summarize(result, f"{concept}_variants_{kind}")
        return

    raise SystemExit(f"unknown mode {mode}")


if __name__ == "__main__":
    main()
