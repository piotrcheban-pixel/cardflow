# IMPLEMENTATION 01 — FSRS-eligibility в Classic и политика Feed (SM-001, SM-011)

**Этап:** первый этап после аудита (`IMPLEMENTATION_PLAN.md`, этапы 1–2 в части
контракта, без ADR и без дневных лимитов). **Дата:** 2026-12-06, Europe/Moscow.
**Статус:** реализовано, тесты зелёные, коммит/push не выполнялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098` (не менялись).

---

## 1. Исходное состояние и защита пользовательских изменений

| Параметр | До работы |
|---|---|
| `git status --short` | **444 строки**: 77 `M`, 0 staged, 367 `??` — совпадает по составу с `BASELINE.md` |
| SHA-256 porcelain | пересчёт в PowerShell дал `bc16107a…f337ae` вместо `70db2e…d31c` из `BASELINE.md`; состав (444/77/0) идентичен. Расхождение — способ сортировки/окончания строк при пересчёте, не содержимое дерева |
| Пользовательские правки в затрагиваемых файлах | `session_builder.dart` (+`SessionOrigin` в план), `session_plan.dart` (+`origin`, doc REDESIGN-28), `test/unit/domain/session_builder_test.dart` (+ожидание `origin`), `test/widget/review/review_session_screen_test.dart` (REDESIGN: completion/progress/plan API) — все изучены по `git diff` и **сохранены** |
| Файлы вне scope | не редактировались, не удалялись, `git add` не выполнялся |

Проверено, что оба дефекта аудита в текущем коде **воспроизводились** (см. §2–3):
аудит актуален, после него семантика сессий не менялась (только `SessionOrigin`
и редизайн экранов).

Факты до правок (эта же сессия):

- `fvm flutter test --no-pub` по 5 unit-файлам области — **55 passed**;
- 3 integration + 2 widget файла области — **55 passed**;
- `fvm --version` 4.3.2, Flutter 3.47.9, Dart 3.13.7.

---

## 2. SM-001 — подтверждённая причина

Фактическая цепочка «конструктор → Scheduler» (до исправления):

1. `SessionBuilder._matches` (`session_builder.dart:128-157`) фильтрует только
   колоду/suspended/buried/теги/типы/состояния — **`due` не проверяется**.
2. `SessionBuilder._baseOrder` (`:180-200`) ставит все запланированные карточки,
   включая будущие `due`, перед новыми.
3. `SessionBuilder.build` (`:71-89`) выбирает **разминку** из всех
   `state == review` по stability, **без проверки срока**.
4. `SessionBuilder.plan` кладёт этот список в `SessionPlan(mode: classic)`.
5. `SessionConstructorScreen._start` передаёт план через `GoRouter.extra`
   (`session_constructor_screen.dart:259-279`).
6. `ReviewSessionScreen._load` выставляет `prebuilt: plan != null`
   (`review_session_screen.dart:180-205`).
7. `ReviewSessionEngine.start` (`review_session_engine.dart:157-171`) при
   `prebuilt` берёт список **как есть**, без `ReviewQueue`.
8. `ReviewSessionEngine.rate` (`:186-213`) **безусловно** вызывает
   `scheduler.review` и затем `reviewRepository.recordReview`.

Обычный путь (без плана) безопасен: `ReviewQueue.build` фильтрует
`due <= now`/new. Обход возникал именно через **prebuilt**, а также через
**warmup** и через фильтр состояний, который включал future-due.

Существующие тесты закрепляли дефект осознанно и переписаны:

- `test/unit/domain/session_builder_test.dart` — «будущие due входят в фильтр
  «Повторение»», future-карточки в warmup/порядке;
- `test/unit/ui/review_session_engine_test.dart:252-331` — «будущие due не
  отбрасываются», оценка future-карточки пишется в репозиторий;
- `test/widget/review/review_session_screen_test.dart:891-926` — future-due
  показывается и оценивается;
- (не менялся) `test/integration/session_constructor_flow_test.dart` не содержал
  future-сценария — добавлен.

---

## 3. SM-011 — подтверждённая причина

- `StudyMode.canWriteFsrs` возвращал `true` для `feed`
  (`study_mode.dart:48-51`); `writesReviewLog` — `true` для всего, кроме
  `constructor`/`match` (`:45`). Это противоречит ADR-044.
- Единственный потребитель политики — `StudySessionController`
  (`study_session_controller.dart:170-174`): `shouldWriteFsrs(... modeSupportsFsrs:
  mode.canWriteFsrs)`. `FeedSessionEngine` вообще не имеет Scheduler/
  ReviewRepository (интеграционный тест `feed_session_flow_test` доказывает
  отсутствие записей), поэтому дефект **латентный**, но политика не enforced.
- Дополнительный латентный обход: `StudySessionController.answer` писал
  `PracticeRepository.recordPractice(mode: 'feed')` при `writesReviewLog = false` —
  свойство политики нигде не проверялось.

---

## 4. Реализованный контракт

### 4.1. Единый критерий FSRS-доступности

Используется существующий доменный предикат
`isDueForStudy(card, now)` (`lib/domain/study/study_fsrs_policy.dart`), тот же,
что у Study-режимов:

- `state == new` → доступна (первая оценка создаёт расписание);
- `due != null && due <= now` → доступна;
- `due > now` → **недоступна**;
- не-новая карточка без `due` → недоступна (как в `ReviewQueue`).

Граница однозначна: `due == now` доступна, `due == now + 1 µs` — нет
(тест «граница»). Новых `DateTime.now()` в домене не добавлено: `SessionBuilder`
принимает `now`, движок — внедряемый `clock`.

### 4.2. SessionBuilder (конструктор, счётчик «Доступно», warmup)

В `_matches` добавлено:

```dart
if (config.mode == SessionMode.classic && !isDueForStudy(card, now)) return false;
```

Проверка стоит **до** разминки, перемешивания, интерливинга и лимита, поэтому:

- future-due не может попасть в Classic-план ни через один фильтр (включая
  «Повторение» и «Пиявки»);
- **warmup** выбирает только карточки с наступившим `due` (прежний смысл
  «первые — самые лёгкие» сохранён для доступных карточек);
- счётчик «Доступно» и disabled-старт автоматически отражают eligibility
  (ADR-018 §3: «Начать сессию» активна только при ≥1 доступной карточке) —
  новых строк UI не понадобилось;
- `SessionMode.feed` **не ограничивается**: Лента — свободный просмотр
  (ADR-044), future-due остаются в пуле.

### 4.3. ReviewSessionEngine (prebuilt и обычная очередь)

`start()` теперь:

1. собирает базовую очередь (для `prebuilt` — план как есть, для обычной —
   `ReviewQueue.build` с лимитами);
2. **одинаково** фильтрует её по `isDueForStudy(card, now)` до создания
   `ReviewSessionItem`.

Следствия:

- `prebuilt = true` больше не является доказательством пригодности: устаревший
  или ошибочный план не может обойти правило;
- Scheduler и `recordReview` для future-due не вызываются **вовсе** — проверка
  происходит до вычисления расписания и до записи (атомарность по §4.5
  задания), а не после;
- в `rate()` добавлен debug-`assert` инварианта «недоступная карточка не доходит
  до Scheduler» — защита от будущих регрессий;
- обычная очередь не меняет поведение: `ReviewQueue` уже гарантирует
  `due <= now`/new, фильтр — no-op (подтверждено существующими тестами).

Время определяется на этапе `start()` по часам движка (в продакшене —
`DateTime.now`), а не временем сборки плана. Поэтому карточка, у которой срок
наступил между сборкой плана и запуском, обрабатывается; карточка, у которой он
ещё не наступил, — нет.

### 4.4. Что происходит с future-due (ответ на §4.4 задания)

- **Исключаются** из Classic-плана и из Classic-очереди (и из warmup), поэтому
  не меняют `state/fsrs_json/due/step`, не создают `review_logs`, не расходуют
  FSRS-лимиты этим путём.
- **Не удаляются** из БД и не блокируются: остаются в колоде, доступны в Ленте
  (`mode=feed` не фильтруется) и в режимах Study как тренировка по ADR-032.
- **Не вводятся** новые режимы/практика/UI-механики.
- В конструкторе пользователь видит «Доступно: N» без future-due; если
  доступных нет — старт недоступен (существующий паттерн ADR-018 §3).
- Новых ARB-строк и изменений l10n нет.

### 4.5. Политика Feed (SM-011)

| Свойство | Classic | Feed | Practice | Test/Typing/TrueFalse | Match | Constructor |
|---|---|---|---|---|---|---|
| `canWriteFsrs` | true | **false** | false | true | false | false |
| `writesReviewLog` | true | **false** | true | true | false | false |

`StudySessionController.answer` теперь проверяет `mode.writesReviewLog`: режим
без журнала (feed/match) не пишет ни FSRS, ни `review_logs`; undo для такого
ответа согласован (запись не производилась). Для Practice/Test/Typing/
TrueFalse поведение не изменилось. Исторические `mode=feed` в БД не удалялись:
`StudyMode.tryParse('feed')` по-прежнему возвращает `StudyMode.feed`, читатели
`review_logs` не менялись.

---

## 5. Изменённые файлы

**Production (5):**

| Файл | Изменение |
|---|---|
| `lib/domain/session/session_builder.dart` | фильтр Classic по `isDueForStudy` в `_matches`; doc |
| `lib/domain/session/session_plan.dart` | doc: план не гарантирует eligibility, движок перепроверяет (API не менялся) |
| `lib/ui/review/review_session_engine.dart` | фильтр очереди в `start()` до Scheduler/БД; `assert` инварианта в `rate()`; doc |
| `lib/domain/study/study_mode.dart` | `feed → canWriteFsrs=false, writesReviewLog=false`; остальные режимы без изменений |
| `lib/ui/study/study_session_controller.dart` | enforce `writesReviewLog`; `_UndoEntry.silent`; undo не падает для режима без журнала |

**Tests (7):** `test/unit/domain/session_builder_test.dart`,
`test/unit/ui/review_session_engine_test.dart`,
`test/unit/domain/study/study_queue_test.dart`,
`test/unit/ui/study/study_session_controller_test.dart`,
`test/integration/session_constructor_flow_test.dart`,
`test/widget/session/session_constructor_screen_test.dart`,
`test/widget/review/review_session_screen_test.dart`.

`study_session_controller.dart` и его тест добавлены к списку «предполагаемых»
файлов задания: это единственная точка применения `StudyMode`-политики, и без
неё `writesReviewLog` остаётся неисполняемым контрактом (см. §3). Прочие файлы
вне списка не менялись.

---

## 6. Тесты

### 6.1. Добавлено/переписано

Classic / конструктор:

1. builder: `select`/`build`/`plan` — new и наступивший `due` входят,
   future-due — нет (несколько колод, пустые фильтры, смешанный пул);
2. builder: граница `due == now` / `+1 µs`;
3. builder: недоступность не зависит от состояния (`learning`, `relearning`,
   `review` без `due`);
4. builder: лимит карточек не расходуется future-due;
5. builder: пустая очередь/план, если все карточки в будущем;
6. builder: warmup не берёт future-due, берёт due-карточки по stability;
7. builder: фильтр «Повторение» и «Пиявки» не возвращают future-due в Classic,
   а в Feed — возвращают;
8. engine: `prebuilt` с future-due → карточка не входит, Scheduler не вызван
   (counting fake: `review` 0, `preview` 0 для пустой сессии), `review_logs` 0;
9. engine: только future-due → пустая сессия без вызовов Scheduler;
10. engine: граница `due == now` допускается;
11. engine: план, собранный до наступления срока, — доступность по часам
    запуска сессии;
12. engine: due-карточка в `prebuilt` по-прежнему оценивается и пишется;
13. engine: обычная очередь (без prebuilt) — прежнее поведение ADR-008;
14. integration: constructor → Classic-план без future-due; устаревший план с
    future-due не меняет `cards`/`review_logs` на реальной drift-БД;
15. widget конструктора: future-due не входит в «Доступно» и в PLAN; только
    future-due → старт недоступен;
16. widget классики: future-due из плана не показывается и не оценивается;
    план только из future-due → пустая сессия без оценок.

StudyMode / Feed:

17. `StudyMode`: `feed=false/false`, `practice=false/true`,
    `match=false/false`, `constructor=false/false`,
    `classic/test/typing/trueFalse=true/true`; `tryParse('feed')` работает;
18. `StudySessionController` + `StudyMode.feed`: ни FSRS, ни журнала, undo
    согласован;
19. существующие Feed-тесты (engine unit + integration) не менялись и
    подтверждают «просмотр и раскрытие не создают FSRS-записей».

Ни одно утверждение не ослаблено: переписанные «дефектные» тесты проверяют
**более сильный** контракт (future-due отсутствует; Scheduler не вызван ни разу —
counting fake; в БД нет строки `review_logs` и не меняются `cards`). Новых
`skip`/`ignore` нет; удалённых тестов нет (+17 к полному набору).

### 6.2. RED (до реализации)

Команда: 7 файлов (unit + integration + widget), вывод сохранён в журнале
прогона.

**Результат: 16 failed / 97 passed.** Все падения — новые контрактные
assertions; ни одного падения в непереписанных регрессиях. Примеры
(assertion-level):

- `фильтры состояния…` — expected `['review-due']`, actual
  `['review-due','review-future']`;
- `select: новые и наступившие due…` — expected `['due','boundary','new']`,
  actual `['due','boundary','future','new']`;
- `граница: due == now…` — expected `['at']`, actual `['at','after']`;
- `разминка не обходит FSRS-eligibility` — expected `['learned-due']`,
  actual `['learned-future','learned-due']`;
- engine prebuilt — expected `total 1`, actual `2` (future показан), и
  `total 0`, actual `1` у only-future;
- StudyMode — `Expected: false, Actual: true` (feed.canWriteFsrs);
- controller feed — `Expected: false, Actual: true` (practice-запись создана);
- integration — expected `['due','fresh']`, actual `['due','future','fresh']`;
- widget конструктора — `Доступно карточек: 1` не найден (было 2);
- widget классики — future-вопрос найден / сессия не пустая.

### 6.3. GREEN

Тот же набор: **117 / 117 passed**, exit 0.

---

## 7. Проверки (эта же сессия)

| Проверка | Команда | Результат |
|---|---|---|
| Целевые новые/изменённые | `fvm flutter test --no-pub` (7 файлов) | **117 passed**, exit 0 |
| Регрессии очередей/Feed/Practice/Study | `fvm flutter test --no-pub` (16 файлов: review_queue, review_queue_limits, practice_queue, feed engine, practice engine, session_config, preset repo, review/feed/daily-limits integration, feed/practice widget, study_modes, match/trueFalse, feed_entry, feed_flip) | **134 passed**, exit 0 |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!**, exit 0 |
| Формат | `fvm dart format` только для 5 изменённых файлов (12 проверялись) | 0 remaining; diff просмотрен, пользовательские hunk'и не переформатированы сверх их собственных правок |
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **4375 passed, 1 skipped, 0 failed**, exit 0, ~7 мин 54 с (baseline: 4358 passed, 1 skipped; +17 тестов, ни один не удалён) |

Golden/live не запускались (исключены штатно, как в baseline). Сборки приложения
не требовались: изменения — домен/движок/политика.

---

## 8. Самопроверка (§6 задания)

| Проверка | Результат |
|---|---|
| Нет обхода Scheduler для future-due | Три пути записи в FSRS: `ReviewSessionEngine` (фильтр в `start`), `StudySessionController` (политика `isDueForStudy`), `PracticeSessionEngine` (FSRS не пишет). Других `scheduler.review`/`recordReview` в `lib/` нет |
| Нет второго пути review log для future-due в Classic | `ReviewSessionEngine.rate` — единственный в Classic; до него недоступная карточка не доходит |
| Warmup не обходит | Warmup работает поверх `select` (уже отфильтрован); тест |
| `prebuilt` не обходит | Фильтр в `start` не зависит от `prebuilt`; тесты engine/integration/stale plan |
| Eligibility по одним правилам | Один предикат `isDueForStudy` в builder и engine; граница `due == now` одна |
| Разрешённые new/due не изменились | Регрессии 134/134; integration `пиявки → …` и review flow зелёные |
| Политика других режимов не изменилась | `practice/test/typing/trueFalse/classic/match/constructor` — значения те же; тест на все значения |
| Лимиты/Retry/статистика не затронуты | Изменений нет; daily_limits_flow и daily usage тесты зелёные |

---

## 9. Сознательно не сделано (границы этапа)

- SM-002 (retry Scheduler на устаревшем снимке), SM-003 (дневные лимиты),
  SM-004/005 (undo/итоги Study), SM-006 (статистика), SM-007 (requeue
  Learning/Relearning), SM-008/009/010 (Feed-циклы/посещения/пул), SM-012
  (Match+suspended) — не трогались.
- Схема БД, миграции, ARB, l10n, `SPEC.md`, существующие ADR — не менялись.
- **ADR-018 §4** («prebuilt не пересобирается, иначе фильтр «Повторение»
  терял бы будущие `due`») теперь устарел в части Classic; нужен уточняющий
  ADR на этапе 1 плана. В рамках этого этапа документ не правился.
- Известное ограничение: если в Classic придёт план **только** из недоступных
  карточек (устаревший/внешний), экран покажет существующее пустое состояние
  «всё повторено», а не отдельное объяснение. Конструктор такой план не создаёт
  (старт недоступен), поэтому новая UI-механика не вводилась.
- `assert` в `rate()` активен только в debug/test — это защита-инвариант, а не
  пользовательская ошибка; основная проверка — фильтр `start()`.

---

## 10. Git

- Коммитов и push нет. `git add` не выполнялся.
- `git status` до: **444 строки** (77 `M`, 0 staged, 367 `??`).
- `git status` после: **452 строки** (85 `M`, 0 staged, 367 `??`) — **+8**
  строк `M` (3 production-файла + 5 тестовых, которые не были изменены до
  этапа; остальные 4 файла области уже имели пользовательские правки).
  Удалённых файлов нет; `Redesign/` остаётся untracked, новый отчёт лежит
  внутри него (porcelain-строка `?? Redesign/` не изменилась).
- Пользовательские изменения сохранены: `SessionOrigin` в builder/plan/тестах,
  REDESIGN-правки экранов и тестов — присутствуют в diff вместе с новыми
  изменениями, откатов/перезаписей не было.
- Финальный `git diff --numstat` по затронутым 12 файлам (`+`/`−`, у 4 файлов
  включает ранее существовавшую пользовательскую часть):

| Файл | + | − |
|---|---:|---:|
| `lib/domain/session/session_builder.dart` | 15 | 1 |
| `lib/domain/session/session_plan.dart` | 21 | 5 |
| `lib/domain/study/study_mode.dart` | 14 | 4 |
| `lib/ui/review/review_session_engine.dart` | 20 | 3 |
| `lib/ui/study/study_session_controller.dart` | 13 | 4 |
| `test/integration/session_constructor_flow_test.dart` | 90 | 0 |
| `test/unit/domain/session_builder_test.dart` | 255 | 18 |
| `test/unit/domain/study/study_queue_test.dart` | 28 | 4 |
| `test/unit/ui/review_session_engine_test.dart` | 191 | 77 |
| `test/unit/ui/study/study_session_controller_test.dart` | 26 | 0 |
| `test/widget/review/review_session_screen_test.dart` | 135 | 20 |
| `test/widget/session/session_constructor_screen_test.dart` | 79 | 0 |

Удалений файлов нет, переименований нет, изменений схемы БД нет.

- Временные логи прогонов (`.dsh-*-phase.log`, `.dsh-full-run.log`) удалены
  после фиксации результатов.
- `journal/STATE.md` не изменялся: по границам этапа (п. 7 задания) разрешены
  только код области и тесты, а постоянный документ этапа — этот отчёт.
