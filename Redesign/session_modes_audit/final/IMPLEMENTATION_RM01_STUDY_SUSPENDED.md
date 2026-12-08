# IMPLEMENTATION RM-01 — Study Modes: suspended-карточки в счётчиках, очереди и вариантах ответа

**Этап:** первый шаг плана исправлений после финального аудита — RM-01
(находка F-01). **Дата:** 2026-12-06, Europe/Moscow.
**Статус:** реализовано; новые тесты, целевая и полная регрессия, `flutter
analyze` зелёные. Коммиты и push не выполнялись; production-схема БД, FSRS,
Retry/Undo и чужие режимы не менялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялись).

Прочитаны перед работой: `AGENTS.md`, `SPEC.md`, `docs/agent-prompt.md`,
`journal/STATE.md`, `FINAL_INTEGRATION_AUDIT.md` (§4, §5 сценарий 6, §7, §9
F-01), `CROSS_MODE_CONTRACT_MATRIX.md` (§1, §4), `TEST_COVERAGE_REVIEW.md`
(TG-01), `DOCUMENTATION_CONSISTENCY.md`, `FINAL_REMEDIATION_PLAN.md` (§1 RM-01),
ADR-025, ADR-032, ADR-033 (включая аддендум SM-012), ADR-044, ADR-079,
`IMPLEMENTATION_01_FSRS_ELIGIBILITY.md`, `IMPLEMENTATION_03_STUDY_RETRY_UNDO.md`,
`IMPLEMENTATION_05_STATISTICS.md`, `IMPLEMENTATION_07_MATCH.md`. Код Study
изучен по рабочему дереву с незакоммиченными правками REDESIGN/SM, а не по
HEAD.

---

## 1. Git до и после

| Параметр | До работы | После работы |
|---|---|---|
| `git status --short` | **493** строки: 109 `M`, 384 `??`, 0 staged | **501** строка: 114 `M`, 387 `??`, 0 staged |
| Ветка / HEAD | `main` / `c00a46b…` | не менялись |
| Staged | 0 | 0 (`git diff --cached` пуст) |
| Коммиты / push | нет | не выполнялись; `add/reset/clean/stash/checkout` не вызывались |
| Удалённые/переименованные | 0 | 0 |

Прирост `git status` — ровно файлы этапа: +5 `M` (три чистых доменных файла и
два существующих теста Study), +3 `??` (новые тестовые файлы). Каталог
`Redesign/` уже был untracked, поэтому этот отчёт не изменил счётчик.

**Пользовательские изменения до начала** (REDESIGN-04…30, CF-39/CF-40,
SM-001…SM-013): изучены по `git status`/`git diff` до правок и **сохранены**.
Пять целевых производственных файлов уже были изменены (REDESIGN-17:
`multiple_choice_screen.dart`, `typing_screen.dart`, `true_false_screen.dart`,
`study_session_controller.dart`; SM-012: `deck_modes_sheet.dart`,
`match_game.dart`) — правки RM-01 точечные, поверх них; diff этих файлов
по-прежнему содержит чужие хунки. Массовых git-операций не было.

---

## 2. Подтверждённая причина F-01

Формулировка аудита (FINAL_INTEGRATION_AUDIT §9.1 F-01) подтверждена на
текущем коде в трёх проявлениях одной причины:

1. `DeckModeAvailability.fromCards` (`lib/ui/decks/deck_modes_sheet.dart`)
   считал `testCount`, `typingCount`, `trueFalseCount` по **полному** списку
   колоды; `matchableCount` уже использовал `isMatchEligible`.
2. `DistractorGenerator.buildQuestion(card, cards)` и
   `buildTrueFalseQuestions(cards: cards)` получали полный список: ответ
   suspended-карточки мог стать вариантом «Теста» или утверждением
   «Верно/Неверно».
3. Сами генераторы (`distractor_generator.dart`,
   `true_false_question.dart`) не проверяли `suspended` ни у задания, ни у
   карточки-источника.

**Что уже было корректно (не переписывалось):**

- Фактическая очередь Study: `StudySessionController.start()` строит её только
  через `buildStudyQueue`, который исключал `suspended` и `buriedUntil > now`.
  RED-тесты «сессия `1 / 5`» и «Retry без suspended» прошли **до** правки —
  см. §10.3.
- Retry (`repeatMistakes`) берёт `wrongCards` активного прохода — подмножество
  уже отфильтрованной очереди; Undo не возвращает карточки в очередь.
- Match — собственный предикат `isMatchEligible` (SM-012, ADR-033).
- Classic/Feed/Practice/конструктор — собственные фильтры `suspended`
  (`ReviewQueue`, `SessionBuilder._matches`, `buildBrowseQueue`,
  `PracticeQueue`).

---

## 3. Исследование путей до изменения

| Путь | Источник карточек | Фильтры | Suspended | Итог |
|---|---|---|---|---|
| Счётчик Test | `deckCardsProvider` (стрим) / `watchCards().first` → `fromCards` | `AnswerTypes.isChoice` + `buildQuestion != null` | **не фильтровался** | счётчик завышал, лист обещал недоступное |
| Счётчик Typing | те же | `isTypable` | **не фильтровался** | то же |
| Счётчик True/False | те же | `hasTrueFalseAlternative(card, cards)` | **не фильтровался** | то же |
| Целевая очередь | экран → `StudySessionController.start` → `buildStudyQueue` | suspended + buried + порядок `ReviewQueue` | фильтровался | корректен |
| Distractors Test | экран → `generator.buildQuestion(card, cards)` | тип/длина/числа/дубли | **не фильтровался** | suspended мог стать вариантом |
| True/False alternatives | `buildTrueFalseQuestions(cards: cards)` | тип ответа/непустой/не равен правильному | **не фильтровался** | suspended мог стать утверждением |
| Match | `MatchGame.build` | `isMatchEligible` | фильтровался | корректен (SM-012) |
| Classic/Feed/Practice/глобальное повторение | доменные очереди | собственные предикаты | фильтровался | не менялись |

Точек вычисления доступности ровно две, обе используют один factory:
`deck_screen.dart:652-655` (стрим `deckCardsProvider`, всегда свежий снимок) и
`decks_screen.dart:326-329` (`watchCards(deckId).first` на момент нажатия).
Других счётчиков/превью Study-режимов в приложении нет; конструктор Study не
обслуживает. Поэтому исправление одного factory закрывает весь UI.

Обходных путей построения очереди Study нет: `prebuilt` этот режим не
использует; `Retry` и `Undo` работают с уже отфильтрованным набором.

---

## 4. Единый контракт Study eligibility

Добавлен в домен `lib/domain/study/study_queue.dart` — рядом с очередью, без
новых абстракций:

```dart
bool isStudyEligible(Card card, DateTime now);          // suspended || buried → false
List<Card> studyEligibleCards(List<Card> cards, {required DateTime now});
```

`buildStudyQueue` теперь использует `studyEligibleCards` вместо прежнего
inline-фильтра — поведение очереди идентично (тест `study_queue_test` и новые
тесты не менялись/не ослаблялись).

**Композиция свойств (не подменяют друг друга):**

- `isStudyEligible` — скрыта ли карточка (suspended/buried);
- `AnswerTypes.isChoice` / `isTypable` — годится ли карточка как задание
  режима;
- `buildQuestion != null` / `hasTrueFalseAlternative` — хватает ли допустимых
  источников вариантов;
- `isDueForStudy` / `shouldWriteFsrs` — FSRS-политика (due/new/future-due) —
  **не менялась**.

Suspended/buried не влияют на `due`, `state`, `fsrs_json` и на решение
«писать ли FSRS»: карточка с будущим `due` по-прежнему тренировочная, due/new —
FSRS. Это закреплено тестами §9 (сценарии 6–8).

---

## 5. Согласованность UI и движка

| Место | Было | Стало |
|---|---|---|
| `DeckModeAvailability.fromCards` | полный список | `studyEligibleCards(...)`; test/typing/trueFalse считаются по нему, варианты строятся из него же; `matchableCount` — по-прежнему `isMatchEligible(cards)` |
| `MultipleChoiceScreen._load` | `queue` из полного списка, `buildQuestion(card, cards)` | `eligible = studyEligibleCards`, очередь и варианты — из `eligible` |
| `TypingScreen._load` | `typable` из полного списка | `typable` из `eligible` |
| `TrueFalseScreen._load` | вопросы из полного списка | вопросы и очередь из `eligible` |
| `StudySessionController.start` | `buildStudyQueue` | без изменений (тот же фильтр, теперь через общий helper) |

Следствие: `typingCount == buildStudyQueue(typable).length == state.total`
сессии, `testCount ==` числу вопросов, которые реально покажет «Тест»,
`trueFalseCount ==` числу вопросов режима. Счётчик пересчитывается при каждом
открытии листа: экран колоды держит свежий снимок в стриме
(`deckCardsProvider`), экран списка колод читает карточки в момент нажатия.
После изменения `suspended` следующий лист показывает новое число; внутри
открытого листа пересчёта нет (лист — снимок, как и раньше).

Ограничение активной сессии: очередь — снимок на `start()`
(`buildStudyQueue` один раз). Приложение не подписывается на изменения
карточек во время сессии — так же ведут себя Classic/Feed/Practice/Match.
Сложная синхронизация не внедрялась (требование RM-01), семантика сохранена и
зафиксирована здесь.

---

## 6. Distractors и True/False alternatives

- Вызывающий слой передаёт генераторам только Study-eligible набор, поэтому
  suspended **и** buried не дают вариантов; счётчик и очередь считаются по
  тому же набору (`DeckModeAvailability` и экраны).
- Defense-in-depth в домене: `buildQuestion` возвращает `null` для
  suspended-задания и пропускает suspended-карточки при выборе дистракторов;
  `buildTrueFalseQuestion`/`hasTrueFalseAlternative` возвращают `null`/`false`,
  `_alternativeAnswer` пропускает suspended. Даже если будущий вызов передаст
  сырой список, скрытый ответ не раскроется.
- AI-дистракторы (`aiDistractors`) остаются резервом «Теста» при малом числе
  подходящих ответов, но не легализуют suspended: при нехватке допустимых
  кандидатов вопрос не строится. Production-источника ИИ-дистракторов
  по-прежнему нет (L87) — поведение не менялось.
- Дубликаты: «Тест» дедуплицирует варианты по нормализованному тексту, suspended
  не обходит проверку; «Верно/Неверно» сравнивает альтернативу с правильным
  ответом напрямую (как раньше), но suspended отсечён до сравнения.
- Недостаток кандидатов: `buildQuestion == null` / `buildTrueFalseQuestion ==
  null` — карточка **не включается** ни в очередь, ни в счётчик. Fallback через
  suspended невозможен: suspended-источники отсечены и на входе генератора, и в
  самом генераторе.

---

## 7. Пустые и недостаточные наборы

| Случай | Поведение |
|---|---|
| все карточки suspended | `testCount = typingCount = trueFalseCount = 0`; плитки листа неактивны с существующими причинами |
| часть suspended | счётчик = активные; сессия = ровно счётчик |
| после фильтрации мало карточек для Test | 0 вопросов → режим недоступен (существующая политика L87), прямой маршрут — существующее пустое состояние `testEmptyTitle/testEmptyMessage` |
| после фильтрации мало для True/False | 0 вопросов → недоступен, пустое состояние `trueFalseEmptyTitle/trueFalseEmptyMessage` |
| «Ввод ответа» без typable | недоступен, пустое состояние `typingEmptyTitle/typingEmptyMessage` |
| пустой ответ/длинный ответ | отсеиваются существующими `AnswerTypes` (как раньше) |
| смешанные типы | считаются только подходящие типы; дистракторы того же типа |

Новые строки локализации не добавлялись.

---

## 8. Файлы

**Production (7):**

| Файл | Роль |
|---|---|
| `lib/domain/study/study_queue.dart` | единый Study eligibility: `isStudyEligible`/`studyEligibleCards`; `buildStudyQueue` использует helper |
| `lib/domain/study/distractor_generator.dart` | suspended не задание и не источник дистрактора |
| `lib/domain/study/true_false_question.dart` | suspended не задание и не альтернатива |
| `lib/ui/decks/deck_modes_sheet.dart` | счётчики Study и источники вариантов по eligible-набору; Match не тронут |
| `lib/ui/study/multiple_choice_screen.dart` | варианты и очередь «Теста» по eligible-набору |
| `lib/ui/study/typing_screen.dart` | typable-очередь по eligible-набору |
| `lib/ui/study/true_false_screen.dart` | вопросы и очередь True/False по eligible-набору |

**Tests (6):** новые `test/unit/domain/study/study_eligibility_test.dart`,
`test/widget/decks/deck_modes_study_suspended_test.dart`,
`test/integration/study_suspended_eligibility_test.dart`; расширены
`test/unit/ui/deck_mode_availability_test.dart`,
`test/unit/domain/study/distractor_generator_test.dart`,
`test/unit/domain/study/true_false_question_test.dart`.

**Документы (2):** этот отчёт; запись в `journal/STATE.md`. Других изменений
документации/ADR/SPEC нет (RM-17…RM-21 не входят в этап).

`study_session_controller.dart`, `study_fsrs_policy.dart`, `study_mode.dart`,
`match_game.dart`, `DriftCardRepository.cardsByDeck`, репозитории FSRS/лимитов/
статистики, схема БД, миграции — **не изменялись**.

---

## 9. Тесты: покрытие сценариев задания

| Сценарии | Где |
|---|---|
| 1–8 (eligibility/FSRS/purity) | `study_eligibility_test.dart` (13 тестов: сценарии 1–8, boundary buried, общий предикат ×3) |
| 9–16 (счётчики и согласованность) | `deck_mode_availability_test.dart`, группа «Study-режимы (RM-01)» (8 тестов: 9–16) |
| 17–23 (distractors/Retry) | `distractor_generator_test.dart`, группа suspended (17–22); Retry — integration |
| 24–30 (True/False alternatives) | `true_false_question_test.dart`, группа suspended (24–30) |
| 31–38 (widget-доступность/пустые/состав) | `test/widget/decks/deck_modes_study_suspended_test.dart` (8 тестов) |
| Mixed Drift deck + очередь/варианты/Retry | `test/integration/study_suspended_eligibility_test.dart` (4 теста) |

Проверяются не только UI-тексты, но и фактические карточки: идентификаторы
элементов очереди контроллера, наборы ответов-кандидатов в генераторах (по
уникальным текстам ответов), отсутствие записей `review_logs` и изменений
`suspended`-строк на реальной БД.

---

## 10. RED

Команда (до production-правок):

```
fvm flutter test --no-pub test/unit/domain/study/study_eligibility_test.dart \
  test/unit/ui/deck_mode_availability_test.dart \
  test/unit/domain/study/distractor_generator_test.dart \
  test/unit/domain/study/true_false_question_test.dart \
  test/widget/decks/deck_modes_study_suspended_test.dart \
  test/integration/study_suspended_eligibility_test.dart
```

Результат: **34 passed, 27 failed** (exit 1). Все падения — assertion-level, не
ошибки компиляции. Примеры «ожидалось / получено»:

| Тест | Ожидалось | Получено |
|---|---|---|
| 9 Test count | 5 | 7 |
| 10 Typing count | 5 | 7 |
| 11 True/False count | 5 | 7 |
| 12 счётчик = очередь | 5 | 7 |
| 13 все suspended | 0/0/0 | 5/5/5 |
| 14 мало после фильтра | 0 | 4 |
| 15 несколько колод | 6 | 8 |
| 17 suspended-дистрактор | null | `DistractorSet` |
| 18 только допустимые дистракторы | true | false |
| 19 дубликат suspended | без «РИБОСОМА» | `['РИБОСОМА', …]` |
| 20 недостаток | null | `DistractorSet` |
| 21 AI-fallback | null | `DistractorSet` |
| 24/27 нет альтернативы | null | `TrueFalseQuestion` |
| 26 только допустимые утверждения | содержит показанный ответ | `['Ядро', …]` вне набора |
| 28 дубликат «мост» | «Мост» | «мост» из suspended |
| 29 suspended-задание | null | `TrueFalseQuestion` |
| 30 повторная генерация | без `s` | `['a','b','c','s']` |
| widget 31–33/35 | «Доступно: 5» | «Доступно: 7» ×3 |
| widget 34 (все suspended) | плитки выключены | включены |
| widget 38 | без «Гольджи» | «Гольджи» в вариантах |
| widget 34/37 (единственная альтернатива — suspended) | режим недоступен / пустая сессия | режим доступен / вопрос показан |
| integration счётчики | 5 | 8 |
| integration очередь = счётчик | 8 | 5 |
| integration варианты | без suspended-ответов | `['Мембрана','Гольджи']` |

### 10.1. Почему падали именно эти проверки

Причина одна: счётчики/генераторы работали по полному списку колоды, а
`buildStudyQueue` фильтровал suspended. Отсюда «5 активных + 2 suspended» даёт
7 в счётчике, suspended-ответы попадают в варианты, а очередь короче счётчика.

### 10.2. Что прошло в RED (и почему)

- Сценарии 1–8 (`study_eligibility_test`): очередь Study уже исключала
  suspended/buried и не трогала FSRS-семантику — контракт соблюдался.
- Сценарий 22 (ложная пара по тексту): нормализованный дедуп «Теста» уже
  отсекал дубликат правильного ответа — подтверждено, не переписывалось.
- Сценарий 25 (правильная альтернатива): существующий fallback работает;
  проверено, что новый фильтр его не ломает.
- `36. «Тест»/«Ввод ответа»: подготовлено по счётчику` и интеграционный Retry:
  фактическая очередь через `StudySessionController.start` уже фильтровала
  suspended. Эти тесты остаются регрессионными.

---

## 11. GREEN

После минимальных правок те же шесть файлов:

- **65 passed, 0 failed** (61 из RED + 3 теста общего предиката + 1 тест
  buried-границы счётчика). В RED-наборе было 61 тест, в GREEN — 65.

---

## 12. Регрессия

| Проверка | Команда | Результат |
|---|---|---|
| Целевой регрессионный набор | `fvm flutter test --no-pub test/unit/domain/study test/unit/ui test/unit/data/{review,study,session,statistics} test/widget/{study,decks,review} test/integration/{study_retry_undo_flow,study_suspended_eligibility,daily_limits_flow,session_constructor_flow,feed_session_flow,match_session_flow,review_session_flow,statistics_flow,session_undo_after_completion_flow}` | **1272 passed, 0 failed** (3 ошибки путей к несуществующим каталогам `test/unit/domain/{review,session,statistics}` — не тесты; перезапущены правильные файлы ниже) |
| Доменные unit-тесты (правильные пути) | `fvm flutter test --no-pub test/unit/domain/{review_queue_test,review_queue_limits_test,practice_queue_test,session_builder_test,session_config_test,statistics_calculator_test,daily_limits_test,fsrs_scheduler_test}` | **129 passed, 0 failed** |
| Форматирование | `fvm dart format` по 13 изменённым/новым файлам + `--set-exit-if-changed` | **0 changed** (после правок; UI-экраны отформатированы только в своих хунках) |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!**, exit 0 |
| Полный офлайн-набор | `fvm flutter test --no-pub --exclude-tags golden,live` | **4699 passed + 1 skipped, 0 failed**, exit 0 (6:49) |

Golden/live исключены штатными тегами (как baseline). Полный прогон выполнен
на финальном дереве (после последнего теста счётчика).

Один промежуточный прогон на том же дереве дал 4 теста
`test/widget/navigation/global_review_completion_test.dart` со статусом
«did not complete» (таймаут файла под нагрузкой; остальные 4695 зелёные). Файл
не связан с RM-01, изолированно и в повторном полном прогоне он зелёный —
классифицировано как разовый таймаут окружения, а не регрессия. Оба чистых
полных прогона (до и после добавления последнего теста счётчика) — 0 failed.

---

## 13. Границы: что намеренно не менялось

- **F-02** (Time Budget после Undo из completion), **F-03** (результаты Retry в
  UI, кросс-фазовый Undo), **F-04** (`ref` после dispose), **F-05**, **F-06**,
  **F-07** (prebuilt Classic), **F-08** (гейт reveal), **F-09/F-11**
  (продуктовые вопросы), **F-10** (buried в Feed), **F-12…F-17** — не
  исправлялись; это следующие RM-задачи.
- **Тестовые пробелы** TG-02…TG-18 не закрывались; закрыт только TG-01.
- **Документация** D-01…D-21 (RM-17…RM-21) не правилась; `SPEC.md`, ADR,
  `AGENTS.md` не изменялись.
- FSRS-планировщик и интервалы, `ReviewSessionEngine`, Learning/Relearning,
  Retry-политика, Undo-механизм, `DriftDailyUsageRepository`, статистика,
  Feed, Match, Practice, Classic, конструктор, `cardsByDeck`, схема БД и
  миграции — без изменений.
- Match-счётчик в листе использует собственный `isMatchEligible` (не
  переписан), поэтому его поведение прежнее.

---

## 14. Ограничения и наблюдения

1. В predicate Study eligibility включён `buriedUntil > now` — потому что
   `buildStudyQueue` уже исключал отложенные карточки, и счётчик обязан
   совпадать с очередью. UI сейчас не записывает `buriedUntil` (post-MVP
   «Отложить», F-10), поэтому пользовательских изменений сверх suspended нет;
   новых минимальных ограничений режимов не вводилось.
2. Suspended-состояние, изменённое **во время** активной сессии, не пересобирает
   уже созданную очередь: снимок на `start()`, как во всех режимах. Отдельная
   синхронизация не внедрялась (осознанное ограничение RM-01).
3. Генераторы не смотрят `buriedUntil` (нет часов в их контракте): набор
   кандидатов сужает вызывающий слой через `studyEligibleCards`; suspended
   проверяется и там, и в самих генераторах. Это осознанное разделение разных
   свойств, а не дублирование фильтра.
4. Production-источника ИИ-дистракторов нет (L87) — параметр `aiDistractors`
   по-прежнему используется только unit-тестами; его поведение не менялось.
5. Отчёт создан в новом файле
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM01_STUDY_SUSPENDED.md`;
   файла с таким именем не существовало, прежние отчёты аудита не изменялись.

---

## 15. Итог

Suspended-карточка больше не становится заданием Study-режима, не увеличивает
счётчик доступности, не попадает в варианты «Теста» и альтернативы
«Верно/Неверно» и не возвращается через Retry/Undo/AI-fallback. Счётчик,
очередь и генераторы используют один доменный eligibility-контракт
(`studyEligibleCards`), поэтому UI показывает ровно тот набор, который реально
начинает режим. FSRS-политика, дневные лимиты, статистика, Classic/Feed/
Practice/Match и `cardsByDeck` не затронуты. Следующий шаг плана — RM-02
(Time Budget после Undo из completion Classic), в этой сессии он не начинался.
