# CAPABILITY_S5 — probe (Verifier, offline)

**Дата:** 2026-12-11 07:20 MSK. **Проверял:** оркестратор (роль Verifier), только чтение/проверки, ¥0.

| Возможность | Статус | Доказательство |
|---|---|---|
| `workflow` / `agent()` / JSON-schema | есть | агенты запускаются через workflow-хук с `schema` |
| `parallel` | есть | `parallel([...])` в workflow |
| `DEEPSEEK_API_KEY` | **present в User-окружении**; в process env пуст | `[Environment]::GetEnvironmentVariable(...,'User') -ne $null` → True; значение не печаталось |
| Передача ключа | `orchestration/orch3/tools/run_live.ps1:17` — `$env:DEEPSEEK_API_KEY = GetEnvironmentVariable('User')` | ключ попадает только дочернему процессу |
| Live-стенд P-пути | **есть** | `test/live/generation_bench_live_test.dart` (28.8 КБ), env: `TEZO_BENCH_LABEL/SCENARIOS/N/IMAGES/WISHES/PATCH`, `TEZO_BENCH_TWO_PHASE`, `TEZO_BENCH_TWO_PHASE_TARGETS` (`:378-379`) |
| Offline-стенд | есть | `tool/orch3/cost_bench/{bench,pricing,scenario,scripted_transport}.dart` |
| `quality/baseline_now_s4/` | **отсутствует** | есть `quality/s4_r0/` (label `s4_r0`) — это и есть baseline_s4 |
| `quality/gold_plan/` | есть, S0–S2 + MANIFEST | `orch5/build_gold_plan.py`, sha256 |
| `quality/ab/` (A6-паки/судьи) | есть | `orch4/a6_judge.py`, `orch5/{aa_judge,pair_judge,judge_matrix}.py` |
| `live_cost.jsonl` | есть, 1278 строк, ¥6.4508 генерации | сумма `cost_cny` |
| Judge-расход | ¥0.6593 (ORCH4) + ¥0.5377 (ORCH5) = ¥1.1970 | `orch4/live_cost_judges.json`, ORCH5 §D-034 |
| Накоплено / остаток до ¥11 | **¥7.6478 / ¥3.3522** | `s5-baseline.json` |
| Команды | `fvm flutter analyze --no-pub`, `fvm flutter test --no-pub`, `fvm dart format`, `fvm flutter gen-l10n` | AGENTS.md, логи прошлых сессий |

**Расхождения, зафиксированные как факт (истина — артефакт):**
1. `quality/baseline_now_s4/` в брифе S5 отсутствует → baseline_s4 = `quality/s4_r0/` (`s4_r0`).
2. `tool/orch3/scenarios/` отсутствует → eval-сценарии S0–S5 живут в `test/live/live_scenarios.dart` и
   `orchestration/orch3/quality/**`; P4 будет расширять существующий механизм, а не новый каталог.
3. `tools/run_live.ps1` (корень) отсутствует; актуальный — `orchestration/orch3/tools/run_live.ps1`.
4. `targetedCoverageRepair.enabled = false` по умолчанию — проверено чтением
   `lib/domain/generation/acceptance/targeted_coverage_repair.dart:36`.
5. `kPairingConfidenceThreshold = 0.75` — проверено `lib/core/document/pairing_pipeline.dart:21`.
