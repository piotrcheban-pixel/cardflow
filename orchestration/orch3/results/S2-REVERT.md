# S2 · REVERT — R1, R3-1 и R2 сняты с прод-дефолта по правилу A6

Коммитов нет (общее дерево ORCH3, `main @ fbbae9c0`). Полный `flutter test`
не запускался. Логи: `.dsh-orch3-s2-REVERT-red.log`,
`.dsh-orch3-s2-REVERT-green.log`, `.dsh-orch3-s2-REVERT-analyze.log`.

## 1. Причина

Гейт A6 (3 слепых Judge на реальных карточках) показал, что стек рычагов
W2 ухудшает качество:

| Сценарий | Результат A6 |
|---|---|
| S1 (статья) | coverage 55 → 55 % с регрессией 3 концептов, дублей +5, atomicity −0,33 |
| S0 (методичка) | trivia 7 против 2 (baseline) |
| S2 (журнал) | регрессия 3 концептов, trivia +4 |

По правилу сессии «рычаг, проваливший A6, удаляется из прод-дефолта» прод-
дефолты возвращены к baseline. **Код не удалён** — он остаётся выключенным
экспериментальным швом (R1/R3-1/R2 можно включить явно для следующего A6).

## 2. Что возвращено к baseline

| Точка | Было (R-рычаг) | Стало (baseline) |
|---|---|---|
| `lib/api/prompts/system_prompt.dart:31` `systemPromptVersion` | `'gen-ru-v14'` (R1) | `'gen-ru-v13'` |
| `lib/api/prompts/system_prompt.dart:735` алиас `systemPrompt` | `systemPromptGenRuV14` | `systemPromptGenRuV13` |
| `lib/api/generation/card_generation_service.dart:54` дефолт | `systemPromptGenRuV14` | `systemPromptGenRuV13` |
| `lib/api/generation/generation_plan_builder.dart:189` (`build`) | `systemPromptGenRuV14` | `systemPromptGenRuV13` |
| `lib/api/generation/generation_plan_builder.dart:280` (`buildPromptOnly`) | `systemPromptGenRuV14` | `systemPromptGenRuV13` |
| `lib/api/generation/generation_request_estimator.dart:78` дефолт | `systemPromptGenRuV14` | `systemPromptGenRuV13` |
| `lib/domain/generation/provider_preset.dart:152,160` `reasoningMode` у `deepseek-flash`/`deepseek-v4-pro` | `ReasoningMode.disabled` (R3-1) | `ReasoningMode.providerDefault` (рассуждение снова включено, как baseline) |
| `lib/api/generation/generation_p_path.dart:222` `GenerationPPathRunner.unitPacking` | `const UnitPackLimits()` (R2, упаковка включена) | `null` — упаковка выключена, работает прежний `UnitCardsGenerator` |

Проверка: `grep systemPromptGenRuV14 lib/` даёт **только** определение
константы (`system_prompt.dart:601`); прод-дефолтов v14 в `lib/` нет.
`grep ReasoningMode.disabled lib/` даёт только `enum`/`isDisabled`/doc-комментарии,
каталог режим не задаёт. Дефолт `unitPacking` — `null` (поле без инициализатора).

## 3. Что осталось (экспериментальный шов, не включён)

- `systemPromptGenRuV14` и `docs/prompts/gen-ru-v14.txt` — артефакт S2-R1
  (байтовый тест и тесты контракта v14 продолжают проходить).
- `ReasoningMode`, `ProviderAccount.reasoning`/`effectiveReasoning`,
  `TokenUsage.reasoningTokens`, поле `thinking` в OpenAI-совместимом адаптере.
  Явный `reasoning: "disabled"` в аккаунте по-прежнему доходит до
  `buildRequest` (проверено тестом механизма).
- `UnitPackLimits`, `UnitPack`, `PackedUnitCardsGenerator`, ветка
  `_generatorFor` при `unitPacking != null`, счётчики паков
  (`_GenerationStats.packs/…`) и `_auditPacking` — включаются только явно;
  механизм покрыт тестами с явными параметрами.
- Резерв рассуждения в `CardsPartGenerator.maxOutputTokensFor` (R3-2) —
  формула не менялась; после отката R3-1 у DeepSeek снова применяется
  `kRoundReasoningFloorTokens` (+4500), т.к. режим — `providerDefault`.

## 4. Что НЕ трогалось

R3-2 (формула `max_tokens`), DoD-4/R8 (цена прогона в ¥, подсказка о пиковом
тарифе), `round_loop`, схема A8.4, критик, UI/l10n (кроме уже сделанного).
`unitPacking` в `tool/orch3/cost_bench` не менялся: это стенд эксперимента
(`CB_PACK`), у него собственный явный дефолт.

## 5. Тесты: что обновлено (только прод-дефолты)

| Тест | Изменение |
|---|---|
| `test/unit/api/generation/prompt_test.dart:17,435` | version/alias → `gen-ru-v13`; v13-группа снова проверяет прод-версию и алиас |
| `test/unit/api/generation/prompt_test.dart:533,541,757` | v14-группа переименована в «артефакт, снят с прод-дефолта»; все проверки константы идут через `systemPromptGenRuV14`, добавлена проверка «production-дефолты его не берут» |
| `test/unit/api/generation/card_generation_service_test.dart:123` | прод-дефолт снова v13 (`системный промпт`, `ПЛАНИРОВАНИЕ ВЫДАЧИ`, `systemPromptCardImagesGenRuV10`, `ОБЯЗАТЕЛЬНО заполняй image`) |
| `test/unit/api/generation/card_generation_service_test.dart:1426+` | режим рассуждения: сохранённый аккаунт DeepSeek без поля → `providerDefault`; добавлен тест «явный `disabled` по-прежнему выключает» (механизм не ослаблен) |
| `test/unit/api/generation/generation_plan_builder_test.dart:232` | бюджет промпта считается по `systemPromptGenRuV13` |
| `test/integration/generation_flow_test.dart:145` | production-запросы сравниваются с `systemPromptGenRuV13` |
| `test/guards/prompt_prefix_stability_test.dart:131` | prod-версия снова v13 |
| `test/unit/api/generation/generation_payload_bytes_test.dart:299` | тело содержит `ПЛАНИРОВАНИЕ ВЫДАЧИ` (v13) |
| `test/unit/api/generation/generation_request_estimator_test.dart:89` | новый тест: прод-оценщик берёт `systemPromptGenRuV13` |
| `test/unit/domain/generation/provider_account_test.dart:494` | каталог/новый/сохранённый аккаунт → `providerDefault`; явный выбор и JSON-round-trip остаются |
| `test/unit/api/generation/cards_part_generator_max_tokens_test.dart:59,73,83` | ветка «без резерва» — явный `disabled`; ветка «+4500» — дефолт каталога DeepSeek (R3-2 не ослаблен) |
| `test/live/generation_bench_live_test.dart:197` | `stageOf`: production v13 → `generation`, v14 оставлен вторым вариантом |
| `test/unit/api/generation/packed_unit_cards_generator_test.dart:118` | `max_tokens` пака: 2 912 → 7 412 (+4500 резерва рассуждения при baseline-режиме) |
| `test/integration/generation_p_path_pack_test.dart:69,155` | механизм упаковки передаётся явно; добавлен тест «прод-дефолт `unitPacking == null`» |
| `test/guards/reasoning_wiring_test.dart` | обновлён текст обоснования guard-а (проводка `effectiveReasoning` осталась обязательной для явного `disabled`) |

Тесты механизма с явными параметрами не ослаблены: `unit_pack*`,
`packed_unit_cards_generator_test`, `unit_pack_routing_test`,
`reasoning_reserve_test`, `generation_prompt_units_test`,
`generation_p_path_pack_test` (S1-контроль байт-в-байт) — все зелёные.

## 6. RED → GREEN → analyze

### RED (тесты обновлены, `lib/` ещё с дефолтами v14/disabled/упаковкой)

```
fvm flutter test test/unit/api/generation/prompt_test.dart \
  test/unit/api/generation/card_generation_service_test.dart \
  test/unit/api/generation/generation_plan_builder_test.dart \
  test/integration/generation_flow_test.dart \
  test/guards/prompt_prefix_stability_test.dart \
  test/unit/api/generation/generation_payload_bytes_test.dart \
  test/unit/api/generation/generation_request_estimator_test.dart \
  test/unit/domain/generation/provider_account_test.dart \
  test/unit/api/generation/cards_part_generator_max_tokens_test.dart
→ Some tests failed. (+178 −18)  .dsh-orch3-s2-REVERT-red.log
```

Падения ровно в прод-дефолтных проверках, например:
`Expected: contains 'ПЛАНИРОВАНИЕ ВЫДАЧИ'` — фактически тело с v14;
`prompt_prefix` — `systemPrompt == systemPromptGenRuV14`;
`max_tokens` — DeepSeek `effectiveReasoning.isDisabled` ещё `true`;
`provider_account` — каталог отдаёт `disabled`; `prompt_test` — версия v14.

### GREEN (после правок `lib/`)

```
fvm flutter test <30 файлов: прод-дефолты, guards, reasoning, unit_pack,
  P-путь, DoD-4/R8, widget-отчёт о цене и подсказке о тарифе>
→ All tests passed! (+333 ~4)  .dsh-orch3-s2-REVERT-green.log
```

`~4` — пропущенные стендовые тесты `test/integration/generation_p_path_injection_test.dart`
(`Skip: TEZO_BENCH не задан`); целевые тесты не пропускались.

### analyze / format

```
fvm flutter analyze --no-pub → No issues found! (ran in 6.2s)  .dsh-orch3-s2-REVERT-analyze.log
fvm dart format <22 изменённых dart-файла> → Formatted 22 files (0 changed)
```

## 7. Риски и ограничения

1. **Цена/время DeepSeek возвращаются к baseline.** Рассуждение снова включено
   (`providerDefault`), поэтому `max_tokens` для DeepSeek снова включает резерв
   4 500 (N = 25: 12 512 вместо 8 012) и живой прогон снова платит за
   reasoning (~70,5 % выхода в замере S2-R3-1). Это осознанная цена baseline;
   R3-2-формула не менялась, изменился только режим, от которого она зависит.
2. **Стенд `TEZO_BENCH=1` частично устарел.** Пропущенные сейчас тесты
   `generation_p_path_injection_test.dart` (`S1/50 … gen-ru-v14`, ожидания
   `cost/tokens` сняты на v14) после отката промпта дадут другие числа; их
   нужно перемерить перед следующим A6-прогоном. В обычном `flutter test` они
   skip, поэтому зелёный прогон не затронут. Сессия стенд не запускала.
3. **Прод-дефолт v13 раскидан по 4 точкам + алиас** (сервис, 2 места
   plan builder, estimator). Согласованность держат тесты прод-дефолтов
   (`prompt_test`, `card_generation_service_test`, guard префикса, payload
   bytes, estimator): случайное включение v14 снова их покраснит.
4. **A6 остаётся открытым решением.** Код рычагов жив; повторное включение
   возможно только явным параметром/константой и должно снова пройти A6.
   Пока рычаги выключены, поведение соответствует baseline S0/S1/S2.
5. **`docs/prompts/gen-ru-v14.txt` — неотслеживаемый файл** в общем дереве
   (как и многие артефакты ORCH3). Удалять/чистить нельзя: на нём держится
   байтовый тест артефакта v14.
6. **Проверялся только целевой набор.** Полный `flutter test` по брифу не
   запускался; изменения ограничены generation-подсистемой (промпт, режим
   рассуждения, дефолт упаковки), остальные подсистемы не затрагивались.

## 8. Файлы

Изменены (без коммитов):

- `lib/api/prompts/system_prompt.dart`
- `lib/api/generation/card_generation_service.dart`
- `lib/api/generation/generation_plan_builder.dart`
- `lib/api/generation/generation_request_estimator.dart` (вернулся к байтам HEAD)
- `lib/api/generation/generation_p_path.dart`
- `lib/api/generation/cards_part_generator.dart` (только doc-комментарий)
- `lib/domain/generation/provider_preset.dart`
- `lib/domain/generation/provider_account.dart` (doc-комментарий)
- `lib/domain/generation/reasoning_mode.dart` (doc-комментарий)
- `docs/generation-planning.md` (абзац о reasoning → baseline)
- `test/unit/api/generation/prompt_test.dart`
- `test/unit/api/generation/card_generation_service_test.dart`
- `test/unit/api/generation/generation_plan_builder_test.dart`
- `test/unit/api/generation/generation_payload_bytes_test.dart`
- `test/unit/api/generation/generation_request_estimator_test.dart`
- `test/unit/api/generation/cards_part_generator_max_tokens_test.dart`
- `test/unit/api/generation/packed_unit_cards_generator_test.dart`
- `test/unit/domain/generation/provider_account_test.dart`
- `test/guards/prompt_prefix_stability_test.dart`
- `test/guards/reasoning_wiring_test.dart`
- `test/integration/generation_flow_test.dart`
- `test/integration/generation_p_path_pack_test.dart`
- `test/live/generation_bench_live_test.dart`
