"""W1.3: re-arbitration of the 10 G1-lost concepts (session 4 two-phase stack).

For each concept the audit answers three questions with evidence:
  1. metric: does the anchor-lexical metric (gold plan, 0.6) mark it covered?
  2. judge: what did the 3 blind judges vote for baseline / candidate?
  3. content: does the baseline card that the judges credited *fully* meet the
     concept criteria, and does the candidate deck still contain the concept?
Verdict:
  real_loss      — baseline credit was full AND candidate lost the concept;
  ruler_artifact — baseline credit was partial (G1 premise invalid) OR the
                   candidate still covers the concept.
Writes W1-REARBITRATION.md/.json. No network, no tokens.
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ORCH5 = ROOT / "orchestration/orch5"
QUALITY = ROOT / "orchestration/orch3/quality"

# Manual audit. `baseline_credit` / `candidate_content`: full|partial|absent.
AUDIT = {
    "S0-01": {
        "baseline_credit": "partial",
        "candidate_content": "partial",
        "baseline_evidence": (
            "Все 3 Judge сослались на карточку «За счёт чего в короткозамкнутой обмотке ротора "
            "возникает ток?»: поле статора + наведённая ЭДС/ток, но без вращающего момента "
            "(note J3: «верно, но без момента»). Критерий требует все 3 элемента."
        ),
        "candidate_evidence": (
            "Карточки 12 (три обмотки + сдвиг 120°) и 45 («при отставании ротора от поля в его "
            "обмотке наводится ЭДС и возникает вращающий момент») покрывают те же 2 из 3 элементов, "
            "что и baseline-карточка; карточка 45 даже ближе к критерию (есть момент)."
        ),
        "verdict": "ruler_artifact",
    },
    "S0-02": {
        "baseline_credit": "partial",
        "candidate_content": "partial",
        "baseline_evidence": (
            "Judge сослались только на карточку «Ротор какого типа… — короткозамкнутый»; статора, "
            "трёхфазной обмотки и воздушного зазора в ней нет. Критерий требует статор + ротор."
        ),
        "candidate_evidence": (
            "Карточка 06 («Какой тип ротора… — короткозамкнутый») — тот же факт; J1 её засчитал, "
            "J2/J3 нет. Разное отношение к одной и той же карточке = артефакт судейства."
        ),
        "verdict": "ruler_artifact",
    },
    "S0-11": {
        "baseline_credit": "full",
        "candidate_content": "absent",
        "baseline_evidence": (
            "Карточка «Какие виды потерь мощности выделяют…»: потери в меди статора и ротора, в стали, "
            "механические и добавочные — полностью закрывает критерий (≥3 видов, электрические и магнитные)."
        ),
        "candidate_evidence": (
            "В candidate только КПД-карточки 37 (0,7 о.е.) и 38 (η=P2/P1); карточки о видах потерь нет. "
            "Метрика union 0,67 — ложное «покрытие» за счёт общих терминов «потер/КПД», размазанных по колоде."
        ),
        "verdict": "real_loss",
    },
    "S0-12": {
        "baseline_credit": "partial",
        "candidate_content": "absent",
        "baseline_evidence": (
            "Карточка-клоуз «при пусковом режиме ротор заторможен, поэтому скольжение S равно 1» — "
            "только S=1; пускового момента, пускового тока и кратности Mп/Mн в ней нет, критерий требует S=1 + Mп."
        ),
        "candidate_evidence": (
            "В candidate нет карточки ни про S=1 при пуске, ни про пусковой ток/кратность (29 — лишь «как повысить "
            "пусковой момент»). Контент потерян, но G1-посылка «baseline покрыл» держится на частичной карточке."
        ),
        "verdict": "ruler_artifact",
    },
    "S0-14": {
        "baseline_credit": "full",
        "candidate_content": "absent",
        "baseline_evidence": (
            "Карточка «Как изменить направление вращения… — поменять местами две любые фазы» точно "
            "закрывает критерий."
        ),
        "candidate_evidence": (
            "В candidate нет ни одной карточки о реверсе (0 совпадений по «две фазы / поменять местами / реверс»)."
        ),
        "verdict": "real_loss",
    },
    "S1-01": {
        "baseline_credit": "full",
        "candidate_content": "partial",
        "baseline_evidence": (
            "Карточка «Что называют фотосинтезом?» — энергия света → энергия химических связей органики "
            "при участии пигментов: полное определение."
        ),
        "candidate_evidence": (
            "В candidate есть только исторический постулат Майера (карточка 10): «растения преобразуют энергию "
            "солнечного света в энергию химических связей» — без пигментов и без кислорода; определения "
            "фотосинтеза в колоде нет."
        ),
        "verdict": "real_loss",
    },
    "S1-02": {
        "baseline_credit": "partial",
        "candidate_content": "partial",
        "baseline_evidence": (
            "Judge сослались на карточку «Какой фотосинтез называют бесхлорофильным? — антенной служит "
            "ретиналь, а не хлорофилл»: один пигмент. Критерий требует ≥3 пигментов/групп с привязкой к организмам."
        ),
        "candidate_evidence": (
            "В candidate: бактериородопсин (32), хлорофилл+каротиноиды (20), ретиналь (23) — не меньше, "
            "чем в baseline-карточке; J1 засчитал карточку 20, J2/J3 нет."
        ),
        "verdict": "ruler_artifact",
    },
    "S1-13": {
        "baseline_credit": "full",
        "candidate_content": "absent",
        "baseline_evidence": (
            "Карточка «Сколько АТФ и НАДФН требуется…»: 18 АТФ и 12 НАДФН, 6 оборотов, 6 CO2 — все 4 числа."
        ),
        "candidate_evidence": (
            "В candidate единственное упоминание — карточка 07 (C4: 30 АТФ вместо 18); 12 НАДФН, 6 оборотов "
            "и 6 CO2 отсутствуют. Метрика union 0,82 — ложное покрытие."
        ),
        "verdict": "real_loss",
    },
    "S2-06": {
        "baseline_credit": "partial",
        "candidate_content": "partial",
        "baseline_evidence": (
            "Карточка «При каком условии… наступает резонанс напряжений? — X_L = X_C»: только условие, "
            "без ≥2 следствий (Z min, I max, cosφ=1, U_L=U_C), которых требует критерий."
        ),
        "candidate_evidence": (
            "В candidate есть карточка 22 о шунтировании R и добротности, но нет ни условия X_L=X_C, "
            "ни следствий резонанса — контент потерян, однако G1-посылка частична."
        ),
        "verdict": "ruler_artifact",
    },
    "S2-19": {
        "baseline_credit": "partial",
        "candidate_content": "full",
        "baseline_evidence": (
            "Judge сослались на карточку о токе уставки тепловых реле — одна функция + реле; критерий требует "
            "≥2 функций (пуск/стоп, тепловая защита, защита от самозапуска)."
        ),
        "candidate_evidence": (
            "В candidate: 21 (пуск/стоп + защита от перегрузки и КЗ + защита от самозапуска), 51 (блок-контакт К), "
            "48 (тепловые реле F1/F2), 19 (линейный контактор). Контент есть, судьи его не собрали."
        ),
        "verdict": "ruler_artifact",
    },
}
LOST_ORDER = ["S0-01", "S0-02", "S0-11", "S0-12", "S0-14", "S1-01", "S1-02", "S1-13", "S2-06", "S2-19"]


def load(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> int:
    metric = load(ORCH5 / "w1_plan_metric.json")
    index = {}
    for scenario, sdata in metric["scenarios"].items():
        for row in sdata["concepts"]:
            index[row["id"]] = {"scenario": scenario, **row}
    rows = []
    for gid in LOST_ORDER:
        m = index[gid]
        a = AUDIT[gid]
        b, c = m["decks"]["baseline"], m["decks"]["candidate"]
        rows.append(
            {
                "id": gid,
                "scenario": m["scenario"],
                "metric_union_b": b["union_ratio"],
                "metric_union_c": c["union_ratio"],
                "metric_max_b": b["max_card_ratio"],
                "metric_max_c": c["max_card_ratio"],
                "metric_06_b": int(b["union_ratio"] >= 0.6),
                "metric_06_c": int(c["union_ratio"] >= 0.6),
                "judge_votes_b": m["judge"]["votes_b"],
                "judge_votes_c": m["judge"]["votes_c"],
                **a,
            }
        )
    real = [r for r in rows if r["verdict"] == "real_loss"]
    artifacts = [r for r in rows if r["verdict"] == "ruler_artifact"]
    metric_fp = [r["id"] for r in rows if r["metric_06_c"] == 1]
    result = {
        "version": 1,
        "session": 5,
        "stage": "W1.3",
        "gold_plan": {
            s: {
                "sha256": metric["scenarios"][s]["plan_sha256"],
                "concepts": len(metric["scenarios"][s]["concepts"]),
            }
            for s in ("S0", "S1", "S2")
        },
        "lost_total": len(rows),
        "real_losses": [r["id"] for r in real],
        "real_losses_count": len(real),
        "ruler_artifacts": [r["id"] for r in artifacts],
        "ruler_artifacts_count": len(artifacts),
        "metric_covered_but_judge_lost": metric_fp,
        "metric_covered_but_judge_lost_count": len(metric_fp),
        "real_losses_by_scenario": {
            s: [r["id"] for r in real if r["scenario"] == s] for s in ("S0", "S1", "S2")
        },
        "rows": rows,
    }
    (ORCH5 / "w1_arbitration.json").write_text(
        json.dumps(result, ensure_ascii=False, indent=1), encoding="utf-8"
    )
    lines = [
        "# W1 · РЕ-АРБИТРАЖ 10 «ПОТЕРЯННЫХ» КОНЦЕПТОВ",
        "",
        "Источник: gold-план `orchestration/orch3/quality/gold_plan/*.json` (sha256 в MANIFEST), "
        "9 слепых Judge Сессии 4 (`quality/ab/s4_twophase_d_already`), карточки `s4_r0` и "
        "`s4_twophase_d_already`.",
        "",
        "Правило вердикта: `real_loss` = baseline-карточка полностью закрывает критерий И в candidate "
        "концепт отсутствует/ослаблен; `ruler_artifact` = baseline-зачёт частичный (посылка G1 неверна) "
        "ИЛИ концепт в candidate присутствует.",
        "",
        "| id | metric union B/C | metric max B/C | metric@0.6 C | judge B | judge C | baseline credit | candidate content | вердикт |",
        "|---|---|---|---|---|---|---|---|---|",
    ]
    for r in rows:
        lines.append(
            f"| {r['id']} | {r['metric_union_b']:.2f}/{r['metric_union_c']:.2f} | "
            f"{r['metric_max_b']:.2f}/{r['metric_max_c']:.2f} | {r['metric_06_c']} | "
            f"{''.join(map(str, r['judge_votes_b']))} | {''.join(map(str, r['judge_votes_c']))} | "
            f"{r['baseline_credit']} | {r['candidate_content']} | **{r['verdict']}** |"
        )
    lines += [
        "",
        "## Числа",
        "",
        f"- реальных потерь: **{len(real)}/10** — {', '.join(r['id'] for r in real)};",
        f"- артефактов линейки: **{len(artifacts)}/10** — {', '.join(r['id'] for r in artifacts)};",
        "  из них у S0-12 и S2-06 контент в candidate тоже ослаблен, но G1-посылка «baseline покрыл» "
        "не выполнена (карточка закрывает лишь часть критерия); у S0-01, S0-02, S1-02, S2-19 "
        "candidate не хуже baseline по фактическому контенту;",
        f"- при этом CoverageState-прокси на пороге 0,6 считает покрытыми в candidate: "
        f"**{len(metric_fp)}/10** — {', '.join(metric_fp)} (D-024: ложные «покрытия» метрики);",
        "",
        "## Доказательства",
        "",
    ]
    for r in rows:
        lines.append(f"### {r['id']} — {r['verdict']}")
        lines.append("")
        lines.append(f"- baseline: {r['baseline_evidence']}")
        lines.append(f"- candidate: {r['candidate_evidence']}")
        lines.append("")
    (ORCH5 / "W1-REARBITRATION.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(json.dumps({k: result[k] for k in (
        "real_losses_count", "ruler_artifacts_count",
        "metric_covered_but_judge_lost_count", "real_losses_by_scenario")}, ensure_ascii=False, indent=1))
    return 0


if __name__ == "__main__":
    sys.exit(main())
