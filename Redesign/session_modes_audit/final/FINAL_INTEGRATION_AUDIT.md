# FINAL_INTEGRATION_AUDIT — сквозной аудит CardFlow после восьми этапов

**Проект:** CardFlow (Flutter/Drift/FSRS).
**Срез:** ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(`c00a46b`), рабочее дерево с незакоммиченными изменениями REDESIGN и восьми
этапов SM-001…SM-013. **Дата:** 2026-12-06, Europe/Moscow.
**Режим:** только чтение кода/документов, запуск существующих тестов и
анализатора, создание пяти документов в `Redesign/session_modes_audit/final/`.
Production-код, тесты, `SPEC.md`, `AGENTS.md`, ADR, `journal/STATE.md` и
конфигурация **не изменялись**. Коммиты, `git add`, push, reset/clean/stash не
выполнялись.

---

## 1. Итоговая оценка

**READY WITH LIMITATIONS.**

- Все 13 находок исходного аудита (SM-001…SM-013) в актуальном коде и
  существующих тестах **подтверждены закрытыми**: FSRS-eligibility Classic,
  Retry без Scheduler, дневные лимиты по FSRS-событиям, wrongCards/исходные
  результаты Study, статистика FSRS vs активность, динамическая очередь
  Learning/Relearning, бесконечная лента/посещения/пул, suspended в Match, Undo
  после completion.
- Подтверждённых дефектов уровня BLOCKER/CRITICAL **нет**; путь порчи данных не
  найден. Все записи `review_logs`/`cards` идут через две транзакционные
  реализации; Undo удаляет точную запись; Feed/Match не имеют доступа к FSRS.
- Остаются **3 подтверждённых небольших дефекта** (F-01…F-03), **8
  архитектурных рисков/наблюдений** + **1 UI-гипотеза** (F-14), **2
  продуктовых вопроса** (плюс 1 пограничный), **21 расхождение документации**
  и **18 пробелов тестового покрытия**. Полный список — §9 и
  `FINAL_REMEDIATION_PLAN.md`.
- Главные остаточные риски: (1) suspended не фильтруется в производных данных
  Study-режимов; (2) Time Budget не перезапускается после Undo из completion;
  (3) документация (`ADR-008/018/019/025/044`, `AGENTS.md`, `STATE.md`,
  `KNOWN_LIMITATIONS`) отстаёт от кода; (4) UI после Retry показывает только
  активный проход; (5) тестовая база сильна, но не покрывает эти точки.

Система **пригодна к сопровождению и дальнейшему развитию**, но не может
считаться «безоговорочно готовой» без закрытия F-01/F-02, решения по F-03/F-09 и
актуализации постоянных документов.

---

## 2. Git и сохранность изменений

### 2.1. Состояние до аудита

| Параметр | Значение |
|---|---|
| Ветка | `main` |
| HEAD | `c00a46bfd1d04c0acf02c38fde4c18b153545098` |
| `git status --short` | **493 строки**: 109 `M`, 384 `??` (в т.ч. `?? Redesign/`), 0 staged |
| Удалённые/переименованные | 0 |
| Staged | 0 |
| Коммиты/push | нет |
| `Redesign/session_modes_audit/final/` | отсутствовал (создан этим аудитом) |

Совпадает с ориентирами задания (493 porcelain-строки, staged нет). Полный
список не дублируется: он получается командой `git status --short`; состав
(109/384/0) зафиксирован.

### 2.2. Состояние после аудита

Проверено после создания документов:

| Параметр | До | После |
|---|---|---|
| `git status --short` | 493 (109 `M`, 384 `??`) | **493** (109 `M`, 384 `??`) |
| Staged | 0 | **0** |
| Коммиты/push | нет | **нет** |
| Новые файлы | — | только 5 документов в `Redesign/session_modes_audit/final/` |
| Изменения `lib/`, `test/`, `SPEC.md`, ADR, `AGENTS.md`, `journal/STATE.md` | — | **отсутствуют** |

`Redesign/` уже был untracked-каталогом, поэтому новые документы внутри него не
изменили porcelain-счётчик; строка `?? Redesign/` осталась одна. Ни один
source/test-файл не редактировался; форматирование, кодогенерация и миграции не
запускались.

---

## 3. Что проверено и какими командами

| Проверка | Команда | Результат |
|---|---|---|
| Целевой набор области аудита (45 файлов) | `fvm flutter test --no-pub <45 файлов>` | **624 passed, 0 failed, exit 0**, 2:50 |
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **4653 passed, 1 skipped, 0 failed**, exit 0, 10:17 |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!**, exit 0, 1:48 (105.8 s) |
| Окружение | `fvm --version`, `fvm flutter --version` | FVM 4.3.2, Flutter 3.47.9, Dart 3.13.7 |

Golden/live исключены штатными тегами (как в baseline). Форматирование,
кодогенерация, сборки и миграции не запускались. Ошибок окружения нет.

---

## 4. Подтверждённая архитектура и единый FSRS-контракт

Единая карта — `CROSS_MODE_CONTRACT_MATRIX.md`. Кратко:

- **Точки записи FSRS:** `ReviewSessionEngine.rate` (Classic) и
  `StudySessionController.answer` (Test/Typing/TrueFalse), обе через
  `Scheduler.review` + `ReviewRepository.recordReview`.
- **Точки тренировочной записи:** `PracticeSessionEngine.rate` и
  `StudySessionController.answer` (future-due/Retry) через
  `PracticeRepository.recordPractice`.
- **Feed и Match не содержат** `Scheduler`/`ReviewRepository`/`PracticeRepository`
  (компиляционная гарантия; integration-тесты на реальной БД).
- **Undo:** три независимые группы — Classic (`ReviewUndo`), Practice (`logId`),
  Study (`ReviewUndo`/`logId`+mode); все сначала компенсируют БД, затем память.
- **Критерий FSRS-события:** `review_logs.scheduled_days IS NOT NULL` — один для
  лимитов и статистики; `mode` не классификатор.
- **Suspended:** основной контракт соблюдён во всех режимах; исключение —
  производные данные Study (F-01, §9).

### 4.1. Политика `StudyMode`

`canWriteFsrs`: classic/test/typing/trueFalse = true; feed/practice/constructor/
match = false. `writesReviewLog`: classic/practice/test/typing/trueFalse = true;
feed/constructor/match = false (`lib/domain/study/study_mode.dart:50-61`).
Проверены все call sites: политика применяется в `StudySessionController`
(`shouldWriteFsrs` + `mode.writesReviewLog`); Feed/Match контроллер не создают.

### 4.2. Future-due eligibility (SM-001)

- `SessionBuilder._matches` для Classic: `isDueForStudy` до warmup/shuffle/
  interleave/limit (`session_builder.dart:248-254`); warmup для Classic
  выбирает только доступные due (`:106-113`, после `select`).
- `ReviewSessionEngine.start` одинаково фильтрует `isDueForStudy` для prebuilt и
  обычной очереди (`review_session_engine.dart:254-261`); в `rate` — debug-assert.
- `due == now` доступен (`study_fsrs_policy.dart:16-20`, `!due.isAfter(now)`).
- Feed не фильтрует due (`feed_session_engine.dart:193-203`), Practice не
  использует Scheduler, Study future-due — тренировка.
- Границы проверены тестами (`due == now`, `+1 µs`, new, learning/relearning,
  future review; `session_builder_test`, `review_session_engine_test`,
  `session_constructor_flow_test`, `review_session_screen_test`).

---

## 5. Сквозные сценарии (сводка)

### Сценарий 1. Одна карточка в Classic → Feed → Practice → Match

**Результат: PASS.**

1. FSRS-повтор в Classic пишет `review_logs(mode=classic, scheduled_days=число)`
   и транзакционно меняет `cards` (`drift_review_repository.dart:32-96`).
2. Feed не имеет ни Scheduler, ни журнала (`feed_session_engine.dart` — нет
   импортов/полей); reveal/свайп/смена цикла не пишут (`test/integration/
   feed_session_flow_test.dart`).
3. Practice пишет только `mode=practice` с NULL-полями; `cards` не меняет
   (`drift_practice_repository.dart`, `practice_session_engine.dart`).
4. Match не создаёт ни FSRS-, ни тренировочных строк; меняет только
   `app_settings.study.match.best` (`drift_match_best_store.dart`,
   `match_session_flow_test`).
**Следствие:** расписание меняется только в п.1; статистика/лимиты видят
событие только п.1; активность видит п.1 и п.3.

### Сценарий 2. Test/Typing/TrueFalse → Retry → Undo → завершение

**Результат: PASS по данным; UX-ограничение F-03.**

- Initial new/due → `Scheduler.review` + FSRS-строка `mode` режима
  (`study_session_controller.dart:295-307`).
- Неверный ответ → карточка в выводимом `wrongCards`; Retry создаёт новый раунд
  с `writesFsrs=false` литерально (`:397-400`), Scheduler не вызывается
  (CountingScheduler в `study_retry_undo_test`: 0 вызовов; integration).
- Retry пишет `PracticeRepository` c `mode=practice`, `scheduled_days=NULL`;
  дневной лимит не растёт; FSRS-статистика не получает повторный вклад.
- `initialResult` не пересчитывается Retry; `wrongCards` — из outcomes
  активного раунда; Undo удаляет точную практическую запись.
- Исходная точность сохраняется в данных, но **UI показывает только активный
  проход** (после Retry — точность Retry); Undo в пустом Retry молча откатывает
  ответ initial (F-03).

### Сценарий 3. Classic Learning/Relearning с фоном

**Результат: PASS; известная особенность F-02 не в этом сценарии.**

- Основной проход неизменяем; решение о повторе — по `outcome.state`
  (`review_session_engine.dart:349-399`), не по кнопке.
- Ожидание: один точный `Timer` на ближайший due + секундный countdown
  (`review_session_screen.dart:395-433`); `due == now` доступен
  (`review_session_engine.dart:500-504`).
- Lifecycle `resumed` → `engine.refresh()` + пересинхронизация таймеров
  (`:379-388`); refresh идемпотентен (`:439-442`).
- Undo восстанавливает `_index`, `_repeats`, `_nextSequence`, `_repeatSteps`,
  `_shownAt`; повторная оценка получает актуальный `SchedulingCard` (тесты
  `review_session_learning_queue_test`, `review_session_flow_test`).
- Каждый шаг — отдельная FSRS-запись; ожидание/refresh/auto не пишут.
- Переход в Review удаляет ожидающий элемент; несколько шагов — не более одного
  элемента на карточку.

### Сценарий 4. Completion Undo (Classic и Practice)

**Результат: PASS; F-02 — отдельно.**

- Classic: `canUndoCompletion = state.isCompleted && !timeExpired &&
  !finishedEarly && undoCount>0` (`review_session_screen.dart:659-685`);
  используется тот же `_undo`/`engine.undo`; после успеха `_sessionElapsed=null`,
  `_completionHapticPlayed=false`, история оценок корректируется
  (`:347-377`).
- Practice: `onUndo: state.undoCount>0 ? _undo : null` (`practice_session_screen.
  dart:349-362`); удаляется только последняя practice-строка; `cards`/FSRS не
  меняются.
- Time Up и досрочный выход Undo не получают (widget-тесты).
- Ошибка БД оставляет completion и состояние (fake gate + Drift-тесты).
- Повторная оценка создаёт одну новую запись и новую сводку.
- **F-02:** если бюджет истёк, пока completion открыт, таймер уже вернулся из-за
  `isCompleted`; после Undo сессия продолжается без ограничения по времени.

### Сценарий 5. Feed через несколько циклов + warmup + interleave

**Результат: PASS.**

- `ShuffleBag`: каждый цикл — перестановка пула; ленивая генерация; граница без
  повтора при пуле > 1; пул 1 повторяется; seed детерминирует; порядок запросов
  не влияет (`shuffle_bag_test`, `feed_session_engine_test`).
- Посещение — `index`; reveal принадлежит посещению; возврат назад
  восстанавливает; rebuild не сбрасывает (`feed_session_engine_test`,
  `feed_session_screen_test`).
- `PageView.builder` без `itemCount`; page keys — `feed-card-visit-N`.
- Warmup — только цикл 0; interleave — каждый цикл; Time Budget — один `Timer`
  на сессию, не сбрасывается циклами (`feed_session_screen_test`).
- Нет FSRS/журнала/лимитов; интеграционный тест на реальной БД.
- Память: O(посещений / размер пула) целых индексов + `Set<int>` раскрытых;
  копий `Card` нет; для 10k посещений/пул 20 — сотни КБ (оценка, не измерение).
  Медиа читаются на весь пул один раз (F-13).

### Сценарий 6. Suspended и фильтры

**Результат: PARTIAL — F-01.**

- Classic (колода/конструктор), Feed (колода/prebuilt), Practice, Match,
  GlobalReview фильтруют suspended; Match-счётчик использует тот же предикат.
- Очередь Test/Typing/TrueFalse фильтруется `buildStudyQueue`.
- **Но:** счётчики доступности Test/Typing/TrueFalse в листе режимов и
  дистракторы/TrueFalse-альтернативы строятся по полному списку колоды —
  suspended может быть посчитан доступным или попасть в варианты ответа.
  Сценарий: колода, где все подходящие карточки приостановлены → лист режимов
  активен, сессия пуста; или активная карточка получает ответ suspended-карточки
  как дистрактор (F-01).

### Сценарий 7. Смешанная история статистики

**Результат: PASS по контрактам SM-003/SM-006.**

- FSRS-события Classic/Test/Typing/TrueFalse и исторический Feed учитываются в
  retention/weak topics; Practice/Retry/future-due-тренировки — нет
  (`statistics.dart:233-262`, Drift/integration тесты).
- Общая активность (heatmap/week/totalReviewsYear) учитывает все записи,
  включая тренировки — ADR-025 сохранён.
- Дневной расход — только `scheduled_days IS NOT NULL`; Undo уменьшает расход.
- Learning/Relearning — каждое событие отдельно.
- JOIN между `review_logs` и `cards` отсутствует; дублирования нет.
- Продуктовые вопросы: Learning-шаги новой карточки дают 1 new + N repeats для
  лимита (F-09); leech-счётчик учитывает тренировки, weak topics — нет (F-11).

---

## 6. Дневные лимиты и статистика: единый контракт

| Показатель | Источник | Критерий | Кто учитывается | Кто исключён |
|---|---|---|---|---|
| `DailyReviewUsage.total` | `COUNT(*)` | `scheduled_days IS NOT NULL` | FSRS-события всех режимов, включая исторический Feed | Practice, Retry, future-due Study |
| `newCards` | `SUM(actual_days IS NULL)` | то же | первая FSRS-оценка карточки | последующие Learning/Relearning шаги (repeat) |
| `repeats` | `total - newCards` | то же | Learning/Relearning шаги, повторные FSRS | тренировки |
| `reviews30`/`remembered30`/`retention30` | сэмплы с `isFsrsEvent` | `scheduled_days != null` | FSRS-события всех режимов | Practice/Retry/тренировки |
| `weakTopics` | то же + `cards.tags_json` | `isFsrsEvent` | FSRS-события | Practice/Retry/тренировки; JOIN отсутствует |
| `heatmap`/`week`/`totalReviewsYear` | все `review_logs` окна | без фильтра | вся учебная активность (ADR-025) | только вне окна |
| `forecast` | `cards.due` | `state != new`, `!suspended`, `due <= +6 дней` | расписание | журнал не участвует |

Согласованность: для одного набора событий число FSRS-строк = расход дня =
знаменатель retention; число тренировочных строк добавляется только в
активность. Это подтверждено unit/Drift/integration тестами. **F-09** —
единственная семантическая неоднозначность: Learning-шаги новой карточки
считаются повторными оценками для лимита (фактическая формула), что может быть
продуктовым решением, а не ошибкой.

---

## 7. Classic, Study, Feed, Match, Practice, конструктор: результаты

| Область | Результат | Комментарий |
|---|---|---|
| Classic: очередь/лимиты/порядок | PASS | `ReviewQueue`, tests; suspended/buried исключены |
| Classic: prebuilt | PASS | future-due отбрасывается; suspended не перепроверяется (F-07) |
| Classic: Learning/Relearning | PASS | динамическая очередь, waiting, auto, lifecycle, undo snapshots |
| Classic: Time Budget | PASS с F-02 | таймер завершает сессию и ожидание; caveat после Undo |
| Classic: Undo/completion | PASS | точная запись, LIFO, ошибка БД атомарна |
| Study: initial FSRS/тренировка | PASS | политика `StudyFsrsPolicy`, mode записи |
| Study: Retry | PASS (данные) | Scheduler 0, practice mode, лимит не растёт; UI F-03 |
| Study: Undo | PASS | типизированный LIFO, cross-phase поведение — UX-риск |
| Feed: бесконечность/циклы | PASS | ShuffleBag, visit state, no completion after cycle |
| Feed: FSRS-независимость | PASS | compile-level + integration |
| Feed: конструктор | PASS | N = пул, warmup cycle 0, interleave каждый, время на сессию |
| Match: suspended | PASS | `isMatchEligible` + тот же predicate в счётчике |
| Match: рекорд/таймер | PASS | `saveIfBetter` строго лучше; async-ошибка retry — P3 |
| Practice: FSRS-независимость | PASS | journal only; undo exact |
| Constructor: параметры | PASS | фильтры/warmup/shuffle/interleave/limit; feed metadata |
| Suspended (Study производные) | **PARTIAL (F-01)** | счётчики и дистракторы |
| Statistics | PASS | SM-006; activity semantics ADR-025 |
| Lifecycle/timers | PASS с рисками | Classic observer; Feed/Match таймеры; F-02/F-04 |
| UI adaptivity | PARTIAL | 320/360/390/430/800/1280 в тестах; 1536×1152 нет; F-14 гипотеза |

---

## 8. Тестовое покрытие (кратко)

Подробно — `TEST_COVERAGE_REVIEW.md`.

- Сильные стороны: реальная Drift-БД, production-граф провайдеров, counting
  scheduler, точные undo-токены, fake gates, инъекция часов, mutation-проверки
  в отчётах, guard-тесты.
- Пробелы: suspended в Study-счётчиках/дистракторах (TG-01), Time Budget+Undo
  (TG-02), Learning-шаги и лимит (TG-03), completion/конструктор 320@150
  (TG-12/13), dispose-during-rate (TG-05), длинная лента/память (TG-07),
  1536×1152 (TG-10), единый cross-mode flow (TG-08).
- Fake-риски: `FakeReviewRepository` не хранит состояние карточки, fake
  practice не проверяет mode фактически; Drift-тесты компенсируют, но unit
  может не поймать ошибку отката не той карточки. Подробности — §4
  `TEST_COVERAGE_REVIEW.md`.

---

## 9. Находки

Формат: ID, приоритет, категория, режимы, файл/строки, текущий/ожидаемый
контракт, сценарий, влияние, доказательство, рекомендация/тест.

### 9.1. Подтверждённые функциональные/UX-дефекты

#### F-01 — Suspended не фильтруется в счётчиках Study и дистракторах

- **Приоритет:** MINOR. **Категория:** межрежимный дефект / UX.
- **Режимы:** Test, Typing, True/False, лист режимов.
- **Файлы/строки:** `lib/ui/decks/deck_modes_sheet.dart:56-74`;
  `lib/ui/study/multiple_choice_screen.dart:104-116`;
  `lib/ui/study/true_false_screen.dart:95-113`;
  `lib/ui/study/typing_screen.dart:101-107`;
  `lib/domain/study/study_queue.dart:13-21` (очередь фильтрует).
- **Текущее:** `DeckModeAvailability.testCount/typingCount/trueFalseCount`
  считают все карточки; `DistractorGenerator.buildQuestion(card, cards)` и
  `buildTrueFalseQuestions(cards: cards)` получают полный список. Сессия
  фильтрует suspended в `buildStudyQueue`.
- **Ожидаемое:** счётчик = фактически доступные карточки; suspended не
  становится вариантом ответа/утверждением (как Match, ADR-033 addendum).
- **Сценарий:** колода: 3 typable-карточки, все suspended → лист показывает
  «Доступно: 3», открывается пустая сессия. Или активная карточка получает
  ответ suspended-карточки как дистрактор.
- **Влияние:** ложное обещание режима, утечка скрытого контента; данные не
  портятся.
- **Доказательство:** код + отсутствие тестов (TG-01). Воспроизводимо на любой
  колоде с suspended; UI-тест не написан (запрет на новые тесты в аудите).
- **Рекомендация:** фильтровать `!suspended` во входных данных счётчиков и
  генераторов (или передавать уже отфильтрованный список); unit/widget/
  integration-тесты; см. RM-01.
- **Тест приёмки:** suspended-only колода → режим недоступен и счётчик 0;
  ни один вариант/утверждение не содержит ответ suspended-карточки.

#### F-02 — Time Budget не перезапускается после Undo из completion

- **Приоритет:** MINOR. **Категория:** функциональный дефект (узкий сценарий).
- **Режимы:** Classic с Time Budget.
- **Файлы/строки:** `lib/ui/review/review_session_screen.dart:278-293`
  (callback возвращается при `state.isCompleted`), `:347-377` (`_undo` не
  вызывает `_startBudgetTimer`), `:659-685` (completion).
- **Текущее:** если бюджет истёк, пока открыт экран завершения, `_timeExpired`
  не выставляется; после Undo сессия продолжается без таймера.
- **Ожидаемое:** после Undo бюджет соблюдается (остаток/немедленный Time Up),
  либо ограничение явно задокументировано и не маскируется.
- **Сценарий:** Classic, лимит 1 мин; завершить за 30 с; ждать на completion до
  1:00; Undo; отвечать — таймер не сработает.
- **Влияние:** сессия может длиться сверх выбранного бюджета; данные/лимиты не
  портятся; пользователь теряет контроль времени.
- **Доказательство:** код; отчёт SM-013 §14 фиксировал особенность, но ADR-081
  её не документирует; теста нет (TG-02).
- **Рекомендация:** хранить `budgetEndsAt` и пересчитывать остаток при Undo
  (или запрещать Undo после истечения); тест; см. RM-02.
- **Тест приёмки:** complete → `pump(budget)` → Undo → `pump(остаток/бюджет)` →
  ожидаемое завершение/ограничение.

#### F-03 — Study: результаты Retry показываются как результат теста; кросс-фазовый Undo без индикации

- **Приоритет:** MINOR (UX/продуктовый). **Категория:** UX/UI.
- **Режимы:** Test, Typing, True/False.
- **Файлы/строки:** `lib/ui/study/multiple_choice_screen.dart:345-359`;
  `typing_screen.dart:391-403`; `true_false_screen.dart:326-343`;
  `lib/ui/study/study_session_controller.dart:219-232` (`initialResult`),
  `:349-382` (LIFO через раунды).
- **Текущее:** после Retry `StudyResultsView` получает `state.accuracy/
  correctCount/answeredCount` активного прохода; `initialResult` не отображается.
  Undo в Retry при пустом retry-стеке откатывает последний ответ initial.
- **Ожидаемое:** пользователь видит исходный результат и результат Retry
  раздельно; фаза Undo однозначна (или Undo между фазами запрещён).
- **Влияние:** неверное восприятие точности теста; случайная отмена initial.
  Данные в контроллере корректны.
- **Доказательство:** код + `IMPLEMENTATION_03` §13 (осознанная граница);
  widget-тестов на два блока нет (TG-09).
- **Рекомендация:** два блока результатов (initial + retry) и индикатор фазы;
  либо явно зафиксировать текущее поведение в ADR/ARB. См. RM-05.

### 9.2. Архитектурные риски и наблюдения

| ID | Приоритет | Риск | Файл/строки | Оценка/рекомендация |
|---|---|---|---|---|
| F-04 | MINOR | После `await engine.rate` Classic/Practice вызывают `_playHaptic` (`ref.read`) без `mounted`; выход во время записи может дать обращение к disposed `ref` | `review_session_screen.dart:315-345`; `practice_session_screen.dart:147-168` | Латентная гонка; добавить `if (!mounted) return;`; тест с `recordGate` (TG-05) |
| F-05 | INFO | `MatchScreen._reloadGame` не ловит ошибку `cardsByDeck` при «Ещё раз» | `match_screen.dart:239-248` | Необработанная async-ошибка; try/catch + сообщение (RM-10) |
| F-06 | INFO | `elapsed_ms` повторного Learning-шага включает время ожидания (`_shownAt` не обновляется при предъявлении повтора) | `review_session_engine.dart:227,323` | Поле сейчас никем не читается; при появлении аналитики времени искажение (RM-11) |
| F-07 | MINOR | `ReviewSessionEngine` prebuilt не фильтрует suspended (Feed — фильтрует); текущих пользовательских путей нет | `review_session_engine.dart:254-261` | Defense-in-depth; добавить фильтр + тест (RM-08/TG-04) |
| F-08 | MINOR | `ReviewSessionEngine.rate`/`PracticeSessionEngine.rate` не гейтят `revealed`, хотя `session_keyboard.dart` утверждает обратное | `review_session_engine.dart:288-291`; `practice_session_engine.dart:107-109`; `session_keyboard.dart:18-22` | Либо гейт в движке, либо исправить комментарий/матрицу (RM-06) |
| F-12 | INFO | Match: `_ticker` 100 мс перестраивает экран, включая `fitFontSize` (до ~8 `TextPainter` на текст) | `match_screen.dart:363-420` | Потенциальный jank на 150% + OpenDyslexic; измерить/кэшировать (RM-14) |
| F-13 | INFO | Медиа всех карточек пула читаются в память на старте сессии | `session_media.dart:36-50` | Для большого пула с картинками память растёт с пулом; существующая архитектура (RM-15) |
| F-14 | MAJOR (гипотеза) | Bottom bar конструктора — `Row` с двумя кнопками; при 320×720 @130–150% вероятен горизонтальный overflow | `session_constructor_screen.dart:755-772` | Не воспроизведено (нет теста/запрет новых тестов); требуется widget-тест 320@130/150 и адаптивная компоновка при подтверждении (RM-03) |
| F-17 | INFO | `ShuffleBag._cycles` не ограничен: O(посещений/пул) целых; `_revealed` — O(раскрытых) | `shuffle_bag.dart:56`; `feed_session_engine.dart:154` | Для реалистичных сессий мало (10k/пул 20 ≈ сотни КБ); для очень долгой ленты — ограниченный кэш/регенерация (RM-15) |

### 9.3. Продуктовые вопросы

#### F-09 — Learning/Relearning шаги и дневные лимиты

- **Приоритет:** MINOR (решение владельца). **Категория:** продуктовый вопрос.
- **Фактическая формула:** первая FSRS-оценка новой карточки → `actual_days =
  NULL` → `new`; каждый следующий шаг имеет `lastReview` → `actual_days` число →
  `repeats`. Одна новая карточка с 3 шагами расходует `1 new + 2 review`.
  (`drift_review_repository.dart:69-76`, `fsrs_scheduler` ставит `lastReview`,
  `drift_daily_usage_repository.dart:48-64`).
- **Вопрос:** должен ли Learning-шаг той же карточки расходовать дневной лимит
  повторений? Тесты не фиксируют; ADR-019 §8 говорит только про new/repeat.
- **Рекомендация:** решить и зафиксировать (ADR/AGENTS) + тест; в текущем
  поведении данные не портятся, меняется лишь расход дня (RM-09/TG-03).

#### F-11 — «Сложность»: leech-счётчик vs weak topics

- **Приоритет:** MINOR (решение владельца). **Категория:** продуктовый вопрос.
- **Факт:** weak topics (SM-006) — только FSRS-события; `DriftLeechRepository`
  считает `rating=1` по всем mode, включая Practice/Retry. ADR-025 это
  осознанно допускает, но семантика «слабой карточки» и «слабой темы»
  расходится.
- **Рекомендация:** зафиксировать решение/подпись; не менять молча (RM-13).

#### F-10 — `buried` в Feed

- **Приоритет:** INFO. **Категория:** продуктовый/документация.
- **Факт:** Feed из колоды (`buildBrowseQueue`) фильтрует только suspended;
  Feed из конструктора (`SessionBuilder._matches`) исключает buried. Поле
  `buriedUntil` сейчас не записывается UI (post-MVP «Отложить»), поэтому
  сценарий не воспроизводим.
- **Рекомендация:** до появления «Отложить» — зафиксировать единое правило в
  ADR-044/080 (RM-12).

### 9.4. Документация

21 расхождение D-01…D-21 — см. `DOCUMENTATION_CONSISTENCY.md`. Ключевые:
`ADR-008` (не помечен superseded, «оценка до раскрытия разрешена»), `ADR-018`
(порядок/shuffle и prebuilt/future-due), `ADR-019`/`ADR-025` (статистика/лимиты
по mode), `ADR-033` (лимиты True/False), `ADR-044` (конечная лента/рейка/End),
`AGENTS.md` (лимиты/конструктор), `journal/STATE.md` (нет 6 из 8 этапов),
`KNOWN_LIMITATIONS` (L20/L88).

### 9.5. Пробелы тестового покрытия

18 пунктов TG-01…TG-18 — см. `TEST_COVERAGE_REVIEW.md` §3. Приоритетные:
suspended Study (TG-01), Time Budget+Undo (TG-02), Learning-шаги и лимит
(TG-03), completion 320@150 с Undo (TG-12), конструктор 320@150 (TG-13).

---

## 10. Оценка целостности данных

| Проверка | Результат |
|---|---|
| Каждая FSRS-оценка = одна транзакция `review_logs + cards` | да (`drift_review_repository.dart:41-95`) |
| Undo удаляет точную запись и восстанавливает полный снимок карточки | да (`undoReview`, `previousCard`) |
| Practice/Retry не меняют `cards` | да; только INSERT/DELETE `review_logs` |
| Feed/Match не пишут `review_logs`/`cards` | да (компиляционно + integration) |
| Дневные лимиты и статистика используют один критерий | да (`scheduled_days IS NOT NULL` / `isFsrsEvent`) |
| Каждый writer имеет Undo или обоснованное отсутствие | Review/Practice — да; Match-рекорд — нет (игровой результат, кнопки нет); настройки — вне сессии |
| Ошибка БД не оставляет частичного состояния | да (транзакции + tests) |
| Двойные записи при Retry/Undo/refresh | нет подтверждённых путей; тесты |
| Suspended не становится учебной карточкой | да во всех очередях; производные Study — F-01 (не данные) |
| Схема БД/миграции | не менялись, `schemaVersion = 4` |

**Вывод:** подтверждённых дефектов целостности данных нет. F-01/F-02 — UI/UX и
время, не порча БД; F-09 меняет учёт лимита, но транзакционно корректно.

---

## 11. Регрессионные риски закрытых SM

| Находка | Что защищает сейчас | Риск регрессии | Рекомендация |
|---|---|---|---|
| SM-001 | `isDueForStudy` в builder + engine; tests | новый вход плана/новый движок может обойти фильтр | оставить defense-in-depth (F-07), guard-тест |
| SM-002 | `phase==initial` в `writesFsrs`; CountingScheduler | новый код может пересчитать политику по `due` | тест «Scheduler 0 в Retry» остаётся обязательным |
| SM-003 | SQL `scheduled_days IS NOT NULL`; tests | новый writer заполнит `scheduled_days` в тренировке | тест контракта обоих репозиториев |
| SM-004/005 | outcomes/rounds; derived wrongCards/initialResult | новый экран может снова читать только active | RM-05 |
| SM-006 | `ReviewSample.isFsrsEvent`; tests | новый показатель возьмёт raw logs | ADR/guard «все FSRS-метрики через isFsrsEvent» |
| SM-007 | snapshots/очередь; tests | новый repeat-путь без snapshot | тесты undo LIFO |
| SM-008/009/010 | ShuffleBag/FeedVisit; tests | `itemCount`/reveal по cardId могут вернуться | integration + ADR |
| SM-011 | enum policy; tests | новый режим забудет флаги | unit на все значения |
| SM-012 | `isMatchEligible`; tests | счётчик снова разойдётся | общий предикат + тест |
| SM-013 | completion `onUndo`; tests | таймерный сценарий (F-02) | RM-02/TG-02 |

---

## 12. Производительность и lifecycle (оценка)

- **Classic:** таймеры одиночные, снимаются в `dispose`/завершении/Time Up/
  досрочном выходе; lifecycle resume перепроверяет ожидание; double trigger не
  создаёт дубль (refresh идемпотентен). Остаточные риски: F-02, F-04.
- **Feed:** PageView без `itemCount`, страницы не keep-alive; `ShuffleBag` —
  ленивые циклы; память O(посещений/пул) + Set раскрытых; медиа на пул.
  Оценка: низкий риск для типичной сессии; требуется профилирование при
  многочасовой ленте (RM-15).
- **Match:** Stopwatch + 100 мс ticker; таймеры снимаются; рекорд async-safe;
  потенциальный jank из-за `fitFontSize` на каждом тике (F-12).
- **Practice/Study:** таймеров сессии нет; flip-таймер снимается; Study-экраны
  без auto-advance; async-записи защищены busy.
- **Lifecycle:** Classic — observer; Feed/Practice/Match не имеют observer, но
  их таймеры либо монотонные (Stopwatch), либо одноразовые (budget), либо
  отсутствуют; Feed budget может сработать с задержкой после фона — допустимо,
  но не покрыто тестом.
- **Измерений памяти/профилирования в этой сессии не было** (нет инструмента);
  цифры — архитектурные оценки, не факты.

---

## 13. UI и адаптивность

Проверено по существующим тестам и статической компоновке:

| Экран | 320×720 | 360×800 | 390×844 | 430×932 | 800×600 | 1280×800 | 1536×1152 |
|---|---|---|---|---|---|---|---|
| Classic card/toolbar | + (320@150 LaTeX) | + | + | + | + | + | − |
| Classic waiting | + (ScrollView) | + | + | + | + | + | − |
| Classic completion | + без Undo; **с Undo не покрыт** | + | + | + | + | + | − |
| Practice completion | + | + | + | + | + | + | − |
| Feed card/progress | + (320@150) | + | + | + | + | + | − |
| Session Constructor | **не покрыт** | не покрыт | не покрыт | не покрыт | default | default | − |
| Match board | не покрыт | + (640/390) | + | + | + | − | − |
| Test/Typing/TrueFalse | **не покрыт** | + (1–1.5) | + | + | + | + | − |

- Известный overflow completion `320×720@150` из отчёта SM-013 **не
  воспроизведён** текущим layout-тестом (без Undo); точка с Undo не покрыта;
  комментарий в `session_completion_view_test` противоречит layout-тесту
  (D-20). Требуется явный тест; не объявляю подтверждённым дефектом.
- **F-14 (гипотеза):** bottom bar конструктора — две кнопки в `Row`; при
  320@130–150% вероятен горизонтальный overflow. Статическая оценка ширин:
  «Сохранить пресет» + «Начать сессию» + отступы > 288 px при 130–150%.
  Теста нет; требуется проверка RM-03.
- Golden-тесты не запускались (тег `golden`, Linux CI); визуальная регрессия
  оценивается геометрией/`takeException`, а не снимками.
- 1536×1152 не покрыт ни одним тестом (TG-10).

---

## 14. Документация и архитектурная согласованность

Подробно — `DOCUMENTATION_CONSISTENCY.md`. Соответствует коду: ADR-079,
ADR-080, ADR-081, ADR-033 addendum, AGENTS.md разделы Feed/Practice. Не
соответствуют: ADR-008 (requeue/reveal/Лента), ADR-018 (порядок/prebuilt/план/
таймер), ADR-019 §4/§8 (статистика/фильтр), ADR-025 (mode-критерий/weak
topics), ADR-033 (лимиты), ADR-044 (конечная лента), AGENTS.md (лимиты/
конструктор), STATE (6 из 8 этапов), KNOWN_LIMITATIONS (L20/L88). SPEC A7.3
описывает старую ленту — правит только владелец.

---

## 15. Главные остаточные риски (сводка)

1. **F-01** — suspended в счётчиках Study и дистракторах: ложная доступность,
   утечка скрытого контента.
2. **F-02** — Time Budget не соблюдается после Undo из completion.
3. **F-03** — результаты Retry в UI выглядят как результат теста; кросс-фазовый
   Undo без индикации.
4. **F-04** — обращение к `ref` после dispose в редкой гонке.
5. **F-07/F-08** — defense-in-depth prebuilt Classic и гейт reveal в движках.
6. **F-14 (гипотеза)** — возможный overflow bottom bar конструктора на
   320@130–150%.
7. **Документация** — высокая вероятность неверных решений следующей сессии по
   ADR-008/018/019/025/044, AGENTS, STATE, KNOWN_LIMITATIONS.
8. **Тестовые пробелы** — F-01/F-02/Learning-шаги/320×150 с Undo/1536×1152.
9. **Продуктовые вопросы** — F-09 (Learning-шаги в лимите), F-11 (leech vs weak
   topics), F-10 (buried в Feed).

---

## 16. Итоговая готовность

**READY WITH LIMITATIONS.** Обоснование:

- нет BLOCKER/CRITICAL и подтверждённой порчи данных;
- все восемь этапов и SM-001…SM-013 подтверждены на текущем коде и тестах;
- есть 3 небольших подтверждённых дефекта (F-01/F-02/F-03), 1 UI-гипотеза
  (F-14), 2 продуктовых вопроса (F-09/F-11) и устаревшая документация;
- тестовая база и анализатор подтверждены прогонами §3: полный набор —
  **4653 passed, 1 skipped, exit 0**; `analyze` — **No issues found**, exit 0.

До объявления «готово к релизу» рекомендуется закрыть RM-01/RM-02/RM-03 и
RM-17/RM-18 (документы), затем RM-05 и тестовые пробелы P1.

---

## 17. Приложения

- `CROSS_MODE_CONTRACT_MATRIX.md` — режимы/репозитории/Undo/suspended/
  конструктор/lifecycle.
- `TEST_COVERAGE_REVIEW.md` — уровни, пробелы, fake-риски, приоритетные тесты.
- `DOCUMENTATION_CONSISTENCY.md` — 21 расхождение и точные правки.
- `FINAL_REMEDIATION_PLAN.md` — RM-01…RM-21, порядок, приёмка, намеренные
  ограничения.
