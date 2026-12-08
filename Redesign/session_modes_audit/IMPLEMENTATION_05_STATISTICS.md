# IMPLEMENTATION 05 — статистика: только настоящие FSRS-события (SM-006)

**Этап:** шестой шаг после аудита (`IMPLEMENTATION_PLAN.md`, этап 6).
**Дата:** 2026-12-06, Europe/Moscow. **Статус:** реализовано; новые, целевые и
регрессионные тесты зелёные, полный офлайн-прогон зелёный, `flutter analyze` без
замечаний; коммит и push не выполнялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялись).

---

## 1. Исходное состояние Git и защита пользовательских изменений

| Параметр | До работы | После работы |
|---|---|---|
| `git status --short` | **462 строки**: 90 `M`, 0 staged, 372 `??` (совпадает с `IMPLEMENTATION_04_CLASSIC_LEARNING_RELEARNING.md` §12) | **471 строка**: 98 `M`, 0 staged, 373 `??` |
| Ветка / HEAD | `main` / `c00a46b…` | не менялись |
| Staged | нет | нет |
| Коммиты / push | — | не выполнялись; `git add`, `reset`, `clean`, `stash`, массовый `checkout` не вызывались |
| Удалённые/переименованные файлы | — | нет |

Прирост `git status` — **+8 `M` и +1 `??`, ровно файлы этапа**:

- `M lib/domain/statistics/statistics.dart`;
- `M lib/data/statistics/drift_statistics_repository.dart`;
- `M test/unit/domain/statistics_calculator_test.dart`;
- `M test/unit/data/statistics/drift_statistics_repository_test.dart`;
- `M test/integration/settings_statistics_flow_test.dart`;
- `M test/widget/statistics_screen_test.dart`;
- `M test/widget/statistics_charts_layout_test.dart`;
- `M tool/screenshots/audit2_test.dart` — вынужденная правка фикстуры
  скриншот-харнесса (модель `ReviewSample` получила обязательное поле;
  `tool/audit14`, `tool/audit16`, `tool/audit18` — untracked-каталоги,
  их porcelain-строки не изменились);
- `?? test/integration/statistics_flow_test.dart` — новый интеграционный тест.

Остальные 462 исходные записи — пользовательские незакоммиченные изменения
(REDESIGN-04…30, CF-39/CF-40, правки этапов SM-001…SM-007) — **сохранены**:
откатов, перезаписей и `git add` не было. Файлы `lib/ui/statistics/*`,
`DriftDailyUsageRepository`, `StudySessionController`, движки сессий, ARB,
схема БД, миграции, `pubspec.yaml` — не менялись.

Факты окружения: FVM **4.3.2**, Flutter **3.47.9**, Dart **3.13.7**.
Базовый прогон области до правок: **39 passed**, exit 0.

---

## 2. Подтверждённая причина SM-006

`DriftStatisticsRepository.load` читал **все** строки `review_logs` за 365 дней
без какого-либо признака FSRS
(`lib/data/statistics/drift_statistics_repository.dart:48-58`), `ReviewSample`
не содержал `mode`/`scheduled_days` (`lib/domain/statistics/statistics.dart:8-24`),
и `StatisticsCalculator.build` считал **по одному и тому же списку** удержание,
слабые темы, карту года, неделю и счётчик года
(`lib/domain/statistics/statistics.dart:191-215`).

При этом writers журнала различают события не по `mode`, а по
`scheduled_days` (подтверждено кодом и историей предыдущих этапов):

| Источник записи | `mode` | `scheduled_days` | `actual_days` | FSRS-событие |
|---|---|---|---|---|
| `DriftReviewRepository.recordReview` ← Classic/конструктор | `classic` | **число** | NULL/число | **да** |
| `recordReview` ← Study (`test`/`typing`/`true_false`), карточка due/new | mode режима | **число** | NULL/число | **да** |
| `recordReview` ← Learning/Relearning шаг Scheduler (SM-007) | mode сессии | **число** | число | **да** |
| Историческая «Лента» до ADR-044 (`mode=feed`) | `feed` | число | по `lastReview` | **да** (историческое) |
| `DriftPracticeRepository.recordPractice` ← Practice | `practice` | NULL | NULL | нет |
| `recordPractice` ← Retry после ошибки (SM-002/SM-004/SM-005) | `practice` | NULL | NULL | нет |
| `recordPractice` ← Study, future-due | `test`/`typing`/`true_false` | NULL | NULL | нет |
| Новая «Лента» (ADR-044), Match | — | строк нет | — | нет |

Поэтому дефект — не «неверный mode в SQL», а **отсутствие типизированного
признака события**: тренировочные строки (`scheduled_days IS NULL`) попадали в
удержание и слабые темы наравне с реальными повторениями, а retry добавлял
второй вклад по уже оценённой карточке.

---

## 3. Карта исследованных показателей

Прослежены все места, читающие `review_logs` и производные агрегаты
(`grep` по `lib/`, `test/`, история writers).

| Показатель | Источник | Формула | Что учитывал | Целевая семантика |
|---|---|---|---|---|
| `StatisticsSnapshot.reviews30` | `review_logs` за 365 дней | число строк в окне 30 дней | **все** строки | только FSRS-события (знаменатель удержания) |
| `remembered30` | там же | строки с `rating > 1` в окне 30 дней | **все** | только FSRS-события с `rating > 1` |
| `retention30` | вычисляется из двух выше | `remembered30 / reviews30`, `null` при 0 | смешанный набор | FSRS-события, тот же набор в числителе и знаменателе |
| `weakTopics` | `review_logs` + `cards.tags_json` | по тегу: ≥ 5 оценок и доля Again ≥ 20 %, топ-5 | **все** | только FSRS-события; одна карточка с несколькими тегами учитывается в каждом теге один раз |
| `heatmap` (365 дней) | `review_logs` | число оценок в локальный день | все | **общая учебная активность** — все записи (ADR-025) |
| `week` (7 дней) | `review_logs` | число оценок в локальный день | все | **общая учебная активность** — все записи |
| `totalReviewsYear` (KPI «Повторений за год», empty-state, семантика карты) | `review_logs` | число строк в окне года | все | **общая учебная активность** |
| `streak` (KPI «Текущая серия») | `heatmap` в UI | подряд идущие дни с count > 0 | все | производная от общей активности |
| `activeDays` / «дней активности из 365» | `heatmap` в UI | дни с count > 0 | все | производная от общей активности |
| `forecast` (7 дней) | `cards.due` (не `new`, не `suspended`) | раскладка по дням | только расписание | FSRS-план; журнал не участвует |
| `tokensWeek` | `generation_jobs` | сумма токенов за 7 дней | — | не относится к SM-006 |
| Счётчики колоды (`total/new/inProgress/due`) | `cards` (SQL `LEFT JOIN cards`) | `COUNT/SUM` по `state`, `due` | состояние карточек | не зависит от журнала; тренировка карточку не меняет |
| Прогресс/итоги сессии (`ratedCount`, точность) | память экрана/движка | локальные счётчики | — | не статистика журнала |
| `DailyReviewUsage` (дневные лимиты) | `review_logs` | `COUNT`, `actual_days IS NULL` | с SM-003: только `scheduled_days IS NOT NULL` | уже соответствовал контракту; не менялся |
| `LeechRepository.failureCounts` (фильтр «Пиявки» конструктора) | `review_logs.rating = 1` | `COUNT` по карточке | все Again, включая тренировку | **не тронуто**: это фильтр конструктора, а не экран статистики; см. §12 |

Метрики, **сочетающие источники**, отсутствуют: прогноз строится отдельно по
`cards.due`, статистика журнала — отдельным запросом, JOIN между `review_logs`
и `cards` в статистике нет (теги читаются отдельным запросом в `Map`, поэтому
дублирования событий из-за JOIN невозможно; повторное агрегирование
агрегатов также отсутствует).

**Путь данных (единственный):**

```
review_logs ──SELECT (окно 365 дней)──▶ DriftStatisticsRepository
   ▶ ReviewSample(cardId, rating, reviewedAt, scheduledDays)
   ▶ StatisticsCalculator.build (разделение FSRS/активность)
   ▶ StatisticsSnapshot
   ▶ statisticsProvider (FutureProvider.autoDispose)
   ▶ StatisticsScreen ─▶ StatisticsHeatmap / StatisticsWaveform /
                          StatisticsBarChart, KPI-плитки, слабые темы
```

Кэша, который «запоминал» бы старый критерий, нет: провайдер `autoDispose`
пересчитывает снимок при каждом открытии экрана.

---

## 4. Единый критерий настоящего FSRS-события

Определение зафиксировано в домене:

```dart
/// `review_logs.scheduled_days`
final double? scheduledDays;

/// Настоящее событие Scheduler: заполнен запланированный интервал.
bool get isFsrsEvent => scheduledDays != null;
```

- `scheduled_days IS NOT NULL` — реальное событие Scheduler (включая `0`,
  исторический Feed и каждый шаг Learning/Relearning);
- `scheduled_days IS NULL` — тренировочная попытка без FSRS-планирования
  (Practice, Retry, future-due Study);
- `mode` **не** используется как классификатор: `test`/`typing`/`true_false`
  пишут оба вида строк, `feed` содержит исторические настоящие события.

Репозиторий передаёт факт из БД без потери информации
(`scheduledDays: row.scheduledDays`), калькулятор применяет критерий в одном
месте. Это исключает «слегка отличающиеся SQL-фильтры» в каждом показателе и
не требует второй выборки журнала.

---

## 5. Как исправлена фильтрация

`StatisticsCalculator.build` разделяет **один проход** по записям:

1. запись в окне года → `totalReviewsYear++`, `heatmap[день]++`,
   `week[день]++` — это общая учебная активность (ADR-025);
2. `if (!review.isFsrsEvent) continue;` — дальше только настоящие события:
   `reviews30`/`remembered30` и накопление слабых тем.

Математика retention и формула слабой темы **не менялись** (порог 5 оценок и
20 % Again, сортировка, топ-5, `errorRate`, `null` при пустой выборке,
округление — как раньше). Изменён только состав данных, попадающих в эти
показатели.

Почему не «один SQL-фильтр на всё»: у экрана два намеренно разных смысла.
ADR-019 §4 задаёт карту как «интенсивность числа повторений в этот день», а
ADR-025 §«Последствия» прямо фиксирует: «счётчики активности по журналу (карта
365) их [тренировки] учитывают как факт работы — это осознанно». Поэтому
удержание и слабые темы (FSRS) отделены от активности, а не «отфильтровано
всё подряд»; при этом отдельного нового показателя «тренировочная активность»
не вводилось (запрет на новые статистические функции).

---

## 6. Контракты отдельных показателей

### 6.1. Удержание

- Учитывает только `ReviewSample.isFsrsEvent`; Practice, Retry, future-due
  Study исключены.
- Знаменатель и числитель — один и тот же набор: `reviews30` инкрементируется
  вместе с проверкой `rating > 1` в одной и той же ветке.
- Настоящие события из Test/Typing/TrueFalse и исторического Feed сохранены.
- Формула прежняя: доля `rating > 1`; Again = ошибка; Hard/Good/Easy =
  «вспомнил»; пустая выборка → `null` (UI показывает «нет данных»), деления на
  ноль нет.
- Уточнение по смыслу (не переименовывалось): это **доля успешных оценок**
  FSRS, а не вероятность вспоминания, рассчитанная по интервалам — показатель
  остаётся в прежнем продуктовом смысле, исправлен только состав событий.

### 6.2. Слабые темы

- Только настоящие FSRS-события: тренировочная ошибка не создаёт и не
  «разбавляет» FSRS-слабость.
- Связь с карточкой/тегами — как раньше (`cards.tags_json`, карта тегов).
- Несколько тегов одной карточки учитываются в каждом теге по одному разу
  (`Set<String> uniqueTags` внутри записи), JOIN отсутствует — дублирования
  нет.
- Сортировка: доля ошибок → число ошибок → тег; топ-5; пороги прежние.
- Настоящие FSRS-ошибки из Test/Typing/TrueFalse продолжают влиять.

### 6.3. Количество повторений

- В приложении нет отдельного «FSRS-счётчика повторений», кроме счётчика
  карты/недели и `reviews30` в панели удержания. `reviews30` — FSRS-only
  (метрика удержания); карта/неделя/`totalReviewsYear` — общая активность по
  ADR-025.
- Retry и Practice не увеличивают `reviews30` и вклад слабых тем; число
  FSRS-повторов растёт только от реальных вызовов Scheduler.
- Один реальный шаг Learning/Relearning = отдельная строка журнала = отдельное
  событие (не объединяется); ожидание/countdown/автопереход не пишут журнал.
- `actual_days`/`scheduled_days` не пересчитывались и остаются в прежней
  семантике; новых полей нет.

### 6.4. Календарь и общая активность

- Семантика — любая учебная работа (ADR-025): Practice, Retry, Test/Typing/
  TrueFalse training остаются в карте, неделе, KPI «Повторений за год», серии и
  «днях активности».
- Это зафиксировано тестами: тренировки не меняют удержание/слабые темы, но
  видны в активности (unit, Drift-БД, integration, widget).
- Подписи ARB не менялись: «Календарь повторений», «Повторений за год»,
  «Дней активности» остаются корректными для «факта работы»; смысл показателей
  разведён по панелям, а не по одному общему фильтру.

### 6.5. Колоды и карточки

- У колоды и карточки **нет** метрик из `review_logs`: `DeckSummary`
  (`total/new/inProgress/due`) собирается из `cards`; отдельной карточной
  аналитики в приложении нет.
- Поэтому Practice/Retry не могут исказить счётчики колоды: карточка не
  меняется (подтверждено integration-тестом на production-проводке).
- «Дата последнего повторения» в UI отсутствует; ближайшее к этому — `due` и
  `fsrs_json.lastReview` карточки, которые тренировка не перезаписывает.
  Integration-тест фиксирует: более поздний Retry не меняет ни момент
  последнего FSRS-события в журнале, ни `lastReview`/`due` карточки.
- Общая статистика и сводка колоды не расходятся: они отвечают на разные
  вопросы (журнал vs расписание).

---

## 7. Архитектура решения

- **Единственное определение** — `ReviewSample.isFsrsEvent`
  (`domain/statistics`), домен без Flutter/БД.
- **Репозиторий** — только чтение и перенос факта `scheduled_days`; второй
  выборки/отдельного метода «FSRS-истории» не понадобилось (одна выборка
  журнала на снимок).
- **Калькулятор** — применяет критерий ровно в одной ветке; SQL-агрегации не
  усложнялись, расчёт остаётся в Dart, как и раньше (данные маленькие —
  агрегация по годам выполнялась в Dart и до этапа).
- Дублирования фильтра в нескольких запросах нет; `mode` нигде не участвует.

---

## 8. Legacy-совместимость

- `review_logs.scheduled_days` — `REAL NULL` во всех снимках схемы
  `drift_schemas/drift_schema_v1…v4.json`; `schemaVersion` не менялся,
  миграций нет.
- В истории репозитория было ровно два writer'а: `recordReview` с самого
  появления всегда пишет число, `recordPractice` с момента введения — NULL.
  Значит старые настоящие события (включая исторический `mode=feed` до
  ADR-044) остаются FSRS-событиями и не теряются.
- Новая «Лента» (ADR-044) и Match по-прежнему не пишут журнал — «пустых»
  событий нет.
- Строка с `scheduled_days IS NULL` и заполненным `actual_days` возможна только
  при внешнем повреждении/правке БД; она трактуется как тренировка и покрыта
  тестом. Ожидаемое количество в реальных БД — 0.
- Исторические данные не удалялись, не переписывались и не преобразовывались.

---

## 9. Изменённые файлы

**Production:**

| Файл | +/− | Что |
|---|---:|---|
| `lib/domain/statistics/statistics.dart` | +59/−7 | `ReviewSample.scheduledDays` + `isFsrsEvent`; разделение FSRS/активности в `build`; контрактные doc-комментарии снимка и полей |
| `lib/data/statistics/drift_statistics_repository.dart` | +14/−0 | передача `scheduled_days` в сэмпл; doc-контракт источника |

**Тесты:**

| Файл | +/− | Что |
|---|---:|---|
| `test/unit/domain/statistics_calculator_test.dart` | +126/−4 | helper `scheduledDays`/`training`; группа SM-006 (5 тестов) |
| `test/unit/data/statistics/drift_statistics_repository_test.dart` | +357/−2 | production-реалистичный helper (`scheduled_days`), helper `insertTraining`; группа SM-006 на реальной Drift-БД (8 тестов) |
| `test/integration/statistics_flow_test.dart` | новый, 407 строк | production-граф + реальные writer'ы + `StudySessionController`; сводка колоды и неизменность карточки (5 тестов) |
| `test/integration/settings_statistics_flow_test.dart` | +1 | seed пишет `scheduled_days` (production-realistic) |
| `test/widget/statistics_screen_test.dart` | +63/−8 | `scheduledDays` в фикстурах; widget-тест SM-006 |
| `test/widget/statistics_charts_layout_test.dart` | +8/−8 | `scheduledDays` в фикстурах |
| `test/widget/statistics_kpi_layout_test.dart` | правка фикстур | `scheduledDays` (файл уже untracked до этапа) |
| `tool/screenshots/audit2_test.dart` | +2 | вынужденная правка фикстуры харнесса; `tool/audit14/16/18` — untracked-каталоги |

Не менялись: `DriftDailyUsageRepository`, `StudySessionController`,
`DriftPracticeRepository`, `DriftReviewRepository`, `Scheduler`,
`ReviewSessionEngine`, `PracticeSessionEngine`, `FeedSessionEngine`,
`DriftDeckRepository`, `DriftLeechRepository`, ARB/l10n, схема БД, миграции,
`pubspec.yaml`.

---

## 10. Тесты и RED → GREEN

### 10.1. RED (до правки калькулятора)

Сначала добавлен только скелет API (`scheduledDays` + `isFsrsEvent`, передача
из репозитория), затем новые тесты. Код компилировался, падения —
assertion-level.

```
fvm flutter test --no-pub \
  test/unit/domain/statistics_calculator_test.dart \
  test/unit/data/statistics/drift_statistics_repository_test.dart
→ +18 −10 (28 тестов), exit 1
```

| Тест | Ожидалось | Получено |
|---|---|---|
| calculator «тренировка не искажает удержание…» | `reviews30 = 1` | `6` |
| calculator «нулевой запланированный интервал…» | `reviews30 = 1` | `2` |
| calculator «числитель и знаменатель…» | `reviews30 = 2` | `6` |
| calculator «тренировка не разбавляет…тему» | `reviews темы = 5` | `10` |
| calculator «только тренировки…» | `reviews30 = 0` | `3` |
| repo «тренировки Test/Typing/TrueFalse…» | `reviews30 = 1` | `4` |
| repo «Practice и Retry не меняют…» | `reviews30 = 5` | `9` |
| repo «scheduled_days = 0…» | `reviews30 = 1` | `2` |
| repo «scheduled_days NULL при actual_days…» | `reviews30 = 0` | `1` |
| repo «смешанная история…» | `reviews30 = 5` | `10` |

**2 новых теста проходили и до правки** и не падали искусственно:
«настоящие FSRS-события Test/Typing/TrueFalse учитываются» и «историческое
событие Ленты с `scheduled_days` остаётся FSRS» — это контракты, которые
старый код соблюдал (FSRS-строки не исключались).

### 10.2. GREEN

```
fvm flutter test --no-pub \
  test/unit/domain/statistics_calculator_test.dart \
  test/unit/data/statistics/drift_statistics_repository_test.dart
→ +28: All tests passed!
```

### 10.3. Mutation-проверка чувствительности

Интеграционные тесты добавлены после GREEN (их предмет — реальная Drift-БД и
production-проводка), поэтому чувствительность доказана мутацией: строка
`if (!review.isFsrsEvent) continue;` временно отключена.

```
fvm flutter test ... statistics_calculator_test.dart \
  ...drift_statistics_repository_test.dart \
  test/integration/statistics_flow_test.dart \
  test/widget/statistics_screen_test.dart
→ +25 −15 (40 тестов), exit 1
```

Падения во всех четырёх слоях, в том числе widget-тест («100 %» удержания
исчезает, потому что тренировки разбавляют выборку). Файл восстановлен
побайтово: SHA-256 до/после
`505ED66FBECE4B634E33190308BFCCAB9D22B0302CFC6DB4CE9F8CD08EB10993`;
после восстановления тесты снова зелёные, маркер мутации в коде отсутствует.

### 10.4. Добавленные тесты (19)

Калькулятор (5): тренировка не искажает удержание, но остаётся активностью;
нулевой запланированный интервал — настоящее FSRS-событие; числитель и
знаменатель удержания — один набор FSRS-событий; тренировка не разбавляет
существующую FSRS-слабую тему; только тренировки: активность есть, FSRS-метрик
нет.

Репозиторий на реальной Drift-БД (8): тренировки Test/Typing/TrueFalse не
попадают в FSRS-метрики; настоящие FSRS-события Test/Typing/TrueFalse
учитываются; историческое событие Ленты с `scheduled_days` остаётся FSRS;
Practice и Retry не меняют удержание и слабые темы; `scheduled_days = 0` —
настоящее FSRS-событие; `scheduled_days NULL` при `actual_days` не считается
FSRS-событием; каждый шаг Learning/Relearning — отдельное FSRS-событие;
смешанная история: FSRS по всем режимам и тренировки.

Интеграция на production-графе (5): writer-контракт (`recordReview` —
`scheduled_days`, `recordPractice` — NULL); FSRS-события всех режимов
учитываются, тренировки — только активность; повторный Retry не меняет
FSRS-статистику (включая момент последнего FSRS-события и `lastReview`);
сводка колоды и карточка не зависят от тренировочных записей; `StudySessionController`:
FSRS из Теста учитывается, future-due — нет.

Widget (1): SM-006 — тренировки видны в активности, но не в удержании и не в
слабых темах.

Существующие тесты не ослаблены: утверждения сохранены, изменены только
фикстуры (production-реалистичный `scheduled_days`) и обязательные поля модели.
Удалённых/пропущенных тестов нет, новых `skip`/`ignore` нет.

### 10.5. Прогоны

| Набор | Команда | Результат |
|---|---|---|
| Целевой (статистика) | `fvm flutter test --no-pub` по 8 файлам статистики | **58 passed**, exit 0 |
| Регрессия области | review/practice репозитории, `daily_limits_test`, `review_queue_limits`, `daily_limits_flow`, `study_session_controller`, `review_session_learning_queue`, `review_session_engine`, `review_session_flow`, `study_modes`, `study_queue` | **172 passed**, exit 0 |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!**, exit 0 |
| Формат | `fvm dart format --set-exit-if-changed` по 13 изменённым файлам | 0 changed, exit 0 |
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **4515 passed, 1 skipped, 0 failed**, exit 0, ~6:17 |

Baseline этапа SM-007: 4496 passed + 1 skipped. Дельта **+19** — ровно новые
тесты (5 + 8 + 5 + 1); удалённых и пропущенных нет. Golden/live исключены
штатным тегом, как в baseline.

---

## 11. UI

- Визуальных изменений нет: экран собирается из `StatisticsSnapshot`, а
  агрегаты исправлены под ним.
- Подписи ARB остались корректными: панели удержания/слабых тем — FSRS,
  карта/неделя/«Повторений за год»/«Дней активности» — общая активность
  (ADR-025).
- Пустые выборки: `retention30 == null` → «нет данных»/порог выборки; пустая
  неделя → сообщение; пустой прогноз → сообщение; экран не падает на
  практике-без-FSRS (активность есть, FSRS-метрики нулевые).
- Старые данные отображаются без исключений (исторический Feed учтён).

---

## 12. Совместимость с предыдущими этапами

- **SM-001** — future-due не входит в Classic-план, `ReviewSessionEngine`
  перепроверяет `isDueForStudy`; тренировочных строк по таким карточкам в
  статистике FSRS нет (фильтр `scheduled_days`).
- **SM-002/004/005 (Retry)** — повтор ошибок пишет строку
  `PracticeRepository` (`mode=practice`, поля NULL) и не вызывает Scheduler:
  удержание, слабые темы, `reviews30`, дата последнего FSRS-события не меняются
  (unit, Drift-БД, integration).
- **SM-003 (дневные лимиты)** — `DriftDailyUsageRepository` не менялся; его
  фильтр `scheduled_days IS NOT NULL` семантически совпадает с критерием
  статистики; тесты лимитов зелёные.
- **SM-007 (Learning/Relearning)** — каждый шаг — отдельная строка
  `recordReview` с `scheduled_days`; статистика считает каждый шаг отдельным
  событием, ожидание/автопереход событий не создают (движок не менялся).
- **ADR-044 (Лента)** — новых записей не пишет; исторические `mode=feed` с
  `scheduled_days` остаются в FSRS-аналитике.
- **Схема БД/миграции** — не менялись.

---

## 13. Намеренно не изменено (границы этапа)

- `DriftLeechRepository` (счётчики провалов для фильтра «Пиявки» конструктора)
  по-прежнему считает `rating = 1` по всем строкам, включая практику: это
  фильтр конструктора, а не экран FSRS-статистики (ADR-025 трактует Again как
  честный признак сложности). Изменение задело бы конструктор — запрещённая
  область. Кандидат на отдельное решение владельца.
- `DriftDailyUsageRepository`, `StudySessionController`, движки сессий,
  `DriftReviewRepository`, `DriftPracticeRepository`, Scheduler — не менялись.
- Схема БД, миграции, ARB, UI-структура и дизайн — не менялись.
- Match/Feed-функциональность (SM-008/009/010), классификатор `canWriteFsrs`
  (SM-011), suspended в Match (SM-012), undo на завершении (SM-013) — не
  начинались.
- Новые статистические показатели не добавлялись.

---

## 14. Финальное состояние Git

- Ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` — без
  изменений.
- `git status --short`: **471 строка** = 98 `M` + 0 staged + 373 `??`
  (было 462 = 90 `M` + 372 `??`). Прирост — только 8 `M` и 1 `??` файлов этапа
  (§1), плюс отчёт внутри уже untracked `Redesign/` (porcelain-строка не
  меняется).
- Удалённых/переименованных файлов нет; `git add`, коммиты, push, reset,
  clean, stash — не выполнялись.
- Пользовательские изменения (REDESIGN-04…30, CF-39/CF-40, все 462 исходные
  записи) сохранены без откатов и перезаписей.
- Временные артефакты прогонов хранились в `%TEMP%`; зонд/мутация удалены,
  `statistics.dart` восстановлен побайтово (SHA-256 совпал).

---

## 15. Критерии приёмки (§13 задания)

- [x] Критерий FSRS-события подтверждён (`scheduled_days IS NOT NULL`,
  `ReviewSample.isFsrsEvent`).
- [x] Настоящие FSRS-события Classic/Test/Typing/TrueFalse учитываются.
- [x] Исторические FSRS-события Feed сохраняются.
- [x] Practice, Retry и future-due Test/Typing/TrueFalse исключены из
  FSRS-аналитики.
- [x] Retention использует только FSRS-события, числитель и знаменатель
  согласованы; тренировки не меняют retention.
- [x] Слабые темы не учитывают тренировочные ошибки, настоящие FSRS-ошибки
  влияют; JOIN не дублирует события.
- [x] Learning/Relearning — отдельные реальные события.
- [x] Статистика колод/карточек согласована с общей (журнальных счётчиков там
  нет; тренировка не меняет карточку/сводку — тест).
- [x] Общая учебная активность сохраняет продуктовую семантику ADR-025.
- [x] Тесты на реальной тестовой Drift-БД; новые и регрессионные тесты
  проходят; `flutter analyze` чистый; полный набор проходит.
- [x] Нет изменений схемы БД/миграций, исторические данные не тронуты,
  пользовательские незакоммиченные изменения сохранены.

---

## 16. Остаточные ограничения и кандидаты на следующий этап

- Удержание — доля успешных FSRS-оценок; это не «вероятность вспоминания по
  интервалам». Смысл сохранён, переименование продукта не выполнялось.
- Практика-без-FSRS теперь не даёт удержания/слабых тем (это целевой контракт
  SM-006), но остаётся в календаре/неделе/счётчике активности по ADR-025.
  Отдельного показателя «тренировочные попытки» в приложении нет и не
  добавлялось.
- Счётчик «Пиявок» конструктора (`rating=1` без фильтра) — известное
  расхождение с FSRS-контрактом, оставлено сознательно (§13).
- Per-deck/пер-card аналитика по журналу в приложении отсутствует; при её
  появлении обязана использовать `ReviewSample.isFsrsEvent`, а не свой SQL.
