"""S5 · A6-v2 агрегатор (воспроизведение aggregate.py без ключа notes + losses v2).

Usage: python orchestration/orch3/s5_aggregate.py s5_w4_s0a s5_w4_s0b s5_w4_s1j s5_w4_s2j
"""
import json
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
AB = ROOT / "orchestration/orch3/quality/ab"
GOLD = ROOT / "orchestration/orch3/quality/gold_concepts"
N_AA = {"S0": 1, "S1": 4, "S2": 3}


def load(p):
    return json.loads((ROOT / p).read_text(encoding="utf-8"))


def norm_list(v):
    if v is None:
        return []
    if isinstance(v, str):
        return [v] if v.strip() else []
    return v


def gold_ids(scenario):
    data = load(f"orchestration/orch3/quality/gold_concepts/{scenario}.json")
    items = data.get("concepts") or data.get("gold") or []
    return [i.get("id") or i.get("gold_id") for i in items]


def aggregate(label, scenario):
    mapping = json.loads((AB / label / "mapping.json").read_text(encoding="utf-8"))
    judges = [j for j in mapping["scenarios"][scenario]["judges"] if j.startswith("J")]
    gids = gold_ids(scenario)
    outs, role = {}, {}
    for j in judges:
        outs[j] = json.loads(
            (AB / label / scenario / f"judge-{j}.out.json").read_text(encoding="utf-8")
        )
        role[j] = dict(mapping["scenarios"][scenario]["judges"][j])

    card_scores = {"baseline": {}, "candidate": {}}
    cov_by_judge = {}
    for j in judges:
        cov_by_judge[j] = {}
        for deck_label, deck in outs[j]["decks"].items():
            if deck_label not in role[j]:
                continue
            r = role[j][deck_label]
            cm = {c["card_id"]: c for c in deck.get("cards", [])}
            for pos, card in enumerate(deck.get("cards", []), start=1):
                key = f"{r}-{pos:02d}"
                card_scores[r].setdefault(key, []).append(
                    (
                        int(card.get("correctness", 1)),
                        int(card.get("atomicity", 1)),
                        int(card.get("educational", 1)),
                        int(card.get("duplicate", 0)),
                        int(card.get("trivia", 0)),
                        int(card.get("answer_in_front", 0)),
                    )
                )
            covered = {}
            for g in gids:
                ok = 0
                for cid in norm_list(deck.get("coverage", {}).get(g)):
                    c = cm.get(cid)
                    if (
                        c
                        and int(c.get("correctness", 0)) >= 3
                        and int(c.get("atomicity", 0)) >= 3
                        and int(c.get("duplicate", 0)) == 0
                        and int(c.get("trivia", 0)) == 0
                    ):
                        ok = 1
                        break
                covered[g] = ok
            cov_by_judge[j][r] = covered

    votes = {}
    for r in ("baseline", "candidate"):
        for g in gids:
            votes[(r, g)] = sum(cov_by_judge[j][r][g] for j in judges)

    cov = {r: {g: 1 if votes[(r, g)] >= 2 else 0 for g in gids} for r in ("baseline", "candidate")}
    G = len(gids)
    cov_b = sum(cov["baseline"].values()) / G
    cov_c = sum(cov["candidate"].values()) / G
    w_concepts = sum(1 for g in gids if cov["candidate"][g] >= cov["baseline"][g]) / G

    def med(xs):
        return statistics.median(xs) if xs else 0

    def metrics(pool):
        rows = list(pool.values())
        if not rows:
            return {"n": 0, "corr": 0, "atom": 0, "edu": 0, "dup": 0, "trivia": 0, "aif": 0}

        def maj(i):
            return sum(1 for row in rows if med([v[i] for v in row]) >= 0.5)

        return {
            "n": len(rows),
            "corr": round(statistics.mean(med([v[0] for v in row]) for row in rows), 3),
            "atom": round(statistics.mean(med([v[1] for v in row]) for row in rows), 3),
            "edu": round(statistics.mean(med([v[2] for v in row]) for row in rows), 3),
            "dup": maj(3),
            "trivia": maj(4),
            "aif": maj(5),
        }

    mb, mc = metrics(card_scores["baseline"]), metrics(card_scores["candidate"])
    q_b = [(v[0] + v[1] + v[2]) / 3 for row in card_scores["baseline"].values() for v in row]
    r_b = statistics.median(q_b) if q_b else 0
    q_c = [
        statistics.median([(v[0] + v[1] + v[2]) / 3 for v in row])
        for row in card_scores["candidate"].values()
    ]
    w_cards = sum(1 for q in q_c if q >= r_b) / len(q_c) if q_c else 0
    n_c = len(card_scores["candidate"])
    win = (G * w_concepts + n_c * w_cards) / (G + n_c) if (G + n_c) else 0

    losses_v2 = [g for g in gids if votes[("baseline", g)] >= 2 and votes[("candidate", g)] == 0]
    splits = [g for g in gids if votes[("baseline", g)] >= 2 and 0 < votes[("candidate", g)] < 2]

    guards = {
        "G2_correctness": mc["corr"] < mb["corr"] - 0.30,
        "G3_atomicity": mc["atom"] < mb["atom"] - 0.30,
        "G4_educational": mc["edu"] < mb["edu"] - 0.30,
        "G5_duplicates": mc["dup"] > mb["dup"] + 2,
        "G6_trivia": mc["trivia"] > mb["trivia"] + 2,
        "G7_answer_in_front": mc["aif"] > mb["aif"] + 1,
        "G9_shortfall": mc["n"] < 0.90 * mb["n"],
    }
    guards_ok = not any(guards.values())
    n_aa = N_AA[scenario]
    if len(losses_v2) > n_aa:
        verdict = "fail"
    elif len(losses_v2) == n_aa:
        verdict = "pass_fragile"
    else:
        verdict = "pass"
    if not guards_ok or win < 0.60:
        verdict = "fail"
    return {
        "label": label,
        "scenario": scenario,
        "judges": judges,
        "gold": G,
        "coverage_baseline": round(cov_b, 4),
        "coverage_candidate": round(cov_c, 4),
        "delta_pp": round(100 * (cov_c - cov_b), 1),
        "win": round(win, 3),
        "losses_v2": losses_v2,
        "splits_v2": splits,
        "n_aa": n_aa,
        "metrics_baseline": mb,
        "metrics_candidate": mc,
        "guards": guards,
        "guards_ok": guards_ok,
        "verdict": verdict,
    }


if __name__ == "__main__":
    labels = sys.argv[1:]
    rows = []
    for lab in labels:
        scen = {"s5_w4_s0a": "S0", "s5_w4_s0b": "S0", "s5_w4_s1j": "S1", "s5_w4_s2j": "S2"}[lab]
        rows.append(aggregate(lab, scen))
    print(json.dumps(rows, ensure_ascii=False, indent=1))
