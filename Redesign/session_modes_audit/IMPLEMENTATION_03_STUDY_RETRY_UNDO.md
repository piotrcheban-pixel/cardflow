# IMPLEMENTATION 03 — Retry без FSRS, Undo и раздельные результаты Study (SM-002, SM-004, SM-005)

**Этап:** четвёртый шаг после аудита (`IMPLEMENTATION_PLAN.md`, этап 4).
**Дата:** 2026-12-06, Europe/Moscow.
**Статус:** реализовано; новые/целевые/интеграционные тесты зелёные, полный
офлайн-прогон зелёный, `flutter analyze` без замечаний; коммит и push не
выполнялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялись).

---

## 1. Состояние Git до и после, защита пользовательских изменений

| Параметр | До работы | После работы |
|---|---|---|
| `git status --short` | **455** строк: 88 `M`, 0 staged, 367 `??` (совпадает с `IMPLEMENTATION_02_DAILY_LIMITS.md` §13) | **459** строк: 89 `M`, 0 staged, 370 `??` |
| Ветка / HEAD | `main` / `c00a46b…` | не менялись |
| Staged | нет | нет (`git diff --cached` пуст) |
| Коммиты / push | — | не выполнялись; `git add`, `reset`, `clean`, `stash`, массовый `checkout` не вызывались |
| Удалённые/переименованные файлы | — | нет |

Прирост `git status` — ровно файлы этапа:

- `M lib/ui/study/study_session_controller.dart` (файл уже был `M` до этапа —
  незакоммиченные правки REDESIGN сохранены, изменена только реализация
  контроллера);
- `M test/helpers/review_fakes.dart` (до этапа файл был чистым; добавлен
  `CountingScheduler`);
- `M test/integration/daily_limits_flow_test.dart` (файл уже был `M` после
  этапа SM-003; обновлена одна проверка режима Retry — см. §6.5);
- `?? test/unit/ui/study/study_retry_undo_test.dart` (30 тестов);
- `?? test/widget/study/study_retry_undo_flow_test.dart` (5 тестов);
- `?? test/integration/study_retry_undo_flow_test.dart` (9 тестов).

Файлы предыдущих этапов (`drift_daily_usage_repository.dart`,
`daily_usage_repository_test.dart`, `IMPLEMENTATION_01/02_*.md`,
`AUDIT_REPORT.md` и др.), экраны Study, `StudyMode`, `study_fsrs_policy.dart`,
`study_queue.dart`, `study_session_chrome.dart`, ARB, схема БД, миграции,
статистика — **не изменялись**. Остальные 88 `M`/367 `??` рабочего дерева —
пользовательские изменения REDESIGN/CF — сохранены без откатов и перезаписи.

---

## 2. Подтверждённые причины SM-002, SM-004, SM-005

### 2.1. SM-002 — Retry повторно запускает Scheduler

До этапа (`study_session_controller.dart`, нумерация до правки):

1. `answer()` для неверного ответа клал в `_wrongCards` `item.card` — снимок
   карточки на старт сессии (`:223-225`), а `item.scheduling` — снимок FSRS на
   старт (`:164-179`).
2. `repeatMistakes()` брал `_wrongCards`, очищал `_outcomes`, `_undoStack`,
   `_wrongCards` и вызывал `_initWith(mistakes, now)` (`:156-164`).
3. `_initWith` **заново** вычислял `writesFsrs = shouldWriteFsrs(card, now, …)`
   по старому `due` из снимка (`:166-181`).
4. Для due/new-карточки старый `due` оставался в прошлом → `writesFsrs = true`
   → `answer()` снова шёл в `Scheduler.review` + `ReviewRepository.recordReview`
   (`:197-209`).

Итог: вторая FSRS-запись, второе изменение `due`/`fsrs_json`, повторный расход
дневного лимита. Подтверждено RED-тестом: после Retry счётчик Scheduler
`2` вместо `1`, `ReviewRepository` получает вторую запись.

### 2.2. SM-004 — Undo не восстанавливает список ошибок

`undo()` снимал только `_undoStack` и `_outcomes` (`:238-260`), а `_wrongCards`
(`:133`) был отдельным append-only списком: удаления из него не существовало.
Кроме того, `undo()`:

- жёстко передавал `mode.wireName` в `practiceRepository.undoPractice` — после
  решения о тренировочном Retry фактический mode записи Retry иной;
- слепо уменьшал индекс на 1, не зная фазы/раунда попытки.

### 2.3. SM-005 — Retry теряет исходный результат и undo-историю

`repeatMistakes()` вызывал `_outcomes.clear()` и `_undoStack.clear()`
(`:159-162`). Первоначальные outcomes/точность/список ошибок больше нигде не
хранились, а экраны читают `state.accuracy/correctCount/answeredCount` уже
новой сессии. RED: после Retry `initialResult` пуст, `undoCount` был `0`
вместо `3`, исходная точность `33 %` превращалась в `100 %` (или `50 %` → `0 %`).

---

## 3. Новая модель состояния

`study_session_controller.dart` хранит **упорядоченные раунды**:

- раунд 0 — первоначальное прохождение (`StudySessionPhase.initial`);
- далее — каждый запуск «Повторить ошибки» создаёт новый раунд
  (`StudySessionPhase.retry`).

У раунда (`_StudyRound`) только `items` и `outcomes`; `index`,
`wrongCards`, счётчики и `StudySessionResult` **выводятся** из них. Отдельных
`_outcomes`/`_wrongCards`/«индекса» больше нет — это единственный источник
правды (требование §7.1 задания).

```dart
enum StudySessionPhase { initial, retry }

class StudySessionResult { phase, total, answeredCount, correctCount,
                           wrongCount, wrongCards; accuracy; isCompleted }

class _StudyRound { items; phase; outcomes; index => outcomes.length;
                    wrongCards; result }
```

Публичный API контроллера дополнен (не сломан):

- `phase` — фаза активного раунда;
- `initialResult` — итог раунда 0, живой (пересчитывается при Undo initial);
- `retryResult` — итог активного Retry, `null` в initial;
- `wrongCards` — ошибки **активного** прохода.

Конструктор, `cards`, `mode`, `scheduler`, `reviewRepository`,
`practiceRepository`, `clock`, `start()`, `answer()`, `undo()`,
`repeatMistakes()`, `state` сохранены.

---

## 4. Как разделены первоначальное прохождение и Retry

### 4.1. Право на FSRS фиксируется при создании раунда

`_StudyRound _buildRound(queue, now, {required phase})`
(`study_session_controller.dart:385`):

```dart
writesFsrs: phase == StudySessionPhase.initial &&
    shouldWriteFsrs(card, now, modeSupportsFsrs: mode.canWriteFsrs)
```

В Retry — литерально `false`, политика `shouldWriteFsrs` не вызывается.
`answer()` использует только `item.writesFsrs` и **не пересчитывает** его по
`due`/`state` карточки; в debug стоит `assert`, что Retry-элемент не имеет
права FSRS. Повторная инициализация раунда (новый Retry) снова создаёт элементы
с `writesFsrs = false`; переход между внутренними состояниями Retry не может
вернуть FSRS-политику. Это минимальное изменение существующей архитектуры, без
новой глобальной FSRS-политики.

### 4.2. Пути записи

| Ситуация | Scheduler | ReviewRepository | PracticeRepository | `mode` записи | `scheduled_days` |
|---|---|---|---|---|---|
| Initial, new/due, режим поддерживает FSRS | да | да | — | `mode.wireName` (`test`/`typing`/`true_false`) | число |
| Initial, due в будущем (или режим без FSRS) | нет | нет | да | `mode.wireName` | NULL |
| **Retry (любая карточка)** | **нет** | **нет** | **да** | **`practice`** | **NULL** |
| Режим без журнала (feed/match) | нет | нет | нет | — | — |

`actual_days` Retry — тоже NULL (контракт `DriftPracticeRepository`);
`cards.state/fsrs_json/due/updated_at` не меняются. Дневной FSRS-лимит
(`DriftDailyUsageRepository`, SM-003) считает только `scheduled_days IS NOT NULL`,
поэтому Retry его не расходует; сам репозиторий и его SQL **не менялись**.

### 4.3. Один контракт для трёх режимов

Все три экрана (`MultipleChoiceScreen`, `TypingScreen`, `TrueFalseScreen`)
используют один `StudySessionController`; логика Retry/FSRS не дублируется в
экранах. Экраны не менялись.

### 4.4. Почему для Retry выбран `mode = practice`

- Retry — действие без FSRS, то есть по семантике ADR-025 это **тренировка**;
  `practice` — существующее значение `review_logs.mode`, новых значений enum и
  изменений схемы нет.
- Контракт истории/репозитория это допускает: `DriftPracticeRepository` пишет
  `scheduled_days`/`actual_days = NULL` для любого mode, а undo удаляет запись
  по точному `id` **и** фактическому `mode`.
- Это отделяет тренировочный Retry от запланированных FSRS-событий без
  привязки к имени режима: будущая статистика/аналитика (SM-006) сможет
  единообразно отличать тренировочные строки, не перечисляя
  `test`/`typing`/`true_false`.
- Исходный режим FSRS-записей initial сохранён (`mode.wireName`), поэтому
  история первого прохождения не теряет режим.

Следствие: в `test/integration/daily_limits_flow_test.dart` (этап SM-003)
ожидание «обе строки `mode=test`» заменено на фактический контракт
«initial — `test`, Retry — `practice`; обе без `scheduled_days`». Проверка
«лимит не расходуется» не ослаблена.

---

## 5. Как разделены результаты

- `initialResult` всегда считается по раунду 0: `repeatMistakes()` его не
  очищает и не пересчитывает. Точность/счёт/`wrongCards` первого прохождения
  не зависят от числа и исхода Retry.
- `retryResult` — итог активного Retry (`phase == retry`), `state` —
  показатели **активного** прохода (прогресс, точность текущего раунда).
- Повторная попытка не добавляет вопрос в initial: `initialResult.total` и
  `answeredCount` не меняются.
- Undo initial после начала Retry (LIFO) пересчитывает `initialResult` заново —
  это единственный сценарий, меняющий исходный результат, и он соответствует
  отмене действия пользователя.

**UX-граница:** экраны не менялись и после завершения Retry показывают итог
текущего (Retry) прохода; первоначальный результат сохранён в
`initialResult`, но второй блок на `StudyResultsView` не добавлялся — экраны,
`study_session_chrome.dart` и ARB не входят в разрешённую область этапа.
Разделение данных обеспечено; отображение двух блоков — отдельная UI-задача.

---

## 6. Список ошибочных карточек

- `wrongCards` больше не хранится отдельно: это ошибки **активного раунда**,
  выводимые из `items` + `outcomes` (`_wrongCards` удалён).
- Неверный ответ добавляет карточку в вывод; верный — нет; Undo удаляет
  последний outcome, и карточка автоматически исчезает из `wrongCards`.
- В раунде каждая карточка встречается один раз (очередь из
  `buildStudyQueue`/`wrongCards`), поэтому дублей нет; повторная ошибка внутри
  Retry даёт одну запись в ошибках активного раунда и не меняет initial.
- `repeatMistakes()` берёт **текущий** `wrongCards` активного раунда, а не
  устаревший снимок, и требует завершённости прохода; повторный вызов до
  завершения — no-op. Поэтому Retry не включает карточки, исправленные через
  Undo.
- Повторный Retry после завершённого Retry создаёт новый раунд из его
  оставшихся ошибок; результаты/история предыдущих проходов не смешиваются.

---

## 7. Undo

`_UndoEntry` (`study_session_controller.dart:477`) хранит ровно то, что нужно
для точной отмены:

- `roundIndex` — раунд, в котором сделана попытка (фаза выводится из него);
- `kind` — `fsrs` / `practice` / `silent` (режим без журнала);
- для FSRS — токен `ReviewUndo` (id лога + полный снимок карточки);
- для practice — точный `logId` **и фактический `mode`** записи;
- `wasCorrect` не хранится: при снятии последнего outcome своего раунда
  `wrongCards` выводится уже без этой карточки.

Порядок `undo()`:

1. если стек пуст/идёт запись — `false`;
2. `busy = true`; сначала **компенсирующая операция в БД**:
   `reviewRepository.undoReview(token)` либо
   `practiceRepository.undoPractice(logId, mode: actualMode)`;
3. при ошибке БД состояние памяти не меняется, `busy` снимается, исключение
   пробрасывается (проверено тестами для FSRS и practice);
4. после успеха снимается запись стека; если она относится к предыдущему
   раунду — более поздние раунды не содержат отвеченных попыток (LIFO) и
   отбрасываются, активным становится раунд записи;
5. из активного раунда удаляется последний outcome; `index` выводится как
   `outcomes.length`; очередь и счётчики восстанавливаются.

Так Undo Retry удаляет именно тренировочную строку и не может удалить
FSRS-запись initial; Undo initial при FSRS восстанавливает снимок карточки
(`DriftReviewRepository.undoReview` — одна транзакция). LIFO соблюдается через
фазы: Retry-попытки отменяются раньше initial, переход в Retry историю не
очищает.

---

## 8. Изменённые файлы

| Файл | +/− | Что |
|---|---:|---|
| `lib/ui/study/study_session_controller.dart` | +300/−80 (от HEAD, включая прежние пользовательские правки) | фазы/раунды, `initialResult`/`retryResult`, выводимый `wrongCards`, фиксированный `writesFsrs`, Retry через `PracticeRepository` (`mode=practice`), типизированный LIFO-Undo; конструктор и внешний контракт сохранены |
| `test/helpers/review_fakes.dart` | +32/−2 | `CountingScheduler` — точный счётчик вызовов `Scheduler.review` |
| `test/unit/ui/study/study_retry_undo_test.dart` | новый, 30 тестов | SM-002/004/005 на контроллере (3 режима, due/new, stale-снимок, multi-Retry, Undo, результаты, атомарность) |
| `test/widget/study/study_retry_undo_flow_test.dart` | новый, 5 тестов | Retry/Undo через экраны Тест/Ввод/Верно-Неверно, Scheduler-spy |
| `test/integration/study_retry_undo_flow_test.dart` | новый, 9 тестов | реальная Drift-БД + production-репозитории: FSRS/practice строки, Undo, лимиты |
| `test/integration/daily_limits_flow_test.dart` | одна проверка | ожидание mode Retry: `test` → `practice` (SM-002); смысл SM-003-теста не ослаблен |

**Не менялись:** `drift_review_repository.dart`, `drift_practice_repository.dart`
(их API достаточно — точный `logId`+`mode` уже есть),
`drift_daily_usage_repository.dart`, `study_mode.dart`,
`study_fsrs_policy.dart`, `study_queue.dart`, экраны Study, `study_session_chrome.dart`,
ARB/l10n, `lib/data/db/`, `drift_schemas/`, миграции, статистика, Classic/Feed/
Practice/Match, `journal/STATE.md`, документы предыдущих этапов.

---

## 9. RED → GREEN

### 9.1. RED (до правки production-кода)

Чтобы новые контрактные тесты падали assertion-level (а не ошибкой
компиляции), в контроллер был временно добавлен только **скелет API** с
текущей семантикой: `StudySessionPhase`, `StudySessionResult`, геттеры
`phase`/`initialResult`/`retryResult` поверх существующих
`_outcomes`/`_wrongCards` (поведение не менялось). Затем:

```
fvm flutter test --no-pub test/unit/ui/study/study_retry_undo_test.dart
→ +5 -25: Some tests failed. (30 тестов, exit 1)
```

Упали 25 тестов (все воспроизводят целевые дефекты):

**SM-002 (12):** `test/typing/trueFalse` × «due-карточка — FSRS только в
initial», `test/typing/trueFalse` × «новая карточка — Retry без FSRS»,
«несколько ошибок: массовый Retry не повторяет FSRS», «повторная ошибка внутри
Retry: Scheduler не вызывается», «правильный ответ внутри Retry: Scheduler не
вызывается», «Retry после устаревшего снимка Card не запускает Scheduler»,
«повторная инициализация Retry не включает FSRS», «повторная попытка не меняет
снимок FSRS-полей».

**SM-004 (3):** «неверный ответ добавляет карточку в ошибки, Undo убирает»,
«Undo ошибочной FSRS-записи возвращает токен и ошибку», «Undo Retry удаляет
тренировочную запись, а не FSRS».

**SM-005 (10):** «результат initial сохраняется после `repeatMistakes`»,
«успешный Retry не меняет первоначальную точность», «неуспешный Retry не
меняет первоначальную точность», «результаты Retry считаются отдельно от
initial», «Undo Retry не изменяет исходные outcomes», «Undo initial после Retry
пересчитывает initial и возвращает фазу», «список ошибок соответствует
первоначальным ответам», «Retry не очищает Undo-историю первоначального
прохода», «повторная инициализация Retry не дублирует и не теряет результаты»,
«попытка Retry не считается вопросом первоначального теста».

Представительные «ожидалось / получено» из лога:

| Тест | Ожидалось | Получено |
|---|---|---|
| due Test: `writesFsrs` после Retry | `false` | `true` |
| массовый Retry: вызовов Scheduler | `3` | `6` |
| повторная ошибка в Retry: вызовов Scheduler | `1` | `2` |
| Retry после stale-снимка: вызовов Scheduler | `1` | `2` |
| Undo неверного ответа: `wrongCards` | пусто | `[Card(a)]` |
| `initialResult.accuracy` после успешного Retry | `33` | `100` |
| `initialResult.accuracy` после неуспешного Retry | `50` | `0` |
| `retryResult` в Retry | не `null` | `null` |
| `undoCount` после перехода в Retry | `3` | `0` |
| initial accuracy после Retry одной карточки | `0` | `100` |

**5 тестов проходили уже до правки** — это не искусственные падения, а
корректные контракты, которые код соблюдал: «верный ответ не добавляет ошибку,
Undo восстанавливает итог»; «последовательный Undo двух карточек» (линейная
initial-фаза); «повтор ошибки не создаёт дубль» (старый `_wrongCards`
дедуплицировал по id); «ошибка practice-undo не оставляет частичное
состояние»; «ошибка FSRS-undo не оставляет частичное состояние».

### 9.2. GREEN

| Набор | Команда | Результат |
|---|---|---|
| Новые тесты контроллера | `fvm flutter test --no-pub test/unit/ui/study/study_retry_undo_test.dart` | **30 / 30 passed** |
| Контроллер + новые | `… test/unit/ui/study/study_retry_undo_test.dart test/unit/ui/study/study_session_controller_test.dart` | **39 / 39 passed** |
| Новые интеграционные (Drift) | `… test/integration/study_retry_undo_flow_test.dart` | **9 / 9 passed** |
| Новые widget | `… test/widget/study/study_retry_undo_flow_test.dart` | **5 / 5 passed** |
| Целевой регрессионный набор | `fvm flutter test --no-pub test/unit/ui/study test/unit/domain/study test/unit/data/review test/integration/daily_limits_flow_test.dart test/integration/study_retry_undo_flow_test.dart test/widget/study` | **362 / 362 passed**, exit 0 |

Widget/integration-тесты написаны после GREEN-правки контроллера (их предмет —
проводка экранов и реальная БД). Чтобы доказать, что они не «вакуумные»,
выполнена контролируемая mutation-проверка: в `_buildRound` временно убрано
условие `phase == initial` (регрессия SM-002), прогнаны новые integration +
widget тесты → **+3 −11** (8 integration + 3 widget-теста падают, проходят
только не-Retry сценарии: Undo initial и два Undo/override-теста). Файл
восстановлен побайтово: SHA-256 до/после
`3E2F89671883819D9F37C497572DD92E51AE0C2D2D156CEC9BD3765EAE7DDA62`;
после восстановления 14/14 тестов снова зелёные. Это дополнительная проверка
чувствительности тестов, а не повторная RED-фаза.

---

## 10. Интеграция с дневными лимитами (SM-003)

`DriftDailyUsageRepository` и его SQL не менялись. Новые интеграционные тесты
на реальной БД подтверждают:

- due-карточка initial: одна FSRS-строка (`scheduled_days != NULL`) → расход
  `repeats: 1`; после Retry — `training`-строка (`mode=practice`,
  `scheduled_days/actual_days = NULL`) → расход **не растёт**;
- new-карточка initial: `newCards: 1`; Retry не меняет расход;
- второй Retry не добавляет FSRS-строк;
- Undo Retry оставляет расход initial (`repeats: 1`), удаляя только
  тренировочную строку; Undo initial возвращает `DailyReviewUsage.empty`;
- в трёх режимах (`test`/`typing`/`true_false`) Retry пишет ровно одну
  тренировочную строку и не меняет `cards.fsrs_json`/`due`/`state`.

Существующий SM-003-набор (`unit daily_usage_repository_test` +
`integration daily_limits_flow_test`) проходит полностью (в целевом наборе и в
полном прогоне).

---

## 11. Полный прогон и анализатор

| Проверка | Команда | Результат |
|---|---|---|
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **+4435 ~1: All tests passed!**, exit 0, 8 мин 01 с |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!** (первоначально 2 info об избыточных импортах в `review_fakes.dart` — исправлено) |
| Формат | `fvm dart format --set-exit-if-changed` по 6 изменённым файлам | **0 changed**, exit 0 |

База этапа SM-003: 4391 passed + 1 skipped. Дельта — **+44** (30 unit + 5
widget + 9 integration); удалённых, пропущенных или ослабленных тестов нет,
новых `skip`/`ignore` нет. Golden/live исключены штатным тегом; CI/сборки на
устройствах не запускались (вне задачи).

---

## 12. Проверка критериев приёмки

### FSRS и Retry

- [x] Первоначальная фаза сохраняет существующую FSRS-политику.
- [x] Retry всегда работает без FSRS.
- [x] Scheduler в Retry вызывается строго 0 раз (spy + mutation check).
- [x] ReviewRepository не создаёт FSRS-запись для Retry.
- [x] Retry использует PracticeRepository.
- [x] `scheduled_days` у Retry-записей NULL.
- [x] FSRS-поля карточки не меняются при Retry (БД: `fsrs_json`, `due`,
  `state`, `updated_at`).
- [x] Дневной FSRS-лимит не расходуется повторными попытками.
- [x] Контракт соблюдается в Test, Typing, True/False (unit ×3 режима,
  integration ×3 режима, widget ×3 экрана).

### Результаты

- [x] Первоначальные outcomes сохраняются после `repeatMistakes()`.
- [x] Первоначальная точность не зависит от Retry.
- [x] Результаты Retry отделены (`retryResult`, показатели активного прохода).
- [x] `wrongCards` соответствует фактическим ошибкам активного прохождения.
- [x] Нет дублирования карточек в списке ошибок.
- [x] Повторная инициализация не теряет и не дублирует результаты.

### Undo

- [x] Undo неверного initial-ответа корректирует `wrongCards`.
- [x] Undo верного ответа восстанавливает результат.
- [x] Undo Retry удаляет тренировочную запись, а не FSRS-запись.
- [x] Undo initial работает через ReviewRepository (FSRS-токен).
- [x] Undo восстанавливает очередь и индекс.
- [x] Undo восстанавливает результаты соответствующей фазы.
- [x] LIFO соблюдается, в том числе при переходе Retry → initial.
- [x] Ошибка сохранения/удаления не оставляет частичное состояние.

### Качество

- [x] Новые тесты проходят.
- [x] Регрессионные тесты проходят.
- [x] Интеграционные тесты с Drift проходят.
- [x] Проверка дневных лимитов проходит.
- [x] `flutter analyze` без новых проблем.
- [x] Полный прогон пройден.
- [x] Изменения не выходят за границы задачи.
- [x] Незакоммиченные пользовательские изменения сохранены.

---

## 13. Найденное, но намеренно не исправленное (границы этапа)

- **SM-006 (статистика)** — `DriftStatisticsRepository` по-прежнему читает все
  `review_logs` без разделения FSRS/тренировок; Retry-строки теперь имеют
  `mode=practice`, но статистика их не фильтрует. Не исправлялось.
- **Два блока результатов на `StudyResultsView`** (initial + Retry) не
  добавлялись: экраны/ARB вне разрешённой области этапа. Данные разделены и
  доступны через `initialResult`/`retryResult`; UI показывает активный проход.
- **SM-007 (Learning/Relearning и динамическая очередь Classic)** — следующий
  отдельный этап; не начинался.
- **SM-001/SM-003** — контракты предыдущих этапов не менялись (кроме
  ожидания mode Retry в одном SM-003-тесте, отражающего новый контракт).
- **Документация**: расхождение ADR-033/L88 о лимитах новых режимов и
  `journal/STATE.md` не правились (вне области; отчёт создан отдельно).
- **Лееч-счётчик** (`DriftLeechRepository`) считает `rating=1` из всех mode;
  Retry-Again теперь тоже попадает (как и раньше), это часть SM-006-класса
  вопросов и не менялось.

## 14. Риски и ограничения реализации

- **Кросс-фазовый Undo** (Retry → initial) — намеренное следствие LIFO:
  кнопка Undo в Retry при пустом Retry-стеке отменит последний ответ initial и
  вернёт экран к вопросу первоначального теста. Продуктовый контракт §6.4
  задания это требует; отдельной индикации фазы в UI нет.
- **Несколько Retry-раундов**: API отдаёт `initialResult` и `retryResult`
  активного раунда; результаты предыдущих Retry-раундов не смешиваются, но и
  отдельным списком не выставляются (UI их не показывает).
- **mode=practice для Retry** теряет в журнале исходный режим Retry-попытки
  (`test`/`typing`/`true_false`); для SM-006 это может быть важно — при
  реализации статистики потребуется решение (например, отдельная колонка/поле
  не добавлялись; схема БД не менялась).
- **Атомарность памяти** при успешной БД-компенсации опирается на инвариант
  «index = outcomes.length»; кросс-фазовый переход защищён debug-`assert`.
- Проверка на реальном устройстве/CI не выполнялась: полный прогон — локальный
  Windows, golden/live исключены штатно.
