# BASELINE — исходное состояние проекта перед аудитом

**Дата аудита (локальные часы хоста):** 2026-12-06, Europe/Moscow.
**Аудитор:** Lead-агент DSH, только чтение и запуск существующих проверок; исходный код,
тесты и документы не изменялись.

## 1. Репозиторий и HEAD

| Параметр | Значение |
|---|---|
| Корень рабочей копии | `C:\Users\piotr\OneDrive\Desktop\CardFlow` |
| Ветка | `main` |
| HEAD (полный) | `c00a46bfd1d04c0acf02c38fde4c18b153545098` |
| HEAD (короткий) | `c00a46b` |
| Последний коммит | `docs(journal): CI 9/9 success на e3ababa — итерация закрыта` |
| Staged-изменения | отсутствуют |
| Коммиты/push за время аудита | не выполнялись |

## 2. Версия приложения

| Источник | Значение |
|---|---|
| `pubspec.yaml:19` | `version: 1.0.9+10` |
| `lib/ui/settings/about_links.dart:6` | `const String appVersion = '1.0.9'` |
| `journal/STATE.md` (записи о релизе) | `1.0.9+10` |
| Последняя запись STATE (CF-40) | подтверждает HEAD `c00a46b…`, отсутствие новых коммитов/push |

Версия приложения — **1.0.9+10**; рабочий срез содержит незакоммиченные изменения
REDESIGN-04…30/CF-39/CF-40 поверх commit `c00a46b`.

## 3. `git status` до аудита

`git status --short` на момент начала аудита: **444 строки**:

- `M` (tracked, изменённые, не staged): **77**;
- `??` (untracked): **367**;
- staged (`A/M/D/R/C`): **0**.

SHA-256 от отсортированного `git status --porcelain=v1` (для сравнения «до/после»):
`70db2e75d24c6b46e43e6569b434d59ed27b8c9b353b86b3f30c92786d8ad31c`.

### 3.1. Незакоммиченные изменения, затрагивающие область аудита

Полный список из 77 tracked-изменений слишком велик; ниже — файлы, непосредственно
относящиеся к режимам/сессиям (по `git diff --numstat`):

| Файл | Строк +/− | Отношение к аудиту |
|---|---:|---|
| `lib/domain/session/session_builder.dart` | +2/−0 | добавлен `origin` в план; логика отбора не менялась |
| `lib/domain/session/session_plan.dart` | +20/−5 | добавлен `SessionOrigin`; контракт плана расширен |
| `lib/ui/review/feed_session_screen.dart` | +221/−328 | текущий экран ленты (C+ / ADR-078) |
| `lib/ui/review/feed_card_view.dart` | +5/−747 | стал реэкспортом `feed/feed_card_view.dart` |
| `lib/ui/review/review_session_screen.dart` | +137/−197 | текущий экран классики |
| `lib/ui/review/practice_session_screen.dart` | +124/−164 | текущий экран тренировки |
| `lib/ui/review/review_chrome.dart` | +0/−247 | часть каркаса вынесена/удалена |
| `lib/ui/review/session_notice.dart` | +267/−56 | общий механизм уведомлений сессии |
| `lib/ui/study/multiple_choice_screen.dart` | +179/−268 | экран «Тест» |
| `lib/ui/study/typing_screen.dart` | +305/−202 | экран «Ввод ответа» |
| `lib/ui/study/true_false_screen.dart` | +391/−161 | экран «Верно/Неверно» |
| `lib/ui/study/match_screen.dart` | +528/−239 | экран «Подбор пар» |
| `lib/ui/study/study_session_chrome.dart` | +244/−113 | итоги/каркас Study |
| `test/unit/domain/session_builder_test.dart` | +2/−0 | `origin` в ожиданиях |
| `test/widget/review/*`, `test/widget/study/*` | много | обновлены под редизайн, не под новую семантику сессий |

Вывод: **фактическое поведение сессий аудируется по рабочему дереву**, а не по
commit `c00a46b`. Наиболее значимые для аудита файлы (`session_builder.dart`,
`session_plan.dart`) изменены только добавлением `SessionOrigin`; логика отбора
карточек, очередей, FSRS, лимитов и повтора ошибок в незакоммиченных правках
семантически не менялась (проверено diff).

### 3.2. Untracked-файлы, важные для аудита

`Redesign/` целиком untracked (включая `Redesign/session_modes_audit/`, созданную
этим аудитом). Также untracked новые каталоги `lib/ui/review/classic/`,
`lib/ui/review/completion/`, `lib/ui/review/feed/`, `lib/ui/review/study_frame/`,
`lib/ui/study/typing_answer_comparison.dart`, `lib/ui/study/match_grid.dart` и
множество новых тестов. Они входят в фактическую сборку и учитывались в аудите.

## 4. Команды и результаты (воспроизводимые)

Окружение: FVM **4.3.2**; Flutter **3.47.9** (stable, revision `c197ca5199`);
Dart **3.13.7**; хост Windows 11.

### 4.1. Целевой набор тестов области аудита

Команда (запущена в рабочем дереве, `--no-pub`):

```
fvm flutter test --no-pub \
  test/unit/ui/review_session_engine_test.dart \
  test/unit/ui/feed_session_engine_test.dart \
  test/unit/ui/practice_session_engine_test.dart \
  test/unit/ui/study/study_session_controller_test.dart \
  test/unit/domain/review_queue_test.dart \
  test/unit/domain/review_queue_limits_test.dart \
  test/unit/domain/practice_queue_test.dart \
  test/unit/domain/session_builder_test.dart \
  test/unit/domain/study/study_queue_test.dart \
  test/integration/review_session_flow_test.dart \
  test/integration/feed_session_flow_test.dart \
  test/integration/session_constructor_flow_test.dart \
  test/integration/daily_limits_flow_test.dart \
  test/unit/data/review/daily_usage_repository_test.dart \
  test/unit/data/review/practice_repository_test.dart \
  test/widget/review/review_session_screen_test.dart \
  test/widget/review/feed_session_screen_test.dart \
  test/widget/review/practice_session_screen_test.dart \
  test/widget/study/study_modes_test.dart \
  test/widget/study/match_and_true_false_test.dart
```

**Результат:** `+202: All tests passed!`; **exit code 0**. Время ~22 с.

### 4.2. Полный офлайновый прогон

```
fvm flutter test --no-pub --exclude-tags golden,live
```

**Результат:** `+4358 ~1: All tests passed!`; **exit code 0**; время ~8 мин 07 с.
Один тест пропущен (`~1`, skip по условиям окружения/тега), падений нет.

### 4.3. Анализатор

```
fvm flutter analyze --no-pub
```

**Результат:** `No issues found! (ran in 109.8s)`; **exit code 0**.

### 4.4. Что намеренно не запускалось

- `fvm dart format` (в любой форме) — запрещено заданием, изменяет файлы.
- `fvm flutter gen-l10n`, кодогенерация — не требуется и запрещено.
- Сборки Flutter (`build windows/android`) — не нужны для аудита, не запускались.
- Миграции/запись в БД, любые destroy-команды git — не запускались.

## 5. Ошибки окружения и известные ограничения запуска

- Ошибок окружения при запуске тестов и анализатора **не было**.
- Тесты выполнялись на реальной ОС Windows; golden/live исключены штатным тегом.
- Полный прогон шёл ~8 минут; в это время исходники не редактировались (требование
  ретроспективы проекта), чтобы не получить `loading … [E]`.
- В рабочем дереве есть посторонние untracked-артефакты предыдущих сессий
  (`.dsh-*`, `review_visual/`, `audit/`, `tool/*`, `review_final/*`); они не
  относятся к аудиту и не изменялись.

## 6. Состояние после аудита (для сравнения)

Аудит добавил **только** пять новых документов в
`Redesign/session_modes_audit/`:

1. `AUDIT_REPORT.md`
2. `ARCHITECTURE_MAP.md`
3. `TEST_MATRIX.md`
4. `IMPLEMENTATION_PLAN.md`
5. `BASELINE.md` (этот файл)

Исходники, существующие тесты, `SPEC.md`, ADR, `AGENTS.md`, `journal/STATE.md`,
конфигурация и зависимости не изменялись.

`git status --short` после аудита **совпадает с исходным** по составу:
444 строки, тот же SHA-256 `70db2e…d31c`. Причина: `Redesign/` уже был
untracked-каталогом на момент начала аудита, поэтому новые документы внутри
него не меняют porcelain-строку `?? Redesign/`. Других изменений рабочей копии
аудит не внёс (временные лог-файлы прогонов удалены после фиксации результатов;
они находились в корне как игнорируемые `*.log`).

## 7. Ограничения самого baseline

- Аудит не воспроизводил поведение на реальном устройстве (Android/iOS) и не
  запускал приложение в GUI; выводы основаны на коде, существующих тестах и
  прогонах в тестовой среде.
- Числа `+4358 ~1` относятся к текущей рабочей копии и могут измениться после
  любых правок; это baseline, а не гарантия будущих прогонов.
- `git status` содержит 444 записи; полный список не дублируется в документе —
  его можно получить командой `git status --short` в HEAD `c00a46b` с рабочей
  копией на момент аудита.
