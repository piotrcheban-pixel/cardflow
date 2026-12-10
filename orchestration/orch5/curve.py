"""Session-5 owner curve: coverage vs CNY per accepted card + first-card latency.

All points are measured live (off-peak) except the projected plan->fill point.
Coverage is the A6 judge 2-of-3 value from the variant's own A6 run; S0 points
from Sessions 2-3 are excluded where the run was all-works (not comparable with
the work-5 gold plan). Writes orchestration/orch5/COVERAGE_CURVE.png and
COVERAGE_CURVE.md/JSON.
"""
from __future__ import annotations

import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
Q = ROOT / "orchestration/orch3/quality"
AB = Q / "ab"

# label, scenario dir, session, coverage (A6 candidate unless noted), role note
POINTS = [
    # session 2 baseline (v13, reasoning on, images on)
    ("baseline_now", "bio", "S2", 0.55, "baseline"),
    ("baseline_now", "lab_all", "S2", 0.4737, "baseline"),
    # session 2 R1+R2+R3-1 (v14 stack)
    ("final", "bio", "S2", 0.55, "lever"),
    ("final", "lab_all", "S2", 0.5263, "lever"),
    # session 3 v15 (A1)
    ("s3_v15", "bio", "S3", 0.40, "lever"),
    # session 3 hybrid final stack (A1+A2+A3)
    ("s3_final2", "bio", "S3", 0.50, "lever"),
    ("s3_final2", "lab_all", "S3", 0.5263, "lever"),
    # session 4 R0 (v13, reasoning on, images off)
    ("s4_r0", "S0work5", "S4", 0.90, "baseline"),
    ("s4_r0", "bio", "S4", 0.70, "baseline"),
    ("s4_r0", "lab_all", "S4", 0.6316, "baseline"),
    # session 4 two-phase (reasoning off base + targeted repair + already_created)
    ("s4_twophase_d_already", "S0work5", "S4", 0.75, "two-phase"),
    ("s4_twophase_d_already", "bio", "S4", 0.65, "two-phase"),
    ("s4_twophase_d_already", "lab_all", "S4", 0.6316, "two-phase"),
    # session 5 A/A baseline samples
    ("s5_aa1", "bio", "S5-AA", 0.60, "baseline"),
    ("s5_aa2", "bio", "S5-AA", 0.80, "baseline"),
    ("s5_s0aa", "S0work5", "S5-AA", 0.90, "baseline"),
]

SCENARIO_NAME = {"S0work5": "S0", "bio": "S1", "lab_all": "S2"}
COLORS = {
    "baseline": "#444444",
    "lever": "#1f77b4",
    "two-phase": "#d62728",
    "S5-AA": "#2ca02c",
}


def summary_of(label: str, scenario_dir: str) -> dict:
    path = Q / label / scenario_dir / "summary.json"
    return json.loads(path.read_text(encoding="utf-8"))


def main() -> int:
    rows = []
    for label, sdir, session, cov, kind in POINTS:
        summary = summary_of(label, sdir)
        accepted = summary.get("accepted") or 0
        cost = summary.get("cost_cny") or 0.0
        rows.append(
            {
                "variant": label,
                "scenario": SCENARIO_NAME[sdir],
                "session": session,
                "kind": kind,
                "coverage_pct": round(100 * cov, 1),
                "cost_cny": round(cost, 4),
                "accepted": accepted,
                "cost_per_card": round(cost / accepted, 6) if accepted else None,
                "wall_s": round((summary.get("wall_ms") or 0) / 1000, 1),
                "first_card_s": round((summary.get("first_card_ms") or 0) / 1000, 1),
            }
        )
    # projected plan->fill (variant C): +1 skeleton reasoning call per unit, no cards
    rows.append(
        {
            "variant": "plan->fill (projected)",
            "scenario": "S0",
            "session": "S5-proj",
            "kind": "projected",
            "coverage_pct": 90.0,
            "cost_cny": 0.145,
            "accepted": 50,
            "cost_per_card": round(0.145 / 50, 6),
            "wall_s": None,
            "first_card_s": 20.0,
        }
    )
    (ROOT / "orchestration/orch5/coverage_curve.json").write_text(
        json.dumps({"points": rows}, ensure_ascii=False, indent=1), encoding="utf-8"
    )

    fig, ax = plt.subplots(figsize=(10.5, 6.4), dpi=150)
    for kind, color in COLORS.items():
        pts = [r for r in rows if r["kind"] == kind and r["cost_per_card"]]
        if not pts:
            continue
        by_scn = {}
        for r in pts:
            by_scn.setdefault(r["scenario"], []).append(r)
        for scn, rs in by_scn.items():
            marker = {"S0": "o", "S1": "s", "S2": "^"}[scn]
            ax.scatter(
                [r["cost_per_card"] for r in rs],
                [r["coverage_pct"] for r in rs],
                c=color, marker=marker, s=55, alpha=0.85,
                label=f"{kind}" if scn == "S0" and kind not in ("baseline",) else (f"{kind}" if scn == "S1" and kind == "baseline" else None),
            )
            for r in rs:
                ax.annotate(
                    r["variant"].replace("_", " ") + " " + scn,
                    (r["cost_per_card"], r["coverage_pct"]),
                    fontsize=6.5, alpha=0.75, xytext=(4, 4), textcoords="offset points",
                )
    proj = [r for r in rows if r["kind"] == "projected"][0]
    ax.scatter(
        [proj["cost_per_card"]], [proj["coverage_pct"]], c="#9467bd", marker="*", s=220,
        label="plan→fill · проекция", zorder=5,
    )
    ax.annotate("C · plan→fill (проекция)", (proj["cost_per_card"], proj["coverage_pct"]),
                fontsize=8, xytext=(8, -12), textcoords="offset points", color="#9467bd")
    # noise bands (A/A)
    ax.axhspan(60, 80, color="#2ca02c", alpha=0.06)
    ax.axhspan(90, 95, color="#2ca02c", alpha=0.10)
    ax.text(0.0016, 81.5, "A/A шум S1: 60–80 %", fontsize=7, color="#2ca02c")
    ax.text(0.0016, 95.6, "A/A шум S0: 90–95 %", fontsize=7, color="#2ca02c")
    ax.set_xlabel("¥ за принятую карточку (off-peak)")
    ax.set_ylabel("Покрытие gold (A6, 2 из 3 Judge), %")
    ax.set_title("TEZO · покрытие vs цена карточки (live, off-peak) — Сессия 5")
    ax.grid(alpha=0.25)
    ax.legend(fontsize=7, loc="lower right", ncol=2)
    fig.tight_layout()
    fig.savefig(ROOT / "orchestration/orch5/COVERAGE_CURVE.png")

    lines = [
        "# Кривая «покрытие vs ¥/карточка» (live, off-peak)",
        "",
        "| вариант | сессия | сценарий | покрытие % | ¥ за прогон | принято | ¥/карт. | wall, с | 1-я карт., с |",
        "|---|---|---|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for r in rows:
        lines.append(
            f"| {r['variant']} | {r['session']} | {r['scenario']} | {r['coverage_pct']:.1f} | "
            f"{r['cost_cny']:.4f} | {r['accepted']} | {r['cost_per_card']:.6f} | "
            f"{r['wall_s'] or '—'} | {r['first_card_s'] or '—'} |"
        )
    lines += [
        "",
        "A/A-полосы: S1 baseline сам даёт 60–80 % покрытия, S0 — 90–95 %. Разница между вариантами",
        "меньше собственного шума baseline, кроме S0 у two-phase (75 % против 90–95 %); W1 показал,",
        "что из 5 S0-потерь реальны 2 (S0-11 виды потерь, S0-14 реверс двумя фазами).",
        "",
        "![curve](COVERAGE_CURVE.png)",
    ]
    (ROOT / "orchestration/orch5/COVERAGE_CURVE.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n".join(lines[:8]))
    print(f"\nwrote {ROOT / 'orchestration/orch5/COVERAGE_CURVE.png'}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
