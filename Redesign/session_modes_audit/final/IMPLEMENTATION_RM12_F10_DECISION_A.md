# IMPLEMENTATION_RM12_F10_DECISION_A — окончательное закрытие RM-12 / F-10

**Задача:** RM-12 из [`FINAL_REMEDIATION_PLAN.md`](FINAL_REMEDIATION_PLAN.md)
(Пакет 1 «Лента» batching-аудита), дефект **F-10**.
**Дата:** 2026-12-07.
**Ветка:** `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` (не менялся;
коммитов и push нет).
**Статус:** **RM-12 / F-10 ЗАКРЫТ.** Решение владельца — **вариант A**.

Предшествующие документы (сохранены без переписывания истории):
[`BATCHING_AUDIT_RM12_RM16.md`](BATCHING_AUDIT_RM12_RM16.md) §2.1/§4.1,
[`IMPLEMENTATION_RM12_F10.md`](IMPLEMENTATION_RM12_F10.md)
(исследование, техническая часть 2026-12-06, §11 — решение и закрытие).

---

## 1. Решение владельца и дата

**7 декабря 2026 года** владелец продукта подтвердил **вариант A** из
исследования F-10:

> Feed — самостоятельный режим свободного просмотра карточек.
> `buriedUntil` **не ограничивает** показ карточек в Feed.

Правило записано в:

- `docs/decisions/ADR-044-feed-browse-mode.md` — аддендум 2026-12-07, RM-12
  (уточняет §1: `buriedUntil` не ограничивает ленту; правило для обоих входов;
  плановое изучение сохраняет ограничение; Practice/Match без изменений;
  `suspended` ≠ `buried`; защита RM-08 сохраняется);
- `docs/decisions/ADR-080-feed-infinite-shuffle-bag.md` — аддендум 2026-12-07,
  RM-12 (уточняет §4 п. 1 и закрывает п. 3 аддендума RM-04).

**Терминологическая оговорка.** В этом отчёте и в
[`IMPLEMENTATION_RM12_F10.md`](IMPLEMENTATION_RM12_F10.md) §5 «вариант A» =
«лента не учитывает `buried`». В
[`BATCHING_AUDIT_RM12_RM16.md`](BATCHING_AUDIT_RM12_RM16.md) §4.1 тот же по
смыслу вариант назван **B**, а «A» там — «`buried` скрывает везде, кроме
Practice». Решение однозначно по содержанию (Feed показывает `buried`);
при сверке документов буквенные метки сопоставлять нельзя.

---

## 2. Исходная формулировка F-10

Remediation plan §RM-12:

> **Файлы:** `lib/ui/review/feed_session_engine.dart:193-203`,
> `lib/domain/session/session_builder.dart:245-248`.
> **Что:** Feed из колоды показывает buried-карточки (поле сейчас не
> заполняется), Feed из конструктора — нет. Пока не воспроизводимо; нужно
> единое продуктовое правило на будущее (`Отложить`, A7.2).
> **Приёмка:** правило зафиксировано в ADR-044/080; тест на buried, если поле
> станет записываемым.

`FINAL_INTEGRATION_AUDIT.md` §9.3 (F-10) добавлял: `buildBrowseQueue` фильтрует
только `suspended`, `SessionBuilder._matches` исключает `buried`, поле UI не
записывается; рекомендация — зафиксировать единое правило в ADR-044/080.

---

## 3. Исходная асимметрия (состояние до решения A)

| Вход выбора карточек | `suspended` | `buriedUntil > now` | Код |
|---|---|---|---|
| Feed из колоды | исключено | **показывается** | `FeedSessionEngine.buildBrowseQueue` |
| Feed `prebuilt` (движок) | исключено | **показывается** | `FeedSessionEngine.start` |
| Feed из конструктора (план) | исключено | **исключено** | `SessionBuilder._matches` |
| ReviewQueue (Classic из колоды) | исключено | исключено | `ReviewQueue.build` |
| Study | исключено | исключено | `StudyQueue` / `studyEligibleCards` |
| Classic `prebuilt` | исключено (RM-08) | исключено (RM-12, 2026-12-06) | `ReviewSessionEngine.start` |
| Practice | исключено | показывается осознанно | `PracticeQueue` |
| Match | исключено | игнорируется осознанно | `MatchGame` |

После технической части RM-12 (2026-12-06) асимметрия сузилась до **одной**
точки: `SessionBuilder._matches` фильтровал `buried` одинаково для Classic и
Feed, поэтому лента из конструктора теряла карточку, которую лента из колоды
показывала.

Сценарий воспроизводим **без** UI «Отложить»: ZIP-импорт пишет `buried_until`
(`zip_deck_archive_codec.dart` → `drift_deck_transfer_service.dart`), а
редактирование карточки сохраняет значение (`drift_card_repository.dart`).

---

## 4. Принятый контракт Feed

1. Карточка с будущим `buriedUntil` может отображаться в Feed.
2. Карточка с истёкшим `buriedUntil` может отображаться в Feed.
3. Наличие `buriedUntil` само по себе не является причиной исключения из Feed.
4. Источник Feed (обычная колода или prebuilt) не создаёт различий по `buried`.
5. Feed сохраняет Shuffle Bag, interleave, warm-up первого цикла, Time Budget.
6. Feed остаётся без FSRS-записей (SM-008/009/010, SM-011).
7. Остальные eligibility-фильтры Feed не меняются: `suspended` по-прежнему
   исключается, колоды/теги/типы/состояния фильтруют как раньше.
8. `buriedUntil` продолжает ограничивать плановое изучение (ReviewQueue, Study,
   план Classic конструктора, счётчики, где он уже учитывался).

---

## 5. Поведение по каждому источнику и режиму

| Источник / режим | `buried` после решения A | Изменение кода |
|---|---|---|
| Feed из колоды | **разрешён** | нет (уже соответствовал) |
| Feed prebuilt/план конструктора | **разрешён** | да — `SessionBuilder._matches` |
| ReviewQueue | исключён | нет |
| Study | исключён | нет |
| Prebuilt Classic | исключён (RM-08 + RM-12 defense) | нет |
| Practice | без изменения существующего поведения | нет |
| Match | без изменения существующего поведения | нет |
| Счётчики Study/Match (`DeckModeAvailability`) | без изменений | нет |
| Счётчик `due_cards` сводки колоды | без изменений | нет |
| «Доступно» конструктора в режиме Feed | **учитывает buried** | следствие правки билдера |

Тождества, которые НЕ вводились: `buried` не приравнен к `suspended`;
`suspended` не перестал исключаться в Feed; `buried` не начал влиять на Study,
Practice, Match или Classic.

---

## 6. Сохранённая защита RM-08

`ReviewSessionEngine.start()` (не менялся в этой части):

```dart
final List<Card> queue = <Card>[
  for (final Card card in built)
    if (!card.suspended && !_isBuried(card, now) && isDueForStudy(card, now))
      card,
];
```

- `_isBuried` использует `isAfter`, а не `isAtSameMoment`: момент, равный
  `buriedUntil`, — уже доступен;
- защита работает и для `prebuilt`-плана, и для обычной сборки
  (для обычной — defense-in-depth: `ReviewQueue` уже отфильтровал);
- сценарии **не смешиваются**: buried в prebuilt **Feed** допускается (в
  движке ленты фильтра `buried` нет), buried в prebuilt **Classic** исключается
  (движок Classic проверяет сам);
- прогон `test/unit/ui/review_session_engine_test.dart` — **38/38**, exit 0.

---

## 7. Матрица F10-1…F10-8: покрытие, новые тесты, результаты

| # | Сценарий | Старое покрытие | Новый тест | Результат |
|---|---|---|---|---|
| F10-1 | лента из колоды, `buried_until = now + 1 ч` | косвенно (тест «все, кроме suspended» без buried) | `feed_session_engine_test` «F10-1»; `feed_session_flow_test` «F10-1/F10-8» | зелёный (characterization) |
| F10-2 | лента из конструктора по той же колоде | не было | `session_builder_test` «F10-2» | **RED → GREEN** |
| F10-3 | prebuilt-`SessionPlan` с buried, созданный до старта | не было | `feed_session_engine_test` «F10-3» | зелёный (characterization) |
| F10-4 | все карточки пула отложены | не было | `session_builder_test` «F10-4»; `feed_session_engine_test` «F10-4» | **RED → GREEN** (билдер); characterization (движок) |
| F10-5 | `buried_until` меняется во время сессии | не было | `feed_session_engine_test` «F10-5» | зелёный (characterization, снимок пула) |
| F10-6 | buried-карточка в следующем цикле | не было | `feed_session_engine_test` «F10-6» | зелёный (characterization) |
| F10-7 | граница `buriedUntil == now` | не было | `session_builder_test` «F10-7»; `feed_session_engine_test` «F10-7» | **RED → GREEN** (билдер); characterization (движок) |
| F10-8 | лента не пишет FSRS при любом варианте | `feed_session_flow_test` (без buried) | `feed_session_flow_test` «F10-1/F10-8» | зелёный |

Дополнительно (вне буквальных строк матрицы, чтобы правило не «подменило»
другие ограничения): «Feed по-прежнему исключает `suspended` (buried ≠
suspended)», «прочие фильтры конструктора продолжают действовать на buried»,
«Classic сохраняет ограничение buried», «счётчик доступности Feed учитывает
buried».

---

## 8. RED: какие тесты действительно падали и почему

Группа «F-10 (решение A): buried в пуле ленты»
(`test/unit/domain/session_builder_test.dart`, +8 тестов) на исходном коде:
**43 passed / 8 failed**, exit 1. Падения assertion-level (не компиляция), с
ожидаемым и полученным значением:

| Тест | Ожидалось | Получено |
|---|---|---|
| F10-2 Feed-план сохраняет будущий buried | `{'ok', 'buried-future'}` | `{'ok'}` |
| F10-1/F10-2 входы ленты не расходятся | `{'plain','buried-past','buried-future'}` | без `buried-future` |
| F10-4 пул только из buried не пуст | `{'b1','b2','b3'}` | `{'b3'}` |
| F10-7 граница `== now` доступна | `{'at-boundary','after-boundary'}` | `{'at-boundary'}` |
| Feed исключает только suspended | `{'buried-future'}` | `{}` |
| Прочие фильтры действуют на buried | `{'buried-right-tag'}` | `{}` |
| Feed: счётчик доступности | `{'ok','buried-future'}` | `{'ok'}` |
| Classic сохраняет ограничение | `{'ok','buried-past'}` | падал на **порядке** |

**Про последнюю строку честно:** это падение было ошибкой теста, а не
дефектом. `_baseOrder` сортирует новые карточки по `id ASC`, поэтому
`buried-past` идёт раньше `ok`; ожидание исправлено на сравнение множеств.
Остальные семь падений — реальное нарушение варианта A.

RED для ленты (`feed_session_engine_test`, `feed_session_flow_test`) намеренно
**не получен**: оба входа уже соответствовали решению A. Ломать production-код
ради искусственного RED не требовалось.

---

## 9. GREEN: исправление и подтверждение

Единственная функциональная правка —
`lib/domain/session/session_builder.dart`, `_matches`:

```dart
if (card.suspended) return false;
if (config.mode == SessionMode.classic) {
  final DateTime? buried = card.buriedUntil;
  if (buried != null && buried.toUtc().isAfter(now)) return false;
}
```

Также обновлён doc-комментарий `select` (он утверждал, что отложенные не входят
«никогда»). Предикат не выделялся в новый глобальный helper; второй механизм для
prebuilt-ленты не создавался; `FeedSessionEngine` не менялся.

Результаты после правки:

| Проверка | Результат |
|---|---|
| `session_builder_test` | **51/51**, exit 0 (база 43, +8) |
| `session_builder_test` + `feed_session_engine_test` + `feed_session_flow_test` | **88 passed**, exit 0 |
| Широкая целевая регрессия (16 файлов, см. §11) | **210 passed**, exit 0 |
| Baseline до изменений (8 файлов Feed/Classic/eligibility) | **181 passed**, exit 0 |

---

## 10. Characterization-тесты (поведение уже соответствовало решению)

| Файл | Тестов | Роль |
|---|---|---|
| `test/unit/ui/feed_session_engine_test.dart` | +7 | characterization: F10-1, F10-3, F10-4, F10-5, F10-6, F10-7 и «suspended исключён» |
| `test/integration/feed_session_flow_test.dart` | +1 | characterization + инвариант FSRS на реальной drift-БД |

Исходное состояние **не** объявляется дефектным: у ленты из колоды и у
prebuilt-ветки `buried` не фильтровался и до решения. Эти тесты фиксируют
правило, чтобы будущая правка не «вернула» фильтр в ленту.

---

## 11. Регрессия RM-01 и RM-08

- **RM-01 (единый Study eligibility).** `isStudyEligible`/`studyEligibleCards`,
  `StudyQueue`, `DistractorGenerator` — не менялись. `study_eligibility_test` и
  `study_suspended_eligibility_test` зелёные.
- **RM-08 (защита prebuilt Classic).** Не ослаблялась и не удалялась;
  `review_session_engine_test` — **38/38**, exit 0. Оба сценария проверены и
  различны (§6, §7).
- `review_queue_test`, `review_queue_limits_test`, `deck_mode_availability_test`
  — зелёные (в составе 210 passed).

---

## 12. Регрессия RM-15

Ничего из RM-15 не откатывалось:

- прогрев изображений только текущей карточки в `feed_card_view.dart` —
  `feed_precache_scope_test` зелёный;
- fullscreen image viewer / «Открыть полностью» — `feed_read_full_test.dart`
  не затронут;
- многочасовой сценарий и bounded UI retention — `feed_session_engine` не
  менялся;
- Shuffle Bag, идентичность card/visit, бесконечный `PageView`, warm-up только
  первого цикла, round-robin interleave, Time Budget — без изменений
  (`shuffle_bag_test`, `feed_session_screen_test`, `feed_flip_test` зелёные);
- отсутствие FSRS-записей — подтверждено интеграционным тестом.

`feed_session_engine.dart` в этой задаче не редактировался.

---

## 13. TG-07 / TG-17: прошлое покрытие сохранено

Feed-части TG-07/TG-17 закрыты в предыдущем пакете и **не дублируются**:
125 циклов/2500 посещений, поздний reveal на 1234-м посещении, отсутствие
копий `Card` (пул хранится один раз), отсутствие роста reveal state от
листаний, PageView retention, отсутствие FSRS. Новые F10-тесты адресуют только
влияние `buried` и пересекаются с ними лишь через общий файл
`feed_session_engine_test.dart` (отдельная группа).

**RM-16 не объявляется закрытым.**

---

## 14. TG-03 / RM-09

Дневные лимиты и семантика FSRS-оценок не менялись: `daily_limits_flow_test`
(TG-03) — зелёный в составе широкой регрессии (210 passed) и полного прогона.
Формула «первая оценка новой карточки → `1 new`; последующие
Learning/Relearning → `1 repeat`» сохраняется; Feed лимиты не читает и не
расходует.

---

## 15. Full offline test и analyzer

| Проверка | Команда | Результат |
|---|---|---|
| Полный офлайн-прогон | `fvm flutter test --no-pub --exclude-tags golden,live` | **4853 passed, 1 skipped, 0 failed**, exit **0** |
| Analyzer | `fvm flutter analyze --no-pub` | **No issues found!**, exit **0** |
| Форматирование | `fvm dart format` только по 4 изменённым Dart-файлам | 3 changed, повтор — 0 changed, exit 0 |

Полный прогон выполнен после всех правок `lib/` и `test/`; во время прогона
`lib/`, `test/` и `integration_test/` не менялись (правились только документы).
Прогон не прерывался.

---

## 16. Изменённые файлы

**Production (1 файл):**

- `lib/domain/session/session_builder.dart` — `_matches`: фильтр `buried` только
  для `SessionMode.classic`; обновлён doc-комментарий `select`.

**Тесты (3 файла):**

- `test/unit/domain/session_builder_test.dart` — +8 тестов, группа
  «F-10 (решение A): buried в пуле ленты»;
- `test/unit/ui/feed_session_engine_test.dart` — +7 тестов, группа
  «F-10 (решение A): buried не ограничивает ленту»;
- `test/integration/feed_session_flow_test.dart` — +1 тест, «F10-1/F10-8».

**Документация:**

- `docs/decisions/ADR-044-feed-browse-mode.md` — аддендум 2026-12-07 (RM-12);
- `docs/decisions/ADR-080-feed-infinite-shuffle-bag.md` — аддендум 2026-12-07
  (RM-12);
- `Redesign/session_modes_audit/final/IMPLEMENTATION_RM12_F10.md` — статус
  «ЗАКРЫТ» + §11 «Решение владельца и окончательное закрытие F-10»;
- `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` — RM-12
  «ЗАКРЫТО» (исторический статус сохранён);
- `Redesign/session_modes_audit/final/TEST_COVERAGE_REVIEW.md` — §7, покрытие
  F10-1…F10-8;
- `Redesign/session_modes_audit/final/IMPLEMENTATION_RM12_F10_DECISION_A.md` —
  этот отчёт;
- `journal/STATE.md` — новая запись 2026-12-07;
- `journal/KNOWN_LIMITATIONS.md` — L294 (решение A + отсутствие UI «Отложить»).

**Не менялись:** `SPEC.md` (расхождения — предмет RM-19), `AGENTS.md`,
`lib/domain/study/*`, `lib/domain/review/*`, `lib/ui/review/feed_session_engine.dart`,
`lib/ui/review/review_session_engine.dart`, `lib/ui/decks/deck_modes_sheet.dart`,
схема БД.

---

## 17. Обновлённая документация и ADR

| Документ | Что зафиксировано |
|---|---|
| ADR-044 §1 (аддендум 2026-12-07) | дата 7 декабря 2026; RM-12/F-10; вариант A; Feed не ограничивается `buriedUntil`; правило для колоды и prebuilt; `buried` продолжает ограничивать плановое изучение; Practice/Match без изменений; `suspended` ≠ `buried`; защита RM-08; ссылки на матрицу и отчёт |
| ADR-080 (аддендум 2026-12-07) | §4 п.1 уточнён (`buried` исключён из перечня фильтров пула Feed); п.3 аддендума RM-04 помечен как исторический; снимок пула и отсутствие live-фильтра; остальные контракты в силе |
| `IMPLEMENTATION_RM12_F10.md` | исследование и техническая часть сохранены; §11 — решение, RED/GREEN, покрытие, остаточные ограничения |
| `FINAL_REMEDIATION_PLAN.md` | RM-12 → ЗАКРЫТО; RM-15 остаётся закрытым; RM-16 остаётся открытым частично |
| `TEST_COVERAGE_REVIEW.md` | §7 — только фактически добавленные F10-тесты; отсутствие дублирования TG-07/TG-17 |
| `journal/STATE.md` | новая запись; старые не переписаны |
| `journal/KNOWN_LIMITATIONS.md` | L294: продуктовый вопрос F-10 больше не открыт; остаётся отсутствие UI «Отложить» |

---

## 18. Git-состояние до и после

| Параметр | До задачи | После задачи |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b` | `main` / `c00a46b` (не менялся) |
| Porcelain entries | 529 | 529 |
| `M` (modified) | 123 | 123 |
| `??` (untracked) | 406 | 406 |
| Deleted | 0 | 0 |
| Staged | 0 | 0 |

Ни `git add .`, ни reset/clean/stash не выполнялись; коммитов и push нет.
Изменённые этой задачей файлы уже входили в рабочие `M` (production и три
теста) либо остались untracked документами (`IMPLEMENTATION_RM12_F10_DECISION_A.md`);
новые файлы не удалялись, пользовательские hunks не переписывались.

---

## 19. Оставшиеся ограничения и открытые TG RM-16

- **UI «Отложить» (A7.2) отсутствует** — `buriedUntil` записывается только
  импортом архива и сохраняется при редактировании. Правило принято заранее,
  чтобы A7.2 не унаследовала асимметрию; пользовательский путь появится вместе с
  A7.2 (см. L294).
- **Live-обновление активной ленты не вводится.** F10-5 разрешается
  существующим контрактом снимка пула (ADR-080): смена `buried` по ходу сессии
  не пересобирает пул и не сдвигает посещения. Это соответствие, а не пробел.
- **`deck_modes_sheet` и `due_cards`** по-прежнему учитывают `buried` — их
  семантика не относилась к F-10 и не менялась.
- **RM-16 остаётся частично открытым**: закрыты Feed-части TG-07/TG-17 (и ранее
  Match-части TG-10/TG-11). Completion/constructor/Study-части и остальные TG
  **не** затрагивались.
- `SPEC.md` не правился: продуктовые расхождения — предмет RM-19 (владелец).

---

## Заключение

**RM-12 / F-10 закрыт. Вариант A принят. Feed разрешает buried-карточки.
Prebuilt Classic продолжает исключать buried согласно RM-08. RM-16 остаётся
частично открытым.**
