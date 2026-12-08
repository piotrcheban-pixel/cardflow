# IMPLEMENTATION 07 — «Подбор пар»: приостановленные карточки и контракт игры (SM-012)

**Этап:** восьмой шаг после аудита (`IMPLEMENTATION_PLAN.md`, этап 9 в части
Match). **Дата:** 2026-12-06, Europe/Moscow.
**Статус:** реализовано; новые, целевые и регрессионные тесты зелёные, полный
офлайн-прогон зелёный, `flutter analyze` без замечаний; коммит и push не
выполнялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялись).

Прочитаны перед работой: `AGENTS.md`, `SPEC.md` (A7), `docs/agent-prompt.md`,
`journal/STATE.md`, `AUDIT_REPORT.md` (SM-012, AR, §6), `ARCHITECTURE_MAP.md`
(§7), `TEST_MATRIX.md` (§7), `IMPLEMENTATION_PLAN.md`, `BASELINE.md`,
`IMPLEMENTATION_01…06_*.md`, ADR-025, ADR-032, ADR-033, ADR-044, ADR-079,
ADR-080. Исходный код Match изучен по рабочему дереву (включая
незакоммиченные правки REDESIGN-17), а не по HEAD.

---

## 1. Git до работы и защита пользовательских изменений

| Параметр | До работы | После работы |
|---|---|---|
| `git status --short` | **480** строк: 104 `M`, 0 staged, 376 `??` — совпадает с `IMPLEMENTATION_06_FEED_INFINITE_SHUFFLE_BAG.md` §1 | **490** строк: 108 `M`, 0 staged, 382 `??` (см. §12) |
| Ветка / HEAD | `main` / `c00a46b…` | не менялись |
| Staged | нет | нет (`git diff --cached` пуст) |
| Коммиты / push | — | не выполнялись; `git add`, `reset`, `clean`, `stash`, массовый `checkout` не вызывались |
| Удалённые/переименованные файлы | — | нет |

Прирост `git status` — ровно файлы этапа:

**Production (2):**

- `M lib/domain/study/match_game.dart` (до этапа — чистый tracked-файл);
- `M lib/ui/decks/deck_modes_sheet.dart` (до этапа — чистый tracked-файл).

**Tests (7):**

- `M test/unit/data/study/match_best_store_test.dart` (+1 тест «одинаковый
  результат»);
- `?? test/helpers/fake_stopwatch.dart`;
- `?? test/unit/domain/study/match_game_pairs_test.dart` (20 тестов);
- `?? test/unit/ui/deck_mode_availability_test.dart` (3);
- `?? test/widget/study/match_session_contract_test.dart` (11);
- `?? test/widget/decks/deck_modes_match_suspended_test.dart` (2);
- `?? test/integration/match_session_flow_test.dart` (3).

**Документы (3):** новый этот отчёт; запись `journal/STATE.md`;
уточнение в `docs/decisions/ADR-033-match-and-true-false.md`.

Пользовательские незакоммиченные изменения (REDESIGN-04…30, CF-39/CF-40,
этапы SM-001…SM-006: экраны, `Feed`/`Classic`, `SessionOrigin`, тесты,
`Redesign/`) изучены по `git status`/`git diff` до правок и **сохранены**.
`lib/ui/study/match_screen.dart`, `lib/ui/study/match_grid.dart`,
`test/widget/study/match_and_true_false_test.dart`,
`test/widget/study/match_mode_redesign_test.dart` этой задачей **не
редактировались**: их текущее содержимое — пользовательские правки
REDESIGN-17/21, изученные перед работой. Массовых операций git не было.

---

## 2. Точная исходная формулировка SM-012 и подтверждённые причины

### 2.1. Формулировка аудита (дословно)

> **SM-012 — Match включает suspended-карточки**
> **Приоритет:** MINOR. **Область:** Match. **Статус:** подтверждённый дефект
> (несоответствие фильтрации).
> **Текущая реализация:** `MatchGame.build` фильтрует только
> `cardType != cloze` и непустые стороны; `MatchScreen` передаёт все карточки
> колоды. `suspended` не проверяется.
> **Ожидаемое:** приостановленные карточки не участвуют в игровых режимах
> (как в Classic/Feed/Practice/Study).
> **Сценарий:** приостановить карточку в колоде, открыть «Подбор пар» — она
> может попасть в 6 пар.
> **Последствия:** пользователь видит карточку, которую сознательно убрал;
> статистика/лучшее время игры включает её.
> **Причина:** `MatchGame` не использует общий фильтр eligibility.
> **Рекомендуемое решение:** фильтровать `!card.suspended` в `MatchGame.build`
> (или передавать уже отфильтрованный набор); тест.
> **Тест приёмки:** suspended не входит в плитки; остальные — входят.

### 2.2. Что подтвердилось в актуальном коде (до исправления)

1. `MatchGame.build` брал первые `pairs` карточек, проверяя только
   `cardType != CardType.cloze` и `front/back.trim().isNotEmpty`
   (`lib/domain/study/match_game.dart:68-76`). `suspended` не проверялся.
2. `MatchScreen._load`/`_reloadGame` передавали **все** карточки колоды
   (`cardRepository.cardsByDeck(deckId)`), а `DriftCardRepository.cardsByDeck`
   не фильтрует `suspended` — это отдельно подтверждено существующим
   интеграционным тестом ленты
   (`test/integration/feed_session_flow_test.dart:152`: «чтение карточек не
   фильтрует паузу»).
3. Вторая точка той же ошибки — `DeckModeAvailability.fromCards`
   (`lib/ui/decks/deck_modes_sheet.dart:68-75`): `matchableCount` считал
   карточки по тем же условиям без `suspended`. После исправления только домена
   лист режимов продолжал бы обещать игру («Доступно карточек: 6», пункт
   активен), а экран сразу показал бы «Мало карточек для пар». Поэтому счётчик
   доступности обязан использовать тот же предикат.
4. `MatchGame` строится по `MatchTile(cardId, isFront)` и уже сравнивает
   `cardId` + сторону (`match_game.dart:152`), то есть **устойчивая
   идентичность пары существует**; дефектов «совпадение по тексту» в текущем
   коде нет. Это подтверждено тестами (§11), а не переписано.
5. `MatchScreen` не создаёт `StudySessionController`, `Scheduler`,
   `ReviewRepository`, `PracticeRepository`; единственные записи — чтение
   карточек и `MatchBestStore` (`app_settings`). Архитектурный контракт
   «Match не меняет FSRS» соблюдался до этапа и подтверждён на реальной
   Drift-БД (§9).

---

## 3. Архитектура Match после исправления

### 3.1. Карта жизненного цикла

```
выбор колоды (deck_screen/decks_screen)
  → DeckModeAvailability.fromCards(cards)      [UI, только чтение]
  → пункт «Подбор пар» (enabled: matchableCount >= 6)
  → /decks/:deckId/match  ↔ AppRoutes.matchPath

MatchScreen.initState
  → _load()
      cardRepository.cardsByDeck(deckId)       [data, read-only]
      matchBestStore.bestMs(deckId)            [data, read-only]
      _game = MatchGame.build(cards, seed: 0)  [domain]
  → _buildGame: сетка, _MatchStats

тап плитки → _select(index) [UI]
  → game.select(index)                         [domain, синхронно]
      selected | matched | mismatch | ignored
  → _startTimer() (только первый тап)
  → matched: haptic + кламп прокрутки
  → mismatch: haptic + Timer(450 ms) → game.clearMismatch()

все 12 плиток matched → _completed = true (один раз)
  → _ticker.cancel(), _mismatchTimer.cancel(), _stopwatch.stop()
  → _saveBest(_elapsedMs)
      matchBestStore.saveIfBetter(deckId, ms)  [data, app_settings JSON v1]
      matchBestStore.bestMs(deckId) → setState(_bestMs)
  → _buildCompletion: время, лучший результат, «Ещё раз»/«Готово»

«Ещё раз»: _restart → _seed++, сброс таймера/состояния → _reloadGame()
«Готово»/выход: подтверждение (если игра начата) → pop
```

Границы слоёв:

- **Домен** — `MatchGame`, `MatchTile`, `MatchSelectionResult`,
  `isMatchEligible`, `kMatchPairs`: фильтрация карточек, генерация и
  перемешивание плиток, правила совпадения, счётчики, завершение. Без Flutter.
- **UI** — `MatchScreen`: загрузка/ошибка/пустое состояние, сетка и адаптивная
  геометрия (`MatchGridMetrics`), выбор/анимации/haptics, таймер, экран итогов,
  навигация, подтверждение выхода.
- **Данные** — `CardRepository.cardsByDeck` (read-only) и
  `MatchBestStore`/`DriftMatchBestStore` (`app_settings`). Схема БД,
  `review_logs` и FSRS-репозитории Match не использует.

### 3.2. Единственный фильтр eligibility

```dart
// lib/domain/study/match_game.dart
bool isMatchEligible(Card card) {
  return !card.suspended &&
      card.cardType != CardType.cloze &&
      card.front.trim().isNotEmpty &&
      card.back.trim().isNotEmpty;
}
```

Используется в двух местах: `MatchGame.build` (игровое поле) и
`DeckModeAvailability.fromCards` (счётчик доступности в листе режимов). Одна
функция исключает расхождение «лист обещает / экран отказывает». Остальные
состояния (`state`, `due`, `buriedUntil`, `flagged`) на игру не влияют — Match
играет по содержимому колоды, а не по расписанию (ADR-033). `buriedUntil`
намеренно **не** фильтруется: аудит и контракт игровых режимов требуют только
`suspended`; «отложенная» карточка — временная пауза повторения, а не запрет
показа, и её добавление было бы новым продуктовым правилом.

---

## 4. Как формируются и идентифицируются пары

1. **Источник:** `cardsByDeck(deckId)` (сортировка `createdAt ASC, id ASC`).
2. **Фильтр:** `isMatchEligible` (suspended/cloze/пустые стороны).
3. **Ограничение:** первые `kMatchPairs = 6` подходящих карточек (ADR-033:
   «первые шесть»; MT-07 «без разнообразия» остаётся вне области).
4. **Пара:** два `MatchTile` с одинаковым `cardId`: front (вопрос) и back
   (ответ). `MatchTile` не хранит текст как идентичность — только `cardId`,
   сторону и текст для отображения.
5. **Совпадение:** `a.cardId == b.cardId && a.isFront != b.isFront`
   (`MatchGame.select`). Текст, позиция, порядок в массиве и `index` плитки на
   правильность не влияют.
6. **Перемешивание:** все 12 записей (обе стороны всех карточек) перемешиваются
   `raw.shuffle(math.Random(seed))`; `seed` по умолчанию `0`, на «Ещё раз»
   инкрементируется. Одинаковый seed воспроизводим; порядок не задаётся
   `Map`/исходным массивом.
7. **Дубли контента:** две карточки с одинаковым вопросом/ответом или полные
   дубли получают разные `cardId`; перекрёстный выбор текстово одинаковых
   плиток — `mismatch`, собственная пара — `matched`. Это зафиксировано
   тестами (unit + widget + реальная БД), механика не менялась.
8. **Недостаток карточек:** `tiles.length < 12` → `isPlayable == false` →
   `ReviewEmptyView` с `matchEmptyTitle/matchEmptyMessage`; лист режимов
   заранее показывает «Нужно минимум 6 карточек… · Доступно: N» и делает пункт
   неактивным. Игра не запускается с неполной структурой пар.

---

## 5. Игровой процесс: правильные и неправильные совпадения

- **Первый тап** — `selected`, ход не считается, запускается таймер.
- **Второй тап** — ровно один ход (`moves++`):
  - **правильно** — обе плитки в `matched` (удаляются из сетки), haptic,
    кламп прокрутки; `matched` не может быть найден снова (`select` на
    matched-плитку → `ignored` до любых проверок);
  - **неправильно** — обе в `mismatch`, haptic, `Timer(450 ms)` снимает
    подсветку; до снятия UI игнорирует **все** новые тапы
    (`if (game == null || game.mismatch.isNotEmpty) return;`), поэтому третий
    тап не открывает новый выбор и не «применяется задним числом».
- **Повторный тап по выбранной плитке** снимает выбор без хода (существующее
  поведение, ADR-033).
- **Совпавшая пара** больше не участвует; повторный тап не начисляет очки;
  `moves`/`matched` не меняются.
- **Завершение** — `_matched.length == tiles.length && tiles.isNotEmpty`,
  переход выполняется один раз под `!_completed`; `_completed` терминален,
  сетка заменяется итогом, поэтому после завершения счёт/ходы менять нечем.
- **Одновременность:** `MatchGame.select` и `_select` синхронны, двойного
  начисления нет по построению; дополнительно проверено тестами «совпавшая
  пара не засчитывается повторно», «завершение: ровно шесть ходов»,
  «во время показа ошибки третий тап игнорируется».
- Отложенные задачи (`_mismatchTimer`, `_ticker`) отменяются в `dispose`,
  `_restart`, завершении и подтверждённом выходе; post-frame callbacks
  (кламп/сброс прокрутки) проверяют `mounted`.

---

## 6. Таймер

- **Часы:** `Stopwatch` (тестовый шов `MatchScreen.stopwatch` уже существовал);
  **отображение** обновляет `Timer.periodic(100 ms)`, читая
  `stopwatch.elapsedMilliseconds`. Количество тиков на результат не влияет.
- **Старт:** первый тап (`_startTimer`, защищён `_started`); до первого тапа
  время `0,0`.
- **Стоп:** завершение (`_stopwatch.stop()` до `_saveBest`), подтверждённый
  выход, `dispose`; «Ещё раз» — `stop()+reset()` и новый отсчёт.
- **Rebuild** не пересоздаёт часы: `_startTimer` вызывается только из
  `_select`, а не из `build`; проверено resize-тестом (2,0 с сохраняются).
- **Возврат из фона:** часы идут по монотонному времени, поэтому после
  возврата первый же тик даёт реальное elapsed (включая время в фоне);
  проверено fake-clock-тестом (30 с без тиков → «30,0 с», два тика не
  удваивают). `WidgetsBindingObserver` не добавлялся: показ догоняет реальное
  время максимум за 100 мс, а само время не теряется — это осознанно не
  меняет UX-контракт ADR-033.
- **Независимость игр:** `_restart` сбрасывает часы и отменяет тик; новая игра
  не наследует elapsed/ходы/выбор; поздний async-callback прошлой игры
  (`_saveBest`) обновляет только рекорд колоды, но не счёт/время новой игры
  (проверено gated-store-тестом).

---

## 7. Лучший результат

- **Хранилище:** `DriftMatchBestStore` → существующая таблица `app_settings`,
  ключ `study.match.best`, JSON v1
  `{"version":1,"decks":{"<deckId>":<ms>}}`. Схема БД и миграции не менялись.
- **Область:** по колоде (`deckId`), глобальной таблицы рекордов нет.
- **Правило:** `saveIfBetter` записывает только строго меньшее время; равное и
  худшее не перезаписывают рекорд; `<= 0` не записывается вовсе
  (`match_best_store_test.dart`, +1 тест на равный результат).
- **Чтение:** `bestMs` до игры (показ «Лучшее») и после сохранения; битый
  JSON/неизвестная версия читаются как «рекорда нет».
- **Однократность:** `_saveBest` вызывается только в ветке `_completed`,
  защищённой `!_completed`; rebuild/resize не вызывают повторную запись
  (проверено счётчиком `FakeMatchBestStore.saves` и реальной БД).
- **Формула результата не менялась:** время от первого тапа до последней
  пары; «ходы» и «пары» — информационные показатели, рекорд — по времени.

---

## 8. Lifecycle, dispose и защита от устаревших событий

| Событие | Поведение | Проверка |
|---|---|---|
| Открытие | `_load`: чтение карточек и рекорда, игра seed 0; ошибка → `ReviewLoadErrorView` + retry | widget (load error/retry) |
| Повторное открытие | новый `MatchScreen`/новый `MatchGame`; рекорд читается из `app_settings` | widget/integration |
| Rebuild/resize | `build` не трогает таймер/игру/рекорд; сетка клампится после раскладки | widget (resize, clamp) |
| Ошибка | снимается по `Timer(450 ms)`; таймер отменяется в `dispose`/restart | widget (dispose) |
| Завершение | ровно один переход и одна запись; тик/ошибка отменены | widget/integration |
| «Ещё раз» | новый seed, новые `matched/mismatch/selected/moves/elapsed`, часы с нуля | widget |
| Уход с экрана | `PopScope`: подтверждение если игра начата; затем отмена таймеров и `stop()` | widget (exit) |
| `dispose` | `_cancelTimers`, `_stopwatch.stop()`, `_gridController.dispose()` | widget (pending timers) |
| Поздний async `_saveBest` | после `mounted`-проверки меняет только `_bestMs` колоды | widget (gated store) |
| Async-загрузка | `mounted`-проверки до `setState` | код + тесты |

Идентичность игровой сессии не вводилась: счёт/время меняются только
синхронными обработчиками текущего `MatchGame`; единственный async-результат
завершения — рекорд колоды, который не относится к проигранной сессии.

---

## 9. Независимость от FSRS — доказательство

### 9.1. Целевая таблица

| Действие | Scheduler | `review_logs` | practice-записи | FSRS-поля | Дневной лимит |
|---|---|---|---|---|---|
| Открытие Match | Нет | Нет | Нет | Без изменений | Нет |
| Первый выбор элемента | Нет | Нет | Нет | Без изменений | Нет |
| Второй выбор элемента | Нет | Нет | Нет | Без изменений | Нет |
| Ошибочное совпадение | Нет | Нет | Нет | Без изменений | Нет |
| Правильное совпадение | Нет | Нет | Нет | Без изменений | Нет |
| Переход к следующей паре | Нет | Нет | Нет | Без изменений | Нет |
| Завершение игры | Нет | Нет | Нет | Без изменений | Нет |
| Сохранение рекорда | Нет | Нет | Нет | Без изменений | Нет |

### 9.2. Проверенная production-проводка

`MatchScreen` читает только `cardRepositoryProvider.cardsByDeck` и
`matchBestStoreProvider` (`bestMs`/`saveIfBetter`); `schedulerProvider`,
`reviewRepositoryProvider`, `practiceRepositoryProvider`,
`dailyUsageRepositoryProvider` не читаются. `StudyMode.match` уже имел
`canWriteFsrs = false`, `writesReviewLog = false` (этап SM-011, не менялся);
`StudySessionController` Match не создаёт.

### 9.3. Реальная Drift-БД (`test/integration/match_session_flow_test.dart`)

Сценарий: колода + 1 просроченная карточка в `state=review` с согласованным
`fsrs_json`/`due` + 5 новых карточек production-репозитория; снимок
`cards`/`review_logs`/`usageOnDay`; ошибочное совпадение + шесть правильных +
завершение (в widget-варианте — полный клик-проход экрана на реальных
`DriftCardRepository`/`DriftMatchBestStore`) → сохранение рекорда. Проверено:

- `cards` построчно **совпадают** (`due`, `fsrs_json`, `state`, `suspended`,
  `buriedUntil`, все поля `CardRow`);
- `review_logs` пуст — ни FSRS-, ни тренировочных строк;
- `DailyReviewUsage` до/после одинаков (0/0), лимит не расходуется;
- `scheduler.reviewCalls == 0`, `FakeReviewRepository.ratings` пуст;
- изменилась ровно игровая запись `app_settings.study.match.best` (JSON v1,
  ключ `deck-1`); чужих изменений нет;
- приостановленная карточка не входит в 12 плиток и в рекорд.

---

## 10. Изменённые файлы

**Production (2):**

1. `lib/domain/study/match_game.dart` — новый `isMatchEligible`; `build`
   использует его; документация класса/фабрики (SM-012).
2. `lib/ui/decks/deck_modes_sheet.dart` — `matchableCount` использует
   `isMatchEligible` (общий предикат). Это **не** изменение поведения других
   режимов: затронут только счётчик «Подбора пар»; остальные режимы и их
   счётчики не менялись. Роль файла — единственная точка входа в Match из
   колоды; без синхронизации лист обещал бы игру, которая сразу показывает
   пустое состояние.

**Tests (7):** список и число тестов — §11.

**Документы (3):** этот отчёт, `journal/STATE.md` (новая запись),
`docs/decisions/ADR-033-match-and-true-false.md` (уточнение контракта; старый
текст решения сохранён).

`lib/ui/study/match_screen.dart`, `match_grid.dart`, `match_best_store.dart`,
`DriftMatchBestStore`, схема БД/миграции, `StudyMode`,
`StudySessionController`, `ReviewSessionEngine`, дневные лимиты, статистика,
Classic/Learning/Relearning/Feed/Retry, SessionBuilder, навигация приложения,
ARB и `pubspec.yaml` — **не менялись**.

---

## 11. Тесты: RED → GREEN

### 11.1. Новые наборы

| Файл | Тестов | Что покрывает |
|---|---:|---|
| `test/unit/domain/study/match_game_pairs_test.dart` | 20 | eligibility (suspended/cloze/пустые), пустая/одна/пять карточек, устойчивая идентичность (одинаковые вопросы/ответы/полные дубли/разные колоды), перемешивание и seed, состояния (первый/второй выбор, повтор, завершение, независимые игры) |
| `test/unit/ui/deck_mode_availability_test.dart` | 3 | `matchableCount` исключает suspended; 6 с одной suspended → 5; cloze/пустые — как раньше |
| `test/widget/study/match_session_contract_test.dart` | 11 | suspended не на поле, 5 доступных → пустое состояние, пустая колода; дубль текста не засчитывает чужую пару; однократное сохранение + rebuild; «Ещё раз» без старого состояния; таймер (rebuild/фон/тики); блокировка третьего тапа во время ошибки; поздний callback прошлой игры |
| `test/widget/decks/deck_modes_match_suspended_test.dart` | 2 | лист режимов: 6 карточек с одной suspended → пункт неактивен и «Доступно: 5»; 7 с одной suspended → активен и «Доступно: 6» |
| `test/integration/match_session_flow_test.dart` | 3 | реальная Drift-БД: suspended не в игре/рекорде; FSRS/журнал/лимит не меняются; полный клик-проход экрана на реальных репозиториях, рекорд один |
| `test/unit/data/study/match_best_store_test.dart` | +1 | равный результат не перезаписывает рекорд |
| `test/helpers/fake_stopwatch.dart` | — | общий fake clock для двух новых наборов (без ожиданий в реальном времени) |

Итого **+40** тестов.

### 11.2. RED (до production-правок)

Команда:

```
fvm flutter test --no-pub \
  test/unit/domain/study/match_game_pairs_test.dart \
  test/unit/ui/deck_mode_availability_test.dart \
  test/widget/study/match_session_contract_test.dart \
  test/widget/decks/deck_modes_match_suspended_test.dart \
  test/integration/match_session_flow_test.dart
```

**Результат: 10 failed / 26 passed** (36 тестов до добавления 4 guard-тестов
в GREEN). Падения assertion-level:

| Тест | Ожидалось | Фактически |
|---|---|---|
| `приостановленная карточка не входит в игровое поле` | нет плиток `card-0` | плитки suspended-карточки в наборе (2 из 12) |
| `шесть доступных после исключения suspended играбельны` | набор `card-0,1,2,4,5,6` | `card-0…card-5` (suspended `card-3` вместо `card-6`) |
| `меньше шести доступных — игра недоступна` | 10 плиток, `isPlayable=false` | 12 плиток, `true` |
| `DeckModeAvailability: приостановленные не считаются` | `matchableCount=6` | `7` |
| `DeckModeAvailability: 6 с одной suspended` | `matchableCount=5` | `6` |
| widget `suspended не появляется на игровом поле` | набор `card-1…card-6` | `card-0…card-5` |
| widget `пять доступных из шести — пустое состояние` | `isPlayable=false`, пустое состояние | `true`, сетка |
| лист режимов: 6 с одной suspended | пункт неактивен, «Доступно: 5» | активен, «Доступно: 6» |
| лист режимов: 7 с одной suspended | активен, «Доступно: 6» | «Доступно: 7» |
| integration `suspended не входит в игру и рекорд` | нет `paused` в плитках | `paused` в наборе `cardId` |

26 тестов уже проходили на исходном коде — это и есть подтверждение, что
устойчивая идентичность пары, перемешивание, обработка промаха, однократное
сохранение, таймер по `Stopwatch`, независимость от FSRS и область рекорда
**уже соответствовали контракту**; их не переписывали и не ломали
искусственно. 4 guard-теста (одна карточка, равный рекорд, блокировка третьего
тапа, поздний callback) добавлены после GREEN — все прошли сразу.

### 11.3. GREEN

После правки `isMatchEligible` и счётчика листа режимов:

```
fvm flutter test --no-pub \
  test/unit/domain/study/match_game_pairs_test.dart \
  test/unit/ui/deck_mode_availability_test.dart \
  test/widget/study/match_session_contract_test.dart \
  test/widget/decks/deck_modes_match_suspended_test.dart \
  test/integration/match_session_flow_test.dart
```

**Результат: +36 All tests passed** (36 тестов этой команды на тот момент);
после добавления guard-тестов и записи рекорда — **40/40 new tests green**
(20 + 3 + 11 + 2 + 3 + 1).

---

## 12. Целевые и полные прогоны, анализатор, формат, Git

### 12.1. Целевая регрессия

1. Match + Study + колоды (12 файлов: `match_game_test`,
   `match_best_store_test`, `match_and_true_false_test`,
   `match_mode_redesign_test`, `study_queue_test`,
   `study_session_controller_test`, `study_modes_test`,
   `study_mode_latex_test`, `deck_screen_test`,
   `deck_modes_sheet_text_test`, `app_sheet_test`, `app_router_test`) —
   **134 passed**, exit 0.
2. Лимиты / статистика / Study / соседние режимы (16 файлов: integration
   `daily_limits`, `review_session`, `feed_session`, `study_retry_undo`,
   `settings_statistics`, `statistics`, `session_constructor`; unit
   `daily_usage_repository`, `drift_statistics_repository`,
   `statistics_calculator`, `study_retry_undo`; widget
   `study_retry_undo_flow`, `test_mode_redesign`, `typing_mode_redesign`,
   `true_false_mode_redesign`; guard `architecture_test`) —
   **234 passed**, exit 0.

### 12.2. Полный прогон

```
fvm flutter test --no-pub --exclude-tags golden,live
```

**Результат:** `06:47 +4619 ~1: All tests passed!`, **exit code 0**.
Baseline после этапа 6 — 4579 passed + 1 skipped; прирост **+40** — ровно новые
тесты. Один skipped — тот же пропуск по условиям окружения/тега, что и в
`BASELINE.md` (не связан с Match).

### 12.3. Анализатор и формат

```
fvm flutter analyze --no-pub
→ No issues found! (ran in 5.4s)
```

Первый прогон анализатора нашёл 2 замечания в новых тестах (unused import,
unused helper) — исправлены; финальный прогон чистый.

```
fvm dart format --output=none --set-exit-if-changed <9 изменённых файлов>
→ Formatted 9 files (0 changed)
```

Форматированы только изменённые Dart-файлы; production-файлы вне правок не
переформатировались.

### 12.4. Git после

| Параметр | После |
|---|---|
| `git status --short` | **490** строк: 108 `M`, 0 staged, 382 `??` |
| Прирост к 480 | +4 `M` (`match_game.dart`, `deck_modes_sheet.dart`, `match_best_store_test.dart`, `ADR-033`) и +6 `??` (6 новых test-файлов) |
| Ветка / HEAD | `main` / `c00a46b…` (не менялись) |
| Коммиты / push / `git add` | нет / нет / нет |

`Redesign/` уже был `??`-строкой, поэтому новый отчёт не меняет счётчик
porcelain; `journal/STATE.md` был `M` и остался `M`.

---

## 13. Осознанные ограничения и что осталось нетронутым

1. **SM-013 (undo последней оценки Classic/Practice на завершении)** — не
   исправлялся, как и требуется заданием.
2. Остальные находки аудита (SM-001…SM-011, AR-01…AR-11, LX-находки и т. п.)
   не трогались; закрытые предыдущими этапами не переоткрывались.
3. **MT-07** («первые 6 карточек, без разнообразия») — по-прежнему
   OUT_OF_SCOPE/improvement по ADR-033; выбор карточек не менялся, кроме
   исключения suspended.
4. **`buriedUntil`** не фильтруется: контракт игровых режимов и аудит требуют
   только `suspended`; добавление было бы новым продуктовым правилом.
5. **Копия пустого состояния** (`matchEmptyTitle/matchEmptyMessage`) не
   менялась: она объясняет требование шести карточек с непустыми сторонами;
   suspended-исключение в нормальном сценарии предотвращает сам лист режимов
   (пункт неактивен и показывает «Доступно: 5»). Новых ARB-строк не
   потребовалось.
6. **Тест-шов часов** `MatchScreen.stopwatch` использован как есть; production
   не получил новых параметров. `WidgetsBindingObserver` не добавлялся:
   отображение догоняет реальное время на ближайшем 100-мс тике, время не
   теряется (проверено fake-clock-тестом).
7. **Рекорд** остаётся локальным для колоды в `app_settings` JSON v1; схема БД,
   экспорт/импорт и статистика не менялись. Текущая незавершённая игра после
   холодного старта не восстанавливается — это существующий контракт.
8. **`MatchScreen` и его дизайн** визуально не менялись (REDESIGN-17
   сохранён); задача не была редизайном.
9. Вне области сознательно оставлены: обработка ошибки повторного чтения
   колоды при «Ещё раз» (не входит в SM-012 и не меняет игровую механику) и
   счётчики доступности других режимов для suspended (их контракт — предмет
   других находок).

---

## 14. Критерии приёмки — статус

| Критерий | Статус |
|---|---|
| Подтверждённый дефект SM-012 устранён; suspended не в игре | выполнено (unit/widget/integration) |
| Пара имеет устойчивую идентичность; текст не идентичность | выполнено (тесты на дубли) |
| Перемешивание не нарушает связь; seed воспроизводим | выполнено |
| Недостаток карточек → понятное пустое состояние, игра не стартует | выполнено |
| Правильная пара — ровно один раз; ошибка обрабатывается; двойные тапы не ломают | выполнено |
| После завершения счёт не меняется; завершение однократно | выполнено |
| Таймер по контракту, не дублируется, освобождается, фон не портит время | выполнено |
| Лучший результат: первый/лучше/хуже/равно/повторное открытие/без дубля | выполнено |
| Новая игра не наследует состояние; поздний callback не меняет новую | выполнено |
| Scheduler/FSRS/`review_logs`/practice/лимит не затронуты | выполнено (реальная Drift-БД) |
| Новые и регрессионные тесты, Drift-тесты | выполнено |
| `flutter analyze` без новых проблем | выполнено |
| Полный прогон | 4619 passed + 1 skipped, exit 0 |
| Схема БД не менялась | выполнено |
| SM-013 и остальные находки не затронуты | выполнено |
| Пользовательские незакоммиченные изменения сохранены | выполнено |

STOP GATE: SM-012 закрыт. Коммит и push не выполнялись. Следующая задача —
SM-013 и остальные оставшиеся находки первоначального аудита.
