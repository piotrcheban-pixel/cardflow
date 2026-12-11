# S3 · GEN-A12 — гибрид A1+A2: промпт `gen-ru-v15` + гибридный reasoning

**Статус:** GREEN (целевые тесты), `flutter analyze --no-pub` — 0 issues.
**Ветка:** `main @ fbbae9c0`, общее дерево ORCH3; **коммитов нет**, полный
`flutter test` не запускался (запрещено заданием).

Направление A, рычаги **A1 (гибридный промпт v15)** и **A2 (гибридный
reasoning)** — одним срезом, потому что они делят проводку запроса
(`CardsPartGenerator` → `GenerationRequest` → `CardGenerationService`).

---

## 1. A1 · Промпт `gen-ru-v15`

### 1.1. Артефакт

| | v13 | v15 |
|---|---|---|
| Файл | `docs/prompts/gen-ru-v13.txt` | `docs/prompts/gen-ru-v15.txt` (новый) |
| Символов (Dart string) | 27 926 | **19 892** |
| Байт UTF-8 | 45 543 | **33 627** |
| Строк | 269 | **195** |
| Токенов (`TokenEstimator`, 2,5 симв./ток.) | **11 171** | **7 957** |
| Экономия | — | **−3 214 ток. (−28,8 %)** |

Объём v15 удовлетворяет требованию: `< 11 171` и `≥ 6 000` (7 957).
Цель 6 500 не форсировалась: удалялись только доказанные дубли, всё остальное —
дословно v13.

Копия в docs — UTF-8 без BOM, только LF, завершающий `\n`; константа
`systemPromptGenRuV15` в коде совпадает с файлом **байт в байт** (тест).

### 1.2. Что удалено (ссылки — строки v13)

| # | Блок | Строки v13 | Обоснование |
|---|---|---|---|
| D1 | «Правило 7. Изображение обязательно у каждой карточки: image_id и image» целиком | 75–97 | поля `image_id`/`image_query` нет в схеме A8.4; схема 11 ключей объявлена ниже (v10-блок) |
| D2 | Вторая несовместимая **9-ключевая схема** ответа и требования к ней | 101–125 | оставлена одна 11-ключевая схема (v13 174 + объект `image` 197 + пример 202) |
| D3 | Второй JSON-пример (9 ключей, `image_id`) | 126–127 | оставлен один пример — 11-ключевой (v13 202) |
| D4 | Строка входа `<limit>N</limit>` и абзац «Никогда не создавай больше `<limit>` карточек…» | 8, 18 | `<limit>` в сообщение не отправляется; `<cards>` — цель (Правило 10). Семантика v13 сохранена дословно |
| D5 | Дублирующая самопроверка «САМОПРОВЕРКА ПЕРЕД ОТВЕТОМ» (9 ключей, `<limit>`, дубли image-проверок) | 129–145 | оставлена одна — «САМОПРОВЕРКА ИЗОБРАЖЕНИЙ» (11 ключей, v13 204–211) |
| D12 | Длинные пары ПЛОХО/ХОРОШО Правила 2: аксиома статики и формула фермы | 40–43 | оставлены ≤ 2 короткие пары (момент силы, митохондрия) |

Дополнительно (следствие D4): строка «Не больше ли карточек, чем `<limit>`?» и
«все девять ключей» ушли вместе с общей самопроверкой.

### 1.3. Что добавлено (A1.2)

Один новый абзац в раздел «ПЛАНИРОВАНИЕ ВЫДАЧИ» — сразу после строки про
`<already_created>` (после v13 166):

> В <already_created> перечислены front уже принятых карточек. Если твоя
> карточка проверяет тот же факт или перефразирует их вопрос — не создавай её;
> выбери другой факт.

Больше **ни одной** правки формулировок: v15 построен как v13 минус перечисленные
строки плюс этот абзац (программная реконструкция из файла v13, не ручной набор).

### 1.4. Что сохранено дословно (проверено тестами)

- раздел «ПЛАНИРОВАНИЕ ВЫДАЧИ» — все строки v13 161–170 (тест `contains` по
  каждой строке из `docs/prompts/gen-ru-v13.txt`);
- «ЦЕЛЬ КАРТОЧЕК И ПОКРЫТИЕ МАТЕРИАЛА», Правила 10–11 (включая
  `source_exhausted всегда false`, `shortfall_reason`, `<coverage>`);
- правила 8/9/12/13; LaTeX-раздел Правила 4; блоки изображений v7/v10
  (`ИЗОБРАЖЕНИЯ ИЗ PDF И СКАНОВ`, `ИЗОБРАЖЕНИЯ ОБЕИХ СТОРОН`, 11 ключей,
  объект `image` из 4 ключей, `side`);
- одна 11-ключевая схема и один JSON-пример.

### 1.5. Подключение прод-дефолта

| Точка | Файл:строка |
|---|---|
| `systemPromptVersion = 'gen-ru-v15'` | `lib/api/prompts/system_prompt.dart:38` |
| `systemPromptGenRuV15` (полный литерал, 744–939) | `lib/api/prompts/system_prompt.dart:744-939` |
| алиас `systemPrompt = systemPromptGenRuV15` (5-я точка) | `lib/api/prompts/system_prompt.dart:945` |
| `CardGenerationService.systemPrompt` | `lib/api/generation/card_generation_service.dart:54` |
| `GenerationPlanBuilder.build` | `lib/api/generation/generation_plan_builder.dart:189` |
| `GenerationPlanBuilder.buildPromptOnly` | `lib/api/generation/generation_plan_builder.dart:280` |
| `GenerationRequestEstimator.systemPrompt` | `lib/api/generation/generation_request_estimator.dart:78` |

Константа `systemPromptGenRuV13` и `docs/prompts/gen-ru-v13.txt` **не удалены**,
байтовый тест v13 не ослаблен (теперь он не проверяет прод-дефолт — прод-дефолт
проверяет группа v15).

### 1.6. `<already_created>` в доборе (A1.4)

- `lib/domain/generation/generation_request.dart` — поле `alreadyCreated` уже
  было; используется без изменений.
- `lib/api/generation/cards_part_generator.dart:146-174` — у
  `generate(...)` появились параметры `alreadyCreated` и `reasoningOverride`,
  оба пробрасываются в `GenerationRequest` (строки 173–174).
- `lib/api/generation/unit_cards_generator.dart`:
  - поля `_generatedFrontsByUnit` / `_reasoningStartedUnits` (101–107);
  - в цикле частей: `alreadyCreated: _alreadyCreatedDigest(unitId)` и
    `reasoningOverride: firstRequest ? lowEffort : disabled` (252–262);
  - после каждого ответа `_rememberFronts(...)` (265) — накапливает front-ы
    **своего** юнита между частями и волнами (генератор живёт весь прогон);
  - `_alreadyCreatedDigest` (306) и `_rememberFronts` (322) — дайджест
    собирается доменным `buildPromptContextBlocks` (`coverage_prompt.dart`):
    строки `- <front>`, front ≤ 80 символов, максимум 80
    (`kAlreadyCreatedMaxFronts`/`kAlreadyCreatedFrontLimit`), общий бюджет
    1 200 ток. с `<coverage>`;
  - пустой список → `null` → блок не выводится, байты промпта прежние.

Тест: второй запрос юнита несёт `<already_created>` с front первой карточки и
**не** содержит front-ов чужого юнита (в т.ч. через production-сборщик
`buildGenerationUserContent`); первая волна — `alreadyCreated == null`.

---

## 2. A2 · Гибридный reasoning

### 2.1. Enum и адаптер

- `lib/domain/generation/reasoning_mode.dart:26` — `lowEffort('low')`;
  геттер `isLowEffort` (37). `fromWire`/`wireName` работают автоматически.
- `lib/api/providers/openai_compatible_adapter.dart:109-117`:
  - `lowEffort` → `thinking: {"type":"enabled"}` + `reasoning_effort: "low"`;
  - `disabled` → `thinking: {"type":"disabled"}` (как раньше);
  - `providerDefault` → ни одного поля.
  Нативные адаптеры значение игнорируют (поле `thinking` пишет только этот
  адаптер — guard-тест).

### 2.2. Проводка запроса

- `lib/domain/generation/generation_request.dart:55,127` — nullable
  `reasoningOverride`; `null` — режим аккаунта.
- `lib/api/generation/card_generation_service.dart:244` —
  `reasoning: request.reasoningOverride ?? account.effectiveReasoning`.
- `lib/api/generation/cards_part_generator.dart:146-174` — параметр
  проброшен в `GenerationRequest`.
- `lib/api/generation/unit_cards_generator.dart:252-262` — первый запрос юнита
  `lowEffort`, все последующие части/доборы того же юнита `disabled`; флаг
  хранится по `unitId` (`_reasoningStartedUnits`). `PackedUnitCardsGenerator`
  не трогали (упаковка выключена, `unitPacking == null`).

### 2.3. Служебные вызовы

| Вызов | Файл:строка | Было | Стало |
|---|---|---|---|
| Семантический критик | `lib/api/generation/http_card_critic.dart:128` | `account.effectiveReasoning` | `ReasoningMode.disabled` |
| Роутер пожеланий | `lib/api/generation/http_intent_resolver.dart:156` | `account.effectiveReasoning` | `ReasoningMode.disabled` |
| Классификатор картинок | `lib/api/generation/http_image_strategy_classifier.dart:121` | `account.effectiveReasoning` | `ReasoningMode.disabled` |

У критика уже был `temperature: 0` (строка 124) — оставлен, тест фиксирует и
`disabled`, и `temperature 0`. Каталог провайдеров (`provider_preset.dart`) **не
менялся**; v3-порт (`cards_batch_port.dart`) не трогался.

### 2.4. Guard

`test/guards/reasoning_wiring_test.dart` обновлён под гибрид: генерация обязана
содержать `request.reasoningOverride ?? account.effectiveReasoning`, критик/
классификатор/роутер — `reasoning: ReasoningMode.disabled`; v3-порт — прежний
`account.effectiveReasoning`. Второй guard (поле `thinking` только в
OpenAI-совместимом адаптере) не менялся.

---

## 3. Тесты (RED → GREEN)

### 3.1. RED

1. **RED-1** (`.dsh-orch3-s3-A12-red1.log`): тесты написаны раньше кода —
   компиляция падает на отсутствующих `systemPromptGenRuV15`,
   `ReasoningMode.lowEffort`, `reasoningOverride`, параметрах
   `CardsPartGenerator.generate` (4 файла не загрузились).
2. **RED-2** (`.dsh-orch3-s3-A12-red.log`): после минимальных стабов
   (enum/поле/константа-заглушка) — **+159 −18** assertion-level падений:
   - `Expected: 'gen-ru-v15' / Actual: 'gen-ru-v13'`;
   - `Expected: a value less than <11171> / Actual: <11171>` (объём v15);
   - `Expected: not contains 'Правило 7. Изображение обязательно...'`;
   - `Expected: {'type':'enabled'} / Actual: <null>` (адаптер lowEffort);
   - `Expected: ReasoningMode(low/disabled) / Actual: <null>` (wiring);
   - guard: «не прокинут режим рассуждения» для 4 точек.

### 3.2. GREEN

| Лог | Что | Результат |
|---|---|---|
| `.dsh-orch3-s3-A12-green.log` | финальный целевой прогон (24 файла: prompt v15, unit_cards_generator×2, cards_part_generator×2, адаптеры, критика/роутер/классификатор, generation_p_path (5), generation_flow, prompt_prefix, reasoning guard, plan builder/estimator/payload_bytes, coverage_prompt, provider_account, packed) | **+282 All tests passed!** |
| `.dsh-orch3-s3-A12-green1.log` | ядро A1+A2 (prompt, адаптер, сервис, критика) | +177 passed |
| `.dsh-orch3-s3-A12-green2.log` | P-путь + окружение | +68 passed |
| `.dsh-orch3-s3-A12-green3.log` | упаковка/аккаунты/батч-порт | +57 passed |
| `.dsh-orch3-s3-A12-analyze.log` | `fvm flutter analyze --no-pub` | **No issues found!** |

Форматирование: `fvm dart format` по 25 изменённым файлам (5 переформатировано).
Полный `flutter test` не запускался по указанию задания.

Новые тесты:

- `test/unit/api/generation/prompt_test.dart:767-963` — группа v15: байтовое
  равенство docs/runtime + BOM/LF, версия/алиас, объём (`< 11171`, `≥ 6000`,
  baseline v13 = 11 171), дословный planning-блок (строки 161–170 v13 + новый
  абзац), одна 11-ключевая схема, отсутствие D-блоков, сохранность широких
  блоков/LaTeX, прод-дефолт оценщика.
- `test/unit/api/generation/unit_cards_generator_hybrid_test.dart:99,129,212` —
  lowEffort→disabled, `<already_created>` второго запроса без чужих, предел
  80 строк × 80 символов.
- `test/unit/api/generation/cards_part_generator_wiring_test.dart` — оба
  параметра доходят до `GenerationRequest`, без них — `null`.
- `openai_compatible_adapter_test.dart:124` — lowEffort/disabled/default тела.
- `card_generation_service_test.dart:1534,1559,1591` — override перекрывает
  аккаунт, без override — `effectiveReasoning`, `<already_created>` в
  пользовательском сообщении.
- `http_card_critic_test.dart:133`, `http_intent_resolver_test.dart:243`,
  `http_image_strategy_classifier_test.dart:225` — служебные вызовы с
  `thinking.disabled` (у критика ещё `temperature 0`).

Обновлены существующие прод-дефолтные проверки: `prompt_test` (v5-группа,
v13-группа, v14-группа), `prompt_prefix_stability_test`,
`generation_plan_builder_test`, `generation_request_estimator_test`,
`card_generation_service_test`, `generation_flow_test`,
`reasoning_wiring_test`.

---

## 4. Риски и ограничения

1. **Качество v15 не проверено гейтом A6.** Экономия 3 214 ток. достигнута
   только удалением дублей; широкие блоки сохранены, но окончательный вердикт —
   слепой A6 на реальных карточках (как для v14). Это главный риск среза.
2. **Гибридный reasoning меняет режим первого прохода.** Baseline A6 шёл с
   `providerDefault` (`high`); теперь первый запрос юнита — `lowEffort`
   (`thinking.enabled` + `reasoning_effort: low`). Для DeepSeek это новый
   контракт; для нативных протоколов (OpenAI/Gemini/Anthropic) поле
   игнорируется — там поведение прежнее. Нужен живой прогон/цена и A6.
3. **Резерв `max_tokens` не зависит от override.** `CardsPartGenerator.
   maxOutputTokensFor` по-прежнему смотрит на `account.effectiveReasoning`
   (R3-2 не переписывался): при `disabled`-доборах в лимите остаётся резерв
   4 500 ток. `max_tokens` не тарифицируется, поэтому это запас, а не расход;
   формула R3-2 сознательно не тронута.
4. **Дайджест — по сгенерированным, а не по принятым карточкам.** Генератор не
   видит приёмку P5: в `<already_created>` попадают front-ы ответа модели,
   включая позже отклонённые. Формулировка промпта говорит «уже принятых» —
   семантика чуть шире; дубли строк и бюджет 1 200 ток. ограничивают размер.
5. **Упаковка юнитов (не включена) не покрыта.** `PackedUnitCardsGenerator`
   создаёт новый `UnitCardsGenerator` на одиночный юнит, поэтому между его
   вызовами ни дайджест, ни `lowEffort` не сохраняются. Прод-дефолт —
   `unitPacking: null` (A6), задание запрещало трогать упаковку.
6. **В v15 сохранены внутренние противоречия v13, которые нельзя было
   переписывать.** Планирование (v13 167) и Правило 8 (v13 228) всё ещё
   говорят «поставь `source_exhausted: true`», а Правило 10 ниже отменяет это
   («всегда false»). Планирование/Правило 8 по заданию — дословно, поэтому
   оставлены; действующей считается поздняя семантика v13. Аналогично
   PDF-блок v7 упоминает `image_id`, хотя 11-ключевая схема поля не имеет.
7. **Заголовок «Количество и язык»** остался без правила количества (удалён
   только противоречащий абзац). Переименование = переписывание формулировок,
   запрещено; правило количества живёт в Правиле 10.
8. **`Выведи только JSON.`** ушло вместе с общей самопроверкой; требование
   JSON-only осталось в РОЛИ и во вступлении «ФОРМАТ ВЫВОДА».

---

## 5. Файлы (наши правки; номера строк — текущие)

**Промпт/дефолты:** `docs/prompts/gen-ru-v15.txt` (новый, 195 строк),
`lib/api/prompts/system_prompt.dart` (38, 744–939, 945),
`lib/api/generation/card_generation_service.dart` (54, 244),
`lib/api/generation/generation_plan_builder.dart` (189, 280),
`lib/api/generation/generation_request_estimator.dart` (78).

**Проводка A1.4/A2:** `lib/domain/generation/reasoning_mode.dart` (26, 37),
`lib/domain/generation/generation_request.dart` (55, 127),
`lib/api/providers/openai_compatible_adapter.dart` (109–117),
`lib/api/generation/cards_part_generator.dart` (146–174),
`lib/api/generation/unit_cards_generator.dart` (100–107, 252–265, 306–331),
`lib/api/generation/http_card_critic.dart` (128),
`lib/api/generation/http_intent_resolver.dart` (156),
`lib/api/generation/http_image_strategy_classifier.dart` (121).

**Тесты:** `prompt_test.dart` (767–963 + обновлённые прод-дефолты),
`unit_cards_generator_hybrid_test.dart` (новый),
`cards_part_generator_wiring_test.dart` (новый),
`openai_compatible_adapter_test.dart` (124),
`card_generation_service_test.dart` (1534, 1559, 1591 + v15-дефолт),
`http_card_critic_test.dart` (133),
`http_intent_resolver_test.dart` (243),
`http_image_strategy_classifier_test.dart` (225),
`test/guards/reasoning_wiring_test.dart` (34),
`test/guards/prompt_prefix_stability_test.dart`,
`generation_plan_builder_test.dart`, `generation_request_estimator_test.dart`,
`test/integration/generation_flow_test.dart`.
