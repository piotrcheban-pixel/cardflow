"""Print candidate/baseline cards (front/back/excerpt) whose excerpt anchors to the
gold-plan source windows of the 10 G1-lost concepts. Deterministic substring test.

Normalization: NFC, CR/LF->LF, ё->е, whitespace runs -> one space, lower.
"""
from __future__ import annotations

import json
import re
import sys
import unicodedata
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
Q = ROOT / "orchestration/orch3/quality"
PLAN = Q / "gold_plan"
LOST = {
    "S0": ["S0-01", "S0-02", "S0-11", "S0-12", "S0-14"],
    "S1": ["S1-01", "S1-02", "S1-13"],
    "S2": ["S2-06", "S2-19"],
}
DECKS = {"S0": "S0work5", "S1": "bio", "S2": "lab_all"}
MATERIALS = {
    "S0": ("orchestration/orch4/materials/S0_work5.txt", 619),
    "S1": ("orchestration/genopt/materials/photosynthesis.txt", 0),
    "S2": ("orchestration/genopt/materials/owner_lab_journal.txt", 0),
}


def norm(text: str) -> str:
    text = unicodedata.normalize("NFC", text or "")
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    text = text.replace("ё", "е").replace("Ё", "Е")
    return " ".join(text.split()).casefold()


def load_cards(path: Path):
    raw = json.loads(path.read_text(encoding="utf-8"))
    return raw.get("cards") if isinstance(raw, dict) else raw


def main() -> None:
    for scenario, ids in LOST.items():
        plan = json.loads((PLAN / f"{scenario}.json").read_text(encoding="utf-8"))
        by_id = {c["id"]: c for c in plan["concepts"]}
        path, offset = MATERIALS[scenario]
        lines = (ROOT / path).read_text(encoding="utf-8").splitlines()
        windows = {}
        for gid in ids:
            c = by_id[gid]
            rs = c["source_lines_original"]
            pairs = list(zip(rs[0::2], rs[1::2])) if len(rs) >= 2 else [(rs[0], rs[0])]
            chunks = []
            for a, b in pairs:
                a_f = max(1, a - offset)
                b_f = max(1, b - offset)
                chunks.append(norm(" ".join(lines[a_f - 1 : b_f])))
            windows[gid] = " ".join(chunks)
        print("=" * 100)
        print(scenario)
        for role in ("baseline", "candidate"):
            cards = load_cards(Q / f"s4_{'r0' if role == 'baseline' else 'twophase_d_already'}" / DECKS[scenario] / "cards.json")
            print(f"-- {role} ({len(cards)} cards)")
            for gid in ids:
                win = windows[gid]
                hits = []
                for i, card in enumerate(cards, start=1):
                    ex = norm(str(card.get("excerpt") or ""))
                    if not ex:
                        continue
                    if ex in win or (len(ex) >= 60 and ex[:60] in win) or (len(ex) >= 60 and ex[-60:] in win):
                        hits.append((i, card))
                print(f"  {gid}: {len(hits)} excerpt-anchored cards")
                for i, card in hits[:4]:
                    print(f"    [{i:02d}] " + " ".join(str(card.get("front", "")).split())[:130])
                    print("         ex: " + " ".join(str(card.get("excerpt", "")).split())[:150])
        print()


if __name__ == "__main__":
    sys.exit(main())
