# IMPLEMENTATION 04 — Learning/Relearning и динамическая очередь Classic (SM-007)

**Этап:** пятый шаг после аудита (`IMPLEMENTATION_PLAN.md`, этап 5).
**Дата:** 2026-12-06, Europe/Moscow.
**Статус:** реализовано; новые/целевые/интеграционные тесты зелёные, полный
офлайн-прогон зелёный, `flutter analyze` без замечаний; коммит и push не
выполнялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялись).

---

## 1. Исходное состояние Git и защита пользовательских изменений

| Параметр | До работы | После работы |
|---|---|---|
| `git status --short` | **459** строк: 89 `M`, 0 staged, 370 `??` (совпадает с `IMPLEMENTATION_03_STUDY_RETRY_UNDO.md` §1) | **462** строки: 90 `M`, 0 staged, 372 `??` |
| Ветка / HEAD | `main` / `c00a46b…` | не менялись |
| Staged | нет | нет (`git diff --cached` пуст) |
| Коммиты / push | — | не выполнялись; `git add`, `reset`, `clean`, `stash`, массовый `checkout` не вызывались |
| Удалённые/переименованные файлы | — | нет |

Прирост `git status` — ровно файлы этапа:

- `M test/integration/review_session_flow_test.dart` (до этапа — чистый
  tracked-файл; добавлена группа SM-007);
- `?? test/unit/ui/review_session_learning_queue_test.dart` (новый файл, 41 тест);
- `?? docs/decisions/ADR-079-classic-learning-requeue.md` (новый ADR).

Остальные изменённые файлы уже были `M`/untracked до этапа (незакоммиченные
правки пользователя REDESIGN/CF и предыдущих этапов) и **сохранены**:

| Файл | Что уже было до этапа | Что сделано этим этапом |
|---|---|---|
| `lib/ui/review/review_session_engine.dart` | `M` (REDESIGN-16/17-правки, фильтр SM-001) | динамическая очередь SM-007 поверх сохранённого кода |
| `lib/ui/review/review_session_screen.dart` | `M` (REDESIGN-08…30, completion, notice) | ожидание, таймеры, lifecycle, досрочное завершение |
| `lib/l10n/app_ru.arb`, `app_localizations*.dart` | `M` (REDESIGN-04…30) | +8 ключей SM-007, регенерация через `fvm flutter gen-l10n` |
| `lib/ui/review/completion/*` | untracked (REDESIGN-13) | `repeatCount` в `ClassicCompletion`/`ClassicTimeUpCompletion` + метрика |
| `lib/ui/review/classic/*` | untracked (REDESIGN) | новый `classic_waiting_view.dart` |
| `test/unit/ui/review_session_engine_test.dart` | `M` (REDESIGN/этап SM-001) | 2 теста приведены к новому контракту, +1 новый |
| `test/widget/review/review_session_screen_test.dart` | `M` (REDESIGN) | +12 тестов SM-007, 4 существующих приведены к контракту |
| `test/widget/navigation/exit_paths_test.dart` | `M` (REDESIGN) | 1 оценка `good → easy` (см. §6.2) |
| `test/widget/navigation/global_review_completion_test.dart` | untracked (REDESIGN-28) | helper-оценка `good → easy` |
| `test/widget/review/session_completion_layout_test.dart` | untracked (REDESIGN) | оценка `good → easy` |
| `test/integration/session_constructor_flow_test.dart` | `M` (этап SM-001) | 2 оценки на `easy`, чтобы сессия завершалась по контракту |

Файлы вне области (Study, Practice, Feed, Match, статистика,
`lib/data/`, схема БД, миграции, `pubspec.yaml`) не менялись.

---

## 2. Подтверждённая причина SM-007

Фактическая цепочка до исправления:

1. `ReviewSessionEngine.start` (`review_session_engine.dart:241` в новой версии)
   строит **неизменяемый** список `items` и индекс `0`; FSRS-доступность уже
   проверялась (SM-001), но only на старте.
2. `ReviewSessionEngine.rate` (`:288`) вызывал `scheduler.review`, писал
   `review_logs` + `cards` и делал `index + 1`; `outcome.card.state` **не
   анализировался** — единственное решение было «следующая по индексу».
3. `ReviewSessionState.current` = `items[index]`; при `index == items.length`
   сессия считалась завершённой, хотя Scheduler мог оставить карточку в
   `learning`/`relearning`.
4. `ReviewQueue.build` (`review_queue.dart:41-47`) включает learning/relearning
   только при `due <= now` **на момент старта**, поэтому шаг 1/10 мин соблюдался
   лишь при следующем открытии сессии.
5. Undo уменьшал индекс на 1 на фиксированной очереди (`:402`), снимка
   динамики не существовало.

Подтверждено реальным Scheduler проекта (`FsrsScheduler`, ADR-004: шаги 1/10 мин,
переобучение 10 мин, fuzzing off):

| Исходное состояние | Again | Hard | Good | Easy |
|---|---|---|---|---|
| `new` | learning step 0, +1 мин | learning step 0, +5,5 мин | learning step 1, +10 мин | review, +16 д |
| learning step 0 | learning step 0, +1 мин | learning step 0, +5,5 мин | learning step 1, +10 мин | review |
| learning step 1 | learning step 0, +1 мин | learning step 1, +10 мин | **review** | review |
| `review` | relearning step 0, +10 мин | **review** (+15 д) | **review** (+35 д) | **review** (+84 д) |
| `relearning` | relearning, +10 мин | relearning, +15 мин | **review** | **review** |

Вывод: кнопка не определяет повтор (Hard бывает и Learning, и Review), а
`outcome.card.state` — определяет.

---

## 3. Реализованный контракт

### 3.1. Две части сессии

- **Основной проход** — неизменяемый `items` (порядок и лимиты ADR-008) +
  `index`; каждая карточка оценивается один раз, повторы его не прерывают.
- **Повторы Learning/Relearning** — отдельная очередь; после завершения
  основного прохода предъявляются доступные, иначе экран ожидания.
- Фазы: `main` → `repeats` → `waiting` → `completed`; фаза **выводится** из
  очередей и часов на каждом emit (`_emit`, `:453`), а не хранится отдельно.
- `ReviewSessionState` (`:59`) публикует `phase`, `items`, `index`, `repeats`,
  `repeatSteps`, `nextDueAt`, `now`, `current`, `untilNextDue`,
  `pendingRepeatCount`.

### 3.2. Решение о повторе — по фактическому Scheduler

`_applyOutcome` (`:349`) смотрит `outcome.state`:

| Результат Scheduler | Очередь повторов |
|---|---|
| `learning` / `relearning` | один ожидающий элемент создаётся/заменяется с этим `due` |
| `review` | ожидающий элемент карточки удаляется окончательно |
| (иное) | не добавляется |

Сравнение — типизированное (`CardState`), строковых проверок нет. Название
кнопки нигде не участвует.

### 3.3. Динамическая очередь

- Один элемент на `card.id`: перед добавлением элемент этой карточки удаляется
  (`_applyOutcome`), поэтому дубликат невозможен.
- Порядок: `due ASC` → порядок добавления (`sequence`) → `card.id ASC`;
  сравнение — `_compareRepeats`; при замене сохраняется исходный `sequence`
  («время добавления в очередь» не сдвигается повторной оценкой).
- Доступность: `due <= now` (`_availableRepeat`, `:500`); граница `due == now`
  доступна, `due > now` — ожидание.
- Несколько шагов одной карточки: Again → Good → Good переводит её
  Learning → Learning → Review и завершает участие; каждый шаг — отдельный
  элемент, но никогда их два.
- Future-due до старта не попадают в основной проход (фильтр `isDueForStudy` в
  `start`, SM-001) и не создают элементов повтора: повтор возникает только
  после реальной оценки в этой сессии.

### 3.4. Актуальное FSRS-состояние

- Элемент повтора хранит `SchedulingCard` — **результат** `Scheduler.review`
  (state, step, stability, difficulty, due, lastReview). Scheduler на повторной
  оценке получает именно его; тест `_RecordingScheduler.reviewInputs`
  подтверждает, что вход второго вызова равен выходу первого.
- Карточка обновляется единым `CardSchedulingMapper.applyOutcome` (state,
  due, fsrs_json, updatedAt) — рассинхронизации `Card` и FSRS нет.
- Каждая оценка (включая каждый повторный шаг) — отдельный вызов
  `ReviewRepository.recordReview`: отдельная строка `review_logs` и транзакция
  `cards` (SPEC A5). Ожидание, countdown, `refresh` и автопереход не вызывают
  ни Scheduler, ни репозиторий — доказано счётчиками в unit- и
  integration-тестах.

### 3.5. Ожидание, таймеры, lifecycle, досрочный выход

`ClassicWaitingView` (`classic_waiting_view.dart:19`) — часть классической сцены
(палитра/поверхность/скругления `ClassicStudyTheme`, ширина колонки карточки):
заголовок, объяснение, countdown, «Основной проход: N / M», «Повторных шагов:
K», «Ожидают: P», кнопка «Завершить сессию» (`review-finish-early`).

- `_syncWaitTimer` (`review_session_screen.dart:382`) ставит один точный
  `Timer` на ближайший `due`; при срабатывании — `engine.refresh()` (читает
  часы) и повторная синхронизация. Плюс секундный `Timer.periodic` только для
  обновления countdown (`_remainingUntilNextDue`, `:415`): значение считается
  по актуальному `nextDueAt`, clamp-ится нулём, не отрицательное.
- `didChangeAppLifecycleState` (`:367`) на `resumed` вызывает `engine.refresh()`
  и пересчитывает таймер — фоновый сон не «замораживает» ожидание.
- Идемпотентность: `refresh()` (`review_session_engine.dart:439`) не создаёт
  второй карточки; повторный вызов (таймер + resume) даёт то же состояние.
  Тесты: «таймер и resume не выдают одну карточку дважды», «countdown тикает…».
- Таймеры снимаются при: переходе к карточке, `dispose`, истечении бюджета
  минут, досрочном завершении, завершении сессии; ошибок «Timer после выхода»
  нет.
- «Завершить сессию» (`_finishEarly`, `:426`) не вызывает Scheduler/репозиторий:
  `due` и `fsrs_json` ожидающих карточек остаются в БД (integration-тест
  «досрочное завершение не меняет расписание ожидающих карточек»).
- Выход крестиком в ожидании не спрашивает диалог (активной карточки нет) —
  эквивалентно досрочному завершению.

### 3.6. Undo

Перед каждой успешной оценкой сохраняется `_Snapshot`: позиция основного
прохода, очередь повторов (`_RepeatEntry` с `sequence`), `nextSequence`,
`repeatSteps`, момент показа. Стек `_UndoEntry` — LIFO.

Порядок `undo()` (`review_session_engine.dart:402`):

1. `busy`, сначала компенсирующая транзакция `reviewRepository.undoReview`;
2. при ошибке БД — состояние памяти не меняется (очереди, индекс, счётчики,
   `busy`), исключение пробрасывается;
3. после успеха снимается последняя запись, восстанавливаются индекс, очередь,
   `nextSequence`, `repeatSteps`, `shownAt`; карточка раскрыта (пользователь её
   видел — поведение ADR-008 сохранено);
4. повторная оценка получает тот же `SchedulingCard`, что и до отмены
   (доказано `_RecordingScheduler`).

Сценарии 7.2 задания A–E покрыты unit- и Drift-тестами: Undo добавления
Learning/Relearning, Undo перехода Learning→Review, Undo после нескольких
карточек прохода, Undo повторной оценки без изменения других ожидающих,
последовательные Undo (LIFO), Undo из ожидания, ошибка БД, отсутствие дублей.

### 3.7. Прогресс

- `ratedCount / total` — только основной проход (шапка, прогресс, hero итогов);
- `repeatSteps` — отдельная метрика итогов (`sessionCompletionRepeats`, только
  при `> 0`) и счётчик на экране ожидания;
- `pendingRepeatCount` / `nextDueAt` / `untilNextDue` — на экране ожидания;
- разбивка оценок в итогах (`CompletionRatingStrip`) считается только по
  основному проходу, поэтому не расходится с числом оценённых карточек; повторы
  показаны отдельно.

Ложный общий процент (`completed / (initial + dynamic)`) не вводится.

### 3.8. Совместимость

- `ReviewQueue.build`, `SessionBuilder`, `SessionPlan`, `prebuilt`, лимиты
  карточек, warmup, несколько колод — не менялись; SM-001-фильтр сохранён.
- `SessionBuilder` и `SessionPlan` не переписывались; `prebuilt` по-прежнему
  перепроверяется в `start`.
- Дневные лимиты (SM-003) не менялись: повторы — обычные FSRS-записи
  (`scheduled_days != NULL`), `DriftDailyUsageRepository` не редактировался.
- `DriftReviewRepository` и `review_logs` не менялись (отдельная запись на
  каждый шаг, `mode = classic`).
- Схема БД, миграции, `pubspec.yaml`, новые зависимости — нет.

---

## 4. Изменённые файлы

**Production:**

| Файл | Что |
|---|---|
| `lib/ui/review/review_session_engine.dart` | фазы, очередь повторов, решение по `outcome.state`, актуальный `SchedulingCard`, `refresh`, снимки Undo, `repeatSteps`/`nextDueAt` |
| `lib/ui/review/review_session_screen.dart` | ожидание, таймеры, `WidgetsBindingObserver`, досрочное завершение, completion-параметры, раздельная история оценок |
| `lib/ui/review/classic/classic_waiting_view.dart` | новый экран ожидания (216 строк) |
| `lib/ui/review/completion/session_completion_data.dart` | `repeatCount` у `ClassicCompletion` и `ClassicTimeUpCompletion` |
| `lib/ui/review/completion/session_completion_view.dart` | метрика «Повторные шаги» |
| `lib/l10n/app_ru.arb` | +8 ключей: `reviewWaitingTitle`, `reviewWaitingMessage`, `reviewWaitingNextHint`, `reviewWaitingMainProgress`, `reviewWaitingRepeats`, `reviewWaitingPending`, `reviewFinishEarlyAction`, `sessionCompletionRepeats` |
| `lib/l10n/app_localizations.dart`, `app_localizations_ru.dart` | сгенерированы `fvm flutter gen-l10n` |

**Тесты:**

| Файл | Что |
|---|---|
| `test/unit/ui/review_session_learning_queue_test.dart` | новый, 41 тест: Scheduler-состояние, приоритет прохода, порядок/due, актуальность снимка, Undo, прогресс, prebuilt |
| `test/unit/ui/review_session_engine_test.dart` | +1 тест «rate в ожидании»; 2 существующих приведены к новому контракту |
| `test/widget/review/review_session_screen_test.dart` | +12 тестов SM-007 (ожидание, автопереход, resume, двойной триггер, countdown/секунды/ноль, Undo, завершение, метрика, лимит минут, клавиши в ожидании); 4 существующих — оценка `easy` вместо `good` |
| `test/integration/review_session_flow_test.dart` | +7 тестов на реальной Drift-БД (FSRS-запись на шаг, снимок, Undo, ожидание, Review, досрочное завершение) |
| `test/integration/session_constructor_flow_test.dart` | 2 оценки `easy` (сессия завершается) |
| `test/widget/review/session_completion_layout_test.dart`, `test/widget/navigation/global_review_completion_test.dart`, `test/widget/navigation/exit_paths_test.dart` | оценки `easy`, чтобы экран доходил до завершения по контракту |

**Документация:** `docs/decisions/ADR-079-classic-learning-requeue.md` (новый),
этот отчёт.

---

## 5. RED

### 5.1. Движок (до реализации)

`fvm flutter test --no-pub test/unit/ui/review_session_learning_queue_test.dart`
→ **+7 −34** (41 тест, exit 1). Падения — assertion-level, код компилировался
(сначала добавлен только skeleton API: `ReviewSessionPhase`, поля состояния).

| Тест | Ожидалось | Получено |
|---|---|---|
| `new + Again…карточка ждёт повтора` | фаза `waiting`, `pending = 1` | `completed`, `pending = 0` |
| `new + Good…шаг 1` | `untilNextDue = 10 min` | `null` |
| `несколько Learning-шагов…` | `pending = 1`, `repeatSteps` растёт | `0`, `0` |
| `Undo перехода Learning → Review` | `repeats.single` = первый outcome | список пуст |
| `Undo из ожидания…` | фаза `main`, `index = 1` | `completed`, `index = 2` |
| `prebuilt: future-due не входит, повтор…` | `pending = ['due']` | `[]` |
| любой `waiting`-тест | `ReviewSessionPhase.waiting` | `ReviewSessionPhase.completed` |

**7 тестов проходили до правки** — это контракты, которые линейный проход уже
соблюдал: Undo возвращает карточку/индекс (без динамической части), пустая
очередь, полный проход на оценках, сразу уводящих в Review, и оценки, после
которых Scheduler даёт `review` (повтора нет). Искусственных падений не
создавалось.

### 5.2. Экран (до реализации)

`review_session_screen_test.dart` → **+27 −15** (42 теста на тот момент):

- 6 существующих тестов падали по новой причине: `Null check operator used on a
  null value` в `_buildBody` (`state.current!`) — экран не знал фазы ожидания,
  и сессия после основного прохода с Learning-карточками падала;
- 9 новых тестов SM-007: `Found 0 widgets with key 'review-waiting'` /
  `session-completion` вместо ожидания; 1 новый тест («Learning не прерывает
  основной проход») проходил — это свойство старого прохода.

### 5.3. Интеграционные тесты

Добавлены **после** GREEN движка: их предмет — реальная Drift-БД и проводка
production-репозиториев. Их чувствительность подтверждена mutation-проверкой
(§7), а не отдельной RED-фазой.

---

## 6. GREEN и целевые прогоны

| Набор | Команда | Результат |
|---|---|---|
| Новые тесты движка | `fvm flutter test --no-pub test/unit/ui/review_session_learning_queue_test.dart` | **41 / 41 passed** |
| Движок + существующие | `… review_session_engine_test.dart review_session_learning_queue_test.dart` | **61 / 61 passed** |
| Экран Classic | `… test/widget/review/review_session_screen_test.dart` | **44 / 44 passed** |
| Интеграция Drift | `… test/integration/review_session_flow_test.dart` | **10 / 10 passed** |
| Целевой регрессионный набор | `fvm flutter test --no-pub test/unit/ui test/unit/domain/review_queue_test.dart test/unit/domain/review_queue_limits_test.dart test/unit/domain/session_builder_test.dart test/integration/review_session_flow_test.dart test/integration/daily_limits_flow_test.dart test/integration/session_constructor_flow_test.dart test/widget/review test/widget/session` | **683 / 683 passed**, exit 0 |
| Guard-тесты | `fvm flutter test --no-pub test/guards` | **91 / 91 passed** |
| Completion/navigation | `… test/unit/review test/widget/review/session_completion_{view,layout}_test.dart completion_rating_strip_test.dart review_session_screen_test.dart global_review_completion_test.dart exit_paths_test.dart` | **106 / 106 passed** |

### 6.1. Mutation-проверка чувствительности

Чтобы доказать, что новые тесты ловят регрессию, в `_applyOutcome` временно
отключено добавление в очередь (`stillLearning = false` — ровно дефект SM-007):

```
fvm flutter test --no-pub \
  test/unit/ui/review_session_learning_queue_test.dart \
  test/widget/review/review_session_screen_test.dart \
  test/integration/review_session_flow_test.dart
→ +43 −50 (93 теста, exit 1)
```

Файл восстановлен побайтово: SHA-256 до/после
`F3C03E97EA20CAC83BE436EE483D0717614A538427FF0A586CF5F6D21C24FC81`;
после восстановления **93 / 93** снова зелёные.

---

## 7. Полный прогон

```
fvm flutter test --no-pub --exclude-tags golden,live
→ +4496 ~1: All tests passed!   exit 0   (~6–8 мин)
```

База этапа SM-003: 4435 passed + 1 skipped. Дельта **+61** (41 новый файл
движка + 1 новый тест в существующем файле движка + 12 widget + 7 integration).
Удалённых, пропущенных или ослабленных тестов нет; новых `skip`/`ignore` нет.
Golden/live исключены штатным тегом (как в baseline). Сборки приложения не
требовались: изменения — домен/движок/один экран/локализация.

## 8. Анализатор и формат

| Проверка | Результат |
|---|---|
| `fvm flutter analyze --no-pub` | **No issues found!** (exit 0) |
| `fvm dart format --set-exit-if-changed` по 11 изменённым Dart-файлам | **0 changed**, exit 0 |

Массовое форматирование не выполнялось — только файлы этапа.

---

## 9. ADR

Создан **`ADR-079-classic-learning-requeue.md`** «Классическая сессия:
динамическая очередь Learning/Relearning». Он фиксирует: приоритет основного
прохода, решение по `outcome.state`, модель/порядок/дедупликацию очереди,
актуальный FSRS-снимок, ожидание и таймеры, lifecycle, досрочное завершение,
Undo-снимки, раздельный прогресс, совместимость с `prebuilt`/лимитами.

Пункт ADR-008 «**Одна оценка на карточку за сессию**, без requeue. Повторное
предъявление learning-карточек — backlog» помечен в ADR-079 как **superseded**;
история ADR-008 не переписывалась. Остальные решения ADR-008 сохранены.

---

## 10. Проверка критериев приёмки (§15 задания)

### Динамическая очередь

- [x] Основной проход отделён от Learning/Relearning (`items`/`index` vs `_repeats`).
- [x] Основной проход не прерывается повторами (unit «доступный повтор не прерывает основной проход»; widget «Learning-карточка не прерывает основной проход»).
- [x] Повтор определяется фактическим состоянием Scheduler (`_applyOutcome` по `CardState`; тест «одна и та же кнопка даёт разный результат»).
- [x] Learning и Relearning возвращаются (тесты new+Again, review+Again, learning+Hard).
- [x] Переход в Review удаляет элемент (learning+Good, review+Hard/Easy, integration).
- [x] Не более одного элемента на карточку (unit «не более одного ожидающего элемента»).
- [x] Повторная оценка использует актуальное FSRS-состояние (`_RecordingScheduler.reviewInputs`; equals `SchedulingCard`).
- [x] Несколько шагов одной карточки (unit «несколько Learning-шагов…»; widget «повторный шаг…»).
- [x] Порядок повторов по `due` (`due ASC → sequence → id`; тесты порядка и `due == now`).
- [x] Future-due до старта не попадают в начальную очередь (тесты SM-001 сохранены; prebuilt-тест SM-007).

### Ожидание

- [x] Отдельное состояние при будущих `due` (widget; `ClassicWaitingView`).
- [x] Количество ожидающих (`reviewWaitingPending`).
- [x] Время до ближайшего повтора (countdown, секундное обновление, clamp 0).
- [x] Действие «Завершить сессию» (`review-finish-early`).
- [x] Наступление due возвращает карточку (widget, fake clock + `pump`).
- [x] Возврат из фона перепроверяет время (`didChangeAppLifecycleState`; widget).
- [x] Нет двойных переходов (refresh идемпотентен; widget «таймер и resume…»).
- [x] Таймеры освобождаются при завершении/выходе (dispose, `_finishEarly`, `_timeExpired`, `_retry`).
- [x] Досрочное завершение не меняет расписание (integration: `due` и число строк `review_logs` те же).

### Undo

- [x] Восстанавливает mainQueue (индекс).
- [x] Восстанавливает learningQueue (порядок, снимки).
- [x] Восстанавливает фазу и активную карточку.
- [x] Восстанавливает FSRS-состояние (Drift: `fsrs_json`/`due` после Undo).
- [x] LIFO (unit «последовательные Undo»).
- [x] Не затрагивает другие ожидающие карточки (unit «Undo повторной оценки…»).
- [x] Работает после повторного предъявления (unit + integration).
- [x] Ошибка БД не оставляет частичное состояние (unit; busy/state не меняются).

### Прогресс и UI

- [x] Основной прогресс отдельно (шапка, `ratedCount/total`, waiting).
- [x] Повторы отдельно (`repeatSteps`, метрика итогов).
- [x] Количество ожидающих корректно (unit/widget).
- [x] Прогресс восстанавливается после Undo (unit-счётчики; экранная история оценок).
- [x] Countdown неотрицательный (clamp + widget-тест «0:00»).
- [x] UI соответствует дизайн-системе (токены `ClassicStudyTheme`/`SessionCompletionTheme`, без нового стиля).
- [x] Новые строки локализованы (ARB, `gen-l10n`; guard `ru_strings` зелёный).

### Качество

- [x] Все новые тесты проходят.
- [x] Регрессионные тесты проходят (683 целевых + guard).
- [x] Интеграционные тесты с Drift проходят.
- [x] Тесты дневных лимитов проходят (`daily_limits_flow`, `daily_usage_repository_test`).
- [x] `flutter analyze` без новых проблем.
- [x] Полный набор проходит (4496 + 1 skipped).
- [x] ADR отражает новое поведение.
- [x] Изменения не выходят за границы задачи.
- [x] Пользовательские незакоммиченные изменения сохранены (см. §12).

---

## 11. Найденное по ходу и исправленное

1. **`_reveal` при отсутствии карточки.** Пробел в состоянии ожидания приводил
   к `state.current!` (null-check). Исправлено проверкой `current == null`,
   добавлен widget-тест «доступные жесты и клавиши в ожидании ничего не ломают».
2. **Разбивка оценок в итогах включала повторы**, из-за чего сумма оценок
   расходилась с числом оценённых карточек основного прохода. Разделено:
   `CompletionRatingStrip` — только основной проход, повторы — отдельной
   метрикой; проверено виджет-тестом (`completion-legend-good == 1` при двух
   повторных оценках).
3. **Статичный countdown.** Первая версия показывала время на момент оценки;
   добавлено секундное обновление от актуальных часов (`_remainingUntilNextDue`)
   и тест «countdown тикает, не уходит в минус и ждёт свой due».
4. **Time-up не показывал повторы.** В `ClassicTimeUpCompletion` добавлен
   `repeatCount` и метрика (по аналогии с обычным итогом).

---

## 12. Git после и сохранность пользовательских изменений

- Коммитов и push нет; `git add` не выполнялся; staged пуст.
- `git status --short`: **462 строки** (90 `M`, 0 staged, 372 `??`), удалённых и
  переименованных файлов нет. Прирост относительно этапа SM-003 — **+1 `M`**
  (`test/integration/review_session_flow_test.dart`) и **+2 `??`** (новый тест
  движка и ADR-079). `Redesign/` уже untracked — новый отчёт не меняет
  porcelain-строку.
- Пользовательские изменения (REDESIGN-04…30, CF-39/CF-40, правки предыдущих
  этапов SM-001/002/003) присутствуют в diff вместе с изменениями этапа; ни
  один пользовательский hunk не откатывался и не перезаписывался.
- Временные логи прогонов (`.dsh-p4-*.log`) удалены после фиксации результатов;
  probe-файл `tool/_probe_fsrs_steps.dart` удалён.

---

## 13. Сознательно не сделано (границы этапа)

- **SM-006** (статистика: разделение FSRS/тренировочных записей, влияние
  повторов на удержание/слабые темы) — не трогалось, следующий отдельный этап.
- **SM-013** (Undo последней оценки после завершения сессии) — поведение не
  менялось: в завершённом состоянии шапки/undo нет. Это продуктовое решение,
  отдельная задача.
- **SM-008/009/010** (Feed: бесконечная лента, посещения, пул конструктора) —
  не начинались.
- **SM-012** (Match и suspended) — не трогалось.
- **SM-002/003/004/005** — исправления предыдущих этапов не переписывались;
  дневные лимиты, Retry, Study-экраны, `study_fsrs_policy`, `study_mode` не
  менялись.
- Схема БД, миграции, `DriftReviewRepository`, `review_logs`, глобальная
  статистика, `journal/STATE.md`, существующие ADR — не менялись.
- Сессия по-прежнему не восстанавливается после убийства приложения (как в
  ADR-008); `due` ожидающих карточек при этом в БД сохраняются.

## 14. Риски и ограничения реализации

- **Динамическая очередь меняет UX длительности сессии**: после основного
  прохода пользователь может увидеть ожидание; это целевой контракт, но он
  заметно отличается от прежнего мгновенного завершения. Отражено в ADR-079.
- **Undo хранится только в памяти сессии**; между запусками приложения
  недоступен (как ADR-008).
- **`repeatCount` в итогах** — только счётчик выполненных повторных шагов;
  детальная разбивка повторов по оценкам не добавлялась (не требуется).
- **`ease`-тесты пришлось перевести с `good` на `easy`**: тесты проверяли
  завершение/маршрут, а `good` по новому контракту оставляет Learning. Это
  осознанное изменение ожиданий, смысл (завершение и CTA) не ослаблен —
  наоборот, добавлены тесты самого нового поведения.
- Проверка на реальном устройстве/CI не выполнялась: полный прогон — локальный
  Windows, golden/live исключены штатно.
