# S2-R2 · План упаковки юнитов в общий cards-вызов

**Статус:** read-only план (код не менялся). Правки `lib/`, `test/`, `tool/` описывает этот документ, но **не выполняет**.
**Сценарий:** S2/50 = 125 вызовов → цель ≤ 20.
**Исполнителю:** разделы 1–3 — факты и карта кода, 4–7 — что именно править, 8–9 — тесты и замер, 10–12 — Δ и риски.

---

## 1. Главное (TL;DR)

1. **Логика упаковки может жить целиком в генераторе и не требовать правок `round_loop.dart`.** Контракт P4 уже мультиюнитный: `RoundRequest.units` — список запросов, `RoundReply.units` — список ответов, `_processReply` обрабатывает каждый юнит отдельно (`round_loop.dart:1045-1150`). Достаточно нового класса-генератора, который на **один HTTP-вызов** упаковывает несколько `UnitCardRequest` и **раскладывает** ответ по юнитам.
2. **`input_planner.dart` / `output_batch_planner.dart` / `card_allocator.dart` в P-пути не участвуют.** Это планировщик legacy-чанков (`generation_chunk_planner.dart` → `generation_plan_builder.dart`, предпросмотр). P-путь: `planQuotas` (`quota_planner.dart:172`) → `GenerationQuotas` (`generation_p_path.dart:436-445`) → `GenerationRoundLoop` (`:604`). Единственный фактический лимит запроса в P-пути — `kRoundMaxCardsPerRequest = 25` (`cards_part_generator.dart:37`). Упаковку вводим в `UnitCardsGenerator` + чистый планировщик в домене, а не в `output_batch_planner`.
3. **Цель «S2 125 → ≤ 20» одной упаковкой карточек не достигается.** S2/50 = **83 cards + 42 critic** вызова, S0/50 = **38 cards + 32 critic** (разложение подтверждается долей системного промпта: `83 × 11 171 + 42 × 1 736 = 1 000 105 = 90,3 %` входа S2; `A2.4.md:43,49`). Критик идёт **порцией на юнит**: `_processReply` строит `CardBatchContext(unitId…)` `round_loop.dart:1070-1082`, а `CriticStage.evaluateBatch` режет по `maxCardsPerBatch = 40`, но всегда в контексте одного юнита (`critic_stage.dart:108-132`, `:328-378`). Упаковка карточек: 83 → 7…10, итого **~49–52**. Чтобы дойти до ≤ 20, нужен **второй рычаг — упаковка критика** (42 → 4…6). Оба этапа расписаны; этап 1 самодостаточен и измерим.
4. **Δ¥ зависит от того, как считать кэш, и на живом прогоне он мал.** Offline-стенд жёстко считает `cache_hit_tokens = 0` (`scripted_transport.dart:149`), поэтому там упаковка даёт −64…−71 % ¥. На живом прогоне (S0a: `calls=36 cost=0.240174 hit_pct=89.5`) **84 % цены — выход модели** (`completion`), а вход на 89,5 % в кэше: удалённый cards-вызов стоит ≈ **¥0.0004–0.0011**, т.е. Δ¥ ≈ **−4…−15 %**. Главный эффект упаковки — **вызовы** (лимиты 429, дисперсия латентности), а не ¥.
5. **Инварианты держатся архитектурно, если маршрутизация карточек использует ТОТ ЖЕ предикат, что и `SourceProvenanceStage`.** Тогда `crossUnitLeak == 0` по построению (карточка физически не может быть отнесена к юниту, в тексте которого её цитаты нет).

---

## 2. Карта кода (что где лежит)

### 2.1 P-путь (production)
`lib/api/generation/generation_p_path.dart`

| Что | Строки |
|---|---|
| `_runMaterials` — сборка плана | `351` |
| `planned = Σ quota`, `GenerationQuotas(...)` | `436-445` |
| `unitTexts` (для провенанса/критика) | `459-461` |
| `unitImages` / каталоги `<images>` по юнитам | `503-555` |
| `SourceProvenanceStage(unitTexts:)` | `556-558` |
| `buildStandardAcceptancePipeline(... extraStages: [provenance])` | `572-577` |
| `_generatorFor(RoundGenerationScope)` | `578-587`, `1371-1394` |
| `GenerationRoundLoop(quotas:, generator:, pipeline:, unitTexts:)` | `604-609` |
| `onAccepted` → `_cardFromPayload` | `611-629`, `1752-1780` |
| `packed/diagnostics` → `_GenerationStats.of(generator)` | `2213-2229` |
| отчёт: `unitCoverage` (planned/accepted/produced/unit) | `1930-1940` |
| `crossUnitLeak` в отчёт и результат | `1337`, `1363` |

`unitConcurrency` уже инъектируется в раннер (`:275`, передаётся в `_generatorFor` `:1392`) — **это готовое место для флага упаковки**.

### 2.2 Цикл раундов
`lib/domain/generation/acceptance/round_loop.dart`

| Что | Строки |
|---|---|
| `UnitCardRequest{unitId, requested, coverageBlock, attempt, expanded, repairItems}` | `71-106` |
| `RoundRequest{round, kind, units}` + `requestedCards` | `109-134` |
| `UnitReply{unitId, cards, fewFacts, shortfallReason, truncatedChunks, salvagedCards}` | `137-168` |
| `RoundReply.units` + `replyFor(unitId)` | `171-190` |
| `RoundLimits{maxRounds, topUpCap, redistribute, genCallsPerWave}` | `247-278` |
| `_execute` — волны, allocation, остановки | `521-605` |
| `_runWave` — initial → expandedRetry → redistribution → repair | `827-955` |
| `_call` — строит `UnitCardRequest` (coverage **на юнит**) и зовёт `generator.generate` | `984-1031` |
| `_processReply` — приёмка **по юниту** | `1037-1152` |
| `_acceptCard` — `cardIdFactory(unitId, attempt, cardIndex)`, ledger, coverage | `1155-1178` |
| `_updateStreaks` — `fewFacts` → серия → `exhausted` | `1363-1393` |
| `_exhaustUnits` — остаток исчерпанного **не переносится** | `1395-1424` |
| статические лимиты волн/добора | `347-351`, `427-428`, `435-453` |

### 2.3 Генератор и «часть»
- `lib/api/generation/unit_cards_generator.dart`: `kUnitGenerationConcurrency = 3` (`:46`), `generate()` (`:113-170`, отказ при `repairItems` `:118-125`, воркер-пул `:140-160`), `_generateUnit` (`:173-254`: материалы `:185-187`, фильтр вложений по имени файла `:188-191`, нарезка по 25 `:206-234`, `fewFacts` `:229`, `_returnedByUnit` `:236-237`, `AcceptanceCard(payload, sourceUnitId: unitId)` `:241-251`).
- `lib/api/generation/cards_part_generator.dart`: `kRoundOutputReserveTokens = 2048` (`:22`), `kRoundDefaultOutputTokensPerCard = 700` (`:28`), `kRoundMaxCardsPerRequest = 25` (`:37`), `kRoundRetryOutputTokens = 32768` (`:41`), `generate()` (`:110-157`), `maxOutputTokensFor` (`:160-167`), `addUsage` (`:171-181`).
- Порт вызова: `lib/api/generation/payload_card_caller.dart:27-37` (`payloadSink` отдаёт **сырые** payload-ы и `shortfall_reason`).

### 2.4 Промпт и схема
- `lib/api/generation/generation_prompt.dart:39-138` — `<materials>` (`:60-68`) → `<images>` (`:69-76`) → `<outline>` (`:77-82`) → `<wishes>` (`:83-90`) → **изменяемый хвост** `<task>` (`:92-136`: `<part>`, `<focus>`, `<cards>`, `<context_only>`, `<coverage>`, `<already_created>`).
- `lib/api/generation/card_generation_service.dart:199-213` — сборка user-content из `GenerationRequest`; `:218-221` — `max_tokens`; `:278-292` — `splitValid` + `payloadSink`; `:293-295` — `source_exhausted`.
- `lib/api/generation/card_json_schema.dart:44-117` — канон A8.4 (11 полей карточки, `additionalProperties:false`, корень `required: cards, source_exhausted, shortfall_reason`); `:200-225` — **прецедент отдельной схемы** v3 с добавочными полями карточки (промпт `gen-cards-v3`), канон не тронут.
- `lib/api/generation/card_response_schema.dart:71-101` — `splitValid` требует корень `{"cards":[…]}`.
- `lib/api/generation/provider_schema.dart:32-44` — проекция схемы под провайдера (работает с любой канонической схемой).

### 2.5 Провенанс, покрытие, юниты, квоты
- `lib/domain/generation/acceptance/provenance_stage.dart`: `kSourceExcerptMinLiteralLength = 40` (`:26`), `evaluate` (`:49-75`), **приватный** `_matches` (`:78-92`) — нормализация + подстрока (≥ 40 симв.) либо «все термы» (< 40).
- `lib/domain/generation/coverage/coverage_prompt.dart:70` — `buildPromptContextBlocks(coverage, createdFronts, unitId)`; бюджет `kCoveragePromptTokenLimit = 1200` (`:24`), `kCoveragePromptMaxElements = 30` (`:27`).
- `lib/domain/generation/plan/selected_units.dart:42-66` — `renderMaterials()` (`Файл: …` + `## [id] title` + текст), `:69-80` — `renderOutline()`.
- `lib/domain/generation/plan/unit.dart`: `id`/`fileId`/`fileName` (`:85`, `:88`, `:91`), `tokenEstimate` (`:109`), `text` (`:118`), `usableChars` (`:124`).
- `lib/domain/generation/plan/quota_planner.dart:172-267` — `planQuotas` (Σtarget == N, `:238-242`); `lib/domain/generation/acceptance/quota_ledger.dart:124-136` `recordAccepted`, `:147-158` `exhaust`; `quota_contract.dart:16-38` `UnitQuota`.
- `lib/domain/generation/acceptance/near_duplicate_stage.dart:46-63` — near-dup: индекс **на прогон**, запоминает все прошедшие вопросы, отказ не занимает слот (`:13-17`). Это и есть механизм «уже созданные не дублируются» в P-пути (`<already_created>` P-путь не отправляет — `GenerationRequest.alreadyCreated` никем не заполняется).
- `lib/domain/generation/acceptance/critic_stage.dart:207-252` — `CriticSettings(maxCardsPerBatch: 40, …)`; `:328-378` — `evaluateBatch` (порции по юниту); `:108-132` — `CriticBatchRequest{cards, unitText, coverageBlock}`. `lib/api/prompts/critic_prompt.dart:33-43` — промпт критика: `<unit>`, `<coverage>`, `<cards>`; `buildCriticUserContent` (`:162-186`), `kCriticUnitLimit = 24000` (`:30`).

---

## 3. Инварианты: где держатся сейчас

| Инвариант | Механизм сегодня | Что должно остаться после упаковки |
|---|---|---|
| **GH-02** `Σ planned == N` | `planQuotas` (`quota_planner.dart:238-242`) + `GenerationQuotas` assert (Σquota == planned) | Не трогаем: квоты P2 те же |
| `Σ accepted == N` или честный недобор | `_execute` (`:526-601`), `_buildResult` (`:1426-1481`) | Не трогаем |
| `accepted ≤ planned` **на юнит** | `acceptedHere >= requested` (`:1086`) + `remainingByUnit <= 0` (`:1088`) + `QuotaLedger.recordAccepted` | Не трогаем; упаковка передаёт в `UnitReply` **ровно свой** `requested` |
| `crossUnitLeak == 0` | `SourceProvenanceStage` ищет цитату подстрокой/термами **своего** юнита, чужое — `excerptFromOtherUnit` + счётчик | Маршрутизация обязана использовать **тот же** предикат (см. §5.3) |
| `<images>` строго по юниту | каталог приходит из `documentImagesByUnit[unitId]` (`unit_cards_generator.dart:197-198`) и `withCatalogIds` | **Юниты с изображениями/вложениями не упаковываются** (жёсткое правило) |
| `already_created` не дублируются | `NearDuplicateCardStage` (индекс на прогон) | Ничего не меняется: стадия видит карточки после маршрутизации |
| Добор и волны по юниту | `_updateStreaks`, `requestNextFor`, `_exhaustUnits` | `fewFacts` вычислять **по юниту** (§5.4), иначе преждевременное исчерпание |
| Уникальность id карточек | `cardIdFactory(unitId, attempt, cardIndex)` (`:1164`) | `attempt` — на юнит, `cardIndex` — на (юнит, attempt): уникальность сохраняется |

---

## 4. Решение: где живёт упаковка

**Рекомендуемая схема (этап 1, MVP):**

```
UnitCardsGenerator (не трогаем)        PackedUnitCardsGenerator (новый)
        │                                        │
        │  RoundRequest.units (N запросов)       │
        ├────────────────────────────────────────┤
        │                          UnitPackPlanner (домен, чистый):
        │                          units -> List<UnitPack>
        │                                        │
        │                          на пак → 1 HTTP-вызов через
        │                          CardsPartGenerator.generate(limit: Σquota, unitQuotas: …)
        │                                        │
        │                          UnitPackRouter (домен, чистый):
        │                          flat cards -> Map<unitId, List<payload>>
        │                                        │
        └────────────────────────────────────────┘
                       RoundReply(units: [UnitReply по каждому юниту])
```

Почему так:
- `_processReply` уже итерирует по `allocation` и берёт `reply.replyFor(unitId)` → упакованный ответ разрезается на `UnitReply` и проходит приёмку **без единой правки цикла**;
- S1 (один юнит) остаётся байт-в-байт прежним: пак из одного юнита не добавляет `<units>` (§6.1) — контрольный сценарий для A/B;
- упаковку можно выключить флагом (`unitPacking == null` → старый класс), т.е. откат — одна строка в `_generatorFor`.

**Правки, которые НЕ нужны на этапе 1:** `round_loop.dart`, `pipeline.dart`, `canonicalCardsResponseSchema`, системный промпт `gen-ru-v13`, `quota_planner.dart`, `unit_chunker.dart`.

---

## 5. Дизайн этапа 1 (MVP): один вызов — несколько юнитов

### 5.1 Что кладём в пак

Вход планировщика — `List<UnitCardRequest>` волны (`round_loop._call:991-1003`) + карта `Unit` (`UnitCardsGenerator._units`).

Правила (порядок применения):
1. **Один документ**: все юниты пака с одинаковым `Unit.fileId` (`unit.dart:88`). Смена `fileId` закрывает пак.
2. **Порядок плана**: юниты уже в порядке `quotas.units` (allocation строится по `quotas.units` в `_call`), пак собирается подряд — детерминированные байты запроса.
3. **Только `expanded == false`** и одинаковый `kind` (иначе смешение стратегий); `repairItems` непустые — отказ, как сейчас (`unit_cards_generator.dart:118-125`).
4. **Без изображений**: `documentImagesByUnit[unitId]` пуст **и** нет `attachments` с `fileName == unit.fileName`. Иначе юнит — одиночный пак.
5. Бюджет карточек: `Σ requested ≤ kPackMaxCards`.
6. Бюджет материала: `Σ unit.tokenEstimate ≤ kPackMaxMaterialTokens` (оценка `Unit.tokenEstimate` уже есть).
7. Предел юнитов: `≤ kPackMaxUnits`.

Константы (обоснование — §5.2):

```dart
const int kPackMaxCards = 8;            // 8*700+2048 = 7 648 < 8 192 (критик уже шлёт 8 192)
const int kPackMaxUnits = 8;
const int kPackMaxMaterialTokens = 6000; // ~15 000 симв. ≈ как крупный юнит S0
const int kPackMinUnits = 2;             // пак из 1 юнита = текущее поведение, без <units>
```

`kPackMaxCards` выводится из `maxOutputTokensFor` (`cards_part_generator.dart:160-167`): `cards ≤ (maxOutputTokens − kRoundOutputReserveTokens) / kRoundDefaultOutputTokensPerCard = (8192 − 2048)/700 = 8.77 → 8`. При `account.maxOutputTokens == null` (как в стенде и в live-бенче — аккаунт из `providerPresetById('deepseek')`) сервис возьмёт `request.maxOutputTokens` без клампа, поэтому 10 карточек дадут `max_tokens = 9 048` — выше фактического потолка DeepSeek 8 192 (в живом прогоне встречается ровно 8 192 у критика). Отсюда жёсткий кап 8.

### 5.2 Формат запроса (этап 1, схема A8.4 не меняется)

Материалы — **штатный** `SelectedUnits(packUnits).renderMaterials()` (`selected_units.dart:42`): каждый юнит уже отмечен строкой `## [unit:xxxx] Заголовок`, разделители файлов на месте. Ничего не изобретаем.

`<outline>` — `SelectedUnits(packUnits).renderOutline()`.

`<coverage>` — конкатенация `UnitCardRequest.coverageBlock` всех юнитов пака с префиксом-меткой:

```
юнит unit:6e2ef62e3e10c5ec → не покрыто: definition (якорь: …), procedure (якорь: …)
юнит unit:38370c150ebdb728 → не покрыто: term (якорь: …)
```

Бюджет: суммарно ≤ `2 × kCoveragePromptTokenLimit` (2 400 токен-экв., `TokenEstimator` chars/2.5); при переполнении блоки отбрасываются с конца (порядок плана). Полный вариант — §6.4.

Новый блок в **изменяемом хвосте** `<task>` (не в `<wishes>`!) — квоты по юнитам:

```
<units>
Верни карточки блоками в порядке ниже: сначала все карточки первого юнита,
затем второго. Не смешивай блоки. В каждом блоке — не больше указанного числа.
- unit:6e2ef62e3e10c5ec — 2 карточки
- unit:38370c150ebdb728 — 1 карточка
</units>
```

(Точная формулировка — ниже, §6.2; блок отправляется **только если в паке ≥ 2 юнита**.)

`<cards>` = `Σ requested` (тот же `limit`, что уходит в `GenerationRequest.limit`).

Технически: `CardsPartGenerator.generate` (`cards_part_generator.dart:110`) получает новый необязательный параметр `List<GenerationUnitQuota> unitQuotas = const []`, пробрасывает в `GenerationRequest.unitQuotas` (`generation_request.dart:17-43`), `CardGenerationService` (`:199-213`) — в `buildGenerationUserContent(..., unitQuotas: request.unitQuotas)`, которая рендерит блок в `<task>` (`generation_prompt.dart:111-114`, сразу после `<cards>`). Пустой список → **байты промпта не меняются** (все существующие байтовые тесты проходят).

### 5.3 Формат ответа и маршрутизация карточек по юнитам

**Этап 1: ответ остаётся каноническим A8.4** `{"cards":[…], "source_exhausted":…, "shortfall_reason":…}`; `splitValid` (`card_response_schema.dart:71`) и `payloadSink` не меняются вообще. Раскладываем сами.

Алгоритм `routePackReply(packUnits, cards)` — **чистая функция в домене**:

```dart
// 0) Предикат — ОДИН на весь код: экспортированный из provenance_stage.dart
bool excerptMatchesUnit(String excerpt, String unitText);  // бывший _matches

// 1) Для каждой карточки — множество юнитов пака, в тексте которых есть её цитата.
//    Цитаты нет/пустая -> candidates = {}.
candidates[i] = { u in pack | excerptMatchesUnit(card.source_excerpt, u.text) }

// 2) Монотонный курсор по порядку плана:
cursor = 0
for i in 0..cards.length-1:
    if candidates[i].isEmpty:
        assign(i, pack[cursor]);  unrouted++          // приёмка отклонит как excerptNotInUnit
    else if pack[cursor] in candidates[i]:
        assign(i, pack[cursor])                        // нормальный случай
    else:
        j = min { k >= cursor : pack[k] in candidates[i] }   // вперёд по порядку
        if j существует: cursor = j; assign(i, pack[j])
        else:  assign(i, first(candidates[i])); orderViolations++   // модель «вернулась» назад
    // счётчик на юнит: если у юнита уже набралось >= requested карточек —
    // overQuotaDropped++ (карточка всё равно уходит в UnitReply, цикл её отсечёт
    // по acceptedHere >= requested, round_loop.dart:1086)
```

Свойства:
- **`crossUnitLeak == 0` по построению**: назначаем только юниту, в тексте которого цитата реально есть (либо — при пустых `candidates` — «текущему», и тогда стадия корректно отклонит карточку, не увеличивая leak-счётчик);
- «утечка» как явление остаётся **невозможной**, даже если модель перепутала порядок: максимум получим `unrouted`/`orderViolations` (наблюдаемость), а не принятую карточку из чужого юнита;
- при полностью корректном ответе (блоки по порядку) маршрутизация сводится к «сколько карточек в блоке» — курсор просто идёт вперёд;
- счётчики `unrouted`, `orderViolations`, `overQuotaDropped` — геттеры генератора (как `httpCalls`/`returnedCards`), попадают в `summary.json` стенда и в audit-строку.

`UnitReply` строится на каждый запрошенный юнит (даже если карточек 0):

```dart
UnitReply(
  unitId: unitRequest.unitId,
  cards: [for (p in routed[unitId]) AcceptanceCard(p, sourceUnitId: unitRequest.unitId)],
  fewFacts: …,              // §5.4
  shortfallReason: null,     // §5.4 — НЕ прокидываем пак-уровневую причину
  truncatedChunks: packTruncated ? (первый юнит пака) : 0,   // см. §5.5
  salvagedCards: routedSalvagedCount,
)
```

`RoundReply(units: [...], httpCalls: packCalls)`.

### 5.4 `fewFacts` / `shortfall_reason`: самая тонкая семантика

Сейчас (`round_loop.dart:1363-1393`): `fewFacts && (cards == 0 || cards < requested)` → серия +1; серия 1 → expanded-retry юнита; серия ≥ 2 → юнит `exhausted` (остаток становится честным долгом).

В паке один `shortfall_reason` на всех. Наивное «проставить всем юнитам пака» **опасно**: перекос выдачи (модель дала 8 карточек на 8 юнитов, но 3/2/1/1/1/0/0/0) пометит три «голодных» юнита как исчерпанные через 2 волны, хотя материал у них есть → преждевременный недобор.

Правило этапа 1 (**реализовать именно так, тест — §8.3**):

```dart
packUnderDelivered = returnedCards < packRequestedCards
packSaidFewFacts   = packResult.shortfall == ShortfallReason.fewFacts
for (u in packUnits) {
  unitFewFacts =
      packSaidFewFacts &&            // модель сказала «материала мало»
      packUnderDelivered &&          // и пак недодал в сумме
      routed[u].isEmpty;             // и именно этот юнит не получил ничего
  // частичная выдача юнита при полной выдаче пака — НЕ fewFacts:
  // добор следующей волны просто попросит остаток (requestNextFor)
  shortfallReason = null;            // duplicates/outOfScope НЕ освобождают квоту (GH-02)
}
```

`truncatedChunks`/`salvagedCards`: точную принадлежность оборванного ответа к юниту восстановить нельзя. Этап 1: `truncatedChunks` вешаем на **первый** юнит пака (видно в `generation_plan_units`/диагностике), `salvagedCards` — фактическое число спасённых карточек, разложенных маршрутизацией. Это только отчётность; приёмку не меняет.

### 5.5 Части и повтор

Пак ≤ 8 карточек → нарезка по `kRoundMaxCardsPerRequest` (`cards_part_generator.dart:211-213`) не срабатывает. Один пак = один `CardsPartGenerator.generate` (внутри — уже существующий повтор после `truncated` с `kRoundRetryOutputTokens`). Цикл «пока remaining > 0» из `_generateUnit` (`:208-234`) в паке не нужен: `limit` пака уже = сумма квот.

### 5.6 Конкурентность и волны

- В паке воркер-пул `kUnitGenerationConcurrency = 3` (`unit_cards_generator.dart:46`) остаётся, но единица работы — **пак** (3 пака по 8 юнитов = 24 юнита в полёте, 3 запроса вместо 24). Rate limit улучшается, менять константу не нужно.
- `RoundLimits.genCallsPerWave = 4` считает вызовы **порта** (`round_loop.dart:1017`), а не HTTP; упаковка число вызовов порта в волне не увеличивает (1 вызов порта → k HTTP). Правки лимитов не нужны.
- `state.requestedTotal`/`yHat` (`_call:1020`, `:1428-1430`) не меняются: Σ requested тот же.

---

## 6. Точные правки

### 6.1 Этап 1 (MVP) — таблица

| # | Файл | Что | Точки |
|---|---|---|---|
| 1 | `lib/domain/generation/acceptance/provenance_stage.dart` | Сделать предикат публичным: `static bool excerptMatches(String excerpt, String unitText)` (переименовать `_matches:78-92`), `evaluate` вызывает его же. Поведение стадии — байт-в-байт | `:78-92`, `:63-71` |
| 2 | `lib/domain/generation/plan/unit_pack.dart` (новый) | `UnitPack`, `UnitPackLimits` (§5.1), `List<UnitPack> planUnitPacks(...)`, `Map<String,List<Map<String,Object?>>> routePackReply(...)` (§5.3). Чистый домен: без Flutter/сети, импортирует `unit.dart`, `round_loop.dart` (`UnitCardRequest`), `provenance_stage.dart` | новый файл |
| 3 | `lib/domain/generation/generation_request.dart` | `final List<GenerationUnitQuota> unitQuotas;` (const [], новый маленький класс `GenerationUnitQuota(unitId, cards)`) | `:17-43`, `:80-95` |
| 4 | `lib/api/generation/generation_prompt.dart` | В `buildGenerationUserContent` параметр `List<GenerationUnitQuota> unitQuotas = const []`; рендер `<units>` в `<task>` сразу после `<cards>`; **пустой список → вывод не меняется** | `:39-51`, `:111-114` |
| 5 | `lib/api/generation/card_generation_service.dart` | Проброс `unitQuotas: request.unitQuotas` | `:199-213` |
| 6 | `lib/api/generation/cards_part_generator.dart` | В `generate(...)` необязательный `List<GenerationUnitQuota> unitQuotas = const []` → в `GenerationRequest` (`:123-134`). Старые вызовы не меняются | `:110-157` |
| 7 | `lib/api/generation/packed_unit_cards_generator.dart` (новый) | `class PackedUnitCardsGenerator implements GenerationRoundGenerator`: геттеры `usage/httpCalls/returnedCards/returnedByUnit/packs/unroutedCards/orderViolations/overQuotaDropped`, отказ при `repairItems` (как `:118-125`), воркер-пул по пакам, сборка `UnitReply` (§5.3–5.5), защитный выключатель: если `unrouted/packCards > 0.35` на первых 2 паках — остаток прогона обслужить **по одному юниту** (лог `packUnsafe`) | новый файл |
| 8 | `lib/api/generation/generation_p_path.dart` | `unitPacking: UnitPackLimits?` в `GenerationPPathRunner` (рядом с `unitConcurrency:275`); передать в `RoundGenerationScope` и в `_generatorFor` (`:1371-1394`): `unitPacking == null` → старый `UnitCardsGenerator`, иначе `PackedUnitCardsGenerator`; ветка в `_GenerationStats.of` (`:2213-2229`) | `:201-290`, `:578-587`, `:1371-1394`, `:2213-2229` |
| 9 | `tool/orch3/cost_bench/bench.dart` | флаги `CB_PACK` (0/1), `CB_PACK_UNITS`, `CB_PACK_CARDS`, `CB_PACK_MATERIAL`; проброс в раннер; в `summary.json` — `pack`-блок; снять строку `kUnsupportedFlags['batching']` (`:78-80`), т.к. партия теперь инъектируема; `cardsCalls` (`:382-389`) — считать по `unit_ids` | `:60-92`, `:319-344`, `:382-389`, `:430-443` |
| 10 | `tool/orch3/cost_bench/scripted_transport.dart` | В записи вызова — `unit_ids` (все `## [id]` из `<materials>`), `pack_size`; `_cardsReply` (`:246-280`) — по возможности уважать `<units>` (брать квоты из блока), факты брать из блока своего юнита, `_cursor` — на (пак, юнит) | `:134-190`, `:246-280`, `:442-465` |
| 11 | `test/live/generation_bench_live_test.dart` | `TEZO_BENCH_PACK` (0/1) → `unitPacking` раннера (`:452-474`); в `summary.json` (`:536+`) — `pack`/`unrouted`/`order_violations` | `:452-474`, `:536-570` |

### 6.2 Текст блока `<units>` (готов к вставке)

Рендер (в `generation_prompt.dart`, после `<cards>`):

```dart
// unitQuotas непустой И >= 2 юнита (иначе блок не выводится: S1 байт-в-байт)
buffer.write('\n<units>\n');
buffer.write('Карточки делай блоком на каждый юнит ниже: сначала все карточки '
             'первого, затем второго и так далее. Блоки не смешивай, порядок '
             'блоков — как в материалах. Число карточек в блоке — не больше '
             'указанного. Цитата source_excerpt каждой карточки — дословно из '
             'текста своего блока.\n');
for (final q in unitQuotas) {
  buffer.write('- ${q.unitId} — ${q.cards}\n');
}
buffer.write('</units>');
```

Почему так: (а) блок в изменяемом хвосте — не ломает префиксное кэширование (кэшируется только системный промпт: живые замеры дают `hit = 8 832` в каждом вызове); (б) id юнита — тот же, что в `## [id]` материалов, модель его копирует без догадок; (в) без изменения системного промпта `gen-ru-v13` (байтовый тест `docs/prompts/gen-ru-v13.txt` не трогаем); (г) S1 не получает блок → сравнение «до/после» честное.

**Важно:** `section_id` для маршрутизации использовать нельзя — промпт прямо требует оставлять его `null` («идентификатор раздела проставляет приложение», `docs/prompts/gen-ru-v13.txt:269`), а `:168` противоречит ему (известное расхождение, см. C3b-F1/F4). Поэтому маршрутизация — по цитате (§5.3), а не по `section_id`.

### 6.3 Почему НЕ в `round_loop`

- `_processReply` уже изолирует юниты: `CardBatchContext(unitId, unitText)` (`:1070-1078`), слот-лимит `:1086`, ledger `:1088`, `onAccepted` — по юниту. Упаковка на уровне цикла дублировала бы эту логику и ломала бы `_updateStreaks`/`_exhaustUnits` (они принимают решение **по юниту**).
- P7-персистентность (`_emitUnitProgress` `:1189-1217`, `saveAccepted` по юниту) не зависит от того, сколько было HTTP-вызовов.
- `RoundCheckpoint.acceptedByUnit` (`:962-982`) уже по юниту.

### 6.4 Полный вариант (этап 1+) — ответ массивом по `unit_id`

Требование брифа «ответ — массив по `unit_id`» реализуется **отдельной канонической схемой** (прецедент — `cardsResponseSchemaV3`, `card_json_schema.dart:200-225`; канон A8.4 не трогаем):

```json
{
  "units": [
    {"unit_id": "unit:6e2ef62e3e10c5ec",
     "cards": [ { … те же 11 полей A8.4 … } ],
     "shortfall_reason": "fewFacts" | null}
  ],
  "source_exhausted": false
}
```

Схема (новая константа, проекции — существующий `projectCardSchema(flavor, canonicalSchema:)`, `provider_schema.dart:32-44`):

```dart
const Map<String, Object?> canonicalPackedCardsResponseSchema = /* object:
  units: array of object{ unit_id: string,
                           cards: <items = канон A8.4 cards.items>,
                           shortfall_reason: [string,null] },
  source_exhausted: boolean;
  required: [units, source_exhausted]; additionalProperties: false */
```

Проводка:
1. `GenerationRequest.packing` (enum `cards | packed`, дефолт `cards`) → `CardGenerationService` выбирает схему и режим разбора.
2. `CardResponseSchema.splitPackedValid(decoded)` → `List<({String unitId, List<Map> cards, ShortfallReason? shortfall})>`; поштучная проверка карточек — существующим `cardSchema` (`localCardItemSchema`), т.е. одна плохая карточка не рушит пакет. Корень без `units` → `rootInvalid` → **fallback на плоский разбор** (модель могла ответить по-старому).
3. `CardPayloadSink` → новый `PackedCardPayloadSink = void Function(String unitId, List<Map<String,Object?>>, ShortfallReason?)`, `PackedUnitCardsGenerator` собирает `UnitReply` **без маршрутизации** (атрибуция от модели) и **только валидирует**: `unit_id` ∈ пак; иначе карточка уходит в маршрутизацию по цитате (или отбрасывается, если и она не подтверждает).
4. Лестница совместимости ADR-021 (strict → без схемы с `max_tokens` → без схемы и `max_tokens`) — уже реализована в `_postWithFallbacks` (`card_generation_service.dart:335-378`); packed-режим использует её как есть. Провайдер без strict-схемы → промпт всё равно просит формат `units`, разбор терпимый (как `gen-cards-v3`).
5. Переименование/добавление промпта не нужно: правила `units` живут в `<task>`; если понадобится системный промпт `gen-ru-v14`, это отдельное решение (ADR + `docs/prompts/gen-ru-v14.txt` + байтовый тест) — **не на этом шаге**.

Дополнительно на полном варианте:
- `RoundRequest.packCoverage` (новое поле, `round_loop.dart:109-134`, заполняется в `_call:1012-1016`) — один слитый `<coverage>` на пак через новый `buildPackPromptContextBlocks(coverage, packedUnitIds)` в `coverage_prompt.dart:70` (группировка по `CoverageElement.unitId`, единый бюджет 1 200 ток.-экв.). Убирает конкатенацию из §5.2 и её раздувание.
- `already_created`: в пак-вызове передавать последние K принятых front-ов (`state.coverage`/`acceptedById` есть на месте `_call`) — снижает внутрипаковые дубли; блок в хвосте, кэш не страдает.
- `GenerationReport`: поля `packedCalls`, `packs`, `unroutedCards`, `orderViolations` (домен `generation_report.dart` + `_reportOf` `:1924-1958`) — чтобы качество упаковки было видно в живом бенче, а не только в логах.
- Перераспределение over-quota: если у юнита уже набрано `requested` карточек, а цитата ещё одной карточки совпадает **только** с ним — оставлять как есть (слот уже закрыт); если совпадает и с другим «голодным» юнитом пака — отдать голодному (заметно сокращает недобор паков с перекосом).

**Этап 2 (обязателен для цели ≤ 20): упаковка критика.**
Сейчас критик идёт порцией на юнит: `CardBatchContext(unitId, unitText)` → `CriticBatchRequest{cards, unitText, coverageBlock}` (`critic_stage.dart:108-132`) → 1 HTTP на юнит (S2: 42). Упаковка: `CriticBatchRequest` получает `List<({String unitId, String text})> units` и порция карточек кросс-юнитовая; в user-content (`critic_prompt.dart:162-186`) вместо одного `<unit>` — `<units>` с блоками, у каждой карточки в `<cards>` уже есть `id` → вердикты адресуются по id и раскладываются обратно без изменений. `evaluateBatch` (`critic_stage.dart:328-378`) уже режет по `maxCardsPerBatch=40` и устойчив к сбоям (fail-open) — менять только сборку запроса и лимит текста (`kCriticUnitLimit = 24000` → суммарный бюджет на пакет, например `min(40, 12 юнитов)`). Ожидание: 42 → 4…6 вызовов.

---

## 7. Приёмка по юнитам: что проверить, что менять

Ничего в приёмке не меняется, но обязательны проверки после правок:

1. `UnitReply` существует **на каждый** запрошенный юнит (цикл `_processReply:1045-1050` берёт `replyFor(unitId)`; отсутствие = `cards.isEmpty` = потеря).
2. `sourceUnitId` назначает приложение (`round_loop.dart:1066-1069`) — в паке приложение и есть маршрутизатор; payload `source_unit_id` не читается (проверить, что не начали читать).
3. `accepted ≤ requested` на юнит: маршрутизация не «переливает» карточки соседям сверх квоты (лишние всё равно отсекаются `:1086`, но считаем `overQuotaDropped`, чтобы видеть потери).
4. `cardIdFactory(unitId, attempt, cardIndex)` — `attempt` остаётся юнит-уровневым; в паке один вызов порта наращивает `attempt` **каждому** юниту пака (`_call:1004-1011`), поэтому `(unitId, attempt, cardIndex)` уникальны. Тест: все id в прогоне уникальны.
5. `_emitUnitProgress` (`:1189`) получает изменения покрытия **по юниту** — маршрутизация обязана складывать `AcceptanceCard` в правильный `UnitReply`, иначе покрытие уедет в чужой юнит.
6. `criticUnreliable`/`truncated` — не влияют: `truncatedChunks` учитывается в `_call:1021-1029` из `UnitReply`, поэтому атрибуция по §5.4 произвольна, но должна быть **ровно один раз** на пак (не дублировать на каждый юнит).

---

## 8. Тесты (новые файлы и кейсы)

### 8.1 Домен (без сети, самый дешёвый уровень)
`test/unit/domain/generation/plan/unit_pack_test.dart`
- один документ: два `fileId` → два пака; внутри пака порядок = порядок входа;
- бюджет карточек: 10 юнитов по 1 → паки `[8,2]`; 3 юнита по 3 → `[2? нет]` → 8/8/… (Σ 9 → `[8,1]`);
- бюджет материала: юниты по 4 000 ток. → по одному в пак;
- юнит с `documentImages`/вложением → одиночный пак;
- `kPackMinUnits`: один юнит → пак из 1 (поведение без `<units>`);
- Σ `requested` по пакам == Σ по всем юнитам (нет потерь и дублей);
- детерминизм: два вызова — одинаковый результат;
- `expanded:true` не смешивается с `false`.

`test/unit/domain/generation/plan/unit_pack_routing_test.dart`
- точная цитата (≥ 40 симв.) → свой юнит;
- короткая цитата (< 40) → термы → свой юнит;
- совпадение с двумя юнитами → курсор вперёд; цитаты нет ни в одном → `unrouted`, назначен текущему;
- перекос: ответ `[A,A,A,B,B]` при квотах `A:1,B:2` → `overQuotaDropped == 2`;
- «возврат назад» `[B,A]` → `orderViolations == 1`, оба назначены верно (в свои юниты);
- **свойство-тест (главный инвариант):** для случайных наборов карточек с цитатами из случайных юнитов — `∀ card: excerptMatches(card.excerpt, text(assignedUnit)) ∨ assigned == cursor-юнит без совпадения`; и число назначений, где совпадения не было, == `unrouted`. Это формальная фиксация `crossUnitLeak == 0`.

### 8.2 Промпт
`test/unit/api/generation/generation_prompt_units_test.dart`
- `unitQuotas == []` → вывод **байт-в-байт** равен текущему (взять текущую реализацию как эталон/golden);
- 1 юнит в паке → `<units>` **нет**;
- 2+ юнита → блок после `<cards>`, содержит id и квоты, порядок = порядку пака;
- блок не попадает в `<materials>`/`<wishes>` (префикс кэширования не тронут: `generationUserContentPrefix(content)` одинаков).

### 8.3 Генератор (фейковый `PayloadCardCaller`)
`test/unit/api/generation/packed_unit_cards_generator_test.dart`
- 8 юнитов по 1 карточке → **1** вызов caller, `httpCalls == 1`, `RoundReply.units.length == 8`;
- в запросе видно `<units>` с 8 строками и `<cards>8</cards>`; материалы содержат 8 `## [id]`;
- `fewFacts` **не** проставляется, когда пак недодал по числу, но модель не сказала `fewFacts`;
- `fewFacts` проставляется только «голодному» юниту, когда `shortfall == fewFacts` **и** пак недодал в сумме (тест на 3 юнита: [2,1,0] при `fewFacts` → только третий);
- `shortfallReason` у всех `null` даже при `duplicates/outOfScope`;
- пак с `truncated` → `truncatedChunks == 1` у первого юнита, спасённые карточки разложены;
- защитный выключатель: 2 пака подряд с `unrouted > 35 %` → третий запрос идёт по одному юниту (`packUnsafe`);
- конвейерная гарантия: `returnedByUnit` суммарно == числу карточек от caller.

### 8.4 Цикл раундов (регрессия, новые кейсы в существующих файлах)
`test/unit/domain/generation/acceptance/round_loop_test.dart` (+ `round_loop_exact_quantity_test.dart`)
- генератор, отдающий паки: `Σ accepted == N`, `acceptedByUnit ≤ planByUnit`;
- 2 волны: первая дала 5 из 8 → добор просит **остатки по юнитам** (проверить `RoundRequest.units[*].requested`);
- `fewFacts` от пака → серия 1 → expanded-retry только для «голодных»; серия 2 → `exhausted` и остаток честно недобирается.

`test/unit/domain/generation/acceptance/provenance_stage_test.dart` (дополнить)
- `excerptMatches` публичный предикат эквивалентен прежнему поведению стадии (таблица «цитата/юнит» → вердикт);
- счётчик `crossUnitLeak` остаётся 0, если карточки пришли уже разложенными (т.е. маршрутизация не «сдвигает» их в чужой юнит).

### 8.5 Интеграция P-пути
`test/integration/generation_p_path_pack_test.dart`
- материал из 12 мелких юнитов (как S2), `requestedCards = 12`: `result.report.requests ≤ 3`, `cards.length == 12`, `cross_unit_leak == 0`, `trivia/dup == 0`;
- юнит с изображением в том же прогоне не упаковывается: каталог `<images>` в его запросе только его;
- resume: снимок после первой волны → `resume` достраивает без дублей id карточек;
- выключенная упаковка (`unitPacking: null`) → число вызовов и байты запросов **идентичны** прежним (эталон: текущие тесты P-пути зелёные без изменений).

`test/integration/generation_p_path_pack_images_test.dart` — GH-04: 2 юнита, у одного `documentImages` → 2 отдельных вызова, ни одна карточка не получила `image_id` чужого каталога.

### 8.6 Guard
`test/guards/pack_no_schema_extension_test.dart` — канон A8.4 не изменён: `copyCanonicalCardsResponseSchema()` побайтово равен снимку; в `card_json_schema.dart` нет новых полей карточки вне `cardsResponseSchemaV3`.

---

## 9. Замер: как проверять на стендах

### 9.1 Offline (`tool/orch3/cost_bench`) — детерминированно, `hit = 0`

`dart run` **невозможен** (P-путь транзитивно тянет Flutter, `bench.dart:1-9`). Точка входа — `test/orch3/cost_bench_smoke_test.dart`, конфиг только через `--dart-define` (`BenchConfig.fromEnvironment`, `bench.dart:69`):

```powershell
# база (эталон: ¥0.199770 / ¥0.604066 / ¥1.199510)
fvm flutter test test/orch3/cost_bench_smoke_test.dart --no-pub `
  --dart-define=TEZO_BENCH=1 --dart-define=CB_SCENARIO=S2 --dart-define=CB_CARDS=50 `
  --dart-define=CB_TAG=s2r2base
# с упаковкой
fvm flutter test test/orch3/cost_bench_smoke_test.dart --no-pub `
  --dart-define=TEZO_BENCH=1 --dart-define=CB_SCENARIO=S2 --dart-define=CB_CARDS=50 `
  --dart-define=CB_PACK=1 --dart-define=CB_PACK_UNITS=8 --dart-define=CB_PACK_CARDS=8 `
  --dart-define=CB_PACK_MATERIAL=6000 --dart-define=CB_TAG=s2r2pack8
```

Второй, более удобный шов для A/B-ассертов — `test/integration/generation_p_path_injection_test.dart:76-99`: он вызывает `runCostBench(BenchConfig.fromEnvironment({...}))` напрямую и уже проверяет `callCount`/`tokensIn`/`costCny`/`cards.length` с точностью `1e-9`. Сюда добавляется кейс «пак 8 юнитов = 1 вызов» на синтетическом материале.

Смотреть в `bench/<run_id>.json`/`summary.csv`: `calls`, `tokens_in`, `cost_cny`, `accepted`, `rounds`, `cross_unit_leak`, `shortfall`, `units[*].accepted/planned`, `cards_calls_per_unit`. Сетка калибровки: `CB_PACK_UNITS ∈ {2,4,6,8}`, `CB_PACK_CARDS ∈ {4,6,8}` → выбрать максимум, при котором `accepted` не падает и `cross_unit_leak == 0`.
Offline-транспорт всегда `hit = 0` (`scripted_transport.dart:149`), поэтому **¥ на стенде завышает эффект** (§10.2).

### 9.2 Live (`test/live/generation_bench_live_test.dart`) — реальная экономика
```powershell
$env:DEEPSEEK_API_KEY=(read from store, not echoed); $env:TEZO_LIVE_TESTS='1'
$env:TEZO_BENCH_LABEL='s2r2'; $env:TEZO_BENCH_SCENARIOS='lab_all,fixture5'
$env:TEZO_BENCH_N='50'; $env:TEZO_BENCH_IMAGES='0'; $env:TEZO_BENCH_PACK='0'   # A
# затем TEZO_BENCH_PACK='1'                                                      # B
fvm flutter test --no-pub test/live/generation_bench_live_test.dart
```
Смотреть `summary.json`: `llm_calls`, `prompt_tokens`, `cache_hit_tokens`, `cache_hit_pct`, `cost_cny`, `cost_per_accepted_cny`, `accepted`, `wall_ms`, `first_card_ms`, `units`, `cross_unit_leak`, `shortfall`.
Живая база S0/50 уже есть: `calls=36`, `accepted=50/50`, `cost_cny=0.240174`, `hit_pct=89.5`, `wall_s=191.0`, `first_card_s=82.9` (`.dsh-orch3-live-r0-S0a.log`).

### 9.3 Что считается «успехом» этапа 1
| Метрика | Критерий |
|---|---|
| S2 offline `calls` | 125 → ≤ 55 (83 cards → ≤ 13) |
| S2 offline `cost_cny` | ≤ 0.45 (ожидание ~0.35…0.40) |
| `accepted` S2 | не ниже базы (44/50) — допуск −1 карточка |
| `cross_unit_leak` | строго 0 на всех сценариях |
| S1/50 offline | **байт-в-байт** 5 calls / ¥0.199770 / accepted 50 (контроль) |
| live S0/50 | `llm_calls` 36 → ≤ 14; `cost_cny` не выше базы; `accepted` не ниже 48 |

---

## 10. Δcalls / Δ¥ по baseline

### 10.1 Вызовы

| Сценарий | База (offline) | Этап 1 (карточки) | Этап 1+2 (+критик) |
|---|---|---|---|
| **S1/50** (1 юнит) | 5 | **5** (пак из 1 = no-op) | 5 |
| **S0/50** (37 юнитов, 50 карт.) | 70 = 38 cards + 32 critic | 38→7…10 + 32 ⇒ **39…42** | + критик: 32→4…6 ⇒ **11…16** |
| **S2/50** (50 юнитов, 50 карт.) | 125 = 83 cards + 42 critic | 83→7…10 + 42 ⇒ **49…52** | + критик: 42→4…6 ⇒ **11…16** |

Живая база S0/50 (S0a): 36 = 32 cards + 2 critic (критик выключился предохранителем после двух `drop/not_educational`) + 2 image_classifier ⇒ этап 1: 32→7…10 ⇒ **13…14** вызовов.

Формула этапа 1: `packs = ceil(units_волны / kPackMaxUnits)` при `Σquota ≤ kPackMaxCards`, плюс волны добора (при yield ≈ 1 их 0–2). Практическое правило: `cards_calls ≈ ceil(plannedCards / kPackMaxCards) + 1…3`.

### 10.2 ¥ — две конвенции, обе честные

**(а) Offline-стенд, `hit = 0`** (так считает `costCnyOf` при `cacheHitTokens = 0`): каждый удалённый cards-вызов уносит `estimate(system) = 11 171` ток. + хвост `<task>` (~200–300):
- S2: −74…−76 вызовов × ~11 400 ≈ −845 тыс. ток. ⇒ **−¥0.85** → `1.1995 → ~0.35` (−71 %);
- S0: −28…−31 × 11 400 ≈ −330 тыс. ⇒ **−¥0.33** → `0.604 → ~0.27` (−55 %);
- S1: 0.
Выход почти не меняется (те же карточки; рассуждение пака растёт сублинейно: +3…8 % completion ⇒ +¥0.005…0.01).

**(б) Live с реальным кэшем** (S0a: `prompt 9 749 = hit 8 864 + miss 885`, `completion 1 296`, `¥0.240174` при `hit_pct 89.5`):
- цена **одного** удалённого cards-вызова = `8 864 × ¥0.02/M` (кэш-хит) `+ ~300 × ¥1.00/M` (хвост) ≈ **¥0.0004…0.0011**;
- S0: −22…−25 вызовов ⇒ **−¥0.01…−0.03** (`0.240 → 0.21…0.23`, −4…−10 %);
- S2 (live-эквивалент базы ≈ ¥0.228 при той же доле кэша): −74 ⇒ **−¥0.03…−0.06** (−15…−25 %);
- **почему так мало:** 84 % живой цены — `completion` (S0a: `50 181 × $0.60/M`), а он при упаковке не падает; вход же на 89,5 % в кэше по ¥0.02/M.

**(в) Этап 1+2 (с критиком):** offline ещё −27…−36 вызовов на S0/S2 ⇒ S2 `~0.15`; live −¥0.01…−0.02 дополнительно, но главное — **цель ≤ 20 вызовов** (S2: 11…16).

**Вывод для решения:** упаковка — рычаг **числа вызовов и латентной дисперсии/429**, а не ¥. Ожидать в live «минус половину цены» нельзя; в offline-отчёте такой вид создаёт конвенция `hit = 0`.

---

## 11. Риски и как их ловить

| # | Риск | Признак | Ловушка |
|---|---|---|---|
| R1 | Модель путает блоки → карточка не от своего юнита | `unrouted`/`orderViolations` > 0 | `crossUnitLeak` остаётся 0 (предикат), но принятых меньше → добор дороже. Порог `unrouted/packCards > 0.35` на первых 2 паках ⇒ выключатель «по одному юниту» (`packUnsafe`) |
| R2 | Перекос выдачи: 5 карточек юниту с квотой 1 | `overQuotaDropped`, `shortfall` > 0 при `accepted < planned` | Блок `<units>` + кап `kPackMaxCards`; в полном варианте — перераспределение к «голодным» (§6.4) |
| R3 | Преждевременное исчерпание юнитов | `exhaustedUnits` вырос, `shortfall` вырос, `rounds` не вырос | Правило §5.4 = `packSaidFewFacts && packUnderDelivered && routed.isEmpty`; тест §8.3 |
| R4 | Утечка `<images>`/Vision между юнитами (GH-04) | `image_id` в карточке, которого нет в каталоге юнита | Пак только для юнитов без изображений/вложений; тест §8.5 |
| R5 | Обрыв ответа на паке теряет больше карточек | `truncatedChunks > 0`, `salvagedCards` | `kPackMaxCards = 8` (max_tokens 7 648 < 8 192); повтор с `kRoundRetryOutputTokens` уже есть; `salvageCards` спасает закрытые карточки |
| R6 | Регрессия S1/оффлайн-эталона | `calls != 5` или `cost_cny != 0.199770` | Пак из 1 юнита не шлёт `<units>`; отдельный контрольный прогон в §9.3 |
| R7 | Сломанный кэш префикса | `cache_hit_pct` упал относительно 89,5 | Блок `<units>` — в хвосте `<task>`; системный промпт не меняется; лимит буфера префикса не трогаем |
| R8 | Промпт-контракт: модель игнорирует `<units>` (в системном промпте такого блока нет) | перекос (R2) на всех паках | Этап 1 измерим без правки системного промпта; если перекос стабилен — отдельный шаг: `gen-ru-v14` (+ один абзац про `<units>`) с байтовым тестом и ADR, не смешивать с упаковкой |
| R9 | `resume` теряет/дублирует карточки | id карточек дублируются, `accepted` ≠ Σ | `(unitId, attempt, cardIndex)` — на юнит; тест resume §8.5. Пакеты детерминированы от allocation |
| R10 | `_GenerationStats.of` не увидел новый генератор | `units[*].produced = 0`, `tokensUsed = 0` в отчёте | Добавить ветку `generator is PackedUnitCardsGenerator` (`generation_p_path.dart:2213-2229`) |
| R11 | Стенд не видит паки: `unit_id` = первый юнит, `cards_calls_per_unit` врёт | метрики по юнитам расходятся с `report.units` | `unit_ids`/`pack_size` в запись вызова (`scripted_transport.dart:162-190`), агрегация в `bench.dart:382-389` |
| R12 | Стоимость пака выше: длинный контекст → больше reasoning | `completion_tokens` паков > суммы одиночных | Сравнивать `completion` до/после на стенде; при росте > 10 % уменьшить `kPackMaxCards` |

---

## 12. Порядок работ (чтобы не переоткрывать код)

1. **S2-R2a (0,5 дня)**: `excerptMatches` — публичный (#1), `unit_pack.dart` (#2) + тесты §8.1. Ничего не подключено, прод не меняется.
2. **S2-R2b (0,5 дня)**: `GenerationUnitQuota` + `<units>` в промпте (#3–#5) + тест §8.2 (байтовый контроль пустого случая).
3. **S2-R2c (1 день)**: `PackedUnitCardsGenerator` (#7) + флаг раннера (#8) + `_GenerationStats` + тесты §8.3, §8.4.
4. **S2-R2d (0,5 дня)**: стенд `CB_PACK*`, `unit_ids`, `TEZO_BENCH_PACK` (#9–#11); прогоны §9.1 по сетке; зафиксировать дефолты.
5. **S2-R2e (0,5–1 день)**: live A/B S0/S2 без/с упаковкой (§9.2), проверить §9.3; `journal/STATE.md`, ADR-запись (упаковка юнитов + протокол `<units>`, если признан постоянным).
6. **S2-R3 (1–1,5 дня, отдельная задача)**: упаковка критика (§6.4) — без неё цель «S2 ≤ 20» недостижима.
7. **S2-R4 (опционально)**: ответ массивом по `unit_id` (отдельная схема + `splitPackedValid` + fallback на плоский разбор) — когда этап 1 покажет, что маршрутизация по цитате надёжна.

**Definition of Done этапа 1:** S2 offline `calls ≤ 55`, `cost_cny ≤ 0.45`, `accepted ≥ 43`, `cross_unit_leak == 0`; S1 offline байт-в-байт; live S0 `calls ≤ 14`, `accepted ≥ 48`, `cost_cny` не выше базы; все новые тесты зелёные; `flutter analyze` 0 issues; откат — `unitPacking: null`.

---

## 13. Что осталось за кадром (осознанно)

- **Промпт `gen-ru-v13` не трогаем.** В нём есть расхождения, которые упаковка обостряет (`section_id` `:168` vs `:269`), но правка промпта — отдельный рычаг с байтовым тестом и ADR; в этом плане он не нужен.
- **`<already_created>` в паке** (этап 1 не передаёт — как и весь P-путь; дедуп держит `NearDuplicateCardStage`). Дешёвое улучшение — пункт полного варианта.
- **Router/knowledge-map** не затрагиваются: S2 идёт без пожеланий, роутер не вызывается; S0 с пожеланиями — 1 вызов в offline-потоке нет (regex), в live может быть 1.
- **Латентность**: упаковка не уменьшает время первой карточки (барьер волны — `_runWave` ждёт ответа всех юнитов волны, `round_loop.dart:844-882`), но уменьшает число «медленных хвостов» (меньше вызовов → меньше шансов на один медленный). Живой замер `first_card_ms` в §9.2 покажет.
