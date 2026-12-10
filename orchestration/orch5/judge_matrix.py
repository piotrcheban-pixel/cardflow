"""W1 re-arbitration: dump the 9 blind judge verdicts per gold concept.

No network, no tokens. Reads the sealed session-4 packs/outs + mapping.
Prints, for each scenario/concept: panel votes (baseline / candidate) and the
cited candidate cards with the judge's own per-card scores, so a human/metric
can check whether the concept is really absent from the candidate deck.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AB = ROOT / "orchestration/orch3/quality/ab/s4_twophase_d_already"
GOLD = ROOT / "orchestration/orch3/quality/gold_concepts"
SCENARIOS = ("S0", "S1", "S2")


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def size_of_deck(deck: dict) -> int:
    return len(deck.get("cards", []))


def card_map(deck: dict) -> dict:
    return {c.get("card_id"): c for c in deck.get("cards", [])}


def main() -> int:
    mapping = load(AB / "mapping.json")["scenarios"]
    out = {"scenarios": {}}
    for scenario in SCENARIOS:
        gids = [c["id"] for c in load(GOLD / f"{scenario}.json").get("concepts", [])]
        judges = mapping[scenario]["judges"]
        js = {}
        for j, role in judges.items():
            data = load(AB / scenario / f"judge-{j}.out.json")
            parsed = {"votes": {}, "cited": {}, "cards": {}, "notes": data.get("notes", "")}
            for deck_label, deck in data["decks"].items():
                r = role[deck_label]
                cm = card_map(deck)
                parsed["cards"][r] = cm
                for g in gids:
                    ids = deck.get("coverage", {}).get(g, []) or []
                    ok = False
                    good = []
                    for cid in ids:
                        c = cm.get(cid)
                        if not c:
                            continue
                        if (
                            int(c.get("correctness", 0)) >= 3
                            and int(c.get("atomicity", 0)) >= 3
                            and int(c.get("duplicate", 0)) == 0
                            and int(c.get("trivia", 0)) == 0
                        ):
                            ok = True
                            good.append(cid)
                    parsed["votes"].setdefault(g, {})[r] = 1 if ok else 0
                    parsed["cited"].setdefault(g, {})[r] = good
            js[j] = parsed
        scenarios = {"gold": gids, "judges": {}}
        for j, parsed in js.items():
            scenarios["judges"][j] = {
                "roles": judges[j],
                "votes": parsed["votes"],
                "cited": parsed["cited"],
                "notes": parsed["notes"],
            }
        # panel majority 2/3 + candidate cited cards from any judge
        panel = {}
        for g in gids:
            vb = [js[j]["votes"][g]["baseline"] for j in js]
            vc = [js[j]["votes"][g]["candidate"] for j in js]
            cites = []
            for j in js:
                for cid in js[j]["cited"][g]["candidate"]:
                    card = js[j]["cards"]["candidate"].get(cid, {})
                    cites.append(
                        {
                            "judge": j,
                            "card_id": cid,
                            "front": card.get("front", ""),
                            "back": card.get("back", ""),
                            "correctness": card.get("correctness"),
                            "atomicity": card.get("atomicity"),
                            "trivia": card.get("trivia"),
                        }
                    )
            panel[g] = {
                "votes_b": vb,
                "votes_c": vc,
                "covered_b": 1 if sum(vb) >= 2 else 0,
                "covered_c": 1 if sum(vc) >= 2 else 0,
                "candidate_cited": cites,
            }
        scenarios["panel"] = panel
        scenarios["n"] = {
            "baseline": size_of_deck(load(AB / scenario / "judge-J1.out.json")["decks"][
                "D1" if judges["J1"]["D1"] == "baseline" else "D2"]),
            "candidate": size_of_deck(load(AB / scenario / "judge-J1.out.json")["decks"][
                "D1" if judges["J1"]["D1"] == "candidate" else "D2"]),
        }
        out["scenarios"][scenario] = scenarios

    # pack gold identity check (Q2): same gold block in all packs of a scenario
    q2 = {}
    for scenario in SCENARIOS:
        hashes = []
        for j in ("J1", "J2", "J3"):
            pack = load(AB / scenario / f"judge-{j}.pack.json")
            hashes.append(hashlib.sha256(
                json.dumps(pack["gold"], ensure_ascii=False, sort_keys=True).encode()
            ).hexdigest())
        q2[scenario] = {"gold_block_hashes": hashes, "identical": len(set(hashes)) == 1}
    out["q2_gold_identity"] = q2
    out["gold_file_sha256"] = {
        s: hashlib.sha256((GOLD / f"{s}.json").read_bytes()).hexdigest() for s in SCENARIOS
    }

    dest = ROOT / "orchestration/orch5/judge_matrix.json"
    dest.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"wrote {dest}")
    print(json.dumps({"q2": q2, "gold_sha": out["gold_file_sha256"]}, ensure_ascii=False, indent=1))
    for scenario in SCENARIOS:
        panel = out["scenarios"][scenario]["panel"]
        lost = [g for g, p in panel.items() if p["covered_b"] == 1 and p["covered_c"] == 0]
        print(f"\n{scenario}: G1 lost = {lost}")
        for g in lost:
            p = panel[g]
            print(f"  {g}: votesB={p['votes_b']} votesC={p['votes_c']}")
            for c in p["candidate_cited"]:
                print(f"     cited C card {c['card_id']} ({c['judge']}): "
                      f"corr={c['correctness']} atom={c['atomicity']} trivia={c['trivia']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
