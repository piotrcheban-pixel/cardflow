# TEST_MATRIX — сценарии, текущее покрытие и пробелы

Легенда статусов:

- **PASS** — сценарий реализован и подтверждён существующим тестом;
- **PARTIAL** — часть поведения покрыта, целевая семантика нет;
- **FAIL/GAP** — текущий код не соответствует целевому поведению; существующий
  тест может быть зелёным, потому что закрепляет старое поведение;
- **NOT_TESTED** — поведение есть/отсутствует, но теста нет;
- **OUT_OF_SCOPE** — намеренное ограничение, не требующее исправления без ADR.

Уровни: **U** unit, **W** widget, **I** integration (реальная drift-БД /
production-граф), **G** guard.

---

## 1. Classic

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| CL-01 | Очередь due/new, порядок `due ASC → createdAt ASC → id` | PASS | `test/unit/domain/review_queue_test.dart` | — | очередь ADR-008 | U |
| CL-02 | `suspended` и будущий `buried` исключены | PASS | `review_queue_test.dart:39-53` | — | не входят | U |
| CL-03 | Новая карточка с `due` в прошлом попадает в новые | PASS | `review_queue_test.dart:122-135` | — | порядок due/new | U |
| CL-04 | Дневные лимиты режут due и new отдельно | PASS | `review_queue_limits_test.dart` | — | остаток дня | U |
| CL-05 | Новая карточка текущего дня не блокируется лимитом | PASS | `review_queue_limits_test.dart:94-210` | — | ADR-028 | U |
| CL-06 | `start` строит items, preview, первую карточку | PASS | `test/unit/ui/review_session_engine_test.dart:45-64` | — | старт сессии | U |
| CL-07 | `rate` пишет `review_logs` + `cards` одной транзакцией | PASS | `review_session_engine_test.dart:83-104`; `test/integration/review_session_flow_test.dart` | — | FSRS-транзакция | U/I |
| CL-08 | Ошибка записи не двигает индекс и снимает busy | PASS | `review_session_engine_test.dart:119-134` | — | целостность UI | U |
| CL-09 | Undo одной оценки (LIFO, снимок карточки) | PASS | `review_session_engine_test.dart:136-169`; `daily_limits_flow_test.dart:299-325` | нет теста нескольких Undo подряд | откат последней | U/I |
| CL-10 | Undo после ошибки БД не меняет состояние | PASS | `review_session_engine_test.dart:158-169` | — | атомарность | U |
| CL-11 | Прогресс/позиция в app bar и итог | PARTIAL | `test/widget/review/review_session_screen_test.dart` (разные кейсы) | нет отдельного теста динамического progress | корректный прогресс | W |
| CL-12 | Prebuilt сохраняет порядок плана | PASS | `review_session_engine_test.dart:252-282` | — | ADR-018 | U |
| CL-13 | **Prebuilt Classic не пишет FSRS для будущего `due`** | **FAIL/GAP** | Тесты закрепляют обратное: `review_session_engine_test.dart:308-331`, `review_session_screen_test.dart:907-926` | всё | future не входит/не планируется | U/I/W |
| CL-14 | Конструктор Classic с дефолтными фильтрами не включает future | **FAIL/GAP** | `session_builder_test.dart:147-205` закрепляет включение future review | mode-aware due-фильтр | только due/new | U |
| CL-15 | Warmup Classic не выбирает future `due` | **FAIL/GAP** | `session_builder_test.dart:317-470` (warmup по stability, due не проверяется) | due-фильтр warmup | будущие не планируются | U |
| CL-16 | Learning после Again: повтор в той же сессии | **FAIL/GAP** | нет | repeat queue | карточка возвращается | U/W/I |
| CL-17 | Relearning после Again из review: повтор | **FAIL/GAP** | нет | repeat queue | возвращается | U/W |
| CL-18 | Good/Hard, переводящие в `review`, не возвращаются | **FAIL/GAP** | нет | решение по `outcome.state` | без лишнего повтора | U |
| CL-19 | Несколько повторных шагов одной карточки | **FAIL/GAP** | нет | repeat state machine | 1→2 шаг и т.д. | U |
| CL-20 | Ожидание до следующего шага + «Завершить» | **FAIL/GAP** | нет | waiting screen/timer | экран с временем | W |
| CL-21 | Автопереход, когда due наступил | **FAIL/GAP** | нет | clock + timer | карточка появляется | U/W |
| CL-22 | Возврат из фона пересчитывает время | **FAIL/GAP** | `didChangeAppLifecycleState` отсутствует | lifecycle | время по часам | U/W |
| CL-23 | Итог сессии не теряет pending repeats | **FAIL/GAP** | нет | completion data | показать ожидание/повторы | U/W |
| CL-24 | Undo отменяет добавление в repeat queue | **FAIL/GAP** | нет | queue snapshot | состояние до оценки | U/I |
| CL-25 | Undo B не меняет состояние A | **FAIL/GAP** | нет | snapshot per attempt | A остаётся | U |
| CL-26 | Последовательные Undo (LIFO) в dynamic queue | **FAIL/GAP** | нет | snapshot stack | порядок/индекс/фаза | U |
| CL-27 | Undo после завершения сессии | **FAIL/GAP** (UI) | нет | undo в completion | решение продукта | W |
| CL-28 | Разные типы карточек (cloze/occlusion/LaTeX/images) | PASS | `test/widget/review/*`, `card_markup_session_test`, `classic_latex_overflow_test` | — | рендер/раскрытие | W |
| CL-29 | Оценка до раскрытия запрещена экраном и движком | PASS | `review_session_screen_test` (F1); `review_session_engine_test`/`practice_session_engine_test` (F-08/RM-06) | — | UI-гейт + гейт `rate` в движке | U/W |
| CL-30 | Ошибка БД undo не оставляет частичный UI | PASS | `review_session_engine_test.dart:158-169` | — | busy/индекс | U |

---

## 2. Feed

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| FD-01 | Очередь — все, кроме suspended, `createdAt ASC`, id | PASS | `test/unit/ui/feed_session_engine_test.dart:41-57` | — | ADR-044 | U |
| FD-02 | Prebuilt сохраняет порядок конструктора | PASS | `feed_session_engine_test.dart:46-57` | — | план | U |
| FD-03 | Свайп вверх/вниз — навигация | PASS | `test/widget/review/feed_session_screen_test.dart` | — | PageView | W |
| FD-04 | Тап раскрывает/скрывает ответ | PASS | `feed_session_engine_test.dart:74-99`; `feed_flip_test` | — | tap/flip | U/W |
| FD-05 | Нет кнопок оценок/интервалов | PASS | `feed_session_screen_test.dart:120-146` | — | UI | W |
| FD-06 | Нет `review_logs`/изменения `due/fsrs_json` | PASS | `test/integration/feed_session_flow_test.dart` | — | инвариант | I |
| FD-07 | Нет дневных лимитов | PASS | код + `feed_session_screen_test` | нет прямого теста `DailyUsage` | не читает/не пишет | U/W |
| FD-08 | Пустая колода | PASS | `feed_session_engine_test.dart:110-118`; screen test | — | пустое состояние | U/W |
| FD-09 | Одна карточка: сейчас после свайпа — итог | **PASS (старое) / FAIL для цели** | `feed_session_screen_test.dart:356-381` | цикл/повтор | бесконечно повторяется | W |
| FD-10 | Конец ленты | **PASS (старое) / FAIL для цели** | `feed_session_screen_test.dart:327-381` | конец не должен наступать | нет completion | W |
| FD-11 | Shuffle Bag: каждый цикл — перестановка пула | **FAIL/GAP** | нет | домен + seed | все ровно раз за цикл | U |
| FD-12 | Новый цикл после последней карточки | **FAIL/GAP** | нет | sequence | циклы | U |
| FD-13 | На границе циклов нет той же карточки подряд (пул >1) | **FAIL/GAP** | нет | boundary rule | нет повтора подряд | U |
| FD-14 | Пул из одной карточки повторяется | **FAIL/GAP** | нет | one-card case | повтор | U |
| FD-15 | Seed детерминирует порядок | **FAIL/GAP** | нет | seed | воспроизводимость | U |
| FD-16 | Быстрые свайпы не дублируют/пропускают | **NOT_TESTED** | частично `feed_session_screen_test` | stress/rapid | последовательность | W |
| FD-17 | Возврат назад через границу цикла | **FAIL/GAP** | нет | history | visit восстанавливается | W |
| FD-18 | Раскрытие — по посещению, не по карточке | **FAIL/GAP** | `feed_session_engine_test.dart:74-99` закрепляет по карточке | visit model | второй цикл закрыт | U |
| FD-19 | Новый цикл начинает карточку с закрытым ответом | **FAIL/GAP** | нет | visit model | закрыт | U/W |
| FD-20 | `N cards` — размер пула, не длина ленты | **FAIL/GAP** | `session_builder_test.dart:649-720` (N режет список) | feed plan | бесконечные циклы | U/I |
| FD-21 | Warmup только в первом цикле | **FAIL/GAP** | нет | план/движок | далее без warmup | U |
| FD-22 | Interleave — чередование колод в каждом цикле | **FAIL/GAP** | `session_builder_test.dart:473-589` (один проход) | циклический interleave | чередование | U |
| FD-23 | `shuffle=false` не даёт ложного фиксированного порядка | **FAIL/GAP** | нет | UI/план | объяснение/игнор | W |
| FD-24 | Long text не блокирует вертикальный свайп | PASS | `feed_read_full_test`, `feed_session_screen_test` fling | — | NeverScrollable | W |
| FD-25 | Suspended исключён (direct + plan) | PARTIAL | `feed_session_engine_test.dart:41-57` (direct); `session_builder_test.dart:58-92` (план) | prebuilt-тест `feed_session_engine_test.dart:46-57` прямо ожидает suspended в `prebuilt` | движок не должен доверять плану с suspended; guard/фильтр | U |
| FD-26 | Разные типы карточек в ленте | PASS | `feed_card_view_test`, `card_markup_session_test`, `feed_flip_test` | — | cloze/LaTeX/occlusion/media | W |
| FD-27 | Холодный старт/восстановление ленты | OUT_OF_SCOPE | — | — | зафиксировать ограничение | — |

---

## 3. Test / Typing / TrueFalse

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| ST-01 | Очередь: due/new, затем future | PASS | `test/unit/domain/study/study_queue_test.dart:34-51` | — | ReviewQueue + future | U |
| ST-02 | Suspended/buried исключены | PASS | `study_queue_test.dart:34-51` | — | исключены | U |
| ST-03 | Due/new пишут FSRS с mode режима | PASS | `test/unit/ui/study/study_session_controller_test.dart:46-65`; `study_modes_test.dart` | — | Scheduler + recordReview | U/W |
| ST-04 | Future пишет только PracticeRepository | PASS | `study_session_controller_test.dart:67-88`; `study_modes_test.dart:188-210` | — | без FSRS | U/W |
| ST-05 | Match/Practice не пишут FSRS | PASS | `study_session_controller_test.dart:90-104`; `study_queue_test.dart:92-105` | — | политика | U |
| ST-06 | Undo FSRS-ветки | PASS | `study_session_controller_test.dart:106-121` | `wrongCards` не проверяется | откат | U |
| ST-07 | Undo practice-ветки (mode) | PASS | `study_session_controller_test.dart:123-141` | list/результаты | откат | U |
| ST-08 | Ошибка записи не двигает очередь | PASS | `study_session_controller_test.dart:143-156` | — | busy/индекс | U |
| ST-09 | **Undo восстанавливает `wrongCards`** | **FAIL/GAP** | нет; `study_session_controller_test.dart:106-121` не проверяет | всё | отменённая ошибка исчезает | U |
| ST-10 | **Undo восстанавливает исходные результаты** | **FAIL/GAP** | нет | history | результаты консистентны | U |
| ST-11 | **Retry не пишет FSRS (даже для due/new)** | **FAIL/GAP** | нет; `study_session_controller_test.dart:158-175` только состав | force practice | `PracticeRepository` | U/I |
| ST-12 | Retry не расходует дневной лимит | **FAIL/GAP** | нет | daily usage | 0 | U/I |
| ST-13 | Retry использует актуальное состояние (не stale) | **FAIL/GAP** | нет | обновление snapshot | актуальный due/step | U |
| ST-14 | Retry отделён от первого результата | **FAIL/GAP** | `study_modes_test.dart:212-240` только открывает экран | initial/retry stats | два результата | U/W |
| ST-15 | Первоначальная точность не меняется после retry | **FAIL/GAP** | нет | initial result | неизменна | U/W |
| ST-16 | Undo после retry восстанавливает исходное | **FAIL/GAP** | нет | history | restore | U |
| ST-17 | «Я был прав» не оставляет карточку в ошибках | **FAIL/GAP** | `study_modes_test.dart` (UI only) | wrongCards | удалена | U/W |
| ST-18 | mode записи корректен (`test`/`typing`/`true_false`) | PASS | `study_modes_test.dart`; controller test | — | wire mode | U/W |
| ST-19 | Первый проход FSRS только для due/new; future — training | PASS | см. ST-03/04 | — | политика | U/W |
| ST-20 | Итоги: точность/счёт/ошибки | PASS | `study_modes_test.dart:212-240`; `study_results_*` | retry-разделение | UI | W |
| ST-21 | Undo последнего ответа после завершения | **FAIL/GAP** (UI) | нет | undo в results | решение | W |
| ST-22 | Test options не включают suspended-дистракторы | **NOT_TESTED** | нет | фильтрация пула | не включают | U |
| ST-23 | TrueFalse-альтернативы не из suspended | **NOT_TESTED** | нет | фильтрация пула | не включают | U |
| ST-24 | Дубликат карточки в retry не появляется | PASS (частично) | `wrongCards` дедуп по id | нет теста повторов | один раз | U |

---

## 4. Дневные лимиты

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| LM-01 | Локальный календарный день, границы `[from,to)` | PASS | `test/unit/data/review/daily_usage_repository_test.dart:131-160`; `daily_limits_test` | — | день | U |
| LM-02 | «Новая» = `actual_days IS NULL` для FSRS | PASS | `daily_usage_repository_test.dart:59-99` | — | new/repeat | U |
| LM-03 | Practice исключена | PASS | `daily_usage_repository_test.dart:174-208` | — | 0 | U |
| LM-04 | Real classic FSRS due учитывается как repeat | PASS | `daily_limits_flow_test.dart:265-297` | — | repeat | I |
| LM-05 | New classic учитывается как new | PASS | `daily_limits_flow_test.dart:171-221` | — | new | I |
| LM-06 | **Test practice (`mode=test`) не учитывается** | **FAIL/GAP** | нет | всё | 0 | U/I |
| LM-07 | **Typing practice (`mode=typing`) не учитывается** | **FAIL/GAP** | нет | всё | 0 | U/I |
| LM-08 | **TrueFalse practice (`mode=true_false`) не учитывается** | **FAIL/GAP** | нет | всё | 0 | U/I |
| LM-09 | **Retry practice не учитывается** | **FAIL/GAP** | нет | всё | 0 | U/I |
| LM-10 | Undo возвращает расход | PASS | `daily_limits_flow_test.dart:299-325` | — | +1 | I |
| LM-11 | Retry/FSRS не двойной расход | **FAIL/GAP** | нет | SM-002/SM-003 | 0/1 | I |
| LM-12 | Новые карточки текущего дня не блокируются | PASS | `daily_limits_flow_test.dart:362-408`; `review_queue_limits_test.dart` | — | ADR-028 | U/I |
| LM-13 | Constructor Classic не расходует лимит future | **FAIL/GAP** | нет; SM-001 | future не пишется | 0 | I |
| LM-14 | Feed/Match не расходуют | PASS | код + `feed_session_flow_test` | нет прямого DailyUsage-теста | 0 | U/I |

---

## 5. Статистика

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| SS-01 | Retention 30 дней (rating > 1) | PASS для всех логов | `test/unit/domain/statistics_calculator_test.dart` | фильтра FSRS | зависит от решения | U |
| SS-02 | Heatmap 365 / week 7 | PASS для всех логов | `statistics_calculator_test.dart` | разделения activity/FSRS | зависит от решения | U |
| SS-03 | Weak topics по тегам | PASS для всех логов | `statistics_calculator_test.dart` | FSRS-only/практика | решение | U |
| SS-04 | Forecast due (new/suspended исключены) | PASS | `statistics_calculator_test.dart`; repository test | — | 7 дней | U/I |
| SS-05 | **Retry не дублирует вклад** | **FAIL/GAP** | нет | attempt/FSRS filter | без дубля | U |
| SS-06 | **Practice/Test не искажают retention** | **FAIL/GAP** (цель) | ADR-025 говорит обратное | решение + фильтр | FSRS-only | U/I |
| SS-07 | Исторические `mode=feed` читаемы | PARTIAL | нет | фильтр/пометка | не ломать | U |
| SS-08 | Статистика после Undo | PASS (лог удалён) | `statistics_calculator_test` (косвенно) | нет интеграции | без откатанных | I |

---

## 6. Practice

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| PR-01 | Очередь — все, кроме suspended | PASS | `test/unit/domain/practice_queue_test.dart` | — | ADR-025 | U |
| PR-02 | Оценка пишет `mode=practice`, не меняет cards | PASS | `test/unit/data/review/practice_repository_test.dart` | — | журнал только | U |
| PR-03 | Undo удаляет только practice | PASS | `practice_repository_test.dart:94-168` | — | атомарность | U |
| PR-04 | Не расходует лимит | PASS | `daily_usage_repository_test.dart:174-208` | — | 0 | U |
| PR-05 | Progress/undo в UI | PARTIAL | `test/widget/review/practice_session_screen_test.dart` | нет нескольких undo | корректен | W |
| PR-06 | Последняя оценка после завершения undo | **FAIL/GAP** (UI) | нет | undo в completion | решение | W |
| PR-07 | Background/lifecycle | **FAIL/GAP** | нет | lifecycle | не терять | U/W |

---

## 7. Match

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| MT-01 | 6 пар, таймер, лучший результат | PASS | `test/widget/study/match_and_true_false_test.dart`; `match_game_test` | — | игра | U/W |
| MT-02 | Нет FSRS/`review_logs` | PASS (код) | нет отдельного integration | guard | 0 | U/I |
| MT-03 | Лучшее время сохраняется | PASS | `test/unit/data/study/match_best_store_test.dart` | — | JSON v1 | U |
| MT-04 | **Suspended исключён** | **FAIL/GAP** | нет | фильтр | исключён | U |
| MT-05 | Undo | OUT_OF_SCOPE | — | — | нет функции — нет кнопки | — |
| MT-06 | Разные типы (cloze исключён) | PASS | `match_game_test.dart` | — | — | U |
| MT-07 | Первые 6 карточек, без разнообразия | OUT_OF_SCOPE / improvement | `match_game_test.dart` | — | по ADR-033 | — |

---

## 8. Constructor

| ID | Сценарий | Сейчас | Существующий тест | Чего не хватает | Ожидаемый результат | Уровень |
|---|---|---|---|---|---|---|
| CN-01 | Фильтры колод/тегов/типов/состояний (OR) | PASS | `test/unit/domain/session_builder_test.dart:58-267` | — | ADR-018 | U |
| CN-02 | Suspended/buried исключены | PASS | `session_builder_test.dart:58-92` | — | исключены | U |
| CN-03 | Базовый порядок due/createdAt/id | PASS | `session_builder_test.dart:269-315` | — | ADR-008 | U |
| CN-04 | Warmup до 4 review по stability | PASS (старая) | `session_builder_test.dart:317-471` | due-фильтр для Classic | не future | U |
| CN-05 | Shuffle Fisher–Yates + seed | PASS | `session_builder_test.dart:591-647` | — | воспроизводимость | U |
| CN-06 | Interleave round-robin после shuffle | PASS | `session_builder_test.dart:473-589` | — | ≈50/50 | U |
| CN-07 | Limit cards / minutes | PASS | `session_builder_test.dart:649-721` | feed-семантика пула | N / budget | U |
| CN-08 | Mode classic/feed в плане | PASS | `session_builder_test.dart`; `session_constructor_flow_test` | — | routes | U/I |
| CN-09 | Presets JSON round-trip | PASS | `test/unit/domain/session_config_test.dart`; integration | — | version 1 | U/I |
| CN-10 | Пустой пул/старт недоступен | PASS | `test/widget/session/session_constructor_screen_test.dart` | — | UI | W |
| CN-11 | **Classic-план не содержит future due** | **FAIL/GAP** | `session_builder_test.dart:147-205` закрепляет future | mode-aware фильтр | только due/new | U |
| CN-12 | **Warmup Classic не содержит future** | **FAIL/GAP** | `session_builder_test.dart:317-470` | due-фильтр | только due | U |
| CN-13 | **Feed N = размер пула (бесконечные циклы)** | **FAIL/GAP** | `session_builder_test.dart:649-720` | feed plan | циклы | U/I |
| CN-14 | **Feed warmup только первый цикл** | **FAIL/GAP** | нет | план/движок | первый цикл | U |
| CN-15 | **Feed interleave в каждом цикле** | **FAIL/GAP** | `session_builder_test.dart:473-589` один проход | циклы | чередование | U |
| CN-16 | **Feed shuffle=false объяснён/игнорируем** | **FAIL/GAP** | нет | UI | нет ложного ожидания | W |
| CN-17 | План = фактическое поведение движка | PARTIAL | интеграционные тесты | контракт-тест | совпадение | I |
| CN-18 | Time budget Classic/Feed | PASS | `review_session_screen_test.dart:928-969`; feed tests | background | итог по времени | W |
| CN-19 | Пресет не найден/пустой | PASS | constructor screen tests | — | состояние | W |

---

## 9. Undo (общая матрица)

| ID | Сценарий | Сейчас | Тест | Пробел | Ожидание | Уровень |
|---|---|---|---|---|---|---|
| UN-01 | Classic: одна оценка → undo | PASS | engine test | — | откат | U |
| UN-02 | Classic: несколько undo LIFO | PARTIAL | только одна | нет теста | LIFO | U |
| UN-03 | Classic: undo после добавил repeat | **FAIL/GAP** | нет | snapshot | убрать repeat | U |
| UN-04 | Classic: undo B не меняет A | **FAIL/GAP** | нет | snapshot | A неизменна | U |
| UN-05 | Practice: undo | PASS | engine/repo | несколько | LIFO | U |
| UN-06 | Study: undo FSRS/practice | PASS | controller | — | откат | U |
| UN-07 | Study: undo восстанавливает wrongCards | **FAIL/GAP** | нет | history | исчезает | U |
| UN-08 | Study: undo восстанавливает результаты | **FAIL/GAP** | нет | history | консистентно | U |
| UN-09 | Study: ошибка undo не меняет UI | PASS | controller test (частично) | busy | без частичного | U |
| UN-10 | Undo на completion | **FAIL/GAP** | нет | UI | решение | W |

---

## 10. Фон/восстановление, интеграция

| ID | Сценарий | Сейчас | Тест | Пробел | Ожидание | Уровень |
|---|---|---|---|---|---|---|
| BG-01 | Classic: фон → возврат, время шага пересчитано | **FAIL/GAP** | нет | lifecycle/clock | актуально | U/W |
| BG-02 | Feed: фон → возврат, лимит минут | PARTIAL | timer tests | lifecycle | не терять | W |
| BG-03 | Session cold start | OUT_OF_SCOPE | ADR-018 §5 | — | зафиксировано | — |
| BG-04 | Feed cold start | OUT_OF_SCOPE | ADR-044 | — | зафиксировать | — |
| BG-05 | Полный цикл: конструктор → Classic → БД | PASS/хранит SM-001 | `session_constructor_flow_test` | due-контракт | корректно | I |
| BG-06 | Полный цикл: конструктор → Feed → БД | PASS | `session_constructor_flow_test:176-209` | циклы | бесконечно | I |
| BG-07 | Полный цикл: Test → retry → БД | **FAIL/GAP** | нет | SM-002/3/5 | practice only | I |

---

## 11. Сводка пробелов

- **P0 (до любых новых фич):** CL-13, CL-14, CL-15, ST-11, ST-12, LM-06…LM-09,
  LM-11, LM-13 — исправление данных/лимитов.
- **P1:** UN-03/04/07/08, ST-09/10/13/14/15/16/17, SM-007 (CL-16…CL-26),
  BG-01.
- **P2:** FD-11…FD-23, CN-11…CN-16, SS-05/06, MT-04.
- **P3:** UN-10, BG-03/04, MT-05/07 — решения/документация.

Все существующие тесты, перечисленные как **PASS**, действительно проходят в
текущем рабочем дереве (см. `BASELINE.md`); тесты, закрепляющие **FAIL/GAP**
(CL-13, FD-09/10/18, CN-11/12), зелёные именно потому, что проверяют старое
поведение.
