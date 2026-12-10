"""Dump judge-cited cards (both decks) for the 10 G1-lost concepts."""
from __future__ import annotations

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AB = ROOT / "orchestration/orch3/quality/ab/s4_twophase_d_already"
LOST = {
    "S0": ["S0-01", "S0-02", "S0-11", "S0-12", "S0-14"],
    "S1": ["S1-01", "S1-02", "S1-13"],
    "S2": ["S2-06", "S2-19"],
}


def main() -> None:
    mapping = json.loads((AB / "mapping.json").read_text(encoding="utf-8"))["scenarios"]
    for scenario, ids in LOST.items():
        print("=" * 100)
        print(scenario)
        for judge, role in mapping[scenario]["judges"].items():
            out = json.loads(
                (AB / scenario / f"judge-{judge}.out.json").read_text(encoding="utf-8")
            )
            by_role = {role[d]: deck for d, deck in out["decks"].items()}
            for deck_name in ("baseline", "candidate"):
                cards = {c["card_id"]: c for c in by_role[deck_name]["cards"]}
                print(f"  [{judge} {deck_name}]")
                for g in ids:
                    cited = by_role[deck_name]["coverage"].get(g, []) or []
                    if not cited:
                        continue
                    parts = []
                    for cid in cited:
                        c = cards.get(cid, {})
                        parts.append(
                            f"{cid}(c{c.get('correctness')}/a{c.get('atomicity')}/"
                            f"d{c.get('duplicate')}/t{c.get('trivia')}) "
                            + " ".join(str(c.get("front", "")).split())[:85]
                        )
                    print(f"    {g}: " + " | ".join(parts))


if __name__ == "__main__":
    main()
