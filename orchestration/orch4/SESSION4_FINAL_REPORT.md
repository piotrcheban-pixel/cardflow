# ORCH4 · СЕССИЯ 4 — ФИНАЛЬНЫЙ ОТЧЁТ (UICE + Targeted Coverage-Repair)

**Дата:** 2026-12-10 23:14 — 2026-12-11 00:45 Europe/Moscow.
**Проект:** TEZO, `main`. **Коммиты Сессии 4:** `e085affe` (снимок dirty-дерева), `6ffaa099` (долг untracked sources/tests Сессий 2–3), `dfcc8582` (UICE core), `9f55af80` (UICE preflight + two-phase seam), `05477065` (отчёты/A6-артефакты/решения).
**Live-расход сессии 4:** ≈ **¥2.55** (генерация 1.88 + Judge 0.66 + UICE-смоуки ≈0.01); всего за день ≈ ¥6.9 из ¥13. Все прогоны — off-peak.

---

## 0. Вердикт в одну строку

**UICE (Цель 1) реализован и включён в прод** (preflight-гейт, 0 LLM на противоречиях, direct extraction без LLM, `<rules>` + FilterMask в P-путь).
**Двухфазный Targeted Coverage-Repair (Цель 2) реализован и уложился в цену −57…−63 %, но A6 провален** (S0/S1/S2: fail_regression, G1 по 5/3/2 концептам; S0 ещё G3 atomicity). По правилу Сессий 2–3 в прод **не включён**: `targetedCoverageRepair = null` по умолчанию, код и live-артефакты сохранены как шов.

---

## 1. Табло метрик (live, off-peak; peak = ×2 по тарифу DeepSeek)

| Шаг | S0 ¥ off / peak | S1 ¥/карт. (N=30) | S2 вызовов | S2 ¥/карт. | S0 wall, с | 1-я карточка S0, с | hit % S0 | A6 |
|---|---|---|---|---|---|---|---|---|
| baseline Сессии 2 (истинный) | 0.2725 / 0.5450 | 0.005851 | 55 | 0.009035 | 204.4 | 98.2 | 93.0 | эталон |
| **R0-контроль дрейфа (v13, reasoning on, images off)** | **0.2296** / 0.4592 | **0.005463** | **72** | **0.008090** | **95.0** | **59.5** | 86.0 | baseline |
| **two-phase final (v13, reasoning off база + repair, `<already_created>`, 4 цели)** | **0.1163** / 0.2326 | **0.002410** | **47** | **0.003107** | **62.1** | **15.3** | 86.7 | **FAIL** |
| Δ vs baseline Сессии 2 | **−57.3 %** | **−58.8 %** | **−14.5 %** | **−65.6 %** | **−69.6 %** | **−84.4 %** | — | — |
| Δ like-for-like vs R0 (без картинок) | −49.4 % | −55.9 % | −35 % | −61.6 % | −34.6 % | −74.3 % | — | — |

Детали two-phase final: S1 ¥0.0723 (12 вызовов, 33/30 принято, wall 50.7 с, 1-я карточка 21.9 с, hit 88.3 %), S2 ¥0.0932 (47 вызовов, 30/30, wall 51.3 с, 1-я карточка 22.4 с, hit 97.3 %, repair 4 → принято 2).
**Как читать:** к цене «истинного baseline Сессии 2» экономия ≥50 % во всех трёх (обязательный критерий брифа). Like-for-like R0 снят без стадии изображений, поэтому его сравнение с two-phase честно по тексту, но не по полной цене baseline с картинками: S0 like-for-like −49.4 % — на границе. Это ограничение зафиксировано, а не замазано.

---

## 2. Гейт A6 (3 слепых Judge × 3 сценария; протокол `S2-A6-protocol.md`, агрегатор `aggregate.py`)

| Сценарий | Coverage B→C | Δ п.п. | Win / concepts / cards | G1 потерянные | Прочие guards | Вердикт |
|---|---|---|---|---|---|---|
| S0 (работа №5, scoped-фрагмент) | 90 % → **75 %** | −15.0 | 0.583 / 0.75 / 0.519 | **S0-01, 02, 11, 12, 14** | **G3 atomicity −0.37** | **fail_regression** |
| S1 (фотосинтез) | 70 % → **65 %** | −5.0 | 0.849 / 0.85 / 0.848 | **S1-01, 02, 13** | нет | **fail_regression** |
| S2 (журнал) | 63.16 % → 63.16 % | 0.0 | 0.735 / 0.895 / 0.633 | **S2-06, 19** | нет | **fail_regression** |

**Где именно сломалось.** Repair запускался (4 цели на сценарий, 2–3 принято), но цели выбирались из `CoverageState`, где концепт уже помечен `covered` при совпадении ~60 % якорных термов. Judge же требует смысловой проверки: карточка «упоминает» понятие, но не покрывает его. Поэтому 5/3/2 концепта, потерянных дешёвой базой, **не попали в дефицит и не ремонтировались**. Дополнительно reasoning-off база на S0 дала более широкие/менее атомарные карточки (G3).
**Следующий шаг (не сделан):** repair, управляемый Gold-планом строгой семантики (anchor coverage ≥0.9 или отдельный дешёвый verifier), а не `CoverageState`-эвристикой; либо включать reasoning для юнитов с дефицитом строгого покрытия. Это записано в D-024.

---

## 3. ЦЕЛЬ 1 — UICE: реализовано

### 3.1. Ядро (`lib/core/`, чистый Dart, без Flutter/сети)

| Файл | Класс/контракт |
|---|---|
| `intent/user_hard_constraints.dart` | `UserHardConstraints`, `ContentTypeConstraint`, `CardFormat`, `LanguagePolicy`, `CountBound`, `DocumentScope`; `toFilterMask()` |
| `intent/generation_mode.dart` | `GenerationMode` (9 режимов), `SegmentedGenerationPlan`, `SegmentGenerationAssignment` |
| `intent/extraction_pattern.dart` | `ExtractionPattern`, `ExtractionSourceLayout`, `PairingStrategy` |
| `intent/pedagogical_style.dart` | `PedagogicalStyle` |
| `intent/filter_mask.dart` | `FilterMask`, `ConceptType`, `ConceptRef`; `apply()` — фильтр **до** diff |
| `intent/intent_router.dart` | `IntentRouter.route()` (локальные RU/EN правила) + `routeWithLlm()` (порт LLM-классификатора, confidence в аудит) |
| `intent/ambiguity_conflict_validator.dart` | sealed `ValidationResult`: `ValidationOk` / `ValidationAmbiguous`; 5 кодов правил |
| `intent/intent_parse_result.dart` | агрегат: constraints, mode, extractionPattern, filterMask, segmentedPlan, validation, confidence, auditTrail |
| `document/document_structure_analyzer.dart` | `DocumentStructureAnalyzer.analyze()` → `DocumentStructureReport` (сегменты, layout, answer key, таблица, глоссарий, код) |
| `document/pairing_pipeline.dart` | `PairingPipeline.buildPairs()` → `QaBlockPair`; порог `kPairingConfidenceThreshold = 0.75`, низкоуверенные → `needsHumanReview` (без LLM) |
| `generation/prompt_rule_precedence_builder.dart` | `PromptRulePrecedenceBuilder.build()`: `[HARD CONSTRAINT]` → `[EXTRACTION RULES]` → `[PEDAGOGICAL STYLE]` → base; явные `[UICE OVERRIDE]`-пометки конфликтов |
| `generation/coverage_repair_controller.dart` | `CoverageRepairController.computeDeficit()`: маска применяется к Gold-плану **до** diff; `CoverageDeficit`, `CoverageRepairPlan`; приоритет широких концептов, exact-count/overflow |
| `generation/generation_orchestrator.dart` | `GenerationOrchestrator.run()`: router → validator (STOP, 0 LLM) → analyzer → direct extraction (0 LLM) → prompt → generation → critic → repair + FilterMask → final critic; сегментные планы; exact-count тримминг с приоритетом широких |

### 3.2. Прод-интеграция (`lib/api/generation/`)

* `uice_preflight.dart` — `UicePreflight.evaluate()`:
  * пустые пожелания/нет текста или нет явных маркеров (confidence < 0.75) → `bypass`, байты P-пути не меняются;
  * `ValidationAmbiguous` → `GenerationException(intentAmbiguous|intentOutOfDomain)` **до** платного вызова;
  * `directExtractionMatching`/`tableComparison`/`codeFocused+verbatim` → `GeneratedCard` детерминированно, **0 LLM**;
  * иначе — `<rules>` (`PromptRulePrecedenceBuilder`) + `FilterMask` в P-путь.
* `generation_runner.dart` — `PPathGenerationRunner` вызывает preflight, при direct-пути возвращает `GenerationRunResult` без P-пути/P7, при обычном — `request.copyWith(filterMask, rulesBlock)`.
* `generation_run.dart` — `GenerationRunRequest.filterMask/rulesBlock/priorParsedIntent` + `copyWith`.
* `generation_prompt.dart` — блок `<rules>` после `</wishes>` (стабильный префикс `<materials>` не ломается).
* `unit_cards_generator.dart`/`cards_part_generator.dart`/`card_generation_service.dart` — проброс `<rules>` до запроса.
* `generation_error.dart` + ARB — новые коды `intentAmbiguous`, `intentOutOfDomain` (+ `GenerationFailureReason`), сообщения только из ARB.

### 3.3. Обоснование verbatim-стратегии

Для direct extraction **LLM не привлекается вообще**: пары строит `PairingPipeline`, ответ — дословная подстрока. Низкоуверенные пары (< 0.75) уходят в `needsHumanReview`, а не в «додумывание»: иначе нарушается требование 1:1. Live-проверка (5 сценариев) подтвердила: Q/A-формулы — 3 карточки, 0 токенов; код — 1 карточка, 0 токенов; таблица — 6 карточек, 0 токенов; каждая `back` — подстрока материала.

---

## 4. ЦЕЛЬ 3 — тесты (17 сценариев + unit/document/e2e)

Созданы (по конвенции репозитория — в `test/`, а не `lib/test/`; `lib/` — только production):

| Файл | Тестов | Что покрыто |
|---|---:|---|
| `test/intent/intent_router_test.dart` | 21 | сценарии 1–17 (маркеры, scope, противоречия, confidence, LLM-фолбэк) |
| `test/document/structure_and_pairing_test.dart` | 15 | сегменты, answer key, таблица, глоссарий, код, confidence-порог |
| `test/generation/coverage_and_prompt_test.dart` | 13 | маска до diff, invert, exact, приоритеты; порядок секций промпта |
| `test/generation/generation_orchestrator_test.dart` | 19 | 17 сценариев на мок-портах, repair, dedupe, 0 LLM на остановках |
| `test/integration/uice_end_to_end_test.dart` | 8 | e2e от сырого текста до карточек/ошибки |
| `test/generation/targeted_coverage_repair_test.dart` | 5 | дефицит после полной квоты, overshoot, FilterMask, выключенный шов |
| `test/generation/two_phase_generator_test.dart` | 3 | base disabled, repair providerDefault/limit=1, coverage одного концепта |
| `test/integration/uice_preflight_test.dart` | 10 | прод-гейт: bypass, остановки, direct, `<rules>`, copyWith |
| `test/live/uice_live_smoke_test.dart` | 5 live | manual, не в CI; 5 живых сценариев |

**Итог офлайн-тестов:** финальный полный `fvm flutter test --no-pub` — **5416 passed, 19 skipped, 0 failed** (`.dsh-orch4-s4-P6-green.log`, 7 мин 05 с). Первый полный прогон дал 3 падения (preflight слишком строго трактовал «работа №5» как heading-ошибку и exhaustive-список кодов); они исправлены и перепроверены — итоговый прогон чистый. `fvm flutter analyze --no-pub` — **0 issues**.

### Таблица исхода сценариев

| # | Сценарий | Итог | Где проверка |
|---|---|---|---|
| 1 | Только формулы | pass | router: allowed={formulas}; mask исключает definition; repair не добирает текст |
| 2 | Cloze | pass | forcedCardFormat=cloze, mode=clozeOnly, `<rules>` cloze |
| 3 | Игнорируй 1–2, только 3 | pass | scope exclude {1,2}/include {3}; Gold-план только сегмент 3 |
| 4 | Защита лабораторной | pass | allowMetaQuestions=true, style labDefense |
| 5 | Даты и события | pass | tableComparison (документ с таблицей) |
| 6 | Формулы без цифр + Q/A | pass | direct extraction, 0 LLM, numeric отфильтрован до diff |
| 7 | Как 5-летнему | pass | style/mode eli5, промпт-секция |
| 8 | Только английский | pass | languagePolicy keepOriginal |
| 9 | Карточки без слов | pass | CONTRADICTORY_FORMAT, 0 вызовов LLM |
| 10 | Глава 99 | pass | OUT_OF_SCOPE_RANGE, 0 вызовов |
| 11 | Переведи документ | pass | OUT_OF_DOMAIN_INTENT, 0 вызовов |
| 12 | Таблица сравнений | pass | 6 пар по ячейкам, 0 LLM |
| 13 | Ровно 15 | pass | exact=15, тримминг широких, shortfall без выдумок |
| 14 | Я уже всё знаю | pass | trivia исключён из Gold, invertCoverage только broad |
| 15 | Код дословно | pass | codeFocused+verbatim, 0 LLM, back — подстрока |
| 16 | Сегментный план | pass | cloze + standardQA по сегментам |
| 17 | allowed ∩ forbidden | pass | SELF_CONTRADICTORY_CONSTRAINTS, 0 вызовов |

---

## 5. ЦЕЛЬ 4 — live UICE (дополнительно к A6)

`test/live/uice_live_smoke_test.dart`, 5 сценариев:

| Сценарий | Результат | Дословность |
|---|---|---|
| Q/A + «только формулы, без цифр» | 3 карточки, **0 токенов** | все `back` — подстроки материала |
| Код + «дословно» | 1 карточка, **0 токенов** | `return a + b;` сохранён |
| Таблица + «сопоставь даты» | 6 карточек, **0 токенов** | `1066` и др. — из ячеек |
| Ровно 5 карточек | 5 карточек, 25 365 токенов | — (LLM) |
| Cloze | 5 карточек, `{{…}}` в front | — (LLM) |

Первые три — доказательство, что verbatim 1:1 держится на живом документе, а не только в моках.

---

## 6. ЦЕЛЬ 5 — решение по прод-дефолтам

| Что | Решение |
|---|---|
| UICE (Цель 1) | **Включён в прод независимо от A6**: preflight, direct extraction, `<rules>`, FilterMask, новые коды ошибок |
| Two-phase (база reasoning-off + targeted repair) | **Не включён**: `targetedCoverageRepair = null`; код/настройки/тесты — шов; включается только после A6 |
| v15 | не включён (артефакт A1; замер 0.178 на S0 хуже v13-off) |
| `<already_created>` в базе | не включён (только как настройка шва) |
| v13 + reasoning providerDefault | остаётся прод-дефолтом |
| critic-v3, R3-2, DoD-4/R8 | без изменений |

**Почему UICE можно включать без A6:** это функциональность понимания запроса (качество обработки), а не экономия; при отсутствии явных маркеров preflight делает `bypass` и не меняет байты промпта. Гейт A6 относится к рычагам цены/качества генерации.

---

## 7. Техдолг и честные границы

1. **UICE scope в P-пути — правила, не units.** `DocumentScope` (сегменты) фильтрует Gold-план и промпт, но `wishes_scope`/`SelectedUnits` по-прежнему единственный жёсткий ограничитель материала. Для «игнорируй первые 2 раздела» модель видит `<rules>`, но units не сужены; нужен mapping сегментов анализатора на `SelectedUnits`.
2. **Direct extraction не пишет P7/`generation_jobs`** и возвращает результат без `GenerationReport`; предпросмотр работает, resume/баннер — нет (по определению: детерминированные карточки нечего возобновлять, но это надо оформить явно).
3. **LLM-классификатор intent не включён** (только локальные правила; порт готов). Это осознанная экономия: неоднозначности останавливаются, а не угадываются.
4. **A6 S0 — scoped-фрагмент** (строки 620–856), а не «пожелание по всему документу»: роутер на полном fixture в этой сессии честно вернул `wishesAmbiguous`. Fragment — легитимная реализация §3.2 протокола, но сравнение с baseline Сессии 2 (all-works) не прямое; R0 снят заново на том же фрагменте.
5. **Like-for-like S0 −49.4 %** (R0 без картинок → two-phase): против «истинного baseline 0.2725» — −57.3 %, что и требует бриф; разница объясняется отключённой стадией изображений в обоих R0/two-phase.
6. **G8 (unanchored) не входит в автоматический вердикт** `aggregate.py`, как и в Сессии 3; в паках зафиксировано S0 1/0, S1 0/0, S2 3/11 — S2 candidate >10 %, это отдельный риск (пустые `excerpt` у части карточек после контент-валидатора, а не отсутствие цитаты в ответе модели).
7. **Judge-цена ≈¥0.66** — оценка по usage (deepseek-chat, off-peak), не биллинг-факт; в `live_cost.jsonl` judge-вызовы не пишутся, отдельный `live_cost_judges.json`.
8. **Артефакты `orchestration/**/runs` и `.dsh-*` не коммитятся** (как в Сессиях 2–3); в git — только код/тесты/отчёты/протоколы.

---

## 8. Что сделано / что нет / что дальше

**Сделано:** UICE-ядро + прод-гейт; two-phase seam + live-замеры; 94 новых теста; полный прогон; A6; отчёты; коммиты-срезы.
**Не сделано:** прохождение A6 двухфазным стеком; strict semantic repair; mapping scope→units; LLM intent classifier в проде; persistence direct extraction.
**Дальше:** (1) strict coverage verifier/ratio ≥0.9 для выбора repair-целей; (2) A6-повтор на S0 all-works или подтверждение fragment-методики; (3) включение two-phase только после pass; (4) scope→units для UICE.

---

## 9. Артефакты

* Отчёты: `orchestration/orch4/SESSION4_FINAL_REPORT.md`, `ORCH4_STATE.md`, `S4-DOD4.md`.
* A6: `orchestration/orch3/quality/ab/s4_twophase_d_already/` (packs, out, mapping, judge_ledger) и `S2-A6-s4_twophase_d_already.json`.
* Live: `orchestration/orch3/quality/s4_r0/*`, `s4_twophase_d_already/*`; `orchestration/orch3/live_cost.jsonl`; `orchestration/orch4/live_cost_judges.json`.
* Логи: `.dsh-orch4-s4-*.log`, `.dsh-orch4-s4-P6-green.log`.
