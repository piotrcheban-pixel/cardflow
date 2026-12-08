# IMPLEMENTATION_RM08 — `suspended` в prebuilt-плане Classic (F-07)

**Этап:** RM-08 из [`FINAL_REMEDIATION_PLAN.md`](FINAL_REMEDIATION_PLAN.md).
**Дата:** 2026-12-06.
**Ветка:** `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялся).
**Статус:** F-07 устранён; коммитов и push нет.

---

## 1. Формулировка F-07 и исходный приоритет

**Источник:** [`FINAL_INTEGRATION_AUDIT.md`](FINAL_INTEGRATION_AUDIT.md) §9.2
(таблица «Архитектурные риски и наблюдения»), строка F-07; §7 (матрица
«Classic, Study, Feed…»: «Classic: prebuilt — PASS, future-due отбрасывается;
`suspended` не перепроверяется (F-07)»); §15 п.5 («F-07/F-08 —
defense-in-depth prebuilt Classic и гейт reveal в движках»). Задача — RM-08 в
[`FINAL_REMEDIATION_PLAN.md`](FINAL_REMEDIATION_PLAN.md) §2 (P2); пробел TG-04 —
[`TEST_COVERAGE_REVIEW.md`](TEST_COVERAGE_REVIEW.md) §3.1.

> **F-07 · MINOR.** `ReviewSessionEngine` prebuilt не фильтрует `suspended`
> (Feed — фильтрует); текущих пользовательских путей нет. Файл/строки:
> `lib/ui/review/review_session_engine.dart:254-261`. Оценка: defense-in-depth;
> добавить фильтр + тест (RM-08/TG-04).

Формулировка RM-08 в плане:

> **Почему:** `FeedSessionEngine` фильтрует `suspended` даже для `prebuilt`, а
> `ReviewSessionEngine` — нет. Сейчас пользовательских путей нет (конструктор и
> `GlobalReviewPlanner` фильтруют), но контракт «движок не доверяет плану»
> последователен только у Feed.
> **Файлы:** `lib/ui/review/review_session_engine.dart:254-261`.
> **Затронутые режимы:** Classic (prebuilt).
> **Тесты:** unit: prebuilt с `suspended` → карточка отсутствует, Scheduler 0;
> существующий prebuilt-тест не ослаблен.
> **Критерии приёмки:** `suspended` не доходит до Scheduler ни из одного плана.

**Исходная оценка серьёзности:** MINOR (defense-in-depth, защита от
устаревшего/ошибочного плана, а не воспроизводимый пользовательский сценарий).
RM-08 отнесён к P2 («Межрежимные и UX-задачи»), не блокирует сопровождение.

**Сценарий воспроизведения (по аудиту):** `SessionPlan` с `suspended`-карточкой
попадает в `ReviewSessionEngine(prebuilt: true)` (устаревший план, новый
вызывающий код, обход конструктора/`GlobalReviewPlanner`); движок берёт план
как есть, фильтрует только FSRS-доступность и предъявляет приостановленную
карточку; пользователь раскрывает ответ и ставит оценку → `Scheduler.review`,
`review_logs` (`mode=classic`) и изменение `cards.state`/`fsrs_json`/`due`
для `suspended`-карточки.

**Ожидаемое поведение:** движок не доверяет плану и в части состояния карточки:
`suspended` не становится текущей карточкой, ответ не раскрывается, Scheduler
не вызывается, `review_logs` не пишется; остальные карточки сохраняют порядок
плана; план только из `suspended` даёт пустую завершённую сессию.

**Фактическое поведение (до RM-08):** `start()` отбрасывал только карточки с
будущим `due` (`isDueForStudy`); `suspended`-карточка из prebuilt-плана входила
в очередь и доходила до Scheduler и записи.

**Затронутые режимы/слои/точки входа:** Classic с планом (`prebuilt: true`),
слой `ReviewSessionEngine.start` над `Scheduler`/`ReviewRepository`. Точка
входа — маршрут `/session/classic` с `SessionPlan` (`GoRouter.extra`), в котором
`ReviewSessionScreen._load` ставит `prebuilt: plan != null`. Обычная очередь
колоды (`ReviewQueue.build`) и конструктор (`SessionBuilder._matches`) уже
исключают `suspended`; Feed уже фильтрует свой prebuilt-пул.

**Связанные ADR и ограничения:**
[ADR-008](../../../docs/decisions/ADR-008-classic-session.md) §«Состав и порядок
основной очереди» (`suspended`/`buried` исключены) + аддендум SM-001
(prebuilt-план тоже проверяет `isDueForStudy`);
[ADR-018](../../../docs/decisions/ADR-018-session-constructor.md) §4
(`prebuilt`) + аддендум RM-04 (строка про `suspended` помечена как открытая
находка F-07);
[ADR-079](../../../docs/decisions/ADR-079-classic-learning-requeue.md)
(динамическая очередь Classic);
[ADR-080](../../../docs/decisions/ADR-080-feed-infinite-shuffle-bag.md) /
[ADR-044](../../../docs/decisions/ADR-044-feed-browse-mode.md) (Feed-пул и
фильтр `suspended`);
ADM-06/RM-06 (гейт `revealed` в `rate`) — не меняется.
[`CROSS_MODE_CONTRACT_MATRIX.md`](CROSS_MODE_CONTRACT_MATRIX.md) §4 фиксировала
единственное «−» у Classic `prebuilt`; [`TEST_COVERAGE_REVIEW.md`](TEST_COVERAGE_REVIEW.md)
TG-04 — отсутствие теста.

**Критерии приёмки RM-08 (из плана):** фильтр в движке; unit-тест «prebuilt с
`suspended` → карточка отсутствует, Scheduler 0»; существующий prebuilt-тест не
ослаблен; `suspended` не доходит до Scheduler ни из одного плана.

---

## 2. Подтверждение актуальности дефекта

Дефект **актуален и воспроизведён на поведенческом уровне** (engine + экран +
drift-БД). Пользовательского пути к нему сегодня нет — это defense-in-depth, и
именно так F-07 и был классифицирован аудитом.

1. **Код (рабочее дерево, нумерация до правки).**
   `lib/ui/review/review_session_engine.dart`, `start()`:
   `final List<Card> built = prebuilt ? List<Card>.unmodifiable(cards) : ReviewQueue.build(...)`
   (246–253) — для плана `ReviewQueue` не вызывается; затем единственный фильтр
   `if (isDueForStudy(card, now)) card` (258–261). `isDueForStudy`
   (`lib/domain/study/study_fsrs_policy.dart:16-20`) проверяет только
   `state`/`due` и не смотрит `suspended`. Ветки записи (`rate`, 290+) после
   раскрытия вызывают `scheduler.review` и `reviewRepository.recordReview` для
   текущей карточки — для `suspended` из плана это и есть запись FSRS.
2. **Сравнение с Feed.** `FeedSessionEngine.start` при `prebuilt` фильтрует
   `if (!card.suspended) card` (`feed_session_engine.dart:170-175`), и это
   закреплено тестом `feed_session_engine_test.dart:195` («prebuilt исключает
   suspended из пула»). У Classic аналогичной проверки не было — контракт
   «движок не доверяет плану» был односторонним.
3. **Отсутствие теста.** В `review_session_engine_test.dart` prebuilt-группа
   покрывает порядок, future-due, границу `due == now`, stale-план и запись
   оценки, но не `suspended` (TG-04). `review_session_learning_queue_test.dart`
   проверяет prebuilt для Learning/Relearning, тоже без `suspended`.
4. **Не исправлено ранее.** RM-01 явно перечисляет F-07 как не затронутый
   (`IMPLEMENTATION_RM01_STUDY_SUSPENDED.md` §13); RM-02/RM-03 — completion и
   конструктор; RM-04 только документирует F-07 как открытый
   (`IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md` §9); RM-05 — результаты Study;
   RM-06 добавил гейт `revealed` в `rate` (проверка стоит **после** входа
   карточки в очередь и начинает работать только когда карточка уже текущая);
   RM-07 — `mounted` после `await` в экранах. В `start()` фильтра `suspended`
   не появилось; ADR-018 (аддендум RM-04) прямо фиксировал открытую находку.
5. **Воспроизведение.** Три уровня RED (§7): unit-движок (`state.total`
   `2` вместо `1`, `previewCalls` вызывается), widget-экран (в дереве виден
   текст `suspended`-карточки; на плане только из `suspended` доступна кнопка
   раскрытия), integration на реальной drift-БД (`total 2` вместо `1`).
   После правки те же тесты зелёные (§8).

**Вывод:** F-07 актуален; это реальное расхождение контракта движков, а не
устаревшая запись аудита. Отсутствие пользовательского пути означает, что
симптом не воспроизводится через производственный UI без устаревшего/ошибочного
плана, но движок как последняя линия защиты обязан его отбрасывать — это и
есть предмет RM-08.

---

## 3. Первопричина

`ReviewSessionEngine.start` для `prebuilt` **намеренно** не пересобирает
`ReviewQueue` (иначе терялись бы порядок и лимиты плана, ADR-018 §4). Вместе с
пересборкой он потерял и **все** фильтры `ReviewQueue`; после SM-001 движок
компенсировал только один из них — FSRS-доступность (`isDueForStudy`). Фильтр
состояния (`suspended`, а также `buried`) остался на ответственности источника
плана. Это нарушает принятый для режимов контракт «движок не доверяет плану»
(он уже выполнялся для `due` в Classic и для `suspended` в Feed).

Первопричина — не «забытая ветка», а неполный набор повторных проверок в
единственной точке входа карточек в сессию: `start()` — то место, где план
превращается в `_items`; после неё новых карточек в движок не попадает (повторы
Learning/Relearning — результат оценок уже отобранных карточек). Поэтому
минимальное исправление — добавить проверку состояния в тот же фильтр, до
создания `ReviewSessionItem`, первого вызова `Scheduler.previewIntervals` и до
любой записи.

**Границы исправления:** только `suspended` (F-07). `buriedUntil` из
prebuilt-плана не проверялся и до, и после: это отдельное наблюдение
(F-10/RM-12, UI сейчас `buriedUntil` не записывает), его добавление изменило бы
контракт больше, чем требует RM-08. `ReviewQueue`/`SessionBuilder`/Feed/
`isDueForStudy`/`isStudyEligible` не меняются; источник истины остаётся прежним.

---

## 4. Старое поведение и ожидаемый контракт

| Сценарий | До RM-08 (факт) | После RM-08 (контракт) |
|---|---|---|
| План: `suspended` + доступная карточка | `suspended` — первая карточка сессии; раскрывается и оценивается; `Scheduler.review` + `review_logs` + FSRS для неё | `suspended` отсутствует; первая карточка — доступная; порядок остальных сохранён; Scheduler и репозиторий получают только доступные карточки |
| План только из `suspended` | Сессия из приостановленных карточек, доступных к оценке | Пустая завершённая сессия: `total == 0`, `previewCalls == 0`, записей нет |
| План: `suspended` с наступившим `due` + future-due + новая | `suspended` показывается (due наступил); future-due отброшен | `suspended` и future-due отброшены; остаётся новая карточка (SM-001 + F-07 вместе) |
| План только из future-due (SM-001) | Пустая сессия (уже так) | То же — поведение не изменилось |
| Обычная очередь колоды (без плана) | `ReviewQueue.build` исключает `suspended` (уже так) | То же — движок дополнительно перепроверяет, наблюдаемого изменения нет |
| Смена `suspended` во время сессии | Снимок очереди на `start()`, карточка не изымается | То же (осознанное ограничение снимка, не предмет F-07) |

---

## 5. Изменения реализации

### 5.1. `lib/ui/review/review_session_engine.dart`

1. **Фильтр в `start()`** (строки 256–266): в единственный фильтр очереди
   добавлена проверка состояния —
   ```dart
   final List<Card> queue = <Card>[
     for (final Card card in built)
       if (!card.suspended && isDueForStudy(card, now)) card,
   ];
   ```
   Проверка стоит до создания `ReviewSessionItem`, до
   `CardSchedulingMapper.toSchedulingCard`, до `_emit()` (первый
   `Scheduler.previewIntervals`) и, следовательно, до `rate`/записи. Действует
   для обоих путей (`prebuilt` и `ReviewQueue`); для обычной очереди это
   идемпотентная defense-in-depth-проверка, поведение не меняется.
2. **Комментарий фильтра** (256–262) объясняет, почему план не является
   доказательством пригодности: SM-001 (`due`) и F-07 (`suspended`), аналогия с
   `FeedSessionEngine.start`.
3. **Doc-комментарий поля `prebuilt`** (182–189): флаг сохраняет порядок и
   лимиты, но не заменяет проверку FSRS-доступности **и состояния карточки**.

### 5.2. Что намеренно не менялось

- `ReviewQueue.build`, `SessionBuilder._matches`, `GlobalReviewPlanner` — они
  уже фильтруют `suspended`; второй источник истины не создавался.
- `isDueForStudy` и `isStudyEligible` не переписывались: F-07 относится к
  Classic-движку, а `isStudyEligible` включает ещё и `buried` (контракт Study,
  RM-01) и не должен подменять FSRS-проверку Classic.
- `FeedSessionEngine` не менялся (уже фильтрует); Practice/Study/Match не
  затрагивались.
- Гейт `revealed` и debug-assert `due` в `rate()` (SM-001/RM-06) — без
  изменений; новых assert-ов не добавлено: единственная точка входа карточек —
  `start()`, и проверка стоит там.
- Экраны, репозитории, провайдеры, ARB, схема БД, `SPEC.md`, `AGENTS.md`,
  `KNOWN_LIMITATIONS.md` — без изменений. Новых полей, абстракций и зависимостей
  нет.

Итог по production-коду — **одна строка условия** плюс уточнённые комментарии
(итого +5 физических строк в одном файле).

---

## 6. Изменённые production-файлы

| Файл | Текущая роль | Дефект или риск | Планируемое изменение |
|---|---|---|---|
| `lib/ui/review/review_session_engine.dart` | движок Classic: очередь, раскрытие, оценки, Learning/Relearning, Undo | `prebuilt`-план не проверяет `suspended`; приостановленная карточка доходит до Scheduler и записи | проверка `!card.suspended` в фильтре `start()` + комментарии (строки 256–266) |

**Тестовые файлы:**

| Файл | Что сделано |
|---|---|
| `test/unit/ui/review_session_engine_test.dart` | новая группа «F-07/RM-08: prebuilt-план с suspended не доходит до Scheduler» — 3 теста (строки 466–595) |
| `test/widget/review/review_session_screen_test.dart` | группа «план конструктора» дополнена 2 тестами F-07 (строки 957–1023) |
| `test/integration/session_constructor_flow_test.dart` | 1 интеграционный тест F-07 на реальной drift-БД (строки 271–348) |

---

## 7. RED: тесты и причины падений

До production-правки добавлены **6 поведенческих тестов** (3 unit + 2 widget +
1 integration). Все падали assertion-level именно из-за F-07; guard-тестов и
структурных проверок среди них нет.

### 7.1. Unit-движок

```
fvm flutter test --no-pub test/unit/ui/review_session_engine_test.dart
00:00 +31 -3: Some tests failed.   (exit code 1)
```

Три падения в новой группе (файл до последующего форматирования, строки
497/545/581):

```
F-07/RM-08: … suspended из плана не показывается, порядок остальных сохранён
  Expected: <1>
    Actual: <2>

F-07/RM-08: … план только с suspended — пустая сессия без вызовов Scheduler
  Expected: <0>
    Actual: <2>

F-07/RM-08: … граница: suspended с due и future-due активный не доходят
  Expected: <1>
    Actual: <2>
```

Падения — на первом содержательном утверждении (`state.total`): `suspended`
действительно входила в очередь. Фикстуры валидны, файл компилировался,
остальные 31 тест проходили.

### 7.2. Widget-экран и integration

```
fvm flutter test --no-pub --name "F-07" \
  test/widget/review/review_session_screen_test.dart \
  test/integration/session_constructor_flow_test.dart
+0 -3: Some tests failed.   (exit code 1)
```

- **widget «suspended из плана не показывается и не оценивается»**:
  `Expected: no matching candidates / Actual: Found 1 widget with text
  "Приостановленная плановая"` — приостановленная карточка была текущей на
  экране.
- **widget «план только с suspended — сессия пуста, оценок нет»**:
  `Expected: no matching candidates / Actual: Found 1 widget with key
  <'review-reveal'>` — экран предлагал раскрыть приостановленную карточку.
- **integration «устаревший план с suspended не показывает и не пишет
  карточку»**: `Expected: <1> / Actual: <2>` (строки 327) — движок принял
  `suspended`-карточку в очередь на реальной drift-БД.

Все три падения — на поведенческих утверждениях (видимый текст/ключ, число
карточек в очереди), а не на ошибках fixture/мокирования/теста.

### 7.3. Чего RED не делал

Старые assertions не ослаблялись: 31 существующий тест движка и все тесты
widget/integration-файлов проходили как до, так и после; новые тесты ничего не
удаляли и не заменяли. Поведенческий RED здесь возможен и получен — в отличие
от RM-07, «структурная» проверка не понадобилась.

---

## 8. GREEN: подтверждение исправления

После правки §5:

```
fvm flutter test --no-pub --name "F-07" \
  test/unit/ui/review_session_engine_test.dart \
  test/widget/review/review_session_screen_test.dart \
  test/integration/session_constructor_flow_test.dart
00:11 +6: All tests passed!   (exit code 0)
```

После `dart format` прогон повторён: **6 passed, exit 0** (3 unit + 2 widget +
1 integration).

Что подтверждено:

- `suspended`-карточка плана не становится текущей, её текст не появляется на
  экране; план только из `suspended` даёт пустую сессию без кнопки раскрытия;
- `Scheduler` не вызывается для `suspended`: в плане только из приостановленных
  `previewCalls == 0`, `reviewedCardIds` пуст; для доступной карточки прогноз
  запрашивается ровно один раз;
- `ReviewRepository` получает только доступную карточку; на drift-БД для
  `suspended` нет `review_logs`, `state` остаётся `new`, `fsrs_json` не создан,
  `suspended = 1` не снят;
- порядок остальных карточек плана сохранён; future-due по-прежнему
  отбрасывается (SM-001 + F-07 работают вместе);
- существующие prebuilt-тесты не изменены и зелёные (6 тестов группы
  «очередь конструктора (prebuilt, ADR-018): FSRS-eligibility Classic»).

---

## 9. Регрессионные проверки

Целевые наборы определены по фактической цепочке F-07: `SessionPlan` →
`ReviewSessionScreen._load` → `ReviewSessionEngine.start` → `Scheduler`/
`ReviewRepository` → `review_logs`/`cards` → completion/Undo/Time Budget;
соседние режимы и RM-05/RM-06/RM-07 — как проверка, что правка их не задела.

| Прогон | Результат |
|---|---|
| Новые тесты: 3 unit + 2 widget + 1 integration | **6 passed, 0 failed**, exit 0 |
| Целевой набор: `test/unit/ui` + `test/unit/review` + `review_queue_test`, `review_queue_limits_test`, `session_builder_test` + `test/unit/domain/study` + `test/unit/data/{review,session}` + `test/integration` + `test/widget/review` | **1075 passed, 0 failed**, exit 0 (02:42) |
| Соседние режимы и guards: `test/widget/{study,session,navigation,decks}` + `test/guards` | **593 passed, 0 failed**, exit 0 (01:17) |

**Регрессия RM-05 (Study, результаты и Undo):** `test/widget/study/study_results_phases_test.dart`
и unit-тесты Study в целевом наборе — зелёные (входят в 593 и 1075); правка
находится в Classic-движке и не касается результатов фаз.

**Регрессия RM-06 (F-08, гейт reveal):** группа «F-08/RM-06: оценка до
раскрытия ответа не принимается» (4 теста) в `review_session_engine_test.dart` и
3 теста Practice-движка — зелёные: `rate` до `reveal` по-прежнему `false`,
Scheduler/репозиторий не вызываются; проверка RM-08 стоит в `start()` и на гейт
не влияет.

**Регрессия RM-07 (`mounted` после `await`):** группы «RM-07: экран закрыт во
время записи оценки» в `review_session_screen_test.dart` (3) и
`practice_session_screen_test.dart` (3) + guard `session_rate_dispose_test.dart`
— зелёные (входят в 1075 и 593).

Существующие тесты не удалялись и не ослаблялись; production-правка — одна
строка условия в `start()`.

---

## 10. Full offline test и analyzer

| Команда | Результат |
|---|---|
| `fvm flutter test --no-pub --exclude-tags golden,live` | **4798 passed + 1 skipped, 0 failed**, exit code **0** (09:39; по RM-07 было 4792 + 1, дельта **+6** = новые тесты) |
| `fvm flutter analyze --no-pub` | **No issues found!**, exit code **0** (88,4 с) |
| `fvm dart format --output=none --set-exit-if-changed` по 4 изменённым/новым Dart-файлам | **0 changed**, exit code 0 |

`dart format` затронул только добавленные строки трёх тестовых файлов
(сравнение с копией до форматирования: 47/44, 23/22 и 6/10 строк — исключительно
новые тесты); production-файл уже соответствовал форматированию. Пользовательские
hunks не переписаны.

---

## 11. Git-состояние до и после

**До RM-08:** ветка `main`, HEAD `c00a46b`; **520 porcelain entries —
122 `M`, 398 `??`, 0 staged**; `git diff --stat` HEAD — 122 файла,
+18 810/−5 789 (совпало с ожидаемой точкой после RM-07).

**После RM-08** (замер на финальном дереве, включая документы):

- ветка `main`, HEAD `c00a46b` (не менялся);
- **520 porcelain entries — 122 `M`, 398 `??`, 0 staged** (числа не изменились:
  `journal/STATE.md` и `docs/decisions/ADR-018-session-constructor.md` уже были
  `M`, отчёт лежит внутри уже untracked каталога
  `Redesign/session_modes_audit/final/`);
- `git diff --stat` HEAD — 122 файла, **+19 118/−5 768** (замер после
  документации).

Дельта трекаемых строк относительно RM-07: **+308/−21**. Она не равна простой
сумме физических строк (5 production + 129 + 66 + 76 тестовых + запись STATE +
строка ADR), потому что `git diff` считает изменения против HEAD, а вставленный
блок в `review_session_engine_test.dart` меняет LCS-выравнивание файла (часть
вставленных строк сопоставляется с существующими строками HEAD; число
«удалённых» HEAD-строк при этом может уменьшаться). Проверено отдельно:
форматирование изменило только добавленные строки, ни одна ранее существовавшая
строка в трёх тестовых файлах не изменялась и не удалялась.

**Собственные изменения RM-08** (отдельно от ранее существовавших 122 `M` /
398 `??`):

- production: `lib/ui/review/review_session_engine.dart` — одна проверка
  `!card.suspended` в фильтре `start()` + уточнённые комментарии (+5 строк);
- тесты: `test/unit/ui/review_session_engine_test.dart` (+129 строк — группа из
  3 тестов), `test/widget/review/review_session_screen_test.dart` (+66 строк —
  2 теста), `test/integration/session_constructor_flow_test.dart` (+76 строк —
  1 тест);
- документы: `IMPLEMENTATION_RM08_F07.md` (новый), `FINAL_REMEDIATION_PLAN.md`
  (статус RM-08), `journal/STATE.md` (запись этапа),
  `docs/decisions/ADR-018-session-constructor.md` (одна строка аддендума: F-07
  закрыт).

Коммиты, `git add`, `reset`, `clean`, `stash`, push не выполнялись. Файлы вне
своего diff не форматировались; неизвестные файлы не удалялись.

---

## 12. Оставшиеся ограничения

1. **Пользовательского пути к дефекту нет и после исправления.** Конструктор
   (`SessionBuilder._matches`) и `GlobalReviewPlanner` (`ReviewQueue.build`)
   фильтруют `suspended`; F-07 — defense-in-depth для устаревшего/ошибочного
   плана и будущих источников. Поэтому RED воспроизводит дефект на уровне
   движка и экрана с искусственным (устаревшим) планом, а не через штатный UI.
2. **`buriedUntil` в prebuilt-плане по-прежнему не перепроверяется.** Это
   отдельное наблюдение F-10/RM-12: UI сейчас `buriedUntil` не записывает, и
   добавление фильтра изменило бы контракт шире F-07. `buried` не входит в
   критерии приёмки RM-08.
3. **Смена `suspended` во время активной сессии не пересобирает уже созданную
   очередь:** снимок на `start()` (как и во всех режимах; ограничение
   зафиксировано в RM-01 §14.2). F-07 закрывает только вход карточки в сессию.
4. **`rate()` не получил отдельного assert на `suspended`.** Единственная точка
   входа карточек — `start()`; фильтр стоит до `_items`/Scheduler/записи,
   поэтому дублирующая debug-проверка не добавлялась (минимальность правки).
5. **Исторические документы аудита не переписаны:** строка F-07 в
   `FINAL_INTEGRATION_AUDIT.md` и TG-04 в `TEST_COVERAGE_REVIEW.md` остаются
   снимком аудита; актуальный статус — этот отчёт и
   `FINAL_REMEDIATION_PLAN.md` §RM-08. Обновлена только одна строка аддендума
   ADR-018, которая прямо называла F-07 открытой находкой (точечно, без общей
   синхронизации ADR).
6. **`KNOWN_LIMITATIONS.md`, `SPEC.md`, `AGENTS.md` не менялись:** ни одно
   известное ограничение не описывало F-07; исправление — защитная проверка в
   движке без нового архитектурного решения и без изменения продуктовой
   семантики.
