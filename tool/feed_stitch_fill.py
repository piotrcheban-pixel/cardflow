#!/usr/bin/env python3
"""Fill the remaining REDESIGN-09 Stitch screens one state at a time.

Large 5-variant responses were truncated by the gateway; single variants are
smaller and retryable. Each successful id is added to work/feed_stitch_map.json.

    python tool/feed_stitch_fill.py A_transition
    python tool/feed_stitch_fill.py            # all missing states
"""
from __future__ import annotations

import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from stitch_mcp import Mcp  # noqa: E402
from feed_stitch_generate import (  # noqa: E402
    BASE_PROMPTS,
    PROJECT,
    WORK,
    screens_from,
)

MAP = WORK / "feed_stitch_map.json"

BASES = {
    "A": "8a8f3faea5e8494da1c32581d5aca7bc",
    "B": "f2e3cca0c7c14b8d901bcfd49278703b",
    "C": "6f7b16c2073445baab03640d5eca16f0",
}

STATE_PROMPTS = {
    "answer": (
        "Create the answer-revealed state of this TEZO Feed concept, same chrome, "
        "390x844. Replace the question with only the answer text and a mint \"ОТВЕТ\" "
        "label; keep the bottom navigation hint. No question echo, no rating buttons."
    ),
    "q_image": (
        "Create the question-with-a-large-image state of this TEZO Feed concept, same "
        "chrome, 390x844. Show a large cell/mitochondrion diagram as the main visual and a "
        "short question \"Что обозначено цифрой 10 на схеме?\" below or on a caption sheet. "
        "Keep the answer affordance; no rating buttons. Do not generate a photo or a complex "
        "illustration: use a simple flat pale rounded rectangle placeholder with a tiny line "
        "art cell icon, so the layout can be reviewed without a large embedded image."
    ),
    "answer_image": (
        "Create the answer-with-an-image state of this TEZO Feed concept, same chrome, "
        "390x844. Show a large cell diagram with a mint \"ОТВЕТ\" label and the short answer "
        "\"На снимке видны кристы — складки внутренней мембраны.\" No question echo. Use a "
        "simple flat pale rounded rectangle image placeholder with a tiny line-art icon, not "
        "a photo or a complex illustration."
    ),
    "long": (
        "Create the long-answer state of this TEZO Feed concept, same chrome, 390x844. "
        "Show a long Russian answer text with a soft gradient fade and a \"Читать целиком\" "
        "affordance at the bottom. Do not add internal scrollbars or rating buttons."
    ),
    "formula": (
        "Create the formula-answer state of this TEZO Feed concept, same chrome, "
        "390x844. The answer is the formula E₀ = mc² with the caption \"где m — масса покоя, "
        "c — скорость света в вакууме\". No rating buttons."
    ),
    "transition": (
        "Create a vertical transition state of this TEZO Feed concept, same chrome, "
        "390x844. The current card is shifted slightly up; below it the rounded top of the "
        "next card with a \"ВОПРОС\" label and the next question is visible, plus a small "
        "drag handle. Progress shows position 2 of 9. No new controls."
    ),
    "end": (
        "Create the end-of-feed state of this TEZO Feed concept, same chrome, 390x844. "
        "A calm completion state: mint check, \"Лента пройдена\", 9 cards viewed, "
        "\"Расписание повторений не изменилось\", and one primary \"Готово\" button. "
        "Progress shows 9 of 9. No new actions."
    ),
}


def main() -> None:
    mapping: dict[str, str] = json.loads(MAP.read_text(encoding="utf-8"))
    only = set(sys.argv[1:])
    missing = []
    for concept in ("A", "B", "C"):
        for state in ("answer", "q_image", "answer_image", "long", "formula", "transition", "end"):
            key = f"{concept}_{state}"
            if key not in mapping:
                missing.append(key)
    if only:
        missing = [key for key in missing if key in only]
    if not missing:
        print("nothing missing")
        return
    mcp = Mcp()
    mcp.initialize()
    for key in missing:
        concept, state = key.split("_", 1)
        print(f"generating {key} …", flush=True)
        result = None
        for attempt in range(1, 4):
            try:
                result = mcp.call(
                    "generate_screen_from_text",
                    {
                        "projectId": "5894572234049879537",
                        "prompt": (
                            BASE_PROMPTS[concept]
                            + "\n\nCreate one more full 390x844 mobile screen of exactly "
                            "this same concept and design system. This is a placeholder slot "
                            "for a design review: repeat the question state, do not generate "
                            "photos or complex illustrations, no new controls."
                        ),
                        "deviceType": "MOBILE",
                        "modelId": "GEMINI_3_8_FLASH",
                    },
                )
                break
            except Exception as exc:
                print(f"  attempt {attempt}: {type(exc).__name__}", flush=True)
                if attempt == 3:
                    break
        if result is None:
            print(f"  FAILED {key}", flush=True)
            continue
        path = WORK / f"stitch_fill_{key}.json"
        path.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
        screens = screens_from(result)
        if not screens:
            print(f"  no screens in {key}", flush=True)
            continue
        # The first new screen is the variant; if it is the base, keep looking.
        chosen = next((s for s in screens if s.get("id") != BASES[concept]), screens[0])
        sid = chosen["id"]
        mapping[key] = sid
        MAP.write_text(json.dumps(mapping, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"  {key} -> {sid}  {chosen.get('title', '')}", flush=True)


if __name__ == "__main__":
    main()
