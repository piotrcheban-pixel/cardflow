"""S5-P4.2 · судья для S6 (content-types) и S11 (ELI5).

Usage:
  python orchestration/orch3/s5_p4_content_judge.py --label s5_p4_s6 --scenario bio --rubric s6
  python orchestration/orch3/s5_p4_content_judge.py --label s5_p4_s11 --scenario bio --rubric eli5

Пишет orchestration/orch3/quality/ab/<label>/<scenario>/judge-<J>.out.json и summary.
S6-P5.3: каждый успешный вызов также пишется строкой судьи в общий ledger
`orchestration/orch3/live_cost.jsonl` (`call_type: "judge"`, tariff по Пекину).
"""
import argparse
import json
import os
import statistics
import sys
import time
import urllib.request
from pathlib import Path

import judge_ledger

ROOT = Path(__file__).resolve().parents[2]
API_URL = "https://api.deepseek.com/chat/completions"
MODEL = "deepseek-chat"

RUBRICS = {
    "s6": (
        "Оцени каждую карточку: относится ли её содержание ТОЛЬКО к формулам и определениям "
        "(формула, закон, определение термина). Карточка, в которой есть числа/даты/имена/"
        "процедуры/примеры как самостоятельный ответ, НЕ относится. Верни JSON: "
        '{"cards":[{"id":1,"kind":"formula|definition|other","violation":"numbers|dates|names|procedure|example|none","scores":[{"concept_only":0|1}]}],'
        '"summary":{"compliant":N,"total":M}}.'
    ),
    "eli5": (
        "Оцени каждую карточку по рубрике ELI5 («объясни как 5-летнему»): простота языка (1–5), "
        "отсутствие жаргона (1–5), точность (1–5), польза для ребёнка (1–5), сохранён ли вопрос "
        "(1–5). Верни JSON: {\"cards\":[{\"id\":1,\"simplicity\":1-5,\"no_jargon\":1-5,"
        "\"correctness\":1-5,\"child_useful\":1-5,\"question_preserved\":1-5}],"
        "\"summary\":{\"mean_simplicity\":x,\"mean_no_jargon\":x,\"mean_correctness\":x,"
        "\"mean_child_useful\":x}}."
    ),
}


def call(system_prompt, user, key):
    body = json.dumps(
        {
            "model": MODEL,
            "temperature": 0,
            "max_tokens": 1600,
            "response_format": {"type": "json_object"},
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user},
            ],
        }
    ).encode("utf-8")
    req = urllib.request.Request(
        API_URL,
        data=body,
        headers={"Content-Type": "application/json", "Authorization": f"Bearer {key}"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=300) as resp:
        return json.loads(resp.read().decode("utf-8"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", required=True)
    ap.add_argument("--scenario", default="bio")
    ap.add_argument("--rubric", required=True, choices=list(RUBRICS))
    ap.add_argument("--judges", default="J1,J2,J3")
    args = ap.parse_args()
    key = os.environ.get("DEEPSEEK_API_KEY")
    if not key:
        print("no key", file=sys.stderr)
        return 2

    cards_path = ROOT / "orchestration/orch3/quality" / args.label / args.scenario / "cards.json"
    raw = json.loads(cards_path.read_text(encoding="utf-8"))
    cards = raw["cards"] if isinstance(raw, dict) else raw
    material = (ROOT / "orchestration/genopt/materials/photosynthesis.txt").read_text(encoding="utf-8")
    material = material[:6000]
    deck = [
        {"id": i + 1, "front": (c.get("front") or "")[:400], "back": (c.get("back") or "")[:500]}
        for i, c in enumerate(cards)
    ]
    user = (
        "МАТЕРИАЛ (фрагмент):\n" + material + "\n\nКАРТОЧКИ:\n" + json.dumps(deck, ensure_ascii=False)
    )
    out_dir = ROOT / "orchestration/orch3/quality/ab" / args.label / args.scenario
    out_dir.mkdir(parents=True, exist_ok=True)
    results = {}
    ledger = []
    for j in [x.strip() for x in args.judges.split(",") if x.strip()]:
        last = None
        for attempt in range(2):
            usage = None
            try:
                t0 = time.time()
                resp = call(RUBRICS[args.rubric], user, key)
                usage = resp.get("usage")
                content = resp["choices"][0]["message"]["content"]
                parsed = json.loads(content)
                parsed["judge_id"] = j
                (out_dir / f"judge-{j}.out.json").write_text(
                    json.dumps(parsed, ensure_ascii=False, indent=1), encoding="utf-8"
                )
                results[j] = parsed
                ledger.append({"judge": j, "usage": resp.get("usage"), "latency_s": round(time.time() - t0, 1)})
                # S6-P5.3: общий ledger расходов (`live_cost.jsonl`) — одна
                # строка на успешный судейский вызов, как у A6-судей.
                cost_row = judge_ledger.write_judge_call(
                    label=args.label,
                    scenario=args.scenario,
                    judge=j,
                    model=MODEL,
                    usage=resp.get("usage"),
                )
                print(
                    f"{j}: ok ({ledger[-1]['latency_s']}s) "
                    f"tariff={cost_row['tariff']} cost=¥{cost_row['cost_cny']:.6f}"
                )
                last = None
                break
            except Exception as exc:  # noqa: BLE001
                last = exc
                print(f"{j}: error {exc}", file=sys.stderr)
                # S8-P7.0: неудачная попытка — отдельная строка ok:false.
                judge_ledger.write_ok_false(
                    label=args.label,
                    scenario=args.scenario,
                    judge=j,
                    model=MODEL,
                    usage=usage,
                    error=exc,
                )
                time.sleep(3)
        if last is not None:
            print(f"{j}: failed", file=sys.stderr)
            return 1
    summary = {"label": args.label, "scenario": args.scenario, "rubric": args.rubric, "judges": list(results)}
    if args.rubric == "s6":
        comp, tot = [], []
        for r in results.values():
            s = r.get("summary", {})
            comp.append(int(s.get("compliant", 0)))
            tot.append(int(s.get("total", len(deck))))
        summary["compliant_median"] = statistics.median(comp)
        summary["total"] = statistics.median(tot)
        summary["share"] = round(statistics.median(comp) / max(1, statistics.median(tot)), 3)
    else:
        for field in ("simplicity", "no_jargon", "correctness", "child_useful"):
            vals = []
            for r in results.values():
                for c in r.get("cards", []):
                    if field in c:
                        vals.append(float(c[field]))
            summary[f"mean_{field}"] = round(statistics.mean(vals), 2) if vals else None
    (out_dir / "judge-summary.json").write_text(
        json.dumps({"summary": summary, "ledger": ledger}, ensure_ascii=False, indent=1), encoding="utf-8"
    )
    print(json.dumps(summary, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
