# ORCH4_STATE — активное состояние (Сессия 4)

**Обновлено:** 2026-12-11 00:45 Europe/Moscow.
**Проект:** TEZO, `main`; коммиты Сессии 4: `e085affe` → `6ffaa099` → `dfcc8582` → `9f55af80` → `05477065`.
**Live-расход сессии 4:** ≈ ¥2.55 (генерация 1.88 + Judge 0.66 + UICE-смоуки ≈0.01), всего за день ≈ ¥6.9 из ¥13; off-peak.

## 1. Итог

| Направление | Статус |
|---|---|
| UICE core (`lib/core/intent`, `document`, `generation`, 13 файлов) | **готово**, 94 новых теста |
| UICE prod preflight (`lib/api/generation/uice_preflight.dart`) | **включено по умолчанию** |
| Direct extraction без LLM (Q/A, таблица, код) | **включено**, live 1:1 подтверждено |
| Two-phase Targeted Coverage-Repair | **реализовано, live −57…−63 %, но A6 FAIL → не включено** (`targetedCoverageRepair = null`) |
| A6 | S0 fail (G1×5, G3), S1 fail (G1×3), S2 fail (G1×2) |
| analyze | 0 issues |
| Полный тест-набор | **5416 passed, 19 skipped, 0 failed** (`.dsh-orch4-s4-P6-green.log`) |

## 2. Прод-дефолт

| Что | Значение |
|---|---|
| промпт | `gen-ru-v13` |
| reasoning | `providerDefault` (включён) |
| two-phase | **выключен** (`targetedCoverageRepair: null`) |
| `<already_created>` | выключен в базе |
| UICE preflight | **включён**; без явных маркеров — bypass |
| direct extraction | **включён** (0 LLM) |
| critic-v3 / R3-2 / DoD-4 / R8 | без изменений |

## 3. Live-метрики (off-peak)

| Сценарий | R0 ¥ | two-phase final ¥ | Δ vs baseline S2 | accepted | calls | wall | 1-я карт. | hit % |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| S0 (work5 fragment) | 0.2296 | **0.1163** | **−57.3 %** | 52/50 | 38 | 62.1 | 15.3 | 86.7 |
| S1 (photosynthesis) | 0.1639 | **0.0723** | **−58.8 %** | 33/30 | 12 | 50.7 | 21.9 | 88.3 |
| S2 (lab journal) | 0.2427 | **0.0932** | **−63.2 %** | 30/30 | 47 | 51.3 | 22.4 | 97.3 |

## 4. A6 (3 Judge × 3)

| Сценарий | Coverage B→C | G1 | Прочее | Вердикт |
|---|---|---|---|---|
| S0 | 90→75 % | S0-01,02,11,12,14 | G3 atomicity −0.37 | fail_regression |
| S1 | 70→65 % | S1-01,02,13 | — | fail_regression |
| S2 | 63.16→63.16 % | S2-06,19 | — | fail_regression |

Причина: repair-цели выбирались по `CoverageState` (60 % якорных термов), а Judge теряет смысловое покрытие; потерянные концепты не попадали в дефицит. Следующий шаг — strict semantic coverage (≥0.9 / verifier), а не эвристика.

## 5. Ключевые файлы

* `orchestration/orch4/SESSION4_FINAL_REPORT.md` — полный отчёт.
* `orchestration/orch4/a6_judge.py` — 3×3 слепой Judge-раннер.
* `orchestration/orch4/live_cost_judges.json` — usage/оценка цены Judge.
* `orchestration/orch3/quality/ab/s4_twophase_d_already/` — packs/out/mapping/ledger.
* `orchestration/orch3/quality/{s4_r0,s4_twophase_d_already}/` — карточки/сводки.
* Тесты: `test/intent`, `test/document`, `test/generation`, `test/integration/uice_*`, `test/live/uice_live_smoke_test.dart`.
