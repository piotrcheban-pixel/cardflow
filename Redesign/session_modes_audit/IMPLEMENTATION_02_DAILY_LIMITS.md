# IMPLEMENTATION 02 — дневные лимиты по реальным FSRS-событиям (SM-003)

**Этап:** третий шаг после аудита (`IMPLEMENTATION_PLAN.md`, этап 3). **Дата:**
2026-12-06, Europe/Moscow. **Статус:** реализовано, тесты зелёные, коммит/push не
выполнялись. **Ветка / HEAD:** `main` /
`c00a46bfd1d04c0acf02c38fde4c18b153545098` (не менялись).

---

## 1. Исходное состояние и защита пользовательских изменений

| Параметр | До работы | После работы |
|---|---|---|
| `git status --short` | **452 строки** (85 `M`, 0 staged, 367 `??`) — совпадает с `IMPLEMENTATION_01_FSRS_ELIGIBILITY.md` §10 | **455 строк** (88 `M`, 0 staged, 367 `??`): +3 `M` — ровно три файла этой итерации |
| `git branch` / HEAD | `main` / `c00a46b…` | не менялись |
| Staged | нет | нет |
| Коммиты / push | — / — | не выполнялись, `git add` не вызывался |

Пользовательские незакоммиченные изменения (REDESIGN-04…30, CF-39/CF-40,
`SessionOrigin` в session builder/plan, правки экранов и тестов) изучены по
`git diff` до начала работы и **сохранены**: их нет в списке изменённых файлов
этой итерации, откатов и перезаписей не было. Файлы этой итерации до её начала
были чистыми (не входили в 452 строки), поэтому весь их diff — работа этапа.

Проверка перед правками: `fvm --version` 4.3.2, Flutter 3.47.9, Dart 3.13.7.
Базовый прогон области (4 файла data-слоя) — **29 passed**, exit 0.

---

## 2. Подтверждённая причина SM-003

`DriftDailyUsageRepository.usageOnDay` считал днём все строки журнала, кроме
одного значения `mode`:

```sql
WHERE reviewed_at >= ? AND reviewed_at < ? AND mode <> 'practice'
```

`mode` не кодирует «было ли FSRS-планирование». Тренировочные строки режимов
Study пишутся через `DriftPracticeRepository.recordPractice` со своим `mode`
(`test`/`typing`/`true_false`), а не `practice`, поэтому не отфильтровывались.
У них `scheduled_days = NULL` и `actual_days = NULL`, и второе условие
агрегации (`CASE WHEN actual_days IS NULL THEN 1`) записывало их в
`new_cards`. Итог: прохождение Теста/Ввода/Верно-Неверно по карточкам с
будущим `due` уменьшало дневной лимит новых карточек, хотя FSRS не менялся.

Доказательство в коде (до правки):

- `lib/data/review/drift_daily_usage_repository.dart:41` — `mode <> ?`,
  `:47` — `reviewModePractice`;
- `lib/data/review/drift_practice_repository.dart:44-57` — `mode` параметром,
  `scheduledDays`/`actualDays` — `Value<double?>(null)`;
- `lib/ui/study/study_session_controller.dart:210-218` — при
  `writesFsrs == false` вызывается `recordPractice(mode: modeWire)`;
- `lib/domain/study/study_mode.dart:29,32,38` — wire-значения `test`, `typing`,
  `true_false`.

---

## 3. Исследованные пути записи в `review_logs`

Writer'ов в `lib/` ровно два (проверено grep по `lib/` и по всей истории git:
`git log -S ReviewLogsCompanion -- lib` → только `197ff36` (схема), `6d6fa02`
(review) и `17bb65a` (practice); других вставок нет, `practice_logs` не
используется). Импорт/экспорт (`lib/data/transfer/`) журнал повторений не
переносит.

### 3.1. Таблица фактических значений (по коду и тестам)

| Источник записи | Mode | `scheduled_days` | `actual_days` | Реальное FSRS-событие |
|---|---|---|---|---|
| `DriftReviewRepository.recordReview` ← `ReviewSessionEngine.rate` (Классика из колоды и конструктора) | `classic` | **всегда число** `(outcome.due − reviewedAt)/day` | `NULL` для новой, число для due | **да** |
| `DriftReviewRepository.recordReview` ← `StudySessionController.answer`, карточка new/due | `test` / `typing` / `true_false` | **всегда число** | `NULL` для новой, число для due | **да** |
| `DriftPracticeRepository.recordPractice` ← `PracticeSessionEngine.rate` | `practice` | `NULL` | `NULL` | нет |
| `DriftPracticeRepository.recordPractice` ← `StudySessionController.answer`, `due` в будущем | `test` / `typing` / `true_false` | `NULL` | `NULL` | нет |
| Историческая «Лента» до ADR-044 (`ReviewSessionEngine` с `mode=feed`) | `feed` | число | по `lastReview` | **да** (тогда лента была повторением) |
| Лента сейчас (`FeedSessionEngine`), Пары (`Match`) | — | строк нет | — | нет |

Пояснения по сценариям задания:

- **Новая карточка** (Scheduler): `scheduled_days` — интервал первого шага
  (например, 10 мин = `0.00694`), `actual_days = NULL` → «новая».
- **Due-карточка** (Scheduler): `scheduled_days` — новый интервал,
  `actual_days` — дни от `fsrs_json.lastReview` → «повторная».
- **Learning**: переход пишет `recordReview` с интервалом шага
  (`lib/domain/scheduling/`); значение **не** NULL — подтверждено
  `test/unit/data/review/review_repository_test.dart:48-109` (`Good` на новой →
  `learning`, `scheduled_days` ≈ 10 мин, `actual_days = NULL`) и зондом ниже
  (`Again` на due → `learning`, `scheduled_days` ≈ 1 мин, `actual_days` = 10.125).
- **Relearning**: тот же writer, интервал шага; `actual_days` — число.
- Настоящая FSRS-запись с `scheduled_days = NULL` невозможна: тип поля в
  `recordReview` — non-nullable `double`, вставка всегда `Value<double>`.
- Единственное исключение по `actual_days` (не по `scheduled_days`) — карточка
  с `fsrs_json` без `lastReview` (импорт/начальное состояние): она считается
  «новой», как и раньше; на фильтр FSRS это не влияет.

### 3.2. Вывод о критерии

`scheduled_days IS NOT NULL` — универсальный и надёжный признак реального
FSRS-события для всех writer'ов всех поддерживаемых версий. Фильтр
`mode <> 'practice'` **избыточен** и вводил в заблуждение (привязывал
классификацию к имени режима): тренировочная строка отличается отсутствием
запланированного интервала, а не `mode`. Лишнее условие удалено, а не
продублировано.

---

## 4. Как изменена SQL-фильтрация

`lib/data/review/drift_daily_usage_repository.dart` — единственное изменение
production-кода; агрегация и границы дня не менялись.

```sql
-- было
SELECT COUNT(*) AS total,
       COALESCE(SUM(CASE WHEN actual_days IS NULL THEN 1 ELSE 0 END), 0) AS new_cards
FROM review_logs
WHERE reviewed_at >= ? AND reviewed_at < ? AND mode <> ?

-- стало
SELECT COUNT(*) AS total,
       COALESCE(SUM(CASE WHEN actual_days IS NULL THEN 1 ELSE 0 END), 0) AS new_cards
FROM review_logs
WHERE reviewed_at >= ? AND reviewed_at < ? AND scheduled_days IS NOT NULL
```

- Параметров стало два (`from`, `to`), `Variable<String>(reviewModePractice)`
  удалён; импорт `domain/review/review.dart` стал не нужен.
- День по-прежнему `DailyLimits.localDayUtc(now)` — локальная полночь,
  полуинтервал `[from, to)`, UTC-epoch в `reviewed_at`; время чтения и записи
  не менялось.
- Разделение new/review не менялось: `actual_days IS NULL` → новые, иначе
  повторные, но теперь **только среди FSRS-строк**.
- Контракт зафиксирован в doc-комментарии репозитория (ADR-025, ADR-032,
  SM-003): кто пишет `scheduled_days`, почему `mode` не классификатор, почему
  `actual_days` — признак новизны.

---

## 5. Совместимость с историческими записями

- Схема не менялась: `review_logs.scheduled_days` — nullable во всех снимках
  `drift_schemas/drift_schema_v1…v4.json` (одинаково); `schemaVersion` не
  поднимался, миграций нет.
- Все writer'ы за всю историю репозитория: `recordReview` (`6d6fa02`, с самого
  появления файла) всегда писал `scheduled_days`; `recordPractice`
  (`17bb65a`, с момента введения) всегда писал `NULL`. Значит в
  поддерживаемых БД:
  - нет настоящих FSRS-строк без `scheduled_days`;
  - нет тренировочных строк с `scheduled_days`;
  - старые `mode='feed'` (ADR-016) — настоящие FSRS-записи, считаются как
    раньше (и раньше не исключались: фильтр был только по `practice`).
- Строки с `mode <> 'practice'` и `scheduled_days = NULL` теоретически может
  дать только внешнее редактирование БД/повреждение; такие строки теперь не
  считаются FSRS-событиями (тест «scheduled_days NULL при actual_days — не
  FSRS-событие»). Ожидаемое количество в реальных БД — 0.
- Исторические записи не удалялись, не переписывались и не преобразовывались;
  запрос только читает.

---

## 6. Изменённые файлы

| Файл | +/− | Что |
|---|---:|---|
| `lib/data/review/drift_daily_usage_repository.dart` | +26/−15 | WHERE по `scheduled_days IS NOT NULL`, удалён избыточный `mode <> 'practice'` и его параметр; doc-контракт |
| `test/unit/data/review/daily_usage_repository_test.dart` | +223/−2 | реалистичный helper (`scheduled_days`), helper тренировки, 8 тестов SM-003 |
| `test/integration/daily_limits_flow_test.dart` | +308/−0 | `seedNewReviews` пишет `scheduled_days`; helpers будущей карточки/Study-сессии; 8 интеграционных тестов SM-003 |

`lib/data/review/drift_review_repository.dart` и
`lib/data/review/drift_practice_repository.dart` **не менялись** — контракт
подтверждён существующими тестами и историей, правка не требовалась.
Схема БД, миграции, ARB/l10n, экраны, движки сессий, `StudySessionController`,
`SPEC.md`, ADR, `AGENTS.md`, `journal/STATE.md`, существующие документы аудита —
не менялись.

---

## 7. Тесты

### 7.1. Unit на реальной Drift-БД (`AppDatabase.inMemory()`)

Helper `seedLog` теперь пишет поля так, как их пишет production: `classic` →
`scheduled_days` заполнен, `actual_days` по сценарию; `seedTraining` — строка
`DriftPracticeRepository` (`scheduled_days = NULL`). 8 существующих тестов
обновлены только через helper (их утверждения не ослаблены: они проверяют
new/repeat/день/undo/импорт на строках, которые теперь действительно
соответствуют `recordReview`).

Новые тесты:

1. `mode=test` без `scheduled_days` не увеличивает новые;
2. `mode=typing` без `scheduled_days` не увеличивает новые;
3. `mode=true_false` без `scheduled_days` не увеличивает новые;
4. количество тренировочных записей (6 строк, 4 режима) не расходует лимит;
5. смешанная история: 2 FSRS-события + 4 тренировки → new=1, repeats=1;
6. FSRS-события из разных режимов учитываются (`classic`/`test` → new,
   `typing`/`true_false` с `actual_days` → repeat);
7. нулевой `scheduled_days` (`due == reviewedAt`) — всё ещё FSRS-событие;
8. `scheduled_days = NULL` при наличии `actual_days` — не FSRS-событие.

### 7.2. Интеграция на реальной Drift-БД и production-графе провайдеров

`test/integration/daily_limits_flow_test.dart` (`ProviderContainer` с
`appDatabaseProvider` → реальные `DriftReviewRepository`,
`DriftPracticeRepository`, `DriftDailyUsageRepository`). Новые сценарии:

1–3. `StudySessionController` (реальный Scheduler + реальные репозитории) по
future-due карточке в режимах `test`/`typing`/`true_false`: строка журнала
есть (`mode` режима, `scheduled_days`/`actual_days` NULL), `cards.fsrs_json`/
`due`/`state` не изменились, `DailyReviewUsage` пустой, остаток дня полный, и
Классика того же дня берёт свою новую карточку (было — 0 из-за «съеденного»
лимита);
4. FSRS-событие из Теста по due-карточке — повторение (`scheduled_days` и
`actual_days` заполнены, remaining.reviews −1);
5. FSRS-ввод новой карточки из Теста — новая (`actual_days` NULL,
remaining.newCards −1);
6. `PracticeSessionEngine` (реальный `mode=practice`) — лимит не расходуется,
due/fsrs не меняются, карточка остаётся доступной Классике;
7. смешанная история дня: 3 тренировки future-due в трёх режимах + 1 реальное
FSRS-повторение → `new=0, repeats=1`, остаток `new=2, reviews=1`;
8. повтор тренировочной ошибки (`repeatMistakes`) — обе строки `mode=test` с
`scheduled_days = NULL`, расход дня пустой.

Существующие 9 интеграционных тестов (L45, новый день, накопление повторных,
undo, «0 — без лимита», ADR-028, продолжение без лимита) остались без
изменения утверждений; правка только в `seedNewReviews` (фикстура теперь
пишет `scheduled_days`, как production).

---

## 8. RED → GREEN

### 8.1. RED (до правки production-кода)

Команда: `fvm flutter test --no-pub` по двум файлам (33 теста).
**21 passed / 11 failed**, exit 1. Все падения — новые контрактные проверки
SM-003, ни одного падения в непреобразованных регрессиях.

| Тест | Ожидалось | Получено |
|---|---|---|
| unit `mode=test … не увеличивает новые` | newCards `0` | `1` |
| unit `mode=typing …` | `0` | `1` |
| unit `mode=true_false …` | `0` | `1` |
| unit `количество тренировочных записей …` | `DailyReviewUsage(0,0)` | `(new: 5, repeats: 0)` |
| unit `смешанная история …` | newCards `1` | `4` |
| unit `scheduled_days NULL при actual_days …` | `(0,0)` | `(new: 0, repeats: 1)` |
| integration `test/typing/true_false по future-due …` (3) | `(0,0)` | `(new: 1, repeats: 0)` |
| integration `смешанная история дня …` | `(0,0)` | `(new: 3, repeats: 0)` |
| integration `повтор тренировочной ошибки …` | `(0,0)` | `(new: 1, repeats: 0)` |

Два новых unit-теста корректно проходили и до правки (FSRS-строки из разных
режимов и нулевой `scheduled_days`) — это не «искусственное падение», а
защита от потери корректных данных. Три новых интеграционных теста (FSRS из
Теста, Practice) тоже проходили: их поведение не было дефектным.

### 8.2. GREEN (после минимальной правки)

Тот же набор: **33 / 33 passed**, exit 0. Повторный прогон после
`dart format` — 33 / 33.

---

## 9. Регрессионные проверки

| Проверка | Команда | Результат |
|---|---|---|
| Целевые (unit + integration лимитов) | `fvm flutter test --no-pub test/unit/data/review/daily_usage_repository_test.dart test/integration/daily_limits_flow_test.dart` | **33 passed**, exit 0 |
| Репозитории + политика лимитов/FSRS | `fvm flutter test --no-pub test/unit/data/review/ test/unit/domain/review_queue_limits_test.dart test/unit/domain/daily_limits_test.dart test/unit/ui/study/study_session_controller_test.dart test/unit/domain/study/study_queue_test.dart` | **68 passed**, exit 0 |
| Движки и режимы обучения | 12 файлов (`review/practice/feed` engine, `review/feed/constructor` integration, `study_modes`, `match_and_true_false`, экраны practice/review/feed, `session_builder`) | **161 passed**, exit 0 |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!**, exit 0 |
| Формат | `fvm dart format --set-exit-if-changed` по 3 изменённым файлам | 2 отформатированы (только новый код; при повторной проверке — 0 changed). Массового форматирования не было |
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **4391 passed, 1 skipped, 0 failed**, exit 0, ~7 мин 16 с |

Baseline до этапа — `4375 passed, 1 skipped` (IMPLEMENTATION_01 §7). Дельта —
**+16** (8 unit + 8 integration); удалённых/пропущенных тестов нет, `skip`/`ignore`
не добавлялись.

---

## 10. Проверка матрицы ожидаемого поведения

| Сценарий | Запись в истории | Расход лимита | Чем подтверждено |
|---|---|---|---|
| Новая карточка через Scheduler | `scheduled_days` число, `actual_days` NULL | как новая | unit 1, integration 5, `daily_limits_flow` L45 |
| Due-карточка через Scheduler | `scheduled_days` число, `actual_days` число | как повторение | unit 2, integration 4, `daily_limits_flow` |
| Переход в Learning | `recordReview`, интервал шага (не NULL) | new (если первая) / repeat (если due) | `review_repository_test`, зонд |
| Переход в Relearning | `recordReview`, интервал шага | repeat | `review_repository_test`, зонд |
| Practice | `mode=practice`, поля NULL | нет | unit 3, integration 6 |
| Test: future-due | `mode=test`, поля NULL | **нет** | integration 1 |
| Typing: future-due | `mode=typing`, поля NULL | **нет** | integration 2 |
| True/False: future-due | `mode=true_false`, поля NULL | **нет** | integration 3 |
| Feed | строк нет | нет | `feed_session_flow_test` (не менялся) |
| Match | строк нет | нет | `match_and_true_false_test` (не менялся) |
| Повтор ошибки | см. §11 | тренировочная ветка — нет; FSRS-ветка — **да** (SM-002) | integration 8 + зонд |

Расхождение с таблицей задания только в последней строке и по известной
причине SM-002 — см. §11.

---

## 11. Найденное, но сознательно не исправленное (границы этапа)

- **SM-002 (повтор ошибок вызывает Scheduler на устаревшем снимке)** —
  подтверждён зондом на реальной БД (временный тест создан, запущен и удалён):
  due-карточка в Тесте, неверный ответ → `DailyReviewUsage(new: 0,
  repeats: 1)`, строка `test/0.00694/10.125`; `repeatMistakes()` →
  `writesFsrs = true` (снимок `_wrongCards` с прошлым `due`) → вторая
  FSRS-строка `test/83.0/0.0`, расход `repeats: 2`. Это двойное применение
  FSRS и двойной расход дня — ровно SM-002; исправление — этап 4, в этой
  итерации код retry не менялся.
- **SM-004** (undo не восстанавливает `_wrongCards`), **SM-005** (retry теряет
  исходный результат), **SM-006** (статистика читает все строки журнала без
  разделения FSRS/тренировок), **SM-001** (закрыт этапом 2),
  **SM-007…SM-013** — не трогались.
- **`lib/domain/review/daily_limits.dart`**: doc-комментарий класса
  `DailyReviewUsage` описывает new/repeat, но не говорит, что в расход дня
  попадают только FSRS-строки. Файл не входит в разрешённую область этапа
  (production-правка — только SQL репозитория), поэтому не менялся; контракт
  зафиксирован в doc-комментарии репозитория и тестами. Кандидат на
  комментарий-контракт в этапе 8/1.
- **AR-09** («`scheduled_days IS NOT NULL` — неявный контракт») теперь
  задокументирован в коде репозитория и покрыт тестами обеих сторон
  (`review_repository_test` — всегда заполнен; `practice_repository_test` —
  всегда NULL; unit-тесты лимитов — классификация).
- Расхождение документации: `ADR-033`/L88 утверждали, что новые режимы не
  учитываются лимитами; фактически практические строки учитывались. Поведение
  исправлено, но ADR/L88/`journal/STATE.md` не правились (вне области этапа).

---

## 12. Самопроверка по §6 задания (финальный diff)

| Проверка | Результат |
|---|---|
| Retry и статистика не затронуты | `study_session_controller.dart`, `drift_statistics_repository.dart` — в diff отсутствуют |
| FSRS-правила не изменились | `Scheduler`, `CardSchedulingMapper`, `drift_review_repository.dart` — без изменений; FSRS-строки в тестах не менялись по содержимому |
| Разрешённые new/due ведут себя как раньше | 161 регрессионный тест режимов + `daily_limits_flow` L45/ADR-028 зелёные |
| Границы дня не изменились | SQL-окно `[from, to)` и `DailyLimits.localDayUtc` без правок; тесты границ зелёные |
| Новых миграций/схемы нет | `lib/data/db/`, `drift_schemas/`, `schemaVersion` — без изменений |
| Пользовательские изменения не затронуты | список `M`/`??` изменился только тремя файлами этапа |
| SQL соответствует контракту | одно условие `scheduled_days IS NOT NULL`, без дублирования `mode` |
| UI не потребовал изменений | экраны/провайдеры лимитов не менялись; интеграционные тесты подтверждают остаток/блокировку |

---

## 13. Финальное состояние Git

- Ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` — без изменений.
- `git status --short`: **455 строк** = 88 `M` + 0 staged + 367 `??`
  (было 452 = 85 `M` + 367 `??`). Новые `M` — только:
  `lib/data/review/drift_daily_usage_repository.dart`,
  `test/unit/data/review/daily_usage_repository_test.dart`,
  `test/integration/daily_limits_flow_test.dart`.
- Удалённых/переименованных файлов нет; `git add`, коммиты, push, reset,
  clean, stash — не выполнялись.
- Временные артефакты прогонов (`.dsh-full-run-sm003.log`, зонд
  `test/integration/_sm003_retry_probe_test.dart`) удалены после фиксации
  результатов; строка `?? Redesign/` не изменилась (отчёт лежит внутри уже
  untracked-каталога).
- Пользовательские изменения, существовавшие до этапа (REDESIGN-04…30, CF-39/
  CF-40, `SessionOrigin` в builder/plan/тестах, все 367 untracked-артефактов) —
  сохранены без откатов и перезаписей.
