# IMPLEMENTATION-08 — Undo после завершения Classic/Practice (SM-013)

**Статус:** выполнено (2026-12-06).
**Ветка/HEAD на момент работы:** `main`, `c00a46b` (коммитов, `git add`, push и
revert-операций не выполнялось).
**Связанные документы:** `AUDIT_REPORT.md` (SM-013), `TEST_MATRIX.md`
(CL-27, PR-06, UN-10), ADR-008, ADR-025, ADR-079, новый ADR-081.

---

## 1. Точная исходная формулировка SM-013

`AUDIT_REPORT.md`, раздел 4 (строка 636):

> ### SM-013 — Последняя оценка Classic/Practice не отменяется после завершения сессии
>
> - **Приоритет:** MINOR.
> - **Область:** Undo / Classic / Practice.
> - **Статус:** подтверждённое ограничение UI (не ошибка целостности БД).
> - **Текущая реализация:** при завершении сессии `terminalCompletion` скрывает
>   app bar (`review_session_screen.dart:410-419`, `:495-505`); `canUndo`
>   требует `!state.isCompleted` (`:349`); в completion view нет undo. В
>   `PracticeSessionScreen` аналогично (app bar скрыт на завершении).
> - **Ожидаемое (по разделу 3.1):** Undo должен работать; как минимум
>   пользователь должен иметь возможность отменить последнюю оценку до выхода из
>   сессии, либо это ограничение должно быть явно зафиксировано.
> - **Доказательство:** `review_session_screen.dart:349`, `:410-419`,
>   `:495-505`; `practice_session_screen.dart:305-315`.
> - **Сценарий:** оценить последнюю карточку, попасть на итог — кнопки undo нет.
> - **Последствия:** ошибочную последнюю оценку нельзя исправить без повторного
>   открытия сессии (хотя БД уже изменена); undo-стек существует, но недоступен.
> - **Причина:** undo-действие живёт только в app bar; итоговый экран его не
>   дублирует.
> - **Рекомендуемое решение:** либо добавить undo в completion (если продукт
>   этого хочет), либо явно задокументировать ограничение; не оставлять
>   undo-стек «молча». Для новой architecture с waiting screen — undo обязателен
>   до завершения.
> - **Тест приёмки:** решение зафиксировано: либо на completion есть undo и
>   возвращает карточку, либо ADR/limitation это явно разрешает.

Матрица аудита: `CL-27` — «Undo после завершения сессии — FAIL/GAP (UI), нет:
undo в completion, решение продукта»; `PR-06` — последняя оценка после
завершения; `UN-10` — «Undo на completion».

## 2. Что уже было решено до этапа (не переписывалось)

При исследовании подтверждено, что **движки и репозитории уже умели Undo из
`completed`**; отсутствовала только доступность действия в UI.

- `ReviewSessionEngine.undo()` не проверяет `isCompleted`: он снимает
  `_undoStack.last`, сначала вызывает `ReviewRepository.undoReview`, затем
  восстанавливает `_index`, `_repeats`, `_nextSequence`, `_repeatSteps`,
  `_shownAt`, ставит `_revealed = true`, а фазу выводит из очередей в `_emit()`.
  Это доказано существующим тестом «Undo перехода Learning → Review»
  (`test/unit/ui/review_session_learning_queue_test.dart`: completed → repeats).
- `PracticeSessionEngine.undo()` не проверяет `isCompleted`; удаляет
  `_undoLogs.last` по id и возвращает `index - 1` с `revealed: true`.
- `DriftReviewRepository.undoReview` — одна транзакция: удаление
  `review_logs` по `logId` + восстановление снимка карточки.
- `DriftPracticeRepository.undoPractice` удаляет строку по `logId` и `mode`,
  FSRS-поля не трогает.
- `SessionCompletionView` — общий экран Classic Complete/Time Up, Practice
  Complete, Feed End/Time Up — не имел второго действия.

### Таблица фактического поведения до исправления

| Режим | Последнее действие | Состояние после завершения | Undo доступен | Что происходило при Undo |
|---|---|---|---|---|
| Classic | Последняя FSRS-оценка основного прохода | `phase = completed`; app bar скрыт; completion без действий | **Нет** (в completion кнопки нет; клавиша `←` заблокирована `!isCompleted`) | Нечего нажимать; движок при этом смог бы восстановить снимок |
| Classic | Последний Learning/Relearning шаг, переводящий в Review | `completed`, completion; если шаг оставил Learning — `waiting` (app bar виден, Undo работал и до этапа) | Нет только в `completed` | В `waiting` — работал; в `completed` — нет |
| Classic | Завершение с ожидающими повторами («Завершить сессию») | Показывался `ClassicCompletion` по флагу `_finishedEarly`; движок оставался в `waiting` | В UI нет; **клавиатурный** undo при этом был разрешён (`!isCompleted`), но `_finishedEarly` не снимался | Скрытая клавиша откатывала оценку, а экран продолжал показывать completion — рассинхрон UI/движка |
| Classic | Лимит минут (Time Up) | `_timeExpired`, completion | Нет | Клавиатурный undo был разрешён (флаг не проверялся), но completion оставался |
| Practice | Последняя тренировочная оценка | `index == cards.length`, app bar скрыт | **Нет** (кнопки нет; `←` заблокирована `!isCompleted`; при `current == null` обработчик клавиш выходил раньше) | Нечего нажимать; движок смог бы откатить |
| Practice | Последняя карточка в сессии | То же | Нет | То же |

Вывод: SM-013 — **дефект UI-доступности**, а не целостности БД. Кнопку/действие
нужно было добавить в общий completion-экран и перестать блокировать существующий
callback; второй алгоритм Undo не требовался.

## 3. Подтверждённые причины

### Classic

1. `ReviewSessionScreen.build` в терминальных состояниях (`terminalState`)
   скрывает `ClassicStudyAppBar`; вместе с ним исчезает единственная кнопка
   Undo (`review-undo`).
2. `SessionCompletionView` не принимал callback отмены и не рисовал actions.
3. `_handleKey` передавал `canUndo: ... && !state.isCompleted`, поэтому `←` на
   completion не работал.
4. Дополнительно: `_sessionElapsed` фиксировался при завершении и не сбрасывался
   при откате — повторное завершение показало бы старую длительность.

### Practice

1. `PracticeSessionScreen.build` в `terminal` скрывает app bar и его Undo.
2. `SessionCompletionView` не использовался с действием отмены.
3. `_handleKey` блокировал `←` через `!state.isCompleted` **и** рано выходил при
   `state.current == null` (а на completion `current == null`).
4. `_undo` не имел защиты от повторного запуска на уровне экрана (гонка
   обрабатывалась только флагом `busy` движка).

## 4. Принятое решение (ADR-081)

- Undo доступен на completion **только** для Classic Complete и Practice
  Complete, где сессия завершилась после последней оценки.
- Time Up, досрочное завершение из ожидания, Feed и Study-режимы не
  затрагиваются.
- Экран завершения вызывает **тот же** `_undo` экрана и тот же
  `engine.undo()`; отдельного «undo завершения» нет.
- Запись отменяется по существующему токену: `ReviewUndo.logId` (Classic) /
  `logId` (Practice); удаление по `cardId` не используется.
- Действие блокируется на время транзакции, повторный запуск отсекается
  флагом `busy` движка и экранным `_undoRunning`.
- Ошибка БД оставляет runtime-state и completion как были; сообщение сессии
  выводится в теле листа завершения.
- Сводка завершения — производная от состояния движка; после Undo сбрасывается
  зафиксированная длительность, completion-экран больше не показывается, а
  повторная оценка формирует новую сводку.
- Продуктовый контракт зафиксирован новым **ADR-081** (история ADR-008/079 не
  переписывалась).

## 5. Изменения по файлам

**Production**

| Файл | Изменение |
|---|---|
| `lib/ui/review/completion/session_completion_view.dart` | необязательные `onUndo`, `undoEnabled`, `notice`; вторичная кнопка `completion-undo` («Отменить последнюю оценку») в закреплённом блоке; порог листа учитывает второе действие; notice в теле листа |
| `lib/ui/review/completion/session_completion_layout.dart` | `SessionCompletionSheet.notice`; константа `kCompletionSheetExtraActionHeight`; для Practice/Feed Time Up (`fill`) прокручиваемое тело **только при наличии notice** — прежняя раскладка без notice сохранена (контракт `session_completion_layout_test`) |
| `lib/ui/review/review_session_screen.dart` | `_undoRunning`; `_undo` сбрасывает `_sessionElapsed` и снимает haptic-флаг завершения; completion получает `onUndo`/`notice`; `←` разрешена только для реального completion, запрещена для Time Up и досрочного завершения |
| `lib/ui/review/practice_session_screen.dart` | `_undoRunning`; completion получает `onUndo`/`notice`; `←` работает и при `current == null` (completion), `canUndo` без `!isCompleted` |
| `lib/l10n/app_ru.arb` + сгенерированные `app_localizations*.dart` | ключ `sessionCompletionUndo` |
| `docs/decisions/ADR-081-undo-after-completion.md` | новый ADR (продуктовый контракт) |

**Engine/DB:** не менялись. `ReviewSessionEngine`, `PracticeSessionEngine`,
`DriftReviewRepository`, `DriftPracticeRepository`, Scheduler, дневные лимиты,
схема БД и миграции — без правок: механизм Undo уже был точным.

## 6. Как восстанавливается состояние

### Classic

Используется существующий снимок `_Snapshot` (позиция, очередь повторов,
`nextSequence`, `repeatSteps`, `shownAt`) и `ReviewUndo`. После успешной
компенсации:

- `isCompleted = false`, фаза выводится из восстановленных очередей
  (`main`, `repeats` или `waiting` — в зависимости от того, где была оценка);
- `index` восстанавливается, текущая карточка снова доступна;
- основная очередь (`items`) неизменна и не пересобирается;
- очередь Learning/Relearning, её порядок и счётчики восстанавливаются
  побитово;
- `revealed = true` (пользователь уже видел ответ);
- `_sessionElapsed = null`, `_completionHapticPlayed = false`;
- таймеры ожидания/секундного countdown пересинхронизируются
  (`_syncWaitTimer`).

Дублирующего алгоритма нет: и до, и после завершения работает `_undo` →
`ReviewSessionEngine.undo()`.

### Practice

- `index` уменьшается на 1, последняя карточка становится текущей,
  `revealed = true`;
- удалён только `logId` последней тренировки (через
  `PracticeRepository.undoPractice`);
- `_ratingDockVisible` выставляется по `state.revealed`, flip-таймер снимается;
- `_completionHapticPlayed = false`; completion-экран исчезает, т.к. `isCompleted`
  снова `false`;
- Scheduler/FSRS/`due` не вызываются и не меняются.

## 7. Идентификация записи для отмены

- Classic: `ReviewUndo` (`logId` + `previousCard`) из
  `ReviewRepository.recordReview`. Удаляется строка по `logId` и
  восстанавливается снимок карточки — более ранние записи той же карточки не
  затрагиваются.
- Practice: строковый `logId` из `PracticeRepository.recordPractice`; удаление
  `WHERE id = logId AND mode = 'practice'`. Чужая (классическая) запись и более
  ранняя тренировочная запись карточки сохраняются.

## 8. Атомарность и повторный запуск

- Порядок: сначала успешная транзакция БД, затем мутация runtime-state. При
  ошибке БД движок не снимает стек и не меняет очереди; экран показывает ARB
  `reviewUndoError` и оставляет completion.
- Пока идёт транзакция, кнопка `completion-undo` отключена
  (`undoEnabled: !state.busy`), второй тап ничего не запускает; дополнительно
  экранный `_undoRunning` отсекает повторный вход.
- Завершение экрана во время транзакции безопасно: `ChangeNotifier` не
  уведомляет после `dispose` (проверено новым unit-тестом для Undo).
- Ошибки БД на реальной drift-БД проверены обёрткой, падающей до мутации:
  журнал и карточка остаются прежними.

## 9. Completion state и повторное завершение

- `SessionCompletionData` не менялась: она собирается в `build` из живого
  состояния движка.
- После Undo completion больше не рендерится; при повторной оценке
  `_sessionElapsed` фиксируется заново, `ratingHistory`/`repeatSteps`
  соответствуют новой истории.
- Callback завершения — только нажатие CTA; в `build` он не вызывается, поэтому
  rebuild не порождает повторного завершения/записи.
- Действие отмены не показывается, если `undoCount == 0` (в UI такого
  состояния после завершения нет — пустая сессия обрабатывается отдельно), а
  также для Time Up и досрочного завершения.

## 10. Тесты

Добавлено **34** теста (новые группы и файл), без ослабления существующих.

**Classic — unit** (`test/unit/ui/review_session_engine_test.dart`, группа
`SM-013`): completed → active; восстановление индекса, очереди, `SchedulingCard`,
reveal, счётчиков и токена; отмена только последней записи; Undo последнего
повторного шага из completed; повторная оценка → повторное завершение; ошибка
БД; повторный Undo во время транзакции; dispose во время Undo.

**Classic — widget** (`test/widget/review/review_session_screen_test.dart`,
группа `SM-013`): кнопка на completion и возврат карточки; новая сводка после
повторной оценки; клавиша `←`; блокировка/одиночный запуск во время транзакции;
ошибка БД с повтором; отсутствие Undo при Time Up; отсутствие Undo при
досрочном завершении.

**Practice — unit** (`test/unit/ui/practice_session_engine_test.dart`, группа
`SM-013`): completed → active; удаление только последней тренировочной записи;
повторная оценка; ошибка БД; повторный Undo; dispose во время Undo.

**Practice — widget** (`test/widget/review/practice_session_screen_test.dart`,
группа `SM-013`): кнопка и возврат карточки; повторная оценка → новое
завершение; клавиша `←`; транзакция; ошибка БД.

**Общий completion view** (`test/widget/review/session_completion_view_test.dart`,
группа `SM-013`): без `onUndo` действия нет (Feed/Time Up); с `onUndo` есть
вторичная кнопка, CTA работает; `undoEnabled: false` блокирует; compact-размеры
без нового overflow (320×720@130, 360×640@150, 320×480, 390×844).

**Реальная drift-БД** (`test/integration/session_undo_after_completion_flow_test.dart`,
новый файл): Classic — отмена последней FSRS-записи, восстановление
`fsrs_json/due/state/updated_at`, сохранность предыдущих записей, повторная
запись; повторный шаг Learning; ошибка БД; Practice — удаление только последней
practice-записи, сохранность более ранней попытки и FSRS-полей, отсутствие
расхода лимита; тренировка не удаляет классическую запись; пересчёт дневного
расхода после Undo и после повторной оценки.

Также расширена тестовая инфраструктура: `FakeReviewRepository.undoGate` и
`FakePracticeRepository.undoGate` (управляемая задержка транзакции для проверки
блокировки/гонок). Дублирующих fake-классов не создавалось.

### RED (до исправления, зафиксировано в этой сессии)

- `test/widget/review/review_session_screen_test.dart`: **5 падений** — кнопка
  `completion-undo` не найдена (4 сценария), после `←` completion оставался;
- `test/widget/review/practice_session_screen_test.dart`: **5 падений** — кнопки
  нет, после `←` completion оставался;
- `test/widget/review/session_completion_view_test.dart`: не компилировался —
  у `SessionCompletionView` не было параметра `onUndo`;
- `test/unit/ui/review_session_engine_test.dart` (новые SM-013 тесты),
  `test/unit/ui/practice_session_engine_test.dart` (новые SM-013 тесты) и
  интеграционные сценарии **прошли уже в RED**: это подтверждает, что движки и
  репозитории корректно отменяют последнюю запись, а дефект был только в UI.
  Искусственных падений не создавалось; один интеграционный тест в RED имел
  ошибку самого теста (`expect(int, DateTime)`), исправлен до GREEN.

### GREEN

- `session_completion_view_test.dart` + `practice_session_screen_test.dart`:
  **27 passed**;
- `review_session_screen_test.dart`, `session_completion_layout_test.dart` и
  queue-тесты: **116 passed**;
- `review_session_engine_test.dart` + `practice_session_engine_test.dart`:
  **42 passed** (27 + 15, включая lifecycle/гонки);
- `session_undo_after_completion_flow_test.dart`: **5 passed**.

## 11. Регрессия и окружение

- **Полный набор:** `fvm flutter test --no-pub --exclude-tags golden,live` —
  **4653 passed, 1 skipped**, ошибок нет (10:01).
- **Анализатор:** `fvm flutter analyze --no-pub` — **No issues found**
  (319.6 s).
- Форматирование: `fvm dart format` применён только к изменённым файлам;
  массового форматирования нет.
- Тесты дневных лимитов (`test/unit/data/review/daily_usage_repository_test.dart`,
  `test/integration/daily_limits_flow_test.dart`) — зелёные.
- Тесты Learning/Relearning (`review_session_learning_queue_test.dart`) —
  зелёные.
- Тесты Study-режимов, Feed, Match — зелёные (полный прогон).

## 12. Git до и после, сохранность пользовательских изменений

**До:** ветка `main`, HEAD `c00a46b`; staged пуст; `git status --short` — 490
строк (в рабочем дереве уже были незакоммиченные изменения пользователя и
этапов SM-001…SM-012: REDESIGN-04…30, CF-39/CF-40, документы, тесты,
`Redesign/`). Дерево **не считалось чистым**.

**После:** staged пуст, коммитов и push нет; `git status --short` — 493 строки
(отчёт лежит в уже untracked `Redesign/` и числа porcelain-строк не меняет).
Новые артефакты этапа: `docs/decisions/ADR-081-undo-after-completion.md` и
`test/integration/session_undo_after_completion_flow_test.dart`; остальные
изменённые tracked-файлы уже были в списке `M` до начала работы. Посторонние
файлы не включались, `git add .`/`-A`, `reset`, `clean`, stash и checkout не
выполнялись.

Пользовательские изменения сохранены: правки вносились точечно через `edit`
только в перечисленные выше файлы; ни один пользовательский hunk не
перезаписывался. `journal/STATE.md` и отчёты предыдущих этапов намеренно не
менялись (в `STATE.md` уже есть незакоммиченные правки пользователя).

## 13. Что намеренно не менялось (границы этапа)

- Scheduler, FSRS-политика, дневные лимиты и их SQL, схема БД и миграции.
- `ReviewSessionEngine`/`PracticeSessionEngine` (кроме отсутствия правок — их
  Undo использован как есть).
- `DriftReviewRepository`/`DriftPracticeRepository`.
- Feed, Match, Study Modes и их Retry/Undo; статистика.
- Отчёты предыдущих этапов и существующие ADR; `journal/STATE.md`.
- Undo после холодного перезапуска (контракт ADR-008: Undo живёт только в
  памяти сессии) — не добавлялся.

## 14. Риски и наблюдавшиеся ограничения

- **Бюджет минут после Undo.** Если лимит минут истёк, пока был открыт экран
  завершения, одноразовый `Timer` уже сработал и вернулся из-за `isCompleted`;
  после Undo сессия продолжится без повторного срабатывания таймера. Это
  существующая механика бюджета (не SM-013), в этапе не менялась.
- **Предсуществующий overflow 320×720@150.** Экран завершения Classic на
  `320×720@150 %` переполняет hero на 26 px **и без** добавленного действия
  (проверено отдельным probe до фикса). Это существующее ограничение
  адаптивной компоновки completion; этап его не исправлял (вне SM-013), но
  подтвердил, что вторая кнопка не увеличивает переполнение. Отдельно
  проверены compact-размеры, где базовая вёрстка помещается.
- Undo остаётся доступным только в открытой сессии; данные БД точны, но
  история Undo не переносится между запусками (ADR-008).

## 15. Чек-лист приёмки

- [x] SM-013 устранён: Undo доступен после завершения Classic и Practice.
- [x] Использован существующий механизм Undo (SM-007/ADR-008), без второго
      алгоритма.
- [x] Classic восстанавливает снимок: индекс, основную очередь, очередь
      Learning/Relearning, фазу, `SchedulingCard`, reveal, счётчики повторов.
- [x] Отменяется именно последняя FSRS-запись (`ReviewUndo.logId`); более
      ранние записи сохраняются.
- [x] Practice удаляет только последнюю тренировочную запись (`logId`,
      `mode = 'practice'`); более ранние попытки сохраняются; FSRS не меняется.
- [x] Повторная оценка создаёт ровно одну корректную запись и повторное
      завершение показывает новую сводку.
- [x] Завершение после Time Up/досрочного выхода не получает Undo.
- [x] Ошибка БД не оставляет частичного состояния; во время транзакции действие
      заблокировано; повторный запуск невозможен.
- [x] После Undo completion summary не рендерится; длительность фиксируется
      заново.
- [x] Дневной лимит пересчитывается из оставшихся FSRS-записей; Practice лимит
      не расходует.
- [x] Новые и регрессионные тесты, интеграции Drift, лимиты и Learning-очередь
      проходят; `flutter analyze` — 0 issues; полный набор — 4653 passed,
      1 skipped.
- [x] Схема БД и другие режимы не затронуты; пользовательские изменения
      сохранены; коммит и push не выполнялись.
