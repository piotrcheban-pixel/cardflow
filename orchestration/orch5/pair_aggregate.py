"""Generic pair aggregation (A/A or A/B) with 2-of-3 judge coverage.

Usage:
  python orchestration/orch5/pair_aggregate.py --label s5_s0aa --scenario S0 \
      --run1 s4_r0 --run2 s5_s0aa
Writes orchestration/orch5/<label>-result.json and prints the noise/losses.
"""
from __future__ import annotations

import argparse
import json
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GOLD = ROOT / "orchestration/orch3/quality/gold_concepts"


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--label", required=True)
    parser.add_argument("--scenario", required=True)
    parser.add_argument("--run1", required=True)
    parser.add_argument("--run2", required=True)
    args = parser.parse_args()
    ab = ROOT / "orchestration/orch3/quality/ab" / args.label
    mapping = load(ab / "mapping.json")["scenarios"][args.scenario]["judges"]
    gids = [c["id"] for c in load(GOLD / f"{args.scenario}.json")["concepts"]]
    outs = {j: load(ab / args.scenario / f"judge-{j}.out.json") for j in mapping}
    cov = {}
    scores = {}
    for j, role in mapping.items():
        by_role = {
            role[d]: deck for d, deck in outs[j]["decks"].items() if d in ("D1", "D2")
        }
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
                cov.setdefault((r, g), []).append(ok)
            for c in deck["cards"]:
                scores.setdefault(r, []).append(
                    (
                        int(c.get("correctness", 1)),
                        int(c.get("atomicity", 1)),
                        int(c.get("educational", 1)),
                        int(c.get("duplicate", 0)),
                        int(c.get("trivia", 0)),
                    )
                )
    covered = {
        r: {g: int(sum(cov[(r, g)]) >= 2) for g in gids} for r in ("baseline", "candidate")
    }
    l12 = [g for g in gids if covered["baseline"][g] and not covered["candidate"][g]]
    l21 = [g for g in gids if covered["candidate"][g] and not covered["baseline"][g]]
    metrics = {}
    for r, rows in scores.items():
        metrics[r] = {
            "n": len(rows),
            "corr": round(statistics.mean(x[0] for x in rows), 3),
            "atom": round(statistics.mean(x[1] for x in rows), 3),
            "edu": round(statistics.mean(x[2] for x in rows), 3),
            "dup": sum(1 for x in rows if x[3]),
            "trivia": sum(1 for x in rows if x[4]),
        }
    result = {
        "label": args.label,
        "scenario": args.scenario,
        "run1": args.run1,
        "run2": args.run2,
        "gold_count": len(gids),
        "coverage": {
            "run1": round(sum(covered["baseline"].values()) / len(gids), 4),
            "run2": round(sum(covered["candidate"].values()) / len(gids), 4),
        },
        "loss_run1_to_run2": l12,
        "loss_run2_to_run1": l21,
        "noise_floor_concepts": max(len(l12), len(l21)),
        "symmetric_difference": len(set(l12) | set(l21)),
        "metrics": metrics,
        "per_concept": {
            g: {
                "run1_votes": cov[("baseline", g)],
                "run2_votes": cov[("candidate", g)],
                "covered_run1": covered["baseline"][g],
                "covered_run2": covered["candidate"][g],
            }
            for g in gids
        },
    }
    dest = ROOT / "orchestration/orch5" / f"{args.label}-result.json"
    dest.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    print(json.dumps({k: result[k] for k in (
        "coverage", "loss_run1_to_run2", "loss_run2_to_run1",
        "noise_floor_concepts", "symmetric_difference", "metrics")}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
