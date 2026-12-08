# IMPLEMENTATION RM-05 — Study: раздельные результаты фаз и phase-aware Undo (F-03)

**Этап:** шестой шаг финального плана исправлений (`FINAL_REMEDIATION_PLAN.md`, RM-05).
**Дата:** 2026-12-06, Europe/Moscow.
**Статус:** реализовано; новые/целевые/интеграционные тесты зелёные, полный
офлайн-прогон зелёный, `flutter analyze` без замечаний; коммит и push не
выполнялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялись).

---

## 1. Краткий итог

F-03 закрыт без изменения данных и доменных контрактов SM-002/004/005:

- **Результаты.** Лицевой блок итогов Study — всегда результат основного
  прохода (`initialResult`); в прокручиваемом теле листа два различимых блока:
  «Основной проход» и «Повторение». Повторение считается **совокупно по всем
  своим раундам** (`retryPhaseResult`) и не теряется при следующем раунде; если
  повтора не было, блок прямо говорит «Не выполнялось». Показатели — только
  существующие (`testAccuracy`, `studyResultsScore`), без новых определений
  правильного/неправильного ответа.
- **Undo.** Семантика сохранена: глобальный LIFO через фазы (SM-004), точная
  компенсация БД, никакой второй истории. Добавлена типизированная информация
  о цели: `_UndoEntry.phase` фиксируется в момент записи ответа, а
  `StudySessionState.undoPhase` сообщает фазу следующей отменяемой записи.
  UI показывает её постоянно: полоса «Отмена: ответ в основном проходе / в
  повторении» над сценой и подсказка/семантика Undo-кнопки. В пустом Retry
  пользователь видит, что отменяется ответ основного прохода; при пустой
  истории индикатор и кнопка отсутствуют.
- **Границы.** FSRS/scheduler, eligibility, дневные лимиты, механика Retry и
  очередь повторения, Match, Feed, Classic, Practice, Time Budget,
  SessionConfig/SessionPlan, completion RM-03, схема БД/миграции не менялись.
  Новые ARB-строки — 9 ключей, только `ru`.

Цифры: **33 новых теста** (17 unit + 13 widget + 3 integration; RED —
assertion-level), полный офлайн-набор — **4777 passed + 1 skipped, 0 failed**
(exit 0; было 4744 + 1), `analyze` — **No issues found**, `dart format` — 0
изменений по 10 файлам.

---

## 2. Подтверждённые причины F-03

### 2.1. UI результатов получал только активный проход

`MultipleChoiceScreen`, `TypingScreen`, `TrueFalseScreen` передавали в
`StudyResultsView` `state.accuracy` / `state.correctCount` / `state.answeredCount`
— показатели **активного** раунда. После «Повторить ошибки» активным становится
Retry, поэтому лицевой блок «Тест завершён» показывал точность повторения, а
исходный результат исчезал с экрана. Данные при этом были корректны:
`initialResult` введён ещё в SM-005 и Retry его не пересчитывает;
`IMPLEMENTATION_03_STUDY_RETRY_UNDO.md` §5/§13 прямо фиксировал UI-границу
(второй блок не добавлялся). То есть дефект — в проводке UI, а не в модели.

### 2.2. Undo был глобальным LIFO без индикации цели

`StudySessionController.undo` — LIFO через раунды: при пустом стеке Retry
последняя запись принадлежит основному проходу, и Undo корректно её отменяет
(SM-004). Но наружу отдавался только `state.undoCount`; `_UndoEntry` хранил
`roundIndex`, фаза нигде не была типизирована. Шапка (`ClassicStudyAppBar`)
показывала общую подсказку `reviewUndoTooltip` («Отменить последнюю оценку») без
указания прохода. Итог: визуально обычная отмена в пустом Retry фактически
откатывала ответ основного прохода (F-03, `FINAL_INTEGRATION_AUDIT.md` §9.1).

### 2.3. Один список ошибок и один блок на две фазы

`StudyResultsView` имел ровно одну тройку `accuracy/correct/total`, один
заголовок и один список ошибок активного прохода; представления «вторая фаза» и
«второй фазы не было» не существовало. Даже после разделения данных в
контроллере пользователь видел только последний проход.

Доказательство: код до правки (экраны, `StudyResultsView`), `IMPLEMENTATION_03`
§13, `TEST_COVERAGE_REVIEW.md` (строки про SM-005/SM-004: «UI показывает только
активный проход; widget-тестов на два блока нет»).

---

## 3. Прежний и новый контракт результатов Initial/Retry

| Аспект | Было | Стало |
|---|---|---|
| Хранение Initial | раунд 0, `outcomes` → `initialResult` | без изменений (SM-005) |
| Хранение Retry | каждый вызов `repeatMistakes()` создаёт раунд; наружу — `retryResult` **активного** раунда | без изменений; добавлен `retryPhaseResult` — совокупный итог **всех** раундов повтора (`null`, если повтора не было) |
| Лицевой блок | активный раунд (после Retry — повторение) | основной проход: `initialResult.accuracy/correctCount/answeredCount` |
| Второй блок | отсутствовал | «Повторение»: `retryPhaseResult` или «Не выполнялось» |
| Показатели | `testAccuracy(percent)`, `studyResultsScore(correct, answered)` | те же (для каждой фазы), без новых определений |
| Ошибки в лицевом блоке | `Ошибок: N` из ошибок активного прохода | при наличии повтора строка не показывается, чтобы ошибки повторения не приписывались основному проходу; при отсутствии повтора — как раньше |
| Список ошибок | ошибки активного прохода, заголовок «Ошибки» | ошибки активного прохода; в фазе Retry заголовок «Ошибки повторения» |
| `total` vs `answered` | `total` — план раунда, UI-знаменатель — `answeredCount` | сохраняется: совокупный `retryPhaseResult.total` — сумма плановых попыток фазы, UI-знаменатель — `answeredCount` (фактические ответы) |
| Источник истины | `items` + `outcomes` раундов | без изменений; блоки выводятся из истории, rebuild ничего не пересчитывает |

Ключевые места: `lib/ui/study/study_session_controller.dart:250`
(`retryPhaseResult`), `lib/ui/study/study_session_chrome.dart:294`
(`StudyResultsView`), `:542` (`_StudyPhasesBlock`), `:599` (`_StudyPhaseRow`).

Для совокупного повтора `wrongCards` — уникальные карточки фазы в порядке
первого неверного ответа, а `wrongCount` — сами неверные ответы; различие
задокументировано в API. UI список совокупного повтора не рисует (показывает
ошибки активного раунда — те, которые повторит существующая кнопка).

---

## 4. Прежняя и новая семантика Undo

| Аспект | Было | Стало |
|---|---|---|
| Порядок | глобальный LIFO через раунды | без изменений |
| Компенсация | сначала БД (`ReviewUndo` / `logId`+фактический `mode`), затем память | без изменений |
| Второй механизм/история | нет | нет (история — та же `_undoStack`) |
| Фаза цели | не типизирована; `undoCount` без фазы | `_UndoEntry.phase` фиксируется при записи; `StudySessionState.undoPhase` (`null` — истории нет) |
| Индикация в UI | общая подсказка «Отменить последнюю оценку» | постоянная полоса «Отмена: ответ в основном проходе / в повторении» + подсказка/семантика кнопки по фазе |
| Параллельный Undo | контроллер отклоняет при `busy`; кнопка скрыта | без изменений |
| Ошибка БД | состояние и история не меняются | без изменений; `undoPhase` остаётся прежней |

Почему сохранён глобальный LIFO: этого требует действующий контракт SM-004 и
существующие тесты (`study_retry_undo_test`, `study_retry_undo_flow_test`,
`study_retry_undo_flow_test` integration): отмена Retry-попытки, затем
кросс-фазовый переход к ответу основного прохода — часть LIFO-контракта.
Фазовая изоляция изменила бы поведение за пределами F-03 (часть задания §3
прямо разрешает оставить LIFO, если цель Undo явна). Поэтому цель сделана
явной, а не заменена новой историей.

Инварианты, подтверждённые тестами: `next undo` не пропускает записи; двойное
нажатие отменяет одну запись; после отмены индикатор берётся из фактически
следующей записи; Undo пересчитывает итоги именно своей фазы; Undo Retry не
трогает FSRS-запись Initial; Undo Initial через границу фаз снимает пустой
раунд повтора.

---

## 5. Как UI сообщает фазу отменяемого действия

1. **Постоянная полоса над сценой** — `StudyUndoTargetHint`
   (`study_session_chrome.dart:139`), показывается только на экране вопроса,
   когда `state.undoCount > 0 && state.undoPhase != null`:
   - `studyUndoIndicatorInitial` — «Отмена: ответ в основном проходе»;
   - `studyUndoIndicatorRetry` — «Отмена: ответ в повторении».
   Полоса не прокручивается вместе с вопросом (лежит между шапкой и сценой),
   текст 13/18 (`AppTypography.caption`), без `maxLines`/`ellipsis`, переносится;
   `Semantics(container: true, liveRegion: true)` — смена фазы объявляется
   screen reader. Ширина ограничена контентной колонкой Study.
2. **Подсказка/семантика Undo-кнопки** — аддитивный
   `ClassicStudyAppBar.undoTooltip` (`classic_study_app_bar.dart:60,175`):
   Study передаёт `studyUndoTargetInitial` / `studyUndoTargetRetry`,
   Classic/Practice остаются на `reviewUndoTooltip`.
3. **Пустая история** — кнопка Undo отсутствует (существующий контракт
   `undoEnabled`), полоса тоже; `undoPhase == null`.
4. **Итоговый экран** Undo не имеет (Study completion, SM-013 не
   распространялся на Study), поэтому индикатор там не нужен.
5. **Узкие экраны** — тест 320×720 @150 %: полоса целиком в окне,
   `takeException() == null`, текст не обрезан и не уменьшен (проверяются
   `maxLines/overflow/высота`). Адаптивные исправления RM-03 не затрагивались.

---

## 6. Изменённые production-файлы и назначение

| Файл | Назначение |
|---|---|
| `lib/ui/study/study_session_controller.dart` | `_UndoEntry.phase` (типизированная цель, фиксируется при записи); `StudySessionState.undoPhase`; `retryPhaseResult` — совокупный итог всех раундов повтора; политика `writesFsrs`, запись в БД, очередь и LIFO не менялись |
| `lib/ui/study/study_session_chrome.dart` | `StudyUndoTargetHint`; два блока фаз в `StudyResultsView`; заголовок списка ошибок по фазе; правило строки «Ошибок» в лицевом блоке |
| `lib/ui/study/multiple_choice_screen.dart` | лицевой блок из `initialResult`, `retryResult: retryPhaseResult`, полоса фазы, подсказка Undo |
| `lib/ui/study/typing_screen.dart` | то же |
| `lib/ui/study/true_false_screen.dart` | то же |
| `lib/ui/review/classic/classic_study_app_bar.dart` | аддитивный `undoTooltip`; значение по умолчанию прежнее |
| `lib/l10n/app_ru.arb` | 9 аддитивных ключей (фазы, сводка фазы, «Не выполнялось», «Ошибки повторения», цель/индикатор Undo) |
| `lib/l10n/app_localizations.dart`, `lib/l10n/app_localizations_ru.dart` | сгенерированы `fvm flutter gen-l10n` из ARB (проверено: до правки генерация была идемпотентна, хеши совпадали) |

Схема БД, `drift_schemas/`, миграции, доменные `study_*`-файлы, FSRS,
репозитории, статистика, Classic/Feed/Practice/Match и completion — **не
менялись**.

---

## 7. RED: какие тесты падали и почему

RED снят до production-исправления. Чтобы новые тесты падали assertion-level, а
не ошибкой компиляции, в production временно добавлен нейтральный скелет API
(поведение не менялось): `StudySessionState.undoPhase` (всегда `null`),
`retryPhaseResult => retryResult` (активный раунд), параметр
`StudyResultsView.retryResult` (принимался и не использовался). Это тот же
приём, что в `IMPLEMENTATION_03` §9.1; после подтверждения RED скелет заменён
реализацией.

| Набор | Команда | Результат RED |
|---|---|---|
| Unit | `fvm flutter test --no-pub test/unit/ui/study/study_results_phases_test.dart` | **+7 −10** (17 тестов, exit 1) |
| Widget | `… test/widget/study/study_results_phases_test.dart` | **+2 −11** (13 тестов, exit 1) |
| Integration | `… test/integration/study_results_phase_undo_flow_test.dart` | **+1 −2** (3 теста, exit 1) |

### 7.1. Unit — причины падений (assertion-level)

| Тест | Ожидалось | Получено |
|---|---|---|
| «два раунда повтора накапливаются» | `retryPhaseResult.total = 3`, `correct = 2` | `1` / `1` (скелет отдавал активный раунд) |
| «частичный повтор» | `total = 3`, `answeredCount = 2` | `1` / `0` |
| «в пустом повторе цель всё ещё initial» | `undoPhase = initial` | `null` |
| «после ответа повтора цель — retry» | `retry` | `null` |
| «после отмены ответа повтора цель снова initial» | сначала `retry`, затем `initial` | `null` |
| «после отмены последнего ответа истории нет» | до отмены `initial` | `null` |
| «LIFO через границы фаз» | `retry` | `null` |
| «двойное нажатие Undo» | `initial` | `null` |
| «ошибка БД не меняет фазу цели» | `initial` | `null` |

Семь тестов проходили и до правки: данные фаз в контроллере уже были верны для
одного раунда, а `undoPhase == null` до ответов — ожидаемое поведение. Это не
искусственные падения.

### 7.2. Widget — причины падений

11 тестов падали на «Found 0 widgets»: отсутствовали блоки
`study-results-phase-initial` / `study-results-phase-retry`, строки
`studyPhaseSummary(...)`, `studyPhaseNotPerformed`, полоса
`study-undo-target`, тексты `studyUndoIndicator*`; проверки подсказки кнопки не
доходили до `expect`. Два теста проходили: «без истории Undo и индикатор
отсутствуют» и «во время записи Undo недоступен…» — это регрессионные
стражи существующего поведения, не зависящие от нового UI.

### 7.3. Integration — причины падений

«повтор: …» и «Undo повтора…» падали на `state.undoPhase`: ожидалось
`initial`, получено `null`. Третий тест проходил, т.к. проверял только
снятие раунда повтора и `retryPhaseResult == null` после кросс-фазового Undo.

Ни одно падение не было вызвано фикстурой, отсутствующим моком или ошибкой
самого теста: все — расхождение ожидаемого поведения с текущим
production-кодом.

---

## 8. GREEN: какие тесты прошли

| Набор | Команда | Результат |
|---|---|---|
| Новые unit | `… test/unit/ui/study/study_results_phases_test.dart` | **17 / 17 passed** |
| Новые widget | `… test/widget/study/study_results_phases_test.dart` | **13 / 13 passed** |
| Новые integration (Drift) | `… test/integration/study_results_phase_undo_flow_test.dart` | **3 / 3 passed** |
| Целевой Study/Retry/Undo | `test/unit/ui/study test/unit/domain/study test/unit/data/review test/integration/daily_limits_flow_test.dart test/integration/study_retry_undo_flow_test.dart test/integration/study_results_phase_undo_flow_test.dart test/integration/study_suspended_eligibility_test.dart test/widget/study` | **456 / 456 passed**, exit 0 |
| Classic/Practice/completion/navigation | `test/widget/review test/unit/review test/unit/ui test/integration/review_session_flow_test.dart test/integration/session_undo_after_completion_flow_test.dart test/integration/session_time_budget_undo_flow_test.dart test/widget/navigation test/unit/data/session` | **780 / 780 passed**, exit 0 |

Один существующий тест адаптирован к новой компоновке без ослабления:
`test/widget/study/study_results_cta_test.dart` («список ошибок
прокручивается…») — добавлены `ensureVisible(list)` + `pumpAndSettle` перед
прокруткой списка, потому что блоки фаз сдвинули список ниже первого экрана
листа. Все прежние утверждения (позиция/нажатие CTA, прокрутка до последней
карточки, отсутствие исключения) сохранены.

Один новый тест в GREEN-фазе потребовал исправления собственной фикстуры:
«ответ повтора: индикатор называет повторение…» изначально использовал повтор
из одной карточки, поэтому ответ сразу завершал раунд и открывал итоги (экрана
вопроса с Undo уже не было). Фикстура заменена на повтор из трёх карточек —
ожидания и проверяемое поведение не менялись, падение было ошибкой сценария
теста, а не production-кода; в RED этот тест падал по отсутствию индикатора
(assertion-level) до правки сценария.

---

## 9. Регрессионные проверки

- Study/Retry/Undo и домен Study: 456 passed, 0 failed (включая SM-002/004/005
  наборы `study_retry_undo_test`, `study_retry_undo_flow_test` widget и
  integration, `daily_limits_flow_test`, `study_suspended_eligibility_test`,
  RM-01-наборы).
- Classic/Practice/completion/Undo после completion/Time Budget/navigation:
  780 passed, 0 failed (включая `review_session_screen_test`,
  `practice_session_screen_test`, `completion_adaptive_rm03_test`,
  `session_completion_*`, `session_undo_after_completion_flow_test`,
  `session_time_budget_undo_flow_test`).
- Обратная совместимость: публичные члены `StudySessionController` не удалены и
  не переименованы; `retryResult`, `initialResult`, `phase`, `wrongCards`,
  `state.undoCount`, `repeatMistakes`, `answer`, `undo` сохранены.
  `StudyResultsView` получил только необязательный параметр; существующие
  прямые вызовы в тестах не менялись. `ClassicStudyAppBar` — только
  необязательный `undoTooltip`.
- Доменные/репозиторные/FAKE-контракты не менялись; `review_fakes.dart` и
  `decks_fakes.dart` не правились (их API хватило).

---

## 10. Full offline test и analyzer

| Проверка | Команда | Результат |
|---|---|---|
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **4777 passed + 1 skipped, 0 failed**, exit **0**, 8 мин 37 с (база RM-03: 4744 + 1; дельта **+33** — ровно новые тесты) |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!**, exit **0** (после удаления одного неиспользуемого импорта в новом unit-тесте) |
| Формат | `fvm dart format --set-exit-if-changed --output=none` по 10 изменённым Dart-файлам | **0 changed**, exit **0** |

Прогон выполнялся без правок `lib/` и `test/` во время работы; golden/live
исключены штатными тегами. Падений/пропусков сверх существующего одного skip
нет; новых `skip`/`ignore` не добавлялось.

---

## 11. Git-состояние до и после

| Параметр | До работы | После работы |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b…` | не менялись |
| `git status --porcelain` | **508** строк: 114 `M`, 394 `??` | **511** строк: 114 `M`, 397 `??` |
| Staged | 0 (`git diff --cached` пуст) | 0 |
| Удалённые / переименованные | 0 / 0 | 0 / 0 |
| Коммиты / push | — | не выполнялись; `git add`, `reset`, `clean`, `stash`, массовый `checkout` не вызывались |

Прирост porcelain — ровно 3 новых тестовых файла (`??`). Этот отчёт лежит в
`Redesign/session_modes_audit/final/`, а каталог `Redesign/` целиком
неотслеживаемый и в стандартном `git status` показывается **одной** строкой
`?? Redesign/`, поэтому отдельной +1 строки не даёт (до этапа счётчик вёл себя
так же). Все изменённые production/тестовые файлы уже были `M`/`??` до этапа
(пользовательские изменения REDESIGN/CF/SM/RM сохранены; правки RM-05 — только
перечисленные ниже хунки).

### 11.1. Файлы, изменённые RM-05 (отдельно от ранее изменённых)

Production:

- `lib/ui/study/study_session_controller.dart` (файл уже был `M`);
- `lib/ui/study/study_session_chrome.dart` (уже `M`);
- `lib/ui/study/multiple_choice_screen.dart` (уже `M`);
- `lib/ui/study/typing_screen.dart` (уже `M`);
- `lib/ui/study/true_false_screen.dart` (уже `M`);
- `lib/ui/review/classic/classic_study_app_bar.dart` (файл в untracked
  каталоге `lib/ui/review/classic/`);
- `lib/l10n/app_ru.arb` (уже `M`), `lib/l10n/app_localizations.dart`,
  `lib/l10n/app_localizations_ru.dart` (оба уже `M`, перегенерированы).

Тесты:

- `test/unit/ui/study/study_results_phases_test.dart` — **новый**, 17 тестов;
- `test/widget/study/study_results_phases_test.dart` — **новый**, 13 тестов;
- `test/integration/study_results_phase_undo_flow_test.dart` — **новый**, 3 теста;
- `test/widget/study/study_results_cta_test.dart` (уже `??`) — адаптация
  `ensureVisible`, утверждения не ослаблены.

Документы:

- `Redesign/session_modes_audit/final/IMPLEMENTATION_RM05_STUDY_RESULTS_PHASE_UNDO.md`
  — **новый** (этот отчёт);
- `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` (уже `??`) —
  статус RM-05/F-03;
- `journal/STATE.md` (уже `M`) — запись RM-05.

Остальные сотни `M`/`??` рабочего дерева — ранее изменённые пользовательские
файлы REDESIGN/CF/SM/RM; RM-05 их не перезаписывал.

---

## 12. Оставшиеся ограничения и нерешённые пункты

1. **Несколько раундов повтора** показываются совокупно (одна фаза
   «Повторение»); отдельной разбивки по раундам нет. Список ошибок под блоками —
   ошибки активного раунда (именно их повторит существующая кнопка), а не
   объединённый список всех раундов. Это осознанная граница RM-05.
2. **Undo на экране итогов Study отсутствует** (SM-013 не распространялся на
   Study). Индикатор фазы относится к экрану вопроса, где Undo доступен.
3. **Кросс-фазовый Undo остаётся одним нажатием** (глобальный LIFO сохранён по
   контракту SM-004); защита — постоянная видимая фаза + подсказка, а не
   диалог подтверждения. Диалог — отдельное продуктовое решение.
4. **Retry пишется `mode=practice`** и теряет исходный mode в журнале —
   следствие ADR-025/IMPLEMENTATION_03, вне RM-05 (SM-006).
5. **ADR-032** описывает только один проход и «Повторить ошибки»; аддендум о
   двухфазных результатах и phase-aware Undo не добавлялся — это этап RM-04.
6. Совокупный `retryPhaseResult.wrongCards` — уникальные карточки, а
   `wrongCount` — неверные ответы; UI это различие не показывает (список
   совокупного повтора не рисуется). Контракт задокументирован в API.
7. **Полный прогон — локальный Windows**, golden/live исключены штатными
   тегами; на устройстве/CI проверка не выполнялась (вне задачи).
8. Новые ARB-строки — только `ru` (политика проекта), других локалей нет.
