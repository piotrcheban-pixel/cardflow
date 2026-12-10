"""W1.1: build the frozen gold plan per fixture from the SOURCE DOCUMENT only.

For every frozen gold concept (quality/gold_concepts/<S>.json, sha256 recorded)
we select the document evidence sentence(s) from the line window named in
`source_hint`, scored by lexical overlap with the concept statement. No cards,
no CoverageState, no model are involved. The selected quotes + their normalized
terms are frozen into quality/gold_plan/<S>.json with a sha256.

Usage: python orchestration/orch5/build_gold_plan.py
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from datetime import date
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from w1_metric import normalize_terms  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
GOLD = ROOT / "orchestration/orch3/quality/gold_concepts"
OUT = ROOT / "orchestration/orch3/quality/gold_plan"

MATERIALS = {
    "S0": {
        "path": "orchestration/orch4/materials/S0_work5.txt",
        "source_path": "test/fixtures/documents/lab_works_extract.txt",
        "line_offset": 619,  # original line 620 == fragment line 1
        "scope": "Работа №5: строки 620–856 исходной методички (scoped fragment)",
    },
    "S1": {
        "path": "orchestration/genopt/materials/photosynthesis.txt",
        "line_offset": 0,
        "scope": "Весь документ (статья «Фотосинтез»)",
    },
    "S2": {
        "path": "orchestration/genopt/materials/owner_lab_journal.txt",
        "line_offset": 0,
        "scope": "Весь документ (лабораторный журнал, работы №1–№5)",
    },
}

RANGE_RE = re.compile(r"(\d+)(?:\s*[–-]\s*(\d+))?")
SENT_SPLIT = re.compile(r"(?<=[.!?;])\s+|\n")


def sha256_bytes(raw: bytes) -> str:
    return hashlib.sha256(raw).hexdigest()


def sha256_text(text: str) -> str:
    return sha256_bytes(text.encode("utf-8"))


def ranges_of(hint: str) -> list[tuple[int, int]]:
    cleaned = re.sub(r"\([^)]*\)", " ", hint or "")
    out: list[tuple[int, int]] = []
    for m in RANGE_RE.finditer(cleaned):
        a = int(m.group(1))
        b = int(m.group(2)) if m.group(2) else a
        if b < a:
            a, b = b, a
        # guard against stray numbers (e.g. "ADR-071" leftovers)
        if 0 < a < 5000 and 0 < b < 5000:
            out.append((a, b))
    return out


def join_window(lines: list[str], a: int, b: int) -> str:
    """Join a line window, removing PDF end-of-line hyphenation."""
    a = max(1, a)
    b = min(len(lines), b)
    out = ""
    for line in lines[a - 1 : b]:
        s = line.rstrip()
        if not s:
            continue
        if s.endswith("-"):
            out += s[:-1]
        else:
            out += s + " "
    return " ".join(out.split())


def window_sentences(lines: list[str], a: int, b: int) -> list[tuple[int, str]]:
    """Sentences of one hinted window (lines are joined first: PDF line breaks
    are not sentence boundaries)."""
    text = join_window(lines, a, b)
    out: list[tuple[int, str]] = []
    for part in SENT_SPLIT.split(text):
        part = part.strip(" -")
        if len(part) >= 8:
            out.append((max(1, a), part))
    return out


# Manual overrides where the automatic best-overlap sentence picked an adjacent
# paragraph instead of the concept statement (reviewed by the orchestrator).
ANCHOR_OVERRIDES: dict[str, str] = {
    "S0-10": "Коэффициент мощности электродвигателя cos φ1 = P1/(√3 U1 I1). "
    "Коэффициент полезного действия (КПД) электродвигателя η = P2/P1.",
    "S0-19": "В качестве нагрузки на валу испытуемого электродвигателя в УРМ используется "
    "электромагнитный тормоз (ЭМТ), подключенный через выключатель S2 к источнику питания "
    "постоянного тока 110 В. Тормозной момент ЭМТ можно регулировать и устанавливать при изменении "
    "тока в его обмотке возбуждения ОВЭТ с помощью регулировочного реостата RВ. Измерение "
    "вращающего момента М двигателя производится в УИМ с помощью тензорезистора RТР.",
    "S1-18": "В хлоропластах имеются свои ДНК, РНК, рибосомы (с седиментацией типа 70 S), идёт "
    "синтез белка (хотя он и контролируется из ядра). Всё это позволило считать их потомками "
    "свободных цианобактерий, вошедших в состав эукариотической клетки в процессе симбиогенеза.",
    "S2-01": "Постоянный линейный резистор сопротивлением RЛЭ = 470 Ом, используемый в качестве "
    "линейного сопротивления при исследовании работы приемников электрической энергии. Блок "
    "ламповых реостатов (нелинейные сопротивления RНЭ – лампы накаливания). Лампа накаливания – "
    "нелинейный элемент, однако при расчетах ее считают линейной.",
    "S2-05": "Величина активного сопротивления цепи R вычисляется через общую потребляемую "
    "активную мощность Р и ток последовательной цепи I: R = P/I². Величины емкостного "
    "сопротивления ХС и полного сопротивления Z подсчитываются по формулам: XC = UC/I, "
    "Z = U/I = √(R² + (XL−XC)²).",
    "S2-08": "Для этого опыта вычислить добротность QД последовательного колебательного контура "
    "и определить соотношение между напряжениями ULрез/U и UСрез/U.",
    "S2-09": "Дайте определение трехфазной системы синусоидального тока. Поясните преимущества "
    "трехфазной системы синусоидального тока по сравнению с однофазной.",
    "S2-10": "Начертите схему соединения обмоток генератора и фаз электроприемников звездой. "
    "Какие формулы и на основании какого закона можно получить для линейных и фазных напряжений? "
    "Отношение UЛ/UФ определяется для первых трех опытов.",
    "S2-11": "Какое назначение имеет нейтральный провод? К чему может привести отключение и "
    "включение нейтрального провода с нейтральной точкой при симметричной и несимметричной "
    "нагрузке фаз.",
    "S2-12": "Объясните устройство и принцип действия однофазного трансформатора. Почему "
    "трансформатор не может работать в цепи постоянного тока?",
}



def overlap(a: set[str], b: set[str]) -> float:
    if not a or not b:
        return 0.0
    return len(a & b) / len(a)


def build_fixture(scenario: str) -> dict:
    cfg = MATERIALS[scenario]
    material_path = ROOT / cfg["path"]
    raw = material_path.read_bytes()
    text = raw.decode("utf-8")
    lines = text.splitlines()
    gold_raw = (GOLD / f"{scenario}.json").read_bytes()
    gold = json.loads(gold_raw.decode("utf-8"))
    offset = cfg["line_offset"]
    plan = {
        "version": 1,
        "plan_id": f"gold-plan-a6-v2-{scenario}",
        "scenario": scenario,
        "title": gold.get("title", ""),
        "built_at": date.today().isoformat(),
        "built_from": "source_document_only",
        "method": (
            "Для каждого замороженного gold-концепта выбраны дословные предложения документа "
            "из окон source_hint по максимуму лексического пересечения с формулировкой концепта; "
            "карточки, CoverageState и модель не использовались."
        ),
        "material": {
            "path": cfg["path"],
            "source_path": cfg.get("source_path", cfg["path"]),
            "sha256": sha256_bytes(raw),
            "bytes": len(raw),
            "chars": len(text),
            "lines": len(lines),
            "scope": cfg["scope"],
        },
        "gold_concepts": {
            "path": f"orchestration/orch3/quality/gold_concepts/{scenario}.json",
            "sha256": sha256_bytes(gold_raw),
            "count": len(gold["concepts"]),
        },
        "concepts": [],
    }
    for concept in gold["concepts"]:
        hint = concept.get("source_hint", "")
        rs = ranges_of(hint)
        windows: list[tuple[int, int]] = []
        for a, b in rs:
            a_f = max(1, a - offset)
            b_f = max(1, b - offset)
            windows.append((a_f, b_f))
        concept_terms = set(normalize_terms(concept.get("concept", "")))
        picked: list[tuple[int, str]] = []
        seen: set[str] = set()
        for a, b in windows:
            scored: list[tuple[float, int, str]] = []
            for idx, sent in window_sentences(lines, a, b):
                scored.append((overlap(concept_terms, set(normalize_terms(sent))), idx, sent))
            scored.sort(key=lambda t: (-t[0], t[1]))
            if not scored:
                continue
            score, idx, sent = scored[0]
            if score < 0.08:
                # no sentence clearly about the concept: keep the whole window
                a_cl = max(1, a)
                b_cl = min(len(lines), b)
                sent = join_window(lines, a_cl, b_cl)[:600]
                idx = a_cl - 1
                score = 0.08
            clean = sent.strip(" -")
            if clean and clean not in seen:
                seen.add(clean)
                picked.append((idx, clean))
        if not picked:
            # fallback: keep the first window text (verbatim, truncated)
            a, b = windows[0] if windows else (1, 1)
            fallback = join_window(lines, a, b)[:400]
            picked = [(a - 1, fallback)]
        quote = " ".join(sent for _, sent in picked)[:900]
        override = ANCHOR_OVERRIDES.get(concept["id"])
        if override:
            quote = override
        plan["concepts"].append(
            {
                "id": concept["id"],
                "concept": concept["concept"],
                "criteria": concept["criteria"],
                "source_hint": hint,
                "source_lines_original": [x for r in rs for x in r],
                "source_lines_material": [idx + 1 for idx, _ in picked],
                "anchor_quote": quote,
                "anchor_terms": normalize_terms(quote),
                "anchor_terms_count": len(normalize_terms(quote)),
            }
        )
    # freeze sha256 of the canonical json (without the sha field)
    canonical = json.dumps(plan, ensure_ascii=False, sort_keys=True)
    plan["sha256"] = sha256_text(canonical)
    return plan


def main() -> int:
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = {}
    for scenario in MATERIALS:
        plan = build_fixture(scenario)
        dest = OUT / f"{scenario}.json"
        dest.write_text(json.dumps(plan, ensure_ascii=False, indent=1), encoding="utf-8")
        manifest[scenario] = {
            "path": str(dest.relative_to(ROOT)).replace("\\", "/"),
            "sha256": plan["sha256"],
            "concepts": len(plan["concepts"]),
            "material_sha256": plan["material"]["sha256"],
        }
        print(f"{scenario}: {len(plan['concepts'])} concepts -> {dest.name} sha={plan['sha256'][:16]}…")
    (OUT / "MANIFEST.json").write_text(
        json.dumps({"version": 1, "plans": manifest}, ensure_ascii=False, indent=1),
        encoding="utf-8",
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
