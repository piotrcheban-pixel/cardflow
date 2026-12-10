"""Print the baseline/candidate cards cited by judges (text from pack, scores from out)."""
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
        print("#" * 110)
        print(scenario)
        for judge, role in mapping[scenario]["judges"].items():
            pack = json.loads(
                (AB / scenario / f"judge-{judge}.pack.json").read_text(encoding="utf-8")
            )
            out = json.loads(
                (AB / scenario / f"judge-{judge}.out.json").read_text(encoding="utf-8")
            )
            for deck_label, deck in pack["decks"].items():
                deck_role = role[deck_label]
                scores = {c["card_id"]: c for c in out["decks"][deck_label]["cards"]}
                texts = {c["card_id"]: c for c in deck["cards"]}
                coverage = out["decks"][deck_label]["coverage"]
                for g in ids:
                    cited = coverage.get(g, []) or []
                    if not cited:
                        continue
                    print(f"\n[{scenario} {judge} {deck_role}] {g}")
                    for cid in cited:
                        s = scores.get(cid, {})
                        t = texts.get(cid, {})
                        print(
                            f"  {cid} c{s.get('correctness')}/a{s.get('atomicity')}"
                            f"/d{s.get('duplicate')}/t{s.get('trivia')} "
                            f"edu{s.get('educational')}"
                        )
                        print("    Q:", " ".join(str(t.get("front", "")).split())[:220])
                        print("    A:", " ".join(str(t.get("back", "")).split())[:240])
                        note = (s.get("note") or "").strip()
                        if note:
                            print("    note:", note[:200])


if __name__ == "__main__":
    main()
