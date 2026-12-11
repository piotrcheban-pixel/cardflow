# ORCH3 · ИТОГОВЫЙ ОТЧЁТ СЕССИИ 2

**Дата:** 2026-12-10, 15:56–20:30 Europe/Moscow. **Проект:** TEZO, `C:\Users\piotr\OneDrive\Desktop\CardFlow`, `main @ fbbae9c0`.
**Коммитов нет.** Live-расход: **¥2.613 из ¥13** (361 вызов, `orchestration/orch3/live_cost.jsonl`), все прогоны off-peak.
**Ключ DeepSeek:** найден в **User-окружении** (сессия 1 проверяла только процесс) — B-1 закрыт, live работает.

---

## 1. Главный итог в одну таблицу (live, off-peak; peak = ×2)

| Шаг | S0 ¥ off / peak | S1 ¥/карт. | S2 вызовов | S2 ¥/карт. | S0 wall, с | 1-я карточка, с | hit % (S0) | A6 |
|---|---|---|---|---|---|---|---|---|
| **baseline (LIVE)** | 0.2725 / 0.5450 (0.2402 + 0.3048) | 0.005851 | **55** | 0.009035 | 204.4 | 98.2 | 93.0 | эталон |
| **экспериментальный стек R1+R2+R3-1 (LIVE)** | **0.0939 / 0.1878** | **0.002206** | **9** | **0.002163** | **120.9** | **17.7** | 64.8 | **FAIL** |
| **прод-финал (после отката, LIVE)** | ≈0.27 (S0 не перемерялся) | **0.1577 (−10.2 %)** | **51 (−7.3 %)** | **0.0083 (−11.4 %)** | в пределах разброса (S1 171 / S2 150) | S1 154.9 / S2 58.8 | 95–97 | baseline |
| Цель обязательная | ≤0.15 / ≤0.30 ✅ | −50 % ✅ (−62.3 %) | ≤20 ✅ (−83.6 %) | −50 % ✅ (−76.1 %) | −40 % ✅ (−40.8 %) | −50 % ✅ (−82 %) | — | ❌ |
| Цель | ≤0.10 / ≤0.20 ✅ (0.0939) | −65 % ≈ (−62.3 %) | ≤12 ✅ (9) | −65 % ✅ (−76.1 %) | −60 % ≈ (−40.8 %) | — | — | охват +10 п.п., win ≥60 % ❌ |

**Все обязательные колонки стоимости/скорости достигнуты. Колонка «гейт качества A6» — НЕТ.** По правилу сессии «нельзя ухудшать качество ради цены» стек рычагов снят с прод-дефолта; в проде остались только качественно-нейтральные изменения. Контрольный live на финальном дереве (`prod_final`, 20:08–20:12): S1 ¥0.1577 (−10.2 %), 30/30, 5 вызовов; S2 ¥0.2243 (−11.4 %), 27/30, 51 вызов — остаточный эффект R3-2/защиты от обрывов; скорость в пределах разброса одного прогона (reasoning снова включён).

---

## 2. Гейт A6 (3 слепых Judge × 3 сценария; протокол `results/S2-A6-protocol.md`)

| Сценарий | Coverage B→C | Δ п.п. | Win | Hard guards | Вердикт |
|---|---|---|---|---|---|
| S0 | 25 % → 25 % | 0 | 0.80 | **G6: trivia 7 против 2** (+5 > порога +2) | `rework` |
| S1 | 55 % → 55 % | 0 | 0.66 | **G1: потеряны S1-01** (определение фотосинтеза), **S1-12** (цикл Кальвина), **S1-15** (C4); G5: дубли 7 против 2; G3: atomicity −0.33 | `fail_regression` |
| S2 | 47.4 % → 52.6 % | +5.3 | 0.59 | **G1: потеряны S2-03/05/09**; G6: trivia 6 против 2 | `fail_regression` |

Итерации промпта (все измерены live+A6): v14.0 → v14.1 (`ПЛАН КОЛОДЫ`) → v14.2 (`Колода — не конспект`) → v14.3 (`ПРОВЕРКА ПЕРЕД ВЫВОДОМ`). S1 coverage: 30 % → 30 % → 55 % → 55 % (baseline 55 %), но G1 сократился лишь с 7 до 3 концептов. Изоляции: **v14 + thinking ON** (S1) — те же −25 п.п. → деградация вызвана прежде всего **сжатием промпта**, а не только reasoning; **reasoning off на v13** (S0) — −5 п.п., G1 1 концепт.
Артефакты: `quality/ab/{final,s2_r1r2b,s2_v142,isolate_thinkoff,isolate_s1_thinkon}/`, `quality/ab/aggregate.py`.

**Честная оговорка:** 3 Judge — одна модель (коррелированный риск); разброс baseline coverage между раундами 50–60 %, dup 1–4, поэтому пограничные вердикты (±10 п.п.) требуют 4-го Judge или человеческого эталона (B-11).

---

## 3. Судьба рычагов

| Рычаг | Факт | Судьба |
|---|---|---|
| **R3-1** reasoning off (`thinking:{type:disabled}`) | −67 % выхода и −60 % ¥ на S0 (0.2725→0.1111); 1-я карточка 98→18 с | **снят с прод-дефолта** (A6 fail); код `ReasoningMode`/`effectiveReasoning`/`reasoningTokens` сохранён |
| **R3-2** `max_tokens` | 10,3 % обрывов в baseline (4/39, 3 ретрая по 32768 = 28 % счёта); новая формула `ceil(N·250·1,2)+512+4500(при reasoning on)`, ретрай ×2 с клампом по лимиту аккаунта | **включён по умолчанию**; 27 тестов |
| **R1** `gen-ru-v14` | 11 171 → 6 080 ток. (−46 %), байт-в-байт docs↔литерал, 5 точек прод-дефолта | **снят с прод-дефолта** (A6 S1); v14/docs/тесты сохранены как артефакт, прод снова v13 |
| **R2** упаковка юнитов | offline S2 125→51 (cards 83→10, критик 41), live S2 55→11, S0 43→13; crossUnitLeak=0; GH-02 и `Σ accepted` не тронуты | **снят с прод-дефолта** (`unitPacking: null`); код/тесты живы как шов |
| **DoD-4** цена ¥/cache-hit/время | `deepseek_pricing.dart` (таблица ¥, Beijing-тариф), `GenerationReport.costCny/cache-поля`, строка в technical-отчёте | **включено** |
| **R8** подсказка о тарифе | баннер в пик до старта + ближайшее дешёвое время, `clockProvider`, ARB без латиницы | **включено** |
| R3-3 компактный выход | план §5 `S2-R3-plan.md` (−13 % после reasoning off) | не сделан: приоритет — A6 |
| R4/R5/R6 | планы `S2-R4-R6-plan.md`: R4-b (резерв вывода) поглощён R3-2; классификатор картинок даёт 10,6 % live-счёта | не сделаны |
| R7 скорость | план `S2-R7-R8-plan.md`; фактическое ускорение дал R2 (−80 % wall, 1-я карточка −82 %) | не сделан как код |

---

## 4. Что это значит

1. **Целевая экономия технически достижима и измерена:** −65.5 % ¥ S0, −62.3 % ¥/карточка S1, −76.1 % S2, −83.6 % вызовов S2, 1-я карточка −82 %. Это не оценка — фактический `usage` провайдера с cache-hit.
2. **Но она оплачена качеством:** реальные карточки теряют 3–7 ключевых концептов (включая определение фотосинтеза!), дают на 4–5 больше дублей/trivia. Гейт A6 это ловит, и по правилу сессии такой стек не может быть прод-дефолтом.
3. **Граница без потери качества сейчас = baseline + R3-2** (защита от обрывов вывода); она денег не экономит.
4. Следующий шаг — **не «ещё −10 %», а закрытие качества**: A6-управляемая доработка промпта (вернуть v13-раздел «ПЛАНИРОВАНИЕ ВЫДАЧИ» дословно + компактный контракт, а не сокращение), риск-режим reasoning (включать только на первый запрос юнита), упаковка критика; после — повторный A6 и только затем прод-дефолт. Всё для этого уже в коде и в планах.

---

## 5. Изменённые файлы (ключевое; `git status` — 202 записи, коммитов нет)

**Новые (lib):** `lib/domain/generation/reasoning_mode.dart`, `lib/domain/generation/deepseek_pricing.dart`, `lib/domain/generation/plan/unit_pack.dart`, `lib/api/generation/packed_unit_cards_generator.dart`, `lib/ui/generation/generation_peak_tariff_hint.dart`, `docs/prompts/gen-ru-v14.txt`.
**Изменённые (lib):** `system_prompt.dart`, `provider_account.dart`, `provider_preset.dart`, `generation_result.dart`, `generation_planning_config.dart`, `generation_report.dart`, `generation_p_request.dart`, `generation_prompt.dart`, `generation_p_path.dart`, `cards_part_generator.dart`, `card_generation_service.dart`, `unit_cards_generator.dart`, `provenance_stage.dart`, `cards_batch_engine.dart`, `cards_batch_port.dart`, `http_card_critic.dart`, `http_image_strategy_classifier.dart`, `http_intent_resolver.dart`, `understanding_service.dart`, `replenish_stage.dart`, 5 адаптеров (`generation_provider_adapter`, `openai_compatible`, `openai`, `gemini`, `anthropic`), `provider_json.dart`, `generation_plan_builder.dart`, `generation_request_estimator.dart`, `generation_preview_screen.dart`, `generation_screen.dart`, `app_providers.dart`, l10n (`app_ru.arb`, `app_localizations*.dart`), `docs/generation-planning.md`.
**Тесты:** новые `cards_part_generator_max_tokens_test`, `reasoning_wiring_test`, `reasoning_reserve_test`, `unit_pack_test`, `unit_pack_routing_test`, `generation_prompt_units_test`, `packed_unit_cards_generator_test`, `generation_p_path_pack_test`, `deepseek_pricing_test`, `generation_report_cost_test`, `generation_p_path_timing_test`, `generation_preview_report_test`, `generation_peak_tariff_hint_test`; правки дефолтных проверок — по списку `results/S2-*.md`.
**Стенд/оркестрация:** `tool/orch3/cost_bench/{bench,scripted_transport}.dart` + `test/orch3/cost_bench_smoke_test.dart` (`CB_PACK*`, `unit_ids/pack_size`); `test/live/generation_bench_live_test.dart` (`tariff/cost_cny/cache_hit/first_card_ms`, `TEZO_BENCH_N/WISHES`, `live_cost.jsonl`, `quality/<label>`); `orchestration/orch3/tools/run_live.ps1`; `quality/**`, `results/S2-*.md`, `live_cost.jsonl`.

**П6 (оркестратор, финальное дерево):** `fvm flutter analyze --no-pub` → **No issues found**; целевые 119 тестов → **All tests passed**; логи `.dsh-orch3-s2-P6-{analyze,green}.log`. Ревью трёх срезов — `approve-with-minor`, блокеров нет (`results/S2-R312-review.md`, `S2-R1-review.md`, `S2-R2-DOD4-R8-review.md`); minor-замечания учтены (ретрай без прироста, ярлык цены, противоречия промпта) или задокументированы.

---

## 6. Блокеры и ограничения (честно)

| # | Что | Статус |
|---|---|---|
| B-10 | S0 с пожеланием «Только Работа №5» live нестабилен: роутер 2 из 3 раз ответил `wishesAmbiguous`, один раз — `resolved (8 из 37)` | открыт, продуктовый |
| B-11 | A6: одна модель у 3 Judge, разброс baseline 50–60 % coverage; нужен 4-й Judge/человеческий эталон | открыт |
| B-12 | DoD-4: цена в отчёте — только запросы карточек (`tokensByStage`), без критика/классификатора картинок (1,6–10 %) | известное ограничение, ярлык честный |
| B-13 | Пиковый тариф live не наблюдался: peak = ×2 по правилу | ограничение |
| — | R3-3/R4–R7 не реализованы: приоритет отдан гейту A6 | планы готовы |

**Итог:** сессия 2 дала измеренный ответ на главный вопрос — экономия −60…−76 % и ускорение в 2.5–5 раз **достижимы**, но текущий способ (сжатие промпта + reasoning off + упаковка) **ломает покрытие ключевых концептов**. Прод-дефолт возвращён к качественному baseline; в проде остались `max_tokens`-защита, цена ¥ в отчёте и подсказка о тарифе. Следующая сессия должна закрывать A6, а не гнаться за ¥.
