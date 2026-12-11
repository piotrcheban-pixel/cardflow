"""Generic blind pair judge (A6 protocol code reused from orchestration/orch4/a6_judge.py).

Usage:
  python orchestration/orch5/pair_judge.py --label s5_s0aa --scenario S0 \
      --baseline-label s4_r0 --candidate-label s5_s0aa [--dry-run] [--only J3]

Roles: "baseline" = baseline label, "candidate" = candidate label.
Secrets: DEEPSEEK_API_KEY from environment; never printed.
Ledger (S6-P5.3): каждый успешный вызов дописывает строку судьи в
`orchestration/orch3/live_cost.jsonl` (`call_type: "judge"`, tariff по Пекину,
цена в `cost_cny`), помимо локального `judge_ledger.json`.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import random
import sys
import time
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ORCH4 = Path(__file__).resolve().parents[1] / "orch4"
sys.path.insert(0, str(ORCH4))
import a6_judge as a6  # noqa: E402

# S6-P5.3: каждый успешный судейский вызов пишется в общий ledger расходов
# (`orchestration/orch3/live_cost.jsonl`), а не только в `judge_ledger.json`.
ORCH3 = Path(__file__).resolve().parents[1] / "orch3"
sys.path.insert(0, str(ORCH3))
import judge_ledger  # noqa: E402


def call_deepseek(system: str, user: str, api_key: str, timeout: int = 600):
    body = {
        "model": a6.MODEL,
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ],
        "temperature": 0.0,
        "max_tokens": 16000,
        "response_format": {"type": "json_object"},
        "stream": False,
    }
    data = json.dumps(body, ensure_ascii=False).encode("utf-8")
    request = urllib.request.Request(
        a6.API_URL,
        data=data,
        headers={"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return json.loads(response.read().decode("utf-8"))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--label", required=True)
    parser.add_argument("--scenario", default="S0")
    parser.add_argument("--baseline-label", required=True)
    parser.add_argument("--candidate-label", required=True)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--only", default="J1,J2,J3")
    parser.add_argument("--skip-existing", action="store_true")
    args = parser.parse_args()
    api_key = os.environ.get("DEEPSEEK_API_KEY")
    if not api_key:
        print("DEEPSEEK_API_KEY отсутствует", file=sys.stderr)
        return 2
    scenario = args.scenario
    cfg = a6.SCENARIOS[scenario]
    gold = a6.gold_of(scenario)
    gold_ids = [g["id"] for g in gold]
    baseline = a6.cards_of(args.baseline_label, cfg["baseline"])
    candidate = a6.cards_of(args.candidate_label, cfg["candidate"])
    material = (a6.ROOT / cfg["material"]).read_text(encoding="utf-8")
    scope_check = {
        "baseline_unanchored": a6.anchored_counts(baseline, material),
        "candidate_unanchored": a6.anchored_counts(candidate, material),
        "baseline_n": len(baseline),
        "candidate_n": len(candidate),
    }
    print(
        f"{scenario}: baseline {len(baseline)}, candidate {len(candidate)}, "
        f"unanchored {scope_check['baseline_unanchored']}/{scope_check['candidate_unanchored']}",
        flush=True,
    )
    out_dir = a6.ROOT / "orchestration/orch3/quality/ab" / args.label
    scenario_dir = out_dir / scenario
    scenario_dir.mkdir(parents=True, exist_ok=True)
    mapping_path = out_dir / "mapping.json"
    mapping = (
        json.loads(mapping_path.read_text(encoding="utf-8"))
        if mapping_path.exists()
        else {"label": args.label, "sealed_at": datetime.now(timezone.utc).isoformat(), "scenarios": {}}
    )
    ledger = []
    failures = []
    todo = {}
    for judge_id in [j.strip() for j in args.only.split(",") if j.strip()]:
        seed_text = f"{scenario}|{args.label}|{judge_id}|a6-v1"
        seed = int(hashlib.sha256(seed_text.encode()).hexdigest()[:16], 16)
        rng = random.Random(seed)
        flip = rng.random() < 0.5
        deck_map = (
            {"D1": "baseline", "D2": "candidate"} if flip
            else {"D1": "candidate", "D2": "baseline"}
        )
        order_rng = random.Random(
            int(hashlib.sha256((seed_text + "|deck-order").encode()).hexdigest()[:16], 16)
        )
        decks = {
            "D1": a6.pack_deck(baseline if deck_map["D1"] == "baseline" else candidate, "D1", order_rng),
            "D2": a6.pack_deck(baseline if deck_map["D2"] == "baseline" else candidate, "D2", order_rng),
        }
        user = a6.USER_TEMPLATE.format(
            scenario=scenario,
            scope=cfg["scope"],
            gold_json=json.dumps(gold, ensure_ascii=False, indent=1),
            d1_json=json.dumps(decks["D1"], ensure_ascii=False),
            d2_json=json.dumps(decks["D2"], ensure_ascii=False),
            judge_id=judge_id,
        )
        pack = {
            "pack_version": 1,
            "rubric_version": "a6-v1",
            "judge_id": judge_id,
            "scenario": scenario,
            "scope": cfg["scope"],
            "gold": gold,
            "decks": decks,
            "scope_check": scope_check,
        }
        pack_text = json.dumps(pack, ensure_ascii=False, indent=1)
        (scenario_dir / f"judge-{judge_id}.pack.json").write_text(pack_text, encoding="utf-8")
        mapping["scenarios"].setdefault(scenario, {"judges": {}})["judges"][judge_id] = deck_map
        mapping_path.write_text(json.dumps(mapping, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"  pack {judge_id}: {len(pack_text)} chars, D1={deck_map['D1']}", flush=True)
        out_path = scenario_dir / f"judge-{judge_id}.out.json"
        if args.skip_existing and out_path.exists():
            prev = json.loads(out_path.read_text(encoding="utf-8"))
            if prev.get("pack_sha256") == a6.sha256_text(pack_text):
                print(f"  out {judge_id}: skip (pack hash match)", flush=True)
                continue
        todo[judge_id] = (user, pack_text)
    if args.dry_run:
        return 0
    for judge_id, (user, pack_text) in todo.items():
        last_error = None
        for attempt in range(2):
            usage = None
            try:
                started = time.time()
                response = call_deepseek(a6.SYSTEM_PROMPT, user, api_key)
                usage = response.get("usage")
                latency = time.time() - started
                parsed = a6.parse_judge_json(response["choices"][0]["message"]["content"])
                parsed.setdefault("judge_id", judge_id)
                parsed.setdefault("scenario", scenario)
                for label in ("D1", "D2"):
                    deck = parsed.setdefault("decks", {}).setdefault(label, {"cards": [], "coverage": {}})
                    deck.setdefault("cards", [])
                    cov = deck.setdefault("coverage", {})
                    for gid in gold_ids:
                        cov.setdefault(gid, [])
                out = {
                    "judge_id": judge_id,
                    "scenario": scenario,
                    "model": a6.MODEL,
                    "temperature": 0.0,
                    "seed": f"{scenario}|{args.label}|{judge_id}|a6-v1",
                    "pack_sha256": a6.sha256_text(pack_text),
                    "latency_s": round(latency, 1),
                    "usage": response.get("usage"),
                    "decks": parsed["decks"],
                    "notes": parsed.get("notes", ""),
                }
                (scenario_dir / f"judge-{judge_id}.out.json").write_text(
                    json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8"
                )
                ledger.append(
                    {
                        "ts": datetime.now(timezone.utc).isoformat(),
                        "label": args.label,
                        "scenario": scenario,
                        "judge": judge_id,
                        "model": a6.MODEL,
                        "usage": response.get("usage"),
                        "latency_s": round(latency, 1),
                    }
                )
                cost_row = judge_ledger.write_judge_call(
                    label=args.label,
                    scenario=scenario,
                    judge=judge_id,
                    model=a6.MODEL,
                    usage=response.get("usage"),
                )
                print(
                    f"  out {judge_id}: ok ({latency:.1f}s) "
                    f"tariff={cost_row['tariff']} "
                    f"cost=¥{cost_row['cost_cny']:.6f}",
                    flush=True,
                )
                last_error = None
                break
            except Exception as exc:  # noqa: BLE001
                last_error = exc
                print(f"  out {judge_id}: error {exc}", file=sys.stderr, flush=True)
                # S8-P7.0: неудачная попытка — отдельная строка ok:false.
                judge_ledger.write_ok_false(
                    label=args.label,
                    scenario=scenario,
                    judge=judge_id,
                    model=a6.MODEL,
                    usage=usage,
                    error=exc,
                )
                time.sleep(3)
        if last_error is not None:
            failures.append(judge_id)
    if ledger:
        ledger_path = out_dir / "judge_ledger.json"
        existing = json.loads(ledger_path.read_text(encoding="utf-8")) if ledger_path.exists() else []
        ledger_path.write_text(json.dumps(existing + ledger, ensure_ascii=False, indent=2), encoding="utf-8")
    if failures:
        print(f"failed judges: {', '.join(failures)}", file=sys.stderr)
        return 3
    print(f"mapping sealed: {mapping_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
