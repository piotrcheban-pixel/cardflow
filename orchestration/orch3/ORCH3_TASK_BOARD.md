# ORCH3_TASK_BOARD

Статусы: `todo` · `red` · `in_progress` · `review` · `blocked(причина)` · `done`.
Закрытие — только после П6 (allowlist + логи + свой прогон) и `approve` Reviewer.

## A2 — Измерения — **GATE PASS**
| ID | Задача | Роль | Статус | Артефакт |
|---|---|---|---|---|
| PROBE | Возможности DSH | Verifier ×3 | done | `CAPABILITY.md` |
| A2.0 | Аудит швов инъекции/наблюдаемости | Auditor | done | `results/A2.0.md` |
| A2.1 | Стенд cost_bench (срез S1 offline) | Test-author | done | `tool/orch3/cost_bench/**` |
| A2.1r | Ревью стенда | Reviewer | done (request_changes) | `results/A2.1r.md` |
| A2.1-r2 | Исправление замечаний | Implementer | done | `results/A2.1-r2.md` |
| A2.1-r2r | Ревью r2 | Reviewer | **done (approve)** | `results/A2.1-r2r.md` |
| A2.2 | Baseline analyze+тест (сертификация) | Verifier | done (`baseline_clean=false`) | `results/A2.2.md` |
| A2.3 | Eval-набор S0–S5 | Verifier | done | `results/A2.3.md` |
| A2.4 | Offline baseline + `COST_BASELINE.md` | Verifier | **partial** (S3/S4/S0+wishes unsupported) | `COST_BASELINE.md`, `results/A2.4.md` |
| A2.5 | Live baseline | Verifier | blocked(B-1) | — |
| A2.6 | Починить analyze-error (2 test-leftovers) | Implementer | **done** (approve) | `results/A2.6.md`, `A2.6r.md` |
| A2.7 | Упавший `decks_r26_contract_test` на 360×800 | Implementer | **done** (approve) | `results/A2.7.md`, `A2.7r.md` |

## A3 — Криминалистика — **GATE PASS**
| ID | Задача | Роль | Статус |
|---|---|---|---|
| A3.1 | Ablation: 24 прогона | Verifier | **done** → `REGRESSION_FORENSICS.md` |
| A3.2 | Референс c00a46b: что добавило вызовы | Auditor | **done** (100 % разрыва) |
| A3.3 | Кэш/префикс | Auditor | **done** (81,8–86,2 % входа) |
| A3.4 | C1 карта вызовов | Auditor | done |
| C2 | Петля отказов | Auditor | done |
| C3 | Промт и кэш | Auditor | null ×2 → **C3b done** (−40 % план) |
| C4 | Выход/схема | Auditor | done (−¥0.0291…−0.058) |
| C5 | Vision | Auditor | done (до −¥0.117) |
| C6 | Скорость | Auditor | done (ceiling 1,4–4,3×) |
| A3.5 | `COST_PLAN.md` | Architect | **done** (17 рычагов, 3 сценария, W1–W4) |

## A6 — Гейт качества
| ID | Задача | Роль | Статус |
|---|---|---|---|
| A6.1 | Gold-концепты S0–S4 | Judge ×3 | todo |
| A6.2 | Эталоны `quality/baseline_now/` | Verifier | **blocked(B-1)**: нужны реальные карточки |
| A6.3 | Judge по реальным карточкам | Judge | blocked(B-1) |

## A4/A5 — Рычаги
| ID | Рычаг | Статус | Ожидание (из аудитов) |
|---|---|---|---|
| L1 | Кэш-дружелюбный порядок запроса | todo | префикс стабилен; −31,5 % (ОЦЕНКА) |
| L2 | Учёт `prompt_cache_hit/miss` + цена ¥ (прод) | todo | G2, без него кэш невидим |
| L2b | Критик-токены в `tokensByStage` (G1) | todo | −? (видимость) |
| L3+Q2 | Профилактика + контракт в `gen-ru-v14` | todo | нужен A6 (blocked B-1) |
| L4 | Сжатие system-промта | todo | **доминирующий**: 84,4 % входа |
| L5 | Компактный выход | todo | −¥0.0291 (−14,6 %) |
| L6 | Запас вместо волн + скоринг | todo | −¥0.0257…0.0513 |
| L7 | Добор по дефициту | todo | +1 волна = ¥0.0257 |
| L8 | Дешёвый критик | todo | −¥0.0224…0.0512 |
| L9 | Картинки: даунскейл, vision 1-я волна | todo | до −¥0.117 |
| L10 | Лишние вызовы/батчинг (25→40–50) | todo | −¥0.0257…0.0513 (C1-1) |
| L11 | Скорость: concurrency, конвейер | todo | 1,4–4,3× |
| L12 | Обрыв JSON | todo | — |
| Q1 | План охвата | todo | — |
| Q3 | Микс типов | todo | — |
| Q4 | Скоринг L6 | todo | — |
| R-INJ | Швы инъекции (G3/G4/G5/G6) | todo | разблокирует A3.1 |

## B — Дизайн
B1.0…B1.5, B5, B3, B4, B6, B7, B9 — все todo (часть B начнётся после A3–A4 или в ожидании live).

## C — Финал
C1 analyze/format/тест — todo (зависит A2.6/A2.7) · C2 live → `COST_FINAL.md` — blocked(B-1) ·
C3 сверка цифр — todo · C4 QA 3×Reviewer — todo · C5 APK — todo · C6 `ORCH3_FINAL_REPORT.md` — todo.

## S2 — Сессия 2 (2026-12-10, вечер)
| ID | Задача | Роль | Статус | Артефакт |
|---|---|---|---|---|
| R0 | Live-baseline S0×2/S1/S2 | Orchestrator | **done** (S0 без пожеланий; см. D-017) | `genopt/runs/baseline_now/**`, `live_cost.jsonl` |
| R3-0 | thinking off patch | Orchestrator | done | `quality/probe_think_off`, `s2_r3_thinking_off` |
| R3-1 | reasoning off (прод) | Implementer+Reviewer | **done → снят с дефолта** (A6) | `results/S2-R312.md`, `S2-R312-review.md` |
| R3-2 | max_tokens/ретрай | Implementer+Reviewer | **done, в проде** | `results/S2-R312.md` |
| R1 | gen-ru-v14 | Implementer+Reviewer | **done → снят с дефолта** (A6 S1) | `results/S2-R1-impl.md`, `gen-ru-v14-draft.txt`, `S2-R1-review.md` |
| R2 | упаковка юнитов | Implementer+Reviewer | **partial → снят с дефолта** (`unitPacking: null`) | `results/S2-R2-impl.md`, `S2-R2-DOD4-R8-review.md` |
| DoD-4 | цена ¥/cache/время в отчёте | Implementer | **done, в проде** | `results/S2-DOD4-R8.md` |
| R8 | подсказка о тарифе | Implementer | **done, в проде** | `results/S2-DOD4-R8.md` |
| A6 | гейт качества 3×Judge×3 | Judge ×9 | **fail** (S0 G6, S1 G1/G5/G3, S2 G1/G6) | `quality/ab/**`, `results/S2-A6-protocol.md` |
| П6 | analyze/тесты финального дерева | Orchestrator | **done** (0 issues, 119 passed) | `.dsh-orch3-s2-P6-*.log` |
| REVERT | возврат R1/R3-1/R2 к baseline | Implementer | **done** | `results/S2-REVERT.md` |
| R3-3/R4/R5/R6/R7 | компактный выход/критик/добор/скорость | — | **todo** (планы готовы) | `S2-R3-plan.md`, `S2-R4-R6-plan.md`, `S2-R7-R8-plan.md` |

## S5-P4 — Сессия 5, P4 (2026-12-11 13:32) — off-peak, стоп-линия ¥12.5
| ID | Задача | Роль | Статус | Артефакт |
|---|---|---|---|---|
| P4.0a | `TEZO_BENCH_EXPECT_FAILURE`: стенд ждёт `ValidationAmbiguous` с reasonCode, S9/S10 не падают на `expect(failure,isNull)` | Test-author → Implementer → Reviewer | **done** (Gate P4.0 PASS) | `bench_expectation.dart`, `generation_bench_live_test.dart` |
| P4.0b | `intent_audit.jsonl`: порт `IntentAuditSink`, запись `{run_id, request_sha, source, confidence, llm_called, tokens, ¥, reasonCode}` на route и на stop | Test-author → Implementer → Reviewer | **done** (6 live-записей) | `intent_audit.dart`, `intent_audit.jsonl` |
| P4.0c | S8 bench-сценарий на `orch4/materials/uice_qa_formulas.txt`: 0 LLM, пары, verbatimOnly | Test-author | **done** (3 пары, 0 LLM) | `s5_p4_s8b` |
| P4.0d | S9-правило `statedConceptCount` («ровно 10, покрой 50» → конфликт) + фикс стенда `cache_hit_pct` | Test-author → Implementer | **done** (47 тестов) | `d-041`, `s5_s9_count_coverage_conflict_test.dart` |
| P4.1 | UI Ц5 «Что я понял»: лист из строки-входа, 43 ARB, extraction-пары `needsHumanReview`, 16 PNG | Test-author → Implementer → Reviewer → Visual | **done** (2 цикла правок; Code+Visual approve; 21+194 тестов; 42 ARB) | `results/S5-P4-UI-points.md`, `shots/s5-p4/` |
| P4.2 | Live off-peak: S6/S7/S11 по 20, S8/S9/S10 по 1; tariff в строках; чекеры S7–S10 | Verifier + Judge | **partial**: S7/S8/S9/S10 pass, **S6 fail** (25 %, нет ContentTypeGate), S11 descriptive — D-044 | `quality/s5_p4_*`, `intent_audit.jsonl` |
| P4.3 | S12 deferred: `SegmentedGenerationPlan` не в P-пути, нет фикстуры глав — причина в DECISIONS | Orchestrator | **todo** | — |
| P4-E | Финал: 3×Reviewer (UICE+W4, UI, S6–S11+учёт), Auditor-сверка, отчёт | parallel + Auditor | **todo** | `ORCH3_FINAL_REPORT_S5.md` |

## S4 — Сессия 4 (2026-12-11, утро) — **GATE RECALL-OUT**
Директива С4 исполнена ранее как ORCH4/ORCH5; переделывать запрещено (см. `S4-RECALL.md`).
| ID | Задача | Роль | Статус | Артефакт |
|---|---|---|---|---|
| S4-R0 | Сверка директивы с деревом (HEAD, dirty, бюджет, закрытые цели) | Orchestrator | **done** | `S4-RECALL.md` |
| S4-A6 | A6(G1) двухфазным стеком | — | **fail** (ORCH4/5) | `orch5/A6-PROTOCOL-V2.md`, `W3-DECISION.md` |
| S4-W4 | W4 «план → наливка» (скелет concepts → наливка) | Test-author → Implementer → Reviewer | **done** (измерен, в прод НЕ включён) | `S5-P1*.md`, `s5_aggregate.py` |
| S4-UI5 | UI «Что я понял» + баннер `suggestedFixes` + пары extraction | Test-author → Implementer → Visual | **todo** | — |
| S4-S6..12 | Eval-сценарии S6–S12 + gold-концепты + Judge-рубрики | Verifier + Judge ×3 | **todo** | `quality/gold_plan/` (только S0–S2) |
| S4-W51 | Preflight false-positive: ordinal-нумерация работ в `wishes_scope` | Implementer | **todo** (D-033.1) | — |
| S4-W52 | Mapping сегментов UICE → `SelectedUnits` | Implementer | **todo** (D-033.2) | — |
| S4-W53 | Direct extraction: статус «без resume» в UI | Implementer | **todo** (D-033.3) | — |

## S5 — Сессия 5 (2026-12-11, утро) — **Gate P2: FAIL** (2 из 4 критериев)
| ID | Задача | Роль | Статус | Артефакт |
|---|---|---|---|---|
| S5-P0 | Контракт UICE: `suggestedFixes`, `negativeOrZeroCount`, порог 0.8, l10n-маппинг | Test-author → Implementer → Reviewer | **done** (approve) | D-038, `s5_contract_alignment_test.dart`, `intent_reason_message_test.dart` |
| S5-P1a | Ядро W4: `ConceptSkeleton`, промпт `concept-skeleton-v1`, HTTP-вызыватель, `<skeleton>` | Test-author → Implementer | **done** (10 тестов) | `concept_skeleton*.dart`, `docs/prompts/concept-skeleton-v1.txt` |
| S5-P1b | Проводка W4: `skeletonBlock` → `UnitCardsGenerator` → P-путь, `FilterMask`, reasoning off | Test-author → Implementer | **done** (13+141 тест) | `unit_cards_generator.dart`, `generation_p_path.dart` |
| S5-P1c | Стенд: `TEZO_BENCH_SKELETON=1`, стадия `skeleton`, сводка | Implementer | **done** | `generation_bench_live_test.dart` |
| S5-D035 | Решение: скелет без reasoning (live-факт deepseek-flash) | Orchestrator | **done** | D-035 |
| S5-P2 | Live S0×2 + S1 + S2 + 11 Judge, A6-v2 | Verifier + Judge ×3 | **done** | `quality/s5_w4_*`, `.dsh-s5-a6v2.json` |
| S5-P3 | Решение по W4: не включать, прод = B | Orchestrator | **done** | D-036, D-037, табло в STATE |
| S5-R | Ревью W4 (8 замечаний medium/low) | Reviewer | **done** (approve) | условия включения — D-037 |
| S5-E | analyze 0, полный тест, format | Verifier | **done** (5447/10/0; format — 5 чужих файлов из ORCH4/5) | `.dsh-orch3-s5-{analyze,P6-full}.log` |

