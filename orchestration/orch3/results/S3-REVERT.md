# S3 · REVERT — финальный стек (v15 + гибридный reasoning + A3) снят с прод-дефолта по правилу A6

**Статус:** GREEN (целевые тесты), `fvm flutter analyze --no-pub` — 0 issues,
`fvm dart format` — 0 изменений. **Коммитов нет** (общее дерево ORCH3,
`main @ fbbae9c0`), полный `flutter test` не запускался (запрещено заданием).
Логи: `.dsh-orch3-s3-REVERT-green.log`, `.dsh-orch3-s3-REVERT-analyze.log`.

## 1. Причина

Гейт A6 финального стека (промпт `gen-ru-v15` + гибридный reasoning A2 + A3)
не пройден: у **каждого** сценария G1 зафиксирована потеря двух концептов.

| Сценарий | Потерянные концепты (G1) |
|---|---|
| S0 (методичка) | S0-06, S0-08 |
| S1 (статья) | S1-01, S1-12 |
| S2 (журнал) | S2-03, S2-09 |

По правилу «нельзя ухудшать качество ради цены» прод-дефолты генерации
возвращены к baseline сессии 2. **Код A1/A2/A3 не удалён** — он остаётся
выключенным экспериментальным швом (включается явно для следующего A6/бенча).

## 2. Что возвращено к baseline

| Точка | Было (финальный стек) | Стало (baseline) |
|---|---|---|
| `lib/api/prompts/system_prompt.dart:44` `systemPromptVersion` | `'gen-ru-v15'` | `'gen-ru-v13'` |
| `lib/api/prompts/system_prompt.dart:953` алиас `systemPrompt` | `systemPromptGenRuV15` | `systemPromptGenRuV13` |
| `lib/api/generation/card_generation_service.dart:54` дефолт `systemPrompt` | `systemPromptGenRuV15` | `systemPromptGenRuV13` |
| `lib/api/generation/generation_plan_builder.dart:189` (`build`) | `systemPromptGenRuV15` | `systemPromptGenRuV13` |
| `lib/api/generation/generation_plan_builder.dart:280` (`buildPromptOnly`) | `systemPromptGenRuV15` | `systemPromptGenRuV13` |
| `lib/api/generation/generation_request_estimator.dart:78` дефолт | `systemPromptGenRuV15` | `systemPromptGenRuV13` |
| `lib/api/generation/unit_cards_generator.dart:75` `hybridReasoning` | гибрид всегда включён | `false` по умолчанию (прод-путь параметр не передаёт) |
| `lib/domain/generation/acceptance/critic_stage.dart:252` `skipDeterministicallyConfirmed` | `true` | `false` (прод-путь использует дефолт `CriticSettings`) |

Проверка: `grep systemPromptGenRuV15 lib/` даёт **только** определение
константы (`system_prompt.dart:750`); прод-дефолтов v15 в `lib/` нет.
`grep hybridReasoning lib/` — только объявление/чтение флага в
`unit_cards_generator.dart` (`:75`, `:109`, `:274`, `:278`); проводка
`generation_p_path.dart` его не передаёт.

### 2.1. Гибридный reasoning выключен по умолчанию

`UnitCardsGenerator` получил параметр конструктора `bool hybridReasoning = false`
(`:75`). При `hybridReasoning == false` (`:274`, `:278`):

* `part = min(remaining, kRoundMaxCardsPerRequest)` — квота юнита больше **не
  режется на 10** («структурный» первый запрос `kHybridStructureCards` — только
  под флагом);
* `reasoningOverride = null` в `CardsPartGenerator.generate` → в
  `GenerationRequest` не передаётся, действует режим аккаунта
  (`request.reasoningOverride ?? account.effectiveReasoning`);
* `_reasoningStartedUnits` продолжает заполняться, но на байты запроса и режим
  не влияет.

### 2.2. A3: окно/rejected-only/compact оставлены, рискованный пропуск снят

`CriticSettings.skipDeterministicallyConfirmed` теперь `false` по умолчанию
(`critic_stage.dart:252`), поэтому прод-путь отправляет критику **все** карточки,
как до A3. Сохранены без изменений:

* окно текста ±300 символов вокруг `source_excerpt` (`buildCriticWindowText`);
* компактный rejected-only ответ (`critic-v3`, отсутствие id = «принята»);
* `maxCardsPerBatch = 40`;
* сам механизм пропуска (`_canSkip`, `skippedByDeterministic`) — рабочий и
  покрыт тестами с явным `skipDeterministicallyConfirmed: true`.

## 3. Что осталось экспериментальным швом

- `systemPromptGenRuV15` и `docs/prompts/gen-ru-v15.txt` — **не удалены**;
  байтовый тест v15 и тесты его планировочного блока/JSON-контракта не
  ослаблены. `systemPromptGenRuV14` и `docs/prompts/gen-ru-v14.txt` — как были,
  артефакт S2-R1.
- Гибридный режим A2: `hybridReasoning: true` на `UnitCardsGenerator`
  включает структурный первый запрос (`providerDefault`) + доборы
  (`disabled`) + лимит 10. Тесты гибрида передают флаг явно.
- A3: пропуск детерминированных — `skipDeterministicallyConfirmed: true`
  явно (unit-тесты, `generation_p_path_critic_test` с `skipDeterministic: true`,
  бенчмарк `tool/orch3/cost_bench` через `config.skipCritic`).
- A1.4-дайджест `<already_created>` не входил в список снимаемых дефолтов
  этого задания: он по-прежнему передаётся при повторных частях квоты юнита
  (`_alreadyCreatedDigest`), правки в него не вносились.

## 4. Что НЕ трогалось

UI B1–B3, DoD-4/R8 (цена прогона в ¥ и подсказка о пиковом тарифе), R3-2
(формула `max_tokens`), `round_loop`, схема A8.4, `unitPacking` (остаётся
`null`-дефолтом после S2-REVERT), `NearDuplicateCardStage`, критерии приёмки,
схема БД, ARB/l10n.

## 5. Тесты: обновлены только прод-дефолты

| Тест | Изменение |
|---|---|
| `test/unit/api/generation/prompt_test.dart:17` | текущая версия → `gen-ru-v13` |
| `test/unit/api/generation/prompt_test.dart:537` | v14-группа: production снова v13, v14 не в прод-дефолте |
| `test/unit/api/generation/prompt_test.dart:753` | оценщик по умолчанию берёт v13 |
| `test/unit/api/generation/prompt_test.dart:774` | v15-группа: байтовый тест и planning/JSON-проверки сохранены, прод-утверждения → «v15 — артефакт» |
| `test/unit/api/generation/prompt_test.dart:959` | v15 не входит в прод-дефолт; прод — v13 |
| `test/unit/api/generation/card_generation_service_test.dart:127,145` | production-промпт по умолчанию — `systemPromptGenRuV13` (остальные проверки v13-контракта не ослаблены) |
| `test/unit/api/generation/generation_plan_builder_test.dart:232` | бюджет промпта считается по `systemPromptGenRuV13` |
| `test/unit/api/generation/generation_request_estimator_test.dart:89` | прод-оценщик → `systemPromptGenRuV13`, версия `gen-ru-v13` |
| `test/integration/generation_flow_test.dart:145` | production-запросы сравниваются с `systemPromptGenRuV13` |
| `test/guards/prompt_prefix_stability_test.dart:130` | prod-версия снова v13 |
| `test/unit/api/generation/generation_payload_bytes_test.dart` | правки не требовались: файл фиксирует промпт **явно** (`systemPromptGenRuV9`) и прод-дефолт не читает; прогнан зелёным |
| `test/unit/api/generation/unit_cards_generator_hybrid_test.dart:71` | `generatorOf(..., hybridReasoning: true)` во всех проверках гибрида; новый тест «по умолчанию hybridReasoning=false: первый запрос без reasoningOverride и limit 25» |
| `test/unit/domain/generation/acceptance/critic_stage_test.dart:630+` | skip-тесты включают `skipDeterministicallyConfirmed: true` явно; вместо «настройка выключена» — тест «настройка по умолчанию (прод-путь) выключена: все 18 карточек уходят критику» |
| `test/integration/generation_p_path_critic_test.dart:175` | комментарий: пропуск — шов, включается явно; тест с `skipDeterministic: true` сохранён, соседний тест = прод-дефолт |
| `test/live/generation_bench_live_test.dart:197` | `stageOf`: production `gen-ru-v13` → `generation`, v15 оставлен вторым, v14 — третьим |

## 6. Проверки

```
fvm dart format --output=none --set-exit-if-changed <16 затронутых файлов>
  → Formatted 16 files (0 changed)

fvm flutter analyze --no-pub
  → No issues found! (ran in 7.9s)

fvm flutter test --no-pub <11 unit/guard-файлов>
  → 00:02 +211: All tests passed!

fvm flutter test --no-pub <9 generation_p_path + DoD-4/R8 файлов>
  → 00:07 +76 ~4: All tests passed!  (4 skip — TEZO_BENCH не задан)

fvm flutter test --no-pub packed_unit_cards_generator_test unit_cards_generator_concurrency_test
  → 00:00 +8: All tests passed!
```

Запущенные целевые файлы: `prompt_test`, `card_generation_service_test`,
`generation_plan_builder_test`, `generation_request_estimator_test`,
`generation_payload_bytes_test`, `unit_cards_generator_hybrid_test`,
`cards_part_generator_wiring_test`, `http_card_critic_test`,
`critic_window_test`, `critic_stage_test`, `prompt_prefix_stability_test`,
`generation_flow_test`, `generation_p_path_test/_wiring/_critic/_injection/
_intent/_shuffle/_timing/_pack`, `deepseek_pricing_test`,
`generation_report_cost_test`, `generation_peak_tariff_hint_test`,
`generation_preview_report_test`, `packed_unit_cards_generator_test`,
`unit_cards_generator_concurrency_test`.

## 7. Риски

1. **Возврат к baseline не гарантирует +2 концепта автоматически:** v13 — тот
   же промпт, на котором снимался baseline S2, но финальный стек включал ещё
   A1/A2/A3; ожидаемый эффект — восстановление baseline-качества, а не
   улучшение относительно него.
2. **Цена растёт обратно:** v13 длиннее v15 на каждом запросе, критик снова
   проверяет все карточки (`criticSkipped` в прод-прогонах будет 0), mode
   рассуждения — режим аккаунта (`providerDefault` у DeepSeek, резерв +4 500
   токенов `max_tokens`). Это ожидаемое следствие правила «качество важнее
   цены», а не регрессия.
3. **A1.4-дайджест остаётся в прод-пути:** на повторных частях квоты юнита
   запрос содержит `<already_created>`, поэтому байты запроса отличаются от
   исторического baseline сессии 2. Если A6 покажет вклад A1 — снимать
   отдельным срезом (не входил в это задание).
4. **Шов гибрида может «протухнуть»:** `hybridReasoning: true` покрыт только
   явными тестами; прод-проводка его не передаёт, поэтому случайное включение
   не будет поймано интеграционным тестом — включать только осознанно для
   следующего A6.
5. **`skipDeterministicallyConfirmed = true`** остаётся работоспособным; при
   будущем включении сначала нужен A6: именно пропуск — часть провалившегося
   стека.
