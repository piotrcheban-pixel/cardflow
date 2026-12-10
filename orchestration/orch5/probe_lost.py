"""W1: search both decks for the 10 judge-lost concepts (regex probes, no tokens)."""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
Q = ROOT / "orchestration/orch3/quality"

PROBES = {
    "S0-01": r"вращающ\w* (магнитн\w* )?пол|индукц|наведен|беличь|вращающ\w* момент",
    "S0-02": r"статор|короткозамк|беличь",
    "S0-11": r"потер|кпд",
    "S0-12": r"пусков\w* (момент|ток)|скольжени|S\s*=\s*1|n2\s*=\s*0",
    "S0-14": r"две (любые )?фаз|поменя\w* местами|изменени\w* направлени|реверс",
    "S1-01": r"фотосинтез.{0,120}(энерги|свет)|преобразован\w* энерги|химическ\w* связ",
    "S1-02": r"пигмент|хлорофилл|бактериородопсин|ретиналь",
    "S1-13": r"6\s*(молекул|оборот)|12\s*НАДФН|18\s*АТФ|глюкоз",
    "S2-06": r"резонанс|X_?L\s*=\s*X_?C|равны друг другу|минимальн\w* (полное )?сопротивлен",
    "S2-19": r"пускател|теплов\w* реле|самозапуск|блок-?контакт",
}

DECKS = {
    "S0": ("S0work5", "S0work5"),
    "S1": ("bio", "bio"),
    "S2": ("lab_all", "lab_all"),
}


def load(path: Path):
    raw = json.loads(path.read_text(encoding="utf-8"))
    return raw.get("cards") if isinstance(raw, dict) else raw


def main() -> int:
    for scenario, (b_dir, c_dir) in DECKS.items():
        base = load(Q / "s4_r0" / b_dir / "cards.json")
        cand = load(Q / "s4_twophase_d_already" / c_dir / "cards.json")
        ids = [g for g in PROBES if g.startswith(scenario + "-")]
        for gid in ids:
            rx = re.compile(PROBES[gid], re.IGNORECASE)
            print("=" * 100)
            print(f"{gid}: probe {PROBES[gid]}")
            for label, cards in (("BASELINE", base), ("CANDIDATE", cand)):
                hits = []
                for i, card in enumerate(cards, start=1):
                    text = f"{card.get('front','')}\n{card.get('back','')}"
                    if rx.search(text):
                        hits.append((i, card))
                print(f"  {label}: {len(hits)} hits")
                for i, card in hits:
                    front = " ".join(str(card.get("front", "")).split())
                    back = " ".join(str(card.get("back", "")).split())
                    print(f"    [{i:02d}] F: {front[:130]}")
                    print(f"         B: {back[:160]}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
