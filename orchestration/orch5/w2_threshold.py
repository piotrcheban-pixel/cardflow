"""Metric-vs-judge agreement/kappa at each threshold (W2.3 input)."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
data = json.loads((ROOT / "orchestration/orch5/w1_plan_metric.json").read_text(encoding="utf-8"))


def kappa(pairs):
    n = len(pairs)
    po = sum(1 for a, b in pairs if a == b) / n
    pa = sum(a for a, _ in pairs) / n
    pb = sum(b for _, b in pairs) / n
    pe = pa * pb + (1 - pa) * (1 - pb)
    return (po - pe) / (1 - pe) if pe < 1 else 0.0


for mode in ("union_at", "max_at"):
    print(mode)
    for t in [str(x) for x in data["thresholds"]]:
        pairs = []
        for s in data["scenarios"].values():
            for r in s["concepts"]:
                for role, key in (("baseline", "votes_b"), ("candidate", "votes_c")):
                    m = r["decks"][role][mode][t]
                    j = int(sum(r["judge"][key]) >= 2)
                    pairs.append((m, j))
        agree = sum(1 for a, b in pairs if a == b) / len(pairs)
        print(f"  t={t:<5} agree={agree:.3f} kappa={kappa(pairs):.3f}")
