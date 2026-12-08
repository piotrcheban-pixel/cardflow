# TEST_COVERAGE_REVIEW — анализ тестового покрытия после восьми этапов

**Срез:** рабочее дерево `main` @ `c00a46b`, 2026-12-06. Тесты **не изменялись**.
Оценка основана на существующих файлах, их содержании и прогонах (см. §5).

Легенда уровней: **U** unit, **W** widget, **I** integration (production-граф
провайдеров / реальная in-memory Drift), **D** Drift-БД (часть I), **F** полный
сквозной пользовательский flow (несколько экранов/режимов в одном тесте);
**G** guard.

---

## 1. Итоговая матрица покрытия

| Область | U | W | I | D | F | Остаточный риск |
|---|---|---|---|---|---|---|
| Classic: очередь due/new, порядок, лимиты | + | + | + | + | частично | низкий |
| Classic: prebuilt и FSRS-eligibility (SM-001) | + | + | + | + | + | низкий; нет теста «prebuilt + suspended» |
| Classic: Learning/Relearning, ожидание, таймеры (SM-007) | + | + | + | + | частично | средний: нет теста «бюджет истёк на completion → Undo»; `elapsed_ms` ожидания |
| Classic: Undo, в т.ч. после completion (SM-013) | + | + | + | + | частично | средний: F-02, нет времени-бюджетного сценария |
| Classic: Time Budget / досрочный выход | + | + | + | + | + | низкий |
| Feed: Shuffle Bag, границы, seed, циклы | + | + | + | + | + | низкий (память — только архитектурная оценка) |
| Feed: посещения, reveal, PageView, прогресс | + | + | + | + | частично | низкий; нет stress-теста очень длинной сессии |
| Feed: отсутствие FSRS/журнала/лимитов | + | + | + | + | + | низкий |
| Practice: очередь, записи, Undo, completion | + | + | + | + | + | низкий |
| Study initial: FSRS для new/due | + | + | + | + | + | низкий |
| Study initial: future-due = тренировка | + | + | + | + | + | низкий |
| Retry: Scheduler 0 вызовов, practice-запись (SM-002) | + | + | + | + | + | низкий |
| Retry: результаты initial/retry (SM-005) | + | частично | + | + | частично | средний: UI показывает только активный проход; widget-тестов на два блока нет (их и нет в UI) |
| Study Undo: wrongCards, LIFO, кросс-фазовый (SM-004) | + | + | + | + | частично | средний: кросс-фазовый Undo из пустого Retry — UX-риск; нет теста «rebuild во время Retry» |
| Дневные лимиты: FSRS-only критерий (SM-003) | + | + | + | + | + | низкий; нет теста «новая карточка + несколько Learning-шагов» (F-09) |
| Статистика: FSRS vs активность (SM-006) | + | + | + | + | + | низкий; нет теста на смешанную историю с Undo в одном сценарии |
| Match: suspended, пары, таймер, рекорд (SM-012) | + | + | + | + | + | низкий; `_reloadGame` error не покрыт |
| Constructor: фильтры/порядок/warmup/interleave | + | + | частично | + | частично | низкий/средний: нет адаптивного теста 320×720@150 (F-14) |
| Constructor: Feed-пул, seed, warmup/interleave | + | + | + | + | + | низкий |
| Suspended: все режимы | + | + | + | + | частично | **средний: Test/Typing/TrueFalse счётчики и дистракторы/альтернативы не фильтруют suspended (F-01)** |
| Lifecycle: Classic waiting/resume | − | + | + | + | + | низкий |
| Lifecycle: Feed budget, Match stopwatch | − | + | + | + | частично | средний: фон/возврат для бюджета Feed; Match без observer — документировано |
| Таймеры/утечки/dispose | + | + | + | + | частично | средний: race «dispose во время rate» (F-04) не покрыт |
| UI-адаптивность: 320/360/390/430/800/1280 | − | + | − | − | − | средний: 1536×1152 нет; 320×720 для Study/constructor/match не покрыт; golden исключены |
| Guard-тесты (архитектура/локаль/секреты) | + | G | − | − | − | низкий |
| Документация ↔ код | − | − | − | − | − | **высокий: см. `DOCUMENTATION_CONSISTENCY.md`** |

---

## 2. Что реально проверяется (сильные стороны)

1. **Реальная Drift-БД в памяти** почти во всех критических контрактах:
   `test/unit/data/review/daily_usage_repository_test.dart`,
   `test/unit/data/review/practice_repository_test.dart`,
   `test/unit/data/review/review_repository_test.dart`,
   `test/unit/data/statistics/drift_statistics_repository_test.dart`,
   `test/unit/data/study/match_best_store_test.dart`,
   `test/integration/daily_limits_flow_test.dart`,
   `test/integration/review_session_flow_test.dart`,
   `test/integration/feed_session_flow_test.dart`,
   `test/integration/session_constructor_flow_test.dart`,
   `test/integration/study_retry_undo_flow_test.dart`,
   `test/integration/statistics_flow_test.dart`,
   `test/integration/session_undo_after_completion_flow_test.dart`,
   `test/integration/match_session_flow_test.dart`.
2. **Production-граф провайдеров** (`ProviderContainer` + реальные репозитории) —
   в integration-тестах; это ловит расхождения `app_providers`.
3. **Счётчик вызовов Scheduler**: `CountingScheduler` (`test/helpers/review_fakes.dart`)
   доказывает «0 вызовов» в Retry и в блокирующих сценариях, а не только
   отсутствие записи.
4. **Точные ID Undo**: `FakeReviewRepository.undone`, `FakePracticeRepository.undoneLogIds`,
   реальные Drift-тесты (`review_repository_test`, `practice_repository_test`).
5. **Транзакционные ошибки**: `recordError`/`undoError`/`*Gate` в fake-репозиториях
   + Drift-тесты; проверяется отсутствие частичного состояния.
6. **Инъекция часов**: `ReviewSessionScreen(clock:)`, engine/controller `clock`,
   fake `Stopwatch` для Match (`test/helpers/fake_stopwatch.dart`) — ожидание
   Learning/Relearning и таймеры проверяются без реальных минут.
7. **RED/GREEN и mutation-проверки** зафиксированы в `IMPLEMENTATION_0N_*.md`;
   в текущем дереве маркеры мутаций отсутствуют (проверено поиском).
8. **Негативные проверки FSRS-независимости Feed/Match**: компиляционная
   гарантия (нет импортов/полей) + integration на реальной БД.
9. **Статистика**: один и тот же набор сэмплов прогоняется через калькулятор,
   Drift-репозиторий, production-граф и widget — расхождения семантики ловятся
   на нескольких уровнях.
10. **Матрица конструктора**: `session_builder_test` покрывает фильтры, порядок,
    warmup, shuffle, interleave, лимиты, feed-пул, seed; `session_constructor_flow_test`
    проверяет фактический маршрут и запись.

---

## 3. Пробелы (по приоритету)

### 3.1. Функциональные контракты

| № | Пробел | Почему важен | Приоритет |
|---|---|---|---|
| TG-01 | Study-режимы: suspended не фильтруется в `DeckModeAvailability` (test/typing/trueFalse) и в дистракторах/альтернативах | F-01: лист режимов может обещать пустую сессию; suspended-контент попадает в варианты | P1 |
| TG-02 | Нет теста «бюджет минут истёк на completion → Undo → сессия продолжается без таймера» | F-02: подтверждённая особенность не закреплена ни как дефект, ни как допустимый контракт | P1 |
| TG-03 | Нет теста дневного лимита для **нескольких Learning/Relearning шагов одной новой карточки** | F-09: продуктовая семантика `new_cards`/`repeats` не зафиксирована; легко регрессирует | P1 |
| TG-04 | Нет теста «prebuilt Classic с suspended не показывает карточку» | F-07: defense-in-depth; сейчас полагается на источник плана | P2 |
| TG-05 | Нет теста «dispose экрана во время записи оценки» (Classic/Practice) | F-04: потенциальный `ref` после dispose | P2 |
| TG-06 | Нет теста `MatchScreen._reloadGame` при ошибке чтения | необработанная async-ошибка | P3 |
| TG-07 | Нет теста Feed «очень длинная сессия» (память/цикл) | архитектурная оценка вместо измерения | P2 — **Feed-часть закрыта RM-15** |
| TG-08 | Нет единого сквозного теста «Test → Retry → Classic → статистика → лимиты» | межрежимные регрессии ловятся только отдельными наборами | P2 |
| TG-09 | Нет теста «Undo после Retry не меняет initial-результат и статистику в одном сценарии на реальной БД» (есть отдельные части) | F-03/статистика | P2 |

### 3.2. UI/адаптивность

| № | Пробел | Приоритет |
|---|---|---|
| TG-10 | 1536×1152 не покрыт ни одним тестом (completion/constructor/Feed/Study/Match) | P2 |
| TG-11 | 320×720 для Study-режимов, конструктора, Match — не покрыт (классика/лента/тренировка покрыты) | P2 |
| TG-12 | Completion 320×720@150 **с Undo** не покрыт; комментарий теста противоречит layout-тесту (D-20) | P1 (проверить F-14/D-20) |
| TG-13 | Bottom bar конструктора на 320@130–150% — статическая гипотеза overflow (F-14) | P1 (проверить) |
| TG-14 | Нет golden-тестов (осознанно, Linux CI); UI-регрессии ловятся только `takeException`/геометрией | P3 |

### 3.3. Данные/производительность

| № | Пробел | Приоритет |
|---|---|---|
| TG-15 | Нет теста на `elapsed_ms` repeat-шагов (ожидание не должно входить) | P3 |
| TG-16 | Нет теста на «источник плана устарел» (план содержит suspended/будущий due) кроме SM-001 future | P2 |
| TG-17 | Нет измерения памяти Feed (только `generatedCycles`, `poolSize`) | P3 — **Feed-часть закрыта RM-15** |
| TG-18 | Нет теста на одновременную запись двух сессий (архитектурно невозможно в UI, но контракт БД не закреплён) | P3 |

---

## 4. Качество тестов и fake-объектов

### 4.1. Сильные решения

- `CountingScheduler` делегирует настоящему `FsrsScheduler`, а не подменяет
  семантику; счётчик вызовов — точный.
- Fake-репозитории возвращают реальные `ReviewUndo`/`logId`; проверяются
  `ratings`, `cardIds`, `modes`, `elapsedTimes`, `undone`, `undoModes`.
- `recordGate`/`undoGate` (`Completer`) позволяют проверять busy-состояние и
  блокировку повторного Undo.
- Drift-тесты используют production-репозитории, а не смешанные fake-объекты.
- `FakeStopwatch` для Match — без реального времени.
- `FakeDailyUsageRepository` фиксирует `requestedAt` — позволяет проверять
  чтение остатка.

### 4.2. Ограничения fake-объектов

| № | Ограничение | Риск |
|---|---|---|
| TF-01 | `FakeReviewRepository` не хранит состояние карточки: `undoReview` лишь записывает токен; корректность восстановления проверяется только Drift-тестами | Низкий: Drift-тесты есть; но unit на движке не поймает ошибку «откатили не ту карточку» |
| TF-02 | `FakePracticeRepository` не проверяет `mode` при записи (просто сохраняет) и не имитирует «чужой mode»; undo с неверным mode прошёл бы | Средний: Drift-тест `undoPractice` проверяет точный mode; но fake не ловит регрессию `mode` в контроллере |
| TF-03 | `FakeDailyUsageRepository` не обновляется при `recordReview` | Низкий: расход дня проверяется на Drift |
| TF-04 | `FakeReviewRepository.previousCard` — одно поле на все вызовы; при нескольких оценках тест может незаметно использовать один снимок | Низкий/средний: сценарии с несколькими Undo проверяются Drift-тестами |
| TF-05 | `FakePracticeRepository` не эмулирует ошибку БД на середине транзакции (только до/после) | Низкий: транзакционность проверена Drift |
| TF-06 | Тестовые часы в fake-таймерах и `DateTime.now()` в UI местами смешаны (например, `_sessionStartedAt` — реальные часы, движок — инъектированные) | Средний: `elapsed` completion в тестах с инъекцией часов не равен движковому; проверяется не точное значение, а формат |

### 4.3. Тесты, которые могут проходить при дефекте

- `session_completion_view_test` compact-блок **исключает** 320×720@150 из-за
  старого overflow — дефект в этой точке не будет пойман (D-20).
- `study_retry_undo_flow_test.dart` покрывает 3 экрана Retry, но не проверяет
  отображение двух блоков результатов (их нет) и rebuild во время Retry.
- `deck_mode_availability_test.dart` проверяет только `matchableCount` — счётчики
  Test/Typing/TrueFalse и suspended не покрыты (TG-01).
- `review_session_engine_test` не проверяет `rate()` до `reveal` (D-19):
  двигатель не гейтит, экран гейтит; тест экрана F1 есть.
- `feed_session_screen_test` проверяет reveal/посещения, но не «очень длинную»
  память и не одновременный prebuild дальних страниц. **Закрыто для Feed
  (RM-15, 2026-12-06):** TG-07 widget-тест 124-го цикла и unit-группа
  «долгая лента» + измерение памяти (`IMPLEMENTATION_RM15_F13_F17.md`).
- `statistics_flow_test` не включает Undo в смешанную историю (только Retry).

---

## 5. Прогоны (эта сессия)

| Прогон | Результат |
|---|---|
| Целевой набор 45 файлов области аудита (`fvm flutter test --no-pub …`) | **624 passed, 0 failed, exit 0**, 2:50 |
| Полный офлайн-прогон `fvm flutter test --no-pub --exclude-tags golden,live` | **4653 passed, 1 skipped, 0 failed**, exit 0, 10:17 |
| `fvm flutter analyze --no-pub` | **No issues found!**, exit 0, 1:48 (105.8 s) |

Окружение: FVM 4.3.2, Flutter 3.47.9, Dart 3.13.7, Windows 11. Golden/live
исключены штатными тегами (как в baseline).

---

## 6. Приоритетные новые тесты (для `FINAL_REMEDIATION_PLAN.md`)

1. **P1** — `deck_mode_availability_test` + widget: suspended в Test/Typing/
   TrueFalse не считается; queue сессии совпадает со счётчиком.
2. **P1** — дистракторы/TrueFalse-альтернативы не берутся из suspended.
3. **P1** — Classic Time Budget + completion + Undo: таймер не перезапускается
   (тест-контракт, фиксирующий текущее поведение или дефект).
4. **P1** — дневной лимит: новая карточка, 2–3 Learning-шага → `new=1`,
   `repeats=N`; продуктовая семантика зафиксирована.
5. **P1** — completion 320×720@150 с Undo: нет overflow.
6. **P2** — constructor bottom bar 320×720@130/150: нет overflow.
7. **P2** — prebuilt Classic с suspended: не показывается.
8. **P2** — dispose экрана во время `recordReview`: нет `ref`-after-dispose.
9. **P2** — единый cross-mode integration: Test → Retry → Undo → Classic →
   статистика → дневной расход (одна история, один прогон).
10. **P2** — Feed длинная сессия: 100+ циклов, reveal state, память не растёт
    сверх O(визитов). **Сделано (RM-15, Feed-часть TG-07/TG-17).**
11. **P3** — Match retry после ошибки чтения; `elapsed_ms` repeat; 1536×1152.

Реализация тестов — отдельный этап; в этом аудите тесты не создавались.

---

## 7. Обновления после аудита (точечно)

**2026-12-06, RM-14:** Match-часть TG-10 (1536×1152) и TG-11 (320×720) закрыта —
`test/widget/study/match_adaptive_test.dart`; статусы в §3.2 не переписывались
(пробелы там считаются по всем режимам). См.
[`IMPLEMENTATION_RM14_F12_MATCH.md`](IMPLEMENTATION_RM14_F12_MATCH.md).

**2026-12-06, RM-15:** закрыта **Feed-часть TG-07 и TG-17**:

| TG | Закрытая подчасть | Тесты |
|---|---|---|
| TG-07 | очень длинная сессия **ленты**: 125 циклов/2500 посещений, границы циклов, reveal по посещению, экран на 124-м цикле | `test/unit/ui/feed_session_engine_test.dart` (группа «TG-07/TG-17: долгая лента»), `test/widget/review/feed_session_screen_test.dart` (TG-07) |
| TG-17 | измерение памяти **ленты** + структурный инвариант (пул хранится один раз, копий `Card` нет, раскрытия не растут от листаний, прогрев кэша изображений ограничен карточкой) | `tool/rm15/measure_feed_long_session_test.dart` (числа — в отчёте), `test/unit/ui/feed_session_engine_test.dart`, `test/widget/review/feed_precache_scope_test.dart` |

Остальные подчасти TG-07/TG-17 (другие режимы — если появятся) и остальные TG
**не затрагивались**: RM-16 целиком не закрыт. См.
[`IMPLEMENTATION_RM15_F13_F17.md`](IMPLEMENTATION_RM15_F13_F17.md).

**2026-12-07, RM-12 (F-10, решение A):** добавлено покрытие матрицы
F10-1…F10-8 — «`buriedUntil` не ограничивает ленту». Покрытие **не дублирует**
Feed-части TG-07/TG-17 (долгая лента, 125 циклов, поздний reveal, отсутствие
копий `Card`, рост reveal state, PageView retention, отсутствие FSRS — эти
тесты не менялись).

| Матрица | Тест | Роль |
|---|---|---|
| F10-2, F10-1/F10-2, F10-4, F10-7 | `test/unit/domain/session_builder_test.dart`, группа «F-10 (решение A): buried в пуле ленты» (+8 тестов) | RED → GREEN: единственное исправление (`SessionBuilder._matches`) |
| F10-1, F10-3, F10-4, F10-5, F10-6, F10-7 + `suspended` | `test/unit/ui/feed_session_engine_test.dart`, группа «F-10 (решение A): buried не ограничивает ленту» (+7 тестов) | characterization (оба входа уже соответствовали решению) |
| F10-1/F10-8 | `test/integration/feed_session_flow_test.dart` (+1 тест) | characterization + инвариант «лента не пишет FSRS» на реальной drift-БД |

Граница `buriedUntil == now` проверена на обоих входах (`isAfter`: момент,
равный сроку, доступен) — как в `ReviewQueue.build`. RM-08
(`review_session_engine_test`, 38/38) не менялся. См.
[`IMPLEMENTATION_RM12_F10_DECISION_A.md`](IMPLEMENTATION_RM12_F10_DECISION_A.md).

**2026-12-07, RM-16:** закрыт остаток покрытия Пакета 4 — **TG-08, TG-09
(дополнение), TG-10 (не-Match часть), TG-11 (не-Match часть), TG-14, TG-18**.
Подчасти TG-07/TG-17 (Feed), TG-10/TG-11 (Match) и TG-01…TG-06/TG-12/
TG-13/TG-15/TG-16 не дублировались — они закрыты SM/RM-01…RM-15.
Production-код не менялся. Подробности и результаты прогонов —
[`IMPLEMENTATION_RM16_RESIDUAL_TG.md`](IMPLEMENTATION_RM16_RESIDUAL_TG.md).

| TG | Что добавлено | Тесты | Статус |
|---|---|---|---|
| TG-08 | Один cross-mode сценарий на реальной Drift-БД: Тест → Retry → Classic → статистика → дневные лимиты; сверка `review_logs` + `StatisticsSnapshot` + `DailyReviewUsage` | `test/integration/cross_mode_contract_flow_test.dart` | **закрыт** |
| TG-09 | Один сценарий: снимок статистики → Retry → снимок → Undo → снимок; `initialResult`, FSRS-метрики, активность, расход | `test/integration/study_undo_statistics_flow_test.dart` | **закрыт** |
| TG-10 | 1536×1152: completion, лента, экраны Тест/Ввод/Верно-Неверно, итоги Study (Match — RM-14, конструктор — RM-03) | `completion_adaptive_rm03_test.dart:709`, `feed_adaptive_test.dart:180`, `study_modes_adaptive_rm16_test.dart`, `study_results_unification_test.dart:192` | **закрыт** |
| TG-11 | 320×720: общий каркас Study-вопросов @100/130, лента, тренировка (Study-итоги — RM-05, формула — AUD-18-02, конструктор — RM-03, Match — RM-14) | `study_modes_adaptive_rm16_test.dart`, `feed_adaptive_test.dart:145`, `practice_session_screen_test.dart:533` | **закрыт** |
| TG-14 | Теста не добавлено: golden-политика уже зафиксирована (L6, ADR-045; CI-guard `ci_pdfium_test.dart:145`) | — | **закрыт как политика** |
| TG-18 | Две сессии одновременно пишут по разным карточкам; изоляция Undo, журнала, расхода и статистики. Одновременная оценка одной карточки не определена контрактом и не закреплялась | `test/integration/concurrent_sessions_flow_test.dart` | **закрыт с оговоркой** |

Исторические замечания §3.1–§3.3 сохранены: они описывают состояние на
момент аудита (2026-12-06) и не переписывались под факт закрытия.

**Прогон после RM-16:** полный офлайн-набор
`fvm flutter test --no-pub --exclude-tags golden,live` — **4871 passed +
1 skipped, 0 failed**, exit 0 (было 4853 + 1; +18 новых тестовых случаев);
`fvm flutter analyze --no-pub` — **No issues found!**, exit 0. Production-код
не менялся.
