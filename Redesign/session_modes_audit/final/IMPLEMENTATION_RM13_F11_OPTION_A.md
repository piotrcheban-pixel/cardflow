# IMPLEMENTATION_RM13_F11_OPTION_A — «Карточки с частыми ошибками»

**Срез:** `main` @ `c00a46bfd1d04c0acf02c38fde4c18b153545098` (`c00a46b`), рабочее дерево с изменениями REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01…RM-14.
**Дата:** 2026-12-06, Europe/Moscow.
**Статус:** RM-13 / F-11 **закрыт** решением владельца **A**. Production SQL и runtime-алгоритм leech не изменялись; изменено пользовательское объяснение показателя.
**Коммиты/push:** не выполнялись; `git add .`, reset/clean/stash не использовались.

---

## 1. Подтверждённое решение владельца и дата

6 декабря 2026 года владелец продукта подтвердил **вариант A** из исследования
[`PRODUCT_DECISION_F11_LEECH_SEMANTICS.md`](PRODUCT_DECISION_F11_LEECH_SEMANTICS.md):

> сохранить существующий алгоритм leech без изменений, но сделать назначение,
> критерий и область подсчёта понятными пользователю.

Принятые правила (не менялись):

- источник — `review_logs`;
- `rating = 1`;
- все `mode`, включая Practice и Retry;
- `scheduled_days` не фильтр;
- без ограничения по дате: вся доступная история;
- область — выбранные колоды;
- порог 8 и более;
- Undo удаляет вклад отменённой записи существующим механизмом.

Weak topics не менялся: FSRS-события, окно 365 дней, теги, ≥5 повторов и ≥20 % Again, Top-5.

---

## 2. Исходный контракт F-11

Из `FINAL_REMEDIATION_PLAN.md` §RM-13:

> weak topics с SM-006 — FSRS-only, leech-фильтр конструктора считает
> `rating=1` по всем mode (включая Retry/Practice). Это осознанно (ADR-025), но
> названия/подсказки могут вводить в заблуждение.

Из `FINAL_INTEGRATION_AUDIT.md` §9.3:

> weak topics (SM-006) — только FSRS-события; `DriftLeechRepository` считает
> `rating=1` по всем mode, включая Practice/Retry. ADR-025 это осознанно
> допускает, но семантика «слабой карточки» и «слабой темы» расходится.

F-11 — продуктовый вопрос, а не дефект целостности данных. Решение A не меняет
SQL; оно закрывает неоднозначность через пользовательское название и пояснение.

---

## 3. Текущая и сохранённая SQL-семантика

`lib/data/review/drift_leech_repository.dart:27-42` — **не изменялся**:

```sql
SELECT l.card_id AS card_id, COUNT(*) AS failures
FROM review_logs l
INNER JOIN cards c ON c.id = l.card_id
WHERE l.rating = 1 AND c.deck_id IN (?, …)
GROUP BY l.card_id
```

Сохранено:

| Условие | Значение |
|---|---|
| `rating` | только `1` (Again / «Не знаю») |
| `mode` | все режимы; фильтра нет |
| `scheduled_days` | не используется; NULL-строки считаются |
| Дата | без окна; вся доступная история |
| Порог | 8 (`leechFailureThreshold`), применяется в `SessionBuilder._matchesState` |
| Scope | выбранные колоды (`cards.deck_id IN (…)`) |
| Undo | удаляет точную строку; следующий запрос count её не видит |
| Weak topics | отдельная FSRS-семантика без изменений |

`git diff` по `drift_leech_repository.dart` и `leech_repository.dart` — пуст.
`DriftLeechRepository`, `LeechRepository`, `SessionBuilder`, `StatisticsCalculator`,
`DriftStatisticsRepository` не менялись.

---

## 4. Новое название и пояснение показателя

### 4.1. Пользовательское название

**«Карточки с частыми ошибками»** — вместо «Пиявки» в фильтре состояния
конструктора. Внутреннее техническое имя `Leech`/`leeches` сохранено (wireName
пресетов `leeches` не меняется).

### 4.2. Краткое пояснение в блоке «Состояние»

**«Частые ошибки: 8+ оценок «Не знаю» во всех режимах за всё время»** —
видимый подзаголовок секции.

### 4.3. Полное пояснение по «?»

Заголовок: **«Карточки с частыми ошибками»**.

Текст:

> «Карточки с частыми ошибками» — 8 и более оценок «Не знаю» во всех режимах,
> включая тренировку, за всё время. Учитываются выбранные колоды. Отменённые
> ответы не учитываются.

Покрывает обязательную информацию:

1. карточки с частыми ошибками;
2. порог 8+;
3. все режимы, включая тренировку;
4. вся история;
5. выбранные колоды;
6. Undo (отменённые ответы не учитываются).

В тексте нет формулировок «8 FSRS-провалов», «8 повторений FSRS», «за последние
дни», «слабые темы». Нет слова «FSRS» — подсчёт не ограничен FSRS.

**Примечание о «Снова»:** в интерфейсе CardFlow оценка `rating = 1` называется
**«Не знаю»** (`ratingAgain`, `lib/l10n/app_ru.arb:628`; `review_toolbar.dart:158`).
Формулировка «Снова» в приложении не используется, поэтому в UI взято реальное
название кнопки; внутренний `rating = 1` зафиксирован в ADR и тестах.

---

## 5. Все изменённые UI-места

| UI-элемент | Было | Стало | Причина |
|---|---|---|---|
| Чип состояния конструктора (`constructor-state-leeches`) | «Пиявки» | «Карточки с частыми ошибками» | Основное название по решению A |
| Подзаголовок секции «Состояние» | — | «Частые ошибки: 8+ оценок «Не знаю» во всех режимах за всё время» | Видимый критерий: порог, режимы, история |
| Кнопка «?» секции «Состояние» (`app-info-constructor-states`) | — | Открывает лист «Карточки с частыми ошибками» с полным критерием | Доступное объяснение, включая колоды и Undo |
| Подпись «Доступно карточек: N» | без изменений | без изменений | Количество по-прежнему считается из `failureCounts` |
| Состав плана сессии | без изменений | без изменений | Фильтр работает по-прежнему |

Других пользовательских мест с leech нет: отдельного экрана/счётчика leech в MVP
нет, A7.17 остаётся post-MVP. Внутренние имена `LeechRepository`,
`SessionStateFilter.leeches`, `constructor-state-leeches` сохранены.

Реализация — `lib/ui/session/session_constructor_screen.dart`:
- `_Section` получил необязательные `subtitle`/`infoTitle`/`infoMessage`/`infoKey`;
- секция «Состояние» передаёт подзаголовок и `AppInfoButton`;
- `AppInfoButton` (`lib/ui/components/app_info_hint.dart`) открывает
  `showAppInfoSheet`; подсказка доступна по нажатию «?» и tooltip на десктопе.

---

## 6. Локализация

Проект поддерживает только `ru` (`supportedLocales: [Locale('ru')]`), поэтому
«все поддерживаемые языки» — это один ARB.

Изменён `lib/l10n/app_ru.arb`:

- `constructorStateLeeches`: «Пиявки» → «Карточки с частыми ошибками»;
  обновлён `@description`;
- добавлены `constructorStatesSubtitle`, `constructorStatesInfoTitle`,
  `constructorStatesInfoMessage` с описаниями.

Сгенерированы штатной командой `fvm flutter gen-l10n`:
`lib/l10n/app_localizations.dart`, `lib/l10n/app_localizations_ru.dart`.
Вручную generated-файлы не редактировались. Другие ARB-строки не менялись.

**Примечание о diff generated-файлов:** ARB уже содержал pre-existing изменения
REDESIGN (feed/decks и др.), которые не были синхронизированы в generated-файлах.
`gen-l10n` привёл generated-файлы в соответствие со всем текущим ARB, поэтому их
diff включает и эти pre-existing строки; RM-13 не менял их в ARB. Новые ключи
RM-13 — `constructorStatesSubtitle`, `constructorStatesInfoTitle`,
`constructorStatesInfoMessage`, обновлённый `constructorStateLeeches`.

Guard `test/guards/ru_strings_test.dart` — **11/11 passed** (включая проверку
отсутствия латиницы в пользовательских строках; поэтому из текста убран
технический `rating = 1`, он остался в ADR/тестах).

---

## 7. RED: тесты и точные причины падений

До production-изменений (UI/ARB) добавлены тесты с ожидаемым новым текстом и
ключом `app-info-constructor-states`.

### 7.1. `session_constructor_screen_test.dart`

Добавлены:

- `«Карточки с частыми ошибками»: название, счётчик и план`;
- `пояснение «Карточки с частыми ошибками» открывается по ?`.

RED-прогон:

```
00:02 +9 -1: «Карточки с частыми ошибками»: название, счётчик и план [E]
Expected: exactly one matching candidate
  Actual: Found 0 widgets with text "Карточки с частыми ошибками"
...
00:02 +9 -2: пояснение «Карточки с частыми ошибками» открывается по ? [E]
Expected: exactly one matching candidate
  Actual: Found 0 widgets with key [<'app-info-constructor-states'>]
...
00:04 +21 -2: Some tests failed.
[exit code: 1]
```

Итог: **21 passed, 2 failed, exit 1**. Причины — ровно отсутствие нового текста
и объяснения; SQL/repository не ломались.

### 7.2. `session_constructor_adaptive_rm03_test.dart`

Добавлен `320×720@150: «Карточки с частыми ошибками» и подсказка`.

RED-прогон:

```
Expected: exactly one matching candidate
  Actual: Found 0 widgets with text "Карточки с частыми ошибками"
00:03 +10 -1: Some tests failed.
[exit code: 1]
```

Итог: **10 passed, 1 failed, exit 1**.

### 7.3. Repository characterization

Добавлены **до** UI-изменений как characterization/regression (не RED):
`leech_repository_test` — 8/8 passed. Они фиксируют старую SQL-семантику и
остаются зелёными после UI-изменений.

---

## 8. GREEN: подтверждение UI-изменений

### 8.1. Основной набор конструктора

`test/widget/session/session_constructor_screen_test.dart` — **23/23 passed**.

Новые тесты подтверждают:

- чип показывает «Карточки с частыми ошибками»;
- строка «Пиявки» отсутствует;
- кнопка «?» (`app-info-constructor-states`) присутствует;
- количество «Доступно карточек: 1» корректно после включения фильтра;
- план `PLAN:c1` строится как раньше;
- лист по «?» содержит полный критерий: 8+, все режимы, вся история,
  выбранные колоды, Undo; слова «FSRS» нет.

### 8.2. Адаптивность 320×720 @150

`test/widget/session/session_constructor_adaptive_rm03_test.dart` — **11/11 passed**.

Проверено:

- длинное название чипа не даёт overflow;
- «?» hit-testable;
- лист пояснения открывается и не переполняет экран;
- текст содержит 8+ и «Учитываются выбранные колоды».

### 8.3. Совместный целевой прогон

`leech_repository_test` + `session_constructor_screen_test` +
`session_constructor_adaptive_rm03_test` + `session_builder_test` —
**85 passed, 0 failed, exit 0**.

---

## 9. Repository characterization tests: baseline и итог

Файл `test/unit/data/review/leech_repository_test.dart` расширен четырьмя
тестами (было 4, стало 8):

1. **Все режимы и `scheduled_days`:** Again в `classic`, `test`, `practice`,
   `feed`; `scheduled_days` = 1/1/NULL/0; Good (`typing`, rating 3) не считается.
   Ожидание: count = 4.
2. **Старая история:** Again старше 365 дней учитывается. Ожидание: count = 1
   (у leech нет окна дат).
3. **Undo тренировки:** `DriftPracticeRepository.recordPractice` + `undoPractice`
   → count 1 → 0.
4. **Undo FSRS:** `DriftReviewRepository.recordReview` (через `FsrsScheduler`) +
   `undoReview` → count 1 → 0.

Существующие проверки сохранены: только Again, только свои колоды, пустой
список, порог 8. Порог 7/8 отдельно зафиксирован в
`session_builder_test.dart` («almost» = 7, «leech» = 8) — без изменений.

**Что было до RM-13:** `leech_repository_test` — 4 теста (все строки
`mode: 'classic'`); `session_builder_test` — порог 8 на переданных
`failureCounts`; widget-тест конструктора — `FakeLeechRepository`, не Drift.
Межрежимная SQL-семантика и Undo leech не были закреплены.

**Что добавлено:** 4 Drift-теста characterization (все режимы/`scheduled_days`,
старая история, Undo тренировки, Undo FSRS), 2 widget-теста (название/счётчик/
план и подсказка), 1 adaptive-тест (320@150). Они проверяют именно F-11:
сохранённый алгоритм + пользовательское объяснение. RM-16 не создаёт их копии:
отдельного TG для F-11 нет (`BATCHING_AUDIT` §3.2); TG-08/TG-09 проверяют
другие сквозные контракты, а Drift-тест SQL остаётся единственным на своём
уровне.

Baseline до UI-изменений: исходный `leech_repository_test` — **4/4 passed**;
после добавления characterization-тестов, но до UI — **8/8 passed, exit 0**.
Итог после UI-изменений: **8/8 passed, exit 0**.

Вывод: фактическая SQL-семантика соответствует исследованию; расхождения между
исследованием и SQL нет, поэтому остановка не требовалась.

---

## 10. Проверка сохранения слабых тем

Weak topics не менялись:

- `StatisticsCalculator` — без изменений;
- `DriftStatisticsRepository` — без изменений;
- окно 365 дней, FSRS-фильтр `isFsrsEvent`, ≥5 повторов / ≥20 % Again,
  агрегация по тегам, Top-5 — без изменений;
- названия и UI статистики не перерабатывались.

Прогон:

- `test/unit/domain/statistics_calculator_test.dart` +
  `test/integration/statistics_flow_test.dart` — **19/19 passed, exit 0**;
- в общем целевом прогоне с лимитами/конструктором/guard — **55/55 passed,
  exit 0**.

Слабая тема по-прежнему не видит тренировки; leech по-прежнему видит. Это
намеренное различие, зафиксированное ADR-018/ADR-025.

---

## 11. Проверка TG-03 / RM-09

Решение A по RM-09 не менялось:

- первое FSRS-событие новой карточки → `1 new`;
- последующие Learning/Relearning-события → `1 repeat`;
- три оценки → `1 new + 2 repeats`.

`test/integration/daily_limits_flow_test.dart` — зелёный, включая группу
`TG-03 / F-09: Learning-шаги одной карточки (решение A)`:
одна новая карточка с двумя Learning-шагами — `1 new + 2 repeat`; история
первой карточки не смешивается со второй. В целевом прогоне с
`session_constructor_flow_test` и `ru_strings_test` — **55/55 passed, exit 0**.

Leech не приводился к дневным лимитам и не менял `scheduled_days`-критерий.

---

## 12. Проверки Match, если применимо

Изменения локализованы в конструкторе и ARB-строках конструктора. Match,
`ValueNotifier`-изоляция таймера RM-14, `match_grid.dart`, рекорд и игровая
механика не менялись. Отдельный Match-прогон не требовался; полный offline suite
включает Match-наборы (см. §13).

---

## 13. Full offline test и analyzer

- Полный офлайн-прогон:
  `fvm flutter test --no-pub --exclude-tags golden,live` —
  **4823 passed + 1 skipped, 0 failed**, exit 0. База RM-14 — 4816 + 1;
  дельта **+7**: +4 characterization-теста leech, +2 widget-теста конструктора,
  +1 adaptive-тест. Единственный skip — live-тест P-пайплайна (live выключен).
- Анализатор: `fvm flutter analyze --no-pub` — **No issues found!** (exit 0).
- Форматирование: `fvm dart format` только изменённых Dart-файлов — 4 файла,
  2 changed (production UI не менялся форматированием после первой правки;
  тестовые файлы выровнены).

---

## 14. Обновлённые документы и ADR

| Документ | Что изменено |
|---|---|
| `docs/decisions/ADR-018-session-constructor.md` | Новый аддендум (2026-12-06, RM-13): решение A, контракт leech, пользовательское название, weak topics отдельно, ссылка на отчёт |
| `docs/decisions/ADR-025-practice-mode.md` | Новый аддендум (2026-12-06, RM-13): F-11 закрыт; leech и weak topics остаются разными; исторический п. 3 RM-04 — исторический |
| `AGENTS.md` | Одна строка про порт `LeechRepository` дополнена пользовательским названием фильтра; длинного описания нет |
| `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` | RM-13 → «ЗАКРЫТО» со ссылкой на отчёт; исходные bullets сохранены |
| `journal/STATE.md` | Новая запись RM-13 в принятом формате |
| `Redesign/session_modes_audit/final/PRODUCT_DECISION_F11_LEECH_SEMANTICS.md` | Добавлен финальный раздел о принятом A и реализации; исходные варианты B/C и рекомендация сохранены |
| `journal/KNOWN_LIMITATIONS.md` | Отдельной записи F-11/RM-13 не было; новых ограничений не добавлялось |
| `SPEC.md` | Не менялся (продуктовые расхождения — RM-19) |
| `TEST_COVERAGE_REVIEW.md` | Не менялся: отдельного TG для F-11 нет; RM-16 не закрывается |

---

## 15. Изменённые файлы

**Production (UI/локализация):**

- `lib/ui/session/session_constructor_screen.dart` — `_Section` с
  subtitle/`AppInfoButton`; секция «Состояние» передаёт пояснение.
- `lib/l10n/app_ru.arb` — новое название, подзаголовок, текст подсказки.
- `lib/l10n/app_localizations.dart`, `lib/l10n/app_localizations_ru.dart` —
  сгенерированы `gen-l10n` (не редактировались вручную).

**Тесты:**

- `test/unit/data/review/leech_repository_test.dart` — +4 characterization-теста.
- `test/widget/session/session_constructor_screen_test.dart` — +2 widget-теста.
- `test/widget/session/session_constructor_adaptive_rm03_test.dart` — +1 adaptive-тест.

**Документы:**

- `docs/decisions/ADR-018-session-constructor.md`
- `docs/decisions/ADR-025-practice-mode.md`
- `AGENTS.md`
- `journal/STATE.md`
- `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md`
- `Redesign/session_modes_audit/final/PRODUCT_DECISION_F11_LEECH_SEMANTICS.md`
- `Redesign/session_modes_audit/final/IMPLEMENTATION_RM13_F11_OPTION_A.md`
  (этот отчёт)

**Не менялись этим этапом:** `lib/data/review/drift_leech_repository.dart`,
`lib/domain/session/leech_repository.dart`, `lib/domain/session/session_builder.dart`,
`lib/domain/statistics/statistics.dart`,
`lib/data/statistics/drift_statistics_repository.dart`,
`lib/ui/statistics/statistics_screen.dart`, `SPEC.md`,
`journal/KNOWN_LIMITATIONS.md`, `integration_test/`. Файлы с pre-existing `M`
(`session_builder.dart`, `statistics.dart`, `drift_statistics_repository.dart`)
сохранены как были; текущий этап их не трогал.

---

## 16. Git-состояние до и после

### 16.1. До

| Параметр | Значение |
|---|---|
| Ветка / HEAD | `main` / `c00a46b` |
| `git status --porcelain` entries | **526** |
| Modified (tracked) | **122** |
| Untracked | **404** |
| Staged | **0** |
| Deleted / renamed | 0 / 0 |
| `git diff --stat` | **122 files, 19678 insertions(+), 5793 deletions(-)** |

### 16.2. После

| Параметр | Значение |
|---|---|
| Ветка / HEAD | `main` / `c00a46b` (не менялись) |
| `git status --porcelain` entries | **527** (было 526) |
| Modified (tracked) | **123** (было 122; +`leech_repository_test.dart`) |
| Untracked | **404** (было 404; отчёт/документы — в уже untracked `Redesign/…/final/`) |
| Staged | **0** |
| Deleted / renamed | 0 / 0 |
| `git diff --stat` | **123 files, 20040 insertions(+), 5804 deletions(-)** (было 122 / 19678 / 5793) |

Прирост по diff — ровно файлы RM-13: UI конструктора, ARB + сгенерированные
локализации, три тестовых файла, ADR/AGENTS/STATE и документы плана.
`journal/KNOWN_LIMITATIONS.md` имел pre-existing `M`; этим этапом не менялся.

---

## 17. Подтверждение отсутствия изменений SQL и runtime-алгоритма

- SQL `DriftLeechRepository` не изменялся (`git diff` пуст).
- `LeechRepository` не изменялся; `SessionBuilder` (порог/фильтр),
  `StatisticsCalculator`, `DriftStatisticsRepository` не изменялись этим этапом
  (их pre-existing изменения REDESIGN/SM сохранены).
- `review_logs.mode`, `scheduled_days`, `rating`, окно дат, scope колод, порог 8
  и Undo — прежние.
- Новый подсчёт leech не создавался; SQL не переносился в UI.
- Weak topics SQL/окно/пороги/агрегация/Top-5 не менялись.
- Пользовательские изменения — только название, подзаголовок и подсказка;
  runtime-состав фильтра/сессии не изменился.
- `SPEC.md` не менялся; схема БД и миграции не менялись.

---

## 18. Оставшиеся ограничения и открытые TG RM-16

- Отдельного TG для F-11 нет; RM-16 **не закрыт**. Тесты leech добавлены как
  часть RM-13 и не претендуют на закрытие TG-01…TG-18.
- Существующие тесты leech до RM-13 использовали только `mode: 'classic'`;
  теперь межрежимная семантика закреплена. Это не дублирует будущий Пакет 4:
  `TG-08` (сквозной cross-mode) и `TG-09` (Undo+статистика) проверяют другие
  уровни/контракты; Drift-тест RM-13 остаётся единственным для SQL-семантики.
- `journal/KNOWN_LIMITATIONS.md` не содержал отдельной записи F-11; новых
  ограничений не добавлено.
- Внутреннее имя `Leech`/`leeches` сохранено; пользовательское название —
  «Карточки с частыми ошибками».
- После закрытия RM-13 остаются RM-12 (F-10), RM-15 (F-13/F-17) и остаток
  RM-16; они не начинались.

---

## Заключение

**RM-13 / F-11 закрыт. Вариант A принят. Leech-семантика сохранена. Изменено пользовательское объяснение показателя.**
