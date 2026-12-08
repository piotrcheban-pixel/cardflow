# CROSS_MODE_CONTRACT_MATRIX — единая матрица контрактов режимов CardFlow

**Срез:** рабочее дерево на ветке `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098`,
без коммитов/push. Дата: 2026-12-06, Europe/Moscow.
**Тип документа:** только результаты аудита; production-код, тесты и существующие
документы не изменялись.

Матрица построена по фактическому коду и существующим тестам, а не по названиям
режимов. Ссылки — на файлы рабочего дерева.

---

## 1. Режимы: кто что пишет

Обозначения: `+` — да, `−` — нет, `—` — не применимо. «FSRS» = `Scheduler.review`
+ `ReviewRepository.recordReview` + обновление `cards`. «Тренировка» = запись
`review_logs` через `PracticeRepository` (`scheduled_days = NULL`,
`actual_days = NULL`).

| Режим / фаза | Основной движок | Scheduler | ReviewRepository (`review_logs` + `cards`) | PracticeRepository (`review_logs`) | FSRS меняется | Дневной FSRS-лимит расходуется | FSRS-статистика | Общая активность |
|---|---|---|---|---|---|---|---|---|
| Classic — основной проход | `ReviewSessionEngine` | + для new/due | + `mode=classic` | − | + | + | + | + |
| Classic — повтор Learning/Relearning | `ReviewSessionEngine` | + на каждом шаге | + `mode=classic` | − | + | + (каждый шаг — повторная запись) | + (каждый шаг — событие) | + |
| Classic — ожидание/refresh/автопереход | `ReviewSessionEngine` | − | − | − | − | − | − | − |
| Classic — Time Up / досрочное завершение | экран | − | − | − | − | − | − | − |
| Feed | `FeedSessionEngine` | − | − | − | − | − | − | − |
| Practice | `PracticeSessionEngine` | − | − | + `mode=practice` | − | − | − | + |
| Test/Typing/TrueFalse — initial, new/due | `StudySessionController` | + | + `mode=test/typing/true_false` | − | + | + | + | + |
| Test/Typing/TrueFalse — initial, future `due` | `StudySessionController` | − | − | + `mode=test/typing/true_false` | − | − | − | + |
| Test/Typing/TrueFalse — Retry (любая карточка) | `StudySessionController` | − | − | + `mode=practice` | − | − | − | + |
| Match | `MatchGame` + `MatchScreen` | − | − | − | − | − | − | − (только `app_settings`) |
| Constructor (как сессия) | `SessionBuilder` | − | − | − | − | − | − | − |

Источники: `lib/ui/review/review_session_engine.dart:288-342`,
`lib/ui/review/practice_session_engine.dart:107-144`,
`lib/ui/study/study_session_controller.dart:281-342`,
`lib/ui/review/feed_session_engine.dart:168-281`,
`lib/domain/study/match_game.dart:79-180`,
`lib/domain/session/session_builder.dart:62-225`.
Единственные вызовы `Scheduler.review` — `ReviewSessionEngine.rate` и
`StudySessionController.answer`; единственные writers `review_logs` —
`DriftReviewRepository` и `DriftPracticeRepository` (проверено рекурсивным
поиском по `lib/`, §2). В `FeedSessionEngine` и `MatchScreen` импортов
`Scheduler`/`ReviewRepository`/`PracticeRepository` нет.

### 1.1. Разделение Study: initial / training / retry

| Путь | Условие | `writesFsrs` | Запись | `mode` записи | `scheduled_days` | `actual_days` |
|---|---|---|---|---|---|---|
| Initial, FSRS | `phase=initial` и `shouldWriteFsrs(...)` | `true` | `ReviewRepository` | `mode.wireName` | число | `NULL` для первой оценки, число далее |
| Initial, тренировка | `phase=initial`, `due` в будущем (или режим без FSRS) | `false` | `PracticeRepository` | `mode.wireName` | `NULL` | `NULL` |
| Retry | `phase=retry` — литерально `false` | `false` | `PracticeRepository` | `practice` | `NULL` | `NULL` |

Код: `lib/ui/study/study_session_controller.dart:385-403` (фиксация `writesFsrs`
при создании раунда), `:295-333` (выбор репозитория), `:312-314` (mode Retry).
Политика: `lib/domain/study/study_fsrs_policy.dart:16-30`,
`lib/domain/study/study_mode.dart:50-61`.

### 1.2. Критерий FSRS-события

Единый критерий без миграции: `review_logs.scheduled_days IS NOT NULL`.

- `DriftReviewRepository.recordReview` всегда пишет число
  (`lib/data/review/drift_review_repository.dart:70-90`);
- `DriftPracticeRepository.recordPractice` всегда пишет `NULL`
  (`lib/data/review/drift_practice_repository.dart:42-57`);
- `mode` — не классификатор: `test/typing/true_false` пишут оба вида,
  исторический `feed` — настоящие FSRS-события.
- Потребители: `DriftDailyUsageRepository` (`:43-65`) и
  `ReviewSample.isFsrsEvent` (`lib/domain/statistics/statistics.dart:41-46`,
  фильтр в `StatisticsCalculator.build`, `:233-262`).

---

## 2. Карта записи в БД

### 2.1. `review_logs`

| Writer / метод | Источник вызова | Условие | Режимы | Поля | Тип события | Отмена | Статистика | Лимиты |
|---|---|---|---|---|---|---|---|---|
| `DriftReviewRepository.recordReview` (`drift_review_repository.dart:32-96`) | `ReviewSessionEngine.rate` (`review_session_engine.dart:317-324`); `StudySessionController.answer` (`study_session_controller.dart:299-306`) | карточка new/due (Classic — всегда после фильтра `isDueForStudy`) | classic; test/typing/true_false (initial) | `id`, `card_id`, `rating`, `reviewed_at` (UTC ms), `mode`, `recognition_flag=0`, `scheduled_days`=число, `actual_days`=NULL/число, `elapsed_ms` | настоящее FSRS-событие; транзакция `INSERT log` + `UPDATE cards` | `ReviewRepository.undoReview(ReviewUndo)` — удалить по `logId` + восстановить `previousCard` | retention, weak topics, активность; дневные лимиты | расходует |
| `DriftPracticeRepository.recordPractice` (`drift_practice_repository.dart:27-60`) | `PracticeSessionEngine.rate` (`practice_session_engine.dart:114-119`); `StudySessionController.answer` (`study_session_controller.dart:315-321`) | Practice — любая карточка; Study — future-due или Retry | practice; test/typing/true_false (training); practice (Retry) | `id`, `card_id`, `rating`, `reviewed_at`, `mode`, `scheduled_days=NULL`, `actual_days=NULL`, `elapsed_ms` | тренировочная попытка; транзакция только вставки (после проверки существования карточки) | `PracticeRepository.undoPractice(logId, mode)` — удалить по точному `id` + `mode` | только активность; FSRS-метрики не видят | не расходует |
| `DriftReviewRepository.undoReview` | движки при Undo | — | — | DELETE `logId` + restore card snapshot | компенсация | — | событие исчезает из всех агрегатов | расход дня уменьшается |
| `DriftPracticeRepository.undoPractice` | движки при Undo | — | — | DELETE по `id` и `mode` | компенсация | — | активность уменьшается | не влияет |

Других вставок в `review_logs` в `lib/` нет (поиск по `into(reviewLogs)`,
`ReviewLogsCompanion`, `recordReview(`, `recordPractice(`). Match и Feed не пишут
журнал; `practice_logs` не используется (ADR-025).

### 2.2. `cards`

| Writer | Условие | Что меняет | Отмена |
|---|---|---|---|
| `DriftReviewRepository.recordReview` | каждая FSRS-оценка | `state`, `fsrs_json`, `due`, `updated_at` (через `CardSchedulingMapper.applyOutcome`) | `undoReview` восстанавливает полный снимок `previousCard` |
| `DriftCardRepository.createCards/update/setSuspended/...`, `DriftGenerationCardStore` | вне сессий (создание/редактирование/импорт) | поля карточки | не относятся к Undo сессии |

Practice, Feed, Match `cards` не меняют.

### 2.3. `app_settings` и прочие таблицы

| Writer | Ключ / таблица | Когда | Undo |
|---|---|---|---|
| `DriftMatchBestStore.saveIfBetter` (`drift_match_best_store.dart:30-45`) | `app_settings.study.match.best`, JSON v1 `{"version":1,"decks":{...}}` | завершение Match, только строго лучшее время (`<=` не перезаписывает) | нет (рекорд — самостоятельный результат; кнопки Undo в Match нет) |
| `DriftAppSettingsStore` | `app.settings` | настройки приложения | вне сессий |
| `DriftSessionPresetRepository` | `session_presets` | сохранение пресета конструктора | удаление пресета отдельным действием |
| Генерация | `generation_*`, `knowledge_maps`, `card_drafts` | вне сессий | — |

Схема БД не менялась: `schemaVersion = 4`, миграций нет
(`lib/data/db/app_database.dart:53-72`).

---

## 3. Undo: три независимые группы

| Группа | Где | Что отменяет | Токен | Восстановление | Доступность на completion |
|---|---|---|---|---|---|
| Classic | `ReviewSessionEngine.undo` (`review_session_engine.dart:402-431`) | последнюю FSRS-запись | `ReviewUndo(logId, previousCard)` | `_index`, `_repeats`, `_nextSequence`, `_repeatSteps`, `_shownAt` из `_Snapshot`; `revealed=true`; сначала транзакция БД | да, если завершение после последней оценки; Time Up и досрочный выход — нет |
| Practice | `PracticeSessionEngine.undo` (`practice_session_engine.dart:130-144`) | последнюю тренировочную строку | `logId` (+ `mode='practice'`) | `index-1`, `revealed=true`; `cards`/FSRS не трогаются | да, если `undoCount > 0` |
| Study | `StudySessionController.undo` (`study_session_controller.dart:349-382`) | последний ответ активного раунда; при пустом Retry — ответ initial (LIFO через раунды) | `_UndoEntry`: `ReviewUndo` / `logId`+фактический `mode` / `silent` | удаление последнего `outcome`, отбрасывание пустых поздних раундов; результаты выводятся из outcomes | UI итогов Study не показывает Undo (SM-013 не распространялся на Study) |

Общие инварианты для всех трёх: сначала успешная компенсация в БД, затем
изменение памяти; ошибка БД не оставляет частичного состояния; LIFO; удаление
строго последней записи (не по `cardId`).

---

## 4. Suspended: точка фильтрации по компонентам

| Компонент | Исключает suspended | Точка фильтрации |
|---|---|---|
| Classic из колоды | + | `ReviewQueue.build` (`review_queue.dart:33-39`); дополнительно движок фильтрует только `isDueForStudy` |
| Classic из конструктора | + | `SessionBuilder._matches` (`session_builder.dart:237-247`) |
| Classic `prebuilt` (любой план) | **−** | `ReviewSessionEngine.start` фильтрует только `isDueForStudy` (`review_session_engine.dart:254-261`); полагается на источник плана. Пользовательских путей со suspended нет (конструктор/`GlobalReviewPlanner` фильтруют) |
| Feed из колоды | + | `FeedSessionEngine.buildBrowseQueue` (`feed_session_engine.dart:193-203`) |
| Feed `prebuilt` | + | `FeedSessionEngine.start` фильтрует suspended (`:170-175`) |
| Practice | + | `PracticeQueue.build` (`practice_queue.dart`) |
| Test (карточки очереди) | + | `buildStudyQueue` (`study_queue.dart:13-21`) |
| Typing (карточки очереди) | + | `buildStudyQueue` |
| TrueFalse (карточки очереди) | + | `buildStudyQueue` |
| Test/TrueFalse **дистракторы/альтернативы** | **−** | `DistractorGenerator.buildQuestion(card, cards)` и `buildTrueFalseQuestions(cards: cards)` получают полный список колоды (`multiple_choice_screen.dart:104-116`, `true_false_screen.dart:95-105`); suspended-карточка может стать вариантом ответа/утверждением |
| Test/Typing/TrueFalse **счётчик доступности** | **−** | `DeckModeAvailability.fromCards` (`deck_modes_sheet.dart:56-74`) считает `testCount`, `typingCount`, `trueFalseCount` без фильтра suspended |
| Match (игровое поле) | + | `isMatchEligible` (`match_game.dart:25-30`), используется `MatchGame.build` |
| Match (счётчик листа режимов) | + | тот же `isMatchEligible` в `DeckModeAvailability.matchableCount` (`deck_modes_sheet.dart:69`) |
| Constructor (оба режима) | + | `SessionBuilder._matches` |
| Global review | + | `ReviewQueue.build` |

**Вывод:** основной контракт «suspended не становится учебной карточкой»
соблюдён во всех режимах. Два производных места Study-режимов его не соблюдают:
счётчики доступности и содержимое дистракторов/альтернатив. Это зафиксировано
как находка F-01 в `FINAL_INTEGRATION_AUDIT.md`.

---

## 5. Конструктор: семантика параметров по режимам

| Параметр | Classic | Feed | Practice | Study Modes | Комментарий |
|---|---|---|---|---|---|
| N cards | число карточек очереди (`limit cards`) | **размер пула** (`_feedPool`), не длина ленты | недоступен (запуск только из колоды) | недоступен | UI-подписи для Feed: «Размер пула» / «N карточек в пуле» |
| Time Budget | `timeBudget` плана; `Timer` экрана | `timeBudget` плана; один `Timer` на всю ленту, не сбрасывается циклами | недоступен | недоступен | в конструкторе минуты не режут пул/очередь |
| Shuffle | Fisher–Yates по seed (production — `now.microsecondsSinceEpoch`) | игнорируется; UI-переключатель скрыт, объяснён | — | — | для Feed каждый цикл перемешивается всегда |
| Warmup | до 4 `review`-карточек с наибольшей stability **среди доступных** (due/new) | до 4 `review`-карточек; входят в пул первыми; действует только в цикле 0 | — | — | для Classic due-фильтр стоит до warmup (SM-001) |
| Interleave | round-robin после shuffle, один раз | round-robin по колодам **в каждом цикле** (`ShuffleBag`) | — | — | внутри колоды порядок перемешивается |
| Filters (tags/types/states/leeches) | + | + | — | — | OR-семантика; `leeches` считает `rating=1` по всем mode |
| Suspended / buried | исключены | исключены | — | — | см. §4; Feed из колоды не учитывает `buried` (поле сейчас не заполняется) |
| Prebuilt | план принимается, движок **перепроверяет** `isDueForStudy` | план = пул; движок фильтрует suspended и применяет seed/warmup/interleave | — | — | `SessionPlan` несёт `origin`, `timeBudget`, `mode`, `feedSeed`, `feedWarmupIds`, `feedInterleave` |
| Seed | не хранится в плане конструктора (production — время); тесты передают `seed` в builder | `SessionPlan.feedSeed`; в production конструктор seed не задаёт → случайный seed сессии | — | — | детерминизм Feed-тестов — через builder/engine |

Код: `lib/domain/session/session_builder.dart:62-225`,
`lib/domain/session/session_plan.dart:27-77`,
`lib/ui/session/session_constructor_screen.dart:165-278`, `:556-680`,
`lib/domain/feed/shuffle_bag.dart:130-264`.

---

## 6. Завершение и lifecycle

| Режим | Completion | Undo на completion | Таймеры | Lifecycle |
|---|---|---|---|---|
| Classic Complete | `ClassicCompletion` (основной проход + `repeatCount`) | да, если последняя оценка отменяема (`!timeExpired && !finishedEarly && undoCount>0`) | `_budgetTimer` (Time Budget), `_waitTimer` (точный due), `_countdownTimer` 1 с, `_flipTimer` | `WidgetsBindingObserver`: на `resumed` — `engine.refresh()` + пересинхронизация таймеров |
| Classic Time Up | `ClassicTimeUpCompletion` (rated/total, repeatCount) | нет | budget сработал; wait/countdown сняты | — |
| Classic досрочный выход из ожидания | `ClassicCompletion` по флагу `_finishedEarly` | нет | wait/countdown/budget сняты | — |
| Practice Complete | `PracticeCompletion` | да, если `undoCount>0` | только `_flipTimer` | нет observer (таймеров сессии нет) |
| Feed | только Time Up (`FeedTimeUpCompletion`); иного конца нет | нет | `_budgetTimer`, `_wheelReset` | нет observer; таймер экрана |
| Match | собственный completion (время/рекорд) | нет | `_ticker` 100 мс, `_mismatchTimer` 450 мс; `Stopwatch` | observer не нужен: часы монотонные, отображение догоняет на тике |
| Study Modes | `StudyResultsView` (активный проход) | нет (SM-013 не распространялся) | нет таймеров | нет |

Известная особенность (SM-013): если бюджет минут истёк, пока открыт
completion Classic, `_budgetTimer` возвращается без `_timeExpired`, а Undo не
перезапускает таймер — сессия продолжается без ограничения по времени
(`review_session_screen.dart:278-293`, `:347-377`). Классифицировано как F-02.

---

## 7. Где контракт подтверждён тестами

| Контракт | Тесты |
|---|---|
| FSRS-политика `StudyMode` | `test/unit/domain/study/study_queue_test.dart` |
| SM-001 Classic eligibility (builder + engine + integration + widget) | `session_builder_test`, `review_session_engine_test`, `session_constructor_flow_test`, `session_constructor_screen_test`, `review_session_screen_test` |
| SM-002 Retry без Scheduler | `study_retry_undo_test`, `study_retry_undo_flow_test`, `daily_limits_flow_test` |
| SM-003 лимиты по `scheduled_days` | `daily_usage_repository_test`, `daily_limits_flow_test` |
| SM-004/005 wrongCards/initialResult | `study_retry_undo_test`, `study_retry_undo_flow_test` |
| SM-006 статистика | `statistics_calculator_test`, `drift_statistics_repository_test`, `statistics_flow_test`, `statistics_screen_test` |
| SM-007 dynamic Classic | `review_session_learning_queue_test`, `review_session_engine_test`, `review_session_screen_test`, `review_session_flow_test` |
| SM-008/009/010 Feed | `shuffle_bag_test`, `feed_session_engine_test`, `feed_session_screen_test`, `session_builder_test`, `feed_session_flow_test`, `session_constructor_flow_test` |
| SM-012 Match | `match_game_pairs_test`, `deck_mode_availability_test`, `match_session_contract_test`, `deck_modes_match_suspended_test`, `match_session_flow_test` |
| SM-013 Undo completion | `review_session_engine_test`, `practice_session_engine_test`, `review_session_screen_test`, `practice_session_screen_test`, `session_completion_view_test`, `session_undo_after_completion_flow_test` |

Полная картина пробелов — `TEST_COVERAGE_REVIEW.md`.
