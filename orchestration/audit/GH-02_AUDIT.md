# GH-02 — Exact Quantity: заказ 50 карточек, получено 47

**Режим аудита:** только чтение исходников; git/сборки/тесты не запускались (правила GH-02).
Все числа получены **из формул кода** со ссылками `file:line`. Утверждения, требующие прогона
UI/рендерера, помечены `гипотеза`. Документация (AGENTS.md, `docs/generation-pipeline.md`)
сверена с кодом — расхождения отмечены (F13).

Изучено: `lib/api/generation/generation_p_path.dart`, `unit_cards_generator.dart`,
`cards_part_generator.dart`, `prompt_only_cards_generator.dart`, `card_generation_service.dart`,
`cards_batch_engine.dart`, `cards_batch_port.dart`; `lib/domain/generation/plan/quota_planner.dart`,
`acceptance/{round_loop,quota_contract,quota_ledger,round_result,critic_stage,pipeline}.dart`,
`replenish_stage.dart`, `shortfall_reason.dart`, `completion_verdict.dart`,
`generation_report.dart`, `generation_result_summary.dart`, `generation_run.dart`;
`lib/ui/generation/{generation_screen,generation_preview_screen,generation_result_summary}.dart`;
`lib/data/generation/drift_generation_plan_store.dart`; тесты `round_loop_test`,
`generation_plan_quota_test`, `generation_p_path_test`.

---

## 1. Итог

| # | Находка | Тяжесть | Где |
|---|---|---|---|
| F1 | Диалог «Создано меньше, чем запрошено» **недостижим** на единственном production-пути: `result.requestedCards` берётся из `plan` (P-путь его не передаёт) → 0 → ранний `return true` | blocker | `generation_p_path.dart:1498-1533`, `generation_run.dart:463`, `generation_screen.dart:1115-1118` |
| F2 | Цикл P4 делает **не более 2 волн** (`maxRounds = 2`); после второй волны остаток долга закрывается только как `maxRounds`, третьей попытки нет | blocker | `round_loop.dart:280, 457-460` |
| F3 | Добор второй волны может быть **меньше остатка**: `cap = max(20, ceil(0.8·N))` при `N = 50` даёт 40, а `remaining` бывает 47; тест фиксирует `requestNextFor(remaining: 50) → 40` | major | `round_loop.dart:352-374`; тест `round_loop_test.dart:793-800` |
| F4 | Причина недобора **подменяется**: `shortfallReasons` = только `validationRejects` / `exhaustedMaterial`; `maxPasses` туда не попадает никогда. UI показывает «материал исчерпан» / «в материале меньше фактов» | major | `generation_p_path.dart:1454-1461, 1537-1550`; `generation_preview_screen.dart:1802-1819`; `generation_result_summary.dart:128-141` |
| F5 | Недобор юнита **с вернувшимися карточками** не считается исчерпанием: серия `fewFacts` сбрасывается, квота «сухого» юнита не перераспределяется (перераспределение — только при двух волнах с 0 карточек) | major | `round_loop.dart:1244-1256, 1259-1288` |
| F6 | Разбиение квоты юнита на части обрывается на первой неполной части (`break`), остаток квоты в этом раунде не запрашивается | major | `unit_cards_generator.dart:197-215`; `prompt_only_cards_generator.dart:90-106` |
| F7 | Спасение `truncated` не учитывается: частично спасённый ответ принимается как обычный, `truncated` не доходит до отчёта; повтор — только если спасать нечего | major | `cards_part_generator.dart:96-140`; `card_generation_service.dart:248-268` |
| F8 | Второе перераспределение внутри волны **не делает запрос**: квота переехала, модель не спрошена | minor | `round_loop.dart:813-816` |
| F9 | Карточки сверх `allocation` отбрасываются молча (не считаются отказом и не закрывают долг другого юнита) | minor | `round_loop.dart:954-958` |
| F10 | Объявленные пределы (`maxGeneratorCallsPerWave = 4`, `maxRedistributionsPerWave`, `maxExpandedRetriesPerUnitPerEpisode`) нигде не применяются | minor | `round_loop.dart:283-289` (grep: только определения) |
| F11 | Partial-прогон терминален: `saveRound → partial`, а «Продолжить» ищет только `running`; `retryFailed` = полный повтор 50 карточек, а не добор 3 | info | `drift_generation_plan_store.dart:394-400, 798-819`; `generation_runner.dart:103-110` |
| F12 | `report.materialCapacity` не заполняется P-путём, хотя `QuotaPlan.estimatedCapacity` посчитан → строка «материала хватит ≈ M» не показывается | info | `generation_p_path.dart:1431-1495, 337-378`; `generation_preview_screen.dart:1823-1830` |
| F13 | Документация: TASK-04 диалог и строка «оборвано N, спасено M» описаны как работающие; на P-пути оба недостижимы (`truncatedChunks`/`salvagedCards` не выставляются нигде) | info | `docs/generation-pipeline.md:289-294`; `generation_screen.dart:1115-1118`; `generation_preview_screen.dart:800-813` |
| F14 | Legacy `ReplenishStage` (5 проходов, предохранители, причина `max_passes` в отчёте) в production не исполняется — P-путь импортирует из файла только enum; ровно этот этап когда-то чинил ту же жалобу «44 вместо 50» | info | `generation_p_path.dart:91, 1443, 1537`; `replenish_stage.dart:178-186` |

---

## 2. Карта пути количества (50 → 47)

| Этап | Код | Формула / поведение | Может «съесть» заказ? |
|---|---|---|---|
| Заказ из UI | `generation_screen.dart:339-348, 1695` (пресет 50), `generation_card_limit.dart:20-58` | `requestedCards` = как ввёл пользователь, без продуктового клампа | нет |
| P1/P2 план | `generation_p_path.dart:305-378`, `generation_plan_builder.dart:225-231` | `planQuotas(units, N)` → `Σtarget == N` **при пригодном материале** (шаг 4, `quota_planner.dart:202-207`); `capEstimate` — только UI, `capPlanning` — только предпочтение | нет (инвариант держится в планировании) |
| Контракт P2→P4 | `quota_contract.dart:98-105` | `Σquota == plannedCards` либо `ArgumentError` | нет |
| Первая волна | `round_loop.dart:462-476` | `requestTotal = remaining`; allocation = полные квоты юнитов, `Σ = N` | нет |
| Разбиение квоты на части | `cards_part_generator.dart:31` (`kRoundMaxCardsPerRequest = 15`), `unit_cards_generator.dart:197-215` | части 15,15,15,5; **`break` при неполной части** | да (F6) |
| Ответ → схема/приёмка | `card_generation_service.dart:276-322`, `card_validator_stages.dart:78-91`, `round_loop.dart:948-1009` | плохие карточки не занимают слот, но **раундов больше двух** | да при конкуренции с F2 |
| Drops (critic / trivia) | `critic_stage.dart:482-528` (`repairEnabled: false` → fix=drop), `generation_p_path.dart:162` | drop → слот возвращается, добор — только следующая волна | да при F2 |
| Перераспределение | `round_loop.dart:1259-1288` | только для юнитов с `fewFacts && 0 карточек` (streak ≥ 2) | да (F5) |
| Вторая волна | `round_loop.dart:462-476, 352-374` | `q2 = min(ceil(r1 / clamp(rate)), max(20, ceil(0.8N)))` — **может быть < r1** | да (F3) |
| Остановка | `round_loop.dart:457-460` | `rounds >= 2` → `maxRounds`, долг остаётся | да (F2) |
| Отчёт | `generation_p_path.dart:1443-1494` | `shortfallReasons` = `{validationRejects, exhaustedMaterial}`; `maxPasses` потерян | причина подменена (F4) |
| Финальный список | `generation_p_path.dart:494-497` | `shuffleCards(accepted)`, **обрезания до N нет** | нет |
| Экран | `generation_screen.dart:1115-1135`, `generation_preview_screen.dart:703-750` | диалог не появляется (F1); сводка «47 из 50: в материале меньше фактов» | объяснения нет (F1/F4) |

**Арифметика 47 (ровно по формулам):** N = 50 → cap = 40. Волна 1: запрос 50, принято 44
(rate 0.88). Волна 2: `q2 = min(ceil(6/0.88)=7, 40) = 7`, принято 3 (`round_loop.dart:466-467,
462-476`). `accepted = 47`, `rounds = 2` → `maxRounds` (`round_loop.dart:457-460`), третьей волны
нет. Диалог молчит (F1), а отчёт объявляет «материал исчерпан» (F4).

**Деградация:** если волна 1 приняла < 10, `r1 > 40` → `q2` упирается в cap и **даже при 100 %
урожайности** волны 2 заказ не закрывается (F3).

---

## 3. Проверка трёх контрактов

| Контракт | Вердикт | Доказательство |
|---|---|---|
| «Σtarget == N при пригодном материале» | **выполняется в P2, не выполняется в исполнении** | планировщик: `quota_planner.dart:202-207, 227-231`, `quota_contract.dart:98-105`, тест `generation_plan_quota_test.dart:48-59`; исполнение: две волны `round_loop.dart:280` + cap `:352-354` |
| «Добор до нуля долга» | **не выполняется** | нет третьей волны (`round_loop.dart:457-460`); добор может быть меньше остатка (`:361-374`, тест `:793-800`); dry-юнит не отдаёт квоту (`:1244-1256`) |
| «Завершение только partial с причиной» | **формально да, содержательно нет** | `stage = partial` (`generation_p_path.dart:1444-1447`), `CompletionVerdict.fromReport` → `partial` (`completion_verdict.dart:119-147`); но причина подменена на `exhaustedMaterial` (`:1454-1461`), а `maxPasses` в `ShortfallKind` отсутствует (`generation_ledger.dart:38-60`) |

---

## 4. Где долг не ведётся как долг

| Место | Что происходит с долгом |
|---|---|
| `unit_cards_generator.dart:213` | остаток квоты юнита после неполной части не запрашивается в этой волне; в отчёт попадает только `remaining` цикла |
| `round_loop.dart:1252-1254` | частичная выдача сбрасывает серию `fewFacts` → юнит «здоров», хотя модель сама сказала `fewFacts/duplicates/outOfScope` |
| `round_loop.dart:1259-1288` | перераспределение остатка включается только при **нуле** карточек (дважды); «сухой» юнит с 1–2 карточками держит квоту до конца |
| `round_loop.dart:813-816` | второе перераспределение меняет журнал, но не порождает запрос — долг «переехал» в никуда |
| `generation_p_path.dart:1454-1461` | долг без явной причины записывается как `exhaustedMaterial` (или `validationRejects`) — «причина» выдумана |
| `generation_p_path.dart:1498-1533` | `requestedCards`/`achievableCards`/`truncatedChunks`/`salvagedCards`/`triviaDropped` не заполняются → все объяснения недобора в UI мертвы |
| `cards_part_generator.dart:127-133` | `truncated`-ответ со спасёнными карточками не несёт признака обрыва — долг по обрыву не виден |
| `drift_generation_plan_store.dart:394-400, 798-819` | `partial` терминален → «Продолжить (47 из 50)» невозможно; добор = новый прогон на 50 |
| `shortfall_reason.dart` ↔ `unit_cards_generator.dart:226-228` | причина модели (`fewFacts/duplicates/outOfScope`) схлопнута в `bool` и нигде не показывается |

---

## 5. Минимальный контракт количества (без переписывания)

Точки правки — существующая архитектура (`round_loop`, `unit_cards_generator`,
`generation_p_path._reportOf/_buildRunResult`):

| # | Правка | Файл:строка | Эффект |
|---|---|---|---|
| K1 | «Волна продолжается, пока есть долг, есть запрашиваемый юнит и волна дала прогресс»; `maxRounds` — предохранитель, а не цель: `maxRounds = max(3, (planned / kRoundMaxCardsPerRequest).ceil() + 1)` | `round_loop.dart:280, 457-460` | закрывает F2 |
| K2 | `requestNextFor` никогда не просит меньше остатка: `max(remaining, min(ceil(remaining/rate), cap))` | `round_loop.dart:361-374` | закрывает F3 |
| K3 | `fewFacts` (или `shortfall_reason`) при неполной выдаче → юнит «сухой»: `ledger.exhaust(unit)` и запрос перераспределённой квоты в этой же волне | `round_loop.dart:1244-1288` | закрывает F5 |
| K4 | Не обрывать части квоты: продолжать, пока `fewFacts == false`; остаток квоты отдавать циклу как обычный `remaining` | `unit_cards_generator.dart:197-215`, `prompt_only_cards_generator.dart:90-106` | закрывает F6 |
| K5 | Протащить `truncated/salvaged` из `CardsPartResult` → `GenerationRoundResult` → `GenerationRunResult.truncatedChunks/salvagedCards` | `cards_part_generator.dart:37-58, 96-140`; `generation_p_path.dart:1498-1533` | закрывает F7/F13 |
| K6 | Причина из `RoundStopReason`: добавить `ShortfallKind.roundsExhausted` (wire `max_passes`), не выдавать `exhaustedMaterial`, если `stopReason == maxRounds`; `materialCapacity = quotaPlan.estimatedCapacity` | `generation_p_path.dart:1454-1461, 1537-1550`; `generation_ledger.dart:38-60`; `generation_result_summary.dart:128-141` | закрывает F4/F12 |
| K7 | `GenerationRunResult.requestedCards/achievableCards` — фолбэк на `report.requested/accepted` (или передавать `plan` в `_buildRunResult`) | `generation_run.dart:463-466`; `generation_p_path.dart:1512-1533` | возвращает F1-диалог |
| K8 | Partial с остатком и незакрытыми юнитами **не** финализировать: оставлять `running` (баннер «Продолжить») либо показывать «добрать N» → `resume` | `drift_generation_plan_store.dart:394-400, 798-819`; `generation_p_path.dart:476-483, 527` | закрывает F11 |
| K9 | Брать карточки сверх `allocation` в пределах остатка юнита (не выбрасывать) | `round_loop.dart:954-958` | закрывает F9 |

---

## 6. Тесты (в т.ч. регресс «50 → ровно 50 или объяснённый partial»)

1. **Регресс exact-quantity (unit, `round_loop`).** Генератор: волна 1 даёт 44 из 50, волна 2 — 3
   из 7, волна 3 — остальное. Ожидание: `accepted == 50`, `stopReason == done`,
   `shortfall == 0`. На текущем коде — падение (47, `maxRounds`).
2. **Свойство `requestNextFor`.** Для всех `remaining ∈ 1..200`, `plannedCards ∈ {20,50,100}`
   и `rate ∈ {null, 0.0, 0.3, 0.6, 1.0}`: `requestNextFor ≥ min(remaining, 1)` и **≥ remaining при
   rate ≥ 0.3**; запрет `requestNextFor(remaining: 50, plannedCards: 50) == 40`.
3. **Добор до нуля при неограниченном материале.** Мок отдаёт `floor(rate·limit)` и не ставит
   `fewFacts`: после правки `accepted == planned` для `rate ∈ {0.3, 0.5, 0.8}` и `planned ∈ {20, 50}`.
4. **Причина недобора.** Генератор систематически недодаёт без `fewFacts`, материал пригоден:
   `report.shortfallReasons` **не** содержит `exhaustedMaterial`, содержит `maxPasses/
   roundsExhausted`; `report.materialCapacity != null`.
5. **UI-диалог.** Widget-тест P-прогона: запрошено 50, создано 47 → появляется
   `generation-shortfall-message` с числом «47»; сводка не `generationResultSummaryFewFacts`.
6. **Части квоты.** Юнит с квотой 30, мок отдаёт 15/15/0→15/14: число HTTP-частей = `ceil(30/15)`,
   остаток 1 запрошен в той же волне (нет `break`-потери).
7. **Truncated.** Ответ со спасёнными 7 из 15: `report`/результат несут `truncatedChunks == 1`,
   `salvagedCards == 7`, добор закрывает остаток до N.
8. **Dry-юнит.** Юнит A отдаёт 1 карточку с `fewFacts` трижды, юнит B имеет материал: квота A
   перераспределяется, `accepted == planned`.
9. **Перераспределение без запроса.** После второго `_exhaustUnits` долг не «исчезает»:
   `ΣremainingQuotaByUnit` уменьшился ровно на `redistributedCards`, иначе следующий запрос
   покрывает остаток (либо вторая волна, либо `partial` с причиной).
10. **Инвариант журнала.** Для 100 случайных последовательностей принятия/исчерпания:
    `ΣremainingByUnit == plannedCards − accepted`, все значения ≥ 0 (`quota_ledger.dart:109-116`).
11. **Resume после partial.** Partial с остатком: `resumableRun() != null`; `resume` закрывает
    долг без новых запросов на принятое (P7-инвариант).
12. **Интеграционный «50 → 50».** `generation_p_path_test.dart` уже есть happy-path (50 при
    yield 1.0); добавить вариант yield 0.7 и 0.5 с тем же ассертом `hasLength(50)` — сейчас
    тест `:148-172` фиксирует только «недобор честный», не проверяя причину.

---

## 7. Не проверено (гипотезы)

* Реальная доля неполных частей у провайдера (сколько раз `payloads.length < part`) — нужен
  live-прогон/лог; из кода следует, что любой такой случай теряет остаток квоты в волне (F6).
* Частота `fewFacts`-с-карточками в проде — из кода следует, что такие юниты никогда не
  перераспределяются (F5).
* Точный текст, который видит владелец в конкретном прогоне: зависит от того, есть ли
  `validationRejects` (тогда строка «часть карточек отброшена проверкой») — оба варианта
  подменяют настоящую причину (F4).

## 8. Документация vs код

* `docs/generation-pipeline.md:289-294` обещает диалог «Создано меньше, чем запрошено» и строку
  «оборвано N, спасено M» — на P-пути недостижимы (F1, F13); строка `generationPreviewTriviaFiltered`
  тоже мертва (`triviaDropped` не выставляется, `generation_preview_screen.dart:583-588`).
* AGENTS.md (раздел про недобор) описывает поведение legacy-пути: `ReplenishStage`
  (`replenish_stage.dart:178-186` — 5 проходов именно из-за жалобы «44 вместо 50») в production не
  исполняется (F14).
* `cards_batch_engine.dart` / `cards_batch_port.dart` — legacy v3: классы в `lib/` не
  инстанцируются (grep только определения; единственная ссылка — `CardsBatchEngine.statusFor`),
  production-путь — только `PPathGenerationRunner` (`generation_runner.dart:67-100`).
