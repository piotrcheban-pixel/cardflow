# Generation baseline: фактический путь, квоты и замер

**Снимок:** 2026-11-30, `HEAD = 0c9c1db` (ветка `main`). В коде уже есть P3
(`gen-ru-v13`, target-семантика, `CoverageState`, назначение `section_id`) и P4
(`lib/domain/generation/acceptance/`, цикл раундов и приёмка). P4 **не подключён**
к `GenerationPipeline` (это отдельно зафиксировано в `journal/STATE.md`, P4:
«P4 не подключался к `GenerationPipeline`; старый `ReplenishStage` не менялся»).

**Границы работы.** `lib/` и существующие файлы `test/` не изменялись. Созданы
только: `test/integration/generation_baseline_test.dart`,
`test/fixtures/documents/lab_works_extract.txt`,
`test/fixtures/generation/labeled_ru_cards.json` (не коммитится),
`docs/analysis/generation-baseline.md`, `docs/analysis/corpus-provenance.md`.
Корпус карточек не коммитится до подтверждения очистки владельцем.

**Метод.** Чтение production-кода по цепочке от экрана до импорта; offline-замер
на fake-провайдере; read-only запросы к БД владельца. Все числа ниже —
фактический вывод теста, а не оценка.

---

## 1. Фактический путь

### 1.1. Экран генерации

| Шаг | Файл · класс · метод | Что делает |
|---|---|---|
| 1.1.1 | `lib/ui/generation/generation_screen.dart` · `GenerationScreen._currentPlanPreview` (стр. 390) | Строит **тот же** план, что и production: `GenerationRunRequest` → `buildRunPlan` (стр. 411). Кэширует по входам. |
| 1.1.2 | `lib/ui/generation/generation_screen.dart` · `GenerationScreen._generate` (стр. 686) | Проверяет входы, невалидный план (стр. 752–761), собирает `GenerationRunRequest` и берёт `GenerationRunner` из `generationRunnerProvider` (стр. 775). |
| 1.1.3 | `lib/ui/generation/generation_screen.dart` · `_generate` (стр. 786) | `await runner.run(...)` — единственная точка запуска production-конвейера. |
| 1.1.4 | `lib/ui/state/app_providers.dart` · `generationRunnerProvider` (стр. 479) | Создаёт `GenerationPipeline`; путь выбирает `generationPathDecisionProvider` (стр. 507). |
| 1.1.5 | `lib/ui/generation/generation_screen.dart` · `_openPreview` (стр. 933) | Открывает `GenerationPreviewScreen` (стр. 941); импорт — уже в предпросмотре. |

### 1.2. Выбор пути (legacy / v3)

`lib/domain/generation/generation_path.dart`:

- `kGenerationPathV3MinUnits = null` (стр. 62);
- `selectGenerationPath` (стр. 104–116): при режиме `auto` и `thresholdUnits == null`
  всегда `GenerationPath.legacy`; `AppSettings` по умолчанию — `auto`
  (`lib/domain/settings/app_settings.dart:72`);
- production-провайдер создаёт `GenerationPipeline` с `pipelineV3:
  path.path == GenerationPath.v3` (`app_providers.dart:495`) и `v3Path:
  generationV3PathProvider` (стр. 497).

Факт: без ручного переключения на `v3` фактический путь — **legacy**
`GenerationPipeline._process`, а не `GenerationV3PathRunner`.

### 1.3. Построение плана

| Шаг | Файл · класс · метод | Что делает |
|---|---|---|
| 1.3.1 | `lib/api/generation/generation_plan_entry.dart` · `buildRunPlan` (стр. 60) | Единая точка: `scopeDocumentsForRun` (стр. 44–48), проверка `wishesScopeNotFound` (стр. 104–113), выбор `buildPromptOnly`/`build` (стр. 115–133). |
| 1.3.2 | `lib/api/generation/generation_plan_builder.dart` · `GenerationPlanBuilder.build` (стр. 148) | Считает фиксированную обвязку и зовёт `planner.plan(... requestedCards: requestedCards ?? requestedCardCount(wishes))` (стр. 194–204). |
| 1.3.3 | `lib/domain/generation/generation_chunk_planner.dart` · `GenerationChunkPlanner.plan` (стр. 173) | `CardAllocator` (стр. 402–410), `OutputBatchPlanner` (стр. 431–438), сборка `PlannedChunk` с `limit` (стр. 556–577). |
| 1.3.4 | `lib/api/generation/generation_pipeline.dart` · `GenerationPipeline._buildPlan` (стр. 490) | Тот же `buildRunPlan`; `null` → `GenerationErrorCode.noMaterials`. |
| 1.3.5 | `lib/api/generation/generation_pipeline.dart` · `GenerationPipeline.run` (стр. 322) | Первый запрос только после `_buildPlan` и проверки `plan.validity` (стр. 409–418). |

### 1.4. Вызов модели

| Шаг | Файл · класс · метод | Что делает |
|---|---|---|
| 1.4.1 | `lib/api/generation/generation_pipeline.dart` · `_process` (стр. 824) | Для каждого `PlannedChunk` собирает `GenerationRequest` с `limit: chunk.limit` (стр. 989–1009) и зовёт `caller.generate`. |
| 1.4.2 | `lib/api/generation/card_generation_service.dart` · `CardGenerationService.generate` (стр. 126) | Аккаунт → адаптер (стр. 138), ключ из `ApiKeyStore` (стр. 140), `buildGenerationUserContent(limit: request.limit)` (стр. 190–203). |
| 1.4.3 | `lib/api/generation/card_generation_service.dart` · `_postWithFallbacks` (стр. 323) | Лестница strict/tolerant для OpenAI-совместимых: `strict+max_tokens` → без схемы+`max_tokens` → без схемы и `max_tokens` (стр. 335–340); до трёх запросов, только на `badRequest` (стр. 357–361). |
| 1.4.4 | `lib/api/generation/card_generation_service.dart` · `_adapterFor` (стр. 618) | Выбирает адаптер по `GenerationProvider`. |
| 1.4.5 | `lib/api/providers/openai_adapter.dart` · `OpenAiAdapter.buildRequest` (стр. 35) / `parseResponse` (стр. 93) | Собирает `messages` + strict `response_format`; проверяет `refusal`, пустой `content`, `finish_reason == "length"` (стр. 108–138). |
| 1.4.6 | `lib/api/http/generation_http_client.dart` · `GenerationTransport` (стр. 17) | Фактический HTTP; production — `GenerationHttpClient` (стр. 30) с retry и redaction. |

### 1.5. Локальная валидация ответа

| Шаг | Файл · класс · метод | Что делает |
|---|---|---|
| 1.5.1 | `lib/api/generation/cards_json_extractor.dart` · `decode`/`salvageCards` | Разбор текста ответа; при `truncated` спасает полностью закрытые карточки (`card_generation_service.dart:241–258`). |
| 1.5.2 | `lib/api/generation/card_response_schema.dart` · `splitValid` (стр. 71) | Поштучная проверка канонической схемы A8.4; `rootInvalid` — ошибка фрагмента, `rejectedCards` — отдельные карточки. |
| 1.5.3 | `lib/api/generation/card_content_validator.dart` · `validateResponseWithRejects` (стр. 120) | Контентные проверки; структурно непригодная запись → `rejectedCards` (стр. 137–153). |
| 1.5.4 | `lib/api/generation/card_generation_service.dart` · `generate` (стр. 270–292) | `splitValid` + `validateResponseWithRejects`; результат — `GenerationResult` с `rejectedCards`. |

### 1.6. Приёмка в пайплайне

| Шаг | Файл · класс · метод | Что делает |
|---|---|---|
| 1.6.1 | `lib/api/generation/generation_pipeline.dart` · `_process` (стр. 824) | Итерирует очередь `_QueueItem`; после каждой партии обновляет прогресс. |
| 1.6.2 | `...` · `_assignMissingSections` (стр. 2639) | Проставляет `section_id` карточкам, где модель его не указала (v13). Вызов — стр. 1207. |
| 1.6.3 | `...` · `detectCardTrivia` (стр. 1221) | Отбрасывает служебные карточки; `triviaDropped++`, слот не занимает. |
| 1.6.4 | `...` · `_acceptCard` (стр. 2458) | Точный дубль по `content_hash`; почти-дубль по триграммам `front` ≥ 0.85. |
| 1.6.5 | `...` · `_withCardImages` (стр. 2158), `_searchCardImage` (стр. 2247) | Разрешение изображений; best effort, ошибка не отменяет карточку. |
| 1.6.6 | `...` · `targetReached`/`CompletionVerdict` (стр. 1473–1504) | Итоговый статус и вердикт считаются **после** цикла, а не управляют им. |

### 1.7. Предпросмотр и импорт

`lib/ui/generation/generation_preview_screen.dart`:

- `GenerationPreviewScreen` (стр. 45) показывает `result.cards`;
- `_import` (стр. 327) фильтрует невалидные `CardDraft` и вызывает
  `generationCardStoreProvider.importGeneratedCards` (стр. 363);
- только здесь карточки впервые пишутся в колоду и `media` (см. п. 2е).

---

## 2. Ответы по коду

### а) Как вычисляется число карточек на фрагмент и кто отвечает за итоговую сумму

**Заказ.** `buildRunPlan`:

```dart
final int? requested =
    request.requestedCards ?? requestedCardCount(request.wishes);
```

(`generation_plan_entry.dart:70–71`)

`GenerationPlanBuilder.build` передаёт это число планировщику:

```dart
requestedCards: requestedCards ?? requestedCardCount(wishes),
```

(`generation_plan_builder.dart:198`)

**Распределение по разделам.** `GenerationChunkPlanner.plan` вызывает
`CardAllocator.allocate`:

```dart
final CardAllocation allocation = data.sections.isEmpty
    ? _syntheticAllocation(...)
    : const CardAllocator().allocate(
        sections: _allocationSections(data, wishes),
        requestedCards: requestedCards,
      );
```

(`generation_chunk_planner.dart:402–410`)

`CardAllocator` ограничивает сумму ёмкостью материала:

```dart
final int target = math.min(requested, totalCapacity);
...
final int achievable = planned.values.fold<int>(0, (int a, int b) => a + b);
```

(`card_allocator.dart:389`, `:468`)

**Размер одного запроса.** `OutputBatchPlanner.cardsPerBatch`:

```dart
final int byBudget = config.cardsFor(budget < 0 ? 0 : budget);
var cap = math.min(config.batchCardsCeiling, byBudget);
if (maxCardsPerRequest != null) {
  cap = math.min(cap, math.max(1, maxCardsPerRequest));
}
```

(`output_batch_planner.dart:206–211`)

`batchSizes` делит сумму на партии:

```dart
final int count = batchCount(total, safe);
return batchSizesFor(total, count, safe);
```

(`output_batch_planner.dart:156–160`); сумма размеров равна `total`
(`:153–155`).

`PlannedChunk.limit` — размер конкретной партии
(`generation_chunk_planner.dart:556–577`); пайплайн передаёт его в
`GenerationRequest.limit` (`generation_pipeline.dart:989–994`), а сервис
печатает `<cards>N</cards>` (`generation_prompt.dart:108–111`).

**Кто отвечает за итоговую сумму.** Ни один компонент не гарантирует
`принято == заказ`:

- план хранит исходный заказ `GenerationPlan.requestedCards`
  (`generation_chunk_planner.dart:600`), а сумма `PlannedChunk.limit` равна
  `min(заказ, ёмкость)` — это достижимое число, а не обещание;
- исполнение считает принятые карточки в `cards.length` и сравнивает с
  `requestedTotal` только в конце (`generation_pipeline.dart:1472–1474`);
- недостача не возвращается в план: `deficit = chunk.limit - acceptedInChunk`
  только увеличивает `shortfall` (`generation_pipeline.dart:1316–1317`), который
  использует цикл добора.

Фактический пример (п. 3): заказ 50, план `[22, 22, 6]` (сумма 50), после
добора принято 49.

### б) Есть ли проверка «план выполнен»; если нет — где её место

**В legacy-пути проверки-гейта нет.** Есть вычисление `targetReached` в конце:

```dart
final int requestedTotal = activePlan?.requestedCards ?? 0;
final bool targetReached =
    requestedTotal > 0 && cards.length >= requestedTotal;
```

(`generation_pipeline.dart:1472–1474`)

Оно влияет только на статус задания:

```dart
} else if (requestedTotal == 0 ? failures.isEmpty : targetReached) {
  status = GenerationJobStatus.done;
}
```

(`generation_pipeline.dart:1514–1515`)

Цикл добора управляется не этим флагом, а `shortfall` и раундами:

```dart
if (index >= queue.length &&
    topUpRounds < maxTopUpRounds &&
    shortfall > 0 &&
    !cancelled &&
    fatal == null &&
    activePlan != null &&
    activePlan.requestedCards > 0 &&
    initialCards.isEmpty &&
    (topUpBaseline < 0 || cards.length > topUpBaseline)) {
  ...
}
```

(`generation_pipeline.dart:1403–1411`)

Следствия из кода: добор работает только в первом прогоне
(`initialCards.isEmpty`), не больше `maxTopUpRounds = 5`
(`:168–172`), останавливается раундом без новых карточек
(`topUpBaseline`/`cards.length > topUpBaseline`); `retryFailed` добор не
запускает (`:756` и далее). В конце вердикт только фиксируется:

```dart
final CompletionVerdict verdict = requestedTotal > 0
    ? CompletionVerdict.fromLedger(...)
    : CompletionVerdict.auto(...);
```

(`generation_pipeline.dart:1491–1504`)

`CompletionVerdict` сам по себе не запускает добор: `isDone`/`targetReached`
(`completion_verdict.dart:211–217`) — это результат, а не условие цикла.

**Где проверка есть.** В P4 `GenerationRoundLoop` цикл останавливается на
`remaining <= 0`:

```dart
final int remaining = quotas.plannedCards - state.accepted;
if (remaining <= 0) {
  stop = RoundStopReason.done;
  break;
}
```

(`round_loop.dart:196–201`)

Остаток ведёт `QuotaLedger`; принятая карточка — единственное, что уменьшает
остаток:

```dart
if (verdict.isAccepted) {
  state.ledger = state.ledger.recordAccepted(unitId);
  state.accepted++;
```

(`round_loop.dart:447–451`)

`QuotaLedger.recordAccepted` забирает не больше остатка и не делает его
отрицательным (`quota_ledger.dart:63–75`). Но P4 **не вызывается** из `lib/`:
`GenerationRoundLoop` встречается только в тестах (grep по `lib/` — нет
потребителей), `generationRunnerProvider` создаёт legacy `GenerationPipeline`
(`app_providers.dart:479–499`). Поэтому «место проверки» в коде существует —
цикл P4/`CardAcceptancePipeline`, — но в фактическом production-пути оно не
подключено.

### в) Полный список причин отбраковки и возврат слота

Ниже — `CardReasonCode` (`lib/domain/generation/card_reason_code.dart:10–118`).
Колонка «P4 standard» — что делает `buildStandardAcceptancePipeline`
(`SchemaCardStage` → `StructuralCardStage`,
`card_validator_stages.dart:72–81`); «v3 gate» — `CardValidatorGate`
(`card_validator_gate.dart:55–88`); «legacy» — фактический путь п. 1.

| Код | Жёсткий? | P4 standard | v3 gate | Legacy | Слот |
|---|---|---|---|---|---|
| `missingRequiredField` | `isRejecting` | reject (schema/structural) | blocked | reject (схема/тип) | не принят, остаток сохраняется |
| `unknownCardType` | `isRejecting` | reject | blocked | reject (тип) | то же |
| `emptyFront` | `isRejecting` | reject | blocked | warning `emptyFront` (не drop) | в P4/v3 — остаток; в legacy — принят с пометкой, но `CardDraft.isValid` не пустит его в импорт (слот при этом уже занят) |
| `frontTooLong` | нет | reject (`StructuralCardStage`) | warning | warning | в P4 — остаток; в legacy — принят |
| `backTooLong` | нет | reject | warning | warning | то же |
| `clozeMissing` | нет | reject | warning | warning | то же |
| `unparseableLatex` | `isBlocking` | **accept** (не проверяется стадией) | blocked | warning `latexBroken` | в v3 — остаток; в P4 — принят |
| `answerInQuestion` | `isBlocking` | **accept** | blocked | warning `answerInFront` | в v3 — остаток; в P4 — принят |
| `wrongLanguage` | `isBlocking` | **accept** | blocked | не проверяется | в v3 — остаток; в P4 — принят |
| `emptyAfterNormalization` | `isBlocking` | **accept** | blocked | не проверяется | в v3 — остаток; в P4 — принят |
| `quoteOutOfRange` | `isBlocking` | **accept** | blocked | не проверяется (есть `excerptMismatch`) | в v3 — остаток; в P4 — принят |
| `organizationalTrivia` | не в `isBlocking`, но блокирует гейт | **accept** (стадии не проверяют) | blocked (`CardValidatorGate:59–64`) | drop (`detectCardTrivia`, `_process:1221–1231`) | в legacy — остаток (добор); в P4 — принят |
| `questionNotSelfContained` | нет | accept | warning | нет прямого эквивалента | принят, слот занят |
| `notAtomic` | нет | accept | warning | нет прямого эквивалента | принят |
| `clozeMeaningless` | нет | accept | warning | проверяется только `clozeMissing` | принят |
| `tagsAdjusted` | нет | accept | warning | `tagsAdjusted` | принят |
| `quoteUnverified` | нет | accept | warning | нет | принят |
| `quoteNotLiteral` | нет | accept | warning | нет | принят |
| `sectionUnknown` | нет | accept | warning | нет (v13 проставляет приложение) | принят |
| `unitUnknown` | нет | accept | warning | нет | принят |
| `possibleDuplicate` | нет | accept | warning | v3 — пометка; legacy — drop при почти-дубле | в legacy — остаток; в v3 — слот занят |

Пояснения к таблице:

- `CardReasonCode.isRejecting` — только три структурных кода
  (`card_reason_code.dart:100–103`); `isBlocking` — пять содержательных
  (`:111–118`).
- `CardValidator` ставит `blocked`, если есть любой `isBlocking`
  (`card_validator.dart:505–509`); `CardValidatorGate` блокирует при
  `report.blockedCount > 0` или `report.rejected.isNotEmpty`
  (`card_validator_gate.dart:74–80`).
- `StructuralCardStage` проверяет `report.rejected` и только три причины
  длины/cloze (`card_validator_stages.dart:45–67`); `report.blockedCount` он не
  читает. Поэтому в P4 standard-конвейере `answerInQuestion`,
  `wrongLanguage`, `unparseableLatex`, `emptyAfterNormalization`,
  `quoteOutOfRange`, `organizationalTrivia` **не блокируются** — это факт
  текущего кода, а не оценка.
- `CardContentValidator` (legacy) отбрасывает только записи, где `front`/`back`/
  `card_type` не строки, или неизвестный `card_type`
  (`card_content_validator.dart:137–153`, `:170–183`); остальные дефекты —
  `CardIssueCode`-пометки. `CardIssueCode` (`generated_card.dart:11–82`) — это
  пометки, а не отбраковка (кроме структурных случаев выше).

**Аналоги причин, не входящих в `CardReasonCode`:**

| Причина | Где | Слот |
|---|---|---|
| `CardTriviaReason` (`documentNumber`, `documentIdentity`, `documentVolume`, `documentOrder`, `reportFormatting`, `metaQuestion`, `variantData`) | `detectCardTrivia` (`card_trivia.dart:22–53`), legacy `_process` | drop; `triviaDropped++`; слот не занят, недостачу добирает top-up (`_process:1221–1231`) |
| Точный дубль (`content_hash`) | `_acceptCard` (`:2463–2469`) | drop; `duplicates++`; `acceptedInChunk` не растёт, `shortfall` растёт (`:1315–1318`) |
| Почти-дубль (триграммы ≥ 0.85) | `_acceptCard` (`:2470–2482`) | legacy — drop; v3 — `possibleDuplicate`, карточка остаётся |
| `trimmed` (сверх заказа) | `_process` (`:1212–1216`) | не добавляется; слот уже закрыт другой карточкой |
| `CardVerdict.needsFix` (P4) | `round_loop.dart:462–474` | не принят; `needsFixCards++`; квота не уменьшается, следующий раунд может добрать |
| `CardGateVerdict.blocked` (v3) | `card_gate.dart:33–35`; `replenish_stage.dart` | в журнал «принято» не идёт; `ReplenishStage` считает попытки слота (не более `maxAttemptsPerSlot = 2`, `replenish_stage.dart:195`), после — `validationRejects` |

**«Возвращает ли слот».** В legacy отброшенная карточка не увеличивает
`cards.length`, поэтому `deficit` растёт и попадает в `shortfall`, который
использует добор; но добор ограничен 5 раундами, первым прогоном и бюджетом
`maxRecoveryRequests = 12` (`generation_pipeline.dart:167`, `:1403–1441`). В P4
отказ/`needsFix` не вызывает `recordAccepted`, поэтому `remaining` сохраняется
и следующий раунд может запросить остаток; число волн ограничено
`maxRounds = 2` (`round_loop.dart:144`), добор — `topUpPerRoundCapFor(N) =
max(20, ceil(0.8·N))` (`:165–166`). «Слот возвращён» не означает «обязательно
будет заполнен»: лимиты раундов остаются.

### г) Как формируется `<outline>` и попадают ли туда юниты, исключённые `WishesScope`

`<outline>` собирается из заголовков разделов **уже построенной части плана**:

```dart
String outlineOf(List<InputSection> sections, {int maxTokens = 0}) {
  final List<String> titles = <String>[
    for (final InputSection section in sections)
      if (section.title.trim().isNotEmpty) section.title.trim(),
  ];
  ...
}
```

(`input_planner.dart:1097–1114`); `InputPart.outlineText` получает результат
(`:818–833`).

Пайплайн передаёт его в запрос:

```dart
String? _outlineOf(GenerationPlan? plan, PlannedChunk chunk) {
  ...
  final String outline = plan.parts[chunk.partIndex].outlineText.trim();
  return outline.isEmpty ? null : outline;
}
```

(`generation_pipeline.dart:2565–2573`); блок печатается в
`buildGenerationUserContent` (`generation_prompt.dart:74–79`).

**Исключённые `WishesScope` юниты в outline не попадают**, потому что
ограничение применяется до построения плана, в `buildRunPlan`:

```dart
final ScopedDocuments scoped = hasMaterials
    ? scopeDocumentsForRun(request)
    : ScopedDocuments(...);
...
return builder.build(documents: scoped.documents, ...);
```

(`generation_plan_entry.dart:72–80`, `:124–133`)

`scopeDocumentsForRun` — это `restrictDocumentsToWishesScope` с разобранным
`WishesScope` (`:44–48`; реализация — `wishes_scope.dart:445`). В план и,
следовательно, в `InputPart.sections`/`outlineText` попадают только
оставленные разделы. Если ограничение названо, но не найдено, план не
строится: `GenerationErrorCode.wishesScopeNotFound`
(`generation_plan_entry.dart:104–113`), — outline тоже не существует.
Оговорка: outline содержит только непустые `title`; раздел без заголовка в
оглавление не попадает, но его текст всё равно входит в `<materials>`.

### д) Что происходит с прогоном при убийстве приложения на середине

**Legacy (фактический путь по умолчанию).**

1. В начале `run` пишется задание `running`:
   `GenerationJob(... status: GenerationJobStatus.running ...)` и
   `_saveJob(initialJob)` (`generation_pipeline.dart:340–361`).
2. После каждой партии `_saveProgress(job, processed, cards.length, tokensUsed)`
   (`:1395`) обновляет `cards_count`, но **не пишет сами карточки**; они живут
   в локальном списке `cards` (`:1205` и далее).
3. Карточки впервые попадают в БД только при импорте из предпросмотра:
   `GenerationPreviewScreen._import` → `importGeneratedCards`
   (`generation_preview_screen.dart:327–371`).

Следствие: убийство процесса оставляет `generation_jobs.status = running` и
`cards_count` последней партии; принятые карточки теряются, потому что их нет
ни в одной таблице. Автоматического восстановления legacy-прогона нет: в
`run`/`retryFailed` нет чтения незавершённого задания, а `_markUnexpected`
(`generation_pipeline.dart:2365–2375`) срабатывает только на пойманное
исключение, не на смерть процесса. `planGenerationResume` в legacy-пути не
вызывается.

**v3 (если включён вручную).** `GenerationRunCardSink` пишет принятую карточку
черновиком в момент принятия:
```dart
final GenerationRunCardSink sink = GenerationRunCardSink(
  store: runStore,
  runId: runId,
  clock: clock.now,
);
```

(`generation_v3_path.dart:186–190`; запись — `saveDraft`,
`drift_generation_run_store.dart:174–198`). Снимок прогона читается
`loadRun` (`:274–309`), а план продолжения строит `planGenerationResume`
(`run_resume.dart:74`).

Факт: `planGenerationResume` и `loadRun` в production-коде **не вызываются** —
они встречаются только в тестах (`test/unit/data/generation/...`); в `lib/`
потребителей нет. Кроме того, `auto` без порога выбирает legacy
(`generation_path.dart:62`, `:104–116`). Поэтому даже v3-прогон после
перезапуска не продолжается автоматически: черновики остаются в `card_drafts`,
но UI-пути «продолжить» в коде нет.

### е) Состояние пайплайна изображений по ADR-061

**Где рождается `image_query`.** Модель возвращает объект `image` (или legacy
`image_query`); `CardContentValidator._tryValidateCard` передаёт его в
`_imageSelectionOf`:

```dart
final imageSelection = _imageSelectionOf(
  rawQuestionIds: raw['question_image_ids'],
  rawAnswerIds: raw['answer_image_ids'],
  rawLegacyId: raw['image_id'],
  rawImage: raw['image'],
  rawLegacyQuery: raw['image_query'],
  ...
);
...
imageQuery: imageSelection.query,
```

(`card_content_validator.dart:241–251`, `:269`). Нормализация запроса —
`image_query_normalizer.dart` (нелатинские/длинные/пустые запросы чинятся или
обнуляются).

**Где поиск.** В legacy `_process` после приёма карточки вызывается
`_withCardImages` (`generation_pipeline.dart:2158`); внешний поиск —
`_searchCardImage` (`:2247`) через доменный порт `CardImageFinder`; production
реализация — `ImageSearchService` (провайдер `cardImageFinderProvider`,
`app_providers.dart:441–457`). Особенности ADR-061: параллельные воркеры
`kImageResolveConcurrency = 3` (`generation_pipeline.dart:1337–1339`), повтор
при коллизии URL (2 попытки, `:2251`), порог релевантности 0,34
(`image_relevance.dart`), бюджет 180 с (`generation_pipeline.dart:156–161`).
Ошибка поиска ставит `CardIssueCode.imageNotFound` и не отменяет карточку
(`:2214–2220`).

**Где байты.** `GeneratedCardImage.bytes` — `Uint8List` в памяти
(`generated_card_image.dart:32–33`). В БД на этапе генерации они не пишутся:
`generated_card_json.dart:3–7` явно фиксирует, что черновик хранит только
`question_image_ids`/`answer_image_ids`/`image_query`, без байтов. Запись
начинается при импорте: `DriftGenerationCardStore._writeImage` кладёт файл в
`MediaStore` по пути `media/<uuid>.<ext>` и создаёт строку `media` только для
выбранных карточек:

```dart
final String path = 'media/$id.${image.fileExtension}';
await store.writeMedia(relativePath: path, bytes: image.bytes);
...
await _insertMedia(image, cardId);
```

(`drift_generation_card_store.dart:402–405`, `:144–148`); `MediaStore` пишет
файл атомарно (`media_store.dart:44–61`).

**Что после перезапуска.** Если карточки уже импортированы — файл в `media/`
и строка `media` сохраняются, карточка показывает изображение. Если приложение
убито до импорта (экран предпросмотра) — байты потеряны: в БД их не было.
В v3 черновик переживает перезапуск, но без байтов; `image_query` и id
каталога в JSON остаются, однако автоматического продолжения/повторного
разрешения картинок после старта нет (п. 2д). В v3 изображения не
разрешаются вовсе (L251; `GenerationV3Path` не вызывает `_withCardImages`).

### ж) Есть ли у карточки идентификатор раздела-источника и кто его проставляет

Поле есть: `GeneratedCard.sectionId` — «короткий id раздела плана
(`section_id`, v8) — подсказка, не контракт» (`generated_card.dart:143–144`).

**Кто проставляет сейчас.** Приложение. Промпт `gen-ru-v13` прямо требует
оставить поле пустым:

```text
Поле section_id не заполняй — оставь null: идентификатор раздела проставляет приложение.
```

(`system_prompt.dart:578`)

Пайплайн вызывает `_assignMissingSections` до приёмки:

```dart
for (final GeneratedCard card in _assignMissingSections(
  result.cards,
  activePlan,
  chunkSections,
)) {
```

(`generation_pipeline.dart:1207–1211`)

Реализация — `SectionTextIndex.assign` по нормализованным термам
`front + back` и текста разделов; тай-брейк — больше совпадений, затем более
ранний раздел (`section_assignment.dart:27–...`). Если модель всё же прислала
`section_id`, он не перезаписывается (`generation_pipeline.dart:2654–2661`).

**Историческое.** До P3 поле заполняла модель (`gen-ru-v8`…`v12` требовали
`section_id` из `<materials>`); `APP` только валидировал его по известным
разделам (`card_validator.dart:469–475`). В v3 используется другой ключ —
`unit_id`/`KnowledgeUnit.sectionId` (`generated_card.dart:146–150`), а не
свободный `section_id` модели.

### з) Как классифицируются «Контрольные вопросы» и «Порядок выполнения работы»

**Оба раздела — материал, а не служебные.**

Список служебных заголовков — `SectionFeatures.of`:

```dart
const List<String> serviceMarkers = <String>[
  'оглавление',
  'содержание',
  'список литературы',
  'литература',
  'библиография',
  'колонтитул',
  'источники',
];
final bool service = serviceMarkers.any(
  (String marker) => normalizedTitle.startsWith(marker),
);
```

(`card_allocator.dart:28–39`)

«Контрольные вопросы» и «Порядок выполнения работы» в этом списке
отсутствуют; `service == false`, `capacity > 0`. `CoverageExtractor` тоже
возвращает пустой список только для `features.service`:

```dart
if (features.service) return const <CoverageElement>[];
```

(`coverage_extractor.dart:97–101`)

**Разметка заголовков.** `detectDocumentHeading` (`document_structure.dart:138`)
не считает «Порядок выполнения работы:» заголовком: строка смешанного
регистра и заканчивается `:`; `_looksLikeCapsHeading` требует **все** буквы
заглавными и не более 60 символов (`:228–249`). «Контрольные вопросы» —
аналогично. Поэтому обе строки остаются **текстом раздела**, а не границей
раздела. Если в документе встретится капс-вариант `ПОРЯДОК ВЫПОЛНЕНИЯ` без
двоеточия, он станет подзаголовком (`subheading`), но раздел всё равно
останется материалом: `serviceMarker`-ов в нём нет.

Прямое подтверждение для «Контрольных вопросов» — ADR-063 §4: «Служебные
разделы отсекает существующий `SectionFeatures` (оглавление, литература, …);
„Контрольные вопросы“ — полноценный материал»
(`docs/decisions/ADR-063-quota-target-and-coverage.md`).

---

## 3. Baseline на офлайн-фикстуре

Тест: `test/integration/generation_baseline_test.dart` (тег `live` не
ставится, сеть не используется). Материал —
`test/fixtures/documents/lab_works_extract.txt` (856 строк, 46 080 символов).

### 3.1. Production legacy (фактический путь)

Что подставлено: настоящий `CardGenerationService` с реальными адаптерами
(`generationAdapters`), настоящая валидация (`CardResponseSchema.splitValid` +
`CardContentValidator.validateResponseWithRejects`) и настоящий
`GenerationPipeline`; вместо HTTP — `_SixtyPercentTransport`, который на каждый
`<cards>N</cards>` возвращает `floor(0.6·N)` валидных карточек (уникальные
`front` без цифр, чтобы дедуп не считал их копиями). Заказ `N = 50`.

Команда:

```text
fvm flutter test --no-pub test/integration/generation_baseline_test.dart
```

Фактический вывод:

```text
PRODUCTION accepted=49 requests=8 requestedLimits=[22, 22, 6, 21, 9, 4, 2, 1]
requestedTotal=87 recoveryRequests=5 chunks=8 planRequested=50
planChunkLimits=[22, 22, 6] rejected=0 duplicates=0 trivia=0 trimmed=0
shortfall=38 status=GenerationJobStatus.partial yhat=0.5632183908045977
```

Итог:

| Показатель | Значение |
|---|---|
| Запрошено у пользователя (`N`) | 50 |
| План: партий/лимиты | 3 партии, `[22, 22, 6]`, сумма 50 |
| Всего запрошено у провайдера (Σ `<cards>`) | **87** |
| HTTP-запросов | **8** (3 стартовых + 5 доборов) |
| Раундов добора | **5** (`recoveryRequests=5`) |
| Принято после валидации/дедупа | **49** |
| `ŷ = принято / запрошено` | **49/87 = 0,5632** |
| Статус | `partial` |
| Отброшено схемой/валидатором | 0 |
| Дублей/trivia/сверх заказа | 0/0/0 |

Последовательность запросов `[22, 22, 6, 21, 9, 4, 2, 1]` — фактическая:
провайдер возвращает `13, 13, 3, 12, 5, 2, 1, 0`; после 5-го добора запрос
`<cards>1</cards>` уже не даёт карточки (`floor(0.6) = 0`), цикл
останавливается по «раунд без новых карточек». Недобор — 1 карточка из 50.

### 3.2. Цикл P4 (в коде есть, к production не подключён)

Что подставлено: `GenerationRoundLoop` + `buildStandardAcceptancePipeline`
(`SchemaCardStage` → `StructuralCardStage`, настоящие `CardResponseSchema` и
`CardValidator`) + fake-генератор, возвращающий `floor(0.6·requested)` сырых
payload'ов. `GenerationQuotas`: один юнит, `quota = 50`, `plannedCards = 50`.

Фактический вывод:

```text
P4 accepted=50 requests=2 requestedCards=[50, 34] requestedTotal=84
rounds=2 stop=done yhat=0.5952380952380952
```

Итог:

| Показатель | Значение |
|---|---|
| Запрошено | 50 |
| Первый раунд | 50 → принято 30 |
| Второй раунд | `requestNextFor(remaining 20, yield 0.6)` = 34 → принято 20 |
| Всего запрошено | **84** |
| Вызовов генератора / HTTP | **2 / 2** |
| Раундов | **2** |
| Принято после валидации | **50** |
| `ŷ` | **50/84 = 0,5952** |
| Статус | `done` |

Разница с production: P4 добирает остаток за 2 раунда и закрывает заказ, потому
что цикл проверяет `remaining <= 0`; legacy останавливается на лимите
`maxTopUpRounds = 5` и «раунде без новых карточек», оставляя 49/50. P4-путь
сейчас не вызывается из `lib/` (п. 2б), поэтому его числа — свойство
доменного цикла, а не фактического экрана.

### 3.3. Что считается «запрошено» и «принято»

- «Запрошено» в `ŷ` — **сумма `<cards>` по всем HTTP-запросам** (87 в legacy,
  84 в P4), а не пользовательский `N = 50`: иначе `ŷ` скрывал бы цену добора.- «Принято» — карточки после `CardResponseSchema.splitValid`,
  `CardContentValidator` (legacy) / `CardAcceptancePipeline` (P4), `detectCardTrivia`
  и дедупа; в замере все ответы валидны, поэтому `rejected=0`.
- `ŷ` не является «качеством модели»: это сквозная урожайность с учётом
  целочисленного округления `floor(0.6·N)` и лимитов раундов.

---

## 4. Наборы данных

### 4а. Корпус карточек

`test/fixtures/generation/labeled_ru_cards.json` — 200 записей
`{id, front, back, card_type, unit_heading, label, label_reason}`.
`label`/`label_reason` — `null`; разметку делает владелец. `unit_heading` —
`null` у всех: legacy-карточки не хранят заголовок раздела (`source_doc_id`
у всех `null`), поле не синтезировалось.

Источник и правило отбора — `docs/analysis/corpus-provenance.md`:
пять последних завершённых прогонов (50 + 44 + 40 + 30 + 36 = 200), для
последнего прогона 2026-11-17 — первые 36 в порядке `created_at, id`.
В корпусе 134 карточки с непустым `source_excerpt` (дословные фрагменты
методички) — список id в provenance; одна служебная карточка
`cb7cce20-a605-491a-8599-770973b7fcc7` («под каким номером в журнале…»)
требует удаления/пометки; 36 карточек из колоды «Тест фигни» — тестовый
прогон. E-mail/телефонов/ФИО/учреждений/номеров зачёток в 200 записях
автоматическая проверка не нашла.

**JSON не коммитится** до подтверждения очистки владельцем (как требует
задание); provenance-документ коммитится.

### 4б. Извлечение методички

`test/fixtures/documents/lab_works_extract.txt` — текст страниц с
лабораторными работами методички по электротехнике (5 работ, работы №1–№5).
Извлечение сделано **существующим парсером проекта** `PdfParser`
(`lib/api/parsers/pdf_parser.dart`) из PDF владельца вне репозитория
(`3_Лабораторный_журнал_для_выполнения_ЛР_по_ЭиЭ_08_03_01.pdf`, 56 страниц,
49 683 символа, 55 разделов). В фикстуру не вошли титульный лист и страницы
оформления отчёта: там были авторы методички, название вуза и поля
«студент/преподаватель/группа». После обрезки — 856 строк, 46 080 символов,
29 отдельных числовых строк (номера страниц и числа таблиц исходного
текстового слоя) остались как есть;
персональные данные (имена, телефоны, e-mail, номера зачёток) не встречаются
(проверено регулярными шаблонами). Фикстура используется и как материал
baseline-теста.

---

## 5. Ограничения замера

- Production-замер — fake HTTP-транспорт с реальным сервисом/валидацией, а не
  живой провайдер: сеть, rate limit и различия моделей не измеряются.
- Числа `[22, 22, 6]` и последовательность доборов зависят от текущих
  `ModelCapabilities`/бюджета gpt-4o и формул планировщика; это baseline
  снимка `0c9c1db`, а не константа продукта.
- P4-замер — доменный цикл с fake-генератором и настоящими стадиями
  `SchemaCardStage`/`StructuralCardStage`; Quality Gate P5 и HTTP-адаптер P4 в
  нём не участвуют.
- Корпус отражает БД владельца на 2026-11-30; часть колод могла пополняться
  вне прогонов, принадлежность определена по `deck_id` + `created_at`.
- `unit_heading` в корпусе не восстановим из legacy-БД; это зафиксировано, а не
  заполнено догадкой.

---

## 6. Проверка

| Команда | Результат |
|---|---|
| `fvm dart format --set-exit-if-changed test/integration/generation_baseline_test.dart` | 0 changed |
| `fvm flutter test --no-pub test/integration/generation_baseline_test.dart` | 2 passed, exit 0; числа совпадают с п. 3 |
| `fvm flutter test --no-pub` | **3609 passed, 27 skipped, exit 0** |
| `fvm flutter analyze --no-pub lib test` | **No issues found!** |
| `fvm flutter analyze --no-pub` (весь репозиторий) | 3 pre-existing `info` в `journal/scan/probe_pages_test.dart` (файл предыдущей итерации, не менялся) |
