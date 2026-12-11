# ORCH3 · СЕССИЯ 6 — ОТЧЁТ (P5.1–P5.4)

**Дата:** 2026-12-11 15:44–16:35 MSK. **HEAD** `3b2c219d`. **Коммитов пока нет** (по плану — в конце,
после финального QA; см. §7). Все live — `off_peak`, `tariff` в каждой строке.

---

## 0. Вердикт

| Гейт | Статус | Факт |
|---|---|---|
| P5.1 ContentTypeGate (механизм) | **PASS** | 9 детекторов, 97 unit-тестов, интеграция до критика, аудит; S0–S2 регресс: 0 rejected |
| P5.1 критерий S6 «≥90 %» | **FAIL** | deterministic 20/20 formula-like, но content-Judge **4/20 = 20 %**: формулы смешаны с числами |
| P5.2 ELI5-рубрика | **PASS (инструмент)** | rubric + scorer (15 тестов) + пере-счёт; S11 `passed_partial=false` (no_jargon 3.07) |
| P5.3 ledger + runId | **PASS** | 24 судейские строки, `call_type=judge`, tariff; `runId≠adhoc`; итог **¥8.4987** до P5.4 |
| P5.4 live S6/S11 | **FAIL по обоим** | S6: 20 % judge-compliant; S11: ELI5-v2 3.47/3.62/3.15/3.47 → fail |
| Коммиты / финальный QA | **не выполнены** | следующий раунд |

---

## 1. Табло

| Сценарий | S5 (live) | S6 (live 16:20, off_peak) | Комментарий |
|---|---|---|---|
| S0–S2 | pass/эталон | не пере-замерялись | gate offline-регресс: 0 rejected |
| S6 формулы/определения | 25 % compliant | **20 %** (4/20), gate отбросил 11 | ¥0.1658, wall 741 с (аномалия) |
| S7 cloze | 100 % | — | не пере-замерялся |
| S11 ELI5 | descriptive 3.9/3.07 | **fail**: 5.0 / 3.47 / 3.62 / 3.15 / 3.47 | ¥0.1325, wall 116.6 с |

## 2. ContentTypeGate

`lib/core/intent/content_type_gate.dart` — 9 детекторов (numbers с исключениями, dates, formulas,
codeSnippets, names+стоп-лист, definitionsOnly, metaQuestions, trivia, examples), семантика
allowed/forbidden/definitionsOnly, `FilterResult.rejected` с `violated`+evidence. Интеграция:
`ContentTypeGateStage` → `CardReasonCode.contentTypeForbidden` (+ARB), включается в `extraStages`
(`generation_p_path.dart:667`) только при непустых content-types `priorParsedIntent.constraints`;
аудит — `content_type_gate_audit.jsonl` (11 отказов в S6-прогоне). S0–S2 реплей: `regression_ok=true`.
**Причина fail S6:** критерий требует ≥90 % чистых формул/определений в выдаче; гейт только
отбрасывает, а модель смешивает формулу с числами (детектор видит формулу, Judge — «не только формулы»).

## 3. ELI5-рубрика (P5.2)

`tool/orch3/eval/eli5_rubric.md` (дословная инструкция, blacklist, порог: mean ≥3.8, correctness ≥4.0,
no_jargon ≥4.0), `eli5_scorer.dart` (15 тестов), `eli5_recompute.dart` → `quality/s5_p4_s11_rubric.json`.
Пере-счёт S11 (S5): mean 3.908, correctness 4.783, **no_jargon 3.067**, completeness отсутствует →
`passed_partial=false`. S6-прогон S11 (live, 3 Judge, новая рубрика): simplicity 5.0, no_jargon 3.467,
correctness 3.617, age 3.15, completeness 3.467 → **fail**.

## 4. Ledger + runId (P5.3)

Единый `live_cost.jsonl`: добавлены `call_type=judge`, `agent_role=Judge`, `tariff`; скрипты
`pair_judge.py`/`s5_p4_content_judge.py` пишут строки; `tool/orch3/backfill_judge_costs.dart` —
24 исторические записи (повтор даёт 0, идемпотентно). **Судейские ¥1.2534; итого ¥8.4987** (генерация
7.2453) — прежняя оценка ¥9.37 была двойным счётом (учтены ORCH4/5 + S5). `runId` прокинут в
`UicePreflight.evaluate` (jobId), `audit_run_id_ok=true`; S11/S6 live-записи уже с jobId.

## 5. Бюджет

| Статья | ¥ |
|---|---|
| Генерация (ledger, off_peak) | 7.5436 (в т.ч. P5.4: 0.1658+0.1325) |
| Судьи (бэкфилл 24 + P5.4 6) | ≈1.33 |
| **Итого** | **≈8.87** |
| Остаток до ¥12.5 / ¥13 | ≈3.63 / ≈4.13 |

## 6. Что не сделано и почему

1. **S6 ≥90 %** — не достижим текущей генерацией: `<rules>` не удерживают «только формулы», а gate
   только фильтрует. Нужно либо ужесточение промпта/квот, либо решение владельца о допустимом недоборе.
2. **S11 ELI5** — не проходит порог по no_jargon/correctness/age; нужна переработка ELI5-правил или
   снижение порога решением владельца (не ослаблял).
3. **Коммиты** — не выполнены: объём 20 M + ~190 untracked требует поимённого `git add` по плану §1;
   следующий раунд. `decks_screen.dart`/`app_tokens.dart`/`targeted_coverage_repair.dart` не в коммит.
4. **Финальный QA** (3×Reviewer + Auditor) — после коммитов/отчёта.
5. **S12, W4** — не трогались (deferred / `conceptSkeleton=null`).

## 8. Поправки после финального QA (16:45–17:00)

**Коммиты сделаны** (path-scoped, без `add .`): `04a2132e feat(uice)`, `f44d9d0a feat(generation)`,
`8cbeb375 fix(bench)`, `c6d8035d docs(orch6)`; HEAD после поправок — см. `git log`. Дерево: 0 modified,
9 чужих untracked; `decks_screen.dart` не в коммите.

**Цена судей была завышена ×2.** `judge_ledger.py`/бэкфилл использовали 0.2/2.0/8.0 вместо прайса
репозитория `deepseek_pricing.dart` (0.02/1.00/4.00 off-peak). Исправлено, пересчитаны все 29 исторических
строк (токены/ts/tariff не тронуты), docstring выровнен, бэкфилл идемпотентен (повтор — 0 строк),
фильтр расширен на `s5_*`/A6 и `s6_s11_eli5`. **Факт: судьи ¥0.9244, генерация ¥7.5436, всего ¥8.468**
(остаток до ¥12.5 — ¥4.03). Ранее указанные ¥8.87/¥1.33 — оценка до исправления прайса.

**S11 — пере-суд после исправления рубрики** (полный материал + excerpt, строгая валидация, 3 вызова,
¥0.0100): simplicity 5.0, **no_jargon 3.983**, correctness 5.0, age 3.183, completeness 3.683,
overall 4.17 → **passed=false** (единственный провал — no_jargon < 4.0). Ранее названные 3.47/3.62 были
артефактом обрезанного материала; корректный вывод тот же — fail, но по одному критерию и с узким зазором.

**Прочие замечания QA (приняты):** gate работает на материальном пути; prompt-only/resume его не
применяют (low, задокументировано); `cardType=='definition'` в проде недостижим (детектор по front-паттернам);
аудит-sink синхронный; `run_id` стенда был константой — исправлен на уникальный (`bench-<scenario>-<label>-<epoch>`);
у 3 старых S11-вызовов usage отсутствует — не выдумывал, отмечено.

**A6-v2 S6/S11 (S5-добор):** S6 losses 5>4 fail; S11 losses 4=N fragile, но G2 correctness −0.42 и G9 → fail.
Итог S6/S11 в прод-дефолт не идут.

`ORCH3_STATE.md` (гейты P5.1–P5.4), `ORCH3_DECISIONS.md` (D-0xx), `s6-baseline.json`,
`results/S6-P5.1-integration-map.md`, `briefs/S6-*`, `quality/s5_p4_s6/gate_replay.json`,
`quality/s5_p4_s11_rubric.json`, `quality/ab/{s5_p4_s6j,s5_p4_s11j,s6_s6,s6_s11_eli5}`,
`content_type_gate_audit.jsonl`, `tool/orch3/eval/*`, логи `.dsh-orch3-s6-*`.
