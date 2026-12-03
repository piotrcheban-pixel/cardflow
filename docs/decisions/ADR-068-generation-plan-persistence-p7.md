# ADR-068 — Персистентный план прогона, покрытие и возобновление (P7.1/P7.2)

**Статус:** принято (2026-12-01). P7.1 — данные, миграция, store, JSON-кодеки.
P7.2 — resume-логика P4-цикла (`GenerationRoundLoop.resume`), тесты п. 6 и
`<coverage>` после перезапуска (§7). **P7.3 (ADR-076, 2026-12-03):** store
проведён в production P-путь, снимок пишется по ходу, UI «Продолжить»
подключён (L269/L270 закрыты). Схема v4 не менялась; границы §7 и раздела
«Границы» ниже дополнены ADR-076.

**Контекст.** P4 даёт цикл раундов и конвейер приёмки, P6 — семантического
критика, но прогон живёт в памяти: закрытие приложения теряет план, покрытие и
принятые карточки, а повторный запуск заново парсит материал. Нужна персистентная
основа, чтобы «Продолжить (23 из 50)» восстанавливало прогон **без повторного
парсинга и без повторных запросов**, а «карточки есть, покрытие потеряно» было
невозможно по конструкции. На момент P7.1 P4 ещё не был проведён в production
(L264), поэтому слой был test-only; **P7.3** (ADR-076) подключил его к
production P-пути и UI.

## Решение

### 1. Схема v4: четыре таблицы, владелец — `generation_jobs`

`schemaVersion = 4` (`app_database.dart`), миграция 3 → 4 — `createTable` +
**явный `createIndex`** (Migrator индексы вместе с таблицей не создаёт).
`generation_jobs` остаётся живым совместимым представлением SPEC A5: поля не
удаляются и не переименовываются, статус/счётчики синхронизируются. v3-журнал
(`generation_runs`, `generation_units`, `generation_batches`, `card_drafts`,
`knowledge_maps`) не меняется.

**`generation_plan_units`** — PK `(job_id, unit_id)`:
`order_index`, `heading_path` (JSON-массив), `file_name`, `text`, `content_hash`
(SHA-256 точного текста), `quota_target`, `quota_done`, `status`,
`attempt`, `few_facts_streak`, `top_up_attempts`, `last_reason`, `updated_at`.
Индексы `(job_id, status)`, `(job_id, order_index)`.

**`generation_coverage_elements`** — PK `(job_id, unit_id, element_id)`:
`order_index`, `kind`, `anchor`, `status`, `card_ids_json` (JSON-массив id),
`updated_at`. Индекс `(job_id, status)`; `(job_id, unit_id)` покрыт префиксом PK —
отдельный индекс был бы дублирующим.

**`generation_cards`** — третья таблица, отклонение от «двух таблиц» задания:
PK `(job_id, unit_id, part_index, attempt, card_index)`, `card_id`, `content_hash`,
`card_json` (формат `generated_card_json` v1), `created_at`.

**`generation_coverage_rejections`** (добавлена владельцем в P7.1):
PK `(job_id, unit_id, element_id, content_hash)`, `reason`, `created_at`;
индекс `(job_id, unit_id)`. После resume `<coverage>` юнита содержит строки
«`hash — reason`», и модель не переспрашивает уже отклонённое.

**Статусы.** `status` — TEXT + `CHECK` в БД (`pending | in_progress | done |
exhausted | failed`); причина — **отдельная** `last_reason` (открытый словарь:
`fewFacts` для `exhausted`, `GenerationErrorCode.name` для `failed`), строка
статуса причину не содержит. Домен — `PlanUnitStatus` со строгим `fromWire`
(неизвестное значение — `FormatException`).

**CHECK — спайк пройден.** `CustomExpression<bool>` в `.check()` сериализуется в
dump (`dsl_features.check.dart_expression`) и регенерируется в `schema_v4.dart`
как `$customConstraints`; `SchemaVerifier.migrateAndValidate` проходит, реальный
SQLite отвергает неизвестный статус (тест `schema_migration_v4_test.dart`).
Откат на домен-уровень («CHECK или эквивалент») не понадобился.

### 2. Почему `generation_cards` — отдельная таблица (вопрос 1)

Идемпотентность по `(jobId, unitId, partIndex, attempt, cardIndex)` требует
таблицы с этим PK; `card_drafts` привязан к `generation_runs` (v3) и не подходит
для P7-job. Конкретно:

- `card_drafts.run_id` — FK на `generation_runs`; P7-прогон не создаёт строку
  v3-журнала (изоляция путей, пока P4 не в production — L264), и создавать её
  «для галочки» значило бы завести P7 в журнал v3.
- `card_drafts` — журнал **импорта**: PK = uuid, уникальность по
  `(run_id, content_hash)`, обязательный `batch_index`, поля `imported_*`;
  ключ части-попытки туда не ложится без nullable-колонок, где у v3-строк
  половина NULL, и `importRunCards` начал бы видеть P7-карточки как черновики.
- `partIndex` в `card_json` не индексируется и не является ограничением: ключ
  идемпотентности обязан быть PK, а не соглашением.

`jobId` и v3-`runId` — один и тот же id (ADR-051, `generation_runs.id ==
generation_jobs.id`); P7 владеет `generation_jobs`, v3 продолжает жить на
`card_drafts`. Журналы не пересекаются.

### 3. Семантика `attempt` (вопрос 2)

- `generation_plan_units.attempt` — **глубина повторов юнита**: максимум по
  номерам попыток его частей. `0` — запросов не было; `1` — первая попытка;
  `2` — запрос повторяли после сбоя (429/5xx/обрыв). Это не число раундов —
  доборы считает `top_up_attempts`.
- `generation_cards.attempt` — номер попытки **части** (1-based): лимит «4
  попытки на чанк» (п.5 задания) относится к паре `(unit, part)`, и номер
  попытки — часть ключа идемпотентности. Карточки одного ответа различает
  `card_index`.
- Повтор той же пары с **другим** содержимым — `StateError` (не «тихая» подмена
  сохранённого ответа); точное совпадение хешей — успешный no-op.
- Попытки, не давшие карточек, в БД не пишутся: бюджет 4 попыток после
  перезапуска начинается заново (§7; попытки, давшие карточки, продолжаются с
  `attempt + 1`).

### 4. `headingPath`, `cardIdsJson`, текст юнита (вопросы 4–6)

- `heading_path` — JSON-массив строк (`["Лабораторная работа № 5","Цель
  работы"]`), пустой допустим. P1 `Unit.headingPath` — список, `renderOutline`
  склеивает через ` · `; строка с разделителем потеряла бы иерархию.
- `card_ids_json` — JSON-массив `card_id` в порядке принятия, без дублей (как
  `CoverageElement.cardIds`). Не объект: порядок и список — единственное, что
  нужно `<coverage>`/отчёту.
- `text` + `content_hash` — рекомендация владельца: resume без парсинга, хеш
  для проверки изменений источника. Дополнительно `file_name` — иначе строка
  `Файл: <имя>` в `<materials>` после resume отличалась бы от исходной; и
  `order_index` — порядок плана (задание само допускает индекс `(jobId, order)`).
- Не персистим `kind/mass/pages/charStart/charEnd/tokenEstimate`: после
  планирования они не участвуют в resume (план квот зафиксирован, покрытие
  хранит якоря, `<materials>` одного юнита собирается из `id + file_name +
  headingPath.last + text`). Snapshot отдаёт `PlanUnitState`, а не «поддельный»
  `Unit` — это осознанная граница.

### 5. Транзакционность и идемпотентность (п. 2–3 задания)

- **`openPlan`** — одна транзакция: `generation_jobs` (`insertOrIgnore`,
  `running`) + строки плана + элементы покрытия (`insertOrIgnore`). Юниты с
  нулевой квотой сразу `done` — иначе «вечно pending» делал бы прогон
  резюмируемым. Повторный `openPlan` не сбрасывает принятое.
- **`saveAccepted`** — **одна транзакция**: карточки (`insertOrIgnore` по PK) +
  слияние элементов покрытия (статус не понижается, `card_ids` объединяются с
  сохранением порядка, каждое id обязано существовать в прогоне) + rejections +
  счётчики юнита (`quota_done` считается по БД, а не инкрементом — повтор не
  удваивает; `attempt` — максимум; статус `pending → in_progress → done`, но
  `exhausted/failed` не «воскресают»). Исключение на любом шаге откатывает всё,
  включая карточки.
- **Rejections**: `saveAccepted(..., rejections)` пишет их в той же транзакции;
  отдельный `saveRejections` — когда принятых карточек нет. Запись идемпотентна
  по PK; `element_id = ''` — отказ **на уровне юнита** (домен P4 отклоняет
  карточку юнита, элемента не знает), `content_hash` — `CoverageRejection.frontHash`
  (ровно то, что печатает `<coverage>`).
- **`saveRound`** — транзакция по плану: `quota_done`/статус из
  `GenerationRoundResult`, `attempt/fewFactsStreak/topUpAttempts/lastReason` —
  **абсолютные** значения из `PlanUnitRoundUpdate` (не дельты: повтор
  идемпотентен). `GenerationRoundResult` не несёт fewFacts-серию и глубину
  попыток — они живут во внутреннем состоянии P4, поэтому store принимает их
  явно (P7.2 заполнит из `_RunState`).
- **`generation_jobs` — best-effort вне транзакции** (после коммита): сбой
  синхронизации представления не откатывает принятое (как и существующее
  поведение, ADR-059). Источник истины — таблицы плана.
- **`loadSnapshot`** восстанавливает план, покрытие, rejections и принятые
  карточки. Накопленные термы покрытия **пересчитываются** по `card_ids` из
  сохранённых карточек (`matchedCoverageTerms`): иначе следующая карточка после
  resume считалась бы по пустой базе и элемент остался бы `partial` там, где до
  перезапуска закрылся бы. Повреждённая строка — `FormatException`.
- **`latestResumableRunId`** — задание `running` с юнитом в `pending/in_progress`,
  последнее по `updated_at`; `done/partial/cancelled` и полностью закрытые планы
  не находятся. P7.3 (ADR-076) использует это для баннера «Продолжить».

### 6. JSON-кодеки

`lib/domain/generation/persistence/`: `unit_json.dart`,
`selected_units_json.dart`, `quota_plan_json.dart`, `coverage_state_json.dart` —
версия 1 в каждом объекте, строгий разбор (неизвестная версия/вид/статус/
причина, отсутствующее обязательное поле, неверный тип/диапазон, дубли id —
`FormatException`). `CoverageState` кодируется вместе с `rejections`; для
восстановления добавлена фабрика `CoverageState.restored(elements, matchedTerms,
rejections)`. Store использует кодеки `Unit` (путь заголовков, хеш текста) и
`generated_card_json` v1 для карточек; остальные кодеки — версионированная
граница resume-контракта (P7.2).

### 7. P7.2: resume цикла P4 и `<coverage>` после перезапуска

**API.** `GenerationRoundLoop.fromSnapshot(snapshot, generator, pipeline, critic)`
— единый вход восстановления: квоты P2 (`Σ quotaTarget`) и тексты юнитов
берутся из снимка, документ/парсер/планировщик не участвуют.
`GenerationRoundLoop.resume(snapshot)` восстанавливает `_RunState` и продолжает
план; `planUnitUpdates` отдаёт абсолютные `attempt/fewFactsStreak/topUpAttempts`
для `DriftGenerationPlanStore.saveRound` (в P7.1 эти поля заполнять было некому).

**Что восстанавливается.** `accepted`/`acceptedByUnit` — по `generation_cards`;
`coverage` — из снимка (`CoverageState.restored`: статусы, `cardIds`,
`matchedTerms` по карточкам, rejections); `ledger` — `QuotaLedger.restored`
(`initial` = квоты P2, `remaining = quotaTarget − quotaDone`, `activeTarget =
remaining`); `rejectedByReason` — счёт по восстановленным rejections;
`fewFactsStreak`/`attempt`/`topUpAttempts` — из юнитов; `terminal` =
`done/exhausted/failed`; `rounds = 0`, `segmentAccepted = 0`.

**Правило плана нового раунда.** Завершённые юниты (`done`) не входят в план:
их остаток 0. Терминальные (`exhausted/failed`) не запрашиваются, даже если
квота формально не добита (снимок `failed` с остатком — честный shortfall,
`exhaustedMaterial`). Запрашивается ровно остаток каждого открытого юнита;
`<coverage>` каждого запроса собирается из восстановленного покрытия и потому
содержит ранее закрытые элементы («покрыто: … ×N») и ранее отклонённые
(«hash — reason» из `generation_coverage_rejections`).

**Валидация до запуска** (`ArgumentError`, до первого запроса): отменённый
прогон; чужой план (id + `quotaTarget` не совпали); `quotaDone` не равен числу
принятых карточек; карточка/отказ/элемент покрытия неизвестного юнита; дубли
юнитов. Восстановление не «домысливает» состояние.

**Полностью закрытый план** — no-op: 0 вызовов генератора, `accepted` = снимок,
`remaining = planned − accepted`, `stopReason = done | exhaustedMaterial`.
Поэтому повторный запуск после коммита не создаёт ни запросов, ни дублей.

**Учёт отрезка.** `accepted`, `acceptedByUnit`, `remaining`,
`remainingQuotaByUnit`, `exhaustedUnits` — абсолютные за прогон (их пишет
`saveRound`, и `accepted > quotaTarget` там запрещён). `requestedTotal`, `yHat`
(`segmentAccepted / requestedTotal`), `rounds`, `roundYields`, доборы,
`needsFixCards`, repair- и critic-счётчики — по возобновлённому отрезку: номера
волн и счётчики в схеме не персистятся. `critic.reset()` в начале resume:
`criticUnreliable` сбрасывается (вопрос 3).

**Ответы на вопросы задания.**

1. **Fix queue не персистится** (L271): `fix_hint` и оригинальная карточка не
   пишутся, `generation_repair_queue` = v5 не вводится. После resume слот
   непринятой карточки открыт (она не занимала квоту), и карточка заново
   проходит детерминированные стадии и критика; цена — лишний раунд, не потеря
   данных. `needsFixCards`/`repair*` — счётчики отрезка.
2. **Бюджет 4 попыток после перезапуска начинается заново.** Попытки без
   карточек в БД не пишутся (`attempt` растёт из `saveAccepted` и `saveRound`),
   поэтому падение в середине шторма повторов не запирает часть. Ограничители —
   `maxRounds`, лимит запросов, отмена (L272).
3. **`criticUnreliable` сбрасывается** (`CriticStage.reset()` в начале resume):
   каждый отрезок — свежая проверка; breaker — защита от плохой сессии, а не
   разрешение принимать остаток плана без критика.
4. **`attempt` продолжается с `snapshot.attempt + 1`, не сбрасывается.**
   `UnitCardRequest.attempt` — монотонный номер **запроса юнита** (1-based,
   initial → expanded → redistribution → repair); хранилище пишет его как
   `generation_cards.attempt` (адаптер различает части через `partIndex`; P4
   юнит не режет, `partIndex = 0`). Сброс на 1 сломал бы ключ
   `(job, unit, part, attempt)`: повтор с тем же содержимым был бы принят за
   успешный no-op и новые карточки молча потерялись бы, с другим — `StateError`.
   `attempt ≠ раунды ≠ попытки части`: пропуски номеров (попытка без карточек)
   безвредны, номер — только различитель. `fewFactsStreak` наоборот
   восстанавливается: это факт о материале, а не о сессии.
5. **Отмена**: `DriftGenerationPlanStore.markCancelled` — надёжная транзакция
   `status = cancelled` + `cards_count`; `done/partial/error` не
   перезаписываются, неизвестный job — `ArgumentError`, повтор идемпотентен.
   Частичный результат остаётся в `generation_cards`; «черновик» предпросмотра —
   `loadSnapshot(jobId).acceptedCards` при открытии экрана, отдельного поля нет.
   `latestResumableRunId()` отменённый не находит; `resume` отменённого —
   `ArgumentError` (отмена — решение пользователя, а не сбой).
6. **Fake clock**: `test/helpers/fake_clock.dart` — `now` + `waits` + `delay`,
   инжектируется в существующий `GenerationHttpClient.delay`; глобального
   времени и `fake_async` нет (`RetryPolicy.jitter` и `parseRetryAfter(now:)`
   уже инжектируются). Тест: 429 с `Retry-After: 7` × 4 попытки → паузы
   `[7,7,7]`, виртуальное время +21 с, итог `rateLimited(retryAfter: 7)`.

**Тесты.** `test/unit/domain/generation/acceptance/round_loop_resume_test.dart`
(11: восстановление accepted/remaining/attempt, no-op после коммита, fewFacts,
rejectedByReason/yHat, reset критика, отказы до запуска, правило плана,
фактический `<coverage>`); `test/integration/generation_plan_resume_flow_test.dart`
(3, реальная drift-БД: падение между юнитами → снимок консистентен → resume
добирает, `<coverage>` из БД, no-op после коммита, отмена + черновик);
`test/unit/api/http/retry_after_fake_clock_test.dart` (2) + `test/helpers/fake_clock.dart`.
P4/P6/P7.1-тесты не менялись (`round_loop_test.dart` 22/22 без diff).

**Границы P7.2 (на момент среза).** Поток персистентности внутри цикла
(«принято → `saveAccepted`») тогда не добавлялся — это проводка P4 (L264); в
интеграционном тесте роль адаптера играл тест. **P7.3 (ADR-076)** добавил
`onUnitProgress`/`onCheckpoint`, `cardIdFactory` и подключил UI «Продолжить»;
схема v4 не менялась.

## Границы

- **P7.3:** prompt-only и сканы не резюмируются (тема/байты вложений не
  хранятся в v4); пожелания/имя колоды не персистятся; изображения
  восстановленных карточек не переписываются после P8 — см. ADR-076.
- Принятые P7-карточки **не импортируются в колоду напрямую**: импорт живёт в
  v3-пути (`DriftGenerationCardStore.importRunCards`) и вызывается
  предпросмотром (ADR-075 §3); после resume снимок-карточки попадают в тот же
  предпросмотр. Отдельного импорта P7-store нет — решение ADR-076.
- Повторные попытки, не давшие карточек (429/5xx), не хранятся: бюджет 4 попыток
  после перезапуска начинается заново (§7).
- Rejections не атрибутированы элементу (`element_id = ''`): P4 отклоняет
  карточку юнита; атрибуция к элементу — возможное расширение (v5), PK таблицы
  её допускает.
- Байты изображений не хранятся (P8); `generated_card_json` v1 не несёт
  `source_anchor_text/section` и `gateReasons` — как и у v3-черновиков.

## Тесты

- `test/unit/data/db/migrations/schema_migration_v4_test.dart`: 3→4 через
  `testWithDataIntegrity<v3.DatabaseAtV3, v4.DatabaseAtV4>` (A5-строки и
  v3-журнал переживают, новые таблицы пусты, индексы на месте, CHECK отвергает
  неизвестный статус), пустая v3, понижение/будущая версия 5 — `StateError`,
  `.bak` для 3→4 (копия — v3 без таблиц P7).
- `test/migrations/migration_test.dart` и `test/.../schema_migration_v2_test.dart`:
  снимки v1–v4, `migrateAndValidate` 1→4/2→4/3→4, onCreate v4.
- `test/unit/data/db/schema_test.dart`: 19 таблиц, 8 индексов, колонки P7,
  fail-fast 4→5.
- `test/unit/domain/generation/persistence/*_test.dart`: round-trip и строгий
  разбор четырёх кодеков (включая rejections и восстановление термов).
- `test/unit/data/generation/drift_generation_plan_store_test.dart`: открытие
  плана, повторный `openPlan`, `loadSnapshot` (план/покрытие/карточки/остаток,
  восстановление термов), идемпотентность приёмки, `StateError` на другой ответ
  той же части, **атомарность** (триггер `RAISE(ABORT)` на запись покрытия /
  rejections откатывает карточки), `saveRejections` + `<coverage>`, `saveRound`
  (квоты/статусы/attempt/streak/задание), `latestResumableRunId`.
- `test/unit/domain/generation/acceptance/round_loop_resume_test.dart`:
  восстановление `_RunState` из снимка (accepted/remaining/attempt/fewFacts/
  rejectedByReason/yHat), no-op после коммита по счётчику вызовов генератора,
  reset критика, отказы до запуска, правило плана нового раунда и фактический
  `<coverage>` запроса (закрытые элементы + «hash — reason»).
- `test/integration/generation_plan_resume_flow_test.dart` (реальная drift-БД):
  падение между юнитами → `loadSnapshot` консистентен → resume добирает остаток
  и не дублирует карточки; `<coverage>` из БД; повторный запуск после коммита —
  no-op; отмена (`markCancelled` + черновик = `acceptedCards`).
- `test/unit/api/http/retry_after_fake_clock_test.dart` +
  `test/helpers/fake_clock.dart`: 429 `Retry-After: 7` × 4 попытки на виртуальных
  часах (паузы 7/7/7, +21 с), 400 без повторов и без движения времени.

## Альтернативы

- **Расширить `card_drafts`** — отклонено: FK на `generation_runs` (v3), журнал
  импорта, ключ части-попытки не выражается без nullable-колонок и смешения
  словарей (см. §2).
- **`partIndex` в `card_json`** — отклонено: нет индексации и ограничения БД;
  идемпотентность стала бы соглашением.
- **Хранить текст в `generation_jobs`/файлах** — отклонено: колонки
  `generation_jobs` заморожены SPEC A5, а внешние файлы сделали бы resume
  зависимым от того, чего после перезапуска может не быть.
- **Не персистить rejections** — отклонено владельцем: иначе после resume
  `<coverage>` теряет «отклонено: hash — reason» и модель переспрашивает уже
  отвергнутое; одна миграция v4 дешевле, чем v5 позже.
- **CHECK только на уровне домена** — не понадобилось: спайк подтвердил
  round-trip CHECK через dump/schema generate и SchemaVerifier (§1).
