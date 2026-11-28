# Диагностика: «Не удалось сохранить данные генерации: хранилище недоступно»

**Итерация:** «Фикс сохранения данных генерации» · **Дата:** 2026-11-29 ·
**Owner-note:** генерация карточек блокируется ошибкой
«Не удалось сохранить данные генерации: хранилище недоступно. Проверьте
свободное место и права доступа к папке данных приложения».

## 1. Где выбрасывается сообщение

| Слой | Файл | Что делает |
|---|---|---|
| UI | `lib/ui/generation/generation_error_message.dart:61` | `GenerationErrorCode.storageUnavailable` → строка ARB `generationErrorStorageUnavailable` |
| Домен | `lib/domain/generation/generation_error.dart:86` | код `storageUnavailable` (ADR-048 §3) |
| Данные | `lib/data/generation/drift_generation_job_repository.dart:86` | `save`/`jobById` → `GenerationException(storageUnavailable, details: '<action>: <тип>: <текст>')` |
| Данные | `lib/data/generation/drift_generation_card_store.dart:54` | чтение карточек для дедупликации → тот же код |
| Данные | `lib/data/generation/drift_generation_run_store.dart:490` | журнал прогона v3 → тот же код |
| API | `lib/api/generation/generation_pipeline.dart:387` | сырое исключение хранилища → тот же код |

Реальный системный текст складывается в `GenerationException.details`
(например `save generation_jobs: SqliteException(8): ...`), **но пользователю не
показывается** (ADR-024: сырые тексты в UI запрещены), а в release-диагностике
пишется только тип (`unexpectedFailure`). Отсюда «общая» строка без причины.

## 2. Факты из данных приложения владельца

`%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite` (схема v3,
`integrity_check = ok`, 14 колод, 392 карточки, 448 повторений, 163 медиа):

- последняя запись `generation_jobs` — **2026-11-22 13:37** (`done`, 40 карточек,
  `gen-ru-v9`); записей после неё **нет вообще** — падающая попытка не оставила
  даже строки `running`. Значит, сбой происходит на **первой же записи**
  (`GenerationPipeline.run` → `jobRepository.save(initialJob)`), а не на импорте;
- `user_version = 3`, `journal_mode = delete`, все таблицы/индексы на месте —
  схема БД не при чём;
- каталог данных и файл БД принадлежат `Peter\piotr` с `FullControl`, ACL в
  порядке — «права на папку» на уровне DACL не нарушены.

## 3. Причина (факт, воспроизведено на этой машине)

**Метка целостности Windows (mandatory integrity control), а не путь и не drift.**

1. Каталог проекта `C:\Users\piotr\OneDrive\Desktop\CardFlow` несёт
   Low-метку с наследованием: `S:AI(ML;OICI;NW;;;LW)`; всё, что в нём создано,
   наследует `LW` — в том числе
   `build\windows\x64\runner\Release\cardflow.exe`
   (`S:AI(ML;ID;NW;;;LW)`).
2. Windows запускает процесс из Low-помеченного образа **как Low**
   (`S-1-16-4096`). Проверено: `Start-Process` из Medium-шелла
   (`S-1-16-8192`) → дочерний `cardflow.exe` получает `S-1-16-4096`.
   Именно такой процесс сейчас работает у владельца: PID 26100, старт
   29.11.2026 01:03:51, путь — `build\...\Release\cardflow.exe`, метка Low.
3. Low-процессу mandatory policy разрешает **чтение** Medium-объектов, но
   запрещает **запись**. Проверено зондом (python.exe с Low-меткой, тот же
   пользователь, те же пути):

   | Действие | Результат |
   |---|---|
   | `select count(*) from cards` (read-only URI) | **OK**, 392 |
   | SQLite `BEGIN IMMEDIATE` + `INSERT` в БД владельца | **FAILED**: `attempt to write a readonly database` |
   | создать файл в `%APPDATA%\ru.example\cardflow\cardflow` | **FAILED**: `Permission denied`, `errno 13` (= `WinError 5`) |
   | создать файл в `%TEMP%` | **FAILED**: `Permission denied`, `errno 13` |
   | создать каталог в `%TEMP%` | **FAILED**: `[WinError 5] Отказано в доступе` |

4. Поэтому: БД **открывается** (SQLite откатывается на read-only соединение —
   `PRAGMA foreign_keys` и чтение проходят), библиотека и настройки читаются,
   приложение выглядит рабочим. Первая же запись — строка `running` в
   `generation_jobs` — падает `SqliteException(8)`
   `attempt to write a readonly database`; `isStorageFailure` видит маркер
   `readonly`/`sqliteexception` → `storageUnavailable` → строка ARB. Генерация
   не начинается вообще (сетевого запроса нет), поэтому в БД нет и следа.
5. **Fallback во временную папку для этого случая невозможен**: Low-процессу
   запрещена запись и в `%TEMP%` (см. таблицу). Единственный корректный выход —
   запускать сборку, у которой нет Low-метки (ZIP → распаковка вне каталога
   проекта даёт Medium-файлы), и не скрывать причину от пользователя.

## 4. Почему это не было видно раньше

- В релизном ZIP метки целостности не сохраняются: распакованный владельцем
  `Downloads\cardflow-1.0.4-windows.zip` работает как Medium. Проблема
  проявляется только при запуске **из каталога проекта** (в т. ч. из
  `build\windows\...\Release`), где файлы наследуют Low-метку.
- Прошлая итерация (`journal/db-recovery`, L244) видела ту же природу на
  **старте** (БД не мигрировала) и научила экран старта подсказке о правах.
  Здесь тот же Low-процесс проходит старт (миграции уже применены, только
  чтение), и упирается в **первую запись** — журнал генерации.
- L207 («Windows-сбой не воспроизведён») закрывается: воспроизведён точным
  зондом и объяснён; L204 остаётся про отсутствие переноса БД.

## 5. Что должен делать фикс (решения — ADR-059)

1. **Журнал не блокирует карточки.** Сбой `generation_jobs` (запись/чтение) —
   best-effort: генерация продолжается, карточки отдаются в предпросмотр,
   результат помечается `journalUnavailable`, UI говорит об этом отдельной
   строкой. Сбой записи **карточек** остаётся фатальным (данные пользователя).
2. **Причина — в диагностике.** `GenerationDiagnostics.storageFailure` пишет
   действие + тип + реальный текст (`attempt to write a readonly database`),
   debug-only (ADR-024), без ключей и материалов.
3. **Медиа не теряет карточку.** Ошибка записи файла иллюстрации/метаданных
   больше не отменяет импорт: карточка сохраняется без картинки,
   `GenerationImportResult.failedImages` считает потери, UI сообщает числом.
4. **Старт честно предупреждает.** Проба записи БД при открытии
   (`probeDatabaseWritable`, `BEGIN IMMEDIATE` → `ROLLBACK`, без изменения
   данных) включает уведомление «папка данных только для чтения» с подсказкой,
   что запускать сборку нужно вне каталога проекта.
5. **Импорт говорит причину.** Сбой хранилища при импорте переводится в
   `storageUnavailable` (а не общую строку «не удалось импортировать»), а
   обновление указателя `generation_jobs.result_deck_id` — best-effort: оно не
   отменяет уже записанные карточки.
