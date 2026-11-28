# Итоги итерации «Фикс сохранения данных генерации» (2026-11-29)

**Задача:** owner-note «КРИТИЧЕСКИЙ БАГ: при попытке сгенерировать карточки —
„Не удалось сохранить данные генерации: хранилище недоступно. Проверьте свободное
место и права доступа к папке данных приложения“, генерация блокируется».
Решения — `docs/decisions/ADR-059-storage-degradation-journal-and-media.md`;
диагностика — `journal/storage-fix/diagnose.md`; ограничения — L204 (уточнён),
L207 (снят), L248, L249.

## 1. Факты старта

| Факт | Значение |
|---|---|
| Ветка / HEAD | `main`, `5d14847` (док 1.0.4+5) |
| Baseline | 3336 passed + 21 skipped, покрытие 90,9 %, `schemaVersion = 3` |
| Версия | `1.0.4+5`, `appVersion = '1.0.4'` |
| БД владельца | `%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite`, 811 008 Б, SHA-256 `3005876E…9C0CE`, 14 колод, 392 карточки, 448 повторений, 163 медиа, `integrity_check = ok` |
| `generation_jobs` | 28 записей, последняя — **22.11.2026 13:37** (`done`, 40 карточек); падающая попытка строки не оставила |

## 2. Причина (факты, не гипотезы)

Полный разбор — `diagnose.md`. Кратко:

1. `C:\Users\piotr\OneDrive\Desktop\CardFlow` несёт Low-метку целостности с
   наследованием (`S:AI(ML;OICI;NW;;;LW)`); всё внутри — включая
   `build\windows\x64\runner\Release\cardflow.exe` — тоже Low.
2. Windows запускает процесс из Low-помеченного образа **как Low**
   (`S-1-16-4096`): проверено `Start-Process` из Medium-шелла
   (`S-1-16-8192`) → дочерний `cardflow.exe` Low. У владельца работал именно
   такой процесс (PID 26100, старт 01:03:51, путь — `build\...\Release`).
3. Low-процессу разрешено читать `%APPDATA%`, но не писать. Зонд (Low-python):
   чтение 392 карточек — ок; `BEGIN IMMEDIATE` + `INSERT` —
   `attempt to write a readonly database`; файл в `%APPDATA%` и `%TEMP%` —
   `Permission denied` (errno 13 / WinError 5).
4. SQLite открывает БД read-only и не сообщает: приложение стартует, читает
   библиотеку и падает на **первой записи** — `GenerationPipeline.run` →
   `jobRepository.save(initialJob)` → `SqliteException(8)` →
   `storageUnavailable` → строка ARB. Fallback в `%TEMP%` для Low-процесса
   физически невозможен; путь, ACL каталога и drift-транзакции ни при чём.

## 3. Что сделано

Слои и границы — ADR-059. Кратко:

- **Журнал best-effort.** `_saveJob`/`_jobById` в пайплайне глотают сбой
  хранилища, флаг `_journalUnavailable`, `GenerationRunResult.journalUnavailable`;
  причина — `GenerationDiagnostics.storageFailure` (реальный текст, debug-only).
- **Медиа best-effort.** Сбой `MediaStore.writeMedia` не отменяет импорт:
  карточка без картинки, `GenerationImportResult.failedImages`, число в UI;
  метаданные и указатель `result_deck_id` — не критичны.
- **Импорт говорит причину.** Сбой транзакции → `storageUnavailable` с
  `details`; предпросмотр показывает строку ARB, а не «не удалось добавить».
- **Старт диагностирует read-only.** `isDatabaseReadOnly` (реальная запись
  `PRAGMA user_version` тем же значением) → `OpenedDatabase.storageReadOnly` →
  снекбар `storageReadOnlyNotice` с действием; старт не блокируется.
- **Версия:** `1.0.5+6`, `appVersion = '1.0.5'`.

## 4. TDD и гейты

| Фаза | Лог | Результат |
|---|---|---|
| Красная (assertion-level) | `red-phase.txt` | `Expected: <карточки> Actual: GenerationException(storageUnavailable)` — 3 теста |
| Зелёная (журнал) | `green-storage.txt` | 4 passed |
| Зелёная (медиа) | `green-media.txt` | 2 passed |
| Зелёная (проба БД) | `green-probe.txt` | 3 passed |
| Зелёная (read-only интеграция) | `green-readonly-flow.txt` | 3 passed |
| Зелёная (UI) | `green-app-notice.txt`, `green-ui-generation.txt`, `green-ui-preview.txt` | 2 + 42 + 20 passed |
| `analyze --no-pub lib test tool` | `analyze-final.txt` | **No issues found!** |
| `dart format` | — | 763 файла, применён; формат-гейт без `--output=none` |
| Полный прогон | `green-full.txt` | **3350 passed + 21 skipped, exit 0** (+14 к baseline) |
| Покрытие | `coverage.txt` | **90,9 % (27841/30617)**, порог 80 % пройден |

Новые/обновлённые тесты (17): журнал недоступен (4), проба записи БД (3),
best-effort медиа (2) + обновлённый контракт «картинка без MediaStore»,
production-интеграция на **настоящей read-only БД** (3), уведомление старта (2),
сообщение журнала в экране генерации (1), причина импорта и число потерянных
иллюстраций (2).

## 5. Живая проверка на Windows (реальная сеть, данные владельца)

### 5.1 Owner-сценарий: Low-процесс из каталога проекта

`integration_test/storage_fix_live_windows_test.dart`, тест «owner-сценарий»
(лог — `live-integration-owner.txt`), процесс `build\...\Debug\cardflow.exe`:

- `LIVE: integrity=Low storageReadOnly=true` — воспроизведено ровно
  окружение владельца;
- в debug-диагностике — **реальная** причина:
  `save generation_jobs: DriftRemoteException: SqliteException(8): … attempt to
  write a readonly database …`;
- **генерация не заблокирована**: план `promptOnly`, заказ 5, HTTP 400 strict →
  лестница ADR-021 → 200, **создано 5 карточек**, предпросмотр открылся;
- импорт → сообщение `generationErrorStorageUnavailable`; число записей
  `generation_jobs` не изменилось (read-only).

Снимок старта Low-сборки — `screens/10_readonly_notice_low.png`: экран «Мои
колоды» рабочий, внизу `storageReadOnlyNotice`
(«Папка данных приложения недоступна для записи: изменения не сохранятся…»).
Ручной ввод в GUI по координатам оказался ненадёжным (фокус перехватывает
оболочка DSH) — живые сценарии проверены `integration_test` на реальном
процессе, снимок старта — без ввода (см. `tools/live_readonly_notice.ps1`).

### 5.2 Записываемое хранилище: копия БД владельца во временном каталоге

Тот же файл, тест «записываемое хранилище» (лог — `live-integration.txt`):
`integrity` Medium, `storageReadOnly=false`; генерация 5 карточек; импорт:

- `generation_jobs`: `job=618d076e… status=done cards_count=5`;
- карточек в БД: **397** (392 исходных + 5);
- в консоли прогона — те же шаги, что у владельца: `count_tokens`
  (`estimate`, unsupported для DeepSeek), `HTTP 400 response_format` → повтор
  без схемы → 200, калибровка `x0.73`.

### 5.3 Артефакт и данные владельца

- Сборка: `fvm flutter build windows --release` → `cardflow.exe` 91 648 Б,
  `FileVersion 1.0.5+6` (`build-windows.txt`); пакет —
  `build/release-1.0.5/cardflow-1.0.5-windows.zip` (22 806 514 Б, SHA-256
  `BBB651C7…E04`), копия — `Downloads\cardflow-1.0.5-windows.zip`.
- ZIP распакован как у владельца (`C:\Temp\cardflow-owner-1.0.5`): exe
  `1.0.5+6`, метка целостности **отсутствует** (Medium) — обычный путь записи
  доступен; Low-метка каталога проекта на ZIP не переносится.
- Данные владельца восстановлены из бэкапа **байт-в-байт**: SHA-256
  `3005876E11B97A13465078CC30CF7BF6B772EFD00B96BC7181E0E37D89C9C0CE`,
  `integrity_check = ok`, 14/392/448/163/28 — как до итерации; каталог
  `media` и служебные `.bak` не тронуты.

## 6. Ограничения

- L204: в read-only окружении карточки **не сохраняются** (генерация и
  предпросмотр работают); перенос каталога данных — продуктовое решение.
- L244: причина — Low-метка каталога проекта (среда запуска); для владельца
  обязательный шаг — распаковать ZIP и запускать **вне** каталога проекта.
- L248: v3-путь остаётся фатальным при сбое хранилища (не включён по умолчанию).
- L249: копирования карточек из предпросмотра без БД нет.

## 7. CI

Push `5d14847..29ad569` (код итерации) → CI run
[`46197929249`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46197929249)
(`29ad569`) — **9/9 job success**: format + analyze, тесты на Windows/Linux/macOS,
сборки Linux/macOS/Windows/Android/iOS. Коммит живой проверки и журнала
(`ad534d7`) — run
[`46200058888`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46200058888) —
**9/9 job success**.
