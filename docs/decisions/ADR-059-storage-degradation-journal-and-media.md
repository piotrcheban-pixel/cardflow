# ADR-059 — Журнал генерации не блокирует карточки; сбой медиа не теряет карточку

**Дата:** 2026-11-29 · **Статус:** принято (итерация «Фикс сохранения данных генерации») ·
**Связано:** ADR-005, ADR-015, ADR-024, ADR-047, ADR-048, ADR-057; SPEC A8.5/A8.6;
`lib/api/generation/{generation_pipeline,generation_diagnostics}.dart`,
`lib/data/generation/{drift_generation_job_repository,drift_generation_card_store}.dart`,
`lib/data/db/database_opener.dart`, `lib/domain/generation/{generation_run,generation_card_store}.dart`,
`lib/ui/{app,main}.dart`, `lib/ui/generation/{generation_screen,generation_preview_screen}.dart`;
тесты `test/unit/api/generation/generation_pipeline_storage_test.dart`,
`test/unit/data/db/database_writable_probe_test.dart`,
`test/unit/data/generation/drift_generation_card_store_media_degradation_test.dart`,
`test/integration/generation_storage_readonly_flow_test.dart`,
`test/widget/app_storage_readonly_test.dart`; диагноз — `journal/storage-fix/diagnose.md`

## Контекст

Owner-note: при попытке сгенерировать карточки появляется
«Не удалось сохранить данные генерации: хранилище недоступно. Проверьте свободное
место и права доступа к папке данных приложения», генерация блокируется.

Диагноз (факты — `journal/storage-fix/diagnose.md`):

- каталог проекта несёт Low-метку целостности с наследованием
  (`S:AI(ML;OICI;NW;;;LW)`), поэтому `build\windows\x64\runner\Release\cardflow.exe`
  тоже Low; Windows запускает такой процесс с токеном `S-1-16-4096`;
- Low-процессу **читать** `%APPDATA%` разрешено, **писать** — нет. Проверено зондом:
  `select` из БД владельца — ок (392 карточки), `INSERT` — `attempt to write a
  readonly database`, создание файла в `%APPDATA%` и `%TEMP%` — `Permission denied`
  (`errno 13` / `WinError 5`);
- SQLite открывает файл без прав как **read-only** и не сообщает об этом: приложение
  стартует, показывает библиотеку, и падает на **первой записи** —
  `GenerationPipeline.run` → `jobRepository.save(initialJob)`. В `generation_jobs`
  владельца последняя строка — 22.11 (успешный прогон), падающая попытка не
  оставила даже строки `running`;
- «сохранять во временную папку» для Low-процесса **невозможно**: `%TEMP%` тоже
  недоступен на запись. Единственный корректный выход для этого окружения —
  запускать сборку без Low-метки (ZIP → распаковка вне каталога проекта).

До этой итерации ADR-048 §3 делал любой сбой хранилища фатальным: журнал и
карточки были в одном классе, поэтому недоступность **диагностической** записи
отменяла выдачу карточек. L204 прямо фиксировал: «приложение не самолечится».

## Решение

### 1. Журнал задания (`generation_jobs`) — best-effort

- `GenerationPipeline` пишет журнал только через `_saveJob`/`_jobById`: сбой
  хранилища (`GenerationException(storageUnavailable)` из репозитория или маркеры
  `storage_failure.dart` для сторонних реализаций) **не пробрасывается**.
- Флаг `_journalUnavailable` поднимается один раз за запуск; дальнейшие записи в
  этом запуске не делаются (заведомо недоступное хранилище не тратит время).
- `retryFailed` при недоступном чтении журнала продолжает добор с новым заданием
  в памяти: карточки `previous` уже у пользователя.
- Причина сбоя пишется в debug-диагностику `GenerationDiagnostics.storageFailure`
  (действие + реальный текст: `attempt to write a readonly database`,
  `Access is denied`). Release — no-op, секреты редактируются (ADR-024).
- `GenerationRunResult.journalUnavailable` сообщает UI, что карточки получены
  **без** журнала; экран генерации показывает строку ARB
  `generationJournalUnavailable`.

Граница с ADR-048 §3: `storageUnavailable` **остаётся фатальным для карточек**
(импорт в колоду). Журнал — диагностика, а не данные пользователя.

### 2. Иллюстрации при импорте — best-effort

- `DriftGenerationCardStore._writeImage` ловит сбой `MediaStore.writeMedia`
  (нет прав на каталог, занятый путь, нет места, отсутствующий `MediaStore`) и
  возвращает `null`: карточка сохраняется без картинки, импорт продолжается.
- `GenerationImportResult.failedImages` считает потери; предпросмотр показывает
  число рядом с итогом импорта (ARB `generationImportImagesFailed`, ICU plural).
  Метаданные атрибуции (`*.meta.json`) не критичны: их сбой карточку не трогает.
- Указатель `generation_jobs.result_deck_id` пишется best-effort: карточки уже
  записаны, и откатывать их из-за журнала нельзя.

### 3. Импорт говорит причину, а не «не удалось»

- Сбой транзакции импорта, похожий на сбой хранилища, переводится в
  `GenerationException(storageUnavailable)` (`details` с реальным текстом);
  собственные ошибки (`StateError` про ненайденную колоду) остаются как есть.
- `GenerationPreviewScreen._import` ловит `GenerationException` и показывает
  строку ARB `generationErrorStorageUnavailable` вместо общей
  `generationImportError`.

### 4. Старт честно предупреждает о read-only БД

- `isDatabaseReadOnly(File)` (`database_opener.dart`) — проба **реальной записи**:
  `PRAGMA user_version = <текущее значение>` отдельным соединением `sqlite3`
  (значение не меняется; журнал создаётся и удаляется). `BEGIN IMMEDIATE` для
  пробы не годится: на read-only соединении SQLite берёт блокировку и падает
  только на записи — проверено на Windows.
- Проба не объявляет read-only при `SQLITE_BUSY`/`SQLITE_LOCKED` и прочих сбоях:
  ложная причина хуже отсутствия подсказки, реальный сбой всплывёт на своём шаге.
- `OpenedDatabase.storageReadOnly` → `CardFlowApp(storageReadOnly:)` → после
  первого кадра снекбар `storageReadOnlyNotice` (12 с) с причиной и действием:
  «скопируйте приложение в другую папку (например, «Загрузки») и запустите оттуда».
  Старт **не блокируется**: библиотека читается, данные не переносятся (ADR-005).

## Альтернативы

1. **Перенести БД/медиа в `%TEMP%` при отсутствии прав** — отклонено: для
   Low-процесса `%TEMP%` тоже недоступен (факт зонда), а автоматический перенос
   каталога данных раздваивает базу и нарушает ADR-005; пользователь увидел бы
   чужие/пустые данные без явного согласия.
2. **Считать сбой журнала фатальным (как в ADR-048)** — отклонено: это ровно тот
   блокер, на который жалуется владелец. Карточки — продукт, журнал — диагностика.
3. **Тихо игнорировать сбой медиа** — отклонено: «тихий недобор» запрещён
   (ретро TASK 04); потеря показывается числом, а не молчанием.
4. **Показывать сырой текст исключения в UI** — запрещено SPEC A8.6/ADR-024:
   в UI — только ARB, сырой текст остаётся в debug-диагностике (по нему диагност
   отличает права от места и блокировки).

## Последствия

- Генерация в read-only окружении **работает**: карточки формируются, предпросмотр
  открывается, пользователь видит предупреждение о журнале. Сохранить карточки в
  колоду по-прежнему нельзя — это честно сообщается (`storageUnavailable`).
- В обычном (записываемом) окружении поведение прежнее: журнал пишется, все
  статусы и `error_code` на месте; `journalUnavailable` = `false`.
- Потеря файлов иллюстраций больше не отменяет импорт, но видна числом.
- Новые строки ARB: `storageReadOnlyNotice`, `generationJournalUnavailable`,
  `generationImportImagesFailed`; сырые исключения в UI не попадают.
- Схема БД не менялась (`schemaVersion = 3`), промпты не менялись.
- Ограничения: L204 (данные в read-only режиме не сохраняются; перенос каталога —
  продуктовое решение), L244 (Low-метка каталога проекта — среда запуска),
  L248 (v3-путь использует свой журнал `generation_runs` и остаётся фатальным
  при сбое хранилища; путь не включён по умолчанию).

## Проверка

- `test/unit/api/generation/generation_pipeline_storage_test.dart` — журнал
  недоступен → карточки, `journalUnavailable`, реальный текст в диагностике;
  повтор после сбоя чтения продолжается; сеть/модель не превращаются в
  `storageUnavailable`.
- `test/integration/generation_storage_readonly_flow_test.dart` — **настоящая
  read-only БД** (атрибут Windows / права `444`): production-путь открытия,
  `DriftGenerationJobRepository`, `DriftGenerationCardStore`, `MediaStore`;
  генерация отдаёт карточки, импорт → `storageUnavailable`, `details` содержит
  `readonly`.
- `test/unit/data/generation/drift_generation_card_store_media_degradation_test.dart`
  — каталог медиа заменён файлом: карточка импортирована, `failedImages = 1`.
- `test/unit/data/db/database_writable_probe_test.dart` — проба на read-only файле
  (открытие БД и чтение работают, `storageReadOnly = true`) и на записываемой.
- `test/widget/app_storage_readonly_test.dart`,
  `test/widget/generation/{generation_screen,generation_preview_screen}_test.dart` —
  уведомления и сообщения UI.

**Живая проверка Windows (`journal/storage-fix/verify.md` §5).**
`integration_test/storage_fix_live_windows_test.dart` на реальном процессе и
настоящем провайдере:
- owner-сценарий (Low-процесс из каталога проекта): `storageReadOnly = true`,
  в debug-логе — `attempt to write a readonly database`, генерация **не
  заблокирована** (5 карточек, предпросмотр), импорт → `storageUnavailable`,
  `generation_jobs` не вырос; снимок старта — `screens/10_readonly_notice_low.png`;
- записываемое хранилище (копия БД владельца во временном каталоге): журнал
  `done / cards_count=5`, в БД 397 карточек (+5). Данные владельца восстановлены
  байт-в-байт. Артефакт `1.0.5+6`: ZIP `cardflow-1.0.5-windows.zip`
  (22 806 514 Б, SHA-256 `BBB651C7…E04`), распакованный exe без Low-метки.
