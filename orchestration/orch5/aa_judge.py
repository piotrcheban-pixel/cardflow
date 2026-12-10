"""W2.1: blind A/A judge runner (baseline run1 vs baseline run2, S1).

Reuses the exact session-4 protocol code (a6_judge.py): same system/user prompts,
same 3 blind judges, temperature 0, JSON object, sealed mapping.
Secrets: DEEPSEEK_API_KEY from environment; never printed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import random
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

ORCH4 = Path(__file__).resolve().parents[1] / "orch4"
sys.path.insert(0, str(ORCH4))
import a6_judge as a6  # noqa: E402

LABEL = "s5_aa_v2"
RUN1 = "s5_aa1"
RUN2 = "s5_aa2"
SCENARIO = "S1"
CFG = a6.SCENARIOS[SCENARIO]
OUT_DIR = a6.ROOT / "orchestration/orch3/quality/ab" / LABEL


def call_deepseek(system: str, user: str, api_key: str, timeout: int = 300):
    """Same request as a6.call_deepseek, but with a bounded read timeout (П4)."""
    import urllib.request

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
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--only", default="J1,J2,J3")
    parser.add_argument("--skip-existing", action="store_true")
    args = parser.parse_args()
    only = [j.strip() for j in args.only.split(",") if j.strip()]
    api_key = os.environ.get("DEEPSEEK_API_KEY")
    if not api_key:
        print("DEEPSEEK_API_KEY отсутствует", file=sys.stderr)
        return 2
    gold = a6.gold_of(SCENARIO)
    gold_ids = [g["id"] for g in gold]
    run1 = a6.cards_of(RUN1, CFG["baseline"])
    run2 = a6.cards_of(RUN2, CFG["candidate"])
    material = (a6.ROOT / CFG["material"]).read_text(encoding="utf-8")
    scope_check = {
        "run1_unanchored": a6.anchored_counts(run1, material),
        "run2_unanchored": a6.anchored_counts(run2, material),
        "run1_n": len(run1),
        "run2_n": len(run2),
    }
    print(f"A/A S1: run1 {len(run1)}, run2 {len(run2)}, unanchored "
          f"{scope_check['run1_unanchored']}/{scope_check['run2_unanchored']}")
    scenario_dir = OUT_DIR / SCENARIO
    scenario_dir.mkdir(parents=True, exist_ok=True)
    mapping_path = OUT_DIR / "mapping.json"
    mapping = (
        json.loads(mapping_path.read_text(encoding="utf-8"))
        if mapping_path.exists()
        else {"label": LABEL, "sealed_at": datetime.now(timezone.utc).isoformat(), "scenarios": {}}
    )
    ledger = []
    failures = []
    judges = {}
    for judge_id in only:
        seed_text = f"{SCENARIO}|{LABEL}|{judge_id}|a6-v1"
        seed = int(hashlib.sha256(seed_text.encode()).hexdigest()[:16], 16)
        rng = random.Random(seed)
        flip = rng.random() < 0.5
        deck_map = (
            {"D1": "baseline", "D2": "candidate"} if flip
            else {"D1": "candidate", "D2": "baseline"}
        )
        order_rng = random.Random(int(hashlib.sha256((seed_text + "|deck-order").encode()).hexdigest()[:16], 16))
        decks = {
            "D1": a6.pack_deck(run1 if deck_map["D1"] == "baseline" else run2, "D1", order_rng),
            "D2": a6.pack_deck(run1 if deck_map["D2"] == "baseline" else run2, "D2", order_rng),
        }
        user = a6.USER_TEMPLATE.format(
            scenario=SCENARIO,
            scope=CFG["scope"],
            gold_json=json.dumps(gold, ensure_ascii=False, indent=1),
            d1_json=json.dumps(decks["D1"], ensure_ascii=False),
            d2_json=json.dumps(decks["D2"], ensure_ascii=False),
            judge_id=judge_id,
        )
        pack = {
            "pack_version": 1,
            "rubric_version": "a6-v1",
            "judge_id": judge_id,
            "scenario": SCENARIO,
            "scope": CFG["scope"],
            "gold": gold,
            "decks": decks,
            "scope_check": scope_check,
        }
        pack_text = json.dumps(pack, ensure_ascii=False, indent=1)
        (scenario_dir / f"judge-{judge_id}.pack.json").write_text(pack_text, encoding="utf-8")
        mapping["scenarios"].setdefault(SCENARIO, {"judges": {}})["judges"][judge_id] = deck_map
        mapping_path.write_text(json.dumps(mapping, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"  pack {judge_id}: {len(pack_text)} bytes, D1={deck_map['D1']}", flush=True)
        out_path = scenario_dir / f"judge-{judge_id}.out.json"
        if args.skip_existing and out_path.exists():
            prev = json.loads(out_path.read_text(encoding="utf-8"))
            if prev.get("pack_sha256") == a6.sha256_text(pack_text):
                print(f"  out {judge_id}: skip (pack hash match)", flush=True)
                continue
        judges[judge_id] = (deck_map, user, pack_text)
    if args.dry_run:
        return 0
    for judge_id, (deck_map, user, pack_text) in judges.items():
        last_error = None
        for attempt in range(2):
            try:
                started = time.time()
                response = call_deepseek(a6.SYSTEM_PROMPT, user, api_key)
                latency = time.time() - started
                parsed = a6.parse_judge_json(response["choices"][0]["message"]["content"])
                parsed.setdefault("judge_id", judge_id)
                parsed.setdefault("scenario", SCENARIO)
                for label in ("D1", "D2"):
                    deck = parsed.setdefault("decks", {}).setdefault(label, {"cards": [], "coverage": {}})
                    deck.setdefault("cards", [])
                    cov = deck.setdefault("coverage", {})
                    for gid in gold_ids:
                        cov.setdefault(gid, [])
                out = {
                    "judge_id": judge_id,
                    "scenario": SCENARIO,
                    "model": a6.MODEL,
                    "temperature": 0.0,
                    "seed": f"{SCENARIO}|{LABEL}|{judge_id}|a6-v1",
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
                        "label": LABEL,
                        "scenario": SCENARIO,
                        "judge": judge_id,
                        "model": a6.MODEL,
                        "usage": response.get("usage"),
                        "latency_s": round(latency, 1),
                    }
                )
                print(f"  out {judge_id}: ok ({latency:.1f}s)", flush=True)
                last_error = None
                break
            except Exception as exc:  # noqa: BLE001
                last_error = exc
                print(f"  out {judge_id}: error {exc}", file=sys.stderr)
                time.sleep(3)
        if last_error is not None:
            failures.append(judge_id)
    if ledger:
        ledger_path = OUT_DIR / "judge_ledger.json"
        existing = json.loads(ledger_path.read_text(encoding="utf-8")) if ledger_path.exists() else []
        ledger_path.write_text(json.dumps(existing + ledger, ensure_ascii=False, indent=2), encoding="utf-8")
    if failures:
        print(f"failed judges: {', '.join(failures)}", file=sys.stderr)
        return 3
    print(f"mapping sealed: {mapping_path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
