# IMPLEMENTATION_RM10_F05 — обработка ошибки повторного чтения колоды в Match

**Срез:** `main` @ `c00a46bfd1d04c0acf02c38fde4c18b153545098` (`c00a46b`),
рабочее дерево с изменениями REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и
RM-01…RM-09. **Дата:** 2026-12-06, Europe/Moscow.
**Статус:** **RM-10 / F-05 закрыт** (актуальный дефект воспроизведён RED,
минимально исправлен, GREEN и регрессия зелёные). Коммиты, `git add`, push,
reset/clean/stash не выполнялись; HEAD не менялся.

---

## 1. Полная формулировка F-05 и исходный приоритет

### 1.1. Исходная находка аудита (`FINAL_INTEGRATION_AUDIT.md` §9.2, таблица)

> **F-05 | INFO |** `MatchScreen._reloadGame` не ловит ошибку `cardsByDeck`
> при «Ещё раз» | `match_screen.dart:239-248` | Необработанная async-ошибка;
> try/catch + сообщение (RM-10)

### 1.2. Задача remediation plan (`FINAL_REMEDIATION_PLAN.md` §3)

> **RM-10 — Ошибка повторного чтения колоды в Match (F-05, P3)**
>
> - **Файлы:** `lib/ui/study/match_screen.dart:239-248` (`_reloadGame`).
> - **Что:** `unawaited(_reloadGame())` не ловит ошибку `cardsByDeck`; при сбое
>   «Ещё раз» получим необработанную async-ошибку.
> - **Тест:** widget: stub-репозиторий с ошибкой → повторное открытие игры не
>   падает, показывается сообщение/пустое состояние.
> - **Приёмка:** ошибка обработана; игровая механика не меняется.

### 1.3. Исходный приоритет и серьёзность

- В аудите — **INFO**; в плане remediation — **P3** (технический долг).
- Связанный пробел покрытия — **TG-06** (`TEST_COVERAGE_REVIEW.md` §3.1):
  «Нет теста `MatchScreen._reloadGame` при ошибке чтения — необработанная
  async-ошибка».
- Категория: обработка ошибки ввода-вывода в UI; данные не портятся, FSRS,
  `review_logs`, дневные лимиты и рекорд не затрагиваются (Match ничего не
  пишет, кроме `app_settings.study.match.best`).
- Затронутый режим — только **Match** («Подбор пар»); точка входа —
  кнопка «Ещё раз» на экране завершения игры (`MatchScreen._restart`).

### 1.4. Контракт F-05

| Критерий | Исходный контракт | Фактическое состояние до RM-10 | Доказательство |
|---|---|---|---|
| «Ещё раз» не создаёт необработанную async-ошибку | ошибка `cardsByDeck` обработана | `StateError` уходит из `unawaited(_reloadGame())` в zone | RED: `The following StateError was thrown running a test: Bad state: boom: колода недоступна`; стек `FakeCardRepository.cardsByDeck → _MatchScreenState._reloadGame (match_screen.dart:242) → _MatchScreenState._restart (match_screen.dart:236)` |
| При сбое виден результат: сообщение или пустое состояние | сообщение об ошибке и/или понятное состояние | `ReviewLoadErrorView` **не** появляется (0 widgets); экран по коду остаётся в пустом состоянии «Мало карточек для пар» | RED: `Expected: exactly one matching candidate / Actual: Found 0 widgets with type "ReviewLoadErrorView"` |
| Пользователь может повторить попытку | «Повторить» повторно читает колоду | кнопки/состояния повтора нет; ошибка не возвращает экран к загрузке | RED второго теста: экран ошибки отсутствует, повтор недоступен |
| Игровая механика не меняется | 6 пар/12 плиток, таймер, рекорд, отсутствие FSRS | механика не менялась и не должна меняться | GREEN: существующие 11 тестов SM-012 не ослаблены; `_game`/`MatchGame`/рекорд не тронуты |
| Match по-прежнему ничего не пишет в FSRS/журнал | Scheduler 0, `review_logs` 0 | не менялось | GREEN тест 2: `reviews.ratings` пуст, `best.saves` = 1 |

---

## 2. Подтверждение актуальности дефекта

1. **Код в рабочем дереве (до правки).** `_reloadGame` (`match_screen.dart`,
   строки 239–248) — единственный метод повторного чтения при «Ещё раз»:
   `await ref.read(cardRepositoryProvider).cardsByDeck(widget.deckId)` без
   `try/catch`; вызывается из `_restart` как `unawaited(_reloadGame())`
   (`match_screen.dart:236`). Первичная загрузка `_load()` (`:103`) в том же
   файле уже ловит ошибку и показывает `ReviewLoadErrorView` (`_loadFailed`),
   то есть асимметрия — не в отсутствии механизма, а в одной необработанной
   ветке.
2. **Дефект не устранён предыдущими этапами.** SM-012 (Match) сознательно
   оставил его вне области: `IMPLEMENTATION_07_MATCH.md` §13 п. 9 —
   «Вне области сознательно оставлены: обработка ошибки повторного чтения
   колоды при „Ещё раз“». RM-04 (документация) зафиксировал его как открытый:
   `IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md` §9, таблица «Оставшиеся
   противоречия и продуктовые вопросы», строка F-05 / RM-10 — «открыт (P3)».
   `TEST_COVERAGE_REVIEW.md` §3.1 (TG-06) подтверждает отсутствие теста.
   RM-01…RM-09 в `lib/ui/study/match_screen.dart` не работали (их области —
   Study/Classic/лимиты/статистика); в RM-08/RM-09 production-файлов Match нет.
3. **Пользовательские изменения сохранены.** Файл
   `lib/ui/study/match_screen.dart` уже был modified до этапа (REDESIGN-17/21,
   текущая сетка/шапка/completion). Правка RM-10 — только тело `_reloadGame`;
   ни один существующий hunk не переписан, `_restart`, `_load`, `build`,
   вёрстка и тексты не менялись.
4. **Воспроизведение.** Widget-тест с существующим `FakeCardRepository`
   (`cardsByDeckError`) воспроизводит ошибку ровно на пути
   «завершить игру → нажать „Ещё раз“»: RED падает по причине из §7, а не из-за
   fixture/мока — используется production-экран и production-граф провайдеров.

**Вывод:** F-05 актуален и воспроизводится; это дефект реализации, а не
продуктовый вопрос, — ожидаемое поведение однозначно задано планом.

---

## 3. Первопричина

- `_restart()` синхронно сбрасывает состояние завершённой игры и вызывает
  `unawaited(_reloadGame())`.
- `_reloadGame()` — отдельная копия чтения колоды без ветки обработки ошибок:
  исключение `cardsByDeck` завершает future с ошибкой; `unawaited` не подписан
  на ошибку, поэтому она уходит в zone (в release — в обработчик
  необработанных ошибок приложения, в тестах — в тест-фреймворк).
- Так как при исключении не меняется ни `_loadFailed`, ни `_loading`, `build`
  не переходит в состояние ошибки. При этом `_completed` уже `false`, а
  `_game` — старая завершённая игра, у которой `isPlayable == false`; по коду
  `terminal` (`!_loading && !_loadFailed && _game != null && (_completed ||
  !playable)`) и `_buildBody` экран показывает `ReviewEmptyView`
  «Мало карточек для пар» — сообщение не соответствует причине, повтора нет.
- Минимальная граница исправления — одна ветка `_reloadGame`; другие слои
  (домен `MatchGame`, репозиторий, рекорд, роутинг, ARB) не причастны.

| Файл | Текущая роль | Выявленная проблема | Планируемое изменение |
|---|---|---|---|
| `lib/ui/study/match_screen.dart:239-248` | `_reloadGame` — повторное чтение колоды для «Ещё раз» | не ловит ошибку `cardsByDeck`; `unawaited` → необработанная async-ошибка | обернуть чтение в `try/catch`; при ошибке перейти в существующее состояние `_loadFailed` (тот же `ReviewLoadErrorView` + повтор) |
| `lib/ui/study/match_screen.dart:103-136` | `_load` — первичная загрузка | — (эталон обработки: catch → `_loadFailed`) | не менять; переиспользовать состояние |
| `lib/ui/review/review_chrome.dart:412-431` | `ReviewLoadErrorView` — сообщение и «Повторить» | — | не менять (уже используется экраном) |
| `test/widget/study/match_session_contract_test.dart` | контрактные тесты SM-012 | нет теста ошибки повторного чтения (TG-06) | добавить группу RM-10 на существующем harness/fake |

---

## 4. Старое поведение и ожидаемый контракт

**Старое (до RM-10):**

1. Игра завершена, запись рекорда выполнена, показан completion.
2. Пользователь нажимает «Ещё раз»: `_seed++`, `_completed=false`, таймер
   сброшен, запускается `_reloadGame()`.
3. `cardsByDeck` падает (ошибка БД/чтения) → async-ошибка не обработана:
   - в тестах — падение теста `The following StateError was thrown…`;
   - в production — ошибка в zone/обработчик отчётов о сбоях; экран остаётся
     в состоянии «Мало карточек для пар» (пустое состояние) без возможности
     повторить чтение; пользователь видит ложное объяснение «нужно минимум
     6 карточек», хотя колода не пуста.

**Ожидаемый контракт (RM-10):**

1. Ошибка `cardsByDeck` при «Ещё раз» **обрабатывается**; необработанных
   async-ошибок нет.
2. Пользователь видит то же сообщение об ошибке загрузки, что и при первичной
   загрузке (`ReviewLoadErrorView`: «Не удалось загрузить карточки сессии.»,
   «Повторить»).
3. «Повторить» заново читает колоду через существующий `_load()` и при успехе
   запускает новую игру с уже увеличенным `_seed`; при повторной ошибке
   состояние ошибки сохраняется (без падения).
4. Игровая механика, таймер, рекорд и отсутствие FSRS не меняются; сбой
   чтения не пишет рекорд и не трогает `review_logs`.

---

## 5. Изменения реализации

Единственное production-изменение — тело `_reloadGame`:

```dart
Future<void> _reloadGame() async {
  try {
    final List<Card> cards = await ref
        .read(cardRepositoryProvider)
        .cardsByDeck(widget.deckId);
    if (!mounted) return;
    setState(() {
      _game = MatchGame.build(cards: cards, seed: _seed);
    });
    _scheduleScrollReset();
  } catch (_) {
    // RM-10 (F-05): ошибка повторного чтения не должна всплывать
    // необработанной async-ошибкой. Показываем то же состояние ошибки, что
    // и первичная загрузка; «Повторить» снова вызывает `_load`.
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadFailed = true;
    });
  }
}
```

- `mounted`-проверка есть в обеих ветках (экран мог быть закрыт во время
  await); `setState` после dispose не вызывается.
- Успешная ветка не изменилась (те же `setState(_game)` и
  `_scheduleScrollReset`) — «Ещё раз» по-прежнему мгновенный, без экрана
  загрузки.
- Ошибка отображается существующим `ReviewLoadErrorView` с
  `onRetry: () => unawaited(_load())` (`_buildBody`); новых ARB-строк,
  состояний, абстракций и параллельного источника истины нет.
- Рассматривалась альтернатива «вызывать `_load()` прямо из `_restart`»:
  она дублирует сброс состояния и добавляет кадр `ReviewLoadingView` на
  нормальном пути, поэтому отклонена как изменяющая успешный UX сверх
  контракта F-05.

---

## 6. Изменённые production-файлы

| Файл | Что изменено | Строки (после правки) |
|---|---|---|
| `lib/ui/study/match_screen.dart` | только `_reloadGame`: `try/catch` + `_loadFailed` | 239–259 (метод), `_restart` 225–237 — без изменений |

Production-файлов — **1**. Домен `lib/domain/study/match_game.dart`,
`lib/data/cards/drift_card_repository.dart`, `review_chrome.dart`,
`app_providers.dart`, ARB, роутинг, схема БД — не менялись. Файл
`match_screen.dart` был modified до этапа (пользовательские REDESIGN-17/21);
RM-10 не переписывал эти hunks.

---

## 7. RED: тесты и причины падений

**Где:** `test/widget/study/match_session_contract_test.dart` (untracked с
SM-012; RM-10 расширил его, не ослабляя прежние assertions):

- `_Harness` получил `cards` (`FakeCardRepository`), `_pumpMatch` — параметр
  `cards:`, helper `_completeGame` проходит 6 пар;
- новая группа `RM-10 · ошибка повторного чтения колоды при «Ещё раз»` —
  3 теста (строки 542–643).

**Команда и результат RED (production-код ещё не менялся):**

```
$ fvm flutter test --no-pub test/widget/study/match_session_contract_test.dart
00:04 +11 -3: Some tests failed.
exit code 1
```

Падения — ровно из-за F-05, assertion-level + необработанная async-ошибка:

```
The following StateError was thrown running a test:
Bad state: boom: колода недоступна
#0  FakeCardRepository.cardsByDeck (test/helpers/decks_fakes.dart:391)
#1  _MatchScreenState._reloadGame (package:cardflow/ui/study/match_screen.dart:242)
#2  _MatchScreenState._restart    (package:cardflow/ui/study/match_screen.dart:236)
...
════════════════════════════════════════════════════════════════════════════════
Expected: exactly one matching candidate
  Actual: _TypeWidgetFinder:<Found 0 widgets with type "ReviewLoadErrorView": []>
```

**Проверка, что RED не fixture-ошибка:** используется существующий
`FakeCardRepository.cardsByDeckError` (тот же приём, что в уже существующем
тесте первичной ошибки загрузки `match_mode_redesign_test.dart`); экран и
провайдеры — production (`MatchScreen` через `decksOverrides`); падение
указывает на production-метод `_reloadGame`, а не на тест.

| Тест | Роль | До правки |
|---|---|---|
| «ошибка обработана: сообщение вместо необработанного исключения» | прямой RED F-05: ошибка обработана, видно сообщение | **failed** (unhandled `StateError`; `ReviewLoadErrorView` 0) |
| «повтор после сбоя запускает новую игру, рекорд не дублируется» | RED восстановления/границы: повтор работает, рекорд не пишется повторно | **failed** (экран ошибки отсутствует, повтор недоступен) |
| «пока ошибка сохраняется, повтор не падает и остаётся на экране» | граничный RED: повторные сбои не ломают экран | **failed** (экран ошибки отсутствует) |

Структурных guard-тестов и characterization-тестов, выданных за RED, в наборе
нет. Существующий тест SM-012 «ошибка загрузки: повтор читает колоду снова»
(`match_mode_redesign_test.dart`) покрывает только первичную загрузку — он
зелёный до и после и RED не считается.

---

## 8. GREEN: подтверждение исправления

```
$ fvm flutter test --no-pub test/widget/study/match_session_contract_test.dart
00:03 +14: All tests passed!
exit code 0
```

- 14 = 11 существующих SM-012 (не изменялись, не ослаблены) + 3 новых RM-10.
- Новые проверки после правки: `tester.takeException() == null`;
  `ReviewLoadErrorView` и текст `reviewLoadError` показаны; после
  «Повторить» — сетка 12 плиток, `matchProgress(0, 6)`, `matchMoves(0)`,
  время `0,0`; `best.saves` = 1 (без повторной записи); `reviews.ratings`
  пуст (Match не пишет FSRS).
- Успешный путь «Ещё раз» (существующий тест SM-012) остался зелёным без
  правок assertions; фактическая игровая механика не изменялась.

---

## 9. Целевые и смежные проверки

| Набор | Команда | Результат |
|---|---|---|
| Целевой набор Match (10 файлов: `match_session_contract_test`, `match_mode_redesign_test`, `match_and_true_false_test`, `deck_modes_match_suspended_test`, `match_session_flow_test`, `match_game_test`, `match_game_pairs_test`, `match_best_store_test`, `match_grid_test`, `deck_mode_availability_test`) | `fvm flutter test --no-pub <10 файлов>` | **116 passed, 0 failed, exit 0** (baseline до этапа — 113; дельта +3) |
| RED/GREEN нового файла | `fvm flutter test --no-pub test/widget/study/match_session_contract_test.dart` | RED: 11 passed / 3 failed, exit 1; GREEN: **14 passed**, exit 0 |
| TG-03 (RM-09) | `fvm flutter test --no-pub test/integration/daily_limits_flow_test.dart --plain-name "TG-03"` | **2 passed**, exit 0 |
| Форматирование | `fvm dart format lib/ui/study/match_screen.dart test/widget/study/match_session_contract_test.dart` | 1 файл отформатирован, exit 0; `match_screen.dart` — 0 changed |

Смежные режимы и контракты RM-01…RM-08 покрыты полным прогоном (§11):
изменение локально для Match, домен/движки/лимиты/статистика не менялись.

---

## 10. Регрессия RM-09 / TG-03

Область F-05 не затрагивает дневной учёт, FSRS-события, Learning/Relearning
или статистику: Match не создаёт `Scheduler`/`ReviewRepository` и пишет только
`app_settings.study.match.best`. Тем не менее TG-03 запущен явно:

- `daily_limits_flow_test.dart --plain-name "TG-03"` — **2 passed, exit 0**;
- полный прогон включает `daily_limits_flow_test.dart` — зелёный;
- решение A (первое FSRS-событие → `1 new`, последующие Learning/Relearning →
  `1 repeat`), ADR-019 §10 и `AGENTS.md` не менялись, production-код дневных
  лимитов не тронут.

RM-01…RM-08: ни один затронутый ими файл не редактировался; полный прогон
4803 passed — контракты сохранены.

---

## 11. Full offline test и analyzer

```
$ fvm flutter test --no-pub --exclude-tags golden,live
12:46 +4803 ~1: All tests passed!
exit code 0
```

**4803 passed + 1 skipped, 0 failed, exit 0.** База RM-09 — 4800 passed +
1 skipped; дельта **+3** (три новых теста RM-10). Прогон выполнен на
неизменённых после правки `lib/`, `test/`, `integration_test/`; golden/live
исключены штатными тегами.

```
$ fvm flutter analyze --no-pub
No issues found! (ran in 481.5s)
exit code 0
```

`dart format` применён только к двум файлам этапа; файлов вне своего diff не
форматировал.

---

## 12. Изменения документации

| Документ | Изменение |
|---|---|
| `Redesign/session_modes_audit/final/IMPLEMENTATION_RM10_F05.md` | этот отчёт |
| `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` | RM-10 → «ЗАКРЫТО» со ссылкой на отчёт и числами проверок |
| `journal/STATE.md` | новая запись RM-10 (старые записи не переписаны) |

Сознательно **не** менялись:

- `SPEC.md` — правка отложена для RM-19 (D-11); F-05 не меняет продуктовую
  спецификацию;
- `AGENTS.md` — устойчивые соглашения проекта не изменились (Match и раньше
  не писал FSRS; поведение при ошибке чтения — деталь экрана, а не новое
  соглашение);
- ADR — F-05 не является продуктовым решением и не меняет контракт ADR-033
  (6 пар/12 плиток, таймер, рекорд, отсутствие FSRS); открытой строки про F-05
  в ADR не было, добавлять аддендум не требуется;
- `journal/KNOWN_LIMITATIONS.md` — F-05 не был зафиксирован как ограничение;
  состояние ни одного ограничения не изменилось;
- `Redesign/session_modes_audit/final/TEST_COVERAGE_REVIEW.md` — снимок
  аудита не переписывается; закрытие TG-06 зафиксировано здесь и в плане;
- отчёты SM-001…SM-013 и RM-01…RM-09 — исторические документы.

---

## 13. Git-состояние до и после

| Параметр | До этапа | После этапа |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b…` | `main` / `c00a46b…` (не менялся) |
| `git status --short` | 520 строк: 122 `M`, 398 `??`, 0 staged | **520 строк: 122 `M`, 398 `??`, 0 staged** |
| Staged | 0 | **0** (`git diff --cached` пуст) |
| Коммиты / push | нет | **нет** |
| Удалённые/переименованные | 0 | 0 |

Собственные изменения этапа отделены от существовавших ранее:

- `M lib/ui/study/match_screen.dart` — файл уже был modified (REDESIGN-17/21);
  RM-10 добавил только `try/catch` в `_reloadGame`;
- `?? test/widget/study/match_session_contract_test.dart` — файл уже был
  untracked (создан SM-012); RM-10 расширил harness и добавил 3 теста;
- новые/изменённые документы: отчёт и план — внутри уже untracked `Redesign/`;
  `journal/STATE.md` уже был `M`.

Поэтому счётчик porcelain не изменился. `git add`, `reset`, `clean`, `stash`,
массовый checkout/revert не вызывались; случайно staged-файлов нет.

---

## 14. Оставшиеся ограничения

1. **TG-06 закрыт** постоянными тестами; закрытие отражено в §9 и плане.
2. Вне области RM-10 и не тронуты: F-06/`elapsed_ms` повторов (RM-11),
   `buried` в Feed/конструкторе (RM-12), семантика «сложности» (RM-13),
   производительность Match (RM-14), память медиа/ленты (RM-15), RM-16 и
   RM-19…RM-21.
3. Поведение Match, не связанное с ошибкой чтения, не менялось: незавершённая
   игра после холодного старта не восстанавливается, рекорд локальный
   (`app_settings`), таймер — `Stopwatch` + 100-мс тик (ADR-033).
4. Новых известных ограничений не добавлено.

---

**RM-10 / F-05 закрыт. Производственный код изменён минимально (1 файл, 1
метод); игровая механика, FSRS, дневные лимиты и рекорд не затронуты.**
