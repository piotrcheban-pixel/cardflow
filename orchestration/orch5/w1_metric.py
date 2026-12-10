"""W1: deterministic anchor-coverage metric (port of lib/domain/generation/text/normalize.dart).

No network. Applies the app's own normalizer (lowercase, ё->е, stop words,
rough stemmer) to (a) gold-plan concept anchors and (b) card front+back, then
computes the fraction of anchor terms present in the deck.

Counts:
  deck_union  — union of matched terms over ALL cards of the deck / |anchor terms|
                (this is exactly how CoverageState.acceptCard accumulates).
  max_card    — best single-card fraction.
Also reports per-concept panel votes from the 9 blind judges (majority 2/3).
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
Q = ROOT / "orchestration/orch3/quality"
GOLD = Q / "gold_concepts"
AB = Q / "ab/s4_twophase_d_already"

STOP = set("""а без более бы был была были было быть в вам вас весь во вот все всего всех вы где да даже
для до его ее ей ему если есть еще же за затем и из или им их к как какая какие какое какой ко когда
которая которое которые который кроме ли либо между менее мне может можно мы на над надо например не
него нее ней нет ни них но ну нужно о об однако он она они оно от очень по под после потом потому
поэтому при про с сам самый себя со так также такой там те тем то того тоже только том тот ту ты у уже
чего чей чем чему через что чтобы чья чье эта эти это этот я""".split())

SUFFIXES3 = """ами ями ого его ому ему ыми ими ать ять ить еть уть ыть ость""".split()
SUFFIXES2 = """ая яя ое ее ые ие ой ый ий ым им ом ем ам ям ах ях ов ев ей ую юю ых их
ет ут ют ит ат ят ся ть""".split()
SUFFIXES1 = list("аяоеуюыиьй")
VOWEL_ENDING = re.compile("[аяоеуюыи]")
SPACE_RUN = re.compile(r"\s+")
TERM_SEP = re.compile(r"[^a-zа-я0-9]+")
INVISIBLE = re.compile("[\u00ad\u200b\u200c\u200d\u2060\ufeff]")
LINEBREAK_HYPHEN = re.compile(r"-\s*[\r\n]+\s*")


def norm_text(text: str) -> str:
    cleaned = INVISIBLE.sub("", text or "")
    cleaned = LINEBREAK_HYPHEN.sub("", cleaned)
    cleaned = cleaned.lower().replace("ё", "е")
    return SPACE_RUN.sub(" ", cleaned).strip()


def strip_ending(word: str) -> str:
    for group in (SUFFIXES3, SUFFIXES2, SUFFIXES1):
        for suffix in group:
            if len(word) - len(suffix) < 3:
                continue
            if word.endswith(suffix):
                return word[: -len(suffix)]
    return word


def stem(word: str) -> str:
    if len(word) <= 3:
        return word
    first = strip_ending(word)
    if len(first) <= 3 or not VOWEL_ENDING.search(first):
        return first
    second = strip_ending(first)
    return second if len(second) >= 3 else first


def normalize_terms(text: str, min_len: int = 2) -> list[str]:
    norm = norm_text(text)
    if not norm:
        return []
    terms: list[str] = []
    seen: set[str] = set()
    for raw in TERM_SEP.split(norm):
        if len(raw) < min_len or raw in STOP:
            continue
        t = stem(raw)
        if len(t) < 2 or t in seen:
            continue
        seen.add(t)
        terms.append(t)
    return terms


DECKS = {
    "S0": ("S0work5", "S0work5"),
    "S1": ("bio", "bio"),
    "S2": ("lab_all", "lab_all"),
}


def load_cards(path: Path) -> list[dict]:
    raw = json.loads(path.read_text(encoding="utf-8"))
    return raw.get("cards") if isinstance(raw, dict) else raw


def concept_anchor(concept: dict, field: str) -> str:
    return concept.get(field) or ""


def main(field: str = "concept") -> int:
    mapping = json.loads((AB / "mapping.json").read_text(encoding="utf-8"))["scenarios"]
    result: dict = {"version": 1, "anchor_field": field, "scenarios": {}}
    thresholds = [0.4, 0.5, 0.6, 0.7, 0.8]
    for scenario, (b_dir, c_dir) in DECKS.items():
        concepts = json.loads((GOLD / f"{scenario}.json").read_text(encoding="utf-8"))["concepts"]
        decks = {
            "baseline": load_cards(Q / "s4_r0" / b_dir / "cards.json"),
            "candidate": load_cards(Q / "s4_twophase_d_already" / c_dir / "cards.json"),
        }
        deck_terms = {
            role: [set(normalize_terms(f"{c.get('front','')}\n{c.get('back','')}")) for c in cards]
            for role, cards in decks.items()
        }
        # judge panel votes per concept (majority 2/3), same rule as aggregate.py
        judges = mapping[scenario]["judges"]
        votes = {}
        for judge, role in judges.items():
            out = json.loads((AB / scenario / f"judge-{judge}.out.json").read_text(encoding="utf-8"))
            by_role = {role[d]: deck for d, deck in out["decks"].items()}
            for r, deck in by_role.items():
                cm = {c["card_id"]: c for c in deck["cards"]}
                for g in [c["id"] for c in concepts]:
                    ok = False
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
                            ok = True
                            break
                    votes.setdefault(g, {}).setdefault(r, []).append(1 if ok else 0)
        rows = []
        for concept in concepts:
            gid = concept["id"]
            terms = normalize_terms(concept_anchor(concept, field))
            term_set = set(terms)
            row = {"id": gid, "terms": len(terms), "anchor": " ".join(terms), "decks": {}}
            for role in ("baseline", "candidate"):
                union: set[str] = set()
                best = 0.0
                best_idx = -1
                for idx, card_terms in enumerate(deck_terms[role], start=1):
                    matched = term_set & card_terms
                    union |= matched
                    ratio = len(matched) / len(term_set) if term_set else 0.0
                    if ratio > best:
                        best, best_idx = ratio, idx
                row["decks"][role] = {
                    "union_ratio": round(len(union) / len(term_set), 3) if term_set else 0.0,
                    "max_card_ratio": round(best, 3),
                    "max_card_index": best_idx,
                    "at": {str(t): int(len(union) / len(term_set) >= t) if term_set else 0 for t in thresholds},
                }
            vb = votes.get(gid, {}).get("baseline", [0, 0, 0])
            vc = votes.get(gid, {}).get("candidate", [0, 0, 0])
            row["judge"] = {
                "votes_b": vb,
                "votes_c": vc,
                "covered_b": int(sum(vb) >= 2),
                "covered_c": int(sum(vc) >= 2),
            }
            rows.append(row)
        result["scenarios"][scenario] = {
            "concepts": rows,
            "judge_g1_lost": [r["id"] for r in rows if r["judge"]["covered_b"] and not r["judge"]["covered_c"]],
        }
    dest = ROOT / "orchestration/orch5/w1_metric.json"
    dest.write_text(json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8")
    print(f"wrote {dest}")

    # summary: for G1-lost concepts, metric on 0.6
    print("\nG1-lost concepts: metric (0.6) vs judge")
    for scenario, sdata in result["scenarios"].items():
        print(f"\n{scenario}")
        for r in sdata["concepts"]:
            j = r["judge"]
            if not (j["covered_b"] and not j["covered_c"]):
                continue
            b = r["decks"]["baseline"]
            c = r["decks"]["candidate"]
            print(
                f"  {r['id']}: metricB union={b['union_ratio']:.2f} max={b['max_card_ratio']:.2f} "
                f"| metricC union={c['union_ratio']:.2f} max={c['max_card_ratio']:.2f} "
                f"| judge B={j['votes_b']} C={j['votes_c']}"
            )
    # overall agreement at each threshold
    print("\nAgreement metric(covered) vs judge majority per threshold")
    for t in thresholds:
        agree = tot = 0
        for scenario, sdata in result["scenarios"].items():
            for r in sdata["concepts"]:
                for role, key in (("baseline", "votes_b"), ("candidate", "votes_c")):
                    m = r["decks"][role]["at"][str(t)]
                    j = int(sum(r["judge"][key]) >= 2)
                    agree += int(m == j)
                    tot += 1
        print(f"  t={t}: {agree}/{tot} = {agree / tot:.3f}")
    return 0


if __name__ == "__main__":
    field = sys.argv[1] if len(sys.argv) > 1 else "concept"
    sys.exit(main(field))
