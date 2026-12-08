# IMPLEMENTATION 06 — Лента: бесконечный Shuffle Bag и состояние посещения (SM-008, SM-009, SM-010)

**Этап:** седьмой шаг после аудита (`IMPLEMENTATION_PLAN.md`, этапы 6–7).
**Дата:** 2026-12-06, Europe/Moscow. **Статус:** реализовано; новые, целевые и
регрессионные тесты зелёные, полный офлайн-прогон зелёный, `flutter analyze` без
замечаний; коммит и push не выполнялись.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(не менялись).

---

## 1. Исходное состояние Git и защита пользовательских изменений

| Параметр | До работы | После работы |
|---|---|---|
| `git status --short` | **471 строка**: 98 `M`, 0 staged, 373 `??` (совпадает с `IMPLEMENTATION_05_STATISTICS.md` §1) | **480 строк**: 104 `M`, 0 staged, 376 `??` |
| Ветка / HEAD | `main` / `c00a46b…` | не менялись |
| Staged | нет | нет |
| Коммиты / push | — | не выполнялись; `git add`, `reset`, `clean`, `stash`, массовый `checkout` не вызывались |
| Удалённые/переименованные файлы | — | нет |

Прирост `git status` — **+6 `M` и +3 `??`, ровно файлы этапа**:

- **новые `M`** (до этапа были чистыми tracked-файлами):
  - `lib/ui/review/feed_session_engine.dart`;
  - `lib/ui/review/feed_keyboard.dart`;
  - `lib/ui/session/session_constructor_screen.dart`;
  - `test/unit/ui/feed_session_engine_test.dart`;
  - `test/unit/ui/feed_keyboard_test.dart`;
  - `test/integration/feed_session_flow_test.dart`.
- **новые `??`**:
  - `lib/domain/feed/` (новый доменный `shuffle_bag.dart`);
  - `test/unit/domain/feed/` (новый unit-тест);
  - `docs/decisions/ADR-080-feed-infinite-shuffle-bag.md` (новый ADR).

Остальные затронутые файлы (`lib/domain/session/session_builder.dart`,
`session_plan.dart`, `lib/ui/review/feed_session_screen.dart`,
`lib/ui/review/feed/feed_chrome.dart`, `feed_progress_rail.dart`,
`lib/l10n/app_ru.arb` + сгенерированные `app_localizations*.dart`,
`test/unit/domain/session_builder_test.dart`, `test/widget/review/*`, 
`test/widget/session/session_constructor_screen_test.dart`,
`test/integration/session_constructor_flow_test.dart`) уже были `M`/`??` до этапа:
porcelain-строка не изменилась, содержимое изменено только в области Feed.
`Redesign/` и `lib/ui/review/feed/` — давно untracked-каталоги.

Остальные 471 исходная запись — пользовательские незакоммиченные изменения
(REDESIGN-04…30, CF-39/CF-40, правки этапов SM-001…SM-007) — **сохранены**:
откатов, перезаписей и `git add` не было. FSRS/`Scheduler`/`ReviewRepository`/
`PracticeRepository`/дневные лимиты/статистика/Classic/`PracticeSessionEngine`/
схема БД/миграции/`pubspec.yaml` — не менялись.

Факты окружения: FVM **4.3.2**, Flutter **3.47.9**, Dart **3.13.7**.
Базовый прогон области до правок (11 файлов Feed/конструктора): **78 passed**,
exit 0.

---

## 2. Подтверждённые причины SM-008, SM-009, SM-010

### SM-008 — конечная лента

`FeedSessionEngine.start()` строил `List<FeedSessionItem>` по одной записи на
карточку (было `feed_session_engine.dart:85–96`). Экран использовал
`itemCount: state.total + 1`, а `itemBuilder` на последнем индексе возвращал
`SessionCompletionView` (`feed_session_screen.dart:418–451` до правок). Shuffle
Bag, seed, циклов и «второй волны» не было: после последней карточки пула
показывался итог, пул из одной карточки заканчивался после первого свайпа,
`N cards` конструктора фактически задавал длину ленты.

### SM-009 — раскрытие по карточке

Модель `FeedSessionItem { card, revealed }` (одна запись на карточку) хранила
раскрытие по `cardId`; `toggleRevealAt` менял элемент списка, а ключ страницы был
`ValueKey('feed-card-${item.card.id}')`. При циклах вторая встреча карточки
унаследовала бы раскрытие, а ключи двух встреч совпали бы.

### SM-010 — семантика конструктора

`SessionBuilder.build` резал `plan.cards` до `N`, один раз перемешивал и
интерливил список; `SessionPlan` не нёс seed, разминку, interleave и размер пула.
`FeedSessionEngine` проигрывал этот конечный список один раз. UI конструктора
показывал «Перемешать» и «N карточек» для ленты, обещая фиксированный порядок и
конечную длину, которых в бесконечной ленте быть не может.

Подтверждение на старом коде (RED-зонд, только существующий API):

```
Expected: true
  Actual: <false>          // canGoNext после последней карточки пула
...
Expected: no matching candidates
  Actual: Found 1 widget with key [<'session-completion'>]
```

---

## 3. Как реализован Shuffle Bag

Новый доменный компонент `lib/domain/feed/shuffle_bag.dart` (`ShuffleBag`), без
Flutter и БД:

* вход — **фиксированный пул** `List<Card>`, seed, `warmupCardIds`, `interleave`;
* последовательность адресуется индексом посещения:
  `cycle = visitIndex ~/ poolSize`, `position = visitIndex % poolSize`;
* `cardAt(visitIndex)`, `cycleOrder(cycleIndex)`, `cycleOf`, `positionOf`,
  `poolSize`, `generatedCycles`;
* каждый цикл — новая перестановка индексов пула (Fisher–Yates);
* цикл генерируется **лениво** при первом обращении к посещению из него; уже
  созданные циклы хранятся как `List<int>` индексов пула;
* пул из одной карточки — `_singleCycle`, без материализации циклов;
* пустой пул — `isEmpty`, `cardAt`/`cycleOrder` бросают `StateError` (движок
  проверяет `isEmpty` и показывает пустой экран).

### 3.1. Уникальность внутри цикла

Цикл — перестановка `0…poolSize-1`: каждая карточка пула ровно один раз, без
повторов и пропусков; размер цикла всегда равен размеру пула (тесты 1–4).

### 3.2. Граница циклов

Для `cycle > 0` первая карточка сравнивается по `cardId` с последней карточкой
предыдущего цикла. При совпадении первая меняется местами с карточкой **той же
колоды** (сохраняет round-robin), иначе — с первой отличной. Для пула из двух
карточек правило даёт строгое чередование; для пула из одной повтор подряд
ожидаем. Дополнительно при пуле ≥ 3 цикл не повторяет порядок предыдущего
(детерминированный поворот); для пула 2 это невозможно одновременно с
чередованием, поэтому применяется только правило границы.

### 3.3. Генерация и детерминированность

Один `Random(seed)`; циклы генерируются строго по возрастанию индекса, поэтому
порядок вызовов `itemBuilder` не влияет на последовательность. `seed=null` в
продакшене даёт случайный seed сессии (не `DateTime.now()` как идентичность);
`SessionPlan.feedSeed` фиксирует циклы в тестах. Одинаковый seed → одинаковая
последовательность, разные seed → разные (тесты 7–8); повторный запрос индекса и
обратный порядок обхода не меняют результат (13–14).

### 3.4. Память длинной сессии

Пул хранится один раз; на цикл — `List<int>` индексов пула (без копий `Card`,
виджетов и строк). Число циклов пропорционально числу посещений; пул из одной
карточки не хранит ничего. Запрос индекса `1000` при пуле 8 создаёт ровно 126
циклов, а не «миллионный» массив (тест 16). Раскрытие — `Set<int>` только
раскрытых посещений.

---

## 4. Идентичность посещения и reveal state

`FeedVisit { index, card, cycleNumber, position, revealed }`; `index` — стабильная
идентичность посещения (`id = 'visit-$index'`, ключ страницы
`feed-card-${visit.id}`). Разные встречи одной карточки имеют разные индексы;
повторный доступ к индексу возвращает тот же визит (тесты 19–23).

Состояние раскрытия — `Set<int>` в `FeedSessionEngine` (`revealedAt`,
`toggleRevealAt`, `hideAnswer`). Новое посещение закрыто; возврат назад
восстанавливает именно его состояние; повторное закрытие сохраняется; состояние
переживает rebuild и пересоздание `FeedCardView` (тесты 27–34). Глобального
хранилища/БД для этого нет.

### 4.1. Бесконечный `PageView`

`PageView.builder` без `itemCount` (бесконечность вперёд); фиктивной финальной
страницы и искусственного огромного `itemCount` нет. `PageScrollPhysics` снапит
не более одной страницы за жест; `PageController.initialPage = 0`; назад — только
до нуля. `onPageChanged` вызывает `engine.visit(index)`; `itemBuilder` берёт
`engine.visitAt(index)` и не меняет порядок. Конечный экран после цикла удалён;
единственное завершение — Time Budget (существующий time-up completion).

### 4.2. Прогресс

Шапка показывает «Цикл N» (`feed-cycle-counter`) и позицию в цикле
`14 / 50` (`feed-progress-counter`), семантика — `feedCycleProgress`. Рейка
`FeedProgressRail` отражает позицию в цикле (≤ 12 групп, зоны ≥ 44 px) и
**не является кнопкой**: `onSeek`/жест удалены, тап ничего не делает (тест 46).
Это осознанно заменяет Q2 ADR-078 для бесконечной ленты.

### 4.3. Конструктор

`SessionBuilder.plan(feed)` собирает **пул**:

1. фильтры (колоды, теги, типы, состояния, `suspended`, `buried`) — как в
   классике, но без FSRS-eligibility: future-due остаётся;
2. разминка (до 4 выученных, стабильность DESC — существующая логика ADR-018)
   ставится в начало пула;
3. `N cards` = размер пула; лимит минут пул не режет;
4. план несёт `feedSeed`, `feedWarmupIds`, `feedInterleave`, `mode=feed`,
   `timeBudget`, `origin`.

Warm-up — только цикл 0 (`ShuffleBag` ставит префикс), без дубликатов и без
увеличения пула; interleave — каждый цикл (shuffle внутри колод + round-robin,
выбывание закончившихся колод); при сочетании warm-up образует начальный сегмент
цикла 0, остаток строится interleave-правилом (зафиксировано тестами).

`N cards` не ограничивает посещения: после `N` свайпов начинается цикл 2
(тесты 51–55). Пул фиксируется при старте; новые карточки БД в активную сессию
не попадают; `suspended` исключаются и при старте, и из `prebuilt`-пула
(тесты 25, 56). Карточка, приостановленная во время сессии, остаётся в уже
начатом пуле — приоритет стабильности цикла; это зафиксировано в ADR-080.

### 4.4. Shuffle в UI

Для `SessionMode.feed` переключатель «Перемешать» скрыт и заменён объяснением
`constructorFeedOrderHint`; для Classic переключатель, `shuffle`, warm-up и
interleave не менялись (тесты 71, 75). Подписи лимита для Feed — «Размер пула» и
«N карточек в пуле». UI не обещает фиксированный порядок ленты.

### 4.5. Time Budget

`Timer` экрана ставится один раз на сессию и не перезапускается переходами между
циклами; по истечении — time-up completion с позицией в цикле. Без бюджета лента
не заканчивается сама; выход — существующий back/exit. Classic-правила времени
не менялись (тесты 72–74).

---

## 5. Чистая Feed-политика без FSRS (SM-011 без регрессий)

| Действие | Лента |
|---|---|
| Scheduler / `ReviewRepository` | в движке отсутствуют (нет импортов/полей) |
| Изменение FSRS / интервалы | не создаются |
| `review_logs` / `practice_logs` | не создаются |
| Дневные FSRS-лимиты | не расходуются |
| Просмотр/раскрытие/повтор | разрешены |

Интеграционный тест на реальной in-memory drift-БД проверяет: после листания,
раскрытия и перехода между циклами `review_logs` пуст, `due`/`fsrs_json`/`state`
карточек не изменились; `mode=feed` исторические записи не удалялись (схема и
чтение не менялись). `StudyMode.feed` = `canWriteFsrs=false`/`writesReviewLog=false`
(закреплено тестами предыдущего этапа, не менялось).

---

## 6. Типы контента и жесты

Проверены на реальных компонентах `CardContentView`/`FeedCardView`:

* обычная карточка, Basic Reversed, cloze, LaTeX, Image Occlusion, изображения
  вопроса/ответа, длинный текст, большое изображение, пустая сторона ответа;
* тап раскрывает/скрывает ответ, вертикальный свайп листает и **не** раскрывает
  ответ, тап **не** продвигает `PageView`; вложенного пользовательского скролла в
  карточке нет, вертикальный жест принадлежит `PageView`; `Esc`/кнопка «назад» —
  существующий диалог выхода.

Добавлена компактная матрица в `test/widget/review/feed_card_view_test.dart`
(Basic Reversed, LaTeX-формула без сырых `$`, occlusion с маской, пустой ответ);
ранее существующие `card_content_test`, `feed_flip_test`, `feed_image_slot_test`,
`feed_read_full_test`, `card_image_parity_test`, `card_animation_performance_test`
продолжают проходить.

---

## 7. Изменённые файлы

**Production.**

| Файл | Что изменено |
|---|---|
| `lib/domain/feed/shuffle_bag.dart` | **новый** доменный Shuffle Bag: пул, ленивые циклы, seed, граница, interleave, warm-up |
| `lib/domain/session/session_plan.dart` | `feedSeed`, `feedWarmupIds`, `feedInterleave`; `cards` = пул для feed |
| `lib/domain/session/session_builder.dart` | feed-пул (фильтры → warm-up → N); классическая очередь вынесена без изменения поведения |
| `lib/ui/review/feed_session_engine.dart` | `FeedVisit`, бесконечный движок, reveal по посещению, `fromPlan`, фильтр `suspended` для `prebuilt` |
| `lib/ui/review/feed_session_screen.dart` | `PageView.builder` без `itemCount`, прогресс цикла, time-up, без completion после цикла |
| `lib/ui/review/feed/feed_chrome.dart` | «Цикл N» в шапке, семантика `feedCycleProgress` |
| `lib/ui/review/feed/feed_progress_rail.dart` | только индикатор (без `onSeek` и жеста) |
| `lib/ui/review/feed_keyboard.dart` | `End` не обрабатывается (лента бесконечна) |
| `lib/ui/session/session_constructor_screen.dart` | подписи пула и объяснение порядка для feed; Classic не изменён |
| `lib/l10n/app_ru.arb` | `feedCycleLabel`, `feedCycleProgress`, `constructorLimitSectionFeed`, `constructorLimitPoolValue`, `constructorFeedOrderTitle/Hint`, `constructorWarmupFeedHint`, `constructorInterleaveFeedHint` |
| `lib/l10n/app_localizations.dart`, `app_localizations_ru.dart` | сгенерированы `fvm flutter gen-l10n` |

**Документация.**

* `docs/decisions/ADR-080-feed-infinite-shuffle-bag.md` — новый ADR;
* `AGENTS.md` — контракт ленты (бесконечные циклы, reveal по посещению,
  прогресс-цикл, отсутствие итоговой страницы);
* `journal/STATE.md` — запись этапа;
* этот отчёт; ADR-016/044/078/079 и отчёты этапов 1–5 **не перезаписывались**.

**Tests.**

* новый `test/unit/domain/feed/shuffle_bag_test.dart` — 21 тест;
* `test/unit/ui/feed_session_engine_test.dart` — 23 теста (переписан под
  посещения/циклы);
* `test/unit/ui/feed_keyboard_test.dart` — 3 (без `End`);
* `test/unit/domain/session_builder_test.dart` — +14 тестов группы Feed (всего 43);
* `test/widget/review/feed_session_screen_test.dart` — 28 (переписан: циклы,
  посещения, прогресс, time budget);
* `test/widget/review/feed_progress_rail_test.dart` — 4 (рейка не кнопка);
* `test/widget/review/feed_card_view_test.dart` — +4 (матрица типов);
* `test/widget/review/feed_entry_test.dart` — порядок-независимые проверки;
* `test/widget/review/classic_latex_overflow_test.dart` — Feed-кейс находит
  карточку с формулой (порядок случайный);
* `test/widget/session/session_constructor_screen_test.dart` — +2 (скрытый
  shuffle, подписи пула);
* `test/integration/feed_session_flow_test.dart` — 2 (циклы+reveal+suspended на
  drift);
* `test/integration/session_constructor_flow_test.dart` — feed-кейс переписан на
  пул/циклы.

---

## 8. RED → GREEN

### 8.1. RED (до production-кода)

| Файл | Результат RED | Причина (ожидание/факт) |
|---|---|---|
| временный зонд (2 теста) | **2 failed** | `canGoNext`: ожидалось `true`, получено `false`; completion: ожидалось 0, найдено 1 `session-completion` |
| `feed_progress_rail_test` | 1 failed | «рейка не является кнопкой»: у старой рейки был `GestureDetector`/`onSeek` |
| `shuffle_bag_test` | не загрузился | нет `lib/domain/feed/shuffle_bag.dart` (`'ShuffleBag' isn't a type`) |
| `feed_session_engine_test` | не загрузился | нет `FeedVisit`/`poolSize`/`visitAt`; импорт отсутствующего файла |
| `feed_keyboard_test` | не загрузился | `Required named parameter 'onLast' must be provided` |
| `session_builder_test` | не загрузился | `Member not found: 'FeedSessionEngine.fromPlan'` |
| `feed_session_screen_test` | не загрузился | `No named parameter with the name 'feedSeed'` |
| `session_constructor_screen_test` | не загрузился | `'constructorFeedOrderHint' isn't defined` |
| `feed_session_flow_test` | не загрузился | `No named parameter with the name 'seed'` (движок) |
| `session_constructor_flow_test` | не загрузился | `Member not found: 'FeedSessionEngine.fromPlan'` |
| `feed_entry_test` | **3 passed** | контракт входа не менялся; проверки сделаны порядок-независимыми |
| `feed_card_view_test` | 1 failed (ошибка теста) | в моём новом LaTeX-тесте ожидался текст «4», но формула — `WidgetSpan`; исправлено на `find.byType(Math)` и отсутствие `$` |

Итого RED: **2 assertion-level падения** зонда, **1 assertion-level падение**
рейки, **8 файлов** нового контракта не компилировались из-за отсутствующих
API/строк; старый контракт (конечная лента, reveal по карточке) подтверждён
прохождением прежних тестов из HEAD.

### 8.2. GREEN

| Прогон | Результат |
|---|---|
| Shuffle Bag | **21 passed** |
| Feed-движок + клавиатура | **26 passed** (23 + 3) |
| `session_builder_test` | **43 passed** |
| Feed screen widget | **28 passed** |
| Рейка/карточка/вход/конструктор | **39 passed** (4 + 11 + 3 + 21) |
| Интеграция feed/конструктор | **8 passed** (2 + 6) |
| Целевой набор 16 файлов (включая adaptive/flip/image_slot/read_full/session_config) | **194 passed** |
| Регрессия Classic/Practice/completion/limits | **243 passed** |
| Соседние feed-тесты (adaptive/notice/exit/card_content/markup/parity/performance) | **80 passed** |
| Полный набор `fvm flutter test --no-pub --exclude-tags golden,live` | **4579 passed, 1 skipped, 0 failed**, exit 0 |
| `fvm flutter analyze --no-pub` | **No issues found!** |
| `fvm dart format --set-exit-if-changed` по изменённым файлам | **0 changed** |

Первый полный прогон после реализации дал **4577 passed, 1 failed**: единственным
падением был `classic_latex_overflow_test` «Feed 320×720 × 150 %» — тест
предполагал формулу первой карточкой, что перестало быть верным при случайном
порядке цикла. Тест обновлён (прокрутка до карточки `card-1`), полный прогон
повторён — зелёный.

---

## 9. Соответствие 92 обязательным сценариям

| № | Где покрыт |
|---|---|
| 1–16 | `test/unit/domain/feed/shuffle_bag_test.dart` (перестановка, состав, порядок, seed, граница, пул 1/2, пустой, стабильность запросов, ленивость, длинная последовательность, interleave, warm-up) |
| 17–26 | `test/unit/ui/feed_session_engine_test.dart`: первый индекс, вперёд/назад, граница, номер цикла, позиция, фиксированный пул, нет новых карточек, порядок запросов, пустой |
| 27–34 | там же группа «раскрытие по посещению»: закрыто по умолчанию, переключение, вторая встреча, возврат, повторное скрытие, rebuild, пул 1, `hideAnswer` |
| 35–50 | `test/widget/review/feed_session_screen_test.dart`: нет completion после цикла, новый цикл, свайпы, tap/flip, tap не листает, свайп не раскрывает, rebuild, возврат с reveal, прогресс цикла, рейка не кнопка, нет FSRS/оценок, пустая колода, выход |
| 51–75 | `test/unit/domain/session_builder_test.dart` (группа Feed: N/пул, второй цикл, фильтры, suspended, future-due, пусто, колоды, минуты, warm-up, interleave, shuffle, seed, Classic) + `session_constructor_screen_test` (скрытый shuffle, подписи пула) + `session_constructor_flow_test` (конструктор→Feed, time budget) |
| 76–83 | `test/integration/feed_session_flow_test.dart` (drift: нет `review_logs`, нет изменения FSRS/`due`/`state`, suspended, исторические `mode=feed` не трогались), отсутствие Scheduler/ReviewRepository в движке — компиляционная гарантия, `StudyMode`-политика — тесты предыдущего этапа |
| 84–92 | `feed_card_view_test` (Basic Reversed, LaTeX, occlusion, пустой ответ), существующие `card_content_test`, `feed_flip_test`, `feed_image_slot_test`, `feed_read_full_test`, `card_image_parity_test`, `feed_adaptive_test`; пер-visit reveal/тип контента — widget-тест ленты |

---

## 10. Критерии приёмки (раздел 15 задания)

* **Shuffle Bag:** каждый цикл — весь пул; без повторов; новый порядок; ленивая
  генерация; стабильность; seed; граница без повтора (пул > 1); пул 1
  повторяется; пустой пул отдельно — **выполнено**.
* **Feed и посещения:** нет конечного количества страниц и финальной страницы;
  вперёд/назад; разные посещения одной карточки имеют разные ID; reveal по
  посещению; новый цикл закрыт; возврат восстанавливает; rebuild не меняет
  последовательность; прогресс цикла — **выполнено**.
* **Конструктор:** N = размер пула; не завершает после N; пул фиксирован;
  фильтры; suspended исключены; future-due доступны; shuffle не обманывает;
  warm-up только цикл 0 без дубликатов; interleave чередует; Time Budget на всю
  сессию; Classic прежний — **выполнено**.
* **FSRS и контент:** Scheduler/review logs/practice logs/FSRS/лимиты не
  затрагиваются; исторические записи сохранены; типы карточек и жесты без
  конфликтов; нет случайного reveal при свайпе и перехода при tap — **выполнено**.
* **Качество:** новые и регрессионные тесты зелёные, Drift-интеграция зелёная,
  конструктор зелёный, FSRS-политика зелёная, `analyze` 0 issues, полный набор
  зелёный, ADR соответствует реализации, схема БД/миграции не менялись,
  пользовательские изменения сохранены — **выполнено**.

---

## 11. Изменения ADR и документации

* **Создан `ADR-080-feed-infinite-shuffle-bag.md`** (следующий свободный номер по
  фактическому репозиторию; ADR-079 — последний существующий). Он фиксирует:
  Shuffle Bag, границу циклов, идентичность посещений, reveal state, ленивую
  генерацию, семантику `N cards`, warm-up только цикл 0, interleave каждый цикл,
  Time Budget, отсутствие FSRS, границы хранения состояния; явно заменяет
  конечное прохождение и экран завершения; перечисляет неизменённые решения
  ADR-044 и уточняет ADR-044/078 (таблица «прежнее → новое»).
* ADR-016/044/078/079 не переписывались; отчёты этапов 1–5 не менялись.
* `AGENTS.md` и `journal/STATE.md` обновлены после зелёной регрессии.

---

## 12. Что намеренно не менялось

* Classic-сессия, `ReviewSessionEngine`, FSRS `Scheduler`, `ReviewRepository`,
  `PracticeRepository`, дневные лимиты, статистика, Study-режимы, Retry/Undo,
  Match, глобальная навигация, схема БД и миграции.
* `feed_progress_bar.dart` — legacy-компонент ADR-078 и его тест; экран его не
  использует.
* `FeedEndCompletion` оставлен в общем completion-компоненте как поддерживаемый
  сценарий компонента (его тестируют `session_completion_*` и audit-харнессы),
  но экран ленты его больше не создаёт; единственное завершение ленты —
  time-up.
* Находки, выходящие за SM-008/009/010: SM-012 (Match и suspended), а также
  прочие пункты аудита, не относящиеся к ленте, — не трогались; следующая
  задача — SM-012.

---

## 13. Известные ограничения

* Холодное восстановление ленты (номер цикла/посещения после перезапуска) не
  поддерживается — как и до этапа; ADR-080 фиксирует это явно.
* Пул не обновляется во время сессии; `suspended`, выставленный по ходу сессии,
  не выкидывает карточку из уже начатого пула (стабильность цикла).
* Пул из одной карточки повторяет её подряд — ожидаемое поведение.
* Случайность порядка вне тестов зависит от seed сессии; воспроизводимость —
  через `SessionPlan.feedSeed`.

---

## 14. Команды (воспроизводимо)

```
fvm flutter test --no-pub test/unit/domain/feed/shuffle_bag_test.dart
fvm flutter test --no-pub test/unit/ui/feed_session_engine_test.dart \
  test/unit/ui/feed_keyboard_test.dart test/unit/domain/session_builder_test.dart
fvm flutter test --no-pub test/widget/review/feed_session_screen_test.dart \
  test/widget/review/feed_progress_rail_test.dart \
  test/widget/review/feed_card_view_test.dart \
  test/widget/review/feed_entry_test.dart \
  test/widget/session/session_constructor_screen_test.dart
fvm flutter test --no-pub test/integration/feed_session_flow_test.dart \
  test/integration/session_constructor_flow_test.dart
fvm flutter analyze --no-pub
fvm flutter test --no-pub --exclude-tags golden,live
```

Логи прогонов этой сессии: `.dsh-p6-red-probe.log`, `.dsh-p6-red-tests.log`,
`.dsh-p6feed-targeted-green.log`, `.dsh-p6feed-regression-classic.log`,
`.dsh-p6feed-full-test.log` (первый, с падением),
`.dsh-p6feed-full-test-2.log` (финальный), `.dsh-p6feed-analyze-1.log` (4 info до
исправлений), `.dsh-p6feed-analyze-2.log` (0 issues).
