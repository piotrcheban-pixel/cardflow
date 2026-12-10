"""W2.2: inter-judge agreement on the session-4 blind verdicts.

Unit of agreement: the binary coverage decision for one (scenario, role, gold
concept) — exactly the value aggregate.py uses for G1 (2-of-3 majority).
Reports pairwise Cohen's kappa and percent agreement per scenario and pooled,
plus agreement on the per-card binary flags (duplicate/trivia) as a second view.
"""
from __future__ import annotations

import itertools
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AB = ROOT / "orchestration/orch3/quality/ab/s4_twophase_d_already"
GOLD = ROOT / "orchestration/orch3/quality/gold_concepts"


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def kappa(pairs: list[tuple[int, int]]) -> float:
    n = len(pairs)
    if n == 0:
        return 0.0
    po = sum(1 for a, b in pairs if a == b) / n
    pa1 = sum(a for a, _ in pairs) / n
    pb1 = sum(b for _, b in pairs) / n
    pe = pa1 * pb1 + (1 - pa1) * (1 - pb1)
    if pe >= 1:
        return 0.0
    return (po - pe) / (1 - pe)


def category_kappa(values: list[tuple[int, int]], categories: list[int]) -> float:
    n = len(values)
    if n == 0:
        return 0.0
    po = sum(1 for a, b in values if a == b) / n
    pe = 0.0
    for c in categories:
        pe += (sum(1 for a, _ in values if a == c) / n) * (
            sum(1 for _, b in values if b == c) / n
        )
    if pe >= 1:
        return 0.0
    return (po - pe) / (1 - pe)


def main() -> int:
    mapping = load(AB / "mapping.json")["scenarios"]
    scenarios = ("S0", "S1", "S2")
    coverage_pairs: dict[tuple[str, str, str], list[tuple[int, int]]] = {}
    cov_votes: dict = {}
    for scenario in scenarios:
        gids = [c["id"] for c in load(GOLD / f"{scenario}.json")["concepts"]]
        judges = mapping[scenario]["judges"]
        outs = {j: load(AB / scenario / f"judge-{j}.out.json") for j in judges}
        cov = {j: {} for j in judges}
        for j, role in judges.items():
            by_role = {role[d]: deck for d, deck in outs[j]["decks"].items()}
            for r, deck in by_role.items():
                cm = {c["card_id"]: c for c in deck["cards"]}
                for g in gids:
                    ok = 0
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
                            ok = 1
                            break
                    cov[j][(r, g)] = ok
        for a, b in itertools.combinations(judges, 2):
            key = (scenario, a, b)
            coverage_pairs[key] = [
                (cov[a][k], cov[b][k]) for k in sorted(cov[a]) if k in cov[b]
            ]
        cov_votes[scenario] = {
            g: {r: [cov[j][(r, g)] for j in judges] for r in ("baseline", "candidate")}
            for g in gids
        }

    def summarize(groups, categories):
        out = {}
        for key, pairs in groups.items():
            agree = sum(1 for a, b in pairs if a == b)
            out["/".join(key)] = {
                "n": len(pairs),
                "agreement": round(agree / len(pairs), 3) if pairs else 0.0,
                "kappa": round(category_kappa(pairs, categories), 3) if pairs else 0.0,
            }
        return out

    cov_summary = summarize(coverage_pairs, [0, 1])
    # pooled over scenarios, per judge pair
    pooled = {}
    for a, b in itertools.combinations(("J1", "J2", "J3"), 2):
        pairs = []
        for scenario in scenarios:
            pairs.extend(coverage_pairs.get((scenario, a, b), []))
        pooled[f"{a}/{b}"] = {
            "n": len(pairs),
            "agreement": round(sum(1 for x, y in pairs if x == y) / len(pairs), 3),
            "kappa": round(kappa(pairs), 3),
        }
    # unanimity of the panel
    unanimous = 0
    split = 0
    for scenario in scenarios:
        for g, votes in cov_votes[scenario].items():
            for r in ("baseline", "candidate"):
                v = votes[r]
                if len(set(v)) == 1:
                    unanimous += 1
                else:
                    split += 1
    result = {
        "version": 1,
        "unit": "coverage bit per (scenario, role, concept)",
        "coverage_pairwise": cov_summary,
        "coverage_pooled_by_pair": pooled,
        "unanimous_vs_split": {"unanimous": unanimous, "split": split},
    }
    (ROOT / "orchestration/orch5/w2_agreement.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8"
    )
    print(json.dumps(result, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
