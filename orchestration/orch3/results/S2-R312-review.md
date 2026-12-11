# S2-R312 — ревью среза R3-1 + R3-2 (ReasoningMode / max_tokens)

Reviewer, ORCH3 сессия 2. Дата: 2026-12-10. HEAD `fbbae9c0` (main), дерево общее (незакоммиченные
правки других сессий не в счёте этого ревью). Код/тесты только читались, `flutter test/analyze`
не запускались (live-стенд).

Разбор: `orchestration/orch3/results/S2-R312.md`; логи `.dsh-orch3-s2-R312-{red,green,analyze}.log`.

## Вердикт

**approve-with-minor.** Блокирующих дефектов в R3-1/R3-2 нет: прод-дефолт `disabled` для
существующих аккаунтов, изоляция поля `thinking` в OpenAI-совместимом адаптере, нижняя/верхняя
границы `max_tokens`, ретрай без прыжка на 32768 мимо лимита и разбор `reasoningTokens` — в коде
есть и покрыты тестами, RED/GREEN/analyze подтверждены логами. Замечания — краевые
(ретрай-без-прироста, слабость guard-теста, latent-потеря явного `reasoning` при
`withAutomaticCapabilities`, нет теста на агрегацию `reasoningTokens`) и точность отчёта.

## Что проверено и чем подтверждено

### Логи (сверены по файлам, не по утверждению отчёта)

* RED: `.dsh-orch3-s2-R312-red.log` — `+131 -20: Some tests failed.`, ровно **20** строк `[E]`,
  **ни одной** ошибки компиляции/загрузки (`Error:`/`Compilation`/`Failed to load` — 0 вхождений).
  Ключевые `Expected/Actual` совпадают с отчётом: `ReasoningMode(disabled)` /
  `ReasoningMode(provider_default)` (аккаунт без поля), `{'type': 'disabled'}` / `<null>`
  (тело), `Expected: <8012> Actual: <8192>`, `Expected: ≤32768 Actual: <142048>`,
  `Expected: <1443> Actual: <null>` (reasoning_tokens).
* GREEN: `.dsh-orch3-s2-R312-green.log` — `+1831: All tests passed!`; в прогоне есть все 9 тестов
  `cards_part_generator_max_tokens_test` и оба guard-теста `reasoning_wiring_test`.
* analyze: `.dsh-orch3-s2-R312-analyze.log` — `No issues found!`.
* В RED два теста формулы (`лимит аккаунта ограничивает сверху` и `нет лимита аккаунта…`)
  в GREEN объединены в один; утверждения сохранены и усилены (`maxOutputTokensFor(200) == 8192`
  и `== 32768`) — ослаблением не является. `reasoning_reserve_test` изменён только в константе
  `expectedReserve` 2048 → 4500, структура проверок прежняя.

### R3-1 (reasoning)

* Каталог: `deepseek-flash`/`deepseek-v4-pro` → `ReasoningMode.disabled`
  (`lib/domain/generation/provider_preset.dart:153,161`), остальные модели — `providerDefault`.
* Прод-дефолт существующих аккаунтов: `effectiveReasoning = reasoning ?? preset?.modelById(modelId)?.reasoningMode ?? providerDefault`
  (`lib/domain/generation/provider_account.dart:164-167`); JSON без поля `reasoning` →
  `reasoning == null` → режим каталога. Миграция JSON не требуется, `ProviderAccounts.version` не менялся.
  Проверено тестом прод-сервиса (`test/unit/api/generation/card_generation_service_test.dart:1421-1468`):
  аккаунт, собранный из JSON без `reasoning`, доходит до `buildRequest` как `disabled`.
  Legacy-миграция (`drift_provider_accounts_store.dart:128-143`) заполняет `preset_id` по base_url —
  цепочка замыкается.
* Изоляция поля: `body['thinking']` пишет только `openai_compatible_adapter.dart:109-111`;
  `OpenAiAdapter`/`GeminiAdapter`/`AnthropicAdapter` параметр принимают и не читают
  (`openai_adapter.dart:48`, `gemini_adapter.dart:53`, `anthropic_adapter.dart:52`);
  тело при `providerDefault` поля не содержит, на нижних ступенях ADR-021 поле сохраняется
  (`test/unit/api/providers/openai_compatible_adapter_test.dart:100-120`).
* Проводка: 5 прод-вызовов передают `account.effectiveReasoning` — `card_generation_service.dart:244`
  (через `_postWithFallbacks`/`_postAndParse`, т.е. во всех трёх ступенях),
  `http_card_critic.dart:126`, `http_image_strategy_classifier.dart:118`, `http_intent_resolver.dart:153`,
  `cards_batch_port.dart:122`. Обе ветки `cards_batch_port` (dormant v3) и все ступени лестницы — с полем.
* `TokenUsage.reasoningTokens`: nullable, в `==`/`hashCode`/`toString`
  (`generation_result.dart:17,48,59,68,75`), разбор
  `usage.completion_tokens_details.reasoning_tokens` + fallback `usage.reasoning_tokens`
  (`provider_json.dart:52-58`) в обоих OpenAI-адаптерах; тесты на вложенный/плоский/отсутствующий
  (`openai_compatible_adapter_test.dart:340-387`, `provider_adapters_test.dart:150-168`).
* Агрегация: `cards_part_generator.addUsage` (`:245-264`), `cards_batch_engine._addUsage` (`:473-489`),
  `replenish_stage._addUsage` (`:1241-1256`), `understanding_service` (`:386-402`) — поле складывается
  по тому же правилу, что и остальные счётчики.

### R3-2 (max_tokens, ретрай)

* Формула `clamp(ceil(N·tpc·1,2) + 512 + reasoningFloor, 1024, лимит аккаунта)`
  (`cards_part_generator.dart:203-216`); `reasoningFloor = 4500` только при `effectiveReasoning != disabled`
  (`:207-209`), целочисленный `ceil` (`(N·tpc·12+9)~/10`), нижняя граница не выше верхней (`:214`).
  Значения N=1→1024, 2→1112, 3→1412, 5→2012, 25→8012 — совпадают с планом §4.2 и тестом.
* Верхняя граница — `min(account.maxOutputTokens, 32768)` (`_upperOutputTokens`, `:233-239`):
  `max_tokens` не может превысить лимит аккаунта; при отсутствии лимита — потолок 32768.
  Проверено на аккаунте с лимитом 8192: N=25 → 8012, N=200 → 8192.
* Ретрай: ровно один (`retried`, `:187-191`), эскалация `min(max(cur·2, 2048), лимит аккаунта, 32768)`
  (`retryOutputTokensFor`, `:223-230`) — прыжка сразу на 32768 нет; тест «один повтор, ×2 и не выше
  лимита аккаунта» это фиксирует (при лимите 4096 второй запрос 2048, а не 32768).
* Константы исполнителя согласованы с планом: `kRoundDefaultOutputTokensPerCard=250`,
  `250×1,2 = 300 = GenerationPlanningConfig.tokensPerCard` (тест `константы согласованы с планом`;
  `kRoundReasoningFloorTokens == reasoningReserveTokens`). `reasoningReserveTokens` 2048 → 4500
  (`generation_planning_config.dart:28`), применяется только при `isReasoningModel` (`:205-208,1311`).

### Контракты и запреты

* Схема A8.4 (`card_json_schema.dart`, `provider_schema.dart`) не менялась: `source_unit_id` не
  добавлялся, `source_excerpt` не трогали, канон ответа прежний — срез его не касается.
* Provenance/GH-02: `provenance_stage.dart` и логика причины недобора в `generation_p_path.dart`
  этим срезом не затронуты (их правки в общем дереве — других сессий).
* Секреты/логи: новых логов тел/заголовков нет; `thinking` и `reasoning_tokens` секретами не
  являются; `ProviderAccount.toString` поле `reasoning` не печатает; `TokenUsage.toString` —
  только числа. Утечек ключей не найдено.
* «Нет мёртвых кнопок»: UI-переключателя нет, значение задаёт каталог; поле `reasoning` в JSON
  nullable и читается, но не является мёртвым (из него строится `effectiveReasoning`).
* Мёртвого кода в срезе нет: `kRoundMinOutputTokens`, `kRoundMinRetryOutputTokens`,
  `kRoundReasoningFloorTokens`, `ReasoningMode.fromWire/isDisabled/wireName` используются
  (grep по `lib/`).

## Замечания

### 1. minor — ретрай без прироста: дубль-запрос при лимите аккаунта ≤ текущего `max_tokens`

`lib/api/generation/cards_part_generator.dart:187-192,223-230`. Если `retryOutputTokensFor(current)`
возвращает то же значение (аккаунт с `maxOutputTokens=4096`, N=25: первый запрос 4096, повтор
`min(max(8192,2048),4096)=4096`), уходит **идентичный** запрос, снова обрывается, и часть падает.
Старый код в этой ситуации повтора не делал (условие `maxOutputTokens < kRoundRetryOutputTokens`).
Стоимость — один лишний вызов на инцидент; теста на «ретрай без прироста» нет. Минимум:
`if (next <= maxOutputTokens) rethrow;` перед повторной отправкой.

### 2. minor — guard-тест заявляет «каждый прод-вызов», но проверяет фиксированный список из 5 файлов

`test/guards/reasoning_wiring_test.dart:17-42`. Список `prodCallSites` не пополняется автоматически:
новый прод-вызов `buildRequest` пройдёт мимо, а существующий `api_key_verifier.dart:80`
(реально подключён через `apiKeyVerifierProvider`, `app_providers.dart:295`) в списке отсутствует
и `reasoning` не передаёт; `http_knowledge_map_caller.dart:134` (dormant) тоже не отмечен как
осознанное исключение. Предложение: сканировать все файлы с `adapter.buildRequest(`, требовать
`reasoning:` и держать явный allowlist с комментарием — тогда имя теста будет правдой.

### 3. minor — явный `reasoning` теряется в двух реальных путях записи каталожного аккаунта

`lib/domain/generation/provider_account.dart:260-263`: `withAutomaticCapabilities()` для каталожного
аккаунта делает `ProviderAccount.fromPreset(...)`, и `reasoning` обнуляется (при этом
`visionConfigured` сохраняется намеренно, `:275-276`). То же в диалоге редактирования:
`lib/ui/settings/provider_account_dialogs.dart:207-211` пересоздаёт аккаунт из пресета.
Тест проверяет только custom-ветку (`provider_account_test.dart:568-585`). Сейчас недостижимо из UI
(переключателя нет, правило «нет мёртвых кнопок» соблюдено), но поле заявлено как хранимый явный
выбор пользователя — либо сохранять его в этих путях, либо зафиксировать в доке/тесте, что
«автоматические характеристики = значения каталога, явный выбор сбрасывается».

### 4. minor — агрегация `reasoningTokens` не покрыта тестом

`cards_part_generator.dart:245-264`, `cards_batch_engine.dart:473-489`,
`replenish_stage.dart:1241-1256`, `understanding_service.dart:386-402`. Тесты доказывают только
разбор `usage` в адаптерах; ни один тест не проверяет сумму (и правило «любое неизвестное
слагаемое делает сумму неизвестной»). Требование «reasoningTokens читается и агрегируется»
подтверждено для чтения, для суммы — только чтением кода: рефакторинг `_addNullable`/`sum` может
молча потерять поле. Достаточно одного unit-теста на `CardsPartGenerator.addUsage` и один на
накопитель `cards_batch_engine`.

### 5. minor — отчёт: интеграционный прогон без лога

`orchestration/orch3/results/S2-R312.md:146-151`: «`+11: All tests passed!`» для
`test/integration/generation_flow_test.dart` + `generation_p_path_test.dart` не подтверждён ни одним
логом в дереве (есть только red/green/analyze). Либо приложить лог, либо пометить утверждение как
непроверенное в этом срезе.

### 6. low — отчёт: «knowledge map caller продолжает платить» неточно (мёртвый код в прод-проводке)

`S2-R312.md:217`. `HttpKnowledgeMapCaller`/`UnderstandingService` не конструируются в `lib/`
(только тесты), understanding/v3-путь в прод не подключён — «платит» он только если его включат.
Прод-вызов без `reasoning` — фактически один: `api_key_verifier` (крошечный запрос без
`max_tokens`). Оценку «средний по деньгам» стоит скорректировать, иначе следующий срез
запланирует работу над мёртвым кодом; а вот `api_key_verifier` действительно стоит включить
в следующий срез (и в guard-список).

### 7. info — живого доказательства именно прод-пути нет (частично признано отчётом)

Факт «DeepSeek принимает `thinking`, `reasoning_tokens = 0`» подтверждён на диске только
bench-патчем **до** реализации: `orchestration/orch3/quality/probe_think_off/bio/summary.json`
(patch `{"*":{"thinking":{"type":"disabled"}}}`, accepted 5/5, `reasoning_tokens: 0`) и
`s2_r3_thinking_off/fixture5` (50/50, `cost_cny 0.1111`). Попытка production-smoke после GREEN
(16:38, `.dsh-orch3-live-r312-prod-smoke.log`) упала на загрузке bench-теста
(`Unexpected end of input`, `jsonDecode`) и в отчёте не упомянута. Отчёт честно пишет «живой прогон
не запускался», поэтому это не ложное утверждение, но звено «прод-код реально шлёт `thinking`»
держится на unit-тестах + статическом guard; для среза «прод-дефолт за деньги» желателен один
live-smoke новой проводкой.

### 8. low — «согласованы» в §5.1 отчёта верно только для `disabled`: исполнитель может просить больше плана

`S2-R312.md:167-179` (п.1 «Отклонений») утверждает, что планировщик остаётся консервативнее
исполнителя. В коде верхняя граница `max_tokens` берётся только из `account.maxOutputTokens`
(`cards_part_generator.dart:233-239`), а у аккаунтов из пресета это поле пустое (у Anthropic/Gemini
лимит известен лишь профилю модели/`resolveModelCapabilities`: `model_profile.dart:158-194`).
Пример: Anthropic, 22 карточки в батче (`OutputBatchPlanner.cardsPerBatch` от бюджета 8192 =
`floor((8192·0,85−200)/300) = 22`) → `300·22 + 512 + 4500 = 11612 > 8192` — нативный адаптер
получит 400 (`max_tokens` выше лимита модели), лестницы ADR-021 у него нет. Это **не регрессия
R3-2** (старая формула давала 17 448 — хуже), а остаточная дыра: резерв 4500 включается по
принципу «не disabled», а не «модель точно рассуждает». Для DeepSeek (прод-путь) всё в порядке:
N=25 → 8012 < 8192. Предложение: либо гейтить floor по протоколу/`isReasoningModel`, либо
пробрасывать в исполнитель разрешённый `maxOutputTokens` из возможностей модели (и клампить в
`CardGenerationService`).

### 9. low — `effectiveReasoning` для аккаунта DeepSeek с моделью вне каталога

`provider_account.dart:164-167` опирается на `preset?.modelById(modelId)`. Аккаунт с
`preset_id: deepseek` и моделью, которой нет в каталоге (возможно при миграции legacy
`generation.openai_compatible` — `drift_provider_accounts_store.dart:130-143` сохраняет `presetId`
по base_url, а `modelId` — произвольный), получает `providerDefault` и продолжает платить за
рассуждение. Это осознанный fallback (незнакомому серверу не шлём чужое поле), но формулировка
«существующие аккаунты → disabled» верна только для каталожных id моделей; стоит зафиксировать
ограничение в отчёте/тесте.

## Остаточные риски (приняты, не блокируют)

* `reasoningReserveTokens=4500` в плане гейтится `limits.isReasoningModel`, а исполнитель — по
  `effectiveReasoning`; при появлении `is_reasoning_model` у DeepSeek план будет резервировать
  впустую. Отчёт отметил (medium), кода не касается.
* Лестница ADR-021 не умеет снимать `thinking`; для не-DeepSeek серверов поле и не отправляется
  (у них нет `reasoningMode` в каталоге), риск — на будущий UI.
* `reasoningFloor=4500` — намеренное повышение для reasoning-аккаунтов: при N≤7 `max_tokens`
  теперь выше прежней формулы (`300N+5012` против `700N+2048`, N=1 → 5312 против 2748). Это не
  регрессия, а исправление: старые 2748 не вмещали p99 рассуждения 3568 (10,3 % обрывов), а
  `max_tokens` не тарифицируется. Для `disabled` (прод DeepSeek) значение всегда меньше прежнего:
  `300N+512 < 700N+2048`. Побочный эффект «не рассуждающим» native-аккаунтам floor не нужен —
  см. п.8.

## Итог

Срез принимается с мелкими замечаниями: исправить п.1–2 (дешёвые и повышают надёжность), добить
тест агрегации (п.4), поправить факты/логи в отчёте (п.5–6), закрыть live-smoke прод-пути (п.7) и
учесть остаточную несогласованность резерва с планом у native-аккаунтов (п.8, вне прод-пути
DeepSeek). `lib/`, `test/`, `docs/`, `tool/` не изменялись.
