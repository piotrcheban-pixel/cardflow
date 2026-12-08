# IMPLEMENTATION_RM16 — остаточное тестовое покрытие TG-*

**Срез:** ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098`,
рабочее дерево без коммитов/push. Дата: 2026-12-07, Europe/Moscow.
**Тип этапа:** только тесты и тестовая документация. Production-код
(`lib/`, SQL, репозитории, модели, controllers, маршруты, конфигурация) не
изменялся.

---

## 1. Исходный статус RM-16

На начало этапа RM-16 был **открыт частично**:

- `FINAL_REMEDIATION_PLAN.md` §RM-16: закрыты Match-часть TG-10/TG-11
  (RM-14) и Feed-части TG-07/TG-17 (RM-15); остальное — Пакет 4;
- `BATCHING_AUDIT_RM12_RM16.md` §2.5: P1-часть закрыта полностью
  (TG-01, TG-02, TG-03, TG-12, TG-13), TG-04/TG-05/TG-06/TG-15 закрыты
  RM-01…RM-11, TG-16 фактически закрыт; остаток —
  **TG-07, TG-08, TG-09 (доп.), TG-10 (доп.), TG-11 (доп.), TG-14,
  TG-17, TG-18**;
- после RM-12/RM-15 остаток сократился до **TG-08, TG-09 (дополнение),
  TG-10 (не-Match), TG-11 (не-Match), TG-14 (политика), TG-18**.
  TG-07 и TG-17 закрыты Feed-пакетом и не дублировались.

Последний полный офлайн-прогон до RM-16 (состояние после RM-12):
**4853 passed + 1 skipped, 0 failed**, exit 0. Analyzer — 0 issues.

---

## 2. Полный список TG исходной матрицы

Источник — `TEST_COVERAGE_REVIEW.md` §3 (исторические формулировки
сохранены в документе; здесь — статус на момент завершения RM-16).

| TG | Исходный критерий (кратко) | Закрыт |
|---|---|---|
| TG-01 | suspended не учитывается в счётчиках Study и в дистракторах/TrueFalse-альтернативах | RM-01 |
| TG-02 | Time Budget истёк на completion → Undo → сессия продолжается без таймера | RM-02 |
| TG-03 | Дневной лимит для нескольких Learning/Relearning-шагов одной новой карточки | RM-09 (решение A) |
| TG-04 | prebuilt Classic с suspended не показывает карточку | RM-08 |
| TG-05 | dispose экрана во время записи оценки (Classic/Practice) | RM-07 |
| TG-06 | `MatchScreen._reloadGame` при ошибке чтения | RM-10 |
| TG-07 | Feed: очень длинная сессия (циклы/посещения/память экрана) | RM-15 (Feed-часть) |
| TG-08 | Единый cross-mode сценарий Test → Retry → Classic → статистика → лимиты | **RM-16** |
| TG-09 | Undo после Retry не меняет initial-результат **и статистику** в одном сценарии на реальной БД | **RM-16** (дополнение) |
| TG-10 | 1536×1152: completion/constructor/Feed/Study/Match | RM-03 (constructor), RM-14 (Match), **RM-16** (completion/Feed/Study) |
| TG-11 | 320×720: Study-режимы, конструктор, Match (и Feed/Practice) | RM-03 (constructor), RM-05 (Study-итоги), RM-14 (Match), **RM-16** (Study-вопросы, Feed, Practice) |
| TG-12 | completion 320×720@150 с Undo | RM-03 |
| TG-13 | нижняя панель конструктора 320×720@130–150 | RM-03 |
| TG-14 | Golden-тесты отсутствуют (осознанно, Linux CI) | **политика зафиксирована** (L6/ADR-045), теста не требует |
| TG-15 | `elapsed_ms` repeat-шагов Learning/Relearning | RM-11 |
| TG-16 | «Источник плана устарел» (suspended/future-due/buried в prebuilt) | RM-08 + SM-001; buried — RM-12 |
| TG-17 | Измерение памяти Feed | RM-15 (Feed-часть) |
| TG-18 | Одновременная запись двух сессий (контракт БД) | **RM-16** |

---

## 3. Что было закрыто в SM/RM-01…RM-15 (не дублировалось)

| TG | Подтверждающие тесты |
|---|---|
| TG-01 | `test/unit/ui/deck_mode_availability_test.dart`, `test/widget/decks/deck_modes_study_suspended_test.dart`, `test/unit/domain/study/study_eligibility_test.dart`, `test/unit/domain/study/distractor_generator_test.dart:186`, `test/unit/domain/study/true_false_question_test.dart:111`, `test/integration/study_suspended_eligibility_test.dart` |
| TG-02 | `test/unit/ui/session_time_budget_test.dart`, группа RM-02 в `test/widget/review/review_session_screen_test.dart`, `test/integration/session_time_budget_undo_flow_test.dart` |
| TG-03 | `test/integration/daily_limits_flow_test.dart:800` — группа «TG-03 / F-09: Learning-шаги одной карточки (решение A)» |
| TG-04 | `test/unit/ui/review_session_engine_test.dart:471` (F-07/RM-08), `test/widget/review/review_session_screen_test.dart:959,1000`, `test/integration/session_constructor_flow_test.dart:273` |
| TG-05 | `test/guards/session_rate_dispose_test.dart`, группы RM-07 в `test/widget/review/review_session_screen_test.dart`, `test/widget/review/practice_session_screen_test.dart` |
| TG-06 | `test/widget/study/match_session_contract_test.dart:542` (3 теста) |
| TG-12 | `test/widget/review/completion_adaptive_rm03_test.dart` (320×720 @100/130/150, Undo/Time Up/Practice) |
| TG-13 | `test/widget/session/session_constructor_adaptive_rm03_test.dart` |
| TG-15 | `test/unit/ui/review_session_learning_queue_test.dart:534` (F-06/RM-11) |
| TG-16 | `test/unit/ui/review_session_engine_test.dart:290-330,556` (future-due/suspended prebuilt), `:600-758` (buried/RM-12), `test/integration/session_constructor_flow_test.dart:179,220`, `test/widget/review/review_session_screen_test.dart:922,1024` |

Формулировки TG-04/TG-05/TG-06/TG-15 в §RM-16 `FINAL_REMEDIATION_PLAN.md`
были историческими: на момент RM-16 они уже закрыты. Повторные тесты не
создавались.

---

## 4. TG-10/TG-11: Match-часть, закрытая RM-14

`test/widget/study/match_adaptive_test.dart`:

- **TG-11 (320×720)**: @100/130/150 — нет overflow, две колонки, таймер,
  плитка целиком в окне и hit-testable, кегль и неразрывность слов, тап
  запускает часы; @150 — завершение игры, «Ещё раз» и «Готово» доступны.
- **TG-10 (1536×1152)**: нет overflow, колонка сцены 880, 4–6 колонок
  плиток, все 12 плиток построены, таймер, тап; завершение с временем и
  рекордом.

RM-16 эти 6 тестов не менял и не дублировал.

---

## 5. TG-07/TG-17: Feed-часть, закрытая RM-12/RM-15

| Что | Тесты |
|---|---|
| TG-07: 125 циклов / 2500 посещений, границы циклов, reveal по посещению | `test/unit/ui/feed_session_engine_test.dart:455` (группа «TG-07/TG-17: долгая лента (125 циклов)», 4 теста) |
| TG-07: экран на 124-м цикле стабилен, раскрытие хранится по посещению | `test/widget/review/feed_session_screen_test.dart` (тест «TG-07: 124-й цикл…») |
| TG-17: структурный инвариант памяти (пул хранится один раз, копий `Card` нет, reveal state не растёт от листаний) | `test/unit/ui/feed_session_engine_test.dart:540,562`; измерение — `tool/rm15/measure_feed_long_session_test.dart` |
| TG-17: прогрев медиа ограничен текущей карточкой | `test/widget/review/feed_precache_scope_test.dart` |
| F-10/RM-12: buried в ленте | группы в `feed_session_engine_test.dart`, `session_builder_test.dart`, `feed_session_flow_test.dart` (RM-12), не дублировались |

RM-16 добавил только **адаптивность** ленты (320/1536) — она относится к
TG-10/TG-11, а не к TG-07/TG-17.

---

## 6. Точный остаток покрытия до RM-16

| TG | Что уже было | Чего не хватало | Действие RM-16 |
|---|---|---|---|
| TG-08 | отдельные Test/Retry/Classic/статистика/лимиты наборы | одна история на реальной БД, сверяющая журнал + статистику + расход одновременно | новый integration-тест |
| TG-09 | `study_retry_undo_flow_test` (initialResult/расход), `statistics_flow_test` (Retry без Undo) | сценарий «снимок статистики → Retry → Undo → снимок» | новый integration-тест |
| TG-10 | конструктор и Match (1536) | completion/Feed/Study на 1536×1152 | 1 completion + 1 Feed + 9 Study-тестов (3 режима × 2 + 3 широких) + 2 строки матрицы итогов |
| TG-11 | Classic/лента/тренировка частично, Study-итоги, Study-формула, конструктор, Match (320) | общий каркас Study-вопросов 320@100/130, Feed 320, Practice 320 | 6 Study + 1 Feed + 3 Practice теста |
| TG-14 | политика «golden нет» (L6, ADR-045) и guard CI | не тест, а решение о политике | теста не создавал; статус зафиксирован |
| TG-18 | ничего | контракт одновременной записи двух сессий | новый integration-тест |

---

## 7. Новые тесты по группам

### Группа A — cross-mode интеграция (TG-08, TG-09)

**`test/integration/cross_mode_contract_flow_test.dart`** (новый, 1 тест,
TG-08). Реальная in-memory Drift-БД и production-граф провайдеров:

1. «Тест»: due-карточка — FSRS Again (`mode=test`), future-due — тренировка
   (`scheduled_days IS NULL`, `mode=test`), FSRS future-карточки не меняется;
   расход дня — `repeats=1`.
2. Retry: practice-запись `mode=practice`, Scheduler не вызывается, расход не
   растёт.
3. «Классика»: production-репозиторий создаёт новую карточку; движок из
   полного списка колоды оставляет ровно её (Learning/future-due отсечены),
   Easy → `1 new`.
4. Сверка: `review_logs` = 2 FSRS + 2 тренировки; `StatisticsSnapshot`
   `totalReviewsYear=4`, `reviews30=2`, `remembered30=1`, `retention30=0.5`,
   weak topics пусты; `DailyReviewUsage(newCards=1, repeats=1)`; состояния
   карточек (Relearning/Review/не тронута) согласованы.

**`test/integration/study_undo_statistics_flow_test.dart`** (новый, 1 тест,
TG-09). Один сценарий: initial Again → снимок статистики → Retry Good →
снимок → Undo Retry → снимок. Проверяется:

- `initialResult` (1 ответ, 1 ошибка, accuracy 0) не пересчитывается ни
  Retry, ни Undo;
- FSRS-часть статистики (`reviews30`, `remembered30`, `retention30`,
  weak topics) одинакова до Retry и после Undo;
- активность растёт на 1 от Retry и возвращается после Undo;
- расход дня не меняется;
- в журнале остаётся ровно одна FSRS-строка, practice-строка удалена;
- `CountingScheduler.reviewCalls == 1` (Retry и Undo не вызывают Scheduler);
- после Undo сессия в фазе Retry, карточка снова текущая, `retryResult`
  пуст.

### Группа B — одновременные сессии (TG-18)

**`test/integration/concurrent_sessions_flow_test.dart`** (новый, 1 тест).
Два `StudySessionController` (Тест и Ввод) одновременно оценивают **разные**
due-карточки через `Future.wait` на одной Drift-БД:

- обе записи `review_logs.scheduled_days != NULL`, карточки и режимы не
  перепутаны;
- обе карточки обновлены независимо (Review/Relearning), расход = 2 repeat,
  статистика = 2 FSRS-события;
- Undo первой сессии восстанавливает только её карточку и удаляет только её
  строку; вторая карточка и её запись не меняются;
- Undo второй возвращает исходное состояние обеих карточек, журнал пуст,
  расход и статистика — нулевые.

Граница: одновременная оценка **одной** карточки двумя сессиями продуктово
не определена (в UI недостижима) и намеренно не проверяется — см. §15.

### Группа C — адаптивность (TG-10, TG-11)

| Файл | Добавлено | Что проверяется |
|---|---|---|
| `test/widget/review/completion_adaptive_rm03_test.dart:709` | +1 тест (1536×1152) | нет overflow, CTA/Undo целиком в окне и hit-testable, метрики и полоса оценок целы, лист не выходит за окно |
| `test/widget/review/feed_adaptive_test.dart:145` | +1 тест (320×720) | карточка 260 px в поле рейки, рейка/счётчик, раскрытие ответа без overflow |
| `test/widget/review/feed_adaptive_test.dart:180` | +1 тест (1536×1152) | карточка ограничена 920 px, рейка, раскрытие без overflow |
| `test/widget/study/study_modes_adaptive_rm16_test.dart` (новый) | 9 тестов: Тест/Ввод/Верно-Неверно × 320@100/130 + три на 1536×1152 | 320: варианты/поле/утверждение, «Далее»/«Проверить» целиком в окне и hit-testable, ответ записывается реальным контроллером; 1536: колонка 880, действия не растягиваются, нет overflow |
| `test/widget/review/practice_session_screen_test.dart:533` | +3 теста (320×720 @100/130/150) | карточка целиком в окне, «Показать ответ» hit-testable, после раскрытия панель оценок целиком в окне, «Знаю» нажимается и пишется practice |
| `test/widget/study/study_results_unification_test.dart:192` | +2 строки матрицы (1536×1152 @100/130) | итоги Study без переполнений на широком окне |

Всего: **18 новых тестовых случаев** (3 integration + 9 Study + 3 Practice +
1 completion + 2 Feed) и 2 новые точки уже существующей матрицы итогов.

---

## 8. Baseline целевых наборов (до добавления)

| Набор | Результат |
|---|---|
| Integration/unit: `daily_limits_flow`, `study_retry_undo_flow`, `study_results_phase_undo_flow`, `statistics_flow`, `leech_repository`, `review_session_engine` | **82 passed**, exit 0 |
| Widget/unit: `completion_adaptive_rm03`, `feed_adaptive`, `practice_session_screen`, `study_modes`, `study_results_unification`, `match_adaptive`, `match_ticker_isolation`, `feed_session_screen`, `feed_precache_scope` | **97 passed**, exit 0 |
| Четыре изменённых файла до правок (completion 13, Feed 4, Practice 15, Study-итоги 5) | **37 passed** |
| Полный офлайн-прогон после RM-12 (исторический baseline) | **4853 passed + 1 skipped, 0 failed**, exit 0 |

---

## 9. Characterization и регрессии

### 9.1. Характер новых тестов

RM-16 — пакет покрытия, а не исправления поведения. Все сценарии уже
работали правильно; новые тесты — **characterization**, они не называются
RED. При первом запуске:

- TG-08: одна ошибка **теста** — ожидалось `learning` после Again у
  review-карточки, фактически `relearning` (корректное состояние FSRS). Ожидание
  исправлено, production не менялся;
- TG-09: ошибка сравнения записи с `List` внутри (identity списка) — сравнение
  разложено на скалярные поля + отдельное сравнение `weakTopics`;
- TG-18: одна ошибка **теста** — ожидалось `learning` для Good у
  review-карточки, фактически `review`. Ожидание исправлено;
- адаптивные тесты прошли с первого запуска.

Ни один assertion не ослаблен; ошибок контракта не найдено.

### 9.2. Прогоны после добавления

| Набор | Результат |
|---|---|
| Новые/изменённые 8 файлов | **55 passed**, exit 0 |
| Integration/unit целевой набор (9 файлов) | **85 passed**, exit 0 |
| Widget/unit целевой набор (12 файлов) | **176 passed**, exit 0 |
| Регрессия Match/Feed/session builder (18 файлов) | **277 passed**, exit 0 |
| Регрессия Classic/Study/статистика (19 файлов) | **271 passed**, exit 0 |
| Регрессия SM-контрактов (10 файлов) | **106 passed**, exit 0 |
| TG-03 / `daily_limits_flow_test.dart` | зелёный (в составе 85) |
| Leech / `leech_repository_test.dart` | зелёный (в составе 85) |
| Match / `match_adaptive_test.dart`, `match_ticker_isolation_test.dart` | зелёные (в составе 176/277) |
| Feed long-session и `feed_precache_scope_test.dart` | зелёные (в составе 176/277) |
| `review_session_engine_test.dart` (RM-08/RM-11) | **38/38** (в составе 85) |

---

## 10. Статусы TG после RM-16

| TG | Статус | Основание |
|---|---|---|
| TG-01 | **закрыт** | RM-01 |
| TG-02 | **закрыт** | RM-02 |
| TG-03 | **закрыт** | RM-09 (решение A), тесты не менялись |
| TG-04 | **закрыт** | RM-08 |
| TG-05 | **закрыт** | RM-07 |
| TG-06 | **закрыт** | RM-10 |
| TG-07 | **закрыт** | RM-15 (Feed-часть = весь TG: «бесконечная сессия» есть только у ленты) |
| TG-08 | **закрыт** | новый cross-mode тест |
| TG-09 | **закрыт** | новый Undo→статистика тест + существующие части |
| TG-10 | **закрыт** | RM-03 (constructor), RM-14 (Match), RM-16 (completion/Feed/Study) |
| TG-11 | **закрыт** | RM-03, RM-05, RM-14, RM-16 (Study-вопросы/Feed/Practice) |
| TG-12 | **закрыт** | RM-03 |
| TG-13 | **закрыт** | RM-03 |
| TG-14 | **закрыт как политика, теста не требует** | L6, ADR-045 §«Последствия», guard `test/guards/ci_pdfium_test.dart:145`; golden-тестов в проекте сознательно нет |
| TG-15 | **закрыт** | RM-11 |
| TG-16 | **закрыт** | RM-08 + SM-001; buried — RM-12 |
| TG-17 | **закрыт** | RM-15 (измерение памяти ленты) |
| TG-18 | **закрыт с оговоркой** | тест двух сессий по разным карточкам; одновременная оценка одной карточки вне определённого контракта (см. §15) |

---

## 11. Подтверждение отсутствия production-изменений

RM-16 изменил только:

- новые тесты: `test/integration/cross_mode_contract_flow_test.dart`,
  `test/integration/study_undo_statistics_flow_test.dart`,
  `test/integration/concurrent_sessions_flow_test.dart`,
  `test/widget/study/study_modes_adaptive_rm16_test.dart`;
- существующие тесты: `test/widget/review/completion_adaptive_rm03_test.dart`,
  `test/widget/review/feed_adaptive_test.dart`,
  `test/widget/review/practice_session_screen_test.dart`,
  `test/widget/study/study_results_unification_test.dart`;
- документы: этот отчёт, `TEST_COVERAGE_REVIEW.md`,
  `FINAL_REMEDIATION_PLAN.md`, `journal/STATE.md`.

`lib/`, `pubspec.yaml`, SQL, репозитории, модели, controllers, маршруты и
runtime-конфигурация не менялись. Существующие `M`-файлы `lib/` — изменения
SM/RM/CF, которые были в дереве до начала RM-16; RM-16 их не трогал.

---

## 12. Полный офлайн-прогон

`fvm flutter test --no-pub --exclude-tags golden,live`

**4871 passed + 1 skipped, 0 failed**, exit 0, 6:01.
База после RM-12 — 4853 passed + 1 skipped; дельта **+18** ровно равна числу
новых тестовых случаев; существующие тесты не меняли количество.
Тег исключён штатно (`golden,live`), прерванных/пропущенных по ошибке прогонов
нет; skip — существующий платформенный skip, не связанный с RM-16.

---

## 13. Analyzer и форматирование

- `fvm flutter analyze --no-pub` — **No issues found!**, exit 0.
  В первом проходе анализатор нашёл 4 замечания в новых тестах (3 неиспользуемых
  импорта и 1 «unnecessary import»); они удалены, повторный прогон чистый.
- `fvm dart format` — только изменённые 8 Dart-файлов; первый проход изменил
  6 файлов, повторный — **0 changed**.

---

## 14. Git-состояние до и после

| | До RM-16 | После RM-16 |
|---|---|---|
| Ветка | `main` | `main` |
| HEAD | `c00a46bfd1d04c0acf02c38fde4c18b153545098` | не менялся |
| Porcelain entries | 529 (123 `M`, 406 `??`) | **533** (123 `M`, 410 `??`) |
| Staged | 0 | **0** |
| Deleted | 0 | 0 |
| Коммиты/push | нет | нет |

Прирост `??` — 4 новых тестовых файла. Изменения существующих тестов лежат в
уже существовавших `M`/`??`-файлах, поэтому число `M` не изменилось.
`git add .`, reset/clean/stash и массовый checkout не выполнялись.

---

## 15. Оставшиеся дефекты и ограничения

1. **Подтверждённых runtime-дефектов нет.** Ни один новый тест не выявил
   нарушения контракта; production не исправлялся.
2. **TG-18, граница контракта.** Одновременная запись двух сессий по разным
   карточкам закреплена тестом. Одновременная оценка **одной** карточки двумя
   сессиями в UI недостижима и продуктово не определена; выдуманная семантика
   (кто побеждает, как ведёт себя Undo-стек) не закреплялась. При появлении
   такого сценария потребуется отдельное продуктовое решение и тест.
3. **TG-14, golden-политика.** Golden-тестов в проекте сознательно нет (L6,
   ADR-045); UI-регрессии ловятся геометрией, `takeException` и guard-тестом CI,
   который требует `--exclude-tags golden,live`. Это принятое ограничение, а не
   пробел RM-16. Пиксельная приёмка остаётся на Linux CI при появлении golden.
4. **Адаптивность без golden.** Тесты 320/1536 проверяют отсутствие overflow,
   геометрию, hit-test и сохранение ключевых элементов; они не сравнивают
   пиксели (см. п. 3). Фиксированные размеры и явный `MediaQuery`/`textScale`
   делают тесты независимыми от окна тестового окружения.
