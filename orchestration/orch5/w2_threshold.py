"""W2.3: anchor-coverage threshold calibration (metric value -> judge verdict).

For every threshold: agreement, Cohen's kappa, precision/recall of
"metric covered" against the judge 2-of-3 coverage bit, and confusion counts.
Also a binned table (metric max_card ratio -> share of judge-covered).
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
data = json.loads((ROOT / "orchestration/orch5/w1_plan_metric.json").read_text(encoding="utf-8"))


def kappa(pairs):
    n = len(pairs)
    if not n:
        return 0.0
    po = sum(1 for a, b in pairs if a == b) / n
    pa = sum(a for a, _ in pairs) / n
    pb = sum(b for _, b in pairs) / n
    pe = pa * pb + (1 - pa) * (1 - pb)
    return (po - pe) / (1 - pe) if pe < 1 else 0.0


def pairs_for(mode, t):
    out = []
    for s in data["scenarios"].values():
        for r in s["concepts"]:
            for role, key in (("baseline", "votes_b"), ("candidate", "votes_c")):
                out.append((r["decks"][role][mode][t], int(sum(r["judge"][key]) >= 2)))
    return out


report = {}
for mode in ("union_at", "max_at"):
    mode_rows = {}
    for t in [str(x) for x in data["thresholds"]]:
        pairs = pairs_for(mode, t)
        tp = sum(1 for m, j in pairs if m == 1 and j == 1)
        fp = sum(1 for m, j in pairs if m == 1 and j == 0)
        fn = sum(1 for m, j in pairs if m == 0 and j == 1)
        tn = sum(1 for m, j in pairs if m == 0 and j == 0)
        precision = tp / (tp + fp) if tp + fp else 0.0
        recall = tp / (tp + fn) if tp + fn else 0.0
        mode_rows[t] = {
            "agreement": round((tp + tn) / len(pairs), 3),
            "kappa": round(kappa(pairs), 3),
            "precision": round(precision, 3),
            "recall": round(recall, 3),
            "tp": tp,
            "fp": fp,
            "fn": fn,
            "tn": tn,
        }
    report[mode] = mode_rows

# binned view on the max-card ratio (continuous)
bins = [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 1.01]
rows = []
for lo, hi in zip(bins[:-1], bins[1:]):
    vals = []
    for s in data["scenarios"].values():
        for r in s["concepts"]:
            for role, key in (("baseline", "votes_b"), ("candidate", "votes_c")):
                v = r["decks"][role]["max_card_ratio"]
                if lo <= v < hi:
                    vals.append(int(sum(r["judge"][key]) >= 2))
    if vals:
        rows.append({"bin": f"{lo:.1f}-{hi:.1f}", "n": len(vals), "judge_covered": sum(vals), "share": round(sum(vals) / len(vals), 3)})

best = max(
    ((mode, t, row) for mode, rs in report.items() for t, row in rs.items()),
    key=lambda x: (x[2]["kappa"], x[2]["agreement"]),
)
print(json.dumps(report, ensure_ascii=False, indent=1))
print("bins:", json.dumps(rows, ensure_ascii=False))
print("best:", best[0], best[1], best[2])
(ROOT / "orchestration/orch5/w2_threshold.json").write_text(
    json.dumps({"thresholds": report, "bins": rows, "best": {"mode": best[0], "t": best[1], **best[2]}}, ensure_ascii=False, indent=1),
    encoding="utf-8",
)
