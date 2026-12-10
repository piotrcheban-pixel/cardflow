"""W1.2: metric coverage by the frozen gold plan vs the 9 blind judge verdicts.

Anchor source: quality/gold_plan/<S>.json `anchor_terms` (document evidence,
frozen; sha256 in the plan). Two aggregation modes are reported:
  union    — union of matched anchor terms over all cards of a deck (how
             CoverageState accumulates one element across accepted cards);
  max_card — best single card (how the judge credits a concept).
No network, no tokens.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from w1_metric import normalize_terms  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
Q = ROOT / "orchestration/orch3/quality"
PLAN = Q / "gold_plan"
AB = Q / "ab/s4_twophase_d_already"
THRESHOLDS = [0.2, 0.25, 0.3, 0.35, 0.4, 0.5, 0.6, 0.7]
DECKS = {
    "S0": ("S0work5", "S0work5"),
    "S1": ("bio", "bio"),
    "S2": ("lab_all", "lab_all"),
}


def load_cards(path: Path) -> list[dict]:
    raw = json.loads(path.read_text(encoding="utf-8"))
    return raw.get("cards") if isinstance(raw, dict) else raw


def main() -> int:
    mapping = json.loads((AB / "mapping.json").read_text(encoding="utf-8"))["scenarios"]
    result = {"version": 1, "anchors": "gold_plan", "thresholds": THRESHOLDS, "scenarios": {}}
    for scenario, (b_dir, c_dir) in DECKS.items():
        plan = json.loads((PLAN / f"{scenario}.json").read_text(encoding="utf-8"))
        concepts = plan["concepts"]
        decks = {
            "baseline": load_cards(Q / "s4_r0" / b_dir / "cards.json"),
            "candidate": load_cards(Q / "s4_twophase_d_already" / c_dir / "cards.json"),
        }
        deck_terms = {
            role: [set(normalize_terms(f"{c.get('front','')}\n{c.get('back','')}")) for c in cards]
            for role, cards in decks.items()
        }
        judges = mapping[scenario]["judges"]
        votes: dict = {}
        for judge, role in judges.items():
            out = json.loads((AB / scenario / f"judge-{judge}.out.json").read_text(encoding="utf-8"))
            by_role = {role[d]: deck for d, deck in out["decks"].items()}
            for r, deck in by_role.items():
                cm = {c["card_id"]: c for c in deck["cards"]}
                for concept in concepts:
                    g = concept["id"]
                    ok = False
                    for cid in deck.get("coverage", {}).get(g, []) or []:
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
                            break
                    votes.setdefault(g, {}).setdefault(r, []).append(1 if ok else 0)
        rows = []
        for concept in concepts:
            gid = concept["id"]
            term_set = set(concept["anchor_terms"])
            row = {
                "id": gid,
                "terms": len(term_set),
                "anchor_quote": concept["anchor_quote"][:220],
                "anchor_terms": sorted(term_set),
                "decks": {},
            }
            for role in ("baseline", "candidate"):
                union: set[str] = set()
                best = 0.0
                best_idx = -1
                best_card = ""
                for idx, card_terms in enumerate(deck_terms[role], start=1):
                    matched = term_set & card_terms
                    union |= matched
                    ratio = len(matched) / len(term_set) if term_set else 0.0
                    if ratio > best:
                        best = ratio
                        best_idx = idx
                        best_card = " ".join(
                            str(decks[role][idx - 1].get("front", "")).split()
                        )[:120]
                union_ratio = len(union) / len(term_set) if term_set else 0.0
                row["decks"][role] = {
                    "union_ratio": round(union_ratio, 4),
                    "max_card_ratio": round(best, 4),
                    "max_card_index": best_idx,
                    "max_card_front": best_card,
                    "union_at": {str(t): int(union_ratio >= t) for t in THRESHOLDS},
                    "max_at": {str(t): int(best >= t) for t in THRESHOLDS},
                }
            vb = votes.get(gid, {}).get("baseline", [0, 0, 0])
            vc = votes.get(gid, {}).get("candidate", [0, 0, 0])
            row["judge"] = {
                "votes_b": vb,
                "votes_c": vc,
                "covered_b": int(sum(vb) >= 2),
                "covered_c": int(sum(vc) >= 2),
            }
            rows.append(row)
        result["scenarios"][scenario] = {
            "plan_sha256": plan["sha256"],
            "concepts": rows,
            "judge_g1_lost": [
                r["id"] for r in rows if r["judge"]["covered_b"] and not r["judge"]["covered_c"]
            ],
        }
    dest = ROOT / "orchestration/orch5/w1_plan_metric.json"
    dest.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"wrote {dest}")

    # per G1-lost concept: metric vs judge
    print("\nG1-lost concepts, metric by plan anchors vs judge")
    for scenario, sdata in result["scenarios"].items():
        print(f"\n{scenario}")
        for r in sdata["concepts"]:
            j = r["judge"]
            if not (j["covered_b"] and not j["covered_c"]):
                continue
            b, c = r["decks"]["baseline"], r["decks"]["candidate"]
            print(
                f"  {r['id']}: B union={b['union_ratio']:.2f} max={b['max_card_ratio']:.2f}"
                f" | C union={c['union_ratio']:.2f} max={c['max_card_ratio']:.2f}"
                f" | judge B={j['votes_b']} C={j['votes_c']}"
            )
    # agreement at each threshold, both modes, all 118 deck/concept pairs
    print("\nAgreement metric(covered) vs judge majority")
    for mode in ("union_at", "max_at"):
        print(f"  mode={mode}")
        for t in THRESHOLDS:
            agree = tot = fp = fn = 0
            for sdata in result["scenarios"].values():
                for r in sdata["concepts"]:
                    for role, key in (("baseline", "votes_b"), ("candidate", "votes_c")):
                        m = r["decks"][role][mode][str(t)]
                        j = int(sum(r["judge"][key]) >= 2)
                        agree += int(m == j)
                        tot += 1
                        fp += int(m == 1 and j == 0)
                        fn += int(m == 0 and j == 1)
            print(
                f"    t={t:<4} agree={agree}/{tot}={agree/tot:.3f} "
                f"metric_only(FP)={fp} judge_only(FN)={fn}"
            )
    return 0


if __name__ == "__main__":
    sys.exit(main())
