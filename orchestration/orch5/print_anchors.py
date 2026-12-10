"""Print gold-plan anchors for review."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
for s in ("S0", "S1", "S2"):
    plan = json.loads(
        (ROOT / f"orchestration/orch3/quality/gold_plan/{s}.json").read_text(encoding="utf-8")
    )
    print("=" * 50, s)
    for c in plan["concepts"]:
        print(f"{c['id']} [{c['anchor_terms_count']}t] {c['anchor_quote'][:300]}")
