# IMPLEMENTATION_PLAN — пошаговый план исправлений и доработок

План составлен после аудита; **сейчас ничего не реализуется**. Каждый этап —
небольшой независимый шаг с тестами и критерием завершения, пригодный для
передачи отдельному DSH-агенту. Перед началом этапа агент обязан прочитать
`AGENTS.md`, `SPEC.md`, `docs/agent-prompt.md`, `journal/STATE.md`, этот план и
`AUDIT_REPORT.md`.

## 0. Общие правила и порядок

- Только FVM: `fvm flutter test --no-pub`, `fvm flutter analyze --no-pub`,
  `fvm dart format lib test` (в реализации; аудит форматирование не запускал).
- TDD: сначала падающий тест, затем минимальная реализация. Не ослаблять
  существующие тесты; тесты, закрепляющие старое поведение (SM-001/SM-008),
  **обновляются осознанно** с записью в журнале.
- Никаких миграций БД: `schemaVersion = 4` не меняется. Использовать
  существующий признак `review_logs.scheduled_days IS NOT NULL`.
- Новые ADR (не переписывать старые): контракт сессий/FSRS, requeue Classic,
  Feed-циклы, семантика статистики. Старые ADR (008/018/019/025/032/044)
  помечаются как уточнённые/заменённые в части, а не удаляются.
- Каждый этап завершается зелёными целевыми тестами, полным прогоном,
  `analyze` без issues и записью в `journal/STATE.md`.
- Порядок обоснован зависимостями: сначала предотвратить порчу данных и
  зафиксировать контракты, затем исправить лимиты/retry, затем менять механику
  Classic, затем Feed/конструктор, в конце — статистика и сквозная приёмка.
  Рекомендованный порядок из задания сохранён с одним добавлением: контракт
  будущего `due` для Classic вынесен сразу после политики FSRS, потому что это
  активная порча данных.

---

## Этап 1 — ADR и единый контракт FSRS/сессий

**Цель:** зафиксировать источник истины «какой режим что пишет» и убрать
противоречие `StudyMode` с ADR-044; задокументировать признак FSRS-события.

**Проблемы:** SM-011, AR-05, AR-09; подготовка к SM-002/SM-003/SM-007.

**Файлы (вероятно):**
- `lib/domain/study/study_mode.dart` — `canWriteFsrs`/`writesReviewLog`:
  feed → `false/false`; practice → `false/true`; match → `false/false`;
  classic/test/typing/trueFalse → `true/true`; constructor — не сессия.
- `lib/domain/study/study_fsrs_policy.dart` — комментарий-контракт и, при
  необходимости, единая функция политики.
- `lib/domain/review/review_repository.dart`,
  `lib/data/review/drift_review_repository.dart` — документировать инвариант
  `scheduled_days != NULL` = FSRS-событие; `PracticeRepository` — всегда NULL.
- `docs/decisions/ADR-079-session-fsrs-write-contract.md` (новый),
  `ADR-080-session-lifecycle-and-requeue.md` (новый, решение о requeue),
  `ADR-081-feed-cycle-semantics.md` (новый, пул/циклы/seed),
  `ADR-082-statistics-fsrs-vs-activity.md` (новый, семантика статистики).
- `test/unit/domain/study/study_queue_test.dart` — тесты всех значений
  `StudyMode` (в т.ч. feed).
- `test/guards/` — guard, что Feed-путь не импортирует `Scheduler`/
  `ReviewRepository` (или архитектурный тест на слои).

**Тесты:**
- unit на каждое значение `StudyMode` и `shouldWriteFsrs`;
- guard по зависимостям Feed-движка;
- тест-документ на `scheduled_days` (оба репозитория).

**Критерии приёмки:**
- `canWriteFsrs`/`writesReviewLog` соответствуют ADR-044/025/033;
- новый ADR объясняет, почему `feed` не пишет FSRS;
- ни один существующий тест не ослаблен; `analyze` 0.

**Зависимости:** нет.
**Риски:** низкие (флаги сейчас не используются Feed-движком); не перепутать
`writesReviewLog` для practice (должен быть `true`).
**Условие завершения:** контракт-тесты зелёные, ADR приняты, полный прогон
зелёный.

---

## Этап 2 — Classic: запрет будущего `due` в prebuilt-плане

**Цель:** Classic никогда не применяет Scheduler к карточке с будущим `due`;
конструктор Classic содержит только due/new.

**Проблемы:** SM-001 (BLOCKER), частично AR-03/AR-07.

**Файлы (вероятно):**
- `lib/domain/session/session_builder.dart` — mode-aware eligibility:
  для `SessionMode.classic` фильтр `state == new || due <= now`; для
  `SessionMode.feed` — без due-фильтра.
- `lib/domain/session/session_config.dart` — при необходимости метод
  `eligibleForMode`/комментарий; не ломать JSON v1.
- `lib/domain/session/session_plan.dart` — при необходимости явный флаг
  `classicDueOnly`/`origin` (уже есть `mode`).
- `lib/ui/review/review_session_engine.dart` — защитный инвариант: в
  `prebuilt`-Classic карточка с `due > now` не попадает в очередь (assert +
  фильтр; в debug — явная ошибка/диагностика).
- `lib/ui/session/session_constructor_screen.dart` — счётчик «доступно» с
  учётом mode-aware фильтра; текст, если future отфильтрованы.
- `test/unit/domain/session_builder_test.dart`,
  `test/unit/ui/review_session_engine_test.dart`,
  `test/widget/review/review_session_screen_test.dart`,
  `test/integration/session_constructor_flow_test.dart` — обновить ожидания
  (сейчас они закрепляют дефект).

**Тесты:**
- future `review` + new + warmup → в Classic-плане только new/due;
- `warmup` не выбирает future;
- `ReviewSessionEngine(prebuilt: true)` с future не вызывает Scheduler и не
  пишет `review_logs`;
- интеграция на реальной БД: `cards`/`review_logs` до/после равны;
- Feed-план при этом **не** теряет future (browse).

**Критерии приёмки:** ни один тест не подтверждает запись future; счётчик
«доступно» совпадает с планом; `session_constructor_flow_test` и полный прогон
зелёные.

**Зависимости:** этап 1 (политика/ADR).
**Риски:** меняется семантика `warmup` и фильтра «Повторение» для Classic;
нужно обновить ADR-018 и UI-подсказки. Не менять Feed.
**Условие завершения:** future `due` не попадает в Classic ни из одного входа;
тесты обновлены; ADR-018 уточнён.

---

## Этап 3 — Дневные лимиты: только реальные FSRS-события

**Цель:** тренировочные записи Test/Typing/TrueFalse/Practice не расходуют
дневной лимит; реальные FSRS-события (включая new) — расходуют.

**Проблемы:** SM-003 (CRITICAL), LM-06…LM-11, LM-13.

**Файлы (вероятно):**
- `lib/data/review/drift_daily_usage_repository.dart` — SQL:
  `scheduled_days IS NOT NULL` вместо/в дополнение к `mode <> 'practice'`;
  классификация new по `actual_days IS NULL`.
- `lib/domain/review/daily_limits.dart` — комментарий-контракт.
- `test/unit/data/review/daily_usage_repository_test.dart` — кейсы
  `mode=test/typing/true_false/practice`, `scheduled_days` null/не null.
- `test/integration/daily_limits_flow_test.dart` — сценарий «Тест по
  future-due не уменьшает остаток Classic»;
- `test/unit/domain/review_queue_limits_test.dart` — не ломать.

**Тесты:**
- Test/Typing/TrueFalse practice (`scheduled_days=NULL`) → `empty`;
- classic new (`scheduled_days` есть, `actual_days=NULL`) → new=1;
- classic repeat (`actual_days` число) → repeat=1;
- practice → 0;
- undo → 0;
- retry (после этапа 4) → 0;
- границы дня/undo.

**Критерии приёмки:** SQL читает только FSRS-строки; интеграционный тест
«future-due Test не влияет на Classic» зелёный; миграций нет.
**Зависимости:** этап 1 (задокументированный признак); этап 2 — чтобы
constructor future не создавал FSRS-строки (иначе тест LM-13 не пройти).
**Риски:** старые строки, у которых `scheduled_days` NULL, перестанут
считаться; проверить импорт/историю и зафиксировать в ADR, если это возможно.
**Условие завершения:** unit+integration зелёные; `daily_limits_flow_test`
остаётся зелёным; ADR-019/L88 обновлены.

---

## Этап 4 — Retry, Undo и результаты Study

**Цель:** повтор ошибок — только тренировка; Undo восстанавливает ошибки и
исходные результаты; retry отделён от первого прохода.

**Проблемы:** SM-002 (CRITICAL), SM-004, SM-005; связанные SM-006/AR-04.

**Файлы (вероятно):**
- `lib/ui/study/study_session_controller.dart` — история попыток
  (`StudyAttempt`), фаза `initial/retry`, `writesFsrs` только для initial,
  `_wrongCards` из истории, undo, `repeatMistakes`, `initialResult`.
- `lib/ui/study/multiple_choice_screen.dart`,
  `typing_screen.dart`, `true_false_screen.dart` — результаты initial/retry,
  undo, кнопка retry.
- `lib/ui/study/study_session_chrome.dart` — `StudyResultsView` с двумя
  блоками/фазой; аккуратно с существующей вёрсткой.
- `lib/l10n/app_ru.arb` — новые строки (initial/retry).
- `test/unit/ui/study/study_session_controller_test.dart` — ключевые тесты;
- `test/widget/study/study_modes_test.dart`,
  `typing_mode_redesign_test.dart`, `true_false_mode_redesign_test.dart`,
  `test_mode_redesign_test.dart` — обновить/добавить.
- `test/integration/...` — сквозной retry на реальной БД.

**Тесты:**
- retry не вызывает `ReviewRepository` (Fake + real DB);
- retry пишет `PracticeRepository` с mode режима;
- дневной лимит после retry не меняется (с этапом 3);
- undo убирает ошибку из `wrongCards` и из повтора;
- undo после retry возвращает initial;
- initial accuracy неизменна после retry;
- `Статистика` (позже) не дублирует.

**Критерии приёмки:** все три режима проходят один и тот же контракт; старые
тесты обновлены без ослабления; полный прогон/analyze зелёные.
**Зависимости:** этапы 1, 3; этап 2 не обязателен, но рекомендателен.
**Риски:** меняется UI итогов; `StudyResultsView` используется другими
экранами; не сломать CF-18/адаптивность.
**Условие завершения:** unit/widget/integration retry-контракт зелёные; SM-002,
SM-004, SM-005 закрыты.

---

## Этап 5 — Classic: learning/relearning queue, waiting, auto, progress, Undo

**Цель:** целевой контракт 3.1: карточка, оставленная Scheduler в
learning/relearning, возвращается в сессию; ожидание с временем; автопереход;
Undo восстанавливает очередь/фазу; прогресс разделён.

**Проблемы:** SM-007 (MAJOR), SM-013, AR-01, AR-07, AR-10.

**Файлы (вероятно):**
- `lib/ui/review/review_session_engine.dart` — фазы `main/repeating/waiting/
  completed`; `Map<String, ReviewSessionItem>` для текущих снимков; repeat
  queue по `outcome.state`; `nextDue`; обновление `SchedulingCard` после каждой
  оценки; снимки для undo; progress getters.
- `lib/ui/review/review_session_screen.dart` — waiting view, timer, lifecycle
  (`WidgetsBindingObserver`), progress UI, undo в completion (решение),
  time budget совместить.
- Новый `lib/ui/review/...` waiting view (или `completion`), ARB.
- `lib/domain/review/review_queue.dart` — при необходимости повторная очередь
  как домен; не смешивать с fixed queue.
- `lib/ui/review/completion/session_completion_data.dart` — счётчики main/
  repeats/pending.
- `test/unit/ui/review_session_engine_test.dart` — новая механика;
- `test/widget/review/review_session_screen_test.dart` — waiting/auto/undo;
- `test/integration/review_session_flow_test.dart` — реальная БД + часы.

**Тесты:**
- Again → learning → повтор после due; Good → step 1 → повтор; Easy/Good в
  review → нет повтора; Hard, оставшийся в learning → повтор; Hard,
  переведший в review → нет;
- несколько шагов одной карточки; отсутствие дубликата;
- ожидание с оставшимся временем и «Завершить»;
- автопереход по fake clock;
- фон/возврат пересчитывает время;
- Undo A/B/несколько, snapshot;
- progress не уменьшается из-за добавления повторов;
- time budget + waiting.

**Критерии приёмки:** целевые сценарии 3.1 выполнены; fixed-queue тесты
адаптированы; полный прогон; ADR-008/L20 помечены как уточнённые.
**Зависимости:** этапы 1, 2; этап 4 желателен для единых snapshot/history
паттернов.
**Риски:** высокие — меняется ядро Classic, undo, completion, таймеры;
возможны регрессии progress/endscreen.
**Условие завершения:** новые тесты зелёные, старые Classic/Complection
зелёные, ручной сценарий на Windows (или integration_test) пройден.

---

## Этап 6 — Feed: Shuffle Bag, бесконечная лента, состояние посещения

**Цель:** бесконечная лента циклов по пулу; каждый цикл — перестановка;
границы без повтора подряд; seed; reveal по посещению; PageView без конца.

**Проблемы:** SM-008, SM-009, FD-11…FD-23.

**Файлы (вероятно):**
- Новый домен `lib/domain/feed/shuffle_bag.dart` (или
  `lib/domain/review/feed_sequence.dart`): пул, `Random(seed)`, `next()`,
  ленивый новый цикл, boundary rule, одна карточка.
- `lib/ui/review/feed_session_engine.dart` — `FeedVisit`/`items` по посещениям,
  `visitAt(index)`, `ensureAhead(index)`, reveal per visit, seed injection,
  empty/one-card.
- `lib/ui/review/feed_session_screen.dart` — `PageView.builder` без
  `itemCount`/растущий `itemCount`, `ensureGenerated`, ключи по visit,
  убрать completion-страницу (кроме time limit/exit), progress rail/cycle.
- `lib/ui/review/feed/feed_progress_rail.dart` — прогресс цикла/позиция.
- `lib/ui/review/feed/feed_card_view.dart` — ключи/состояние по visit.
- `test/unit/domain/...` — bag; `test/unit/ui/feed_session_engine_test.dart`;
  `test/widget/review/feed_session_screen_test.dart` — обновить конец/одну.
- `test/integration/feed_session_flow_test.dart` — инвариант FSRS сохранить.

**Тесты:**
- полный цикл без повторов; новый цикл; boundary; пул 1; seed;
- быстрые свайпы/prebuild; назад через границу;
- reveal per visit; новый цикл закрыт;
- empty; suspended;
- нет Scheduler/logs/limits (существующий интеграционный тест).

**Критерии приёмки:** бесконечная лента; нет completion после последней
карточки; инвариант «не пишет FSRS» зелёный; PageView не дублирует/не
пропускает.
**Зависимости:** этап 1; этап 2 (план) для constructor; этап 7 — метаданные.
**Риски:** высокие по PageView (prebuild/keys/производительность); нужны
widget-тесты на быстрые жесты и golden/скриншоты не обязательны.
**Условие завершения:** unit/widget/integration фида зелёные; старые тесты
конца обновлены; ADR-044/078 уточнены.

---

## Этап 7 — Конструктор: пул, warmup/interleave/shuffle, интеграция режимов

**Цель:** `N cards` для Feed = размер пула; warmup действует только в первом
цикле; interleave сохраняется в каждом цикле; shuffle не вводит в заблуждение;
Classic-план — только due/new.

**Проблемы:** SM-010, SM-001 (повторная проверка), CN-11…CN-16, AR-03.

**Файлы (вероятно):**
- `lib/domain/session/session_builder.dart` — для Feed формировать пул +
  warmup prefix + interleave-порядок; для Classic — due-фильтр (этап 2).
- `lib/domain/session/session_plan.dart` — метаданные: `poolSize`, `seed`,
  `warmupCount`/`warmupIds`, `interleave`, возможно `origin` уже есть.
- `lib/ui/review/feed_session_engine.dart` — использовать метаданные.
- `lib/ui/session/session_constructor_screen.dart` — подписи для Feed
  («размер пула»), скрыть/объяснить shuffle.
- ARB строки.
- `test/unit/domain/session_builder_test.dart` — новые ожидания;
- `test/integration/session_constructor_flow_test.dart`;
- `test/widget/session/session_constructor_screen_test.dart`.

**Тесты:**
- Feed N=pool; циклы; warmup только первый; interleave каждый цикл;
- Classic не содержит future; `N` для Classic — число карточек;
- минуты — time budget, не режет пул;
- пустой пул/одна карточка.

**Критерии приёмки:** план и движок согласованы; `N` для Feed не ограничивает
число свайпов; UI объясняет семантику; полный прогон.
**Зависимости:** этапы 2, 6.
**Риски:** миграция смысла `SessionLimit` и UI; не сломать Classic/пресеты
JSON v1.
**Условие завершения:** интеграция конструктор→Feed бесконечна; конструктор→
Classic не планирует future; тесты обновлены.

---

## Этап 8 — Статистика, лимиты и сквозная приёмка

**Цель:** статистика не дублирует retry, отделяет FSRS/активность согласно
принятому ADR; сквозные сценарии всех режимов и лимитов проверены.

**Проблемы:** SM-006, AR-04, SS-05/SS-06, LM-11, BG-05…BG-07.

**Файлы (вероятно):**
- `lib/domain/statistics/statistics.dart` — `ReviewSample` с `isScheduled`
  (или `mode`), разделение метрик.
- `lib/data/statistics/drift_statistics_repository.dart` — читать
  `mode/scheduled_days`, фильтровать по контракту.
- `docs/decisions/ADR-019…`/`ADR-025…` — уточнение (не переписывать старые
  без пометки).
- `test/unit/domain/statistics_calculator_test.dart`,
  `test/unit/data/statistics/drift_statistics_repository_test.dart`,
  `test/integration/settings_statistics_flow_test.dart`.
- `test/integration/` — сквозные сценарии Classic/Feed/Study/limits.

**Тесты:**
- retention/weak topics не учитывают practice/test/retry (по решению);
- heatmap/activity — по решению, зафиксировано тестом;
- реальные FSRS-события учитываются;
- retry не дублирует;
- исторические `mode=feed` читаются/не падают;
- полный e2e: Classic constructor + limits + Test retry + Feed + Practice.

**Критерии приёмки:** ADR-решение реализовано; сквозные тесты зелёные;
`analyze` 0; полный прогон ≥ baseline; ручная/скриншотная проверка ключевых
экранов.
**Зависимости:** этапы 3, 4, 5, 7.
**Риски:** продуктовое решение (owner) о статистике; возможны изменения KPI;
не ломать существующие графики.
**Условие завершения:** SM-006 закрыт или явно переведён в ограничение с
ADR; e2e-матрица зелёная.

---

## 9. Опциональный этап 9 — малые фиксы и документация

Не обязателен для основной цели, но дешёвый:

- `MatchGame.build` — фильтр `!suspended` (SM-012) + unit-тест;
- решить/задокументировать undo на completion (SM-013);
- исправить комментарий порядка в `session_builder.dart:51`;
- обновить `review.dart` (конструктор не будет отдельным mode);
- обновить `KNOWN_LIMITATIONS` (L20/L40/L88) после этапов;
- guard-тесты на отсутствие `Scheduler`/`ReviewRepository` в Feed и на
  `scheduled_days`-контракт.

**Зависимости:** любые после основных; лучше после этапа 8.

---

## 10. Матрица зависимостей и порядок

```
1 Policy/ADR
   ├─> 2 Classic due contract
   │      └─> 5 Classic requeue/waiting
   ├─> 3 Daily limits
   │      └─> 4 Retry/Undo/results
   │             └─> 8 Statistics/e2e
   └─> 6 Feed infinite ──> 7 Constructor/feed pool ──> 8
```

- Этап 4 можно вести параллельно с 5 после 3 (разные файлы), но проще
  последовательно: общий pattern истории попыток.
- Этап 6 можно вести параллельно с 4/5; этап 7 требует 6 и 2.
- Этап 8 — после 3/4/5/7; статистика зависит от решения этапа 1.

## 11. Общие критерии готовности всей работы

1. `fvm flutter analyze --no-pub` — 0 issues.
2. `fvm flutter test --no-pub --exclude-tags golden,live` — все зелёные,
   число тестов ≥ baseline 4358+S (без учёта удалённых/переписанных).
3. Ни одного пути Classic → Scheduler для future `due`.
4. Ни одного пути retry → Scheduler.
5. Дневной лимит считается только по `scheduled_days IS NOT NULL`.
6. Feed: бесконечные циклы, reveal per visit, нет `review_logs`/FSRS/лимитов.
7. Study: undo восстанавливает ошибки/результаты; initial/retry разделены.
8. Classic: learning/relearning предъявляются повторно; waiting/auto/background
   работают; Undo LIFO на dynamic queue.
9. Статистика соответствует принятому ADR; retry не дублирует.
10. `journal/STATE.md`, ADR и `KNOWN_LIMITATIONS` обновлены; ни один старый
    дефект не замаскирован тестом.
