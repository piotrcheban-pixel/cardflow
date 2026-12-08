# ARCHITECTURE_MAP — карта реализации режимов, FSRS, очередей и сессий

Документ описывает **фактическую** архитектуру рабочей копии на HEAD `c00a46b`
(+ незакоммиченные изменения REDESIGN), а не желаемую. Ссылки — на файлы и
диапазоны строк в этой копии.

## 1. Слои и ключевые компоненты

| Слой | Компонент | Файл | Роль |
|---|---|---|---|
| domain | `Card`, `CardState`, `CardType` | `lib/domain/cards/card.dart` | карточка, `new/learning/review/relearning`, `due`, `fsrsJson` |
| domain | `SchedulingCard` | `lib/domain/scheduling/scheduling_card.dart` | снимок FSRS-состояния для планировщика и `fsrs_json` |
| domain | `Scheduler` / `FsrsScheduler` | `lib/domain/scheduling/scheduler.dart` | `previewIntervals` и `review`; адаптер пакета `fsrs` |
| domain | `CardSchedulingMapper` | `lib/domain/cards/card_scheduling.dart` | `Card` ↔ `SchedulingCard`, запись результата в карточку |
| domain | `ReviewQueue` | `lib/domain/review/review_queue.dart` | очередь классики (due/new, лимиты) |
| domain | `PracticeQueue` | `lib/domain/review/practice_queue.dart` | очередь тренировки (все, кроме suspended) |
| domain | `buildStudyQueue` / `shouldWriteFsrs` | `lib/domain/study/study_queue.dart`, `study_fsrs_policy.dart` | очередь тест/ввод/верно-неверно и политика FSRS |
| domain | `StudyMode` | `lib/domain/study/study_mode.dart` | wire-имена и флаги `canWriteFsrs`/`writesReviewLog` |
| domain | `SessionConfig` / `SessionBuilder` / `SessionPlan` | `lib/domain/session/` | конструктор: фильтры, порядок, warmup/interleave/shuffle, лимит |
| domain | `DailyLimits` / `RemainingReviewLimits` | `lib/domain/review/daily_limits.dart` | локальный календарный день и остаток |
| domain | `StatisticsCalculator` | `lib/domain/statistics/statistics.dart` | удержание, heatmap, слабые темы, прогноз |
| domain | `MatchGame` | `lib/domain/study/match_game.dart` | игровое состояние «Подбор пар» |
| data | `DriftReviewRepository` | `lib/data/review/drift_review_repository.dart` | FSRS-транзакция: `review_logs` + `cards` |
| data | `DriftPracticeRepository` | `lib/data/review/drift_practice_repository.dart` | только `review_logs` с `scheduled_days/actual_days = NULL` |
| data | `DriftDailyUsageRepository` | `lib/data/review/drift_daily_usage_repository.dart` | расход дня SQL-запросом |
| data | `DriftStatisticsRepository` | `lib/data/statistics/drift_statistics_repository.dart` | чтение сэмплов/тегов/due |
| ui | `ReviewSessionEngine` + `ReviewSessionScreen` | `lib/ui/review/review_session_engine.dart`, `review_session_screen.dart` | классика |
| ui | `FeedSessionEngine` + `FeedSessionScreen` | `lib/ui/review/feed_session_engine.dart`, `feed_session_screen.dart` | лента |
| ui | `PracticeSessionEngine` + `PracticeSessionScreen` | `lib/ui/review/practice_session_engine.dart`, `practice_session_screen.dart` | тренировка |
| ui | `StudySessionController` | `lib/ui/study/study_session_controller.dart` | общий контроллер тест/ввод/верно-неверно, repeat mistakes |
| ui | `MultipleChoiceScreen`, `TypingScreen`, `TrueFalseScreen` | `lib/ui/study/` | экраны режимов |
| ui | `MatchScreen` | `lib/ui/study/match_screen.dart` | игра, без FSRS |
| ui | `SessionConstructorScreen` | `lib/ui/session/session_constructor_screen.dart` | конструктор |
| ui | `GlobalReviewPlanner` | `lib/ui/decks/global_review.dart` | общая due-очередь с главной |
| ui | `readRemainingReviewLimits` | `lib/ui/state/review_limits.dart` | остаток для экранов колоды/сессии |

## 2. Сквозная схема FSRS-записи

```mermaid
flowchart TD
    A[Card: state, due, fsrs_json] --> B[CardSchedulingMapper.toSchedulingCard]
    B --> C[SchedulingCard]
    C --> D[Scheduler.review rating now]
    D --> E[ReviewOutcome: card + reviewedAt]
    E --> F[ReviewRepository.recordReview]
    F --> G[(transaction)]
    G --> H[(review_logs INSERT)]
    G --> I[(cards UPDATE state/fsrs_json/due/updated_at)]
    F --> J[ReviewUndo: logId + previousCard]
    J --> K[ReviewRepository.undoReview]
    K --> L[(DELETE review_logs + restore cards)]
```

Ключевое: **любой** вызов `Scheduler.review` в текущем коде ведёт к
`ReviewRepository.recordReview`; других путей записи FSRS нет (проверено
`grep` по `recordReview`/`Scheduler.review`). `PracticeRepository` не вызывает
`Scheduler` и не меняет `cards`.

## 3. Классика: два входа

### 3.1. Вход из колоды (production-путь `ReviewQueue`)

```mermaid
sequenceDiagram
    participant S as ReviewSessionScreen
    participant R as CardRepository
    participant Q as ReviewQueue
    participant E as ReviewSessionEngine
    participant FS as FsrsScheduler
    participant DB as ReviewRepository
    S->>R: cardsByDeck(deckId)
    S->>S: readRemainingReviewLimits()
    S->>Q: build(cards, now, newLimit, reviewLimit)
    Q-->>S: due/new (suspended/buried исключены)
    S->>E: new(cards, prebuilt:false) + start()
    E->>Q: build(...) повторно (в start)
    E->>E: CardSchedulingMapper для каждого item
    E->>FS: previewIntervals(current)
    S->>E: rate(rating)
    E->>FS: review(item.scheduling, rating, now)
    E->>DB: recordReview(outcome, mode:classic)
    DB-->>E: ReviewUndo
    E->>E: index++ (фиксированная очередь)
```

Код: `lib/ui/review/review_session_screen.dart:145-224` (загрузка/лимиты/план),
`lib/ui/review/review_session_engine.dart:152-175` (start), `:186-213` (rate).
Очередь: `lib/domain/review/review_queue.dart:26-72`.

### 3.2. Вход из конструктора (`prebuilt`)

```mermaid
sequenceDiagram
    participant C as SessionConstructorScreen
    participant B as SessionBuilder
    participant P as SessionPlan
    participant E as ReviewSessionEngine
    participant DB as ReviewRepository
    C->>B: plan(cards, config, now)
    B->>B: select (без due-фильтра)
    B->>B: warmup/shuffle/interleave/limit
    B-->>C: SessionPlan(cards, mode)
    C->>E: route /session/classic extra: plan
    E->>E: prebuilt=true: cards принимаются как есть
    E->>E: CardSchedulingMapper.toSchedulingCard для всех
    E->>DB: recordReview(outcome) при rate
```

Код: `lib/ui/session/session_constructor_screen.dart:259-279`,
`lib/domain/session/session_builder.dart:56-104`,
`lib/ui/review/review_session_engine.dart:157-171`.

**Фактическое следствие:** `SessionBuilder.select` не фильтрует будущий `due`
(`session_builder.dart:128-157`), `_baseOrder` ставит его в очередь
(`:180-200`), а `ReviewSessionEngine` с `prebuilt=true` не пересобирает
`ReviewQueue` (`:157-164`) и применяет `Scheduler.review` к любой карточке
(`:190-192`). Поэтому конструктор «Классика» (особенно с пустыми фильтрами или
warmup) планирует будущие карточки. Это подтверждено существующими тестами
(`test/unit/ui/review_session_engine_test.dart:252-331`,
`test/widget/review/review_session_screen_test.dart:891-926`,
`test/unit/domain/session_builder_test.dart:193-205`).

### 3.3. Поведение обучения/переобучения

`ReviewSessionEngine.rate` получает `ReviewOutcome`, записывает его и делает
`index + 1` (`review_session_engine.dart:186-213`). Состояние `outcome.card.state`
дальше не используется, повторная очередь не создаётся, таймер шага обучения не
ставится. `ReviewQueue` включает learning/relearning только если `due <= now`
(`review_queue.dart:41-47`), поэтому шаги 1/10 мин наблюдаются лишь при
следующем открытии сессии. Это соответствует ADR-008/L20, но не целевому
контракту раздела 3.1 задания.

## 4. Лента

```mermaid
sequenceDiagram
    participant S as FeedSessionScreen
    participant R as CardRepository
    participant E as FeedSessionEngine
    participant PV as PageView
    S->>R: cardsByDeck(deckId) ИЛИ plan.cards
    S->>E: new(cards, prebuilt)
    E->>E: buildBrowseQueue(cards) — все, кроме suspended, createdAt ASC
    E-->>S: items (по одному FeedSessionItem на карточку)
    PV->>E: visit(index) при onPageChanged
    S->>E: toggleRevealAt(index) по тапу
    Note over E: scheduler/reviewRepository/clock отсутствуют
```

Код: `lib/ui/review/feed_session_engine.dart:62-146`,
`lib/ui/review/feed_session_screen.dart:97-147` (загрузка),
`:418-464` (PageView `itemCount: state.total + 1`), `:338-355` (пусто/итог).

Факты:

- `FeedSessionEngine` **не содержит** `Scheduler`, `ReviewRepository`, `clock`,
  `mode`, `rate`, `undo`; записи нет.
- Очередь — конечный список `List<FeedSessionItem>`; после последней страницы
  показывается completion-страница (`itemCount = total + 1`).
- Раскрытие хранится в `FeedSessionItem` по карточке (`revealed`), а не по
  посещению; при текущей конечной ленте это эквивалентно, при циклах — нет.
- `feed_progress_bar.dart` — legacy; экран использует `feed/feed_progress_rail.dart`.
- `CardImageView`/`CardContentView` используются через `feed/feed_card_view.dart`;
  длинный текст — `SingleChildScrollView` с `NeverScrollableScrollPhysics`
  (`feed/feed_card_view.dart:750-754`), поэтому вертикальный жест остаётся
  `PageView`.

## 5. Тренировка (Practice)

```mermaid
sequenceDiagram
    participant S as PracticeSessionScreen
    participant E as PracticeSessionEngine
    participant Q as PracticeQueue
    participant DB as PracticeRepository
    S->>Q: build(cards) — все, кроме suspended
    S->>E: start()
    S->>E: rate(rating)
    E->>DB: recordPractice(mode:'practice')
    DB-->>E: logId
    E->>E: index++ (фиксированная очередь)
```

Код: `lib/ui/review/practice_session_engine.dart:52-162`,
`lib/ui/review/practice_session_screen.dart:93-183`,
`lib/domain/review/practice_queue.dart:11-21`.
FSRS и `cards` не меняются; undo удаляет только строку `review_logs` с
`mode='practice'` (`drift_practice_repository.dart:62-74`).

## 6. Тест / Ввод / Верно-Неверно

Все три используют `StudySessionController` и `buildStudyQueue`.

```mermaid
flowchart TD
    A[buildStudyQueue cards now] --> B[ReviewQueue.build — due/new]
    B --> C[future due: due ASC]
    C --> D[StudySessionItem: card + SchedulingCard + writesFsrs]
    D --> E{shouldWriteFsrs?}
    E -->|true| F[Scheduler.review → ReviewRepository.recordReview mode=...]
    E -->|false| G[PracticeRepository.recordPractice mode=...]
    F --> H[_undoStack: _UndoEntry.fsrs]
    G --> I[_undoStack: _UndoEntry.practice]
    H --> J[_wrongCards.add(item.card) при неверном]
    I --> J
    J --> K[index++]
```

Код: `lib/ui/study/study_session_controller.dart:146-283`,
`lib/domain/study/study_queue.dart:13-48`,
`lib/domain/study/study_fsrs_policy.dart:16-30`.
Экраны: `multiple_choice_screen.dart:97-221`, `typing_screen.dart:94-270`,
`true_false_screen.dart:90-224`.

Точки риска:

- `writesFsrs` вычисляется **один раз** в `_initWith` (`:164-179`); при
  `repeatMistakes()` тот же `_initWith` вызывается на **старых** `Card`-снимках
  из `_wrongCards`, поэтому политика FSRS пересчитывается по устаревшему `due`.
- `_wrongCards` хранит `item.card` — снимок до оценки (`:223-225`); повторное
  предъявление идёт от этого снимка, а не от текущего `fsrs_json`/`due` в БД.
- `undo()` снимает `_outcomes` и `_undoStack`, но не `_wrongCards` (`:232-254`).
- `repeatMistakes()` очищает `_outcomes`, `_undoStack`, `_wrongCards`
  (`:153-162`), поэтому исходная точность и исходный undo-стек теряются.

## 7. Подбор пар (Match)

```mermaid
flowchart LR
    A[cardsByDeck] --> B[MatchGame.build: до 6 карточек, tiles shuffle]
    B --> C[MatchScreen state: matched/moves/timer]
    C --> D[MatchBestStore.saveIfBetter]
    C --> E[(app_settings study.match.best JSON v1)]
```

Код: `lib/domain/study/match_game.dart:63-105`,
`lib/ui/study/match_screen.dart:103-248`, `:306-337`;
`lib/data/study/drift_match_best_store.dart:23-67`.
FSRS/`review_logs`/`DailyUsage` не участвуют. `onUndo: () {}` есть в
`ClassicStudyAppBar` (`:328-330`), но `undoEnabled: false`; кнопка не отрисована.
`MatchGame.build` берёт первые подходящие карточки и **не проверяет
`suspended`**.

## 8. Конструктор

```mermaid
flowchart TD
    A[SessionConstructorScreen] --> B[SessionBuilder.select: колоды/теги/типы/состояния]
    B --> C[_baseOrder: scheduled by due, then new by createdAt]
    C --> D[warmup: до 4 review с max stability]
    D --> E{shuffle?}
    E -->|да| F[Fisher–Yates seed]
    E -->|нет| G[как есть]
    F --> H{interleave?}
    G --> H
    H -->|да| I[round-robin по deckId]
    H -->|нет| J[как есть]
    I --> K[limit: cards — первые N; minutes — timeBudget]
    J --> K
    K --> L[SessionPlan]
    L -->|mode classic| M[/session/classic prebuilt]
    L -->|mode feed| N[/session/feed prebuilt]
```

Код: `lib/ui/session/session_constructor_screen.dart:166-279`,
`lib/domain/session/session_builder.dart:56-104`,
`lib/domain/session/session_plan.dart:14-36`.
`SessionConfig` — `lib/domain/session/session_config.dart:141-388`.

Факты:

- Нет параметра «due-фильтр»; все карточки выбранных колод проходят, включая
  будущий `due`.
- `warmup` выбирает `state == review` с максимальной stability **без проверки
  `due`** (`session_builder.dart:73-89`), то есть по определению может выбрать
  будущие карточки.
- `limit cards` режет список; для ленты это означает конечный пул и конечную
  ленту, а не бесконечный цикл.
- `interleave` реально round-robin (`:236-255`), но выполняется один раз над
  `plan.cards`; циклическая лента его не сохраняет.
- `SessionPlan` не несёт seed, признак warmup, interleave или размер пула —
  экрану ленты нечего использовать для циклов.

## 9. Undo

### 9.1. Классика

`ReviewSessionEngine._undoStack` хранит `ReviewUndo` (`review.dart:23-35`);
`undo()` вызывает `reviewRepository.undoReview`, уменьшает индекс и ставит
`revealed: true` (`review_session_engine.dart:216-229`). Это LIFO на
**фиксированной** очереди; полноценного снимка очереди/фазы нет, потому что
очередь не меняется. При завершении сессии app bar скрыт
(`review_session_screen.dart:410-419`), а `canUndo` требует `!isCompleted`
(`:349`), поэтому последнюю оценку после завершения отменить нельзя.

### 9.2. Тренировка

`PracticeSessionEngine._undoLogs` хранит `logId`; undo удаляет строку через
`PracticeRepository` (`practice_session_engine.dart:130-144`). Аналогично
последняя оценка после завершения недоступна (app bar скрыт).

### 9.3. Study

`StudySessionController._undoStack` хранит `_UndoEntry` с `ReviewUndo` **или**
`logId` и `wasCorrect` (`:286-299`). `undo()` вызывает нужный репозиторий и
снимает `_outcomes`; `wasCorrect` нигде не читается. Снимок очереди/`wrongCards`
не восстанавливается.

## 10. Дневные лимиты

```mermaid
flowchart TD
    A[AppSettings: dailyNewLimit/dailyReviewLimit] --> B[RemainingReviewLimits.of]
    C[DriftDailyUsageRepository.usageOnDay] --> D[SQL по review_logs за локальный день]
    D -->|mode <> 'practice'| E[total]
    D -->|actual_days IS NULL| F[new_cards]
    E --> G[DailyReviewUsage]
    F --> G
    G --> B
    B --> H[ReviewQueue.build newLimit/reviewLimit]
```

Код: `lib/data/review/drift_daily_usage_repository.dart:32-54`,
`lib/domain/review/daily_limits.dart:48-106`,
`lib/ui/state/review_limits.dart:17-59`.

Фактическая семантика SQL:

- `mode <> 'practice'` исключает только тренировку;
- `actual_days IS NULL` → «новая»;
- `review_logs`, записанные `StudySessionController` через
  `PracticeRepository` с `mode='test'/'typing'/'true_false'`, имеют
  `scheduled_days = NULL`, `actual_days = NULL` и **попадают** в расход дня как
  новые карточки, хотя FSRS не менялся;
- реальные FSRS-события всегда имеют `scheduled_days != NULL`
  (`drift_review_repository.dart:70-90`), поэтому надёжный признак без миграции
  существует.

## 11. Статистика

```mermaid
flowchart LR
    A[(review_logs за 365 дней)] --> B[ReviewSample: cardId/rating/reviewedAt]
    B --> C[StatisticsCalculator.build]
    C --> D[heatmap/week]
    C --> E[retention 30]
    C --> F[weak topics по тегам]
    G[(cards.due/tags)] --> C
```

Код: `lib/data/statistics/drift_statistics_repository.dart:48-97`,
`lib/domain/statistics/statistics.dart:176-275`.
Репозиторий читает **все** строки `review_logs` без фильтра `mode`; поля
`mode`/`scheduled_days`/`actual_days` в `ReviewSample` не передаются. Поэтому
practice/test/typing/true_false (и исторические `feed`) входят в удержание,
heatmap, недельный прогресс и слабые темы наравне с FSRS-повторами; повтор
ошибок добавляет ещё строки и дублирует вклад карточки.

## 12. Данные: `review_logs`

`lib/data/db/tables.dart:126-156`: `rating`, `reviewed_at`, `mode`,
`recognition_flag`, `scheduled_days`, `actual_days`, `elapsed_ms`.

- `DriftReviewRepository`: `scheduled_days = (outcome.due − reviewedAt)` всегда
  число; `actual_days = reviewedAt − previous.lastReview` или `NULL`.
- `DriftPracticeRepository`: оба поля `NULL`; `mode` — переданный
  (`practice`/`test`/`typing`/`true_false`).

Схема БД (`schemaVersion = 4`) не менялась; отдельного поля «FSRS-событие» нет,
но `scheduled_days IS NOT NULL` уже является точным признаком.

## 13. Где нарушаются контракты (сводка для отчёта)

| Контракт | Где нарушается |
|---|---|
| Classic не пишет FSRS для будущего `due` | `SessionBuilder` не фильтрует due; `ReviewSessionEngine` prebuilt пишет всё |
| Feed не пишет FSRS | движок чист; но `StudyMode.canWriteFsrs(feed) == true` |
| Practice не пишет FSRS | движок чист; repeat-mistakes в Study может писать FSRS |
| Test/Typing/TrueFalse FSRS только для due | политика верна на первом проходе; на повторе ошибок — устаревший снимок |
| Дневной лимит = реальные FSRS-события | SQL исключает только `practice`; test/typing/true_false practice-строки считаются |
| Undo восстанавливает состояние | Study undo не восстанавливает `wrongCards`/результаты; Classic undo недоступен после завершения |
| Статистика не дублирует retry | все `review_logs` без фильтра |
| Feed бесконечен | конечный `items` и `itemCount = total + 1` |
| Конструктор = план = движок | classic-план включает будущий due; feed-план не несёт циклов/seed/warmup |
