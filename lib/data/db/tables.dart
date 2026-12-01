// Drift-таблицы схемы SQLite CardFlow — SPEC A5 (10 таблиц, schemaVersion=1).
//
// Имена таблиц/колонок — snake_case как в SPEC: drift по умолчанию переводит
// имена геттеров в snake_case (`deckId` → `deck_id`). Data-классы переименованы
// (`@DataClassName('DeckRow')` и т.п.), чтобы не конфликтовать с доменными
// сущностями `Deck`/`Card` из `lib/domain/`.
//
// Время хранится как INTEGER epoch **миллисекунды** (UTC), bool — как 0/1:
// маппинг в `DateTime`/`bool` делают репозитории (`lib/data/db/epoch.dart`),
// а не drift, чтобы формат в БД был ровно по SPEC A5.
//
// P7.1 (ADR-068) добавляет персистентный план прогона: четыре таблицы
// `generation_plan_units`, `generation_coverage_elements`, `generation_cards`
// и `generation_coverage_rejections`. Владелец строки — `generation_jobs`
// (живое совместимое представление SPEC A5); v3-журнал (`generation_runs`,
// `card_drafts`) не меняется.
import 'package:drift/drift.dart';

/// Колоды (SPEC A5: `decks`).
@DataClassName('DeckRow')
class Decks extends Table {
  /// Уникальный идентификатор (`TEXT PRIMARY KEY`).
  TextColumn get id => text()();

  /// Отображаемое имя.
  TextColumn get name => text()();

  /// Настройки планировщика, JSON-объект (`DEFAULT '{}'`).
  TextColumn get settingsJson => text().withDefault(const Constant('{}'))();

  /// Момент архивации (epoch ms), `NULL` — колода активна.
  IntColumn get archivedAt => integer().nullable()();

  /// Момент создания (epoch ms).
  IntColumn get createdAt => integer()();

  /// Момент последнего изменения (epoch ms).
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Карточки (SPEC A5: `cards`).
///
/// `basic_reversed` — две строки с взаимными `sibling_id`; `ON DELETE CASCADE`
/// удаляет карточки вместе с колодой (FK включаются в `beforeOpen`).
@DataClassName('CardRow')
@TableIndex(name: 'idx_cards_deck_due', columns: {#deckId, #due})
@TableIndex(name: 'idx_cards_hash', columns: {#deckId, #contentHash})
class Cards extends Table {
  /// Уникальный идентификатор (`TEXT PRIMARY KEY`).
  TextColumn get id => text()();

  /// Колода-владелец.
  TextColumn get deckId =>
      text().references(Decks, #id, onDelete: KeyAction.cascade)();

  /// Лицевая сторона (вопрос).
  TextColumn get front => text()();

  /// Обратная сторона (ответ).
  TextColumn get back => text()();

  /// Подсказка без раскрытия ответа.
  TextColumn get hint => text().nullable()();

  /// Тип: `basic | basic_reversed | cloze`.
  TextColumn get cardType => text()();

  /// Теги, JSON-массив строк (`DEFAULT '[]'`).
  TextColumn get tagsJson => text().withDefault(const Constant('[]'))();

  /// Идентификаторы медиа, JSON-массив строк (`DEFAULT '[]'`).
  TextColumn get mediaJson => text().withDefault(const Constant('[]'))();

  /// LaTeX-разметка, если есть.
  TextColumn get latex => text().nullable()();

  /// JSON масок Image Occlusion, если есть.
  TextColumn get occlusionJson => text().nullable()();

  /// Ссылка на исходный документ (`source_docs.id`), если есть.
  TextColumn get sourceDocId => text().nullable()();

  /// Цитата для кнопки «Почему?», если есть.
  TextColumn get sourceExcerpt => text().nullable()();

  /// Состояние уровня приложения: `new | learning | review | relearning`.
  TextColumn get state => text()();

  /// Состояние FSRS (сырой JSON адаптера), если карточка планировалась.
  TextColumn get fsrsJson => text().nullable()();

  /// Денормализованный `due` (epoch ms), если запланирована.
  IntColumn get due => integer().nullable()();

  /// Приостановлена: 0/1 (`DEFAULT 0`).
  IntColumn get suspended => integer().withDefault(const Constant(0))();

  /// Отложена до момента (epoch ms), если есть.
  IntColumn get buriedUntil => integer().nullable()();

  /// Флаг пользователя: 0/1 (`DEFAULT 0`).
  IntColumn get flagged => integer().withDefault(const Constant(0))();

  /// Парная карточка `basic_reversed`.
  TextColumn get siblingId => text().nullable()();

  /// Хеш дедупликации `front + "\u0000" + back`, если посчитан.
  TextColumn get contentHash => text().nullable()();

  /// Момент создания (epoch ms).
  IntColumn get createdAt => integer()();

  /// Момент последнего изменения (epoch ms).
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Журнал повторений (SPEC A5: `review_logs`).
@DataClassName('ReviewLogRow')
@TableIndex(name: 'idx_review_logs_card', columns: {#cardId})
class ReviewLogs extends Table {
  /// Уникальный идентификатор.
  TextColumn get id => text()();

  /// Карточка, к которой относится повторение.
  TextColumn get cardId => text()();

  /// Оценка: 1 Again, 2 Hard, 3 Good, 4 Easy (SPEC A5).
  IntColumn get rating => integer()();

  /// Момент повторения (epoch ms).
  IntColumn get reviewedAt => integer()();

  /// Режим повторения.
  TextColumn get mode => text()();

  /// Флаг распознавания: 0/1 (`DEFAULT 0`).
  IntColumn get recognitionFlag => integer().withDefault(const Constant(0))();

  /// Запланированный интервал, дни.
  RealColumn get scheduledDays => real().nullable()();

  /// Фактический интервал, дни.
  RealColumn get actualDays => real().nullable()();

  /// Длительность ответа, мс.
  IntColumn get elapsedMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Лог практических тренировок (SPEC A5: `practice_logs`).
@DataClassName('PracticeLogRow')
class PracticeLogs extends Table {
  /// Уникальный идентификатор.
  TextColumn get id => text()();

  /// Карточка, к которой относится тренировка.
  TextColumn get cardId => text()();

  /// Режим тренировки.
  TextColumn get mode => text()();

  /// Момент тренировки (epoch ms).
  IntColumn get reviewedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Медиа-файлы карточек (SPEC A5: `media`).
@DataClassName('MediaRow')
class Media extends Table {
  /// Уникальный идентификатор.
  TextColumn get id => text()();

  /// Карточка-владелец.
  TextColumn get cardId => text()();

  /// Путь к файлу в каталоге медиа.
  TextColumn get path => text()();

  /// MIME-тип.
  TextColumn get mimeType => text()();

  /// Размер файла, байт.
  IntColumn get size => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Исходные документы для генерации (SPEC A5: `source_docs`).
@DataClassName('SourceDocRow')
class SourceDocs extends Table {
  /// Уникальный идентификатор.
  TextColumn get id => text()();

  /// Колода, к которой привязан документ.
  TextColumn get deckId => text()();

  /// Путь к файлу.
  TextColumn get path => text()();

  /// Отображаемое название.
  TextColumn get title => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Метаданные синхронизации (SPEC A5: `sync_meta`).
///
/// Post-MVP: таблица создаётся заранее по SPEC A9, логика не пишется.
@DataClassName('SyncMetaRow')
class SyncMeta extends Table {
  /// Идентификатор устройства.
  TextColumn get deviceId => text().nullable()();

  /// Последняя синхронизация в HLC (Hybrid Logical Clock).
  TextColumn get lastSyncHlc => text().nullable()();
}

/// Задания генерации карточек через API (SPEC A5: `generation_jobs`).
@DataClassName('GenerationJobRow')
class GenerationJobs extends Table {
  /// Уникальный идентификатор.
  TextColumn get id => text()();

  /// Статус: `running | done | partial | error | cancelled`.
  TextColumn get status => text()();

  /// Момент создания (epoch ms).
  IntColumn get createdAt => integer()();

  /// Провайдер API.
  TextColumn get provider => text().nullable()();

  /// Модель провайдера.
  TextColumn get model => text().nullable()();

  /// Израсходовано токенов.
  IntColumn get tokensUsed => integer().nullable()();

  /// Версия встроенного системного промпта.
  TextColumn get promptVersion => text().nullable()();

  /// Машинный код ошибки для retry-логики.
  TextColumn get errorCode => text().nullable()();

  /// Сколько карточек получено.
  IntColumn get cardsCount => integer().nullable()();

  /// Сколько фрагментов обработано.
  IntColumn get chunkCount => integer().nullable()();

  /// JSON со списком файлов.
  TextColumn get filesJson => text().nullable()();

  /// Колода, куда импортированы карточки.
  TextColumn get resultDeckId => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Прогон генерации v3 (TASK «Срез 8», ARCH §2 этап 8, ADR-051).
///
/// `generation_jobs` (SPEC A5) остаётся совместимым представлением для UI:
/// его поля не удаляются и не переименовываются. Новая строка здесь — та же
/// сущность прогона, но с этапом стейт-машины (`stage`), версиями промптов и
/// связью с партиями/черновиками: `generation_runs.id == generation_jobs.id`.
@DataClassName('GenerationRunRow')
class GenerationRuns extends Table {
  /// Идентификатор прогона (совпадает с `generation_jobs.id`).
  TextColumn get id => text()();

  /// Этап стейт-машины (`GenerationStage.wireName`, домен).
  TextColumn get stage => text()();

  /// Статус задания для `generation_jobs.status` (совместимость, SPEC A5).
  TextColumn get status => text()();

  /// Момент создания (epoch ms).
  IntColumn get createdAt => integer()();

  /// Момент последнего изменения (epoch ms).
  IntColumn get updatedAt => integer()();

  /// Провайдер API (id аккаунта, как в `generation_jobs`).
  TextColumn get provider => text().nullable()();

  /// Модель провайдера.
  TextColumn get model => text().nullable()();

  /// Колода, куда импортированы карточки (совместимо с `result_deck_id`).
  TextColumn get deckId => text().nullable()();

  /// Версии промптов прогона, JSON-объект (`{"understanding": ..., ...}`).
  TextColumn get promptVersionsJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Единицы карты знаний прогона (TASK «Срез 8»: восстановление партий).
///
/// Карта знаний — результат этапа Understanding; чтобы после перезапуска
/// продолжить с места остановки, партии восстанавливаются по тем же единицам,
/// а не собираются заново.
@DataClassName('GenerationUnitRow')
class GenerationUnits extends Table {
  /// Прогон-владелец.
  TextColumn get runId =>
      text().references(GenerationRuns, #id, onDelete: KeyAction.cascade)();

  /// Стабильный id единицы (`ku:<fragmentId>#<индекс>`).
  TextColumn get unitId => text()();

  /// id раздела `ContentModel`.
  TextColumn get sectionId => text()();

  /// Короткая тема единицы.
  TextColumn get topic => text()();

  /// Вид единицы (`KnowledgeUnitKind.wireName`).
  TextColumn get kind => text()();

  /// Самодостаточное утверждение.
  TextColumn get statement => text()();

  /// Важность (доля 0..1).
  RealColumn get salience => real()();

  /// Составное утверждение (0/1).
  IntColumn get splittable => integer()();

  /// Якоря единицы, JSON-массив `{block_id, quote}`.
  TextColumn get anchorsJson => text()();

  /// Порядок единицы в карте (стабилен между перезапусками).
  IntColumn get orderIndex => integer()();

  @override
  Set<Column> get primaryKey => {runId, unitId};
}

/// Журнал партии прогона (TASK «Срез 8»: долг и продолжение с места остановки).
///
/// Счётчики — те же, что у `GenerationBatchLedger` домена: заказ карточек
/// считается долгом, а `status` отличает «ещё не запускалась» от «упала», чтобы
/// восстановление не считало незавершённую партию выполненной.
@DataClassName('GenerationBatchRow')
class GenerationBatches extends Table {
  /// Прогон-владелец.
  TextColumn get runId =>
      text().references(GenerationRuns, #id, onDelete: KeyAction.cascade)();

  /// Номер партии в плане (с 0, без пропусков).
  IntColumn get batchIndex => integer()();

  /// Статус партии (`GenerationBatchStatus.wireName` домена).
  TextColumn get status => text()();

  /// Бюджет партии: сколько карточек запрошено у модели.
  IntColumn get requested => integer()();

  /// Сколько карточек вернула модель.
  IntColumn get generated => integer().withDefault(const Constant(0))();

  /// Сколько отброшено валидацией.
  IntColumn get invalid => integer().withDefault(const Constant(0))();

  /// Сколько отброшено как точный дубль.
  IntColumn get duplicates => integer().withDefault(const Constant(0))();

  /// Сколько запросов модели ушло на партию (повторы и добор).
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Явная причина недобора (`ShortfallKind.wireName`), если объявлена.
  TextColumn get cause => text().nullable()();

  @override
  Set<Column> get primaryKey => {runId, batchIndex};
}

/// Черновик принятой карточки (TASK «Срез 8», ARCH §3.5).
///
/// Пишется в момент принятия (`CardSink`), до импорта в колоду: падение на
/// пятом батче не теряет первые четыре. Импорт идемпотентен по
/// (`run_id`, `content_hash`) — уникальный индекс ниже. Байты изображений в
/// БД не пишутся: только структура карточки (`card_json`), изображения
/// разрешаются при импорте.
@DataClassName('CardDraftRow')
@TableIndex(
  name: 'idx_card_drafts_run_hash',
  columns: {#runId, #contentHash},
  unique: true,
)
class CardDrafts extends Table {
  /// Уникальный идентификатор черновика.
  TextColumn get id => text()();

  /// Прогон-владелец.
  TextColumn get runId =>
      text().references(GenerationRuns, #id, onDelete: KeyAction.cascade)();

  /// Партия, в которой карточка принята (для журнала и восстановления).
  IntColumn get batchIndex => integer()();

  /// Хеш содержимого `front + "\u0000" + back` — ключ идемпотентности импорта.
  TextColumn get contentHash => text()();

  /// Единица карты знаний, по которой построена карточка (`unit_id`, v3).
  TextColumn get unitId => text().nullable()();

  /// Угол карточки (`angle`, v3); `NULL` — основная карточка.
  TextColumn get angle => text().nullable()();

  /// Структура карточки, JSON (без байтов изображений).
  TextColumn get cardJson => text()();

  /// Момент принятия (epoch ms).
  IntColumn get createdAt => integer()();

  /// `cards.id`, если карточка импортирована в колоду.
  TextColumn get importedCardId => text().nullable()();

  /// Момент импорта (epoch ms), `NULL` — ещё не импортирована.
  IntColumn get importedAt => integer().nullable()();

  /// Вторая сторона пары дублей (TASK «Срез 13»): `content_hash` другого
  /// черновика этого прогона либо `deck:<cards.id>` для карточки колоды.
  ///
  /// Пара не удаляет карточку: импорт её сохраняет, пометка лишь переносится
  /// из памяти прогона в журнал (L219).
  TextColumn get isDuplicateOf => text().nullable()();

  /// Уровень каскада дедупа (`exact|normalized|semantic|embeddings`);
  /// `NULL` — карточка дублем не признана.
  TextColumn get dedupLevel => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Кэш карт знаний на БД (TASK «Срез 8»: повторный материал не платит за
/// Understanding).
///
/// Ключ — документ и хеш его содержимого (правка файла даёт новый ключ),
/// значение — JSON карты знаний v1. Ключи API и тексты материалов сюда не
/// попадают: хранится только структура карты.
@DataClassName('KnowledgeMapRow')
class KnowledgeMaps extends Table {
  /// id документа (`doc:<имя файла>`).
  TextColumn get documentId => text()();

  /// Хеш содержимого документа.
  TextColumn get contentHash => text()();

  /// JSON карты знаний (версия схемы — в самом JSON).
  TextColumn get mapJson => text()();

  /// Момент записи (epoch ms).
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {documentId, contentHash};
}

/// Строка плана прогона P7: сколько карточек задано юниту и что уже принято
/// (ADR-068).
///
/// Владелец — `generation_jobs.id` (`run_id` v3-журнала не используется):
/// P7-прогон не создаёт строку `generation_runs` и не попадает в v3-восстановление.
/// `heading_path` — JSON-массив заголовков (P1 `Unit.headingPath`), `text` —
/// сохранённый текст юнита: resume не повторяет парсинг. `attempt` — глубина
/// повторов юнита (максимум по попыткам его частей), `top_up_attempts` — доборы.
/// `last_reason` — машинный код причины для `exhausted`/`failed`; статус
/// причину не содержит.
@DataClassName('GenerationPlanUnitRow')
@TableIndex(name: 'idx_plan_units_job_status', columns: {#jobId, #status})
@TableIndex(name: 'idx_plan_units_job_order', columns: {#jobId, #orderIndex})
class GenerationPlanUnits extends Table {
  /// Прогон-владелец (`generation_jobs.id`).
  TextColumn get jobId =>
      text().references(GenerationJobs, #id, onDelete: KeyAction.cascade)();

  /// Стабильный id юнита P1 (`Unit.id`).
  TextColumn get unitId => text()();

  /// Порядок юнита в плане (стабилен между перезапусками).
  IntColumn get orderIndex => integer()();

  /// Путь заголовков, JSON-массив строк.
  TextColumn get headingPath => text()();

  /// Имя файла-источника: строка `Файл: <имя>` в `<materials>` обязана
  /// совпадать после resume.
  TextColumn get fileName => text()();

  /// Текст юнита (единственный материал промпта; resume не парсит файл заново).
  ///
  /// SQL-имя — `text` (`.named`): геттер `text` перекрыл бы builder `text()`
  /// базового класса `Table`.
  TextColumn get unitText => text().named('text')();

  /// SHA-256 (hex) точного текста юнита: P7.2 сверяет материал с исходником.
  TextColumn get contentHash => text()();

  /// Сколько карточек назначено юниту (`QuotaPlan` / `GenerationQuota`).
  IntColumn get quotaTarget => integer()();

  /// Сколько карточек уже принято (считается по `generation_cards`).
  IntColumn get quotaDone => integer().withDefault(const Constant(0))();

  /// Состояние юнита: `pending | in_progress | done | exhausted | failed`.
  ///
  /// CHECK в БД — «эквивалент» доменного enum: неизвестное значение не
  /// запишется, а чтение всё равно строгое (`PlanUnitStatus.fromWire`).
  TextColumn get status => text().check(
    const CustomExpression<bool>(
      "status IN ('pending','in_progress','done','exhausted','failed')",
    ),
  )();

  /// Глубина повторов юнита: максимум по номерам попыток его частей.
  IntColumn get attempt => integer().withDefault(const Constant(0))();

  /// Серия `fewFacts` подряд (P4): второй эпизод делает юнит исчерпанным.
  IntColumn get fewFactsStreak => integer().withDefault(const Constant(0))();

  /// Сколько доборов (top-up/expanded/перераспределение) пришлось на юнит.
  IntColumn get topUpAttempts => integer().withDefault(const Constant(0))();

  /// Машинный код причины для `exhausted` (`fewFacts`) или `failed`
  /// (`GenerationErrorCode.name`); `NULL` — причина не объявлена.
  TextColumn get lastReason => text().nullable()();

  /// Момент последнего изменения (epoch ms).
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {jobId, unitId};
}

/// Образовательный элемент покрытия прогона P7 (ADR-068).
///
/// Прямое продолжение P3 `CoverageElement`: после перезапуска `<coverage>`
/// строится по статусам и якорям из этой таблицы, а не по повторному разбору
/// документа. `card_ids_json` — JSON-массив `generation_cards.card_id` в порядке
/// принятия. `order_index` сохраняет порядок элементов: id вида
/// `cov:<unitId>#10` лексикографически не сортируется.
@DataClassName('GenerationCoverageElementRow')
@TableIndex(name: 'idx_coverage_job_status', columns: {#jobId, #status})
class GenerationCoverageElements extends Table {
  /// Прогон-владелец (`generation_jobs.id`).
  TextColumn get jobId =>
      text().references(GenerationJobs, #id, onDelete: KeyAction.cascade)();

  /// Юнит плана (`generation_plan_units.unit_id`).
  TextColumn get unitId => text()();

  /// Стабильный id элемента P3 (`cov:<unitId>#<индекс>`).
  TextColumn get elementId => text()();

  /// Порядок элемента внутри юнита.
  IntColumn get orderIndex => integer()();

  /// Вид элемента (`TargetKind.wireName`).
  TextColumn get kind => text()();

  /// Дословная якорная фраза материала (≤120 символов).
  TextColumn get anchor => text()();

  /// `uncovered | partial | covered` (CHECK — как у юнитов).
  TextColumn get status => text().check(
    const CustomExpression<bool>("status IN ('uncovered','partial','covered')"),
  )();

  /// JSON-массив принятых карточек, закрывающих элемент (в порядке принятия).
  TextColumn get cardIdsJson => text().withDefault(const Constant('[]'))();

  /// Момент последнего изменения (epoch ms).
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {jobId, unitId, elementId};
}

/// Принятая карточка прогона P7 — ключ идемпотентности части (ADR-068).
///
/// `PK (job_id, unit_id, part_index, attempt, card_index)` — это и есть
/// идемпотентность по `(jobId, unitId, partIndex, attempt)`: повторная приёмка
/// того же ответа не создаёт дублей, а `card_index` различает карточки одного
/// ответа. `card_id` — детерминированный стабильный id (одна функция для store
/// и цикла), он же попадает в покрытие. Формат `card_json` — существующий
/// `generated_card_json` v1.
@DataClassName('GenerationCardRow')
class GenerationCards extends Table {
  /// Прогон-владелец (`generation_jobs.id`).
  TextColumn get jobId =>
      text().references(GenerationJobs, #id, onDelete: KeyAction.cascade)();

  /// Юнит плана.
  TextColumn get unitId => text()();

  /// Номер части юнита (`UnitPart.index`; 0 — юнит не режется).
  IntColumn get partIndex => integer()();

  /// Номер попытки части (1-based): повтор после 429/5xx или падения.
  IntColumn get attempt => integer()();

  /// Порядковый номер карточки в ответе части (0-based).
  IntColumn get cardIndex => integer()();

  /// Стабильный id карточки (детерминированный; попадает в покрытие).
  TextColumn get cardId => text()();

  /// SHA-256 (hex) `front + "\u0000" + back` — как у `card_drafts`.
  TextColumn get contentHash => text()();

  /// Структура карточки, JSON (без байтов изображений; P8).
  TextColumn get cardJson => text()();

  /// Момент приёмки (epoch ms).
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {jobId, unitId, partIndex, attempt, cardIndex};
}

/// Отклонённые карточки прогона P7 (ADR-068): обратная связь `<coverage>`.
///
/// После resume блок `<coverage>` юнита содержит строки
/// «`hash — reason`» для уже отклонённых карточек, чтобы модель не
/// переспрашивала. `element_id` — атрибуция к элементу; домен P4 отклоняет
/// карточку на уровне юнита (`CoverageRejection` не знает элемента), поэтому
/// сейчас это пустая строка «на уровне юнита» (зафиксировано в ADR);
/// `content_hash` — `CoverageRejection.frontHash`, ровно то значение, которое
/// печатает `<coverage>`.
@DataClassName('GenerationCoverageRejectionRow')
@TableIndex(
  name: 'idx_coverage_rejections_job_unit',
  columns: {#jobId, #unitId},
)
class GenerationCoverageRejections extends Table {
  /// Прогон-владелец (`generation_jobs.id`).
  TextColumn get jobId =>
      text().references(GenerationJobs, #id, onDelete: KeyAction.cascade)();

  /// Юнит, к которому относилась карточка.
  TextColumn get unitId => text()();

  /// Элемент покрытия; `''` — отказ на уровне юнита (см. doc-комментарий).
  TextColumn get elementId => text()();

  /// Стабильный хеш front-а отклонённой карточки (`CoverageRejection.frontHash`).
  TextColumn get contentHash => text()();

  /// Машинная причина (`CardReasonCode.wireName`).
  TextColumn get reason => text()();

  /// Момент отказа (epoch ms).
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {jobId, unitId, elementId, contentHash};
}

/// Пользовательские настройки (SPEC A5: `app_settings`).
@DataClassName('AppSettingRow')
class AppSettings extends Table {
  /// Ключ настройки.
  TextColumn get key => text()();

  /// Значение, JSON.
  TextColumn get valueJson => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Пресеты конструктора сессии (SPEC A5: `session_presets`, A6.7).
@DataClassName('SessionPresetRow')
class SessionPresets extends Table {
  /// Уникальный идентификатор.
  TextColumn get id => text()();

  /// Название пресета.
  TextColumn get name => text()();

  /// Конфигурация сессии, JSON.
  TextColumn get configJson => text()();

  /// Момент создания (epoch ms).
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}
