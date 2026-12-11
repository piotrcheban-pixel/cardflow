# S5-P1-A · Auditor (read-only) — карта W4 «план → наливка»

**Роль:** Auditor, только чтение. **Бриф:** `orchestration/orch3/briefs/S5-P1-A.md`.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm). **Дата:** 2026-12-11.
**Изменено:** ровно один файл — этот отчёт. `lib/**`, `test/**`, `tool/**` не менялись; git-операций, live-вызовов, записей в `live_cost.jsonl` не было.
**Метод:** чтение исходников `read`/`grep`/`glob`; тесты и сборки не запускались (стенд пишет `orchestration/orch3/live_cost.jsonl` — `test/live/generation_bench_live_test.dart:695-696`, запуск запрещён брифом).
**Нумерация строк** — по текущему дереву (файлы читались целиком/чанками; у `generation_p_path.dart` 2409 строк и т. д.).

## 0. Контракт W4 и что в коде отсутствует

Контракт: `orchestration/orch5/W3-DECISION.md:75-82` (§6) — один reasoning-вызов на юнит → JSON
`{"concepts":[{"id","text","kind"}]}`, 600–1000 выходных токенов, без карточек; наливка reasoning off,
квота ≥ 1 карточка на концепт, дедуп по скелету, `FilterMask` не даёт выйти за широту. Статус —
`ORCH5_STATE.md:22` («W4 план→наливка | контракт | не реализован»), `ORCH5_DECISIONS.md:54-62` (D-032).

Честно **отсутствует** (проверено `grep` по `lib/**`):
* блока `<skeleton>`/`<plan>` в промпте нет — ни в `generation_prompt.dart`, ни в `system_prompt.dart`;
* модели «скелет концептов» нет: `ConceptSkeleton`, `SkeletonConcept`, `concept_skeleton*` — 0 совпадений;
* поля `skeleton`/`plan` в `GenerationRequest` нет (`generation_request.dart:35-143` — полный список);
* карта «карточка → концепт скелета» отсутствует: в `GeneratedCard` нет `conceptId`
  (`generated_card.dart:93-118`), а канон A8.4 запрещает лишние поля (`additionalProperties: false` —
  `card_json_schema.dart:92,108,116`). «Дедуп по скелету» в терминах схемы сейчас невыразим;
  ближайший существующий механизм — лексическое сопоставление `CoverageState.acceptCard`
  (`coverage_state.dart:257-312`) и `NearDuplicateIndex` по `front` (`near_duplicate_stage.dart:46-63`);
* стадии «скелет» в пайплайне нет: `_generatorFor` (`generation_p_path.dart:1429-1475`) знает только
  `PromptOnlyCardsGenerator`, `PackedUnitCardsGenerator`, `UnitCardsGenerator`.

## 1. Где генерируется текст карточек по юниту

| # | Файл | Стадия | Кто формирует `GenerationRequest` | Где ставится `reasoning` |
|---|---|---|---|---|
| 1 | `lib/api/generation/generation_p_path.dart` | проводка: выбирает класс генератора по материалу, создаёт `RoundGenerationScope` и `GenerationRoundLoop` | **не формирует**; только собирает генератор (`:602-612`) и цикл (`:629-671`) | не ставит; прокидывает `baseReasoning`/`hybridReasoning`/`includeAlreadyCreated` из `TargetedCoverageRepairSettings` → `UnitCardsGenerator` (`:1460-1474`, ключевые `:1469-1472`) |
| 2 | `lib/api/generation/unit_cards_generator.dart` | P4 HTTP-генератор **по юниту**: запросы по юнитам параллельно (`kUnitGenerationConcurrency = 3`, `:44-49`), части одной квоты последовательны (`:247-365`) | через `CardsPartGenerator` (`:187-193` для общего пула, `:267-276` — «свой» экземпляр с `attachments`/`documentImages` юнита) | `:303-319`: `targetedRepair` → `unitRequest.repairReasoning ?? providerDefault` (`:304-307`); `baseReasoning != null` → `baseReasoning` (`:308-310`); без гибрида → `null` (= режим аккаунта, `:311-312`); гибрид: simple unit / первый запрос / добор (`:313-319`) |
| 3 | `lib/api/generation/cards_part_generator.dart` | один HTTP-запрос части квоты (`kRoundMaxCardsPerRequest = 25`, `:48`) + ретрай обрыва (`:161-218`) | **да**: `GenerationRequest(...)` `:171-186`; `reasoningOverride: reasoningOverride` `:182`; `rulesBlock: rulesBlock` `:183`; `unitQuotas` `:185` | принимает `reasoningOverride` (`:157`) и кладёт в запрос; `maxOutputTokensFor` добавляет `kRoundReasoningFloorTokens=4500` только при включённом reasoning (`:230-243`, резерв `:234-236`) |
| 4 | `lib/api/generation/card_generation_service.dart` | production-сервис: строка пользователя, `max_tokens`, лестница ADR-021, HTTP | собирает `userContent` (`:200-216`) и уходит в транспорт | `:245` `reasoning: request.reasoningOverride ?? account.effectiveReasoning` → `_postWithFallbacks` (`:339-383`) → `_postAndParse` (`:386-418`) → `adapter.buildRequest(..., reasoning: reasoning)` (`:400-411`, поле `:410`) |
| 5 | `lib/domain/generation/acceptance/round_loop.dart` | P4: волны (`_call` `:1009-1056`), обработка ответа (`_processReply` `:1062-1177`), приёмка (`_acceptCard` `:1180-1203`) | **не формирует** `GenerationRequest`; формирует `RoundRequest`/`UnitCardRequest` (`:77-148`), `<coverage>` — `buildPromptContextBlocks` (`:1022-1025`) | не ставит; несёт `targetedRepair` (`:115-116`) и `repairReasoning` (`:118-119`) — их читает генератор юнитов |

**Где reasoning реально появляется в теле запроса:** только OpenAI-совместимый адаптер пишет
`thinking` (`lib/api/providers/openai_compatible_adapter.dart:105-116`: `disabled` → `{"type":"disabled"}`,
`lowEffort` → `enabled` + `reasoning_effort: low`); `providerDefault` **не** пишет поле вообще, т. е. у
DeepSeek Thinking Mode включён по умолчанию (`reasoning_mode.dart:13-20`, `:22-26`; контракт адаптера —
`generation_provider_adapter.dart:98-102`). Нативные протоколы параметр игнорируют.
Режим аккаунта: `provider_account.dart:156-167` (`reasoning ?? preset.model.reasoningMode ?? providerDefault`).
Вспомогательные стадии всегда `disabled`: критик `http_card_critic.dart:130-132`, классификатор
изображений `http_image_strategy_classifier.dart:121`, роутер intent `http_intent_resolver.dart:156`.
Legacy (не P-путь): `cards_batch_port.dart:112-122` (`reasoning: account.effectiveReasoning`),
`lib/core/generation/generation_orchestrator.dart:549,656,687` (`reasoningEnabled: true/false`).

**Вывод для W4:** «наливка reasoning off» требует явного `ReasoningMode.disabled`; `null`/`providerDefault`
означает reasoning **включён**. Существующий канал — `UnitCardsGenerator.baseReasoning`
(`unit_cards_generator.dart:121-127`, ветка `:308-310`), который доезжает до `GenerationRequest.reasoningOverride`
(`cards_part_generator.dart:157,182`) и до `thinking: disabled` (`openai_compatible_adapter.dart:111-112`).

## 2. Где формируется промпт и куда вставлять `<plan>`/`<skeleton>`

Сборщик — `lib/api/generation/generation_prompt.dart`:
* `buildGenerationUserContent` `:42-156`. Порядок блоков: `<materials>` `:66-73`, `<images>` `:74-81`,
  `<outline>` `:82-87`, `<wishes>` `:88-95`, `<rules>` `:96-102`, затем **изменяемый хвост** `<task>`
  `:104-154`; внутри: `<part>` `:105-112`, `<focus>` `:113-122`, `<cards>` `:123-126`, `<units>` `:127-132`
  (рендер `renderUnitQuotas` `:169-190`), `<context_only>` `:133-139`, `<coverage>` `:140-146`,
  `<already_created>` `:147-153`.
* Граница «стабильный префикс / хвост» — `generationUserContentPrefix` `:158-162` (режет по `'\n<task>'`).
* `<rules>` **уже** стоит ровно в рекомендуемом месте: после `</wishes>` (`:95`) и до `<task>` (`:104`),
  код — `:96-102`. Откуда он берётся: `uice_preflight.dart:188-193` (`PromptRulePrecedenceBuilder.build`,
  сборщик — `lib/core/generation/prompt_rule_precedence_builder.dart:17-41`, порядок секций
  `[HARD CONSTRAINT] → [EXTRACTION RULES] → [PEDAGOGICAL STYLE] → [BASE TEMPLATE]`), в запрос — полем
  `GenerationRequest.rulesBlock` (`generation_request.dart:130-135`, документировано «после `<wishes>` и до
  `<task>`»), в промпт — `CardGenerationService` (`card_generation_service.dart:214`).
* **Безопасная точка вставки `<skeleton>` — `generation_prompt.dart:103`** (между `</rules>` `:102` и
  `buffer.write('\n<task>')` `:104`), новым необязательным параметром рядом с `rulesBlock` `:54`. Альтернатива —
  внутри `<task>` сразу после `<units>`/`<coverage>` (`:127-146`): тогда блок попадает в «хвост» буквально,
  и `generationUserContentPrefix` остаётся «стабильным» по определению. Обе точки после `</wishes>`;
  префикс `<materials>`→`<wishes>` не ломается ни в одной.
  Важно: при вставке в `:103` скелет формально попадает в область `generationUserContentPrefix`
  (`:159-162`) — для префиксного кэша это допустимо, если скелет юнита **не меняется** между частями/волнами
  (а материал юнита в `_generateUnit` рендерится один раз: `unit_cards_generator.dart:260-262`).
* Материал и `<outline>` для запроса: `SelectedUnits.renderMaterials()`/`renderOutline()`
  (`unit_cards_generator.dart:260-262`), т. е. текст другого юнита физически не попадает (`selected_units.dart`,
  P1). `buildGenerationUserContentFromUnits` (`generation_prompt.dart:197-228`) — тот же сборщик, но в
  production не вызывается (вызовы: только `generation_plan_builder.dart:213,229,294,304` для оценки
  обвязки и guard-тест).
* Оценка размера запроса: `GenerationRequestEstimator.estimate` (`card_generation_service.dart:227-232`);
  оценка обвязки — `generation_plan_builder.dart:207-236` (если скелет включается всегда, оценщик
  недосчитает ~N токенов; для P-пути не критично — он использует только `buildQuotas`, `:102-105`).

**Чего нет:** блока `<plan>`/`<skeleton>` и любых упоминаний скелета в промптах — отсутствует; «скелет
концептов» не собирается ни из `CoverageState` (`generation_p_path.dart:468`), ни из `Unit` (regex-экстрактор
`coverage_extractor.dart:1-80`).

## 3. Где считается квота/план и инварианты GH-02

**P-путь (production):**
* заказ: `request.requestedCards ?? requestedCardCount(wishes) ?? max(1, units.length)` —
  `generation_p_path.dart:406-410`;
* квоты: `planBuilder.buildQuotas(units, requested)` `:418-422` → `generation_plan_builder.dart:102-105`
  → `planQuotas` (`plan/quota_planner.dart:172-267`);
* `QuotaPlan` → `UnitQuota` (`generation_p_path.dart:431-453`), `planned = Σ target` `:460-463`,
  `GenerationQuotas` с покрытием `CoverageState.fromUnits` `:465-469`;
* планировщик: `Σtarget == N` при пригодном материале — контракт `quota_planner.dart:168-175`, минимум по 1
  (`:220-228`), остаток методом наибольших остатков (`:229-234`), «вода наверх» — только предпочтение
  (`:235-236`, `planningCapacityFor` `:160-166`), страховка инварианта `Σ == N` — шаг 4 `:237-242`,
  `stretched`/`estimatedCapacity` `:247-266`; `C = 140` — `:24`;
* входной контракт P2→P4: `acceptance/quota_contract.dart:41-112`, жёсткая проверка
  `Σquota == plannedCards` — `:98-105` (`ArgumentError` иначе), дубликаты/отрицательные `:55-79`.

**GH-02 в исполнении (P4):**
* `accepted ≤ planned`: цикл останавливается при `remaining <= 0` (`round_loop.dart:549-553`); внутри ответа
  `acceptedHere >= requested` / `state.accepted >= quotas.plannedCards` / `remainingByUnit <= 0` —
  `:1109-1114`; принятие — `_acceptCard` `:1180-1203` (`ledger.recordAccepted` `:1192`);
* `Σ remaining == planned − accepted`, остаток не отрицателен — `quota_ledger.dart:1-12,109-136`;
  исчерпанный юнит **не** переносит долг (`exhaust` `:138-158`) → «честный недобор»;
* «добор не меньше долга»: `requestNextFor` `round_loop.dart:456-474` (GH-02-фикс, коммент `:469-472`);
* причина недобора: `RoundStopReason` → `ReplenishStopReason` (`generation_p_path.dart:2137-2155`),
  классы недобора `_shortfallOf` `:2162-2193`, отчёт `generation_report.dart:557`;
* GH-02-аудит (историческая карта): `orchestration/audit/GH-02_AUDIT.md:46-48,73` — `Σtarget == N` и
  контракт P2→P4; текущие строки см. выше.

**Вне P-пути (важно не перепутать):** `card_allocator.dart:282-545` (`allocate` `:328`) и
`output_batch_planner.dart:146-190` (`batchCount`/`batchSizes`) живут только в legacy
`GenerationChunkPlanner` (`generation_chunk_planner.dart:371-431`); P-путь их не вызывает — ADR-093,
коммент `generation_p_path.dart:412-417`. `GenerationPlan.quotas`/`PlanResult` —
`generation_plan.dart:676-757` (`quotaCapacity` `:742-747`), `withPlanData` `:907-929`.

## 4. Приёмка, дедуп, критик и передача уже принятого (`front`)

* Сборка конвейера в P-пути: `generation_p_path.dart:588-601` — `AcceptanceStageFilter` `:589-590`,
  `NearDuplicateCardStage(existingFronts: [])` `:593-595`, `buildStandardAcceptancePipeline(... provenance,
  [nearDuplicate, critic])` `:596-601`. Prompt-only — `:952-961` (без provenance/критика), resume —
  `:1252-1261` (+ `nearDuplicate?.remember(card.front)` для восстановленных `:1287-1289`).
* Состав стадий: `api/generation/acceptance/card_validator_stages.dart:104-118` — `SchemaCardStage` →
  `StructuralCardStage` → `AnswerInFrontStage` → `TriviaCardStage` (+ `extraStages`, например provenance) →
  `batchStages` (near-dup, критик). Выключатели — `AcceptanceStageFilter` `:77-89`.
* Конвейер: `domain/generation/acceptance/pipeline.dart:141-231`; per-card `evaluate` `:168-174`,
  `evaluateAll` `:181-230` (пакетные стадии получают только выживших, `:199-221`); `AcceptanceCard.front`
  `:30-33`.
* Named/структурная приёмка: `lib/api/generation/validation/card_validator.dart` (вызывается стадией
  `StructuralCardStage` `card_validator_stages.dart:39-70`); контентные пометки —
  `card_content_validator.dart` (в `CardGenerationService` `:300-307`).
* Почти-дубли: `near_duplicate_stage.dart:25-63` — SimHash-индекс на прогон, `isDuplicate` `:54`,
  `remember` `:59`, причина `CardReasonCode.nearDuplicate` `:56`; отклонённая карточка слот не занимает
  (коммент `:13-17`) и возвращается в добор через `RoundStopReason`/волны.
* Точный дедуп на записи: `drift_generation_run_store.dart:228-259` (`saveDraft`, `InsertMode.insertOrIgnore`,
  ключ `(runId, contentHash)`), уникальный индекс `idx_card_drafts_run_hash` (`tables.dart:397-418`).
* Критик (P6): `domain/generation/acceptance/critic_stage.dart` — `CardCritic` `:232`, `CriticSettings`
  `:238-301` (`repairEnabled` `:279`, `isEnabledFor` `:296`), `CriticStage` `:305+` (fix-путь
  `:644,681`); реализация `http_card_critic.dart:39-160`; production создаёт критик фабрикой
  (`generation_p_path.dart:583-587`, `app_providers.dart:570-577`), настройки —
  `GenerationPPathRunner.criticSettings = CriticSettings(repairEnabled: false)` (`generation_p_path.dart:222`).
  Legacy-дедупер `CandidateDeduper`/`CascadeDeduper` (`candidate_deduper.dart:32-110`) в P-путь не подключён
  (используется только `CardsBatchEngine` `:323-335`, а тот в P-путь не входит; см. `grep` — только
  `statusFor` в HTTP-вызывателях).
* **Как передаются уже принятые карточки (`front`):**
  1. покрытие `<coverage>`: `CoverageState.acceptCard(front:, back:)` (`round_loop.dart:1196-1200` →
     `coverage_state.dart:257-312`), следующий запрос получает блок из `buildPromptContextBlocks(...)`
     (`round_loop.dart:1022-1025`, `:1098-1103`; сборщик `coverage_prompt.dart:52-150`);
  2. `<already_created>`: генератор хранит `front`-ы ответов (`unit_cards_generator.dart:384-398`) и строит
     дайджест (`:373-381`), но передаёт его **только** при `targetedRepair || includeAlreadyCreated`
     (`:325-327`). Production-дефолт `includeAlreadyCreated = false` (`:114-119`;
     `generation_p_path.dart:1471-1472`), т. е. в проде `<already_created>` **отсутствует**;
  3. near-dup индекс держит все прошедшие стадию `front` (`near_duplicate_stage.dart:42-43,59`);
  4. критик видит порцию ответа (контекст `CardBatchContext` `pipeline.dart:87-111`) и текст юнита, но не
     список уже принятых карточек.
* **Дедуп по скелету отсутствует** (см. §0): у карточки нет ссылки на концепт, схема A8.4
  `additionalProperties: false` (`card_json_schema.dart:92,108,116`). Реализуемо только лексическим
  сопоставлением (как coverage) либо ценой расширения схемы/`GeneratedCard` — это не минимальный W4.

## 5. Как встроен двухфазный шов (что можно и что нельзя переиспользовать)

* «Шов» живёт в `TargetedCoverageRepairSettings` — `domain/generation/acceptance/targeted_coverage_repair.dart:33-104`:
  `enabled = false` по умолчанию (`:36`), `maxTargets/maxOvershoot` `:37-38`, `baseReasoning` `:39,56-57`,
  `hybridReasoning` `:40,59-62`, `includeAlreadyCreated` `:41,64-65`, `repairReasoning = providerDefault`
  `:42,67-68`, `filterMask` `:43,70-71`, `includePartial` `:44,73-74`, `copyWith` `:77-103`.
* Прокидка: поле `GenerationPPathRunner.targetedCoverageRepair` (`generation_p_path.dart:296-300`), в цикл —
  `generation_p_path.dart:668-670` (`.copyWith(filterMask: request.filterMask)`), в генератор —
  `:1443` (`twoPhase = enabled`), `:1444` (при `twoPhase` упаковка отключается), `:1469-1472`
  (`baseReasoning`/`hybridReasoning`/`includeAlreadyCreated`).
* Хук в цикле — **после** основных волн: `round_loop.dart:624-629` (`if (targetedCoverageRepair.enabled)`).
  Сама фаза: `_runTargetedCoverageRepair` `:1251-1360` — дефицит Gold-плана
  (`CoverageRepairController.computeDeficit`, `:1263-1270`; маска — `mask: settings.filterMask` `:1269`),
  сужение `<coverage>` до одного элемента (`:1282-1285`), `<cards>1</cards>` (`:1288`), новый
  `UnitCardRequest(targetedRepair:, repairReasoning:)` (`:1286-1297`), `generator.generate` `:1306`,
  приёмка через `pipeline.evaluateAll` `:1331-1335`, overshoot `:1280` (`plannedCards + maxOvershoot`).
* **Переиспользуемо для W4:** (а) канал `baseReasoning` — `null` в проде, `disabled` для «наливки без
  reasoning», читается **независимо** от `enabled` (`generation_p_path.dart:1469`, а флаг `enabled` нужен
  только для запуска repair-фазы `:625` и отключения упаковки `:1444`); (б) `copyWith`-прокидка
  `filterMask` до домена (`:668-670`); (в) `CoverageRepairController.computeDeficit`/
  `coverageConceptRefs` (`targeted_coverage_repair.dart:129-139`) и `FilterMask.apply`
  (`coverage_repair_controller.dart:143`) — как «квота ≥ 1 на концепт»; (г) расширяемый
  `RoundRequestKind` (`round_loop.dart:33-51`).
* **Нельзя переиспользовать как есть:** (а) repair выполняется **после** колоды (`:624-629`) — для W4
  скелет нужен **до** первого запроса, иначе широта снова потеряна; (б) production вообще не передаёт
  настройки (`app_providers.dart:553-581` без `targetedCoverageRepair`) → в проде `enabled=false`;
  (в) **resume** тоже не передаёт настройки (`generation_p_path.dart:1308-1349`), т. е. шов на
  «Продолжить» молча выключен; (г) repair-слоты нельзя использовать для широких концептов: дефицит
  считается по детерминированному `<coverage>`, а он в S0-прогоне не считал потерянными S0-11/S0-14
  (`W3-DECISION.md:29-37`; `ORCH5_STATE.md:38-40`).
* **Repair обязан остаться `enabled=false`:** в проде `targetedCoverageRepair` не передаётся
  (`app_providers.dart:553-581`), дефолт `null` → `const TargetedCoverageRepairSettings()` в
  `generation_p_path.dart:668-670` → `enabled = false` (`targeted_coverage_repair.dart:36`). Единственное
  место, где `enabled: true`, — live-стенд под env-флагом (`generation_bench_live_test.dart:499-510`) и
  тесты (`test/generation/targeted_coverage_repair_test.dart:140-147,170-173`). W4 не должен включать
  repair ни на одном production-пути.

## 6. Как UICE-preflight и `FilterMask` доходят до запроса

* Точка входа: `PPathGenerationRunner.run` — `generation_runner.dart:103-105`
  (`uicePreflight.evaluate(request)`), отказ до платных вызовов `:106-114`, direct extraction `:115-141`,
  затем **единственная прокидка** — `request.copyWith(filterMask: decision.filterMask,
  rulesBlock: decision.rulesBlock, priorParsedIntent: decision.parsed)` `:142-151`.
* Решение: `uice_preflight.dart:24-70` (`UicePreflightDecision`), `evaluate` `:95-200`: bypass без
  текста/пожеланий `:101-103`, порог уверенности 0.75 `:111-115`, валидация `:116-137`, direct extraction
  `:138-187`, и обычная генерация: `rules = promptBuilder.build(...)` `:188-193`, решение с
  `rulesBlock`+`filterMask` `:194-199`.
* Поля запроса: `generation_run.dart:35` (`filterMask = FilterMask.empty`), `:71`, `:74` (`rulesBlock`),
  `:78` (`priorParsedIntent`), `copyWith` `:90-106`.
* **`<rules>` доезжает:** `request.rulesBlock` → `RoundGenerationScope.rulesBlock`
  (`generation_p_path.dart:610`, `:947`, `:1274`) → `UnitCardsGenerator.rulesBlock`
  (`:1473`, ctor `:78`, поле `:129-130`) → `CardsPartGenerator.rulesBlock` (`:192`, `:117`, `:138-139`) →
  `GenerationRequest.rulesBlock` (`cards_part_generator.dart:183`; поле `generation_request.dart:130-135`) →
  `buildGenerationUserContent(rulesBlock:)` (`card_generation_service.dart:214`) → `<rules>` в промпте
  (`generation_prompt.dart:96-102`). На packaged-пути `rulesBlock` **не** прокидывается
  (`packed_unit_cards_generator.dart:49-60,210-219`) — упаковка и UICE несовместимы.
* **`FilterMask` до генерации не доходит.** Единственный потребитель — repair:
  `generation_p_path.dart:668-670` → `round_loop.dart:1266-1270` (`mask: settings.filterMask`) →
  `CoverageRepairController.computeDeficit` (`coverage_repair_controller.dart:135-176`:
  `mask.apply(goldPlan)` `:143`, `invertCoverage` `:151`, `mask.allowsRepair` `:176`). В проде repair
  выключен (§5), значит маска **не влияет ни на что**; ограничения пользователя попадают к модели только
  текстом `<rules>`. Для W4 «`FilterMask` не даёт выйти за широту» — этого механизма в генерации
  **отсутствует**, маску нужно применять к концептам скелета до промпта/квоты.

## 7. Live-стенд и env-флаги

* Стенд: `test/live/generation_bench_live_test.dart` (714 строк). Док-блок с переменными — `:1-21`.
  Чтение env — `:361-398`: `DEEPSEEK_API_KEY` `:363`, `DEEPSEEK_MODEL` `:370`,
  `TEZO_BENCH_LABEL` `:369`, `TEZO_BENCH_SCENARIOS` `:371-375`, `TEZO_BENCH_IMAGES` `:376`,
  **`TEZO_BENCH_TWO_PHASE`** `:378`, `TEZO_BENCH_REPAIR_TARGETS` `:379-380`,
  `TEZO_BENCH_PROMPT` (v13/v15) `:383-386`, `TEZO_BENCH_BASE_HYBRID` `:387`,
  `TEZO_BENCH_BASE_ALREADY` `:388`, `TEZO_BENCH_N` `:390`, `TEZO_BENCH_WISHES` `:392-394`,
  **`TEZO_BENCH_PATCH`** (JSON `{стадия:{ключ:значение}}`) `:395-398`.
* Реализация патча и записи вызовов: `RecordingTransport` `:185-311` — определение стадии `stageOf`
  `:194-214` (по system prompt: critic/router/image_classifier/generation v13/v14/v15, иначе `other`),
  наложение патча `:222-239`, счётчики `:245-294`, сырой запрос/ответ `:297-310`.
* Прогон: `GenerationPPathRunner` со всеми швами `:480-514`, two-phase — `:499-510`
  (`enabled: true`, `baseReasoning: disabled` либо `hybridReasoning`), запрос `:524-537`,
  сводка `:576-634` (`stages` `:633`), артефакты `:635-661`, **запись `live_cost.jsonl`** `:662-696`,
  чек `expect(failure, isNull)` `:708`.
* Гейт живых тестов: `test/live/support/live_test_config.dart:26-71` (константы `TEZO_LIVE_*`, включая
  `TEZO_LIVE_TESTS` `:26`, `TEZO_LIVE_MAX_REQUESTS` `:38`, `TEZO_LIVE_MAX_COST_USD` `:41`),
  гейт `liveDetailedTestsSkipReason` `:490` (env `:505`, общий комментарий-гейт `:467`). Управляемый набор P-пути — `test/live/p_pipeline_live_test.dart`
  (env `:78-90`), бюджет/отчёт — `test/live/support/live_cost.dart`, `live_run_report.dart:404`
  (`TEZO_LIVE_REPORT`). Офлайн-стенд A/B — `tool/orch3/cost_bench/bench.dart:400-429`
  (флаги `CB_*` через `--dart-define`, `:72`), реестр «нельзя» — `tool/orch3/cost_bench/scenario.dart:57-113`.
* **Минимальный флаг W4 — `TEZO_BENCH_SKELETON=1`**, читать его в блоке `:361-398` после
  `twoPhase`-блока `:378-380` (новая строка ~`:381`) и использовать при сборке
  `GenerationPPathRunner` (`:480-514`) новым параметром `conceptSkeleton:`/`skeleton:`. Дополнительно:
  `stageOf` (`:194-214`) должен узнать system-prompt скелета (иначе вызовы попадут в `other` и сломают
  счётчик `stages` `:313-346,633`), а `summary` (`:576-634`) — получить счётчики
  `skeleton_calls/skeleton_concepts/skeleton_failures`. Стенд не должен включать флаг по умолчанию.

## 8. Какие существующие тесты потребуют правки при добавлении стадии скелета

Сгруппировано по причине. «Правка» = поведенческое ожидание изменится, если не сделать стадию
default-off/отдельным портом.

1. **Счётчики вызовов `PayloadCardCaller` (самая частая поломка, если скелет пойдёт тем же портом):**
   * `test/unit/api/generation/unit_cards_generator_concurrency_test.dart:67-69` — `httpCalls == 3`,
     `returnedCards == 6` (3 юнита × 1 вызов); +N skeleton-вызовов → RED;
   * `test/unit/api/generation/unit_cards_generator_hybrid_test.dart:180-196,223,232-240` — точный состав
     `caller.requests` и `reasoningOverride isNull` в прод-дефолте; лишние запросы ломают `hasLength(2)`;
   * `test/unit/api/generation/packed_unit_cards_generator_test.dart:85-87` — 8 юнитов = `caller.calls == 1`;
   * `test/integration/generation_p_path_wiring_test.dart:131,149` — `caller.requests hasLength(1)` на
     prompt-only/скане (скелет не должен запускаться без текста);
   * `test/integration/generation_p_path_test.dart:97-130` — каждый request обязан содержать `## [unit]`
     в `<materials>` и (для запросов с покрытием) `coverage != null`;
   * `test/integration/generation_p_path_injection_test.dart:90-96` — sealed значения offline-стенда:
     `base.callCount == 5`, `costCny ≈ 0.182745`, `tokensIn/Out`; любой лишний вызов (даже при
     включённом по умолчанию W4) → RED (тест под `TEZO_BENCH`, skip без него `:105`);
   * `test/unit/domain/generation/acceptance/round_loop_*` (`round_loop_test.dart:179,752-768`,
     `round_loop_exact_quantity_test.dart:128-160,153-159`) — фейковые генераторы считают вызовы/запросы
     волн. Если скелет ставить в **цикл**, а не в генератор, эти тесты массово RED.
2. **Байты/порядок промпта:**
   * `test/guards/prompt_prefix_stability_test.dart:68-116` — «между частями меняется ровно `<cards>`,
     между волнами — ровно `<coverage>`» (`:85-96`), порядок `<materials>→<images>→<outline>→<wishes>` и
     отсутствие `<task>/<cards>/<coverage>` в префиксе (`:99-115`). Скелет обязан быть **константой юнита**;
     при вставке в `<task>` между `<cards>` и `<coverage>` replaceFirst-ассерты (`:86-90`) сломаются;
   * `test/unit/api/generation/generation_prompt_units_test.dart:47-60` — «пустой список квот → промпт
     байт-в-байт прежний»; новый параметр со значением по умолчанию `null`/пусто обязан сохранять байты;
   * `test/unit/api/generation/prompt_test.dart:995-1040` — порядок `<coverage>` относительно `<cards>` и
     `<already_created>` (`:1024-1035`); при перестановке блоков — RED;
   * `test/unit/api/generation/card_generation_service_test.dart:1591-1633` — `<already_created>` и
     отсутствие блока при `null`; новый блок не должен появляться без данных.
3. **Шов two-phase/квоты:**
   * `test/generation/two_phase_generator_test.dart:55-66,68-91,93-134,136-168` — контракт
     `baseReasoning=disabled`, repair `reasoning=providerDefault`, `alreadyCreated` — W4 будет дополнять
     этот файл (или новый рядом);
   * `test/generation/targeted_coverage_repair_test.dart:100-118,120-154,156-179` — overshoot/маска;
     если W4 переиспользует `TargetedCoverageRepairSettings` новыми полями, `enabled=false` дефолт должен
     остаться неизменным.
4. **Guard/реестры/стенд:**
   * `test/orch3/cost_bench_smoke_test.dart:370-417` — `_expectLibUnchanged`: **любая** правка `lib/`
     (в т. ч. W4) роняет bench-режим до повторного «пломбирования»
     `orchestration/orch3/baseline/hashes_start.csv` (прецедент — `results/W1.3.md:48-53`);
   * `test/orch3/unsupported_registry_test.dart:17-31` — реестр `kUnsupportedFlags`, причина с `lib/…:N`
     и `length >= 11`; при появлении нового шва/флага — запись в `tool/orch3/cost_bench/scenario.dart:57-113`
     и проверка существования строки;
   * `test/live/generation_bench_live_test.dart` — `stageOf` `:194-214` (иначе `other`), `summary` `:576-634`,
     `live_cost` `:662-696`; без правок вызовы скелета потеряются в статистке, а `cost_per_accepted`
     поедет;
   * `test/live/p_pipeline_live_test.dart:92-200` — управляемый P-набор; если W4 включится по умолчанию,
     вырастут запросы/бюджет (`TEZO_LIVE_MAX_REQUESTS/COST`), тест станет «дороже контракта».
5. **Персистентность/resume (если скелет начнут сохранять):**
   * `lib/data/db/tables.dart:490-534` (`GenerationPlanUnits` — колонок скелета нет), `drift_schemas/*.json`
     (v1–v4), миграции `lib/data/db/app_database.dart`; тесты
     `test/unit/data/generation/drift_generation_plan_store_test.dart`, `round_loop_resume_test.dart:142`
     (`PlanUnitState(...)`) потребуют новых полей/шага миграции. Без сохранения скелета `resume`
     (см. §5) останется без него — это надо зафиксировать явной ограниченностью, а не забыть.
6. **Архитектура:** новые файлы домена не должны импортировать dio/drift/Flutter
   (`test/guards/architecture_test.dart:15-56`, `:112-147`); HTTP-вызыватель скелета — в `lib/api/…`
   (образец `http_card_critic.dart`, который импортирует `json_schema` только у себя, `:14`).

## 9. Минимальный дизайн W4

### 9.1 Где ставить вызов скелета

**Рекомендация:** внутри `UnitCardsGenerator._generateUnit` — **перед** `while (remaining > 0)`
(`lib/api/generation/unit_cards_generator.dart:295-297`), ровно один reasoning-вызов на юнит за прогон,
с кэшем `Map<String, ConceptSkeleton>` рядом с `_generatedFrontsByUnit` (`:134-140`) и
`_reasoningStartedUnits` (`:142-146`). Причина: именно здесь живёт материал юнита (`:260-262`), конкуренция
по юнитам (`:197-217`) и повторные части/волны одного юнита — кэш исключает повторный reasoning на
topUp/expanded/redistribution. Это также не ломает `round_loop`-тесты (фейковые генераторы не меняются).

Альтернатива (хуже): отдельный проход в `GenerationPPathRunner._runMaterials` после квот (после
`generation_p_path.dart:469`) и до `loop.run()` (`:673`) — тогда нужно дублировать прокидку в `resume`
(`:1308-1349`) и в `PackedUnitCardsGenerator` (которого в проде нет, но шов есть) и теряется связь
«скелет ↔ юнит» при повторных волнах.

**Куда НЕ ставить:** в `GenerationRoundLoop` (иначе меняются контракты волн и тесты §8.1),
в `_generatorFor` (`:1429-1475` — там нет текста/цикла), в prompt-only (`:892-1069`; синтетический юнит
`kPromptOnlyUnitId` `:112` без текста — скелет не из чего строить; тест `generation_p_path_wiring_test.dart:131`
это зафиксирует).

### 9.2 Как передать скелет в наливку

Новый необязательный канал, повторяющий путь `rulesBlock`:
1. домен: `lib/domain/generation/plan/concept_skeleton.dart` — `ConceptSkeleton`/`SkeletonConcept{id,text,kind}`;
   `kind` — существующий `TargetKind` (`coverage_element.dart:12-44`) либо `KnowledgeUnitKind`
   (`knowledge_map.dart:13-47`); валидация: `text` — дословный якорь ≤ 120 симв. (ограничение
   `CoverageElement.anchor`, `coverage_element.dart:87-93`), иначе карточки не пройдут provenance.
2. порт: `abstract interface class ConceptSkeletonCaller` (рядом с `PayloadCardCaller`,
   `payload_card_caller.dart:27-37`), HTTP-реализация — по образцу `http_card_critic.dart:39-160`
   (`adapter.buildRequest(..., responseSchema: skeletonSchema, temperature: 0, reasoning:
   ReasoningMode.providerDefault)`, `maxOutputTokens` 2048–4096 под 600–1000 ответа + reasoning;
   `reasoning` НЕ `disabled` — это и есть «один reasoning-вызов на юнит»);
3. промпт: `GenerationRequest.skeleton` (поле рядом с `rulesBlock`, `generation_request.dart:130-135`);
   `CardsPartGenerator.generate(skeletonBlock:)` (`cards_part_generator.dart:150-186`);
   `UnitCardsGenerator` получает `ConceptSkeletonCaller?`/`Map<String, ConceptSkeleton>` и
   `baseReasoning: ReasoningMode.disabled` для наливки;
4. `buildGenerationUserContent` — новый параметр `skeletonBlock` (`generation_prompt.dart:42-56`) и вставка
   в `:103` (после `</rules>`, до `<task>`): `<skeleton>\n- <id> | <kind> | <text>\n…</skeleton>`;
   при `null`/пустом — байты промпта не меняются (guard `test/unit/api/generation/generation_prompt_units_test.dart:47-60`);
5. `CardGenerationService` прокидывает `skeleton: request.skeleton` в сборщик (`:200-216`);
6. квота «≥ 1 карточка на концепт»: не ломать GH-02 `Σквот == N` — либо кап скелета до `N`
   (≤ 1 концепт на карточку) и `Σ conceptQuota == N` (`quota_planner.dart:168-175,237-242`), либо
   назвать это overshoot-ом как repair (`round_loop.dart:1280`) и не выдавать за `Σ==N`. Минимальный
   вариант: скелето-осознанная раскладка внутри `planQuotas`/нового `SkeletonQuotaPlanner`, где
   `Σ target == N` сохраняется, а «≥1 на концепт» выполняется только при `N ≥ #concepts`.
7. `FilterMask` применить к скелету **до** промпта: `request.filterMask.apply(conceptRefs)`
   (`filter_mask.dart:176-184`) и не пропускать запрещённые типы в `<skeleton>`; сегодня маска живёт только
   в repair (§6), поэтому это новое место применения — осознанный перенос.

### 9.3 Какой один env-флаг нужен стенду и где читать

`TEZO_BENCH_SKELETON=1` — читать в `test/live/generation_bench_live_test.dart` в блоке env
после `twoPhase`-блока `:378-380` (новая строка ~`:381`), использовать при сборке
`GenerationPPathRunner` `:480-514` (новый параметр скелета) и при классификации стадии в `stageOf`
(`:194-214`). В `summary` (`:576-634`) добавить `skeleton_*`; `live_cost.jsonl` заполнится сам по строкам
calls (`:662-696`) — **этот файл пишет только Implementer при прогоне, не аудитор**.

### 9.4 Что Implementer обязан изменить (файлы/строки)

Новые файлы:
* `lib/domain/generation/plan/concept_skeleton.dart` (+ настройки `ConceptSkeletonSettings`, по образцу
  `targeted_coverage_repair.dart:33-104`, но **без** `enabled`-семантики repair);
* `lib/api/generation/http_concept_skeleton_caller.dart` (образец `http_card_critic.dart:39-160`);
* `lib/api/prompts/concept_skeleton_prompt.dart` + `docs/prompts/concept-skeleton-v1.txt` (паттерн
  байтовой сверки — `test/unit/api/generation/prompt_test.dart:437`).

Правки существующих:
* `lib/api/generation/generation_p_path.dart` — ctor/поле шва (после `:228`/`:300`), `_generatorFor`
  `:1460-1474` (передать caller/настройки в `UnitCardsGenerator`; учесть `:1444` — упаковка несовместима),
  `_promptVersions` `:1674-1685` (`'skeleton': conceptSkeletonPromptVersion`), `_runMaterials` (готовность
  квот `:445-469`), `resume` `:1308-1349` (явно решить: скелет не персистится → перегенерация/выключение),
  отчёт `_reportOf` `:1987-2085` и `_buildRunResult` `:2087-2136` (счётчики);
* `lib/api/generation/unit_cards_generator.dart` — ctor `:66-80`, поля `:121-146`, `_generateUnit`
  `:248-365` (вызов скелета + `baseReasoning=disabled` + `skeletonBlock` в `unitParts.generate` `:320-329`);
* `lib/api/generation/cards_part_generator.dart` — ctor `:110-118`, `generate` `:150-186`
  (`skeletonBlock` в `GenerationRequest`);
* `lib/domain/generation/generation_request.dart` — новое поле рядом с `:130-135`;
* `lib/api/generation/generation_prompt.dart` — параметр `:42-56`, вставка блока `:103`;
* `lib/api/generation/card_generation_service.dart` — `:200-216` проброс `skeleton`;
* `lib/domain/generation/generation_report.dart` — счётчики `:181-190`/`:509-518` (по образцу
  `coverageRepair*`), `lib/domain/generation/generation_run.dart` — `:307-345,377-430` (по вкусу DoD);
* `test/live/generation_bench_live_test.dart` — `:194-214`, `:378`, `:480-514`, `:576-634`;
* `tool/orch3/cost_bench/bench.dart` — только если нужен офлайн-флаг (`:400-429`);
  `tool/orch3/cost_bench/scenario.dart:57-113` — запись в `kUnsupportedFlags` (тогда
  `test/orch3/unsupported_registry_test.dart:17-31`).

Не менять: `app_providers.dart:553-581` — production остаётся без скелета (D-032: без live-замера не
включаем); `targetedCoverageRepair` остаётся не переданным (`enabled=false`).

### 9.5 Какие тесты писать RED первыми

1. `test/unit/api/generation/concept_skeleton_prompt_test.dart` — `<skeleton>` стоит после `</rules>`/
   `</wishes>` и до `<task>`; при `null` промпт **байт-в-байт** прежний (эталон —
   `test/unit/api/generation/generation_prompt_units_test.dart:47-60`).
2. `test/unit/api/generation/concept_skeleton_caller_test.dart` — HTTP-вызыватель: запрос уходит с
   reasoning `providerDefault` (в теле OpenAI-compatible нет `thinking`/есть `enabled`), схема ответа
   `{"concepts":[…]}`, кривой ответ → пустой скелет (fail-open), `maxOutputTokens` покрывает 600–1000.
3. `test/generation/concept_skeleton_w4_test.dart` — один skeleton-вызов на юнит за прогон (2 волны → 1
   вызов), наливка всех частей с `reasoningOverride == ReasoningMode.disabled`, в каждом запросе
   `skeleton` с N концептами и `<cards>` ≥ N (или документированный кап), кэш переживает волны.
4. `test/unit/domain/generation/concept_quota_test.dart` — `Σквот == N` (GH-02) сохраняется;
   «≥1 карточка на концепт» при `N ≥ #concepts`; `FilterMask.apply` убирает запрещённые виды концептов
   **до** промпта и квоты; `PlanInfeasible` не появляется из-за скелета.
5. `test/integration/concept_skeleton_p_path_test.dart` — сквозь `GenerationPPathRunner` с фейковыми
   портами: число скелет-вызовов = числу юнитов, число наливочных вызовов равно прогону без скелета,
   prompt-only/скан не делает скелет, `resume` ведёт себя по зафиксированному решению, счётчики в
   `GenerationReport`/`GenerationRunResult`, **production-проводка**: `GenerationPPathRunner` без
   параметра скелета = прежние байты/вызовы (регресс GH-02/S1).
6. Расширение `test/guards/prompt_prefix_stability_test.dart` — скелет-кейс: префикс стабилен внутри
   частей юнита, между частями меняется только `<cards>`, между волнами — только `<coverage>`.
7. (Стенд, RED-прогон делает Implementer) — `TEZO_BENCH_SKELETON=1`:
   `stages.skeleton.calls == units`, `skeleton_concepts > 0`, `accepted/coverage` в `summary.json`,
   нулевой `llm_errors` по стадии.

## 10. Риски и ограничения (для П6/allowlist)

1. **Префиксное кэширование:** скелет — контент юнита; он обязан быть одинаковым для всех частей/волн
   юнита (материал уже рендерится один раз, `unit_cards_generator.dart:260-262`). Перегенерация на волну
   сломает кэш и добавит стоимость.
2. **`resume`:** скелет в снимке не хранится (`tables.dart:490-534`, `drift_schemas/` v1–v4), а resume
   уже не передаёт two-phase настройки (`generation_p_path.dart:1308-1349`). Без решения (перегенерация с
   reasoning или явное «скелет не восстанавливается») W4 на «Продолжить» будет либо дороже, либо
   неполным.
3. **`≥1 карточка на концепт` vs GH-02:** инвариант `Σквот == N` (`quota_planner.dart:237-242`,
   `quota_contract.dart:98-105`) и `accepted ≤ planned` (`round_loop.dart:1109-1114`) нельзя обходить
   молча; overshoot разрешён только repair-фазе (`round_loop.dart:1280`) и остаётся выключенным.
   Если #concepts > N — правило «≥1» невыполнимо, нужен явный кап и объяснение в отчёте.
4. **Дедуп по скелету невыразим в схеме A8.4** (`additionalProperties: false`,
   `card_json_schema.dart:92,108,116`; `GeneratedCard` без `conceptId`, `generated_card.dart:93-118`).
   Минимум — лексическое покрытие (`coverage_state.dart:257-312`) + `NearDuplicateIndex`
   (`near_duplicate_stage.dart:46-63`); расширение схемы — отдельное решение, не W4-min.
5. **`FilterMask` сегодня — только repair** (`coverage_repair_controller.dart:135-176`); перенос её на
   скелет меняет семантику `invertCoverage`/`excludedFromRepair` (`filter_mask.dart:149-192`) — нужен
   явный контракт, иначе UICE-тесты (`test/intent/intent_router_test.dart:84-195`,
   `test/generation/targeted_coverage_repair_test.dart:120-154`) разойдутся с новым поведением.
6. **`max_tokens` reasoning-вызова:** резерв 4500 токенов применяется только при включённом reasoning в
   карточных частях (`cards_part_generator.dart:230-243`); скелет-вызыватель должен задать свой лимит
   (600–1000 ответа + reasoning), иначе обрыв → пустой скелет (fail-open) и потеря широты — ровно та
   ошибка, которую W4 лечит.
7. **Sealed бенч-константы:** `test/integration/generation_p_path_injection_test.dart:90-102` и
   `test/orch3/cost_bench_smoke_test.dart:370-417` — при включении W4 по умолчанию числа/хеши придётся
   пере-пломбировать; это не «правка тестов ради зелёного», а смена baseline — фиксируется в отчёте
   Implementer.
8. **`live_cost.jsonl`:** пишется только стендом (`generation_bench_live_test.dart:695-696`); W4-замер
   обязан идти через стенд с флагом, ручные прогоны не должны трогать файл.

## 11. Сводка «есть / отсутствует»

| Элемент W4 | Статус | file:line |
|---|---|---|
| reasoning-вызов на юнит | **отсутствует** | — |
| скелет концептов (`{"concepts":…}`) | **отсутствует** | — |
| блок `<skeleton>` в промпте | **отсутствует**; точка вставки готова | `generation_prompt.dart:103` |
| наливка reasoning off | есть канал `baseReasoning`, в проде `null` | `unit_cards_generator.dart:308-310`; `generation_p_path.dart:1469` |
| квота ≥1 на концепт | есть только `Σ==N` без концептов | `quota_planner.dart:168-175,237-242` |
| дедуп по скелету | **отсутствует**; есть near-dup/coverage | `near_duplicate_stage.dart:46-63`; `coverage_state.dart:257-312` |
| `FilterMask` в генерации | **отсутствует** (только repair, выключен) | `generation_p_path.dart:668-670`; `round_loop.dart:1269` |
| двухфазный шов | есть, repair `enabled=false` | `targeted_coverage_repair.dart:33-104`; `generation_p_path.dart:1443-1474` |
| live-стенд + env-флаги | есть; флаг W4 отсутствует | `generation_bench_live_test.dart:361-398` |
| персистентность скелета | **отсутствует** | `tables.dart:490-534` |
