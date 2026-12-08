# ADR-032 — Режимы «Тест» и «Ввод ответа»: общий контроллер, политика FSRS и сравнение ответов

**Дата:** 2026-11-16 · **Итерация:** 7.15 · **Статус:** принято

## Контекст

Владелец: режимов (Классика, Лента, Тренировка) мало; нужно лучшее из Quizlet
(Test, Write), Anki (typing/matching) и Knowt/Brainscape. Требования:

- общие `StudyMode` и контроллер сессии, чтобы новые режимы не дублировали
  очередь/прогресс/итоги;
- **расписание FSRS не искажается:** due-карточки оцениваются в FSRS, карточки
  с `due` в будущем проходятся как Тренировка (без записи в FSRS), в
  `review_logs` добавляется `mode`;
- `AnswerType.classify(card)`, `AnswerMatcher`, `DistractorGenerator` — чистый
  домен с тестами, включая UI-диффы;
- схема БД не меняется без отдельного решения.

Ограничения: локаль только `ru`; никаких мёртвых кнопок; покрытие ≥ 80 %;
`schemaVersion = 1` не трогаем.

## Решение

### 1. Домен

- `lib/domain/study/study_mode.dart` — enum `StudyMode` с `wireName`
  (`test`, `typing`, `match`, `true_false`), `canWriteFsrs`, `writesReviewLog`.
- `study_fsrs_policy.dart` — `isDueForStudy`: новая карточка (`state = new`)
  тоже «due» (первая оценка создаёт расписание, как в Классике); карточка с
  `due` в будущем — тренировка. `shouldWriteFsrs` учитывает поддержку режима.
- `study_queue.dart` — очередь: due и новые (порядок `ReviewQueue`), затем
  будущие `due`; `suspended`/buried исключены.
- `answer_type.dart` — `short_text | number | formula | long_text`; пригодны для
  ввода только короткий текст и число (≤ 60 символов, ≤ 6 слов, без LaTeX и
  переносов).
- `answer_normalization.dart` — Unicode NFC (`unorm_dart`), нижний регистр,
  `ё`→`е`, сжатые пробелы, пунктуация по краям, несколько ответов через
  `/`/`;`, число `3,5 = 3.5`.
- `answer_matcher.dart` — `exact | almost | wrong`, Левенштейн ≤ 1 для ответов
  до 6 символов и ≤ 2 для длинных, посимвольный diff (missing/extra) для UI.
- `distractor_generator.dart` — три неверных ответа из той же колоды и того же
  типа, близких по длине (числа — та же единица и правдоподобная размерность),
  без дублей правильного; позиция правильного — `Random(seed ^ card.id)`;
  принимает `aiDistractors` для колод с малым числом ответов; при нехватке
  возвращает `null` (карточка пропускается).

### 2. Общий контроллер (UI-слой)

`lib/ui/study/study_session_controller.dart`: очередь `StudySessionItem`
(карточка + снимок `SchedulingCard` + флаг `writesFsrs`), индекс, busy,
correct/wrong, undo, `repeatMistakes()`. Для due-карточек — `Scheduler.review` +
`ReviewRepository.recordReview(mode: mode.wireName)`; для остальных —
`PracticeRepository.recordPractice(mode: mode.wireName)` (порт расширен
необязательным `mode`; undo удаляет лог по id). Счётчики и итоги живут в
контроллере, экраны только рендерят.

### 3. Экраны

- `MultipleChoiceScreen`: вопрос + 4 варианта; правильный — зелёный, выбранный
  неверный — красный и правильный зелёный; верный ответ авто-переходит через
  1,2 с (кроме reduce motion), иначе «Далее»; пружинная анимация нажатия и
  haptics (по настройке); клавиши 1–4 и Enter; итоги (точность, ошибки,
  «Повторить ошибки»).
- `TypingScreen`: поле с автофокусом, Enter отправляет; exact → Good, almost →
  Hard + жёлтая плашка «Почти!» и diff, wrong → Again + красная плашка и diff;
  «Я был прав» (undo + повторная запись Good), «Показать ответ» → Again.
  Карточки без пригодного ответа в режим не попадают; пустое состояние
  объясняет причину.
- Лист режимов: «Тест» и «Ввод ответа» с иконкой, описанием в одну строку и
  числом доступных карточек; без подходящих карточек пункт неактивен с
  подсказкой. Маршруты `/decks/:deckId/{test,typing}`; строки — ARB (ru).

## Последствия

- + Единая политика FSRS и журнал `mode` для всех новых режимов.
- + Домен сравнения/дистракторов покрыт unit-тестами; экраны — widget-тестами.
- − ИИ-дистракторы (batch на колоду) реализованы только как вход
  `aiDistractors` генератора: production-источника ИИ и кэша в БД/настройках
  пока нет. Колоды, где меньше 4 подходящих ответов, не получают Тест для этих
  карточек (ограничение L87).
- − `review_logs.mode` не имеет CHECK-ограничения (схема v1): новое значение
  `true_false`/`typing`/`test`/`match` валидно без миграции.
- − `unorm_dart` — новая зависимость (чистый Dart, MIT), проверена pub.dev
  (`0.3.3`, опубликована 2026-10-04) и записана в `docs/dependencies.md`.

## Аддендум (2026-12-06, RM-04): фазы initial/retry, раздельные результаты, Undo и eligibility

§2 описывал только первоначальное прохождение. Ниже — фактический контракт после
SM-002/SM-004/SM-005, RM-01 и RM-05. Решение §«Решение» не переписывается.

### 1. Две фазы одного контроллера

`StudySessionPhase { initial, retry }` (`study_session_controller.dart`). Первый
раунд создаётся в `start()`, каждый вызов `repeatMistakes()` добавляет новый раунд
фазы `retry` по `wrongCards` активного прохода. Контроллер, экраны, счётчики,
итоги и Undo — общие для трёх режимов (Тест/Ввод/Верно-Неверно).

### 2. Право на FSRS фиксируется при создании раунда

`writesFsrs` вычисляется один раз в `_buildRound`:

```dart
writesFsrs: phase == StudySessionPhase.initial &&
            shouldWriteFsrs(card, now, modeSupportsFsrs: mode.canWriteFsrs)
```

| Путь | Условие | `writesFsrs` | Репозиторий | `mode` записи | `scheduled_days` |
|---|---|---|---|---|---|
| Initial, due/new | `phase = initial`, `shouldWriteFsrs` | `true` | `ReviewRepository` | `mode.wireName` | число |
| Initial, future-due | `phase = initial`, тренировка | `false` | `PracticeRepository` | `mode.wireName` | `NULL` |
| Retry (любая карточка) | `phase = retry` — литерально `false` | `false` | `PracticeRepository` | **`practice`** | `NULL` |

Следствия: Scheduler в Retry не вызывается (`assert` в `answer` + счётчик вызовов
в тестах), дневной лимит Retry не расходует, FSRS-статистика повторного вклада не
получает, а расписание карточки не меняется. Запись Retry идёт как
`mode = 'practice'`: это прямое следствие ADR-025 (тренировочная строка без
планирования) — исходный `mode` режима в журнале Retry не сохраняется. Осознанная
граница, а не дефект; менять ли колонку/кодирование — отдельное продуктовое решение
при следующей ревизии ADR-025.

### 3. Eligibility: `suspended`/`buried` не становятся заданием

Единый доменный предикат `isStudyEligible` / `studyEligibleCards`
(`lib/domain/study/study_queue.dart`, RM-01) — единственный источник набора Study:

* очередь режима (`buildStudyQueue`), счётчик доступности в листе режимов
  (`DeckModeAvailability`) и набор кандидатов вариантов ответа используют один и тот
  же набор, поэтому «Доступно: N» совпадает с числом карточек, которые реально
  начнёт сессия;
* `DistractorGenerator`/`buildTrueFalseQuestion` дополнительно отсекают `suspended`
  у задания и у источников вариантов (defense-in-depth): скрытый ответ не может
  стать вариантом или утверждением;
* FSRS-свойства (`due`/`state`/future-due) этим предикатом не подменяются —
  карточка с будущим `due` остаётся допустимой как тренировочная.
* Match имеет собственный предикат `isMatchEligible` (ADR-033, SM-012).

### 4. Раздельные результаты фаз

| Член | Смысл |
|---|---|
| `initialResult` | итог основного прохода; Retry его не пересчитывает (SM-005) |
| `retryResult` | итог **активного** раунда повтора; `null` в фазе initial |
| `retryPhaseResult` | совокупный итог **всех** раундов повтора (сумма `total`/`answered`/`correct`/`wrong`, `wrongCards` — уникальные карточки в порядке первого неверного ответа); `null`, если повтора не было |
| `wrongCards` | ошибочные карточки активного прохода; `wrongCount` отличается от длины списка (одна карточка может ошибиться несколько раз) |

UI (`StudyResultsView`, `study_session_chrome.dart`) после RM-05: лицевой блок —
всегда основной проход, в прокручиваемом теле два подписанных блока («Основной
проход» / «Повторение»), при отсутствии повтора — «Не выполнялось», заголовок списка
ошибок в фазе повтора — «Ошибки повторения». Показатели — существующие
(`testAccuracy`, `studyResultsScore`), новых определений правильного ответа нет.

### 5. Undo: глобальный LIFO с явной целью

Стек `_undoStack` — один на сессию, LIFO **через фазы** (контракт SM-004): при пустом
стеке Retry отменяется последний ответ основного прохода. Точная идентичность записи:
`ReviewUndo` (FSRS) либо `logId` + фактический `mode` (тренировка); для режимов без
журнала — «тихая» запись только в памяти. Порядок — сначала компенсирующая
транзакция БД, затем изменение памяти; ошибка БД не меняет историю. С RM-05 фаза цели
типизирована: `_UndoEntry.phase` → `StudySessionState.undoPhase`
(`null` — истории нет), и UI постоянно показывает её полосой
«Отмена: ответ в основном проходе / в повторении» (`StudyUndoTargetHint`) и
подсказкой/семантикой Undo-кнопки. Второго механизма и фазовой изоляции нет.

**Undo на экране итогов Study отсутствует** — SM-013 распространялся только на
Classic/Practice (ADR-081 §1); индикатор фазы относится к экрану вопроса, где кнопка
есть. Это известное ограничение (KNOWN_LIMITATIONS), а не забытая проводка.

### 6. Дневные лимиты

Study-режимы не ограничивают очередь дневными лимитами, но их настоящие
FSRS-события расходуют день наравне с Classic (ADR-019 §9). Retry, Practice и
future-due-тренировки лимит не расходуют.

### 7. Где подтверждено

`test/unit/ui/study/study_retry_undo_test.dart`,
`test/widget/study/study_retry_undo_flow_test.dart`,
`test/integration/study_retry_undo_flow_test.dart`,
`test/unit/ui/study/study_results_phases_test.dart`,
`test/widget/study/study_results_phases_test.dart`,
`test/integration/study_results_phase_undo_flow_test.dart`,
`test/unit/domain/study/study_eligibility_test.dart`,
`test/widget/decks/deck_modes_study_suspended_test.dart`,
`test/integration/study_suspended_eligibility_test.dart`.
Отчёты этапов: `IMPLEMENTATION_03_STUDY_RETRY_UNDO.md`,
`IMPLEMENTATION_RM01_STUDY_SUSPENDED.md`,
`IMPLEMENTATION_RM05_STUDY_RESULTS_PHASE_UNDO.md`.

