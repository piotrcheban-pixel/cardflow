"""W2.1 aggregation: A/A (baseline vs baseline, S1) noise floor.

Roles in mapping: "baseline" = s5_aa1, "candidate" = s5_aa2. Computes the
2-of-3 judge coverage per role and both directional losses, plus deck metrics.
"""
from __future__ import annotations

import json
import statistics
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AB = ROOT / "orchestration/orch3/quality/ab/s5_aa_v2"
GOLD = ROOT / "orchestration/orch3/quality/gold_concepts"


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> int:
    mapping = load(AB / "mapping.json")["scenarios"]["S1"]["judges"]
    gids = [c["id"] for c in load(GOLD / "S1.json")["concepts"]]
    outs = {j: load(AB / "S1" / f"judge-{j}.out.json") for j in mapping}
    cov = {}
    scores = {}
    for j, role in mapping.items():
        by_role = {role[d]: deck for d, deck in outs[j]["decks"].items() if d in ("D1", "D2")}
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
    covered = {r: {g: int(sum(cov[(r, g)]) >= 2) for g in gids} for r in ("baseline", "candidate")}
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
        "label": "s5_aa_v2",
        "scenario": "S1",
        "run1": "s5_aa1",
        "run2": "s5_aa2",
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
    (ROOT / "orchestration/orch5/aa_result.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8"
    )
    lines = [
        "# W2.1 · A/A-тест (baseline vs baseline, S1, N=30, 3 слепых Judge)",
        "",
        f"- покрытие run1 (`s5_aa1`): **{result['coverage']['run1']:.1%}**, "
        f"run2 (`s5_aa2`): **{result['coverage']['run2']:.1%}** (gold S1, {len(gids)} концептов);",
        f"- потери run1→run2: **{len(l12)}** — {', '.join(l12) or '—'};",
        f"- потери run2→run1: **{len(l21)}** — {', '.join(l21) or '—'};",
        f"- **шум-флор = {result['noise_floor_concepts']} концепта** "
        f"(симметрическая разность {result['symmetric_difference']})",
        "",
        "| концепт | run1 votes | run2 votes | покрыт run1 | покрыт run2 |",
        "|---|---|---|---|---|",
    ]
    for g in gids:
        pc = result["per_concept"][g]
        lines.append(
            f"| {g} | {''.join(map(str, pc['run1_votes']))} | {''.join(map(str, pc['run2_votes']))} | "
            f"{pc['covered_run1']} | {pc['covered_run2']} |"
        )
    lines += [
        "",
        "## Метрики колод",
        "",
        "| run | n | corr | atom | edu | dup | trivia |",
        "|---|---|---|---|---|---|---|",
        f"| run1 | {metrics['baseline']['n']} | {metrics['baseline']['corr']} | {metrics['baseline']['atom']} | "
        f"{metrics['baseline']['edu']} | {metrics['baseline']['dup']} | {metrics['baseline']['trivia']} |",
        f"| run2 | {metrics['candidate']['n']} | {metrics['candidate']['corr']} | {metrics['candidate']['atom']} | "
        f"{metrics['candidate']['edu']} | {metrics['candidate']['dup']} | {metrics['candidate']['trivia']} |",
    ]
    (ROOT / "orchestration/orch5/W2-AA.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps({k: result[k] for k in (
        "coverage", "loss_run1_to_run2", "loss_run2_to_run1",
        "noise_floor_concepts", "symmetric_difference", "metrics")}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
