# IMPLEMENTATION_RM09_DECISION_A — решение владельца A и закрытие RM-09

**Срез:** `main` @ `c00a46bfd1d04c0acf02c38fde4c18b153545098` (`c00a46b`),
рабочее дерево с изменениями REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и
RM-01…RM-08. **Дата:** 2026-12-06, Europe/Moscow.
**Статус:** RM-09 **закрыт** решением владельца **A**. Runtime-поведение не
изменялось. Коммиты, `git add`, push, reset/clean/stash не выполнялись.

---

## 1. Подтверждённое решение владельца

6 декабря 2026 года владелец продукта подтвердил **вариант A** для F-09 /
RM-09:

> оставить фактическую семантику дневного расхода и закрепить её как принятый
> продуктовый контракт.

Это решение не требует нового алгоритма: код уже считает дневной расход по
реальным FSRS-событиям. Задача этапа — зафиксировать контракт в ADR/AGENTS,
добавить постоянный regression-тест TG-03 и закрыть RM-09.

---

## 2. Принятый контракт

1. Первое FSRS-событие новой карточки расходует `1 new`.
2. Каждое последующее FSRS-событие этой же карточки, включая
   Learning/Relearning, расходует `1 repeat`.
3. Одна новая карточка с тремя оценками в Learning расходует
   `1 new + 2 repeats`.
4. Дневной расход считается по реальным FSRS-событиям, а не по числу
   уникальных карточек.
5. Study, Retry, Practice, Feed и Match не расходуют лимит, если их действие
   не создаёт FSRS-событие.
6. Study по обычной очереди due/new не ограничивается дневными лимитами
   показа; реальные FSRS-события, записанные в процессе, учитываются по общему
   правилу.
7. Источник истины — реальные записи `review_logs` и существующая
   классификация `DailyReviewUsage` (`actual_days IS NULL` — new, остальные
   FSRS-строки — repeat).

Формальная фиксация — ADR-019 §10 (аддендум, история §8/§9 не переписана).

---

## 3. Исходный статус RM-09 и причина остановки

Первоначально RM-09 был **открыт**, потому что требовал продуктового выбора
A/B/C (`FINAL_REMEDIATION_PLAN.md`; `FINAL_INTEGRATION_AUDIT.md` §9.3, F-09,
MINOR). Исследование и доказательства сохранены в
[`IMPLEMENTATION_RM09.md`](IMPLEMENTATION_RM09.md):

- фактическая формула подтверждена зондом на реальной drift-БД: одна новая
  карточка, три оценки `Again` → 3 `review_logs` с `actual_days = null, число,
  число` и `DailyReviewUsage(new: 1, repeats: 2)`;
- поведенческий RED был объективно невозможен: нет нарушенного ожидаемого
  контракта, а тест на `(1, 2)` зафиксировал бы вариант A до решения;
- production-код и тесты на этапе исследования не менялись.

После решения владельца этап остановки завершён: выбран A, контракт закреплён
тестом, RM-09 закрыт.

---

## 4. Что проверено перед добавлением TG-03

**Формулировка TG-03** (`TEST_COVERAGE_REVIEW.md` §3.1, P1): нет теста дневного
лимита для **нескольких Learning/Relearning-шагов одной новой карточки**;
семантика `new_cards`/`repeats` не зафиксирована и легко регрессирует. RM-09
требует unit/Drift-тест «new + 2 Learning → зафиксированное `(new, repeats)`».

**Существующее покрытие и его границы:**

| Тест | Что уже проверяет | Чего не хватает для TG-03 |
|---|---|---|
| `test/unit/data/review/daily_usage_repository_test.dart` | Реальная Drift-БД, SQL `usageOnDay`: new/repeat, карточка с new+repeat, границы дня, тренировки, mode-независимость, undo | Строки `review_logs` **вставляются напрямую**; нет цепочки `ReviewSessionEngine` → `DriftReviewRepository.recordReview` → `usageOnDay` |
| `test/integration/daily_limits_flow_test.dart` | Реальная Drift-БД + production-граф: L45, накопление лимита, новый день, Study due/new vs future, тренировки, Retry | Нет сценария «одна карточка + несколько Learning-шагов» через движок Classic |
| `test/unit/ui/review_session_engine_test.dart`, `review_session_learning_queue_test.dart` | Динамическая очередь Learning/Relearning, повторы, Undo | Fake-репозиторий; дневной расход не читается |
| `test/integration/study_*`, `session_undo_after_completion_flow_test.dart` | Реальные Study/Classic записи, Undo, расход дня | Другие сценарии; шаги одной карточки не измеряются как TG-03 |

**Решение:** расширить существующий `test/integration/daily_limits_flow_test.dart`
(там уже есть реальная Drift-БД, production-граф и Classic-движок), а не
создавать новый файл. Дублировать уже покрытые границы не нужно:
тренировки без FSRS — группа SM-003 в этом же файле и
`daily_usage_repository_test`; другой календарный день — «новый календарный
день — полный лимит снова» + unit-тест «вчерашние оценки…»; независимость от
`mode` — unit-тест «FSRS-события из разных режимов учитываются» и
интеграционные «FSRS-событие из Теста…».

---

## 5. Где расположен тест и что именно он проверяет

Файл: `test/integration/daily_limits_flow_test.dart`.
Группа: `TG-03 / F-09: Learning-шаги одной карточки (решение A)`.

Тест 1 — **«одна новая карточка с двумя Learning-шагами — 1 new + 2 repeat»**:

1. Создаёт колоду и одну новую карточку через production-repository (30 дней
   назад, state = new).
2. Запускает `ReviewSessionEngine` с настоящими `FsrsScheduler` и
   `DriftReviewRepository` и управляемыми часами.
3. Первая оценка `Again` → новая карточка уходит в Learning.
4. Дважды ждёт `due`, вызывает `engine.refresh()`, раскрывает и оценивает ту же
   карточку `Again` — ещё два FSRS-события.
5. Читает `DailyReviewUsage` через `dailyUsageRepositoryProvider`
   (`DriftDailyUsageRepository.usageOnDay`).

Проверки:

- `newCards == 1`, `repeats == 2`, `total == 3`;
- 3 строки `review_logs` для одной карточки, у всех `scheduled_days` заполнен;
- ровно одна строка с `actual_days == null` (первая), две последующие — repeat;
- карточка после шагов остаётся Learning, `repeatSteps == 2`;
- три события не превращаются в три новые карточки.

Тест 2 — **«история первой карточки не смешивается с другой новой карточкой»**:

- две новые карточки; первая — `Again` + два Learning-шага, вторая — `Easy`
  (первое FSRS-событие, сразу Review);
- у первой ровно одно new-событие и два repeat, у второй — одно new;
- агрегат: `newCards == 2`, `repeats == 2` — история карточек не смешивается.

Тест не мокает агрегат и не вызывает приватные функции: он проходит полную
цепочку `ReviewSessionEngine.rate` → `DriftReviewRepository.recordReview`
(транзакция `review_logs` + `cards`) → SQLite → `DriftDailyUsageRepository`.
Поэтому регрессия SQL-предиката (`scheduled_days IS NOT NULL`,
`actual_days IS NULL`), записи `review_logs` или классификации new/repeat
обязательно проявится.

---

## 6. Baseline и результат нового теста

**Baseline до изменений** (текущее поведение, вариант A):

```
$ fvm flutter test --no-pub test/unit/data/review/daily_usage_repository_test.dart \
    test/unit/domain/daily_limits_test.dart \
    test/integration/daily_limits_flow_test.dart \
    test/unit/ui/review_session_engine_test.dart
+80: All tests passed!
exit code 0
```

**После добавления TG-03:**

```
$ fvm flutter test --no-pub test/integration/daily_limits_flow_test.dart
+19: All tests passed!
exit code 0
```

В файле было 17 тестов, добавлено 2; группа TG-03 — **2 passed**. Это
characterization/regression-тест принятого поведения: он **зелёный до**
production-изменений, RED искусственно не вызывался, production-код не менялся.

---

## 7. Целевые проверки

| Набор | Команда | Результат |
|---|---|---|
| TG-03 в файле дневных лимитов | `fvm flutter test --no-pub test/integration/daily_limits_flow_test.dart` | **19 passed, 0 failed, exit 0** (в т.ч. 2 TG-03) |
| Дневные лимиты + `DailyReviewUsage` + Learning/Relearning + Undo + статистика | 13 файлов (см. ниже) | **179 passed, 0 failed, exit 0** |
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **4800 passed + 1 skipped, 0 failed, exit 0** (10:03) |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!** (119,3 с), exit 0 |
| Форматирование | `fvm dart format test/integration/daily_limits_flow_test.dart` | 1 файл, 0 ошибок |

Целевой набор из 13 файлов: `daily_limits_flow_test`,
`daily_usage_repository_test`, `daily_limits_test`,
`review_session_engine_test`, `review_session_learning_queue_test`,
`session_undo_after_completion_flow_test`, `session_time_budget_undo_flow_test`,
`study_results_phase_undo_flow_test`, `study_retry_undo_flow_test`,
`statistics_calculator_test`, `drift_statistics_repository_test`,
`statistics_flow_test`, `settings_statistics_flow_test`.

---

## 8. Full offline test и analyzer

```
$ fvm flutter test --no-pub --exclude-tags golden,live
10:03 +4800 ~1: All tests passed!
exit code 0
```

**4800 passed + 1 skipped, 0 failed, exit 0** — база RM-08 была 4798 passed +
1 skipped; дельта **+2** (два новых теста TG-03). Прогон выполнен на
неизменённых `lib/` и `integration_test/`; `test/` менялся только до старта
прогона.

```
$ fvm flutter analyze --no-pub
No issues found! (ran in 119.3s)
exit code 0
```

`dart format` применён только к изменённому
`test/integration/daily_limits_flow_test.dart` (1 файл).

---

## 9. Какие документы обновлены

| Документ | Изменение |
|---|---|
| `docs/decisions/ADR-019-statistics-and-settings.md` | Новый §10: решение владельца A (6 декабря 2026), контракт `1 new + N repeat`, отсутствие runtime-изменений, ссылка на TG-03. В §9 п. 4 добавлен указатель «вопрос закрыт — см. §10»; историческая формулировка сохранена |
| `AGENTS.md` | Раздел дневных лимитов: каждая фактическая FSRS-оценка расходует свою категорию; первая = new, последующие Learning/Relearning = repeat; источник истины — реальные FSRS review events; ссылка на ADR-019 §10 и TG-03 |
| `journal/KNOWN_LIMITATIONS.md` | L88: продуктовый вопрос F-09 закрыт решением A; поведение закреплено TG-03; ссылки на ADR-019 §10 и отчёт. Исторический смысл ограничения сохранён |
| `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` | RM-09 переведён в статус «ЗАКРЫТО», указаны решение A, TG-03, отсутствие production-изменений, числа и ссылки на отчёты |
| `Redesign/session_modes_audit/final/IMPLEMENTATION_RM09.md` | Добавлено обновление о решении A и §13 «Решение владельца и окончательное закрытие RM-09»; исходное исследование сохранено |
| `journal/STATE.md` | Новая запись о закрытии RM-09 (старые записи не переписаны) |
| `Redesign/session_modes_audit/final/IMPLEMENTATION_RM09_DECISION_A.md` | Этот отчёт |

---

## 10. Подтверждение отсутствия production-изменений

В этом этапе не менялись:

- `lib/` (в том числе `drift_daily_usage_repository.dart`,
  `drift_review_repository.dart`, `review_session_engine.dart`,
  `study_session_controller.dart`, `daily_limits.dart`);
- SQL и `usageOnDay`/`recordReview`;
- `DailyReviewUsage`, FSRS Scheduler;
- Study/Retry/Practice/Feed/Match;
- UI и дневные счётчики.

Единственный изменённый файл кода — тест
`test/integration/daily_limits_flow_test.dart` (+ хелперы `usageOn`,
`startSessionWithClock` и группа TG-03). Все остальные изменения —
документационные. Это подтверждается характером diff: `lib/` не редактировался,
`git diff` затрагивает только существующие pre-RM09 изменения и тестовый файл.

---

## 11. Git-состояние до и после

| Параметр | До этапа | После этапа |
|---|---|---|
| Ветка / HEAD | `main`, `c00a46b` | `main`, `c00a46b` (не менялся) |
| `git status --short` | 520 строк: 122 `M`, 398 `??`, 0 staged | **520 строк: 122 `M`, 398 `??`, 0 staged** |
| Staged | 0 | **0** |
| Коммиты / push | нет | нет |
| Production-код | не менялся | не менялся |
| Изменённые файлы этапа | — | `test/integration/daily_limits_flow_test.dart` + документы |

Счётчик porcelain не растёт из-за нового отчёта: `Redesign/` показывается
одной collapsed untracked-записью (`?? Redesign/`). Тестовый файл уже входит в
122 `M` (pre-RM09 изменения SM-003), поэтому число modified не меняется; этап
добавил в него два теста TG-03 и два тестовых хелпера. `git diff --cached` пуст,
случайно staged-файлов нет.

Собственные изменения этапа отделены от существовавших ранее: production-код и
чужие hunks не переписывались; `git add .` не использовался.

---

## 12. Оставшиеся ограничения

1. **L88 остаётся ограничением по принятой политике:** Study-очередь
   due/new не ограничивается дневным лимитом показа, хотя её FSRS-события
   расходуют день. Это больше не открытый вопрос A/B/C — вариант A закреплён.
2. **TG-03 закрыт** постоянным тестом; остальные пробелы `TEST_COVERAGE_REVIEW`
   (TG-04…TG-18, кроме закрытых RM) относятся к RM-16 и не трогались.
3. **UI не менялся** и согласован с принятым контрактом («Новых в день»,
   «Повторных в день», «сколько показывать за день»).
4. **RM-20/D-16** (неточный doc-комментарий `daily_limits.dart`) и
   **RM-19/21** не трогались — вне RM-09.
5. **RM-10 и последующие** пункты remediation plan не затрагивались.

---

**RM-09 закрыт. Вариант A принят. Runtime-поведение не изменено.**
