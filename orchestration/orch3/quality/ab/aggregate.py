"""A6 aggregation: unblind judges, coverage/win/guards (protocol S2-A6 §6)."""
import json
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]


def load(path):
    return json.loads((ROOT / path).read_text(encoding="utf-8"))


def gold_ids(scenario):
    data = load(f"orchestration/orch3/quality/gold_concepts/{scenario}.json")
    if isinstance(data, dict):
        items = data.get("concepts") or data.get("gold") or []
    else:
        items = data
    ids = []
    for item in items:
        ids.append(item.get("id") or item.get("gold_id"))
    return ids


def norm_list(value):
    if value is None:
        return []
    if isinstance(value, str):
        return [value] if value.strip() else []
    return [str(v) for v in value]


def cards_map(deck):
    out = {}
    for i, card in enumerate(deck.get("cards", [])):
        cid = card.get("card_id") or f"card-{i+1}"
        out[cid] = card
    return out


def main(label):
    mapping = load(f"orchestration/orch3/quality/ab/{label}/mapping.json")["scenarios"]
    report = {"label": label, "scenarios": {}}
    for scenario, cfg in mapping.items():
        gids = gold_ids(scenario)
        judges = cfg["judges"]
        data = {}
        for j in judges:
            path = f"orchestration/orch3/quality/ab/{label}/{scenario}/judge-{j}.out.json"
            data[j] = load(path)

        # deck label -> role
        role = {j: dict(judges[j]) for j in judges}  # 'D1' -> 'baseline'|'candidate'

        card_scores = {"baseline": {}, "candidate": {}}
        cov_by_judge = {}
        for j in judges:
            cov_by_judge[j] = {}
            for deck_label, deck in data[j]["decks"].items():
                r = role[j][deck_label]
                cm = cards_map(deck)
                for position, card in enumerate(deck.get("cards", []), start=1):
                    # Ключ — позиция в исходной колоде роли, НЕ метка D1/D2:
                    # у разных Judge одна и та же карточка лежит в разных колодах.
                    key = f"{r}-{position:02d}"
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
                coverage = deck.get("coverage", {})
                for g in gids:
                    ok = False
                    for cid in norm_list(coverage.get(g)):
                        card = cm.get(cid)
                        if not card:
                            continue
                        if (
                            int(card.get("correctness", 0)) >= 3
                            and int(card.get("atomicity", 0)) >= 3
                            and int(card.get("duplicate", 0)) == 0
                            and int(card.get("trivia", 0)) == 0
                        ):
                            ok = True
                            break
                    covered[g] = 1 if ok else 0
                cov_by_judge[j][r] = covered

        cov = {}
        for r in ("baseline", "candidate"):
            cov[r] = {}
            for g in gids:
                cov[r][g] = 1 if sum(cov_by_judge[j][r][g] for j in judges) >= 2 else 0

        G = len(gids)
        cov_b = sum(cov["baseline"].values()) / G if G else 0
        cov_c = sum(cov["candidate"].values()) / G if G else 0
        delta_pp = 100 * (cov_c - cov_b)
        w_concepts = (
            sum(1 for g in gids if cov["candidate"][g] >= cov["baseline"][g]) / G
            if G
            else 0
        )

        def med(values):
            return statistics.median(values) if values else 0

        def metrics(pool):
            rows = list(pool.values())
            if not rows:
                return {"n": 0, "corr": 0, "atom": 0, "edu": 0, "dup": 0, "trivia": 0, "aif": 0}
            corr = statistics.mean(med([v[0] for v in row]) for row in rows)
            atom = statistics.mean(med([v[1] for v in row]) for row in rows)
            edu = statistics.mean(med([v[2] for v in row]) for row in rows)

            def majority(idx):
                return sum(1 for row in rows if med([v[idx] for v in row]) >= 0.5)

            return {
                "n": len(rows),
                "corr": round(corr, 3),
                "atom": round(atom, 3),
                "edu": round(edu, 3),
                "dup": majority(3),
                "trivia": majority(4),
                "aif": majority(5),
            }

        mb = metrics(card_scores["baseline"])
        mc = metrics(card_scores["candidate"])
        # R_B — median quality of baseline cards across judges
        q_b = [
            (v[0] + v[1] + v[2]) / 3 for row in card_scores["baseline"].values() for v in row
        ]
        r_b = statistics.median(q_b) if q_b else 0
        q_c = [
            statistics.median([(v[0] + v[1] + v[2]) / 3 for v in row])
            for row in card_scores["candidate"].values()
        ]
        w_cards = sum(1 for q in q_c if q >= r_b) / len(q_c) if q_c else 0
        n_c = len(card_scores["candidate"])
        win = (G * w_concepts + n_c * w_cards) / (G + n_c) if (G + n_c) else 0

        guards = {}
        guards["G1_coverage_regression"] = [
            g for g in gids if cov["baseline"][g] == 1 and cov["candidate"][g] == 0
        ]
        guards["G2_correctness"] = mc["corr"] < mb["corr"] - 0.30
        guards["G3_atomicity"] = mc["atom"] < mb["atom"] - 0.30
        guards["G4_educational"] = mc["edu"] < mb["edu"] - 0.30
        guards["G5_duplicates"] = mc["dup"] > mb["dup"] + 2
        guards["G6_trivia"] = mc["trivia"] > mb["trivia"] + 2
        guards["G7_answer_in_front"] = mc["aif"] > mb["aif"] + 1
        guards["G9_shortfall"] = mc["n"] < 0.90 * mb["n"]
        # A6-v2 / W5.5: G8 (unanchored) — отдельный публикуемый guard, НЕ в
        # авто-вердикте. Берём счётчики, зафиксированные при сборке паков
        # (`scope_check`), чтобы не пересчитывать нормализацию здесь.
        try:
            pack0 = load(
                f"orchestration/orch3/quality/ab/{label}/{scenario}/judge-J1.pack.json"
            )
            sc = pack0.get("scope_check", {})
            guards["G8_unanchored"] = {
                "baseline": sc.get("baseline_unanchored"),
                "candidate": sc.get("candidate_unanchored"),
                "diagnostic": True,
            }
        except Exception:  # noqa: BLE001 - паки могли не сохраняться
            guards["G8_unanchored"] = {"diagnostic": True, "unavailable": True}
        guards_ok = (
            not guards["G1_coverage_regression"]
            and not any(
                guards[k]
                for k in (
                    "G2_correctness",
                    "G3_atomicity",
                    "G4_educational",
                    "G5_duplicates",
                    "G6_trivia",
                    "G7_answer_in_front",
                    "G9_shortfall",
                )
            )
        )
        if cov_b >= 0.90:
            mode = "ceiling"
            passed = cov_c >= max(cov_b, 0.95) and win >= 0.60 and guards_ok
            verdict = "pass_ceiling" if passed else ("fail_regression" if not guards_ok else "fail_threshold")
        else:
            mode = "absolute"
            passed = delta_pp >= 10.0 and win >= 0.60 and guards_ok
            if not guards_ok:
                verdict = "fail_regression" if guards["G1_coverage_regression"] else "rework"
            else:
                verdict = "pass" if passed else "fail_threshold"

        report["scenarios"][scenario] = {
            "gold_count": G,
            "coverage": {"baseline": round(cov_b, 4), "candidate": round(cov_c, 4), "delta_pp": round(delta_pp, 1), "mode": mode},
            "win": {
                "concepts": round(w_concepts, 3),
                "cards": round(w_cards, 3),
                "combined": round(win, 3),
            },
            "cards": {"baseline": mb, "candidate": mc, "requested_candidate": n_c},
            "guards": guards,
            "guards_ok": guards_ok,
            "verdict": verdict,
        }
    out = ROOT / f"orchestration/orch3/quality/ab/{label}/S2-A6-{label}.json"
    out.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "s2_r1r2")
