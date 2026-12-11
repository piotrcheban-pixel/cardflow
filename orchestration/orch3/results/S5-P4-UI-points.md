# S5-P4-UI · Auditor (read-only) — карта UI Ц5 «Что я понял»

**Роль:** Auditor, только чтение. **Задача:** S5-P4-UI — табло `orchestration/orch3/ORCH3_TASK_BOARD.md:94`
(строка `S4-UI5`, статус `todo`); контекст дыр — `orchestration/orch3/S4-RECALL.md:49` (G-4).
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm). **Дата:** 2026-12-11.
**Изменено:** ровно один файл — этот отчёт. `lib/**`, `test/**`, `tool/**` не менялись; git-мутаций,
live-вызовов, запусков тестов/сборок не было (стенд пишет `orchestration/orch3/live_cost.jsonl`,
`test/live/generation_bench_live_test.dart:695-696`).
**Метод:** `read`/`grep`/`glob` по текущему дереву; все номера строк — по текущим файлам.

## 0. Резюме: что есть и чего нет

| Элемент Ц5 | Статус | file:line |
|---|---|---|
| Решение UICE (`UicePreflightDecision`) | есть, но наружу не выходит | `lib/api/generation/uice_preflight.dart:24-70` |
| `ValidationAmbiguous` в экране | **отсутствует** (превращён в `GenerationException.details`) | `lib/api/generation/generation_runner.dart:106-114` |
| `IntentParseResult` в экране/предпросмотре | **отсутствует** (только внутри раннера) | `generation_runner.dart:142-151`; `lib/domain/generation/generation_run.dart:78` |
| Показ `intentAmbiguous`/`intentOutOfDomain` | **снекбар** (исчезает), без reasonCode/подсказок | `lib/ui/generation/generation_screen.dart:961-980` |
| `validationReasonMessage` (reasonCode → ARB) | **есть, но не используется нигде** | `lib/ui/generation/generation_error_message.dart:81-99` |
| 6 ARB-ключей `generationIntentReason*` | есть | `lib/l10n/app_ru.arb:1274-1297` |
| Лист/баннер «Что я понял» | **отсутствует** (ни виджета, ни листа; «Что я понял» встречается только в комментариях) | `generation_error_message.dart:77`; `ambiguity_conflict_validator.dart:52-53` |
| Данные для листа (mode/scope/types/rules/audit) | есть в решении, но UI их не получает | `uice_preflight.dart:48-66` |
| `needsHumanReview`-пары в UI | **отсутствуют** (отбрасываются в preflight) | `uice_preflight.dart:164-190` |
| Нижние листы на экране генерации | **отсутствуют** (только `showAppDialog` ×4) | `generation_screen.dart:1085,1140,1225,1250` |
| Нижний лист на предпросмотре | есть («Почему?») | `generation_preview_screen.dart:2083` |

## 1. Где `UicePreflight.evaluate` возвращает решение и что доступно наружу

### 1.1 Кто и когда вызывает

* Единственный production-вызов — `PPathGenerationRunner.run`
  (`lib/api/generation/generation_runner.dart:103-105`), т.е. **на каждый запуск генерации**, до платных
  вызовов. Поле `uicePreflight` инжектируется с дефолтом `const UicePreflight()` (`:82,86`).
* `retryFailed` сводится к `run` (`:155-162`), `resume` **preflight не вызывает** (`:181-193`) — контракт
  P7.3/ADR-076: документ не парсится.
* `generationRunnerProvider` (`lib/ui/state/app_providers.dart:524-529`) создаёт раннер **без** аргумента
  `uicePreflight`, т.е. production работает на `const UicePreflight()` с дефолтным роутером.
* **Роутер preflight — без LLM**: `UicePreflight.router` объявлен как `const IntentRouter()` и это
  документировано как «локальные правила; LLM-классификатор не включён — экономия»
  (`uice_preflight.dart:76,82`); дефолт `IntentRouter.classifier == null` (`lib/core/intent/intent_router.dart:99,102`),
  и `routeWithLlm` при `classifier == null` сразу отдаёт локальный результат (`:136-141`). Практический
  вывод: **`evaluate` детерминирован и офлайновый** — его можно звать из UI, не тратя деньги; платится
  только CPU (`DocumentStructureAnalyzer.analyze`, `uice_preflight.dart:104`).

### 1.2 Поля решения (`UicePreflightDecision`, `uice_preflight.dart:24-70`)

| Поле | Строка | Что внутри | Доступно ли наружу (за пределами `run`) |
|---|---|---|---|
| `parsed` (`IntentParseResult?`) | `:48` | `constraints`, `mode`, `extractionPattern`, `filterMask`, `segmentedPlan`, `validation`, `confidence`, `isGenerationRequest`, `auditTrail` (`lib/core/intent/intent_parse_result.dart:28-56`) | **нет**: уходит только в `request.copyWith(priorParsedIntent:)` (`generation_runner.dart:146`), а поле `priorParsedIntent` (`generation_run.dart:78`) **нигде не читается** (`grep` по `lib/`: только запись `:146` и объявление) |
| `rejected` (`ValidationAmbiguous?`) | `:51` | `reasonCode`, `userMessage`, `suggestedFixes` (`lib/core/intent/ambiguity_conflict_validator.dart:55-68`) | **нет как объект**: маппится в `GenerationErrorCode` + `details` (`generation_runner.dart:106-114`) |
| `directCards` (`List<GeneratedCard>?`) | `:54` | готовые карточки direct extraction | **да, но только как карточки** результата (`generation_runner.dart:115-141`); пары и `needsHumanReview` теряются |
| `rulesBlock` (`String?`) | `:57` | `<rules>` для промпта | **нет** в UI; уходит в `request.copyWith(rulesBlock:)` (`:144`) → `GenerationRequest.rulesBlock` (`lib/domain/generation/generation_request.dart:131`), читается `card_generation_service.dart:214` |
| `filterMask` (`FilterMask`) | `:60` | `excludedFromGoldPlan`, `excludedFromRepair`, `invertCoverage` (`lib/core/intent/filter_mask.dart:138-160`) | **нет** в UI; уходит в `copyWith(filterMask:)` (`:144`) |
| `audit` (`List<String>`) | `:63` | строки вида `pairing.done pairs=… review=… llm_calls=0` (`uice_preflight.dart:186`, `lib/core/generation/generation_orchestrator.dart:450-453`) | **нет**: `decision.audit` не читается ни в `lib/`, ни в `test/` (проверено `grep`); в `GenerationAuditLog` не пишется |
| `bypass` | `:66` | UICE не применялся | нет |
| `directEmpty` | `:69` | direct extraction нашёл 0 пар | да косвенно: `extractionNotFound` (`generation_runner.dart:117-119`) |

### 1.3 Что теряется по дороге

1. `suggestedFixes` — **отсутствует** в канале UI: в исключение кладётся только `userMessage`
   (`generation_runner.dart:112`), а `GenerationException.details` не показывается
   (`generation_error.dart:148-149`: «не показывается пользователю»).
2. `reasonCode` — **теряется**: превращается в один из двух кодов ошибки
   (`generation_runner.dart:108-111`), т.е. из 6 причин в UI различимы только 2 (и то текстом).
3. `audit`/`confidence` — **отсутствуют** в любом UI; `GenerationAuditLog` заполняется экраном и
   HTTP-роутером пожеланий (`generation_screen.dart:843-865`, `lib/api/generation/http_intent_resolver.dart`),
   UICE-строк там нет.
4. `needsHumanReview` пары — **отбрасываются** (см. §5.2).

## 2. Как `IntentParseResult` и `ValidationAmbiguous` попадают в экран генерации

### 2.1 Проводка (фактическая, не желаемая)

```
_generate()  [generation_screen.dart:720-813]
  → GenerationRunRequest(...)  [:796-807]         (поля: documents/images/documentImages/
                                                   account/deckName/wishes/requestedCards/targetDeckId)
  → runner.run(request)  [:876-891]
       PPathGenerationRunner.run  [generation_runner.dart:98-152]
         → uicePreflight.evaluate(request)         [:103-105]
         → rejected != null ? throw GenerationException(code, details: userMessage)  [:106-114]
         → directCards != null ? GenerationRunResult(...) + progress(receiving) : return  [:115-141]
         → path.run(request.copyWith(filterMask, rulesBlock, priorParsedIntent))     [:142-151]
```

**Вывод:** `IntentParseResult` и `ValidationAmbiguous` **не попадают в экран генерации** — они
превращаются в `GenerationErrorCode.intentAmbiguous` / `.intentOutOfDomain`
(`lib/domain/generation/generation_error.dart:119-124`) и строку ARB. Это подтверждается и
`test/integration/uice_preflight_test.dart:65-173`: контракт проверяется на уровне `UicePreflight`,
не UI.

### 2.2 Что доходит до UI

* `GenerationException`, пойманный в `_executeGeneration` (`generation_screen.dart:961-980`): показывается
  `generationErrorCodeMessage(l10n, error.code, …)` — **снекбаром** (`showAppMessage`,
  `lib/ui/decks/deck_actions.dart:32-45`).
* `result.fatalErrorCode` при непустых карточках (`generation_screen.dart:908-917`) — та же строка ARB.
* `GenerationRunResult` **не несёт намерения**: поля перечислены `lib/domain/generation/generation_run.dart:349-504`,
  поля `intent`/`parsed`/`reviewPairs` среди них нет.
* Экран предпросмотра **не получает намерения вообще**: `GenerationPreviewScreen(request, result)`
  (`lib/ui/generation/generation_preview_screen.dart:70-87`) — `grep` по файлу даёт 0 совпадений на
  `intent|Intent|Ambiguous|reasonCode|needsHumanReview|Pairing`.
* Тонкость: `widget.request.priorParsedIntent` в предпросмотре **всегда `null`** — раннер ставит поле
  на **копии** запроса (`generation_runner.dart:142-151`), а экран передаёт в предпросмотр исходный
  объект (`generation_screen.dart:1168-1186`, `_openPreview(request, result)`).

### 2.3 Провайдеры и контракты

| Что | file:line |
|---|---|
| `generationRunnerProvider` (`Provider<GenerationRunner>`) | `lib/ui/state/app_providers.dart:524-529` |
| `generationPPathProvider` | `:533-581` |
| `generationPlanStoreProvider` | `:519-521` |
| `generationAuditLogProvider` | `:396-411` |
| `generationDiagnosticsProvider` | `:413-415` |
| `generationTechnicalUiProvider` (гейт техдеталей, ADR-090) | `lib/ui/generation/generation_technical_ui.dart:31-42` |
| `GenerationRunRequest` | `lib/domain/generation/generation_run.dart:24-109` |
| `GenerationRunResult` | `:307-504` |
| `GenerationProgress` (фазы `chunking/sending/receiving`) | `:148-190` |
| `GenerationResumeInfo` | `:111-146` |

Прецедент «специальный тип исключения для особого UI» уже есть: `AmbiguousWishesException`
(`lib/domain/generation/generation_error.dart:176-183`) ловится до общего обработчика
(`generation_screen.dart:949-960`) и открывает свой диалог (`:1083-1112`). Это готовая форма для
`intent*`-отказа.

## 3. Где сейчас отображаются `intentAmbiguous`/`intentOutOfDomain`

### 3.1 Текущий путь

| Шаг | file:line |
|---|---|
| маппинг кода в строку | `lib/ui/generation/generation_error_message.dart:66-68` |
| строки ARB | `lib/l10n/app_ru.arb:1266-1272` |
| показ | `generation_screen.dart:972-980` → `showAppMessage` (`lib/ui/decks/deck_actions.dart:32-45`) |
| в предпросмотре (если прогон дошёл) | `generation_preview_screen.dart:570-583` (`generationPreviewFatal`) и `:287-298` (retry) |
| причина сбоя фрагмента | `lib/ui/generation/generation_failure_message.dart:43-48` |

**Чего нет:** `reasonCode` (все 6 причин схлопнуты в 2 кода), `userMessage` конкретной причины,
`suggestedFixes`. Сообщение исчезает через несколько секунд (снекбар) — пользователь не успевает
прочитать подсказки, а повторного входа к ним нет.

### 3.2 Что уже готово для баннера

* `validationReasonMessage(AppLocalizations, ValidationReasonCode)` — **есть**, `switch` без `default`
  по всем 6 кодам (`lib/ui/generation/generation_error_message.dart:81-99`). Импортирует
  `ValidationReasonCode` из `lib/core/intent/ambiguity_conflict_validator.dart:12-34`.
* Тест-контракт уже написан и зелёный: `test/ui/generation/intent_reason_message_test.dart:36-85`
  (6 кодов, непустые строки, без машинного имени кода в тексте, все 6 текстов различны).
* ARB-геттеры сгенерированы: `lib/l10n/app_localizations.dart:1709-1739`;
  реализация — `lib/l10n/app_localizations_ru.dart:1018-1040`.
* **Важно:** `validationReasonMessage` сегодня **не вызывается ниоткуда** (`grep` по репозиторию:
  определение + тест). Это готовый, но мёртвый API — его и нужно подключить в листе Ц5
  (комментарий прямо это декларирует: `generation_error_message.dart:77-80`).

### 3.3 Что нужно, чтобы показать `reasonCode + userMessage + suggestedFixes`

1. **Доставить объект** `ValidationAmbiguous` до UI. Минимально — один из двух путей:
   * **A (рекомендуется):** новое исключение `IntentRejectedException extends GenerationException`
     в `lib/domain/generation/generation_error.dart` (рядом с `AmbiguousWishesException:176-183`),
     поля `reasonCode`, `userMessage`, `suggestedFixes`; бросать его в `generation_runner.dart:106-114`
     вместо «плоского» `GenerationException` (код ошибки для `generation_jobs` сохраняется);
     ловить в `_executeGeneration` **до** общего `on GenerationException` (`generation_screen.dart:961`)
     и открывать лист.
   * **B (альтернатива):** экран сам вызывает `uicePreflight.evaluate` до `runner.run` и блокирует
     запуск. Плюс — «превью» до нажатия денежной кнопки; минус — preflight считается дважды
     (в UI и в раннере) и **меняется поведение всех widget-тестов** экрана: сегодня
     `FakeGenerationRunner` вообще не проходит preflight, а с B экран начнёт отвергать часть
     фикстурных пожеланий до вызова фейка (см. §7.3).
2. **Текст**: заголовок — `validationReasonMessage(l10n, reasonCode)` (ARB, 6 ключей);
   подробность — `userMessage`; список — `suggestedFixes` (1–3 пункта, гарантированно непустые:
   `test/intent/s5_contract_alignment_test.dart:113-201`).
3. **Где показать**: лист (`showAppDetentSheet`/`showAppSheet`) вместо снекбара — §4.3/§8.2.
4. **Действие**: «Уточнить пожелание» → закрыть лист и `_wishesFocus.requestFocus()` (тот же приём,
   что `generation_screen.dart:1109-1111`).

### 3.4 Решение, которое нужно зафиксировать (domain-литералы)

`userMessage` и `suggestedFixes` — **русские литералы в `lib/core/`**
(`lib/core/intent/ambiguity_conflict_validator.dart:96-214`, в т.ч. внедрённые числа:
«В документе 3 раздела, а запрос ссылается на несуществующие: 99», `:185-194`). Показ их в UI
означает текст, не проходящий через ARB. Guard `ru_strings_test` это **не поймает** — он сканирует
только `lib/ui` (`test/guards/ru_strings_test.dart:174-198`), а в виджете литерала не будет
(`Text(ambiguous.userMessage)`).

Варианты (нужен один, в `ORCH3_DECISIONS.md`):

* **D1 (рекомендуется):** заголовок и «как исправить» — ARB (`validationReasonMessage` + новые ключи
  заголовков), `userMessage` — «подробность» под заголовком (несёт конкретику: номера разделов,
  числа), `suggestedFixes` — пункты. Явно записать: «доменный `userMessage` показывается как
  подробность; в release он не редактируется и не содержит секретов».
* **D2:** перенести `userMessage`/`suggestedFixes` в ARB с плейсхолдерами — дорого (6 причин ×
  переменные значения собираются в `validator`, а не в UI) и ломает уже принятый контракт P0
  (`ORCH3_DECISIONS.md:266-272`, D-038).

## 4. Где экран/лист генерации принимает параметры и куда встроить лист

### 4.1 Параметры запуска (поля и геттеры)

| Параметр | Виджет / геттер | file:line |
|---|---|---|
| материалы (файлы, зона) | `generation-attach-zone` | `generation_screen.dart:1551-1586` |
| разобранные документы | `_parsedDocuments` | `:312-316` |
| вложения/страницы скана | `_attachments` | `:319-325` |
| изображения из файлов | `_scanDocumentImages` | `:328-330` |
| имя колоды | `generation-deck-name` / `_deckNameController` | `:1640`; контроллер `:129` |
| целевая колода | `generation-target-deck` | `:1651-1673` |
| число карточек | `generation-cards-count` / `_requestedCards` | `:1676`; геттер `:344-353` |
| «авто» количество | `generation-count-auto` | `:1702` |
| пожелания | `generation-wishes` / `_wishesController` | `:1740`; контроллер `:128` |
| фокус пожеланий | `_wishesFocus` | `:132` |
| смена модели | `generation-model-change` | `:1785` |
| фикс модели | `generation-model-fixed` | `:1852` |
| оценка токенов | `generation-estimate` | `:1900` |
| строка плана | `generation-plan-preview` | `:1909` |
| невыполнимость плана | `generation-plan-invalid` | `:1918-1926` |
| предупреждения плана | `_planWarningWidgets` | `:2048-2074` |
| аккаунт провайдера | `_requestAccount` | `:258` |

### 4.2 Точки запуска

| Что | file:line |
|---|---|
| нижняя панель действий (прогресс/кнопка) | `generation_screen.dart:1410-1506` |
| кнопка «Сгенерировать» (`generation-start`) | `:1467-1490` |
| причина блокировки (`generation-start-hint`) | `:1492-1503` |
| подсказка тарифа над кнопкой (прецедент «вставки перед запуском») | `:1452-1458` |
| `_generate()` (валидации → запрос → запуск) | `:720-813` |
| гейт невыполнимого плана до запуска (прецедент «блокируем до траты») | `:786-795` |
| `_executeGeneration()` (прогресс/отмена/разбор исхода) | `:831-1009` |
| `_openPreview()` → `GenerationPreviewScreen` | `:1168-1186` |
| предпросмотр: верхние баннеры | `generation_preview_screen.dart:754-757` (`GenerationResultSummaryView` `:756`, `_statusWidgets` `:757`) |
| предпросмотр: `_statusWidgets` (постоянные плашки) | `:553-649` |
| нижняя панель предпросмотра/импорт | `:440` (`_import`), `_RunReportSummary` `:1056-1063` |

### 4.3 Куда встроить лист «Что я понял» (рекомендация)

**Основная точка — форма экрана генерации, между блоком параметров и разделом «3. Модель»:**
`generation_screen.dart:2005-2012` (после `parameters` `:2008`, перед
`GenerationSectionLabel(label: l10n.generationSectionModel)` `:2010`). Вставка — компактная
интерактивная панель `AppPanel(onTap: _openIntentSheet, semanticLabel: …)`
(`lib/ui/components/app_surfaces.dart:10-93`; `semanticLabel` `:86-91`) с одной строкой-сводкой и
`trailing`-иконкой раскрытия.

**Почему не в нижнюю панель `_buildActions`:** это `Column` без прокрутки
(`generation_screen.dart:1445-1504`) внутри `bottomNavigationBar` (`:1333-1365`); добавление
многострочной сводки при `textScale 1.5` на 390 px даёт риск переполнения, а панель на телефоне уже
держит подсказку тарифа (`:1452-1458`), кнопку (`:1468`) и причину блокировки (`:1492-1503`).

**Лист:** `showAppDetentSheet` (`lib/ui/components/app_dialogs.dart:347-414`) — это правило проекта для
длинных списков (72 % → 92 %, свайп вниз закрывает; AGENTS §«Мобильные правила TASK 04»); для
короткого отказа достаточно `showAppSheet` (`:298-332`). Одна компактная ручка —
`AppSheetHandle` (`:189-218`), стандартная `showDragHandle` отключена (`:306,365`).
Заголовок — `AppSheetHeader` (`:221-286`).

**Вторая точка (отказ):** из `_executeGeneration`, вместо снекбара
(`generation_screen.dart:972-980`) — тот же лист в режиме «запрос нужно уточнить»; первичное действие
— «Уточнить пожелание» → `_wishesFocus.requestFocus()` (прецедент `:1109-1111`).

**Третья точка (опция, §5.3):** экран предпросмотра — панель после
`GenerationResultSummaryView` (`generation_preview_screen.dart:756`).

### 4.4 Ограничения по месту

* На экране генерации **нет ни одного нижнего листа** (только `showAppDialog` ×4:
  `generation_screen.dart:1085,1140,1225,1250`) — лист будет первым, тесты ключей пишутся с нуля.
* На предпросмотре лист есть — «Почему?» (`generation_preview_screen.dart:2075-2123`), его можно
  копировать по структуре (включая `close` по тапу на барьер в тестах,
  `test/widget/generation/generation_why_source_test.dart:106-110`).

## 5. Extraction-сценарий: где возвращаются карточки и как показать пары с `needsHumanReview`

### 5.1 Два extraction-движка (не путать)

| Движок | Кто вызывает | `needsHumanReview` |
|---|---|---|
| **UICE direct extraction**: `PairingPipeline.buildPairs` (`lib/core/document/pairing_pipeline.dart:79-100`) ← `GenerationOrchestrator._runDirectExtraction` (`lib/core/generation/generation_orchestrator.dart:397-469`) ← `UicePreflight.evaluate` (`uice_preflight.dart:142-191`) | первый: preflight в `run` (при `wishes`+текст+confidence ≥ 0,75) | **есть** (`pairing_pipeline.dart:30,46-47`; `orchestrator.dart:431-437`) |
| **P-путь extraction**: `extractQuestionAnswerPairs` (`lib/domain/generation/extraction/qa_extractor.dart`) ← `_runExtraction` (`lib/api/generation/generation_p_path.dart:821-932`) при `detectExtractionIntent(wishes) != null` (`:432`; детектор — `lib/domain/generation/extraction/extraction_intent.dart:89-108`) | второй: если preflight ушёл в `bypass` | **отсутствует** — `QaPair` (`qa_extractor.dart:17-56`) флага не имеет, все пары пакуются в карточки `extractionCardsOf` (`extraction_cards.dart:17-37`) |

### 5.2 Где теряется `needsHumanReview`

`uice_preflight.dart:164-190`: из `UiceCompleted` берётся только `completed.cards`
(`orchestrator.dart:454-455`), а `completed.needsHumanReview` (`:456`, поле объявлено `:186-187`)
**не читается**. Единственный след — строка аудита `uice.direct: cards=N llm_calls=0` (`:184-187`)
и `pairing.done … review=…` (`orchestrator.dart:450-453`), но `decision.audit` в UI не попадает (§1.3).

### 5.3 Как показать пары до упаковки (минимальный контракт)

1. `UiceCompleted.pairs` — **новое поле** `List<QaBlockPair>` (`const []` по умолчанию) в
   `lib/core/generation/generation_orchestrator.dart:168-203`; заполнять в `_runDirectExtraction`
   (`:414` уже содержит `pairs`) — целиком, до `_enforceCount`/лимита (`:440-443`).
2. `UicePreflightDecision.pairs` — **новое поле** (`uice_preflight.dart:26-70`, дефолт `const []`;
   `.bypass` — `:38-45`), заполняется в direct-ветке (`:181-190`) из `completed.pairs`.
3. UI показывает **пары как пары**: список `вопрос → ответ` + бейдж «требует проверки» у
   `pair.needsHumanReview`; сводка «Пар: N; требуют проверки: M». Данные — `QaBlockPair.questionRaw`
   (`:35`), `answerRaw` (`:38`), `confidence` (`:41`), `needsHumanReview` (`:47`), `number` (`:50`).
   Для code-режима (`orchestrator.dart:411-412`) пар нет — писать «карточек по коду: N» по
   `directCards.length`.
4. **Этого достаточно для «до упаковки»**, потому что лист открывается **до** запуска (§4.3): карточки
   ещё не созданы, пользователь видит именно пары.
5. Опция (вне минимума): панель в предпросмотре. Тогда нужен канал наружу — либо
   `GenerationRunResult.reviewPairs` (домен-тип `ReviewPair{question,answer,anchor}` в
   `lib/domain/generation/intent/`, заполнение в `generation_runner.dart:120-132`), либо необязательный
   параметр `GenerationPreviewScreen(intent:)` и передача решения из `_openPreview`
   (`generation_screen.dart:1168-1186`). Второй вариант дешевле (без изменений домена), но данные
   есть только при заходе из экрана генерации.

### 5.4 Когда пары реально попадают в review

Порог `kPairingConfidenceThreshold = 0.8` (`pairing_pipeline.dart:20`); per-strategy базовые
уверенности: byNumber 0.95 (`:133`), sequential 0.82 (`:181`), columns 0.9 (`:250`), glossary 0.9
(`:266`), tableRows 0.92 (`:292`), inline 0.95 (`:213`). Понижение — в `_withThreshold` (`:102-116`):
если `anchor` не найден в тексте — `confidence * 0.5`, и пара становится `needsHumanReview`.
Т.е. на практике review-пары — это «якорь не подтверждён», а не «модель сомневалась».
**Как получить review-пару в фикстуре (проверяемо):** движок `byNumber` склеивает продолжение
многострочного ответа пробелом (`_numberedBlocks`, `pairing_pipeline.dart:305-338`, join в `:313-315`),
поэтому `rawText.contains(anchor)` ложно (в тексте `\n`, в якоре пробел) → `confidence * 0.5`
(`:104-106`) → `needsHumanReview == true`. Документ: блок «Вопросы», блок «Ответы», у одного ответа
вторая строка — продолжение.
Тесты порога: `test/document/s5_pairing_threshold_test.dart:28-73`;
`test/document/structure_and_pairing_test.dart:222-231`.

## 6. l10n-паттерны баннеров: что есть и что добавить

### 6.1 Существующие ключи (переиспользуемые)

| Ключ | ARB | Геттер | Роль |
|---|---|---|---|
| `generationErrorIntentAmbiguous` | `app_ru.arb:1266` | `app_localizations.dart:1697` | общая строка кода ошибки |
| `generationErrorIntentOutOfDomain` | `:1270` | `:1703` | общая строка кода ошибки |
| `generationIntentReasonContradictoryFormat` | `:1274` | `:1709` | причина → баннер Ц5 |
| `generationIntentReasonZeroCountFullCoverageConflict` | `:1278` | `:1715` | — |
| `generationIntentReasonOutOfScopeRange` | `:1282` | `:1721` | — |
| `generationIntentReasonOutOfDomainIntent` | `:1286` | `:1727` | — |
| `generationIntentReasonSelfContradictoryConstraints` | `:1290` | `:1733` | — |
| `generationIntentReasonNegativeOrZeroCount` | `:1294` | `:1739` | — |
| `generationErrorExtractionNotFound` | `:1260` | `:1691` | direct extraction пуст |
| `cancel` | `:7` | — | закрыть лист |
| `generationWishesAmbiguousRefine` («Уточнить пожелание») | `:1302` | `:1751` | действие отказа (или новый ключ) |
| `generationPlanRequestedCount` (плюрализация) | `:1956` | — | «Запрошено: N карточек» |
| `generationPreviewScopeNote` (3 аргумента) | `:2364` | — | образец «фраза + числа» |
| `generationPeakTariffHint` (2 аргумента) | `:1158` | — | образец компактной строки |

### 6.2 Существующие мапперы (образцы для нового)

* `generationErrorCodeMessage` — `switch` по коду ошибки, только ARB
  (`lib/ui/generation/generation_error_message.dart:18-75`).
* `validationReasonMessage` — `switch` по `ValidationReasonCode` (`:81-99`), **готов, не подключён**.
* `generationFailureReasonMessage` — `switch` по причине фрейма
  (`lib/ui/generation/generation_failure_message.dart:8-49`).
* `generationResultSummaryText` — **чистая функция** выбора строки + тонкий виджет
  (`lib/ui/generation/generation_result_summary.dart:14-55,58-79`) — именно этот паттерн подходит для
  тестируемых текстов листа без widget-теста.
* `_planReason` (`generation_screen.dart:495-506`) и `planWarningMessage`
  (`lib/ui/generation/plan_warning_message.dart`) — образцы «код → строка».

### 6.3 Генерация ARB

`l10n.yaml`: `arb-dir: lib/l10n`, `template-arb-file: app_ru.arb`,
`output-localization-file: app_localizations.dart`. Сгенерированные файлы **в репозитории**
(`lib/l10n/app_localizations.dart`, `app_localizations_ru.dart`) — Implementer обязан прогнать
`fvm flutter gen-l10n` и закоммитить все три файла; иначе `AppLocalizations` не даст нового геттера
(`test/guards/ru_strings_test.dart:130-172` проверяет сам ARB, а `intent_reason_message_test.dart:52-56`
требует загрузки `AppLocalizations.delegate.load`).

### 6.4 Новые ключи (предложение)

**Обязательные (лист и точка входа):**

| Ключ | Смысл / плейсхолдеры |
|---|---|
| `generationIntentSheetTitle` | «Что я понял» — заголовок листа (`AppSheetHeader.title`) |
| `generationIntentSheetSubtitle` | «Проверьте разбор запроса до запуска» |
| `generationIntentOpen` | подпись строки-входа «Что я понял» |
| `generationIntentOpenTooltip` | tooltip/семантика строки-входа |
| `generationIntentSummaryRow` | `{mode}` · `{count, plural, …}` — одна строка сводки |
| `generationIntentBypassTitle` | «Обычный запрос» |
| `generationIntentBypassBody` | «Явных ограничений в пожеланиях нет: правила не добавлялись, генерация идёт как обычно» |
| `generationIntentModeTitle` | «Как строятся карточки» |
| `generationIntentModeStandardQa` … `generationIntentModeEli5` (9) | подписи `GenerationMode` (`lib/core/intent/generation_mode.dart:9-36`) |
| `generationIntentExtractionTitle` | «Дословное извлечение» |
| `generationIntentExtractionCounts` | «Пар в документе: {pairs}; из них требуют проверки: {review}» |
| `generationIntentReviewTitle` | «Пары, требующие проверки ({count})» |
| `generationIntentReviewHint` | «Пара не отправлялась модели и не станет карточкой, пока вы не перенесёте её сами» |
| `generationIntentRejectTitle` | «Запрос нужно уточнить» |
| `generationIntentRejectFixesTitle` | «Как исправить» |
| `generationIntentRulesApplied` | «Ограничения запроса добавлены в промпт отдельным блоком правил» |
| `generationIntentRulesNone` | «Блок правил не добавлялся» |

**Обязательные для «что понял» по содержимому (можно урезать до 9 типов, реально исключаемых
пользователем — `UserHardConstraints.toFilterMask`, `lib/core/intent/user_hard_constraints.dart:29-50`):**

| Ключ | Смысл |
|---|---|
| `generationIntentContentTitle` | «Типы содержимого» |
| `generationIntentContentOnly` | «Только: {types}» |
| `generationIntentContentForbidden` | «Без: {types}» |
| `generationIntentContentNone` | «Ограничений по типам нет» |
| `generationIntentTypeNumbers` … `generationIntentTypeExamples` (9) | подписи `ContentTypeConstraint` (`user_hard_constraints.dart:14-23`) |
| `generationIntentScopeTitle` | «Область документа» |
| `generationIntentScopeAll` | «Весь документ» |
| `generationIntentScopeSegments` | «Разделы: {list}» |
| `generationIntentScopeExcluded` | «Исключены разделы: {list}» |
| `generationIntentScopeHeadings` | «Разделы по названию: {list}» |

**Технические (только при `generationTechnicalUiProvider`, ADR-090):**

| Ключ | Смысл |
|---|---|
| `generationIntentAuditTitle` | «Разбор (технические строки)» |
| `generationIntentConfidence` | «Уверенность разбора: {percent} %» |
| `generationIntentTypeClassification` / `…Relation` / `…Procedure` | 3 оставшихся `ConceptType` (`filter_mask.dart:16-28`) |

Итого: **43** новых ключа без технических (34 каркас/подписи + 9 подписей `ContentTypeConstraint`,
разбивка и «что можно отложить» — §8.3) + **5** технических (2 выше + 3 подписи `ConceptType`,
которые пользовательскими ограничениями недостижимы, но приходят из `FilterMask`).

## 7. Widget-тесты и a11y-требования

### 7.1 Действующие примеры (по классам требований)

| Требование | Пример теста | file:line |
|---|---|---|
| мобильный экран 390 px | `generation_bottom_panel_test` (390×800) | `test/widget/generation/generation_bottom_panel_test.dart:67-89` |
| `textScale 1.5` | там же; предпросмотр | `:91-116`; `generation_preview_header_test.dart:151,191` |
| `Semantics` (label/tooltip/flags) | «Почему?» в предпросмотре | `test/widget/generation/generation_why_source_test.dart:238-259` |
| `Semantics` на компоненте | `AppPanel.semanticLabel` | `test/widget/components/app_components_test.dart:40` |
| `disableAnimations` | лента/переворот | `test/widget/review/feed_flip_test.dart:21-31,56-64,244` |
| `disableAnimations` на панели | обложка колоды | `test/widget/decks/deck_cover_art_test.dart:100-111,218-241` |
| контраст (guard) | семантические заливки ≥4,5:1; баннер ошибки | `test/guards/contrast_test.dart:140,288,374` |
| нет литералов в `lib/ui` | `Text('…')` запрещён | `test/guards/ru_strings_test.dart:106-128,174-198` |
| слойность (Material→`material_ui`) | guard импортов | `test/guards/architecture_test.dart:39-57` |
| экран генерации (фейки/оверрайды) | `appWithHome`, `FakeGenerationRunner` | `test/helpers/pump_app.dart:147-164`; `test/helpers/generation_fakes.dart:675-842` |
| «ошибка = строка ARB, без сырых деталей» | эталон стиля проверки | `test/widget/generation/generation_screen_test.dart:653-716` |
| PNG-харнесс (light/dark × 390) | временный harness | `test/tmp/dark_matrix_test.dart:1-137` |

### 7.2 Требования, которым обязан подчиняться новый лист

1. **Текст — только ARB** (`AppLocalizations`), ни одного литерала в `lib/ui`
   (`test/guards/ru_strings_test.dart:174-198`). Исключение — доменный `userMessage` (см. §3.4, D1).
2. **Контраст**: только семантические роли темы (`tertiaryContainer`/`errorContainer`/
   `secondaryContainer`), никаких хардкод-цветов (`test/guards/contrast_test.dart:140,288,374`);
   ссылки внутри баннера — на `on*Container` (как `_KeyBanner`, `generation_screen.dart:2320-2351`).
3. **Мобильная композиция `< 600 px`**: `AppSizes.mobileBreakpoint = 600`
   (`lib/ui/theme/app_tokens.dart:931`); блоки «иконка + текст + действие» на телефоне — колонкой
   (образец `_KeyBanner`, `generation_screen.dart:2327-2389`).
4. **`textScale 1.5`**: без `ellipsis` на смысловых подписях, перенос по словам (образец
   `AppPageHeader(wrapTitle: true)`, `generation_screen.dart:1979-1985`); `Wrap` для кнопок
   (`:2275-2296`); прокрутка внутри листа (`showAppDetentSheet` даёт `ListView` с контроллером,
   `app_dialogs.dart:347-414`).
5. **`Semantics`**: у строки-входа — `Tooltip`/`Semantics(label:, button: true)`; у пунктов
   `suggestedFixes` — читаемый список (не слипшийся в один узел); у пары «вопрос→ответ» — либо один
   узел с полной подписью, либо два раздельных. Проверка — `tester.getSemantics(...)`
   (образец `generation_why_source_test.dart:241-258`), с `tester.ensureSemantics()`.
6. **`disableAnimations`**: открытие/закрытие листа не должно зависеть от анимаций; собственные
   анимации — только через `AppMotion.duration/curve` (`lib/ui/motion.dart:68-77`). Тест — с
   `MediaQueryData(disableAnimations: true)` (`feed_flip_test.dart:56-64`) или
   `platformDispatcher.accessibilityFeaturesTestValue` (`:21-31`).
7. **Ручка листа одна** — `AppSheetHandle` (`app_dialogs.dart:189-218`); стандартная
   `showDragHandle` уже отключена в обёртках (`:306,365`) и в теме (ADR-058).
8. **Технические числа — под флагом** `generationTechnicalUiProvider`
   (`lib/ui/generation/generation_technical_ui.dart:31-42`, ADR-090 `:28-52`).

### 7.3 Риски для существующих тестов (обязательно прогнать)

* **Если выбран путь B** (preflight в `_generate`, §3.3-B): экран начнёт отвергать часть
  фикстурных пожеланий **до** фейкового раннера — под удар попадают
  `test/widget/generation/generation_screen_test.dart` (45 `testWidgets`, в т.ч. `:470` prompt-only,
  `:947` vision, `:987` attachments), `test/integration/generation_scope_flow_test.dart`,
  `test/integration/generation_extraction_ui_test.dart`. Причина: сейчас
  `FakeGenerationRunner` (`test/helpers/generation_fakes.dart:675-842`) preflight не проходит вообще.
* **Если выбран путь A** (исключение + лист при отказе) — поведение экрана для фейков не меняется,
  риска почти нет; новые тесты пишутся на `runner.error = const IntentRejectedException(...)`.
* Строка-вход в форме увеличивает высоту формы: перепроверить
  `generation_bottom_panel_test.dart:67-89` (условие `lastContent.bottom <= panelTop`) и тесты,
  которым нужен `scrollUntilVisible` (`generation_extraction_ui_test.dart:129-137`).
* Ключи: `redesign30_generation_test.dart:167-247` проверяет заголовок H1 при 150 % — новая строка
  не должна менять геометрию шапки.

## 8. Минимальный дизайн UI Ц5

### 8.1 Какие данные пробросить и через какой тип

**Тип — существующий `UicePreflightDecision` (`lib/api/generation/uice_preflight.dart:24-70`), плюс одно
новое поле `pairs`.** Никаких новых домен-моделей для минимума не нужно.

Проброс (3 точки):

1. **Провайдер**: `final uicePreflightProvider = Provider<UicePreflight>((ref) => const UicePreflight());`
   рядом с `generationRunnerProvider` (`lib/ui/state/app_providers.dart:524-529`) — чтобы тест мог
   подменить preflight (`overrideWithValue`), и UI не конструировал его вручную.
2. **Экран → лист**: `_openIntentSheet()` строит тот же `GenerationRunRequest`, что `_generate()`
   (`generation_screen.dart:796-807` — вынести общий `GenerationRunRequest _currentRequest(...)`),
   вызывает `await ref.read(uicePreflightProvider).evaluate(request)`, кэширует по ключу, аналогичному
   `_planKey` (`:465-492`) в полях `_intentCacheKey`/`_intentDecision` (по образцу
   `_planCacheKey`/`_planPreview`, `:138-139`), и открывает `showGenerationIntentSheet(...)`.
3. **Отказ → лист**: `IntentRejectedException` из раннера (`generation_runner.dart:106-114`) ловится в
   `_executeGeneration` до общего `on GenerationException` (`generation_screen.dart:961`) и открывает
   лист в режиме отказа. Никаких повторных вычислений preflight в этом пути не нужно.

**`_generate()` preflight НЕ вызывает** (это путь B из §3.3): решение считается только по тапу на
строку-вход, а отказ показывается по исключению. Так поведение экрана для существующих тестов с
`FakeGenerationRunner` не меняется (§7.3), а деньги не тратятся ни в одном из путей — платных вызовов
до `_executeGeneration` нет.

Читаемые поля листа:

| Что показать | Источник | file:line |
|---|---|---|
| режим | `decision.parsed!.mode` | `intent_parse_result.dart:31` |
| запрошено карточек | `request.requestedCards` / `parsed.constraints.exactCardCount` | `generation_run.dart:65`; `user_hard_constraints.dart:272` |
| область | `parsed.constraints.scope` (`includeSegments`, `excludeSegments`, `headingQueries`) | `user_hard_constraints.dart:161-227` |
| типы «только/без» | `constraints.allowedContentTypes` / `forbiddenContentTypes` + `filterMask.excludedFromGoldPlan` | `:260-263`; `filter_mask.dart:151` |
| правила в промпт | `decision.rulesBlock != null` | `uice_preflight.dart:57` |
| direct extraction | `decision.directCards`, `decision.directEmpty` | `:54,69` |
| пары/проверка | `decision.pairs` (новое) | `pairing_pipeline.dart:23-66` |
| причина отказа | `decision.rejected` (`reasonCode`/`userMessage`/`suggestedFixes`) | `ambiguity_conflict_validator.dart:62-68` |
| bypass | `decision.bypass` | `uice_preflight.dart:66` |
| техстроки | `decision.audit`, `parsed!.confidence` — только при `_technicalUi` | `:63`; `intent_parse_result.dart:47` |

**Чего НЕ трогать в минимуме:** `GenerationRunner`, `GenerationRunResult`, `GenerationRunRequest`,
`GenerationPreviewScreen` — 0 изменений домена/контракта раннера (см. §9, риск 3).

### 8.2 Где показать лист: маршрут / диалог / страница превью

* **Маршрут — не нужен.** `/generate` — единственный вход (`lib/ui/router/app_router.dart:168,330`);
  состояние (решение) не сериализуемо и живёт только в области экрана. Отдельная страница дублировала
  бы форму и потребовала бы гонять запрос по `GoRouter.extra`.
* **Диалог — не нужен** (контент длинный, список пар прокручивается).
* **Лист — да:** `showAppDetentSheet` (`lib/ui/components/app_dialogs.dart:347-414`) для режимов
  «понял»/«извлечение» (длинный список пар), `showAppSheet` (`:298-332`) для короткого отказа.
  Открытие: (а) тап по панели-строке в форме `generation_screen.dart:2008-2010`;
  (б) автоматически при отказе из `_executeGeneration`.
* **Экран предпросмотра — опция (не минимум):** панель после
  `generation_preview_screen.dart:756`; данные — только если решение передано из
  `_openPreview` (`generation_screen.dart:1168-1186`) новым необязательным параметром
  `GenerationPreviewScreen(intent:)`.

### 8.3 Список ARB-ключей

**Добавить (каркас и смысловые подписи, 34 ключа):**
`generationIntentSheetTitle`, `generationIntentSheetSubtitle`, `generationIntentOpen`,
`generationIntentOpenTooltip`, `generationIntentSummaryRow`, `generationIntentBypassTitle`,
`generationIntentBypassBody`, `generationIntentModeTitle`, `generationIntentModeStandardQa`,
`generationIntentModeClozeOnly`, `generationIntentModeDirectExtraction`,
`generationIntentModeTableComparison`, `generationIntentModeCodeFocused`,
`generationIntentModeSituationalCase`, `generationIntentModeExamPrep`,
`generationIntentModeInterviewPrep`, `generationIntentModeEli5`, `generationIntentExtractionTitle`,
`generationIntentExtractionCounts`, `generationIntentReviewTitle`, `generationIntentReviewHint`,
`generationIntentRejectTitle`, `generationIntentRejectFixesTitle`, `generationIntentRulesApplied`,
`generationIntentRulesNone`, `generationIntentContentTitle`, `generationIntentContentOnly`,
`generationIntentContentForbidden`, `generationIntentContentNone`, `generationIntentScopeTitle`,
`generationIntentScopeAll`, `generationIntentScopeSegments`, `generationIntentScopeExcluded`,
`generationIntentScopeHeadings`.

**Добавить (подписи `ContentTypeConstraint`, 9 ключей):** `generationIntentTypeNumbers`,
`generationIntentTypeDates`, `generationIntentTypeFormulas`, `generationIntentTypeCodeSnippets`,
`generationIntentTypeNames`, `generationIntentTypeDefinitionsOnly`,
`generationIntentTypeMetaQuestions`, `generationIntentTypeTrivia`, `generationIntentTypeExamples`.

Итого **43** новых ключа. Если бюджет на ARB жёсткий, можно отложить 6 и оставить 37:
`generationIntentSheetSubtitle`, `generationIntentOpenTooltip`, `generationIntentRulesNone`,
`generationIntentContentNone`, `generationIntentScopeAll`, `generationIntentScopeHeadings`
(тогда «весь документ» показывается отсутствием строки области, а отсутствие ограничений — отсутствием
секции).

**Переиспользовать (не дублировать):** `generationIntentReason*` ×6 (`app_ru.arb:1274-1297`) —
заголовок причины; `generationErrorIntentAmbiguous`/`generationErrorIntentOutOfDomain` (`:1266,1270`) —
код ошибки в журнале/статусе; `cancel` (`:7`) — закрыть; `generationWishesAmbiguousRefine` (`:1302`) —
«Уточнить пожелание» (или новый `generationIntentRefineWishes`, если не хотим связывать с ADR-072);
`generationPlanRequestedCount` (`:1956`) — «Запрошено: N карточек».

**Отложить (технический вид, ADR-090):** `generationIntentAuditTitle`, `generationIntentConfidence`,
подписи `ConceptType` `classification`/`relation`/`procedure`.

**Требование к процессу:** после правки ARB — `fvm flutter gen-l10n`; в коммит входят
`lib/l10n/app_ru.arb`, `lib/l10n/app_localizations.dart`, `lib/l10n/app_localizations_ru.dart`
(конфиг — `l10n.yaml`; геттеры-образцы — `app_localizations.dart:1709-1739`).

### 8.4 Список файлов для Test-author и Implementer

**Test-author (RED первыми, порядок):**

1. `test/ui/generation/generation_intent_view_text_test.dart` — чистые функции текста листа: 9 режимов
   дают 9 различных непустых строк; 9 типов содержимого — 9 различных; `bypass` непустой;
   в строках нет машинных имён (`mode.name`, `reasonCode.name`) — приём из
   `test/ui/generation/intent_reason_message_test.dart:62-68`.
2. `test/widget/generation/generation_intent_sheet_test.dart` — лист на 390×844 при `textScale 1.0`
   и `1.5`: открывается по ключу `generation-intent-open`, показывает 3 пункта `suggestedFixes`,
   длинная пара переносится, `tester.takeException() == null`, ключи
   `generation-intent-sheet`, `generation-intent-reason`, `generation-intent-fix-<i>`,
   `generation-intent-review-pair-<i>`; `disableAnimations: true` — лист открывается мгновенно.
3. `test/widget/generation/generation_intent_a11y_test.dart` — `tester.ensureSemantics()`;
   строка-вход имеет `tooltip`/`button`, каждый fix читается отдельным узлом, у пары с
   `needsHumanReview` семантика содержит слово «проверка» (образец
   `generation_why_source_test.dart:238-259`).
4. `test/integration/generation_intent_reject_ui_test.dart` — экран с `FakeGenerationRunner`,
   `runner.error = IntentRejectedException(reasonCode: contradictoryFormat, …)`:
   появляется лист, снекбара с `generationErrorIntentAmbiguous` **нет**, `runCalls == 1`.
5. `test/integration/generation_intent_preview_ui_test.dart` — реальный `UicePreflight` +
   `FakeGenerationRunner` (не запускается): тап по строке-входу даёт лист с режимом/областью;
   `wishes = 'Извлеки вопросы и ответы дословно'` + документ из §5.4 (многострочный ответ) дают
   «требуют проверки: N ≥ 1».
6. `test/unit/api/generation/uice_preflight_pairs_test.dart` — `decision.pairs` непусто для
   Q/A-фикстуры (`_qaDocument`, `test/integration/uice_preflight_test.dart:14-24`); для фикстуры из
   §5.4 (продолжение ответа на второй строке) содержит пару с `needsHumanReview == true`;
   пусто для `bypass` и для обычной генерации без извлечения.

**Implementer (в порядке зависимостей):**

1. `lib/core/generation/generation_orchestrator.dart` — поле `UiceCompleted.pairs` (`:168-203`),
   заполнение в `_runDirectExtraction` (`:409-414,454-468`).
2. `lib/api/generation/uice_preflight.dart` — поле `UicePreflightDecision.pairs` (`:26-70`), дефолт в
   `.bypass` (`:38-45`), заполнение в direct-ветке (`:181-190`).
3. `lib/domain/generation/generation_error.dart` — `IntentRejectedException` рядом с
   `AmbiguousWishesException` (`:176-183`) с `reasonCode`/`userMessage`/`suggestedFixes`.
4. `lib/api/generation/generation_runner.dart` — бросать новое исключение в `:106-114` (код ошибки
   оставить прежним).
5. `lib/ui/state/app_providers.dart` — `uicePreflightProvider` рядом с `:524-529`.
6. `lib/ui/generation/generation_intent_sheet.dart` — **новый файл**: `showGenerationIntentSheet`,
   `GenerationIntentSheet`, чистые функции подписей (по образцу
   `generation_result_summary.dart:14-79`), `AppSheetHeader`/`AppSheetHandle` из
   `app_dialogs.dart:189-286`.
7. `lib/ui/generation/generation_screen.dart` — `_currentRequest(...)`-хелпер (из `:796-807`),
   поля кэша `_intentCacheKey`/`_intentDecision` (рядом с `:138-139`), `_openIntentSheet()`
   (рядом с `:1083-1112`), строка-вход между `:2008` и `:2010`, catch нового исключения перед
   `:961`, действие «Уточнить пожелание» → `_wishesFocus.requestFocus()` (`:132`).
8. `lib/l10n/app_ru.arb` + `fvm flutter gen-l10n` (`lib/l10n/app_localizations*.dart`).
9. Опция (вне минимума): `lib/ui/generation/generation_preview_screen.dart` — панель после `:756` и
   необязательный параметр в конструкторе `:70-87`.

**Не менять:** `lib/domain/generation/generation_run.dart` (`GenerationRunRequest/Result`),
`lib/ui/generation/generation_preview_screen.dart` (в минимуме), `GenerationRunner`-интерфейс
(`generation_runner.dart:26-69`).

### 8.5 Какие PNG нужны

Матрица: **light/dark × 390×844 × textScale 1.0/1.5** (4 снимка на состояние). Состояния:

| # | Состояние | Имена файлов |
|---|---|---|
| 1 | строка-вход «Что я понял» в форме (докручено до неё) | `s5-p4-intent-generate-row-390-{light,dark}-x{100,150}.png` |
| 2 | лист «Что я понял» — обычный запрос (режим/число/область/типы/правила) | `s5-p4-intent-sheet-accept-390-{light,dark}-x{100,150}.png` |
| 3 | лист — отказ (`reasonCode` + `userMessage` + 3 `suggestedFixes`) | `s5-p4-intent-sheet-reject-390-{light,dark}-x{100,150}.png` |
| 4 | лист — дословное извлечение с парами и «требует проверки» (прокручено к парам) | `s5-p4-intent-sheet-extraction-390-{light,dark}-x{100,150}.png` |
| 5 | (опция) панель review-пар в предпросмотре | `s5-p4-intent-preview-review-390-{light,dark}-x{100,150}.png` |

Итого **16 обязательных PNG** (+4 опциональных). Требования к харнессу (по образцу
`test/tmp/dark_matrix_test.dart:1-137`):
реальные шрифты `Inter`/`Manrope` через `FontLoader` (`:39-46`) — иначе кириллица рисуется `Ahem`;
`tester.view.physicalSize = Size(390,844)`, `devicePixelRatio = 1` (`:99-100`),
`textScaleFactorTestValue = 1|1.5` (`:101`), `platformBrightnessTestValue` (`:102`),
`RepaintBoundary` + `boundary.toImage(pixelRatio: 2)` (`:119-125`), 24 кадра `pump` (`:115-117`),
`addTearDown(tester.view.reset)` (`:103`). Выход — `orchestration/orch3/shots/s5-p4/`
(каталог существует и пуст: `orchestration/orch3/shots/`), манифест `manifest.json` рядом.

## 9. Риски и ограничения

1. **Двойной расчёт preflight**: лист считается из UI (`uicePreflightProvider`), а `run` всё равно
   вызывает `evaluate` внутри (`generation_runner.dart:103-105`) — т.е. при открытом листе анализ
   выполняется дважды. Деньги не тратятся (LLM в роутере нет, `uice_preflight.dart:76,82`), но
   `DocumentStructureAnalyzer.analyze` по всему тексту (`:104`) выполняется повторно. Если принять
   двойной расчёт нельзя — нужен канал «решение из UI в раннер», а это либо перенос
   `UicePreflightDecision` в `lib/domain` (domain не может импортировать api), либо новый параметр
   `GenerationRunner.run` (правка интерфейса и всех фейков). В минимум **не входит**.
2. **`userMessage`/`suggestedFixes` — не ARB** (§3.4). Нужен явный пункт решения (D1/D2), иначе
   формально нарушается «тексты только из ARB», хотя guard этого не поймает.
3. **`needsHumanReview` теряется и после листа**, если пользователь лист не открыл: пары не попадают
   ни в карточки, ни в отчёт (`GenerationReport` не имеет такого поля — `:153-574`). Честная опция —
   добавить счётчик в `GenerationReport`/`extraction` (`ExtractionReport`
   `lib/domain/generation/extraction/extraction_report.dart:9-37`) или панель в предпросмотре (§5.3.5).
4. **Второй extraction-движок** (P-путь, `qa_extractor.dart`) флага `needsHumanReview` не имеет вовсе:
   если preflight ушёл в `bypass` (confidence < 0.75, `uice_preflight.dart:111-115`), UI покажет
   «обычный запрос», а extraction всё равно случится внутри P-пути
   (`generation_p_path.dart:432`). Лист в режиме «понял» не должен утверждать «извлечения не будет» —
   формулировка только про то, что понял UICE.
5. **`textScale 1.5` + длинные `userMessage`**: тексты валидатора содержат длинные фразы с числами
   (`ambiguity_conflict_validator.dart:96-214`) — лист обязан прокручиваться
   (`showAppDetentSheet` даёт `ListView`/`SingleChildScrollView`, `app_dialogs.dart:322-323,347-414`).
6. **Снекбар остаётся** для прочих ошибок: замена только для `intent*`-отказа; тесты стиля
   `generation_screen_test.dart:653-716` должны остаться без изменений (путь A).
7. **PNG-харнесс — временный** (`test/tmp/`, прецедент `dark_matrix_test.dart:23-32`): в CI его нет,
   файл не должен попасть в обычный прогон (тег `golden` или `test/tmp`).
8. **Журнал**: `decision.audit` не пишется никуда (§1.3). Если нужен «Подробнее» — либо строки листа
   из `decision.audit` под `_technicalUi`, либо `GenerationAuditLog.add(stage: 'uice', …)`
   (лог доступен экрану `generation_screen.dart:837`, просмотр — `generation_diagnostics_screen.dart:114`).

## 10. Сводка «есть / отсутствует»

| Элемент | Статус | file:line |
|---|---|---|
| решение preflight | есть (детерминированное, без LLM) | `uice_preflight.dart:95-204`; `intent_router.dart:136-141` |
| поля решения для листа | есть (`parsed/rejected/rulesBlock/filterMask/directCards/audit`) | `uice_preflight.dart:24-70` |
| пары extraction с `needsHumanReview` | **отсутствуют** в решении (отброшены) | `uice_preflight.dart:164-190`; `orchestrator.dart:456` |
| `IntentParseResult` в UI | **отсутствует** | `generation_runner.dart:142-151`; `generation_run.dart:78` |
| `ValidationAmbiguous` в UI | **отсутствует** (только код+details) | `generation_runner.dart:106-114` |
| показ `intent*` | снекбар-строка, без подсказок | `generation_screen.dart:961-980` |
| маппинг `reasonCode` → ARB | **есть, не используется** | `generation_error_message.dart:81-99` |
| 6 ARB-ключей причин | есть | `app_ru.arb:1274-1297` |
| лист/баннер «Что я понял» | **отсутствует** | — |
| нижний лист на экране генерации | **отсутствует** (только диалоги ×4) | `generation_screen.dart:1085,1140,1225,1250` |
| обёртки листов/ручка/заголовок | есть | `app_dialogs.dart:189-414` |
| образцы баннеров (токены, mobile-stack) | есть | `generation_screen.dart:2215-2392`; `generation_peak_tariff_hint.dart:23-92` |
| widget-тесты экрана/предпросмотра | есть (21 файл в `test/widget/generation`, 45 `testWidgets` в экранном) | `test/widget/generation/*` |
| a11y-инфраструктура (Semantics/reduced motion/контраст) | есть | `generation_why_source_test.dart:238-259`; `motion.dart:68-77`; `contrast_test.dart:140` |
| PNG-харнесс light/dark × textScale | есть как образец (временный) | `test/tmp/dark_matrix_test.dart:1-137` |
