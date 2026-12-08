# IMPLEMENTATION_RM20 — согласование комментариев в исходном коде (D-16…D-19)

**Этап:** RM-20 из [`FINAL_REMEDIATION_PLAN.md`](FINAL_REMEDIATION_PLAN.md) §4.
**Дата:** 2026-12-07.
**Ветка:** `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` (не менялся).
**Область:** только комментарии/DartDoc в `lib/`. Runtime-поведение, API, модели,
тесты, SQL, конфигурация и UI не менялись. `SPEC.md` не редактировался.
**Статус:** D-16, D-17, D-18 — **закрыты** правкой комментариев; D-19 —
**уже исправлен ранее** (RM-06); D-20 — уже исправлен ранее (RM-03) и вне
состава D-16…D-19.

---

## 1. Исходный Git baseline

Проверено до любых правок:

| Параметр | Значение |
|---|---|
| Ветка / HEAD | `main` / `c00a46b` |
| `git status --short` | **535** записей: 124 `M`, 0 `D`, 411 `??`, 0 staged |
| `git diff --stat` | 124 files changed, 21331 insertions(+), 5846 deletions(-) |
| `git diff --cached` | пусто, 0 staged |
| `SPEC.md` | уже ` M` (решения владельца D1–D4 из RM-19A); RM-20 его не менял |
| `git diff --check` | **exit 2** — 8 уже существовавших замечаний (7 ADR с пустой строкой в EOF, `journal/STATE.md:7347` — trailing whitespace) |

Состояние целевых файлов до правок:

| Файл | Git-статус | SHA-256 до правки |
|---|---|---|
| `lib/domain/review/review.dart` | чистый | `32C6CEB05FA40EE6A285E8085D31361C48640ADA9FDF53C4296E06BC65260988` |
| `lib/domain/session/session_builder.dart` | ` M` (hunks предыдущих этапов) | `692FDB87A292DD4BC5A0E74B25AE87B57DECA61EC68A9A170F50AA5F1E8F0E54` |
| `lib/domain/review/daily_limits.dart` | чистый | `E9D5F18F72ADE5D180390E81539CBA3EB84A63CBDC1582ED2127C5FD799A19DE` |
| `lib/ui/review/session_keyboard.dart` | чистый | `55DA4215CCE21FEC3832CF6B7BAEEADD623D86F95E8E9F9165A87D0D31C0576B` |

Рабочее дерево до этапа сохранено: `git status --porcelain`, `git diff --stat`,
`git diff --numstat`, копия текущего `session_builder.dart` и его diff,
`git show HEAD:…` для чистых файлов — во временном каталоге вне репозитория.
`git reset`, `git clean`, `git stash`, массовый checkout/revert, `git add .`,
commit и push не выполнялись.

---

## 2. Точные формулировки D-16…D-19

Первоисточник — `DOCUMENTATION_CONSISTENCY.md` §1 (сводка) и §2
«D-16…D-19. Комментарии в коде»:

> | `lib/domain/review/review.dart:5-6` | «„Конструктор“ добавит своё значение
> в итерации 6» | Конструктор не имеет своего mode; пишет `classic`/`feed` |
>
> | `lib/domain/session/session_builder.dart:56-57` | «фильтры → разминка →
> интерлинтинг → перемешивание → лимит» | Код: warmup → shuffle → interleave →
> limit; библиотечный doc и `_classicQueue` корректны |
>
> | `lib/domain/review/daily_limits.dart:9-13` | «Новые — `actual_days IS NULL`;
> повторные — остальные» | Верно только для FSRS-строк; тренировки не читаются
> (`scheduled_days IS NOT NULL`); стоит дописать |
>
> | `lib/ui/review/session_keyboard.dart:18-22` | «движок сессии — последняя
> линия защиты — `rate` до раскрытия возвращает `false`» | `ReviewSessionEngine.rate`
> (`review_session_engine.dart:288-291`) и `PracticeSessionEngine.rate`
> (`practice_session_engine.dart:107-109`) не проверяют `revealed`; гейт только
> в экранах |

RM-20 в плане: «Комментарии в коде `review.dart`, `session_builder.dart`,
`daily_limits.dart`, `session_keyboard.dart`; противоречие в тесте completion
(D-16…D-20)», P2. D-20 был закрыт RM-03 ещё до RM-20 (см. §7).

Критерий закрытия, заданный для D-19 в RM-06: «комментарий и код совпадают;
поведение не меняет UX». Для D-16…D-18 отдельного поведенческого критерия нет —
требуется, чтобы комментарий описывал фактический контракт и не вводил в
заблуждение (назначение этапа — согласование комментариев, не изменение runtime).

---

## 3. Проверка фактического состояния каждого комментария

| ID | Статус до RM-20 | Проверка по коду и тестам | Действие RM-20 |
|---|---|---|---|
| D-16 | комментарий всё ещё противоречит реализации | конструктор не имеет собственного `mode`; `SessionMode` содержит только `classic`/`feed`; Classic-сессия из конструктора пишет `classic`, Feed-движок журнал не пишет | исправлен |
| D-17 | комментарий всё ещё противоречит реализации | `build` → `_classicQueue`: фильтры → базовый порядок → разминка → перемешивание → интерливинг → лимит; тот же порядок в §2 ADR-018 | исправлен |
| D-18 | комментарий устарел/неполон и вводит в заблуждение | дневной расход читает только строки `scheduled_days IS NOT NULL`; тренировки/Retry/future-due не считаются; внутри FSRS-строк новая = `actual_days IS NULL` | исправлен |
| D-19 | уже исправлен ранее (RM-06) | оба движка после RM-06 возвращают `false` до `reveal()` и не пишут в журнал; комментарий соответствует коду | не менялся |

Проверена актуальность после SM-001…SM-013, RM-01…RM-16 и RM-19A:

- в отчётах `IMPLEMENTATION_01…08` (SM-001…SM-008) и последующих этапах
  упоминаний D-16…D-19 нет; эти комментарии не правились;
- RM-04 синхронизировал ADR и постоянные документы, но явно оставил
  «комментарии в коде (D-16…D-19, RM-20)» не тронутыми
  (`IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md` §12);
- RM-06 изменил **код** `ReviewSessionEngine.rate`/`PracticeSessionEngine.rate`
  (гейт `revealed`), поэтому D-19 закрылся без правки комментария;
- RM-03 заменил комментарий D-20 в тесте completion и добавил точку
  `320×720 @150 %` с Undo; это вне D-16…D-19;
- RM-19A менял только `SPEC.md` и документы, комментарии в `lib/` не трогал.

Пользовательские изменения, существовавшие до RM-20, в `session_builder.dart`
сохранены полностью: мой diff изолирован (см. §9).

---

## 4. Какие комментарии исправлены

| ID | Файл | Что исправлено |
|---|---|---|
| D-16 | `lib/domain/review/review.dart:5-9` | Удалено обещание «Конструктор добавит своё значение в итерации 6». Указано, что конструктор — инструмент, своего `mode` не имеет, выбирает существующий режим сессии, а происхождение плана различает `SessionOrigin.constructor`. |
| D-17 | `lib/domain/session/session_builder.dart:57-59` | Порядок исправлен на фактический: фильтры → базовый порядок → разминка → перемешивание → интерливинг → лимит; добавлена ссылка на ADR-018 §2. |
| D-18 | `lib/domain/review/daily_limits.dart:9-19` | Явно сказано, что считаются только FSRS-строки (`scheduled_days IS NOT NULL`), тренировки (`practice`, Retry, future-due Study) расход дня не увеличивают, `mode` — не критерий; «новая/повторная» определена внутри FSRS-строк, включая `1 new + N repeat`. |
| D-19 | `lib/ui/review/session_keyboard.dart` | Не менялся: после RM-06 комментарий и код совпадают. |

---

## 5. Старый и новый текст каждого комментария

### D-16 — `lib/domain/review/review.dart`

Было (строки 5-6):

```dart
/// Классический режим (SPEC A7.2) — [reviewModeClassic]; «Лента» (SPEC A7.3) —
/// [reviewModeFeed]. «Конструктор» добавит своё значение в итерации 6.
```

Стало (строки 5-9):

```dart
/// Классический режим (SPEC A7.2) — [reviewModeClassic]; «Лента» (SPEC A7.3) —
/// [reviewModeFeed]. «Конструктор» — инструмент, а не отдельный режим
/// (SPEC A7.1): своего значения `mode` у него нет — он выбирает существующий
/// режим сессии (`classic` или `feed`). Происхождение плана различает
/// `SessionOrigin.constructor`, а не `review_logs.mode`.
```

### D-17 — `lib/domain/session/session_builder.dart`, DartDoc `build`

Было (строки 57-58):

```dart
  /// Собирает очередь сессии: фильтры → разминка → интерливинг → перемешивание
  /// → лимит; [seed] фиксирует перемешивание (тесты/воспроизводимость).
```

Стало (строки 57-59):

```dart
  /// Собирает очередь сессии: фильтры → базовый порядок → разминка →
  /// перемешивание → интерливинг → лимит (ADR-018 §2); [seed] фиксирует
  /// перемешивание (тесты/воспроизводимость).
```

### D-18 — `lib/domain/review/daily_limits.dart`, DartDoc `DailyReviewUsage`

Было (строки 11-12):

```dart
/// «Новые» — оценки карточек, которые до неё ещё ни разу не планировались
/// (`review_logs.actual_days IS NULL`); «повторные» — остальные оценки дня.
```

Стало (строки 11-19):

```dart
/// Считаются только настоящие FSRS-события — строки `review_logs` с
/// заполненным `scheduled_days` (ADR-019 §9/§10). Тренировочные строки
/// (`practice`, Retry, future-due Study) расписание не меняли и расход дня не
/// увеличивают, поэтому `mode` здесь не критерий.
///
/// Внутри FSRS-строк «новые» — оценки карточек, которые до этой оценки ещё ни
/// разу не планировались (`actual_days IS NULL`); «повторные» — все остальные
/// FSRS-события дня, включая повторные Learning/Relearning-шаги одной карточки
/// (ADR-019 §10: `1 new + N repeat`).
```

### D-19 — `lib/ui/review/session_keyboard.dart`

Текст не менялся. Он уже корректен после RM-06:

```dart
/// Ключевое правило аудита (находка F1): **оценка без раскрытого ответа не
/// принимается**. Клавиша `1`–`4` до раскрытия ничего не пишет в журнал, иначе
/// расписание FSRS строится по ответам, которых пользователь не видел. То же
/// условие проверяет и панель оценок (`enabled && revealed`), а движок сессии
/// остаётся последней линией защиты — `rate` до раскрытия возвращает `false`.
```

---

## 6. Подтверждающий production-контракт и тесты

### D-16

- **SPEC A7.1** (строки 380-395): «Конструктор — инструмент; не запускает
  сессию сам, а строит план для „Классики“ или „Ленты“».
- `lib/domain/session/session_config.dart:13-18` — `SessionMode` содержит ровно
  `classic('classic')` и `feed('feed')`; конструктор выбирает один из них
  (`session_constructor_screen.dart:557,562`).
- `ReviewSessionScreen` создаёт `ReviewSessionEngine` без аргумента `mode`
  (`review_session_screen.dart:261-269`); движок пишет
  `mode = reviewModeClassic` по умолчанию (`review_session_engine.dart:161,353`).
- `FeedSessionEngine` не имеет `ReviewRepository`/`Scheduler` и не пишет
  `review_logs` (`feed_session_engine.dart:97`; ADR-044/ADR-080).
- Происхождение плана хранит `SessionPlan.origin` (`session_origin.dart:10-19`).
- **Тесты:** `test/integration/session_constructor_flow_test.dart:175`
  (`latest.mode == reviewModeClassic` для Classic из конструктора) и `:348`
  («лента по плану: N — размер пула, циклы не пишут review_logs»);
  `test/integration/feed_session_flow_test.dart:46,109`.

### D-17

- Библиотечный doc файла (`session_builder.dart:5-6`) и
  doc `_classicQueue` (`:131-132`) уже описывали правильный порядок.
- Код `_classicQueue` (`:133-174`): `select` (фильтры + базовый порядок) →
  разминка (`:150-159`) → перемешивание (`:161-163`) → интерливинг (`:166`) →
  лимит (`:169-172`).
- **ADR-018 §2** «Сборка выборки», пп. 1-6: базовый порядок, разминка,
  перемешивание (п. 4), затем интерливинг (п. 5) с прямым объяснением: «иначе
  случайный порядок снова смешал бы колоды».
- **Тесты:** `test/unit/domain/session_builder_test.dart:598-644`
  («перемешивание + интерливинг: колоды чередуются», reason на строке 644 —
  «интерливинг выполняется после перемешивания (ADR-018 §2)»), `:655-675`
  (детерминизм shuffle по seed), `:677-709` (разминка остаётся в начале).

### D-18

- `lib/data/review/drift_daily_usage_repository.dart:43-64`: SQL
  `WHERE reviewed_at >= ? AND reviewed_at < ? AND scheduled_days IS NOT NULL`;
  «новая» = `actual_days IS NULL` только среди этих строк.
- Док репозитория (`:6-24`) фиксирует: тренировка пишет `mode`, но
  `scheduled_days`/`actual_days` = NULL, поэтому `mode` — не критерий;
  «всё остальное — повторная» верно только внутри FSRS-строк.
- `lib/data/review/drift_practice_repository.dart:4-5` — Practice/Retry оставляют
  `scheduled_days`/`actual_days` NULL.
- **ADR-019 §9** (строки 156-186): единый критерий FSRS-события; таблица
  `usageOnDay`; п. 1 — «„всё остальное — повторная“ верно только внутри
  FSRS-строк». **§10** (строки 197-224): решение A, `1 new + N repeat`.
- **SPEC A7.1** (строки 399-403): FSRS-событие = `scheduled_days IS NOT NULL`;
  только оно расходует дневной лимит; тренировка/Feed журнал не учитывают.
- **Тесты:** `test/unit/data/review/daily_usage_repository_test.dart:208-245`
  (Practice не расходует лимит), `:247-430` (SM-003: Test/Typing/TrueFalse без
  FSRS-полей не считаются; FSRS-события из разных `mode` учитываются; нулевой
  `scheduled_days` — всё ещё событие, NULL — нет);
  `test/integration/daily_limits_flow_test.dart:800-874` (TG-03: одна новая
  карточка с двумя Learning-шагами → `DailyReviewUsage(newCards: 1, repeats: 2)`).

### D-19

- `ReviewSessionEngine.rate` (`review_session_engine.dart:315-319`): после
  проверок инициализации/busy — `if (!_revealed) return false;` до Scheduler и
  репозитория; Undo оставляет карточку раскрытой.
- `PracticeSessionEngine.rate` (`practice_session_engine.dart:111-115`):
  `if (!_state.revealed) return false;` до `recordPractice`.
- `session_keyboard.dart` используется только экранами Classic/Practice
  (`review_session_screen.dart:568`, `practice_session_screen.dart:241`), поэтому
  формулировка «движок сессии» в этом файле корректна и не распространяется на
  Study-контроллер.
- **RM-06** (`IMPLEMENTATION_RM06_F08.md` §2-§4): RED-тесты воспроизвели запись
  до reveal, выбран вариант «гейт в движке»; `TEST_MATRIX.md` CL-29 переведён в
  PASS; аддендум ADR-008 (строка 58) фиксирует двойной гейт.
- **Тесты:** `test/unit/ui/review_session_engine_test.dart:911-1000` (группа
  `F-08/RM-06: оценка до раскрытия ответа не принимается`) и
  `test/unit/ui/practice_session_engine_test.dart:272-325` (та же группа для
  Practice).

---

## 7. Какие пункты уже были исправлены ранее или оказались историческими

| ID | Статус | Обоснование |
|---|---|---|
| D-19 | **уже исправлен ранее** (RM-06) | Комментарий не менялся: движки получили гейт `revealed`, поэтому утверждение стало истинным. RM-06 явно зафиксировал «комментарий `session_keyboard.dart` теперь соответствует коду», обновил ADR-008 и TEST_MATRIX CL-29. |
| D-20 | **уже исправлен ранее** (RM-03), вне D-16…D-19 | RM-03 заменил комментарий в `test/widget/review/session_completion_view_test.dart` и добавил точку `320×720 @150 %` с Undo; RM-04 и план фиксируют закрытие D-20. В RM-20 тест не менялся. |

Исторические/соседние тексты, которые **не** входят в D-16…D-19 и не менялись:

- `review.dart:12` — doc `reviewModeFeed` по-прежнему говорит «пишется в
  `review_logs.mode` (ADR-016)». Для новых лент запись не создаётся
  (ADR-044/ADR-080), но исторические строки `mode='feed'` существуют и остаются
  FSRS-событиями (ADR-019 §9; `FINAL_REMEDIATION_PLAN` §6 п. 8). Это отдельная
  документационная неточность, не D-16: D-16 касается только ложного обещания
  про «своё значение» конструктора.
- `ADR-025` §5 (строка 102) в датированном аддендуме RM-04 всё ещё говорит, что
  `PracticeSessionEngine.rate` не проверяет `revealed` — исторический снимок,
  заменённый RM-06. ADR в RM-20 не редактируются.

Ни один из этих текстов не является обязательным пунктом D-16…D-19, поэтому
RM-20 они не блокируют; предложение по отдельной документационной задаче — §8.

---

## 8. Какие расхождения требуют отдельной runtime-задачи

**По D-16…D-19 — ни одного.** Все четыре комментария сверены с фактической
цепочкой «экран → движок/репозиторий → домен → журнал → тест»; реализация
соответствует утверждённым контрактам, менять production-код не требуется.

Отдельных runtime-задач не выявлено. Соседние документационные находки (не
D-16…D-19, runtime не затронут):

1. `review.dart:12` — doc `reviewModeFeed` стоит уточнить: значение остаётся
   wire-именем режима плана и исторических строк, но текущая «Лента» журнал не
   пишет. Это правка комментария, а не поведения; в RM-20 не входит, чтобы не
   расширять границу этапа.
2. `ADR-025` §5 — заменить/пометить исторический тезис об отсутствии гейта в
   `PracticeSessionEngine.rate` (сделано RM-06). ADR запрещены к правке в
   RM-20; подходит отдельный аддендум в рамках RM-18/следующего
   документационного этапа.

Оба пункта — documentation-only; ни один не требует изменения runtime.

---

## 9. Проверка отсутствия исполняемых изменений

Метод:

1. Для чистых файлов — `git diff` по `review.dart` и `daily_limits.dart`; для
   `session_builder.dart` — изолированный `git diff --no-index` текущего файла
   против его копии, снятой до правки (файл уже содержал пользовательские hunks).
2. Скрипт проверил каждую изменённую строку diff: все добавленные/удалённые
   строки начинаются с `///` (doc-комментарий). Результат — **OK: only /// lines**
   для обоих diff.
3. `git diff --numstat`:
   - `review.dart` — `+4 −1`;
   - `daily_limits.dart` — `+9 −2`;
   - `session_builder.dart` — изолированно `+3 −2` (в общем numstat `+173 −31`
     включает более ранние пользовательские изменения; они не перезаписывались).
4. Не изменены: исполняемые выражения/условия, вызовы, параметры, типы, поля,
   импорты, публичные API, модели, контроллеры, репозитории, SQL, конфигурация,
   `lib/l10n/**`, generated-файлы, `test/**`, `integration_test/**`, fixtures,
   UI.
5. `lib/ui/review/session_keyboard.dart` не изменялся: SHA-256 до и после —
   `55DA4215CCE21FEC3832CF6B7BAEEADD623D86F95E8E9F9165A87D0D31C0576B`.
6. Окончания строк: все три изменённых файла — LF (`CRLF=0`), что соответствует
   `.gitattributes` (`* text=auto eol=lf`); массовой нормализации не было.
   `journal/STATE.md` — CRLF, новая запись добавлена с CRLF без перевода файла
   в LF.
7. `git diff --check` по целевым файлам — **exit 0** (см. §10).

---

## 10. Результат `git diff --check`

**До правок:** `git diff --check` → **exit 2**, 8 уже существовавших замечаний
(не в целевых файлах):

```
docs/decisions/ADR-008-classic-session.md:82: new blank line at EOF.
docs/decisions/ADR-018-session-constructor.md:178: new blank line at EOF.
docs/decisions/ADR-019-statistics-and-settings.md:235: new blank line at EOF.
docs/decisions/ADR-025-practice-mode.md:120: new blank line at EOF.
docs/decisions/ADR-032-test-and-typing-modes.md:188: new blank line at EOF.
docs/decisions/ADR-033-match-and-true-false.md:90: new blank line at EOF.
docs/decisions/ADR-044-feed-browse-mode.md:180: new blank line at EOF.
journal/STATE.md:7347: trailing whitespace.
```

**После правок:** те же 8 замечаний, `git diff --check` → **exit 2**
(pre-existing, не созданы RM-20). Замечание в `journal/STATE.md` — та же
существовавшая строка с trailing whitespace; её номер сдвинулся с 7347 на 7381
из-за новой записи в начале файла.

**Целевая проверка:**

```
git diff --check -- lib/domain/review/review.dart \
  lib/domain/review/daily_limits.dart \
  lib/domain/session/session_builder.dart \
  lib/ui/review/session_keyboard.dart
exit=0
```

Новых whitespace-ошибок нет; `git diff --no-index --check` для изолированного
diff `session_builder.dart` не вывел замечаний (exit 1 — только факт различия
файлов, не whitespace-ошибка).

---

## 11. Результат analyzer

Команда (Dart-файлы затронуты):

```
fvm flutter analyze --no-pub
```

Вывод:

```
Analyzing CardFlow...
No issues found! (ran in 5.7s)
exit=0
```

Analyzer подтверждает корректность документации в коде (в том числе
разрешимость doc-ссылок и §§ цитируемых ADR), но **не** является доказательством
runtime-корректности: исполняемый код не менялся. Полный тестовый прогон для
чисто комментарийного изменения не запускался — assertions и runtime не
затронуты.

---

## 12. Перечень изменённых файлов

**Production (только комментарии):**

| Файл | Характер |
|---|---|
| `lib/domain/review/review.dart` | DartDoc `reviewModeClassic` (D-16) |
| `lib/domain/session/session_builder.dart` | DartDoc `SessionBuilder.build` (D-17), поверх существующих пользовательских hunks |
| `lib/domain/review/daily_limits.dart` | DartDoc `DailyReviewUsage` (D-18) |

**Документация этапа:**

| Файл | Характер |
|---|---|
| `Redesign/session_modes_audit/final/IMPLEMENTATION_RM20_D16_D19_COMMENTS.md` | новый отчёт (этот файл) |
| `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` | статус RM-20 и ссылка на отчёт |
| `journal/STATE.md` | новая запись RM-20 |

**Не изменялись:** `lib/ui/review/session_keyboard.dart`, `SPEC.md`,
`AGENTS.md`, `docs/agent-prompt.md`, ADR, `journal/KNOWN_LIMITATIONS.md`,
тесты, fixtures, `integration_test/`, SQL, конфигурация, UI, локализация,
generated-файлы.

---

## 13. Git-состояние до и после

| Параметр | До RM-20 | После RM-20 |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b` | `main` / `c00a46b` (не менялся) |
| Porcelain entries | 535 (124 `M`, 0 `D`, 411 `??`) | 537 (126 `M`, 0 `D`, 411 `??`); документация этапа — в уже ` M` STATE и untracked `Redesign/` |
| Staged | 0 | **0** |
| `git diff --cached` | пусто | **пусто** |
| Коммиты / push | нет | **нет** |
| `SPEC.md` | ` M` (D1–D4, RM-19A) | ` M`, не редактировался |
| `git diff --stat` | 124 files, +21331/−5846 | 126 files, +21381/−5851; **кодовая** дельта +16/−5, остальное — запись `journal/STATE.md` (+34 строки); план и отчёт лежат в untracked `Redesign/` |

Дельту `+16/−5` дают: D-16 `+4/−1`, D-17 `+3/−2`, D-18 `+9/−2` (сравнение
`session_builder.dart` — изолированно, против копии до правки). Итоговый
`+21381/−5851` дополнительно включает 34 строки новой записи `journal/STATE.md`
(файл уже был ` M`); `FINAL_REMEDIATION_PLAN.md` и этот отчёт — внутри
untracked-каталога `Redesign/`, поэтому в `git diff --stat` не входят.

Проверка сохранности пользовательских изменений: `Compare-Object` снимков
`git status --porcelain` до/после кодовых правок показал только добавление
`M lib/domain/review/review.dart` и `M lib/domain/review/daily_limits.dart`;
ни одна существовавшая запись не исчезла и не изменилась. `session_builder.dart`
был ` M` до этапа, поэтому его запись не добавилась. В `session_builder.dart`
пользовательские hunks сохранены — мой diff изолированно затрагивает только
три строки DartDoc. `git add .` не использовался; случайно staged-файлов нет.

---

## 14. Подтверждение, что ребрендинг TEZO не начинался

В рамках RM-20 **не выполнялось** ничего из следующего:

- замена CardFlow → TEZO в коде, UI, документации или метаданных;
- изменение display name, package/bundle identifiers, app metadata;
- изменение Android/iOS/Windows ресурсов, splash screen, иконок, логотипов;
- изменение брендинга в документации;
- открытие/преобразование файла
  `C:\Users\piotr\OneDrive\Desktop\CardFlow\Иконка.png`.

Все изменения ограничены тремя Dart-файлами (комментарии) и тремя
документами этапа. Ребрендинг остаётся отдельной будущей задачей — после RM-20
и до RM-21; в RM-20 он не начинался, заготовок не создавалось.

---

## 15. Оставшиеся ограничения

1. **D-19 не потребовал правки:** гейт реализован RM-06 в движках; комментарий
   уже соответствовал коду. Отдельного изменения в RM-20 нет, статус —
   «уже исправлен ранее».
2. **D-20 вне состава D-16…D-19:** закрыт RM-03 (комментарий теста заменён,
   точка `320×720 @150 %` с Undo покрыта). Тесты в RM-20 не менялись.
3. **Полный тестовый прогон не выполнялся** — изменение исключительно
   комментарийное; analyzer подтверждает статическую корректность, но не
   runtime. Runtime-поведение не менялось, поэтому это осознанное ограничение,
   а не незакрытый критерий.
4. **Соседние документационные неточности** (вне D-16…D-19): doc
   `reviewModeFeed` в `review.dart:12` и исторический тезис ADR-025 §5 о гейте
   Practice. Обе — documentation-only, runtime не затронут; предложены
   отдельные документационные правки (§8), ADR в RM-20 не редактировались.
5. **`SPEC.md` не менялся** — решения D1–D4 владельца сохранены; RM-19
   (D5–D15) остаётся открытым и в RM-20 не входил.
6. **Ребрендинг CardFlow → TEZO** не начинался; это отдельный будущий этап
   после RM-20 и до RM-21.

---

**Итог по пунктам:** D-16 — закрыт; D-17 — закрыт; D-18 — закрыт;
D-19 — уже исправлен ранее (RM-06). Все применимые критерии RM-20 выполнены,
исполняемый код и тесты не изменены. **RM-20 закрыт.** После отчёта работа
остановлена: ребрендинг TEZO и RM-21 не начинались.
