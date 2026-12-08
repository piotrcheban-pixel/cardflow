# IMPLEMENTATION_RM07 — `mounted` после `await` в `_rate` экранов Classic/Practice (F-04)

**Этап:** RM-07 из [`FINAL_REMEDIATION_PLAN.md`](FINAL_REMEDIATION_PLAN.md).
**Дата:** 2026-12-06.
**Ветка:** `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` (не менялся).
**Статус:** F-04 устранён; коммитов и push нет.

---

## 1. Формулировка F-04 и исходный приоритет

**Источник:** [`FINAL_INTEGRATION_AUDIT.md`](FINAL_INTEGRATION_AUDIT.md) §9.2
(таблица «Архитектурные риски и наблюдения»), строка F-04; §12 «Lifecycle:
остаточные риски F-04»; §15 п.4 «главные остаточные риски». Задача — RM-07 в
[`FINAL_REMEDIATION_PLAN.md`](FINAL_REMEDIATION_PLAN.md) §2 (P2).

> **F-04 · MINOR.** После `await engine.rate` Classic/Practice вызывают
> `_playHaptic` (`ref.read`) без `mounted`; выход во время записи может дать
> обращение к disposed `ref`. Файлы: `review_session_screen.dart:315-345`;
> `practice_session_screen.dart:147-168`. Оценка: латентная гонка; добавить
> `if (!mounted) return;`; тест с `recordGate` (TG-05).

**Исходная оценка серьёзности:** MINOR (латентная гонка, без наблюдаемого
пользовательского симптома). RM-07 в плане отнесён к P2
(«Межрежимные и UX-задачи», строка `RM-05, RM-06, RM-07, RM-08 — UX/защита, P2`),
не блокирует объявление системы готовой к сопровождению.

**Сценарий воспроизведения (по аудиту):** запись оценки идёт в БД (`recordGate`),
пользователь уходит с экрана раньше, чем транзакция завершилась; продолжение
`_rate` выполняется на размонтированном `State`.

**Ожидаемое поведение:** после `await` проверяется `mounted`; haptic и
сообщения не дёргаются на disposed widget; сама запись при этом остаётся в БД
(её откат — следующей сессией, как и раньше).

**Фактическое поведение (на момент RM-07):** проверки `mounted` после `await`
не было; продолжение доходило до `_playHaptic` → `_hapticsEnabled` → `ref.read`
и падало `StateError` от Riverpod; исключение проглатывал тот же `catch`, что
показывает ошибку сохранения, поэтому в UI симптома не было.

**Затронутые режимы/слои/точки входа:** Classic (`ReviewSessionScreen`) и
Practice (`PracticeSessionScreen`); слой UI-экранов над движками
(`ReviewSessionEngine.rate`/`PracticeSessionEngine.rate`). Точки входа — оценка
кнопкой дока и клавишами `1–4` (обе ветки ведут в один `_rate`).

**Связанные документы:**
[`TEST_COVERAGE_REVIEW.md`](TEST_COVERAGE_REVIEW.md) §1 «Таймеры/утечки/dispose —
средний: race «dispose во время rate» (F-04) не покрыт» и §3.1 TG-05 («Нет теста
„dispose экрана во время записи оценки“ (Classic/Practice)», P2);
[`CROSS_MODE_CONTRACT_MATRIX.md`](CROSS_MODE_CONTRACT_MATRIX.md) (контракт
режимов не затрагивается);
[`IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md`](IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md)
§9 («F-04 / RM-07 … открыт (P2)»);
[`IMPLEMENTATION_RM01_STUDY_SUSPENDED.md`](IMPLEMENTATION_RM01_STUDY_SUSPENDED.md),
[`IMPLEMENTATION_RM02_CLASSIC_TIME_BUDGET_UNDO.md`](IMPLEMENTATION_RM02_CLASSIC_TIME_BUDGET_UNDO.md),
[`IMPLEMENTATION_RM03_ADAPTIVE_COMPLETION_CONSTRUCTOR.md`](IMPLEMENTATION_RM03_ADAPTIVE_COMPLETION_CONSTRUCTOR.md),
[`IMPLEMENTATION_RM06_F08.md`](IMPLEMENTATION_RM06_F08.md) §12 — все перечисляют
F-04 как не затронутый этими этапами.

**Критерии приёмки RM-07 (из плана):** после `await` проверяется `mounted`;
haptic/сообщения не дёргаются на disposed widget; запись остаётся в БД.

---

## 2. Подтверждение актуальности дефекта

Дефект **актуален и воспроизведён на уровне кода**; пользовательски
наблюдаемого симптома у него нет — это объяснено ниже и является границей RED
(§7).

1. **Код (рабочее дерево, нумерация до правки).**
   `lib/ui/review/review_session_screen.dart`, `_rate` (метод 369–405):
   `final bool rated = await engine.rate(rating);` (377) →
   `if (!rated) return;` → `_flipTimer?.cancel()` → `_ratingDockVisible = false`
   → `_ratingFromMain.add(...)` → `_ratingHistory.add(...)` →
   `_playHaptic(rating)` (391) без проверки `mounted`.
   `lib/ui/review/practice_session_screen.dart`, `_rate` (метод 147–174):
   `await engine.rate(rating)` (154) → `if (!rated) return;` →
   `_playHaptic(rating)` (156) без проверки `mounted`.
   `_playHaptic` в обоих экранах читает настройки как
   `ref.read(effectiveAppSettingsProvider).haptics` (`review_session_screen.dart:177`,
   `practice_session_screen.dart:77`).
   Номера строк в аудите (315–345 / 147–168) — снимок на момент аудита; в
   рабочем дереве Classic переверстан (REDESIGN-17/21/22, CF-16), Practice —
   почти совпадает. Дефект находится ровно там, где указал аудит.

2. **Контракт зависимостей.** `flutter_riverpod 3.5.0` (`pubspec.lock:411-418`):
   `ConsumerStatefulElement.read` начинается с `_assertNotDisposed()`
   (`consumer.dart:562-565`), который при `!context.mounted` бросает
   `StateError('Using "ref" when a widget is about to or has been unmounted is
   unsafe…')` (`consumer.dart:469-477`). То есть обращение к `ref` после
   размонтирования — не «теоретически нехорошо», а гарантированное исключение
   в debug и release.

3. **Воспроизведение (эксперимент, временный файл).** Временный widget-тест
   (создан и удалён в этой сессии, в дифф не входит): экран Classic с включёнными
   haptics, `reviews.recordGate = Completer<void>()`, оценка `good`, затем
   `pumpWidget(const SizedBox())` (экран размонтирован) и `gate.complete()`.
   Результат: исключение наружу не выходит (`takeException() == null`), запись
   осталась (`ratings == [Rating.good]`), но **haptic оценки `lightImpact` не
   сыграл** — тогда как на живом экране он играет (это закреплено тестом §8).
   Единственная причина пропуска — исключение в `_hapticsEnabled` (`ref.read`)
   внутри `_playHaptic`; его проглотил `catch` ниже.

4. **Не был исправлен ранее.** `IMPLEMENTATION_RM01/02/03/06` §12 явно
   перечисляют F-04 как не затронутый; RM-04 менял только Markdown-документы;
   RM-05 — результаты фаз Study. В рабочем дереве (REDESIGN-04…30, CF-39/CF-40,
   SM-001…SM-013) проверки `mounted` после `await engine.rate` нет ни в одном из
   двух экранов. Git-история `_rate` этих файлов не содержит такой правки.

**Вывод:** F-04 актуален; это реальное нарушение контракта Riverpod, а не
устаревшая запись аудита. Пользовательский симптом отсутствует, потому что
исключение ловит тот же `catch`, который показывает «Не удалось сохранить
оценку» — и `mounted`-проверка в нём не даёт показать ложное сообщение.

---

## 3. Первопричина

`_rate` в обоих экранах — единственное место, где после `await` продолжается
работа с виджетом: `await engine.rate(...)` завершается записью в БД, после чего
экран безусловно выполняет UI-работу (таймеры переворота, счётчики завершения,
haptic). Проверка `mounted` стояла только там, где выполняется `setState`
(`_onEngineChanged`, `_syncWaitTimer`), но **не на входе продолжения**, поэтому
цепочка `_playHaptic → _hapticsEnabled → ref.read` выполнялась и после
размонтирования.

Почему дефект не виден пользователю: исключение `StateError` из `ref.read`
попадает в `catch (_)` того же метода, который отвечает за ошибку записи, а
`if (mounted)` в этом `catch` не даёт показать сообщение на мёртвом экране.
В результате наружу не выходит ни исключения, ни сообщения — только теряется
haptic, который на закрытом экране и не нужен. Поэтому аудит и оценил находку
как MINOR/латентную.

**Границы исправления:** минимальная правка — ранний выход из продолжения при
размонтированном `State`, до любых обращений к `ref` и UI-состоянию. Источник
истины (`ReviewSessionEngine`/`PracticeSessionEngine`, репозитории, провайдеры,
ARB) не меняется; публичные контракты не меняются.

---

## 4. Старое поведение и ожидаемый контракт

| Сценарий | До RM-07 (факт) | После RM-07 (контракт) |
|---|---|---|
| Экран закрыт во время записи, запись успешна | Запись в БД; продолжение идёт дальше; `_playHaptic` → `ref.read` → `StateError`; `catch` глотает; наружу ничего | Запись в БД остаётся; продолжение выходит сразу после `if (!mounted) return;`; `ref` не трогается, haptic/сообщений нет |
| Экран закрыт во время записи, ошибка БД | `catch`; `mounted == false` → сообщения нет; исключение наружу не выходит | То же (поведение не изменилось) |
| Экран жив, запись успешна | Haptic оценки играет; счётчики/док обновляются; завершение учитывается | То же (ранний выход не срабатывает) |
| Экран жив, ошибка БД | `catch` → строка ARB `reviewSaveError` | То же |
| Запись в БД после выхода | Сохраняется (откат — следующей сессией, ADR-081) | То же |

---

## 5. Изменения реализации

### 5.1. `lib/ui/review/review_session_screen.dart` (Classic)

В `_rate` сразу после `if (!rated) return;` добавлена проверка
`if (!mounted) return;` (строки 379–384) — до `_flipTimer?.cancel()`,
счётчиков, `_playHaptic(rating)` (391) и блока завершения. Комментарий
фиксирует причину и последствие (F-04/RM-07).

### 5.2. `lib/ui/review/practice_session_screen.dart` (Practice)

В `_rate` сразу после `if (!rated) return;` добавлена та же проверка
`if (!mounted) return;` (строки 156–161) — до `_playHaptic(rating)` (162) и
блока haptic завершения.

### 5.3. Что намеренно не менялось

- `catch (_)` остаётся широким: с добавленной проверкой единственный источник
  исключений после успешной записи (обращение к `ref` на мёртвом экране)
  устранён, а сужение `try` до одного вызова изменило бы семантику сообщения
  об ошибке — это не входит в F-04.
- `_undo`, `_load`, `_confirmExit`, `_syncWaitTimer` уже проверяют `mounted`
  после своих `await` (или внутри); дублирующих проверок не добавлялось.
- Движки, репозитории, провайдеры, ARB, схема БД, `SPEC.md`, `AGENTS.md`,
  ADR — без изменений. Новых абстракций, полей и зависимостей нет.
- Соседние режимы (Study, Feed, Match) не менялись: F-04 описывает только
  Classic/Practice.

Итог по production-коду — **12 добавленных строк** (по 6 в каждом экране:
5 строк комментария + проверка).

---

## 6. Изменённые production-файлы

| Файл | Текущая роль | Дефект или риск | Планируемое изменение |
|---|---|---|---|
| `lib/ui/review/review_session_screen.dart` | экран Classic: загрузка очереди, оценка, Undo, Time Budget, сводка | после `await engine.rate` безусловный `_playHaptic` (`ref.read`) | ранний `if (!mounted) return;` после `await` (строки 379–384) |
| `lib/ui/review/practice_session_screen.dart` | экран Practice: любые карточки, запись `mode='practice'`, Undo | то же | тот же ранний выход (строки 156–161) |

**Тестовые файлы:**

| Файл | Что сделано |
|---|---|
| `test/guards/session_rate_dispose_test.dart` | новый guard-тест (2 случая: Classic, Practice) — RED-дискриминатор §7 |
| `test/widget/review/review_session_screen_test.dart` | новая группа «RM-07: экран закрыт во время записи оценки» — 3 теста |
| `test/widget/review/practice_session_screen_test.dart` | новая группа «RM-07: экран закрыт во время записи оценки» — 3 теста |

---

## 7. RED: тесты и причины падений

### 7.1. Структурный guard — единственный падающий до правки тест

`test/guards/session_rate_dispose_test.dart` проверяет исполняемый код экранов
(строчные комментарии отброшены, как в `pdfium_android_cache_test`): в окне от
`await engine.rate(` до `_playHaptic(rating)` должна быть строка
`if (!mounted) return;` и не должно быть обращений к `ref`.

**Почему guard, а не поведенческий тест.** Симптом F-04 маскируется `catch`
(§3): исключение не покидает экран, а запись сохраняется и до, и после правки.
Поведенческих различий «до/после» у пользователя нет, поэтому
пользовательски значимый RED для этой находки невозможен в принципе. Guard
проверяет ровно тот инвариант, который задаёт план («после await проверяется
`mounted`»), и падает именно из-за его отсутствия.

**RED (до production-правки), итоговый прогон guard-теста:**

```
fvm flutter test --no-pub test/guards/session_rate_dispose_test.dart
00:00 +0 -2: Some tests failed. (exit code 1)

Expected: contains 'if (!mounted) return;'
  Actual: 'await engine.rate(rating);\r\n'
            '      if (!rated) return;\r\n'
            '      _flipTimer?.cancel();\r\n'
            '      _ratingDockVisible = false;\r\n'
            '      _ratingFromMain.add(fromMain);\r\n'
            ...
   Which: does not contain 'if (!mounted) return;'
  После await engine.rate нет проверки mounted до _playHaptic: выход во время
  записи приводит к обращению к disposed ref (F-04, RM-07)

Expected: contains 'if (!mounted) return;'
  Actual: 'await engine.rate(rating);\n'
            '      if (!rated) return;\n'
            '      '
   Which: does not contain 'if (!mounted) return;'
```

Падения — assertion-level, на первом же содержательном утверждении; не из-за
фикстуры, мока или самого теста: файлы читаются `guard_utils.readRepoFile`,
оба экрана существуют, `await engine.rate(` и `_playHaptic(rating)` находятся.

Дополнительно (первая, более грубая версия guard-теста) до правки был прогон
всего нового набора:

```
fvm flutter test --no-pub test/guards/session_rate_dispose_test.dart \
  test/widget/review/review_session_screen_test.dart \
  test/widget/review/practice_session_screen_test.dart
+77 -2: Some tests failed. (exit code 1)
```

То есть 6 новых поведенческих тестов **прошли уже до правки** — это ожидаемо и
зафиксировано честно: они не RED, а регрессионный контракт (см. §7.2).

### 7.2. Поведенческие тесты (6) — контракт, а не RED

По три в каждом экране:

1. **«нет исключения и haptic, оценка остаётся в БД»** — исходный сценарий
   F-04: `recordGate`, оценка `good`, `pumpWidget(const SizedBox())`,
   `gate.complete()`; `takeException() == null`, `ratings == [Rating.good]`,
   `cardIds == ['card-1']`, haptics после dispose пусты.
2. **Граница: «ошибка записи после закрытия экрана не всплывает»** —
   `gate.completeError(StateError('БД недоступна'))`: исключение не всплывает,
   записи нет, haptics нет.
3. **Нормальный путь: «живой экран: haptic оценки по-прежнему играется»** —
   проверка, что ранний выход не подавляет haptic на живом экране
   (`lightImpact` для «Знаю»).

Соседний контракт, который эти тесты держат: запись успешной оценки **не
откатывается** экраном после выхода (откат — Undo в следующей сессии/отмена
завершения, ADR-081); классический/тренировочный haptic не меняется.

### 7.3. Чего RED не показал

Пользовательски наблюдаемого падения из-за F-04 нет и быть не может: до правки
`StateError` проглатывался, запись сохранялась, сообщений и haptics на мёртвом
экране не было (подтверждено экспериментом §2.3 и прогоном §7.1 с `+77`).
Поэтому «RED на поведении» подменён guard-тестом; это осознанная граница, а не
инфраструктурный сбой.

---

## 8. GREEN: подтверждение исправления

После правки (§5):

```
fvm flutter test --no-pub test/guards/session_rate_dispose_test.dart \
  test/widget/review/review_session_screen_test.dart \
  test/widget/review/practice_session_screen_test.dart
00:11 +79: All tests passed!   (exit code 0)
```

**79 passed, 0 failed** = 2 guard + 77 widget (71 существующий тест: 59 в
файле Classic и 12 в файле Practice; 6 новых — по 3 в каждом файле).

После форматирования (§10) прогон повторён: **79 passed, exit 0**.

Что подтверждено:

- между `await engine.rate(...)` и `_playHaptic(rating)` стоит
  `if (!mounted) return;` в обоих экранах, `ref` в этом окне не трогается;
- на размонтированном экране после завершения записи нет ни исключения, ни
  haptics, ни ложного сообщения об ошибке; запись остаётся в БД (ровно один
  `recordReview`/`recordPractice` с правильным id карточки);
- ошибка записи, завершившаяся после выхода, не всплывает и не шумит;
- на живом экране haptic оценки не потерян, существующие сценарии Classic/
  Practice (71 тест в двух файлах) зелёные.

---

## 9. Регрессионные проверки

Целевые наборы определены по фактической цепочке F-04: `_rate` экранов →
движки (`ReviewSessionEngine.rate`/`PracticeSessionEngine.rate`) → репозитории
(fake и drift) → completion/Undo/Time Budget/лимиты → интеграционные потоки;
соседние режимы (Study, Feed, Match, navigation) — как проверка, что правка их
не задела.

| Прогон | Результат |
|---|---|
| Новые тесты: 2 guard + 6 widget | **79 passed, 0 failed**, exit 0 |
| `test/guards` + `test/widget/review` + `test/unit/ui` + `test/integration` | **963 passed, 0 failed**, exit 0 (02:21) |
| Соседние режимы: `test/widget/study`, `test/widget/session`, `test/widget/navigation`, `test/unit/review` | **327 passed, 0 failed**, exit 0 (00:43) |
| Регрессия F-08 (RM-06): `review_session_engine_test`, `practice_session_engine_test`, `review_session_learning_queue_test` | **90 passed, 0 failed**, exit 0 |

**Проверка F-08 отдельно (§6 задания):** группа
`F-08/RM-06: оценка до раскрытия ответа не принимается` есть в обоих файлах
движков (`review_session_engine_test.dart:627`,
`practice_session_engine_test.dart:274`) и входит в 90 зелёных: тесты
«rate до reveal возвращает false и не пишет в журнал» и «… и не пишет
practice-запись» проходят — `rate()` в Classic и Practice по-прежнему
возвращает `false` до `reveal`, не вызывая Scheduler/репозиторий
(`CountingScheduler.reviewCalls == 0`, `ratings` пуст). Правка RM-07 находится
после `await engine.rate`, поэтому на гейт раскрытия не влияет.

Существующие тесты не удалялись и не ослаблялись: в двух widget-файлах только
добавлены новые группы; production-правка — 12 строк, поведение на живом экране
не изменилось.

---

## 10. Full offline test и analyzer

| Команда | Результат |
|---|---|
| `fvm flutter test --no-pub --exclude-tags golden,live` | **4792 passed + 1 skipped, 0 failed**, exit code **0** (10:02; по RM-06 было 4784 + 1, дельта **+8** = 2 guard + 6 widget) |
| `fvm flutter analyze --no-pub` | **No issues found!**, exit code **0** (130,6 с) |
| `fvm dart format --output=none --set-exit-if-changed` по 5 изменённым/новым Dart-файлам | **0 changed**, exit 0 |

Форматирование применено только к трём тестовым файлам и затронуло только
добавленные строки (guard — 3, Classic-тест — 14, Practice-тест — 14 строк
переразбиты formatter-ом). Production-файлы уже соответствовали
`dart format` — формат их не менял, пользовательские hunks не переписаны.

---

## 11. Git-состояние до и после

**До RM-07:** ветка `main`, HEAD `c00a46b`; 519 porcelain entries —
122 `M`, 397 `??`, 0 staged; `git diff --stat` HEAD — 122 файла,
+18 546/−5 789. Ожидаемая исходная точка после RM-06 совпала.

**После RM-07:** ветка `main`, HEAD `c00a46b` (не менялся); **520 porcelain
entries — 122 `M`, 398 `??`, 0 staged**; `git diff --stat` HEAD — 122 файла,
+18 810/−5 789 (было 122 файла, +18 546/−5 789; дельта трекаемых строк **+264**
= 12 production + 207 тестовых в двух widget-файлах + 45 в `journal/STATE.md`).
Изменение счётчиков: +1 untracked — новый
`test/guards/session_rate_dispose_test.dart` (70 строк, в diff stat не входит);
число `M` не изменилось, потому что все затронутые tracked-файлы уже были
изменены до RM-07. Отчёт и план лежат внутри уже untracked
`Redesign/session_modes_audit/`, поэтому отдельных porcelain-записей не
добавляют.

**Собственные изменения RM-07** (отдельно от ранее существовавших 122 `M` /
397 `??`):

- production: `lib/ui/review/review_session_screen.dart` (+6: 5 строк
  комментария + `if (!mounted) return;`), `lib/ui/review/practice_session_screen.dart`
  (+6 аналогично) — в уже изменённых пользователем файлах, чужие hunks не
  тронуты;
- тесты: `test/widget/review/review_session_screen_test.dart` (+106 строк —
  группа из 3 тестов), `test/widget/review/practice_session_screen_test.dart`
  (+101 строка — группа из 3 тестов), новый
  `test/guards/session_rate_dispose_test.dart` (70 строк);
- документы: `IMPLEMENTATION_RM07_F04.md` (новый),
  `FINAL_REMEDIATION_PLAN.md` (статус RM-07), `journal/STATE.md` (запись
  этапа).

Коммиты, `git add`, `reset`, `clean`, `stash`, push не выполнялись. Файлы вне
своего diff не форматировались. Временный экспериментальный тест
(`test/widget/review/f04_probe_test.dart`) удалён — в дифф не входит.

---

## 12. Оставшиеся ограничения

1. **Поведенческого RED для F-04 не существует.** Исключение Riverpod
   проглатывается тем же `catch`, что показывает ошибку сохранения, а запись
   успевает лечь в БД; внешне «до» и «после» неотличимы. Guard-тест проверяет
   структуру кода (окно «await → haptic»), а поведенческие тесты фиксируют
   наблюдаемый контракт. Если Riverpod когда-нибудь перестанет бросать
   `StateError`, риск изменится по форме, но не исчезнет — проверка `mounted`
   остаётся обязательной.
2. **`mounted` не покрывает теоретическое окно деактивации элемента** (между
   `deactivate` и `unmount`, когда `State.mounted` ещё true, а `context.mounted`
   уже false). Окно недостижимо для async-продолжений: деактивация и unmount
   происходят в одном кадре, а продолжение выполняется после кадра. Проверка
   `mounted` выбрана как плановая и соответствующая конвенции экранов
   (`_load`, `_syncWaitTimer`).
3. **Широкий `catch (_)` оставлен как есть.** После устранения обращения к
   `ref` на мёртвом экране в этих методах не осталось источника исключений
   после успешной записи; сужение `try` изменило бы семантику сообщения об
   ошибке и выходит за F-04.
4. **Соседние режимы не проверялись на этот класс дефекта.** F-04 описывает
   только Classic/Practice; Study/Feed/Match не менялись и отдельно не
   аудировались (граница задачи, не утверждение об их бездефектности).
5. **Исторические документы аудита не переписаны:** строка F-04 в
   `FINAL_INTEGRATION_AUDIT.md` и TG-05 в `TEST_COVERAGE_REVIEW.md` остаются
   снимком аудита (пометка «исторический снимок» — RM-21). Пробел TG-05 закрыт
   тестами §7.2, но таблица аудита не переписана. Актуальный статус — этот
   отчёт и `FINAL_REMEDIATION_PLAN.md` §RM-07.
6. **`KNOWN_LIMITATIONS.md`, `SPEC.md`, `AGENTS.md`, ADR не менялись:** ни одно
   известное ограничение не описывало F-04, а исправление — защитная проверка
   без нового архитектурного решения и без изменения продуктовой семантики.
