# IMPLEMENTATION_RM21 — финальный сквозной аудит TEZO

**Дата:** 2026-12-07, Europe/Moscow.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098` (`c00a46b`).
**Режим:** только чтение production-кода, тестов, ADR, SPEC и отчётов; запуск
существующих тестов/анализатора/сборок; проверка на тестовых копиях и эмуляторе.
Production-код, тесты, SQL, модели, UI, идентификаторы, иконки, `SPEC.md`, ADR и
пользовательские данные **не редактировались**. Коммитов, `git add`, push,
reset/clean/stash и массового checkout нет.

---

## 1. Исходный Git baseline

Baseline снят до любых действий; полный `git status --short`, `git diff --stat`,
`git diff --numstat`, staged, deleted и HEAD сохранены вне репозитория:
`%TEMP%\rm21_baseline_20261207_062213`.

| Параметр | Значение |
|---|---|
| Ветка | `main` |
| HEAD | `c00a46bfd1d04c0acf02c38fde4c18b153545098` (`c00a46b`) |
| `git status --short` | **1280** записей: **854 ` M`**, **1 ` D`**, **425 `??`**, 0 staged |
| `git diff --stat` | **855 files changed, 25 926 insertions(+), 10 303 deletions(-)** |
| Staged | 0 |
| Удалённый файл | ровно один: `android/app/src/main/kotlin/ru/example/cardflow/MainActivity.kt` (перенос в `ru/example/tezo/`) |
| Коммиты/push | нет |

Это совпадает с ориентиром задания (1280/854/1/425/0). Число записей не
уменьшалось и не «нормализовалось». Baseline отделён от действий RM-21; все
1279 ранее существовавших modified/untracked-записей (854 ` M` + 425 `??`)
сохранены; единственный `D` — перенос `MainActivity.kt`.

В конце аудита состояние **идентично baseline**: 1280 записей (854 ` M`, 1 ` D`,
425 `??`), 0 staged; `git diff --numstat` побайтово совпадает со снимком;
`git diff --cached` пуст; HEAD не менялся. Единственный `D` — тот же
`MainActivity.kt`. Подробнее — §22.

---

## 2. Точная формулировка RM-21 и её исходный контракт

### 2.1. Исходная задача (до ребрендинга)

`FINAL_REMEDIATION_PLAN.md:516`:

> **RM-21** — Пометки «исторический снимок» в `AUDIT_REPORT.md`/`TEST_MATRIX.md`;
> процессная пометка в STATE (D-15/D-21). **P3**.

Связанные findings документационного аудита:

- **D-15** (`DOCUMENTATION_CONSISTENCY.md:202-208`) — процессное расхождение:
  `docs/agent-prompt.md` требует коммит после каждого зелёного шага и
  обновление `STATE.md` после каждого шага; восемь этапов не коммитились,
  `STATE.md` обновлён частично; нельзя опираться на STATE как на полный журнал.
- **D-21** (`DOCUMENTATION_CONSISTENCY.md:229-235`) — `AUDIT_REPORT.md` и
  `TEST_MATRIX.md` содержат FAIL/GAP, уже закрытые SM-001…SM-013; это
  исторический снимок, но без пометки его можно прочитать как текущее
  состояние. Требуется одна строка «исторический снимок; статусы закрыты в
  IMPLEMENTATION_01…08» без перезаписи содержимого.

### 2.2. Исходные критерии приёмки

1. В `AUDIT_REPORT.md` и `TEST_MATRIX.md` есть явная пометка исторического
   снимка; содержимое не переписано.
2. В `journal/STATE.md` есть процессная пометка D-15/D-21.
3. Исторические отчёты не выдаются за текущее состояние.
4. Код, тесты, SPEC и ADR не меняются ради этой задачи.

### 2.3. Статус до ребрендинга

RM-21 **не начинался**: это прямо зафиксировано в
`IMPLEMENTATION_TEZO_REBRANDING.md:8` и `:608`; в `FINAL_REMEDIATION_PLAN.md`
нет отметки «ЗАКРЫТО» для RM-21. Ребрендинг выполнялся между RM-20 и RM-21.

### 2.4. Что дополнительно требуется этой задачей

Владелец расширил RM-21 до **финального сквозного аудита TEZO**: проверить
runtime, тесты, ADR/SPEC, пользовательские контракты, полноту ребрендинга,
сохранность данных, Windows/Android-сборки, доступный CI, полный offline suite
и analyzer, а затем выдать release-readiness verdict.

**Разделение:** исходный контракт RM-21 — документационный (D-15/D-21); новый
объём — аудит. Новый аудит **не подменяет** D-21 и не означает, что RM-21
закрыт. Оба критерия оцениваются ниже отдельно.

### 2.5. Итог по исходному контракту

**Не выполнен.** В `AUDIT_REPORT.md` и `TEST_MATRIX.md` нет пометки
«исторический снимок» (см. §18); в `STATE.md` нет процессной пометки D-15/D-21;
запись TEZO добавлена в конец `STATE.md` (`:7517-7555`), а не в начало, хотя
верхняя запись — RM-20 (`:1-35`). Это **Documentation**-находка F-21-02, а не
код. Поэтому RM-21 **не закрывается** даже при положительном release-вердикте.

---

## 3. Методика

1. Снят Git baseline и сохранён вне репозитория.
2. Прочитаны `AGENTS.md`, `SPEC.md`, `docs/agent-prompt.md`,
   `journal/STATE.md`, `journal/KNOWN_LIMITATIONS.md`,
   `FINAL_REMEDIATION_PLAN.md`, `FINAL_INTEGRATION_AUDIT.md`,
   `CROSS_MODE_CONTRACT_MATRIX.md`, `TEST_COVERAGE_REVIEW.md`,
   `BATCHING_AUDIT_RM12_RM16.md`, `IMPLEMENTATION_RM19_D1_D4.md`,
   `RM19_SPEC_ALIGNMENT_AUDIT.md`, `IMPLEMENTATION_RM20_D16_D19_COMMENTS.md`,
   `IMPLEMENTATION_TEZO_REBRANDING.md`, ADR-083, ADR-059, ADR-008/018/019/
   025/032/033/044/079/080/081/082 и отчёты SM/RM.
3. Проверены production-файлы и существующие тесты по каждому контракту.
4. Запущен полный offline suite **дважды** (до и после `flutter pub get`) и
   анализатор.
5. Построены release-сборки Windows и Android.
6. Android APK установлен и запущен на локальном эмуляторе API 37; проверены
   создание колоды, перезапуск и обновление `adb install -r`.
7. Исходник и master-иконка сверены SHA-256; проверены manifest, 35
   производных, платформенные ссылки, APK-иконки и иконка exe.
8. Данные проверены только чтением; для миграции использованы unit-тесты и
   копии. Один случайный smoke-запуск обычной сборки изменил физический
   заголовок SQLite; файл восстановлен байт-в-байт из копии, снятой до запуска
   (см. §11.4).
9. Никакие production-файлы, тесты, SQL, UI, иконки, SPEC, ADR и
   пользовательские данные не редактировались.

Ограничения методики: iOS/macOS/Linux не собирались (нет toolchain); полная
миграция на копии реального каталога в этой сессии не запускалась (проверены
9 unit-тестов и логическое равенство уже существующих old/new каталогов); CI
на текущем дереве не запускался (нет commit/push).

---

## 4. Проверка контрактов SM и RM

### 4.1. SM-001…SM-013

| Этап | Контракт | Статус | Подтверждение |
|---|---|---|---|
| SM-001 | Classic eligibility: новые и `due <= now`; future-due не входит | **закрыт** | `session_builder.dart:248-264`, `review_session_engine.dart:272-274`; `session_builder_test`, `review_session_engine_test`, integration/widget |
| SM-002 | Retry не вызывает Scheduler; пишет training | **закрыт** | `study_session_controller.dart:336-364`; `study_retry_undo_test`, flow |
| SM-003 | Дневные лимиты только по `scheduled_days IS NOT NULL` | **закрыт** | `drift_daily_usage_repository.dart:48-64`; `daily_usage_repository_test`, `daily_limits_flow_test` |
| SM-004/005 | `wrongCards`, раздельные `initialResult`/`retryPhaseResult`, Undo с фазой | **закрыт** | `study_session_controller.dart:223-290,398-420`; `study_retry_undo_test`, `study_results_phases_test` |
| SM-006 | Статистика: FSRS-события vs общая активность | **закрыт** | `statistics.dart:41-46,233-305`; statistics unit/Drift/integration/widget |
| SM-007 | Динамическая очередь Learning/Relearning, ожидание, снимки Undo | **закрыт** | `review_session_engine.dart` (repeats/waiting/undo); `review_session_learning_queue_test` |
| SM-008/009/010 | Бесконечная лента, Shuffle Bag, reveal по посещению, пул = N | **закрыт** | `shuffle_bag.dart`, `feed_session_engine.dart`; `feed_session_engine_test`, `feed_session_screen_test` |
| SM-011 | Политика `StudyMode` (`writesReviewLog`, `canWriteFsrs`) | **закрыт** | `study_mode.dart:50-61`; unit на все значения |
| SM-012 | Match eligibility (`suspended`), счётчик и поле | **закрыт** | `match_game.dart:25-30`, `deck_modes_sheet.dart:84`; `match_session_contract_test`, `deck_modes_match_suspended_test` |
| SM-013 | Undo после completion Classic/Practice | **закрыт** | `review_session_screen.dart:407-441,659-685`, `practice_session_screen.dart`; `session_undo_after_completion_flow_test` |

Все перечисленные контракты входят в полный прогон §16; отдельных падений нет.

### 4.2. RM-01…RM-20

| Этап | Контракт / решение | Статус | Подтверждение |
|---|---|---|---|
| RM-01 | suspended в счётчиках Study и дистракторах | **закрыт** | `studyEligibleCards` (`study_queue.dart:12-41`), фильтр в `DistractorGenerator`/TrueFalse; `deck_modes_study_suspended_test` |
| RM-02 | Time Budget после Undo из completion | **закрыт** | `_checkTimeBudget` после Undo (`review_session_screen.dart:407-441`), абсолютный `SessionTimeBudget`; widget-группа RM-02 |
| RM-03 | completion/конструктор 320×720@150, overflow | **закрыт** | `completion_adaptive_rm03_test`, `session_constructor_adaptive_rm03_test` |
| RM-04 | Синхронизация ADR/AGENTS/STATE/KNOWN | **закрыт** | аддендумы ADR; `IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md` |
| RM-05 | Раздельные результаты Study + phase-aware Undo | **закрыт** | `study_session_chrome.dart:536+`, `study_results_phases_test`; `IMPLEMENTATION_RM05…` |
| RM-06 | Гейт `revealed` в движках | **закрыт** | `review_session_engine.dart:315-319`, `practice_session_engine.dart:111-115` |
| RM-07 | `mounted` после `await rate` | **закрыт** | `review_session_screen.dart:384`, `practice_session_screen.dart:161`; guard `session_rate_dispose_test` |
| RM-08 | suspended в prebuilt Classic | **закрыт** | `review_session_engine.dart:272-274`; тесты 6 |
| RM-09 | Решение A: `1 new + N repeat` | **закрыто** | ADR-019 §10, AGENTS, TG-03 (`daily_limits_flow_test`) |
| RM-10 | Ошибка `_reloadGame` в Match | **закрыт** | `match_screen.dart:255+`, `match_session_contract_test` |
| RM-11 | `elapsed_ms` повторного шага | **закрыт** | `_presented`/`_shownAt`; `review_session_engine_test` |
| RM-12 | Решение A: Feed показывает buried; плановое — исключает | **закрыт** | `session_builder.dart:248-264`, `feed_session_engine.dart`; F10-1…F10-8 |
| RM-13 | Решение A: leech = rating 1, все mode, вся история, 8+; weak topics отдельно | **закрыт** | `drift_leech_repository.dart:29-34`, ARB `constructorStates*`; `leech_repository_test` 8/8 |
| RM-14 | Match: ValueNotifier, только плашка времени | **закрыт** | `match_screen.dart:86-160,718+`; `match_ticker_isolation_test` 4/4 |
| RM-15 | Feed: precache только текущей карточки; долгая лента | **закрыт** | `feed_card_view.dart:117-142`, `feed_precache_scope_test`; 125 циклов |
| RM-16 | Остаток TG | **закрыт с оговоркой** | TG-01…TG-18; TG-18 — только разные карточки; TG-14 — политика; см. §6 |
| RM-17/18 | Документы/ADR | **закрыто в RM-04** | аддендумы, AGENTS, KNOWN |
| RM-19A | D1–D4 в SPEC | **закрыт частично** | D1–D4 внесены; D5–D15 открыты; `RM19_SPEC_ALIGNMENT_AUDIT.md` §14 |
| RM-20 | Комментарии D-16…D-19 | **закрыт** | `IMPLEMENTATION_RM20_D16_D19_COMMENTS.md` |
| RM-21 | D-15/D-21 | **не выполнен** | §2.5, §18 |

RM-19 **целиком не закрыт**: D5–D15 остаются открытыми продуктовыми решениями,
это не дефекты кода (§5).

### 4.3. Сквозные режимы

| Область | Результат | Подтверждение |
|---|---|---|
| Classic: due/new, future-due, порядок, лимиты | **PASS** | builder/engine + `review_session_engine_test`, `review_queue_*` |
| Classic: prebuilt | **PASS** | повторная проверка `isDueForStudy`, suspended и buried в `start` |
| Classic: Learning/Relearning, ожидание | **PASS** | динамическая очередь, `refresh`, `_presentQueue`; тесты SM-007/RM-11 |
| Classic: Time Budget | **PASS** | абсолютный срок, Time Up, Undo остатка; RM-02 |
| Classic: Undo/completion | **PASS** | точная запись + снимок; RM-02/SM-013 |
| Study: initial/Retry, Scheduler 0 | **PASS** | `writesFsrs` фиксируется в раунде; counting scheduler |
| Study: результаты и Undo | **PASS** | два блока, `undoPhase`, LIFO; RM-05 |
| Practice: без FSRS, reveal, Undo, лимиты | **PASS** | `practice_session_engine.dart`, Drift-тесты |
| Feed: оба входа, buried, suspended | **PASS** | `feed_session_engine.dart`, `session_builder.dart`; F10 |
| Feed: Shuffle Bag, циклы, reveal по посещению | **PASS** | `shuffle_bag.dart`, `feed_session_engine_test` |
| Feed: warm-up, interleave, Time Budget | **PASS** | builder/engine/screen; 125 циклов |
| Feed: нет FSRS, precache текущей | **PASS** | integration; `feed_precache_scope_test` |
| Match: suspended, пары, таймер, ValueNotifier | **PASS** | `match_game.dart`, `match_screen.dart`; RM-14 |
| Match: рекорд, restart, ошибка | **PASS** | `saveIfBetter`, `_reloadGame`; RM-10 |
| Match: 320×720 / 1536×1152 | **PASS** | `match_adaptive_test` |
| Конструктор/navigation/TextScaler/overflow | **PASS** | `session_constructor_*`, adaptive-тесты |
| Completion/статистика/лимиты/weak topics/leech | **PASS** | integration + Drift; RM-09/13 |
| Одновременная оценка **одной** карточки | **не определена** | TG-18; закреплена только запись двух сессий по разным карточкам |

Попутных дефектов в контрактах SM/RM не обнаружено. Новые findings ниже
касаются ребрендинга, сборки, миграции и документации, а не этих контрактов.

---

## 5. Проверка продуктовых решений

### 5.1. D1–D4 (утверждены 2026-12-07)

| Решение | Что проверено | Статус |
|---|---|---|
| D1 | SPEC 0.1/0.2/A6.3/A7.1: ровно 8 пунктов; классификация 3 режима + 4 типа тренировки + 1 инструмент; формулировка «восемь режимов» не используется | **подтверждено** |
| D2 | SPEC A7.3: бесконечный `PageView.builder` без `itemCount`, Shuffle Bag, циклы, reveal по посещению, warm-up только цикл 0, interleave каждый цикл, Time Budget, нет FSRS, buried разрешён, suspended исключён | **подтверждено** |
| D3 | SPEC A7.21: Practice — все карточки кроме suspended, `createdAt`/`id`, `mode=practice`, NULL-поля, нет Scheduler/лимитов, Undo completion | **подтверждено** |
| D4 | SPEC A7.5/A7.7/A7.22: Study-режимы в MVP, initial/retry, FSRS только new/due, раздельные результаты, Undo с фазой, Match 6 пар | **подтверждено** |

D1–D4 отражены в SPEC, коде и тестах; `eight independent modes` нигде не
утверждается. Это закрывает документационную часть RM-19A, но **не RM-19
целиком**.

### 5.2. D5–D15 — открытые продуктовые решения

| № | Тема | Статус | Где SPEC ещё расходится |
|---|---|---|---|
| D5 | Настройки колоды (per-deck FSRS/лимиты) | **открыто** | A6.3 «Шестерёнка → параметры FSRS, лимиты»; A6.6 — только глобальные |
| D6 | Приостановка, «Отложить», «Флаг» | **открыто** | A6.3 свайп «приостановить»; A7.2 «Отложить»/«Флаг»; UI записи нет |
| D7 | Провайдеры и локальные LLM | **открыто** | A1.2 «только OpenAI/Gemini/Anthropic, никаких локальных LLM»; код — 9 пресетов + Ollama (ADR-020) |
| D8 | Прогноз интервалов и подписи оценок | **открыто** | A7.2 «Сложно», прогноз над кнопкой; UI — «Затрудняюсь», без прогноза (ADR-045) |
| D9 | Навигация и главный экран | **открыто** | A2 NavigationBar/Rail; UI — боковая панель/Drawer (ADR-038/077/078) |
| D10 | Дизайн-система A4 | **открыто** | A4 M3E-формы/морфинг; UI — токены «кобальт на графите» (ADR-045) |
| D11 | Пиявки: фильтр и действия | **открыто** | 0.1/0.2/A7.17 называют пиявки post-MVP, A6.7 — фильтр в MVP; действия отсутствуют |
| D12 | Форма технических контрактов A8 | **открыто** | A8.1 `gen-ru-v2` и схема v1; production — `gen-ru-v13`/схема v9 (docs) |
| D13 | Стрик и геймификация | **открыто** | 0.1 «только счётчик»; A10 burst-анимация/`mediumImpact` |
| D14 | Статистика по колоде в меню | **открыто** | A6.2 long-press «Статистика»; UI — только глобальная статистика |
| D15 | Редактирование карточки из сессии | **открыто** | A7.2 inline-«Изменить»; UI — редактирование из колоды |

Это **продуктовые вопросы**, а не дефекты кода. D5–D15 не утверждены и не
должны закрываться агентом; `SPEC.md` правит только владелец (SPEC §0.3,
`docs/agent-prompt.md:44`). D1–D4 внесены; остальные положения SPEC сохранены
намеренно.

### 5.3. RM-09 / RM-12 / RM-13

- **RM-09, решение A:** первая FSRS-оценка новой карточки = `1 new`, каждое
  последующее Learning/Relearning-событие = `1 repeat`; три оценки =
  `1 new + 2 repeat`. SQL `scheduled_days IS NOT NULL`; TG-03 зелёный.
- **RM-12, решение A:** Feed показывает `buried` в обеих точках входа; ReviewQueue,
  Study и план Classic исключают; prebuilt Classic сохраняет defense RM-08;
  suspended — отдельное ограничение.
- **RM-13, решение A:** `rating = 1`, все режимы, вся история, выбранные колоды,
  порог 8, Undo; UI — «Карточки с частыми ошибками»; weak topics — отдельная
  FSRS-метрика.

---

## 6. Полнота RM-16 и TG

| TG | Статус | Чем закрыт |
|---|---|---|
| TG-01 | **закрыт** | RM-01: счётчики/дистракторы/альтернативы |
| TG-02 | **закрыт** | RM-02: бюджет + Undo |
| TG-03 | **закрыт** | RM-09: `1 new + N repeat` |
| TG-04 | **закрыт** | RM-08: prebuilt + suspended |
| TG-05 | **закрыт** | RM-07: dispose во время записи |
| TG-06 | **закрыт** | RM-10: ошибка `_reloadGame` |
| TG-07 | **закрыт (Feed-часть)** | RM-15: 125 циклов, reveal, память |
| TG-08 | **закрыт** | RM-16: единый cross-mode flow на Drift |
| TG-09 | **закрыт** | RM-16: Undo→статистика на Drift |
| TG-10 | **закрыт** | RM-14 (Match) + RM-16 (completion/Feed/Study 1536×1152) |
| TG-11 | **закрыт** | RM-14 (Match) + RM-16 (320×720) |
| TG-12 | **закрыт** | RM-03: completion 320×720@150 + Undo |
| TG-13 | **закрыт** | RM-03: конструктор 320@130/150 |
| TG-14 | **закрыт как политика** | L6/ADR-045: golden нет; CI `--exclude-tags golden,live` |
| TG-15 | **закрыт** | RM-11: `elapsed_ms` повтора |
| TG-16 | **закрыт** | RM-08 + SM-001; buried — RM-12 |
| TG-17 | **закрыт (Feed-часть)** | RM-15: измерение + инвариант |
| TG-18 | **закрыт с оговоркой** | две сессии по разным карточкам; одновременная оценка одной карточки продуктово не определена |

**Оговорка TG-18 не удалена и не переформулирована как полное покрытие.**
«Все TG проверены» означает: TG-01…TG-18 имеют статус, но TG-18 закрыт только
для разных карточек, TG-14 — как политика, а TG-07/TG-17 — в Feed-части.
Полный offline suite подтверждает перечисленные тесты (§16).

---

## 7. TEZO branding: пользовательские точки

| Точка | Фактическое значение | Проверка |
|---|---|---|
| ARB `appTitle` | **TEZO** | `app_ru.arb:3`; `branding_test` |
| ARB welcome/empty/archive/settings | **TEZO** | `appTitle` + 4 строки; `CardFlow` в ARB — **0** |
| Android launcher label | **TEZO** | manifest `android:label="TEZO"`; `aapt` APK |
| Windows title bar | **TEZO** | `windows/runner/main.cpp:30`; реальный `MainWindowTitle=TEZO` |
| Windows VERSIONINFO | **TEZO / tezo** | exe: ProductName TEZO, FileDescription TEZO, InternalName tezo, OriginalFilename tezo.exe |
| macOS PRODUCT_NAME / menu / window | **TEZO** | `AppInfo.xcconfig:9`, `MainMenu.xib:25,27,29,43,61,333` |
| iOS display/name | **TEZO** | `Info.plist` CFBundleDisplayName/CFBundleName |
| Linux title | **TEZO** | `linux/runner/my_application.cc:48,52` |
| About / sidebar | **TEZO** | `l10n.appTitle`; литералов нет |
| README, AGENTS, process docs | **TEZO** | `README.md:1`, AGENTS header, `docs/agent-prompt.md:1` |
| Splash | без названия | Android `launch_background.xml` — белый фон; iOS LaunchScreen без текста |
| Deep links / notifications / installer | не настроены | в проекте нет |
| GitHub URL | `.../cardflow` | намеренно сохранён (реальный remote, ADR-083) |

Активный пользовательский брендинг — TEZO. Старый `CardFlow` в runtime UI и
платформенных заголовках не найден.

---

## 8. Полный поиск старого названия

Поиск выполнен по вариантам `CardFlow`, `cardflow`, `CARDFLOW`, `Card Flow`,
`card-flow`, `card_flow` (регистронезависимо) по активным путям:
`lib`, `test`, `integration_test`, `tool`, `assets`, `android`, `ios`, `macos`,
`windows`, `linux`, `docs`, `branding`, `.github`, `pubspec*`, `README.md`,
`AGENTS.md`, `analysis_options.yaml`, `l10n.yaml`, `.metadata`, `.fvmrc`.

| Категория | Объём | Решение |
|---|---|---|
| Активный пользовательский branding | **0** | в ARB/заголовках/About нет |
| Совместимость данных/storage | ~35 строк | Android `applicationId`, iOS/macOS bundle id, Linux `APPLICATION_ID`, `cardflow/` + `cardflow.sqlite`, `cardflow.api_key.*` — **сохранены намеренно** (ADR-083) |
| Legacy-архив | `CardFlow` как принимаемое `meta.app` | импорт старых ZIP; новый экспорт — TEZO |
| Platform identifiers | см. выше | сохранены; смена потеряла бы данные/обновление |
| Сторонние URL/ID | GitHub remote, User-Agent URL | реальный remote; не бренд |
| Тестовые фикстуры/временные каталоги | `cardflow_*`, `cardflow-*` в тестах | не пользовательские; допустимо |
| Исторические отчёты/журналы/старые ADR | `journal/**`, `Redesign/**`, `review_*`, `audit/**`, `tool/redesign27/full_test.log` | исторический факт; не активный бренд |
| `SPEC.md` | **2 строки** (`:1`, `:63`) | **активный источник правды всё ещё CardFlow**; L298, правит только владелец |
| Необъяснённые остатки | `test/unit/domain/settings/app_settings_write_error_test.dart:50` (старый путь в фикстуре), `integration_test/session_smoke_windows_test.dart:55` (префикс temp), `build/release-*` (старые бандлы) | не пользовательские; см. F-21-04/F-21-10 |

Машинный скан активных путей дал 69 текстовых файлов / 157 строк после
исключения гигантского исторического лога; 4369 совпадений в
`tool/redesign27/full_test.log` — исторический лог, не код. Ни одна
пользовательская строка не показывает `CardFlow`.

**Вывод:** runtime/платформенный брендинг полон; единственный активный
документ с прежним именем — `SPEC.md` (owner-only, L298). Linux icon —
отдельная неполнота (F-21-06).

---

## 9. Master icon и платформенные ресурсы

### 9.1. Исходник

| Проверка | Результат |
|---|---|
| `C:\Users\piotr\OneDrive\Desktop\CardFlow\Иконка.png` существует | да |
| Размер / mtime | 4 030 921 Б / 2026-12-01 00:01:39 |
| SHA-256 | `77278406BA2E698E7B11969379E3DD70CF4810020C138A746CB747D65E49A906` |
| `branding/tezo_icon_master.png` | 4 030 921 Б; SHA-256 **тот же** |
| Побайтовое сравнение | 0 отличий |
| Оригинал изменён | **нет** (mtime и hash совпадают с отчётом) |

### 9.2. Производные и manifest

`branding/icon_manifest.json`: 35 outputs; проверены existence, bytes, SHA-256,
PNG size/mode; **0 ошибок**. Master — 2880×2880 RGB без alpha. ICO:
16/24/32/48/64/128/256, 7 кадров. Повреждённых PNG/ICO нет.

| Платформа | Ресурсы | Проверка |
|---|---|---|
| Android legacy | 5 `mipmap-*/ic_launcher.png` 48–192 | manifest/hash/size; APK pixel-diff **0.0** |
| Android adaptive | 5 `ic_launcher_foreground.png` 108–432 + XML | фон `#3E55FC`; APK pixel-diff **0.0** |
| Android launcher ref | `@mipmap/ic_launcher`; adaptive `res/BW.xml` | `aapt` APK |
| iOS | 15 PNG 20…1024; `Contents.json`; `ASSETCATALOG_COMPILER_APPICON_NAME=AppIcon` | size/mode/hash; 1024 без alpha |
| macOS | 7 PNG 16…1024; `Contents.json`; AppIcon build setting | size/mode/hash |
| Windows | `app_icon.ico`; `Runner.rc:55` `IDI_APP_ICON` | ICO 7 размеров; exe icon 48×48 = ICO 48 (mean diff **0.0**) |
| Linux | **icon resource отсутствует** | `linux/` не содержит icon; `my_application.cc` задаёт только title — F-21-06 |

Старые активные launcher-иконки не используются: в Android res только 10
сгенерированных PNG + XML; iOS/macOS AppIcon set — новые; Windows ICO — новый.
Старые `build/release-*` бандлы содержат `cardflow.exe` (артефакты прошлых
сборок, не источник; см. F-21-10).

---

## 10. Android: package / namespace / activity

Фактическая конфигурация:

- `applicationId = "ru.example.cardflow"` (`android/app/build.gradle.kts:23`) —
  **сохранён намеренно** для установки и каталога данных Android;
- `namespace = "ru.example.tezo"` (`:11`);
- `MainActivity.kt` — `package ru.example.tezo`;
- manifest `android:name=".MainActivity"` → `ru.example.tezo.MainActivity`;
- `android:label="TEZO"`; `android:icon="@mipmap/ic_launcher"`.

Проверено на **реальном release APK** (нормальная сборка после `pub get`):

```
package: name='ru.example.cardflow' versionCode='10' versionName='1.0.9'
application-label:'TEZO'
launchable-activity: name='ru.example.tezo.MainActivity'
application-icon-*: res/BW.xml
native-code: 'arm64-v8a' 'armeabi-v7a' 'x86_64'
```

На эмуляторе API 37 (`sdk_gphone64_x86_64`, Android 17):

- `adb install -r` → **Success**;
- `am start -W -n ru.example.cardflow/ru.example.tezo.MainActivity` → **Status: ok**;
- `topResumedActivity` — `ru.example.cardflow/ru.example.tezo.MainActivity`;
- создана колода `RM21`; после `force-stop` + повторного запуска — **на месте**;
- после `adb install -r` (обновление поверх) — **на месте**.

Комбинация `applicationId` + `namespace` + activity **валидна** для текущего
Gradle/Android toolchain; launcher открывает `MainActivity`; обновление поверх
сохраняет данные. Менять `applicationId` без миграционного сценария нельзя.
Оговорка: APK, собранный с `--no-pub`, падал до этого (F-21-01); проверка выше
относится к нормальной сборке с `pub get`.

---

## 11. Windows: миграция и совместимость данных

### 11.1. Механизм `app_data_directory.dart`

`resolveAppSupportDirectory` (`lib/data/db/app_data_directory.dart`):

1. не-Windows — no-op (`:73-76`);
2. нет `APPDATA` — no-op (`:78-81`);
3. в новом каталоге уже есть `cardflow.sqlite` — идемпотентный выход (`:93-96`);
4. нет старой БД — чистая установка (`:101-106`);
5. старый каталог `%APPDATA%\ru.example\cardflow\cardflow` копируется в staging
   `%APPDATA%\ru.example\TEZO\cardflow.migrating-<ms>` (`:108-135`);
6. SHA-256 **файла БД** source vs staging (`:140-145`);
7. `staging.rename(newData)` (`:146`);
8. старый каталог **не удаляется**;
9. при любом сбое — удаление staging и `supportDirectory = legacySupport`
   (`:151-158`); приложение продолжает на старом каталоге;
10. stale staging удаляется только по префиксу `cardflow.migrating-`
    (`:163-174`);
11. непустой новый каталог без БД не перезаписывается (`:113-124`).

Маркер — **наличие нового `cardflow.sqlite`**. Отдельного marker-файла нет.
Миграция однократная для нового каталога; повторный запуск не копирует.
Старый каталог остаётся резервом. **Синхронизации двух баз нет.**

### 11.2. Unit-тесты

`test/unit/data/db/app_data_directory_test.dart` — 9 тестов: успешная миграция,
идемпотентность, чистая установка, прерванная миграция/staging, пустой целевой
каталог, сбой копирования, несовпадение SHA-256, не-Windows, непустой чужой
каталог. Все входят в полный прогон §16.

### 11.3. Фактические данные (read-only)

Проверены существующие каталоги (не запуская миграцию на реальной базе):

| Показатель | Старый CardFlow | Новый TEZO |
|---|---|---|
| `decks` | 23 | 23 |
| `cards` | 674 | 674 |
| `review_logs` | 479 | 479 |
| `media` | 279 | 279 |
| `schemaVersion` | 4 | 4 |
| `PRAGMA integrity_check` | ok | ok |
| Файлов в data-каталоге | 236 | 236 |
| Суммарный размер | 21 240 220 Б | 21 240 220 Б |
| SHA-256 всех таблиц (ordered) | — | **совпадает с old для всех 19 таблиц** |
| Медиа/прочие файлы | — | **байт-в-байт совпадают**, кроме `cardflow.sqlite` |

`cardflow.sqlite` имеет другой физический SHA-256 из-за checkpoint/WAL при
открытии, но **логическое содержимое всех 19 таблиц идентично**. Это
подтверждает перенос decks/cards/review_logs/media/settings.

### 11.4. Инцидент при проверке обычного каталога (раскрытие)

Для проверки запуска из обычного каталога был выполнен короткий smoke-запуск
собранного `tezo.exe` из `%TEMP%`. SQLite перезаписал физический заголовок БД
(checkpoint): SHA-256 нового файла сменился с `EC683D…` на `10CB44…`, при этом
**логическое содержимое осталось идентичным** старой базе. Файл был немедленно
восстановлен байт-в-байт из копии, снятой **до** запуска
(`%TEMP%\rm21_lowtest_db.sqlite`), SHA-256 снова
`EC683DE220D19CF1269385F8AA442DE5703AFF1812E61EB3AE551740ECB552CE`,
mtime `2026-12-07 02:41:40`. Миграция на реальном каталоге не запускалась;
данные не потеряны. Этот факт фиксируется, чтобы не скрывать изменение
физического файла.

### 11.5. Ключевой открытый вопрос: старая программа после миграции

- Миграция **однократная**; marker — новый `cardflow.sqlite`.
- Если пользователь после первого запуска TEZO продолжит работать в старом
  CardFlow, его новые записи останутся в `%APPDATA%\ru.example\cardflow`.
- TEZO при следующем запуске откроет **новый** каталог и этих записей не
  увидит; синхронизации нет. Старые данные не удалены, но расходятся.
- Понятного способа восстановления/слияния в UI нет; старый каталог — только
  ручной резерв для технического пользователя.
- Если затем удалить старый каталог, изменения, сделанные в нём после
  миграции, будут потеряны.

Это **сознательная copy-only миграция с переходом на TEZO**, но ограничение
должно быть явно в `KNOWN_LIMITATIONS.md`/ADR-083 и, желательно, показано
пользователю один раз. Синхронизацию двух баз без отдельного ADR не вводить.

### 11.6. Риск конкурентного копирования

`_copyDirectory` (`:197-207`) копирует файлы последовательно; SHA-256
проверяет только основной файл БД (`:140-145`), не `-wal`/`-shm`. Если старый
CardFlow пишет **во время** копирования, возможна несогласованная пара
DB/WAL. Это не подтверждено экспериментом (старое приложение не запускалось
параллельно), но является архитектурным риском. Рекомендация: checkpoint/закрытие
старой БД, либо SQLite backup API, либо явная блокировка/предупреждение;
проверить тестом с WAL. Без этого нельзя утверждать полную безопасность
миграции при работающем старом приложении.

---

## 12. ADR-059 / PathAccessException

### 12.1. Первопричина

`getApplicationSupportDirectory()` (path_provider_windows) строит путь из
VERSIONINFO: `%APPDATA%\ru.example\TEZO`. Если каталог **ещё не существует**, а
процесс запущен с **Low integrity** (exe унаследовал Low-метку каталога
проекта), создание каталога в `%APPDATA%` запрещено; возникает
`FileSystemException`/`PathAccessException`. Это ровно сценарий ADR-059
(L244): Low-метка каталога проекта, а не обычная установка.

Проверено:

- `icacls` каталога проекта и `tezo.exe` показывает Low mandatory label;
- процесс `tezo.exe` из каталога проекта имеет токен `S-1-16-4096` (Low);
- при существующем `%APPDATA%\ru.example\TEZO` Low-процесс **успешно
  открывает** библиотеку (чтение разрешено), без PathAccessException;
- сборка, запущенная из `%TEMP%` (Medium), открывает окно TEZO.

### 12.2. Ответы на вопросы задания

1. **Ожидаемое ограничение ADR-059 или регресс?** Ожидаемое ограничение
   окружения (Low integrity/права), не регресс ребрендинга. Причина —
   комбинация Low-метки и отсутствующего целевого каталога.
2. **Затрагивает ли обычную установку?** Нет: установка/распаковка в
   Downloads/Desktop обычно Medium; обычный пользователь не запускает exe из
   Low-помеченного каталога проекта.
3. **Может ли возникнуть из Downloads/Desktop?** Только если каталог/exe
   унаследовал Low integrity или ACL запрещает запись в `%APPDATA%`; это не
   штатный сценарий, но возможно при специфической политике.
4. **Есть ли fallback?** Нет автоматического переноса данных; `main.dart`
   ловит ошибку и показывает `StartupErrorApp(accessDenied: true)`
   (`lib/main.dart:55-64`); данные не переносятся (ADR-005).
5. **Должно ли быть предупреждение?** Оно есть, но общее:
   `databaseOpenAccessHint` (`app_ru.arb:338`) говорит «проверьте права и
   запустите ещё раз», а не «скопируйте приложение в другую папку».
   `storageReadOnlyNotice` (`:346`) содержит правильный совет, но при
   PathAccessException до него не доходит. Рекомендация — добавить тот же
   совет в access-hint (F-21-07, Minor).

### 12.3. Наблюдение read-only

В Low-запуске из каталога проекта при существующем каталоге данных окно TEZO
открылось и показало библиотеку; снекбар `storageReadOnlyNotice` на кадрах
1/5/12 с **не появился**. Это может означать либо `storageReadOnly=false`
(ложноотрицательная проба), либо потерю контекста `ScaffoldMessenger` в
первом post-frame. Статус `storageReadOnly` без инструментирования не
подтверждён; поэтому это **наблюдение, требующее отдельной проверки**, а не
закрытый дефект. Если проба действительно не срабатывает, пользователь узнает
о read-only только при первой записи — это усиливает F-21-07. Widget-тест
`app_storage_readonly_test` зелёный, но он не воспроизводит реальный Low-процесс.

---

## 13. Windows release build

Команда:

```sh
fvm flutter build windows --release --no-pub
```

Результат: **успешно**, 44,5 с; `build\windows\x64\runner\Release\tezo.exe`
(121 856 Б). `cardflow.exe` в текущем Release-каталоге отсутствует. VERSIONINFO:

```
ProductName      : TEZO
FileDescription  : TEZO
InternalName     : tezo
OriginalFilename : tezo.exe
CompanyName      : ru.example
FileVersion      : 1.0.9+10
```

Иконка exe: 48×48, попиксельно равна кадру 48×48 `app_icon.ico`
(mean diff 0.0). Заголовок окна `MainWindowTitle = TEZO`. Запуск из обычного
каталога `%TEMP%` — окно TEZO; запуск из каталога проекта (Low) при
существующем каталоге данных — тоже окно TEZO (см. §12). Статус:
**build succeeded; launch verified**.

Оговорка: exe не перелинковывался (исходники runner не менялись), но
`data/app.so` и ассеты соответствуют текущему дереву (сборка 06:32; исходники
`lib` — 02:24/02:34). Это инкрементальная сборка, а не чистый rebuild; для
release-артефакта нужен чистый rebuild после коммита (см. §23).

---

## 14. Android release APK

### 14.1. Первый артефакт (как в отчёте TEZO)

```sh
fvm flutter build apk --release --no-pub
```

Сборка: **успешно**, 29,6 с; APK 109 463 115 Б. Установка на эмулятор API 37:
`Success`. Запуск: `Status: ok`, но процесс падает:

```
F libc: Fatal signal 11 (SIGSEGV), code 1 (SEGV_MAPERR)
Abort message: 'JNI is not initialized. Are you trying to invoke a Java API
from Dart code too early, before 'main()' (such as during Dart plugin class
registration)?'
#00 libdartjni.so FindClassUnchecked
```

`dumpsys activity exit-info`: `reason=5 (APP CRASH(NATIVE))`, `status=11`.
Проверка dex: класс `io.flutter.plugins.GeneratedPluginRegistrant` **отсутствует**
(801 класс, только строка для reflection); `android/app/src/main/java/io/flutter/
plugins/` пуст. Причина: `--no-pub` не сгенерировал `GeneratedPluginRegistrant.java`
после того, как он был удалён; JNI-плагин `jni` не зарегистрирован, `JniPlugin`
не инициализирован, `path_provider_android` падает при первом обращении.

Это **подтверждённый Critical-дефект артефакта**: ранее заявленный APK не
запускался. Он не является дефектом Kotlin/Flutter-кода: при нормальной сборке
всё работает.

### 14.2. Нормальная сборка

```sh
fvm flutter pub get          # regenerated GeneratedPluginRegistrant.java (59 lines)
fvm flutter build apk --release
```

Сборка: **успешно**, 79,8 с; APK 109 512 267 Б. В dex есть
`GeneratedPluginRegistrant`, `JniPlugin`; в registrant — `JniPlugin` и
`JniFlutterPlugin`. Установка/запуск:

- `aapt`: `package=ru.example.cardflow`, `application-label='TEZO'`,
  `launchable-activity=ru.example.tezo.MainActivity`;
- `adb install -r` → Success; `am start -W` → Status: ok;
- `topResumedActivity` — экран TEZO; создана колода `RM21`;
- `force-stop` + запуск → колода на месте;
- `adb install -r` (обновление) + запуск → колода на месте.

**Вывод:** release APK запускается и сохраняет данные при нормальной сборке;
`--no-pub` путь — release blocker (F-21-01). CI workflow делает `flutter pub get`
до сборки (`ci.yml:187-196`), поэтому CI-артефакт должен быть корректен, но
локальная процедура агента (`AGENTS.md:580`) — нет.

---

## 15. iOS / macOS / Linux CI

`.github/workflows/ci.yml` содержит:

- `quality` (format+analyze, ubuntu);
- `test` × ubuntu/windows/macos;
- `build-desktop`: linux, windows, macos;
- `build-mobile`: Android APK, iOS `--release --no-codesign`;
- `workflow_dispatch` (ручной запуск);
- Linux deps `libgtk-3-dev`, `liblzma-dev`, `ninja-build`, `libsecret-1-dev`.

Фактический статус:

| Платформа | Статус | Причина |
|---|---|---|
| iOS | **not run because current working tree is not available to remote CI** | нет Xcode/macOS; `workflow_dispatch` на remote взял бы HEAD `c00a46b`, а не текущее дерево; commit/push нет |
| macOS | **not run because current working tree is not available to remote CI** | то же; конфигурация/иконки проверены структурно |
| Linux | **not run because current working tree is not available to remote CI** | нет Linux/GTK toolchain; title/APPLICATION_ID проверены структурно; icon resource отсутствует |

Структурно проверены: iOS Info.plist/AppIcon/ASSETCATALOG; macOS
AppInfo.xcconfig/MainMenu/AppIcon/PRODUCT_NAME; Linux CMake/APPLICATION_ID/title.
Это **не** заменяет успешную сборку. Для реального CI нужен commit/push текущего
дерева — отдельное разрешение владельца; remote CI на старом `c00a46b` не
запускался и его результат не выдаётся за проверку TEZO.

---

## 16. Full offline test

Команда (дважды — до и после `pub get`, на одном и том же коде):

```sh
fvm flutter test --no-pub --exclude-tags golden,live
```

| Прогон | Результат | Exit |
|---|---|---|
| Первый (baseline дерева) | **4890 passed, 1 skipped, 0 failed** | 0 |
| После `flutter pub get` (проверка генерации l10n) | **4890 passed, 1 skipped, 0 failed** | 0 |

Время ~4:53. Golden/live исключены штатными тегами. Во время прогонов
`lib/`, `test/` и `integration_test/` не менялись.

Целевые регрессии присутствуют и входят в прогон:
`daily_limits_flow_test` (TG-03), `leech_repository_test` (8/8),
`match_ticker_isolation_test` (4/4), `match_adaptive_test`,
Feed long-session (125 циклов) + `feed_precache_scope_test`,
`review_session_engine_test`, `cross_mode_contract_flow_test`,
`study_undo_statistics_flow_test`, `concurrent_sessions_flow_test`,
`app_data_directory_test` (9), `database_writable_probe_test`.
Ослабления/удаления тестов нет.

Дополнительно:

```sh
fvm dart format --output=none --set-exit-if-changed lib test integration_test tool
```

**1075 files, 0 changed, exit 0.**

---

## 17. Analyzer

```sh
fvm flutter analyze --no-pub
```

Результат: **No issues found!** (0 issues), **exit 0**, 9,2 с. Строка
`Analyzing CardFlow...` — имя каталога проекта, не бренд приложения.

---

## 18. Документационная согласованность

### 18.1. Что согласовано

- `AGENTS.md` — шапка TEZO, режимы, лимиты, Feed/Practice, ADR-083;
  исторические `cardflow.exe`/CI-ссылки помечены как факт до ребрендинга.
- `README.md` — TEZO.
- `docs/agent-prompt.md` — TEZO + примечание ребрендинга.
- `SPEC.md` — D1–D4 внесены; A6.3/A6.4/A7.1/A7.3/A7.5/A7.7/A7.19–A7.22/
  B2/B3 согласованы с D1–D4; D5–D15 сохранены намеренно.
- ADR-083 — миграция/branding описаны; ADR-008/018/019/025/032/033/044/079/
  080/081/082 — аддендумы RM-04/RM-05/RM-09/RM-12/RM-13/RM-14 присутствуют.
- `KNOWN_LIMITATIONS.md` — L295–L299 (iOS/macOS/Linux, SPEC, исторические
  документы); L297 о миграции; L298 о SPEC; L299 об истории.
- `FINAL_REMEDIATION_PLAN.md` — RM-01…RM-20 статусы; RM-16 TG-18 caveat;
  RM-19 D1–D4/D5–D15; RM-20; RM-21 не закрыт.
- `TEST_COVERAGE_REVIEW.md` — §7 обновления RM-12/RM-14/RM-15/RM-16; TG-18
  оговорка.
- `IMPLEMENTATION_TEZO_REBRANDING.md` — подробный отчёт; ограничения §19.

### 18.2. Расхождения

1. **SPEC.md всё ещё CardFlow** (`:1`, `:63`): активный источник правды
   содержит прежнее имя; L298 это фиксирует, но брендинг нельзя назвать
   полностью завершённым без правки владельца. **F-21-04**.
2. **D5–D15 открыты**: A6.3 «шестерёнка»/приостановка, A6.2 «Статистика»,
   A7.2 прогноз/подписи/«Отложить»/«Флаг»/inline-edit, A1.2 «никаких локальных
   LLM», A2 NavigationBar/Rail, A4 M3E-формы, A7.17 пиявки post-MVP, A8.1
   `gen-ru-v2`, A10 burst. Это продуктовые вопросы, не дефекты кода.
3. **CROSS_MODE_CONTRACT_MATRIX устарел**: §4 всё ещё говорит, что prebuilt
   Classic не фильтрует suspended, а счётчики/дистракторы Study не фильтруют
   (строки 133, 140–141); §6 описывает F-02 как действующий (187–190); §5
   говорит, что Feed исключает buried (164) — после RM-12 это неверно.
   Документ датирован 2026-12-06, но не помечен как исторический. **F-21-03**.
4. **AUDIT_REPORT.md / TEST_MATRIX.md без пометки исторического снимка**:
   D-21 не выполнен. **F-21-02**.
5. **STATE.md**: запись TEZO — в конце (`:7517-7555`), верхняя — RM-20
   (`:1-35`); процессная пометка D-15/D-21 отсутствует. **F-21-02/F-21-09**.
6. `KNOWN_LIMITATIONS.md` не содержит Android `--no-pub`/startup-crash и
   divergence старого каталога после миграции; TEZO report §16 содержит
   оговорку, но постоянный документ — нет. **F-21-01/F-21-05**.
7. `IMPLEMENTATION_TEZO_REBRANDING.md:312-326` не упоминает Linux icon
   resource; фактически его нет. **F-21-06**.

Исторические отчёты с CardFlow не переписывались; это правильно.

---

## 19. Новые findings

### F-21-01 — Android `--no-pub` release APK не запускается (Critical, release engineering)

1. **ID:** F-21-01.
2. **Описание:** `fvm flutter build apk --release --no-pub` создаёт APK без
   `GeneratedPluginRegistrant`; при запуске JNI не инициализирован, процесс
   падает SIGSEGV. Нормальная сборка (`pub get` + build) работает.
3. **Воспроизведение:**
   - удалить/не иметь `android/app/src/main/java/io/flutter/plugins/
     GeneratedPluginRegistrant.java`; выполнить `fvm flutter build apk
     --release --no-pub`; `adb install -r`; `am start -W`; через ~1 с процесс
     исчезает, `dumpsys activity exit-info` → APP CRASH(NATIVE);
   - `logcat -b crash`: `Abort message: 'JNI is not initialized...'`,
     `libdartjni.so FindClassUnchecked`;
   - `dexdump`: нет класса `GeneratedPluginRegistrant`;
   - затем `fvm flutter pub get` → файл 2550 Б с `JniPlugin`/`JniFlutterPlugin`;
     `fvm flutter build apk --release` → установка/запуск/колода/обновление
     работают.
4. **Production-файлы/строки:** `android/app/build.gradle.kts:1-50`
   (нет preflight/guard); `.gitignore:7` (файл генерируемый и игнорируемый);
   `AGENTS.md:580` (агентские прогоны с `--no-pub`);
   `.github/workflows/ci.yml:187-196` (CI делает `pub get` до сборки).
   В момент baseline `android/app/src/main/java/io/flutter/plugins/` был пуст.
5. **Связанные тесты:** нет; `branding_test` проверяет label/идентификаторы,
   но не наличие registrant; Android smoke-теста в CI нет.
6. **Последствия:** пользователь, установивший такой APK, получает мгновенный
   crash; ранее заявленная Android-сборка не была проверена запуском.
7. **Риск данных:** нет (падение до открытия БД).
8. **Рекомендация:** release-скрипт обязан выполнять `flutter pub get` до
   `build apk`; добавить preflight/guard на наличие
   `GeneratedPluginRegistrant.java` и `JniPlugin`; добавить emulator
   install/launch smoke; обновить `KNOWN_LIMITATIONS.md`/TEZO report.
9. **Можно ли закрыть RM-21 без исправления?** **Нет** для release-артефакта:
   процедура должна быть исправлена и APK пересобран из чистого дерева с
   install/launch-проверкой. Исходный код при нормальной сборке не блокирован.

### F-21-02 — Исходный RM-21 (D-15/D-21) не выполнен (Documentation, Major для закрытия RM-21)

1. **ID:** F-21-02.
2. **Описание:** нет пометок исторического снимка в `AUDIT_REPORT.md`/
   `TEST_MATRIX.md`; нет процессной пометки в STATE.
3. **Воспроизведение:** открыть шапки файлов — пометки отсутствуют; `STATE.md`
   верхняя запись RM-20, TEZO — в конце; `git grep` по «исторический снимок» в
   этих файлах не находит.
4. **Файлы/строки:** `Redesign/session_modes_audit/AUDIT_REPORT.md:1-10`;
   `TEST_MATRIX.md:1-10`; `journal/STATE.md:1-35`, `:7517-7555`;
   `FINAL_REMEDIATION_PLAN.md:516`; `DOCUMENTATION_CONSISTENCY.md:202-235`.
5. **Тесты:** не применимо (документация).
6. **Последствия:** исторические FAIL/GAP можно прочитать как текущие;
   следующая сессия получает неверную картину; RM-21 нельзя формально закрыть.
7. **Риск данных:** нет.
8. **Рекомендация:** добавить две однострочные пометки и процессную запись
   STATE; не переписывать содержимое.
9. **Можно ли закрыть RM-21?** **Нет**, пока не выполнено.

### F-21-03 — CROSS_MODE_CONTRACT_MATRIX устарел (Documentation, Major)

1. **ID:** F-21-03.
2. **Описание:** §4 говорит, что prebuilt Classic не фильтрует suspended, а
   счётчики/дистракторы Study не фильтруют suspended; §6 описывает F-02 как
   действующий; §5 говорит, что Feed исключает buried. После RM-01/02/08/12
   это неверно.
3. **Воспроизведение:** открыть §4 строки 133, 140–141; §5 строка 164; §6
   строки 187–190; сравнить с `review_session_engine.dart:272-274`,
   `study_queue.dart:12-41`, `feed_session_engine.dart:107-203`,
   `review_session_screen.dart:407-441`.
4. **Файлы/строки:** `CROSS_MODE_CONTRACT_MATRIX.md:133,140-141,164,187-190`.
5. **Тесты:** соответствующие тесты зелёные; документ отстаёт.
6. **Последствия:** неверные решения следующей сессии; риск регресса.
7. **Риск данных:** нет.
8. **Рекомендация:** добавить аддендум/историческую пометку и обновить строки
   F-01/F-02/F-07/F-10.
9. **Можно ли закрыть RM-21?** Нет, если документация считается частью
   финального аудита; это Major, но не release-blocker.

### F-21-04 — SPEC всё ещё CardFlow; D5–D15 открыты (Documentation/Product, Major)

1. **ID:** F-21-04.
2. **Описание:** активный источник правды содержит `CardFlow` в заголовке и
   A1; D5–D15 не утверждены и не внесены.
3. **Воспроизведение:** `SPEC.md:1`, `:63`; A6.3/A7.2/A1.2/A2/A4/A7.17/A8.1/
   A10 vs текущий код/ADR.
4. **Файлы/строки:** `SPEC.md:1,63,300-302,424,36,278-279,506,540,701`;
   `KNOWN_LIMITATIONS.md:653` (L298); `RM19_SPEC_ALIGNMENT_AUDIT.md` §D5–D15.
5. **Тесты:** не применимо; D1–D4 тесты зелёные; D5–D15 — продуктовые.
6. **Последствия:** брендинг не полон в документации; SPEC противоречит коду
   по открытым D5–D15; продукт может быть неправильно понят.
7. **Риск данных:** нет.
8. **Рекомендация:** владельцу обновить SPEC (D5–D15 и имя); агенту не менять.
9. **Можно ли закрыть RM-21?** Не как «полный брендинг/SPEC»; это продуктовое
   решение владельца.

### F-21-05 — Миграция copy-only: расхождение старого приложения (Major, data continuity)

1. **ID:** F-21-05.
2. **Описание:** после миграции старый CardFlow и TEZO — две независимые базы;
   изменения в старом приложении не синхронизируются; marker — только новый
   DB; UI/предупреждения нет; старый каталог остаётся.
3. **Воспроизведение:** по коду и unit-тестам: после появления нового
   `cardflow.sqlite` миграция больше не выполняется (`:93-96`); изменения в
   старом каталоге после этого TEZO не читает. Полная миграция на копии
   реального каталога в этой сессии не запускалась (см. §21); реальный каталог
   не изменялся.
4. **Файлы/строки:** `lib/data/db/app_data_directory.dart:93-96,135-150,
   151-158,163-174`; `lib/main.dart:39-43`; TEZO report §16.
5. **Тесты:** 9 unit-тестов миграции; теста на «старое приложение пишет после
   миграции» нет.
6. **Последствия:** пользователь может решить, что новые данные потеряны;
   возможны две расходящиеся истории. Данные на диске не удаляются.
7. **Риск данных:** **высокий для continuity**, не для немедленной порчи.
8. **Рекомендация:** зафиксировать ограничение в `KNOWN_LIMITATIONS`/ADR-083;
   показать one-time notice; не делать синхронизацию без ADR.
9. **Можно ли закрыть RM-21?** Нет, пока ограничение не задокументировано и не
   принято владельцем.

**F-21-05b (риск):** `_copyDirectory` (`:197-207`) не блокирует старую БД и
SHA-256 проверяет только основной файл (`:140-145`), не WAL/SHM. Если старое
приложение пишет во время копирования, возможна несогласованная копия.
Экспериментально не подтверждено; нужен тест/решение. Это усиливает F-21-05.

### F-21-06 — Linux icon resource отсутствует (Minor, branding)

1. **ID:** F-21-06.
2. **Описание:** Linux-сборка не содержит иконки приложения; задан только
   заголовок. В `branding/` нет Linux-ресурса; отчёт TEZO перечисляет Android/
   iOS/macOS/Windows, но не Linux.
3. **Воспроизведение:** `Get-ChildItem linux -Recurse` — нет `.png`/`.svg`/
   `.desktop`; `my_application.cc` — только title.
4. **Файлы/строки:** `linux/CMakeLists.txt:7-13`,
   `linux/runner/my_application.cc:48-52`; `IMPLEMENTATION_TEZO_REBRANDING.md:
   312-326`.
5. **Тесты:** `branding_test` проверяет title/APPLICATION_ID, не icon.
6. **Последствия:** на Linux нет брендовой иконки окна/пакета; Flutter default
   или среда. Не влияет на Android/Windows.
7. **Риск данных:** нет.
8. **Рекомендация:** добавить Linux icon/desktop entry при появлении
   упаковки; задокументировать как ограничение.
9. **Можно ли закрыть RM-21?** Да как Minor, если владелец принимает; сейчас
   неполнота брендинга.

### F-21-07 — PathAccessException: общий hint, нет совета «скопировать» (Minor/Environment)

1. **ID:** F-21-07.
2. **Описание:** при Low-integrity/первом запуске без целевого каталога
   показывается общий `databaseOpenAccessHint`; правильный совет есть только в
   `storageReadOnlyNotice`, до которого не доходит.
3. **Воспроизведение:** Low exe + отсутствующий `%APPDATA%\ru.example\TEZO`;
   экран `StartupErrorApp`; текст ARB `databaseOpenAccessHint`.
4. **Файлы/строки:** `lib/main.dart:55-64`; `lib/ui/app.dart:22-65`;
   `app_ru.arb:338,346`; ADR-059 L244.
5. **Тесты:** `app_storage_readonly_test` (не Low/PathAccess); нет теста
   первого Low-запуска.
6. **Последствия:** пользователь/агент не понимает, что exe надо скопировать
   из папки проекта; ограничение ADR-059.
7. **Риск данных:** нет.
8. **Рекомендация:** добавить в access-hint фразу «если приложение в папке
   проекта — скопируйте в другую папку»; тест текста.
9. **Можно ли закрыть RM-21?** Да как Minor/Environment; не release blocker
   обычной установки.

**F-21-08 (наблюдение):** в Low-запуске снекбар read-only не появился на 1/5/12 с;
`storageReadOnly` не подтверждён. Требуется отдельный инструментированный
прогон; если проба/снекбар не срабатывают — это усиливает F-21-07. Не
классифицируется как подтверждённый дефект до проверки.

### F-21-09 — STATE: TEZO-запись в конце, нет процессной пометки (Minor Documentation)

Входит в F-21-02; отдельно фиксируется, потому что верхняя запись STATE
(RM-20, `:1-35`) говорит «ребрендинг не начинался», а TEZO-запись лежит в конце
(`:7517-7555`). Читатель может не увидеть актуальное состояние. Рекомендация:
перенести/добавить сводную запись сверху, пометить D-15.

### F-21-10 — Stale `build/release-*` бандлы с cardflow.exe (Info)

В `build/release-1.0.4/…`, `1.0.7`, `1.0.8`, `1.0.9`, `release-diagnostics`
лежат старые `cardflow.exe`. Это gitignored артефакты прошлых сборок, не
текущий Release и не source. Они не используются; не отправлять в релиз.
Рекомендация: очистить при подготовке дистрибутива (не в этом аудите).

---

## 20. Открытые продуктовые решения D5–D15

| № | Тема | Статус | Что требуется от владельца |
|---|---|---|---|
| D5 | per-deck FSRS/лимиты | открыто | выбрать A (глобально) / B/C; обновить A6.3/A6.6 |
| D6 | suspend/bury/flag | открыто | C (только приостановка) или A; обновить A6.3/A7.2 |
| D7 | провайдеры/локальные LLM | открыто | узаконить каталог ADR-020 или ограничить; A1.2 |
| D8 | прогноз/подписи | открыто | A (без прогноза, «Затрудняюсь») или B/C |
| D9 | навигация/главная | открыто | A (боковая панель) или B/C |
| D10 | дизайн-система | открыто | A (токены) или B/C |
| D11 | пиявки | открыто | A (фильтр MVP, действия post-MVP) |
| D12 | форма A8 | открыто | A (ссылки + инварианты) или B/C |
| D13 | стрик | открыто | A (только счётчик) или B |
| D14 | статистика по колоде | открыто | A (убрать пункт) или B/C |
| D15 | редактирование из сессии | открыто | A (из колоды) или B |

Это не дефекты кода и не блокеры сборки; без решения владельца SPEC остаётся
смешанным. D1–D4 уже внесены; не откатывать.

---

## 21. Технические ограничения и внешние блокировки

1. **iOS/macOS** — нет Xcode/macOS; локальная сборка невозможна; CI не
   запускался на текущем дереве (нет commit/push).
2. **Linux** — нет Linux/GTK toolchain; CI не запускался; icon resource
   отсутствует.
3. **Android CI** — workflow есть; локально проверен эмулятор API 37; CI на
   текущем дереве не запускался. APK из `--no-pub` — F-21-01.
4. **Windows** — сборка/запуск проверены; installer/подпись отсутствуют
   (проект их не содержит).
5. **Полная миграция на копии реального каталога** — не запускалась в этой
   сессии; проверены 9 unit-тестов и логическое равенство уже существующих
   old/new каталогов. Это ограничение доказательности, не отказ.
6. **CI без commit/push** — remote CI взял бы `c00a46b`; это не проверка TEZO.
   Для реального CI нужно разрешение владельца на commit/push.
7. **TG-18** — одновременная оценка одной карточки не определена; не выдавать
   за покрытую.
8. **SPEC D5–D15 / бренд** — только владелец.

---

## 22. Git-состояние после аудита

| Параметр | Baseline | После RM-21 |
|---|---|---|
| Ветка | `main` | `main` |
| HEAD | `c00a46b` | `c00a46b` (не менялся) |
| `git status --short` | 1280 (854 ` M`, 1 ` D`, 425 `??`) | **1280 (854 ` M`, 1 ` D`, 425 `??`)** |
| Staged | 0 | **0** |
| Удалённый файл | `MainActivity.kt` (старый путь) | тот же |
| `git diff --numstat` | baseline | **побайтово совпадает** |
| `git diff --cached` | пусто | **пусто** |
| Коммиты/push | нет | **нет** |

Собственные временные артефакты:

- baseline/логи — вне репозитория (`%TEMP%`);
- AVD `rm21`, emulator, `C:\Temp` smoke-копия, low-test — удалены;
- `android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java`
  был временно создан `flutter pub get` для проверки нормальной сборки и затем
  удалён; он gitignored и в baseline отсутствовал;
- `build/app/outputs/flutter-apk/app-debug.apk` (сломанная debug-сборка) удалён;
  `app-release.apk` (нормальная сборка) оставлен как артефакт проверки;
- `build/release-*` и прочие `build/` — существовавшие до аудита игнорируемые
  артефакты, не удалялись;
- ни один tracked-файл не изменён; `git status` идентичен baseline.

Запрещённые операции (`reset`, `clean`, `stash`, массовый checkout/revert,
`git add .`, commit, push, удаление неизвестных файлов) не выполнялись.

---

## 23. Итоговая release-readiness оценка

### 23.1. Что подтверждено

- Все SM-001…SM-013 и RM-01…RM-20 контракты в текущем коде и тестах; полный
  offline suite — **4890 passed, 1 skipped, 0 failed, exit 0** (дважды);
  analyzer — **No issues**; format — 0 changed.
- D1–D4 в SPEC/коде/тестах; RM-09/12/13 решения A; TG-03/TG-18 оговорка.
- Runtime UI — TEZO; ARB без CardFlow; Android label, Windows title/VERSIONINFO,
  macOS/iOS/Linux title — TEZO; master icon и 35 ресурсов совпадают; APK
  launcher-иконки и exe icon совпадают попиксельно; старые активные иконки не
  используются.
- Windows release собран; окно TEZO.
- Android release APK (нормальная сборка) собран, установлен, запущен;
  `applicationId=ru.example.cardflow` + `namespace=ru.example.tezo` +
  `ru.example.tezo.MainActivity` валидны; создание колоды, перезапуск и
  обновление `install -r` сохраняют данные.
- Миграция Windows: 9 unit-тестов; реальные old/new каталоги логически
  совпадают (23/674/479/279; 19 таблиц; 236 файлов media byte-identical);
  старый каталог сохраняется; staging/fallback/идемпотентность реализованы.
- ADR-059/PathAccessException — ограничение окружения Low integrity, не обычная
  установка; нормальный запуск работает.
- Git baseline сохранён; tracked-файлы не изменены.

### 23.2. Что не подтверждено / блокирует

1. **F-21-01 Critical:** `--no-pub` release APK не запускается; предыдущий
   Android-артефакт был невалиден. Нормальная сборка работает, но процедура
   должна быть исправлена и APK пересобран из чистого дерева с
   install/launch-проверкой. Это **release blocker** для артефакта.
2. **F-21-05 Major:** миграция copy-only; изменения старого CardFlow после
   миграции не синхронизируются; нет UI/постоянного ограничения; конкурентное
   копирование DB/WAL не защищено. Требуется решение/документация владельца.
3. **F-21-02:** исходный RM-21 (D-15/D-21) не выполнен; RM-21 формально не
   закрыт.
4. **iOS/macOS/Linux** не проверены на текущем дереве; нужен commit/push и CI
   (или сборка на соответствующем хосте).
5. **D5–D15/SPEC**: продуктивные решения не приняты; SPEC всё ещё CardFlow;
   это не дефект кода, но финальная согласованность не достигнута.
6. **F-21-03/F-21-06/F-21-07/F-21-08** — документационные/брендинговые/
   environment-ограничения; не все критические, но должны быть закрыты или
   приняты.

### 23.3. Вердикт

**NOT READY.**

Обоснование:

- есть подтверждённый **Critical** дефект release-артефакта Android
  (`--no-pub` APK падает с SIGSEGV/JNI before main), даже хотя нормальная
  сборка работает; ранее заявленный APK устанавливался, но падал при запуске;
- остаётся **Major** риск/ограничение непрерывности данных при copy-only
  миграции (старое приложение после миграции) и непроверенная защита
  конкурентного копирования WAL;
- исходный контракт RM-21 (D-21/D-15) **не выполнен**, поэтому RM-21 не
  закрывается;
- iOS/macOS/Linux не проверены на текущем дереве; это внешняя блокировка, но
  она не позволяет объявить все платформенные проверки подтверждёнными;
- D5–D15 и SPEC-бренд остаются за владельцем.

**Что это не означает:** runtime-контракты SM/RM не сломаны; полный suite и
analyzer зелёные; Windows и Android (при нормальной сборке) работают; данные
миграции логически сохранены. Проект близок к готовности, но release-процесс и
документация должны быть приведены в порядок до повторного аудита.

### 23.4. Условия повторного аудита / снятия NOT READY

1. Исправить release-процедуру Android (обязательный `pub get`/preflight),
   пересобрать APK из **чистого** дерева и повторить install/launch/persistence
   на эмуляторе/устройстве; обновить `KNOWN_LIMITATIONS`/TEZO report.
2. Принять и задокументировать ограничение copy-only миграции (или реализовать
   безопасное слияние/предупреждение отдельным ADR); проверить WAL/конкурентное
   копирование.
3. Выполнить D-21/D-15: пометки исторического снимка + процессная запись STATE;
   обновить/пометить `CROSS_MODE_CONTRACT_MATRIX`.
4. Владельцу обновить SPEC (D5–D15 и имя) или явно принять L298.
5. После commit/push (по разрешению владельца) запустить реальный CI для
   iOS/macOS/Linux на текущем дереве; не выдавать старый `c00a46b` за проверку.
6. Повторить полный offline suite и analyzer на финальном снимке.

---

## Приложение A. Ключевые команды и результаты

| Команда | Результат |
|---|---|
| `git status --porcelain=v1` | 1280 (854 M, 1 D, 425 ??) |
| `fvm flutter test --no-pub --exclude-tags golden,live` | 4890 passed, 1 skipped, 0 failed, exit 0 (дважды) |
| `fvm flutter analyze --no-pub` | No issues, exit 0 |
| `fvm dart format --output=none --set-exit-if-changed lib test integration_test tool` | 1075 files, 0 changed, exit 0 |
| `fvm flutter build windows --release --no-pub` | success, 44,5 s, tezo.exe |
| `fvm flutter build apk --release --no-pub` | success, but APK crashes at launch (F-21-01) |
| `fvm flutter pub get` | regenerated `GeneratedPluginRegistrant.java` (59 lines) |
| `fvm flutter build apk --release` | success, install/launch/upgrade verified |
| `aapt2 dump badging` | package `ru.example.cardflow`, label `TEZO`, activity `ru.example.tezo.MainActivity` |
| `icacls` project/exe | Low mandatory label; token S-1-16-4096 |
| SHA-256 original/master | `77278406…A906` both |
| icon manifest | 35/35 hashes/sizes/modes match |
| old/new DB | 23/674/479/279; 19 tables logical equal; 236 files byte-identical |

## Приложение B. Ссылки на доказательства

- `IMPLEMENTATION_TEZO_REBRANDING.md` — отчёт ребрендинга, §13 build, §16 compatibility.
- `journal/KNOWN_LIMITATIONS.md:646-654` — L295–L299.
- `FINAL_REMEDIATION_PLAN.md:516` — RM-21; `:477-505` — RM-16.
- `DOCUMENTATION_CONSISTENCY.md:202-235` — D-15/D-21.
- `CROSS_MODE_CONTRACT_MATRIX.md:133,140-141,164,187-190` — устаревшие строки.
- `lib/data/db/app_data_directory.dart` — миграция.
- `lib/data/db/database_opener.dart:272-282` — access classification.
- `lib/ui/app.dart:22-65,146-178` — startup error/read-only notice.
- `android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java` —
  генерируемый файл; в baseline отсутствовал, временно создан `pub get` и
  удалён после проверки.
- Внешний контекст класса проблемы JNI/registrant:
  [dart-lang/native#3415](https://github.com/dart-lang/native/issues/3415),
  [flutter/flutter#190074](https://github.com/flutter/flutter/issues/190074).
  Ссылки приведены как контекст, не как доказательство текущего дефекта.

---

**Конец отчёта.** Отчёт создан как единственный новый документ RM-21.
Production-код, тесты, SQL, UI, идентификаторы, иконки, SPEC, ADR и
пользовательские данные не изменялись. Коммитов/push нет. Дальнейшие действия
должны определяться владельцем по результату release-readiness аудита.
