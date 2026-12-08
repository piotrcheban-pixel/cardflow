# IMPLEMENTATION RM-04 — согласование постоянной документации, ADR и контрактов Study Modes

**Этап:** седьмой шаг финального плана исправлений (`FINAL_REMEDIATION_PLAN.md`, RM-04;
поглощает RM-17/RM-18, частично RM-21).
**Дата:** 2026-12-06, Europe/Moscow.
**Тип работы:** только документация. `lib/`, `test/`, `integration_test/`, схема БД,
миграции, runtime-конфигурация и поведение режимов **не изменялись**.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098` (не менялись;
коммитов, push, `git add`, `reset`, `clean`, `stash`, массового `checkout` не было).

---

## 1. Итог одной таблицей

| Пункт | Статус |
|---|---|
| Постоянные документы соответствуют подтверждённому поведению | **да** (кроме `SPEC.md` — см. §7 и §9) |
| ADR не противоречат друг другу без пометки supersession | **да** (ADR-008/018/044/079/081 помечены и снабжены аддендумами) |
| `AGENTS.md` не содержит устаревших контрактов Study Modes | **да** |
| `journal/STATE.md` отражает реальное состояние | **да** (новая запись RM-04) |
| Внутренние ссылки проверены | **да** (§8) |
| production-код и тесты не изменены | **да** (§12, доказательство по mtime + git) |
| Отчёт создан | **да** (этот файл) |
| `SPEC.md` согласован | **нет, и это не в области агента** (§9, расхождения D-11 за владельцем) |

---

## 2. Исходное состояние Git

Снято до первой правки:

| Параметр | Значение |
|---|---|
| Ветка | `main` |
| HEAD | `c00a46bfd1d04c0acf02c38fde4c18b153545098` (`c00a46b`, 2026-12-03) |
| `git status --porcelain` | **511** строк |
| `M` (tracked, unstaged) | **114** |
| `??` (untracked) | **397** |
| Staged | **0** (`git diff --cached` пуст) |
| Удалённые / переименованные | 0 / 0 |
| `git diff --stat` | 114 files changed, **17 904** insertions, **5 781** deletions |
| Состав по типам | 241 `.dart`, 116 `.png`, 51 без расширения, 37 `.md`, 35 `.py`, 11 `.txt`, 10 `.ps1`, 4 `.pyc`, 2 `.bin`, 1 `.arb`, 1 `.pdf`, 1 `.ttf`, 1 `.yaml` |

Совпадает с ожидаемым ориентиром задания (511 porcelain-строк, 0 staged). Файла
`Redesign/session_modes_audit/FINAL_INTEGRATION_AUDIT.md` (в корне аудита) **не
существует** — актуальный документ лежит в `final/FINAL_INTEGRATION_AUDIT.md`.
Изменения REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01/RM-02/RM-03/RM-05 —
пользовательские, ни одно из них не перезаписывалось.

---

## 3. Метод

1. Прочитаны `AGENTS.md`, `SPEC.md`, `docs/agent-prompt.md`, `journal/STATE.md`,
   `journal/KNOWN_LIMITATIONS.md`, четыре итоговых документа аудита, все
   `IMPLEMENTATION_01…08_*` (SM) и `IMPLEMENTATION_RM01/RM02/RM03/RM05` (RM), ADR-008,
   ADR-018, ADR-019, ADR-025, ADR-032, ADR-033, ADR-044, ADR-079, ADR-080, ADR-081,
   ADR-082.
2. **Каждое спорное утверждение проверено по production-коду и существующим тестам**,
   а не по отчётам этапов. Список проверок — §6.
3. Отчёт реализации считался доказательством только там, где он совпадал с кодом;
   найденные расхождения отчётов с кодом зафиксированы отдельно (§10).
4. Правки — по принятой в репозитории структуре: **аддендум в конец ADR** (как
   ADR-019 §8 и ADR-033 «Уточнение»), история решений не переписывается; пометка
   замены — в шапке (`Superseded by` / «Заменено/уточнено»).
5. Line endings сохранены по файлу: `journal/STATE.md`, `journal/KNOWN_LIMITATIONS.md`,
   ADR-079 — CRLF; остальные ADR и `AGENTS.md` — LF.

---

## 4. Обнаруженные расхождения (аудит до правок)

Колонка «Источник проверки» — то, чем утверждение подтверждено или опровергнуто
**в этой сессии** (файл:строка / тест), а не ссылка на отчёт.

| Документ | Текущее утверждение | Фактическое поведение | Источник проверки | Требуемое действие |
|---|---|---|---|---|
| ADR-008 §Решение | «Одна оценка на карточку за сессию, без requeue» | Learning/Relearning перепредъявляются в той же сессии; каждый повторный шаг — отдельная FSRS-запись | `lib/ui/review/review_session_engine.dart` (`_repeats`, `_repeatSteps`, `phase`); `test/unit/ui/review_session_learning_queue_test.dart` | `Superseded by` ADR-079 §8 + аддендум |
| ADR-008 §Последствия | «Лента использует тот же `ReviewSession`-движок и `ReviewRepository`» | У ленты отдельный `FeedSessionEngine` без Scheduler/ReviewRepository/`review_logs` | `lib/ui/review/feed_session_engine.dart` (импорты: только `card`, `shuffle_bag`, `session_plan`, `foundation`, `dart:math`); `test/integration/feed_session_flow_test.dart` | аддендум: замена ADR-044/080 |
| ADR-008 аддендум | «Оценка до раскрытия ответа разрешена осознанно… UI не блокирует кнопки» | Панель оценок `enabled && revealed`; клавиши `1–4` до раскрытия не пишут; `space/→` раскрывает | `review_session_screen.dart`, `practice_session_screen.dart`, `session_keyboard.dart:42,59` | аддендум: заменено, гейт экранный (F-08 открыт) |
| ADR-018 «Варианты» п.1 | «…разминка → **интерливинг → перемешивание** → лимит» | Фильтры → базовый порядок → разминка → **перемешивание** → **интерливинг** → лимит | `lib/domain/session/session_builder.dart` (`_classicQueue`: shuffle :159, interleave :164) | аддендум: исправить порядок |
| ADR-018 §1/§2 | Выборка Classic включает карточки с будущим `due` | `_matches` требует `isDueForStudy` (`state == new` или `due <= now`) | `session_builder.dart:249-254`; `study_fsrs_policy.dart:16-20` | аддендум: SM-001 |
| ADR-018 §3 | `SessionPlan { cards, timeBudget }` | `cards`, `origin`, `timeBudget`, `mode`, `feedSeed`, `feedWarmupIds`, `feedInterleave`; для Feed `cards` = пул | `lib/domain/session/session_plan.dart:32-69` | аддендум: фактический состав |
| ADR-018 §4 | «`prebuilt` не пересобирается… иначе терялись бы будущие `due`» | Набор не пересобирается, но Classic **обязан** отбрасывать future-due: `start` фильтрует `isDueForStudy` для любого плана, `rate` — debug-assert | `review_session_engine.dart:246-261,288-298` | аддендум: обоснование устарело |
| ADR-018 §5 | «Таймер останавливается, пока приложение в фоне» (L40) | Бюджет — абсолютный срок; фоновое время входит; `resumed` пересчитывает остаток; Undo из сводки вооружает таймер на остаток | `lib/ui/review/session_time_budget.dart`; `review_session_screen.dart:308-346,443-447`; ADR-082 | аддендум: уточнено ADR-082 |
| ADR-019 §4 | Удержание/слабые темы по «всем оценкам» | Только FSRS-события (`scheduledDays != null`); тренировки исключены | `lib/domain/statistics/statistics.dart:41-46,247-250` | аддендум §9 |
| ADR-019 §8 | «Новая» = `actual_days IS NULL`, остальное — повтор; нет критерия FSRS-строки | SQL фильтрует `scheduled_days IS NOT NULL`; «новая» — `actual_days IS NULL` **среди этих строк** | `lib/data/review/drift_daily_usage_repository.dart:48-64` | аддендум §9 |
| ADR-019 §2/§7 | Экран ленты читает расход дня и ограничен лимитом | Лента лимиты не читает и не ограничивается | `feed_session_screen.dart` (нет `DailyUsageRepository`); ADR-044/080; `AGENTS.md` | аддендум §9 |
| ADR-025 §Варианты C / §Решение п.3 | Лимиты и статистика исключают `mode = 'practice'` | Исключение — по `scheduled_days IS NULL`; `mode` не классификатор | `drift_daily_usage_repository.dart:45-55`; `statistics.dart:41-46` | аддендум: критерий |
| ADR-025 §Последствия | «Слабые темы статистики учитывают `Again` из тренировки» | Weak topics — только FSRS-события; leech-счётчик конструктора — по всем `mode` | `statistics.dart:247-262`; `drift_leech_repository.dart` | аддендум: заменено SM-006 |
| ADR-032 §2 | Описан только initial-проход контроллера | Фазы `initial`/`retry`; `writesFsrs` фиксируется при создании раунда; Retry — `PracticeRepository` с `mode='practice'`, Scheduler не вызывается | `lib/ui/study/study_session_controller.dart:336-338,361-378,436-455` | аддендум (RM-05 §12.5 требовал именно этого) |
| ADR-032 | Нет `initialResult`/`retryResult`/`retryPhaseResult`/`undoPhase` | Все четыре члена есть; UI показывает два блока фаз и постоянный индикатор цели Undo | `study_session_controller.dart:227-267,476`; `lib/ui/study/study_session_chrome.dart:139,294,542-585` | аддендум §4/§5 |
| ADR-032/033 | Eligibility Study = очередь | Единый `isStudyEligible`/`studyEligibleCards` (suspended + buried) для очереди, счётчика и вариантов | `lib/domain/study/study_queue.dart:25-46`; `lib/ui/decks/deck_modes_sheet.dart:67-85`; `test/unit/domain/study/study_eligibility_test.dart` | аддендум §3 |
| ADR-033 §Последствия | «Верно/Неверно… лимиты не учитываются (L88)» | Режим не ограничивает очередь, но его FSRS-события расходуют день; «Пары» журнал не пишут | `drift_daily_usage_repository.dart`; `match_game.dart` (нет журнала) | уточнение: развести два утверждения |
| ADR-044 §1/§2/§4/§5 | `FeedSessionItem`, конечный `PageView`, `Home/End`, кликабельная рейка, «Карточка N из M», конец ленты | `FeedVisit{index,…}`, `PageView.builder` без `itemCount`, `End` не обрабатывается, рейка — индикатор, прогресс «Цикл N», завершение только по Time Budget | `feed_session_engine.dart:14-51,193-259`; `lib/domain/feed/shuffle_bag.dart`; ADR-080 §8 | шапка + аддендум с таблицей замен |
| ADR-079 §8 | «ADR-008 superseded» — без пометки в самом ADR-008 | Пометки не было | `docs/decisions/ADR-008-classic-session.md` (до правки) | аддендум ADR-079 + пометка в ADR-008 |
| ADR-080 §4 | Можно прочитать, что seed задаёт конструктор | Production-конструктор `seed` не передаёт → `feedSeed = null` → случайный seed сессии | `lib/ui/session/session_constructor_screen.dart:259-266`; `session_builder.dart:91-113` | аддендум: seed/memory/buried |
| ADR-081 §4 | Не фиксирует особенность «бюджет не перезапускается после Undo» | F-02 закрыт: срок абсолютный, Undo перевооружает таймер на остаток | `review_session_screen.dart:308-346,424`; `test/integration/session_time_budget_undo_flow_test.dart` | аддендум: ссылка на ADR-082 |
| `AGENTS.md` «Дневные лимиты» | «Новая» = `actual_days IS NULL`; «экраны классики **и ленты**» передают остаток | Только FSRS-строки; лента лимит не читает | см. строки ADR-019 выше | обновить абзац |
| `AGENTS.md` «Конструктор сессии» | Нет SM-001 и feed-метаданных | Classic требует `isDueForStudy`; Feed-план = пул + `feedSeed`/`feedWarmupIds`/`feedInterleave` | `session_builder.dart`, `session_plan.dart`, экран конструктора | дополнить абзац |
| `AGENTS.md` | Нет блока про Study-фазы, Retry, `scheduled_days`-критерий, Undo после completion | Всё это действующие контракты | §8 настоящего отчёта | добавить один компактный блок |
| `journal/STATE.md` | Верхняя запись — RM-05; этапы SM-001…SM-013 не имеют сводной записи | Все этапы закрыты; пути аудитов и отчётов есть | `Redesign/session_modes_audit/`; git-история | одна сводная запись RM-04 |
| `KNOWN_LIMITATIONS` L20 | «Классика без requeue» — активно | Снято ADR-079 (SM-007) | `review_session_engine.dart`; ADR-079 | снять, сохранив историю |
| `KNOWN_LIMITATIONS` L88 | «Новые режимы не учитывают лимиты» | Очередь не ограничивают, но FSRS-события расходуют день; формула шагов `1 new + N repeat` | `drift_daily_usage_repository.dart`; `daily_limits_flow_test` | переформулировать |
| `KNOWN_LIMITATIONS` L40 | «В фоне может быть приостановлен ОС»; F-02 не упомянут | Фоновое время входит в бюджет; F-02 закрыт ADR-082 | `session_time_budget.dart`; `review_session_screen.dart` | переформулировать |
| `SPEC.md` A7.3 | Свайп = оценка (Знаю/Не знаю), авто-продвижение 3/5/8 с, пульсация Stories, «Пауза» | Свайп — навигация, тап — ответ, авто-продвижения нет, рейка — индикатор | ADR-044/080; `feed_session_engine.dart`; `feed_session_screen.dart` | **не править агентом** (§7, §9) |
| `SPEC.md` A6.3 | В MVP лист режимов содержит только Классический/Лента/Конструктор | Реализованы и доступны Practice/Test/Typing/TrueFalse/Match | `lib/ui/decks/deck_modes_sheet.dart` | **не править агентом** (§7, §9) |
| `SPEC.md` A7.5/A7.7 | Помечены post-MVP | Реализованы | `typing_screen.dart`, `multiple_choice_screen.dart` | **не править агентом** (§7, §9) |
| `SPEC.md` A6.4 | «Настройки сессии (sliders): лимит, перемешивание, интерливинг» | Живут в конструкторе; прогноз A7.2 в Classic скрыт (ADR-045) | `session_constructor_screen.dart`; `review_toolbar.dart`; ADR-045 | **не править агентом** (§7, §9) |
| `docs/agent-prompt.md` §4/§6 | Коммит после каждого шага, STATE после каждого шага | Восемь этапов SM + RM шли без коммитов, HEAD не менялся | git-лог (`c00a46b` от 2026-12-03) | зафиксировать как процессное расхождение в STATE (сделано) |

Расхождения D-16…D-19 (`review.dart:5-6`, `session_builder.dart:56-57`,
`daily_limits.dart:9-12`, `session_keyboard.dart:18-22`) и D-20 — **комментарии в
коде/тесте**, вне документационной области RM-04 (пункт RM-20). D-20 закрыт этапом
RM-03. D-21 (пометки «исторический снимок» в `AUDIT_REPORT.md`/`TEST_MATRIX.md`)
не сделан — см. §9 и §10.

---

## 5. Какие документы исправлены и почему

### 5.1. ADR (только аддендумы; история решений не переписана)

| Файл | Что добавлено | Почему |
|---|---|---|
| `ADR-008-classic-session.md` | шапка «Уточнено/заменено» + аддендум «что действует сегодня»: requeue, «Лента», гейт раскрытия, Undo-снимок, `elapsed_ms` повторов | ADR противоречил ADR-079/044/080 и коду (D-01); supersession не был помечен |
| `ADR-018-session-constructor.md` | шапка + аддендум: порядок операций, SM-001 eligibility, состав `SessionPlan`, `prebuilt`, §5 → ADR-082, семантика пиявок | D-02: порядок, prebuilt-обоснование, план и таймер не соответствовали коду |
| `ADR-019-statistics-and-settings.md` | §9 «FSRS-события и общая активность»: критерий, таблица показателей, следствия, точки и тесты | D-03: не разделялись FSRS-метрики и активность, не было фильтра лимитов |
| `ADR-025-practice-mode.md` | аддендум «критерий — `scheduled_days`, а не `mode`» + weak topics vs leech + гейт `revealed` | D-04: текст прямо противоречил SM-003/SM-006 |
| `ADR-032-test-and-typing-modes.md` | аддендум: фазы, таблица записей, eligibility, раздельные результаты, LIFO Undo с целью, лимиты, тесты | D-05 + прямое требование RM-05 §12.5 (аддендум ADR-032 — этап RM-04) |
| `ADR-033-match-and-true-false.md` | уточнение: лимиты «не применяются к очереди» ≠ «события не учитываются»; suspended в вариантах ответа | D-06; после RM-01 варианты тоже изменились |
| `ADR-044-feed-browse-mode.md` | шапка «Заменено/уточнено» + аддендум с таблицей замен §1/§2/§4/§5 | D-07: внутри документа остались конечная лента, `FeedSessionItem`, рейка, `End` |
| `ADR-079-classic-learning-requeue.md` | аддендум: пометка в ADR-008 сделана; Time Budget → ADR-082; что действует без изменений | D-08: supersession был заявлен, но не отражён в ADR-008; не было связи с ADR-082 |
| `ADR-080-feed-infinite-shuffle-bag.md` | аддендум: production seed = `null`, оценка памяти, асимметрия `buried`, список тестов | D-09: три места читались неверно |
| `ADR-081-undo-after-completion.md` | аддендум: бюджет после Undo закрыт ADR-082, точное условие доступности, Study вне области, компоновка RM-03 | D-10: F-02 не был зафиксирован |
| `ADR-082…` | **не менялся** | решение создано RM-02, соответствует коду и уже ссылается на будущую правку ADR-018 §5/L40 |

### 5.2. Постоянные инструкции

- `AGENTS.md` — три точечные правки (не журнал):
  1. абзац «Дневные лимиты» — критерий `scheduled_days IS NOT NULL`, «новая» только
     среди FSRS-строк, лента вне лимитов, Study-события расходуют день, формула
     `1 new + N repeat` и ссылка на открытый вопрос F-09;
  2. абзац «Конструктор сессии» — SM-001 eligibility, feed-пул (`N` = размер пула,
     `feedSeed`/`feedWarmupIds`/`feedInterleave`, production seed = `null`), лимит минут
     на абсолютный срок (ADR-082);
  3. новый компактный блок «Режимы сессий — единый контракт записи и Undo» — FSRS-точки,
     динамическая очередь Classic, фазы Study и `mode=practice` для Retry, единый
     eligibility, раздельные итоги, группы Undo и доступность на completion.
  Ссылки на ADR, а не пересказ отчётов SM/RM; продуктовые требования не менялись.

### 5.3. Журналы

- `journal/STATE.md` — одна сводная запись RM-04 (стадии, контракты, где итоги, что
  открыто, границы, проверки). Прежние записи не переписаны.
- `journal/KNOWN_LIMITATIONS.md` — L20 снят (с сохранением формулировки, как у L45),
  L40 и L88 переформулированы, добавлены L292 (`FeedEndCompletion`) и L293 (нет
  разбивки Retry по раундам / нет Undo на итогах Study).
- `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` — у RM-04 добавлен
  блок статуса (формат как у RM-05); план не переписан.

---

## 6. Что проверено по коду и тестам

| Контракт | Проверено | Чем |
|---|---|---|
| Classic принимает только подходящие FSRS-карточки | `_matches` фильтрует `isDueForStudy`; `start` одинаково фильтрует prebuilt и очередь; `rate` содержит assert | `session_builder.dart:249-254`, `review_session_engine.dart:246-261,293-298` |
| Future-due не попадает в Classic | `isDueForStudy` = `state == new` или `due <= now` (`!due.isAfter(now)`) | `study_fsrs_policy.dart:16-20`; тесты `session_builder_test`, `review_session_engine_test`, `session_constructor_flow_test` |
| Feed не создаёт FSRS-события | нет импортов Scheduler/ReviewRepository/PracticeRepository; `rate`/`undo` отсутствуют; reveal/swipe/cycle не пишут | `feed_session_engine.dart` (шапка класса), `test/integration/feed_session_flow_test.dart` |
| Тренировочные действия Study не FSRS-события | Retry пишет `mode=practice`, `scheduled_days=NULL`; future-due — `PracticeRepository`; FSRS-событие = `scheduledDays != null` | `study_session_controller.dart:342-378,436-455`; `statistics.dart:41-46`; `test/integration/daily_limits_flow_test.dart` |
| FSRS-статистика отделена от активности и стрика | `retention30`/`weakTopics` — только `isFsrsEvent`; `heatmap`/`week`/`totalReviewsYear` — все строки; стрик считается по `heatmap` | `statistics.dart:247-262,233-305`; `lib/ui/statistics/statistics_screen.dart:119,502-508` |
| Initial и Retry — отдельные фазы | `StudySessionPhase`, раунды, `phase` getter | `study_session_controller.dart:58,223-234,272,299,313-318` |
| Retry не применяет Scheduler | assert `phase == initial \|\| !writesFsrs`; `writesFsrs` false для retry; `CountingScheduler` в тестах | `:335-338,449-451`; `test/unit/ui/study/study_retry_undo_test.dart`, `test/integration/study_retry_undo_flow_test.dart` |
| Undo хранит точную идентичность записи | `_UndoEntry` трёх видов: `ReviewUndo` / `logId`+`mode` / silent | `:515-587,354-384` |
| LIFO между фазами сохранена | один `_undoStack`, `undo` снимает последнюю запись, поздние пустые раунды отбрасываются | `:349-430`; `test/unit/ui/study/study_results_phases_test.dart` |
| Следующая цель Undo обозначена в UI | `_UndoEntry.phase` → `StudySessionState.undoPhase`; полоса `StudyUndoTargetHint` + подсказка кнопки | `:476`; `study_session_chrome.dart:139-160`; `classic_study_app_bar.dart` |
| Результаты Initial и Retry раздельны | `initialResult` не пересчитывается; `retryResult` — активный раунд; два блока в `StudyResultsView`, «Не выполнялось» | `:226-267`; `study_session_chrome.dart:294-345,542-600`; `test/widget/study/study_results_phases_test.dart` |
| Retry-раунды агрегированы | `retryPhaseResult` суммирует `total`/`answered`/`correct`/`wrong`, `wrongCards` уникальны | `:242-290` |
| Suspended/buried исключены из Study | `isStudyEligible` (suspended или `buriedUntil > now`); очередь, счётчик и варианты — один набор; генераторы отсекают suspended | `study_queue.dart:25-46`; `deck_modes_sheet.dart:67-85`; `distractor_generator.dart`, `true_false_question.dart`; `test/unit/domain/study/study_eligibility_test.dart` |
| Classic: основной проход и повторы разделены | `mainQueue`/`_repeats`, фазы `main`/`repeats`/`waiting`/`completed` | `review_session_engine.dart` (шапка, `_applyOutcome`), `test/unit/ui/review_session_learning_queue_test.dart` |
| Повтор — по фактическому результату | решение по `outcome.state` (learning/relearning), не по кнопке | `review_session_engine.dart:349-399`; `IMPLEMENTATION_04` §3.2 подтверждён кодом |
| Undo восстанавливает очередь | `_Snapshot` (index, repeats, nextSequence, repeatSteps, shownAt); БД-компенсация до памяти | `review_session_engine.dart:302-311,402-431` |
| Прогресс прохода и повторов не смешивается | `ratedCount`/`total` — основной; `repeatSteps`/`pendingRepeatCount` — повторы | `review_session_engine.dart` (`ClassicCompletion`, `ReviewSessionState`) |
| Feed бесконечен | `PageView.builder` без `itemCount`; `ShuffleBag` лениво генерирует циклы; граница циклов без повтора при пуле > 1 | `feed_session_screen.dart`; `shuffle_bag.dart:108-145`; `test/unit/domain/feed/shuffle_bag_test.dart` |
| Идентичность посещения/reveal | `FeedVisit.index` + `Set<int> _revealed`; ключ `feed-card-visit-N` | `feed_session_engine.dart:14-51,238-259` |
| Warm-up только первый цикл, interleave каждый | `cycleIndex == 0 && _warmupIndices.isNotEmpty`; interleave в `_generateCycle` для всех циклов | `shuffle_bag.dart:131-142`; `session_builder.dart:98-113` |
| Time Budget ленты не сбрасывается циклами | один `Timer` экрана | `feed_session_screen.dart`; `test/widget/review/feed_session_screen_test.dart` |
| Match: suspended не участвует | `isMatchEligible` = `!suspended && …`; тот же предикат в счётчике | `match_game.dart:25-30,85`; `deck_modes_sheet.dart:84`; `test/widget/decks/deck_modes_match_suspended_test.dart` |
| Пара = `cardId` + сторона | `pair = a.cardId == b.cardId && a.isFront != b.isFront` | `match_game.dart:161-163` |
| Match: таймер и рекорд | `Stopwatch` + `Timer.periodic(100 мс)`; `saveIfBetter` строго лучшее | `match_screen.dart`; `lib/data/study/drift_match_best_store.dart:30-45`; `test/unit/data/study/match_best_store_test.dart` |
| Completion Undo: только «после последней оценки» | `canUndoCompletion = isCompleted && !_timeExpired && !_finishedEarly && undoCount > 0` | `review_session_screen.dart:727-731`; `test/integration/session_undo_after_completion_flow_test.dart` |
| Time Up и досрочный выход Undo не получают | те же guard-условия; Practice — `undoCount > 0` | `review_session_screen.dart`; `practice_session_screen.dart:349-362`; widget-тесты SM-013 |
| Time Budget после completion и Undo | `SessionTimeBudget` (срок), `_checkTimeBudget` в `_load`/`_undo`/`resumed`, `_applyTimeUp` идемпотентен | `session_time_budget.dart`; `review_session_screen.dart:281-346,401-447`; `test/unit/ui/session_time_budget_test.dart`; `test/integration/session_time_budget_undo_flow_test.dart` |
| Лимиты считают только FSRS-события | SQL: `scheduled_days IS NOT NULL`; «новая» = `actual_days IS NULL` | `drift_daily_usage_repository.dart:48-64`; `test/unit/data/review/daily_usage_repository_test.dart` |
| Learning/Relearning не классифицируются произвольно как новые | первый шаг новой карточки → `actual_days = NULL` (new); последующие шаги имеют `lastReview` → repeat | `drift_review_repository.dart` запись `actual_days`; `FsrsScheduler` ставит `lastReview`; ADR-019 §9 п.4 |
| Не смешиваются уникальные карточки, попытки и review events | `wrongCards` (уникальные) vs `wrongCount` (ответы); расход дня = FSRS-строки; активность = все строки; `retryPhaseResult.total` — плановые попытки, `answeredCount` — фактические | `study_session_controller.dart:242-290`; `statistics.dart` (сэмплы) |
| Адаптивность completion/конструктора | hero floor 340/445, компактная ветка, панель конструктора адаптивная | `session_completion_layout.dart`, `session_completion_view.dart`, `session_constructor_screen.dart`; `test/widget/review/completion_adaptive_rm03_test.dart`, `test/widget/session/session_constructor_adaptive_rm03_test.dart` |

---

## 7. Что намеренно не изменялось

1. **`SPEC.md`** — §0.3 SPEC и `docs/agent-prompt.md` §2/§5 прямо запрещают правку
   агентом; расхождения D-11 (A7.3, A6.3, A7.5/A7.7, A6.4, прогноз A7.2) требуют
   решения владельца, потому что речь идёт о продуктовом объёме и пользовательском
   сценарии, а не о технической формулировке. См. §9.
2. **Комментарии в коде и тестовом файле** (D-16…D-19), включая противоречие
   `session_keyboard.dart:18-22` с `ReviewSessionEngine.rate` (F-08) — это RM-20,
   а не документация проекта; менять их в RM-04 значило бы править `lib/`.
3. **Пометки «исторический снимок»** в `AUDIT_REPORT.md`/`TEST_MATRIX.md` (D-21,
   RM-21, P3) — не входят в критерии RM-04; статусы отчётов уже не читаются как
   текущие, потому что это зафиксировано в STATE и в `FINAL_REMEDIATION_PLAN.md`.
4. **`FINAL_REMEDIATION_PLAN.md`** — не переписан: только блок статуса у RM-04.
   Статусы остальных RM не менялись (RM-01/02/03/05 уже отмечены ранее).
5. **Новые ADR не создавались** — все уточнения легли аддендумами; ADR-082 (создан
   RM-02) не правился, поскольку уже описывает действующий контракт.
6. **Ничего не форматировалось массово**; правки — только в перечисленных файлах;
   line endings сохранены по каждому файлу.

---

## 8. Проверка ссылок и структуры

Проверено вручную по результатам правок:

- **Относительные ссылки в ADR** ведут на существующие файлы `docs/decisions/`:
  `ADR-079-classic-learning-requeue.md`, `ADR-044-feed-browse-mode.md`,
  `ADR-080-feed-infinite-shuffle-bag.md`, `ADR-081-undo-after-completion.md`,
  `ADR-082-classic-time-budget-deadline.md`, `ADR-032-test-and-typing-modes.md`,
  `ADR-016-feed-mode.md` (используется в ADR-044). Файлов с такими именами нет только
  среди несуществующих — все проверены листингом каталога.
- **Ссылки на отчёты** (`IMPLEMENTATION_03…`, `IMPLEMENTATION_RM01/RM05`,
  `IMPLEMENTATION_07_MATCH.md`) существуют; путь `Redesign/session_modes_audit/…`
  указан от корня репозитория.
- **Ссылка в `FINAL_REMEDIATION_PLAN.md`** на
  `IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md` — файл создан этим отчётом.
- **Номера ADR** в текстах правок: 008, 016, 019, 025, 032, 033, 044, 079, 080, 081,
  082 — все есть в репозитории (нумерация без пропусков 1…82). Новых номеров не
  вводилось.
- **Markdown-структура**: аддендумы — отдельные `##`-разделы в конце файла, таблицы с
  шапкой и `|---|`, ни одна правка не разрывает существующий список/таблицу. Заголовки
  ADR и порядок разделов сохранены; исторические разделы не переставлены.
- **`SPEC.md` не затронут** — ни один байт (проверено `git status`).

---

## 9. Оставшиеся противоречия и продуктовые вопросы

Статусы — по `FINAL_REMEDIATION_PLAN.md`; ни один не объявляется закрытым.

| № | Вопрос | Статус | Что нужно |
|---|---|---|---|
| D-11 | `SPEC.md` A7.3 (старая свайп-лента с оценками/авто-продвижением/«Паузой»), A6.3 (MVP = 3 режима при 7 реализованных), A7.5/A7.7 (post-MVP, но работают), A6.4 (настройки сессии — живут в конструкторе; прогноз A7.2 скрыт по ADR-045) | **открыт, только владелец** (RM-19) | правка SPEC владельцем; техническое поведение уже зафиксировано ADR-044/080, ADR-032/033, ADR-045/018 |
| F-08 / RM-06 | `ReviewSessionEngine.rate` и `PracticeSessionEngine.rate` не гейтят `revealed`, а `session_keyboard.dart` обещает обратное | открыт (P2) | решение: гейт в движке либо исправление комментария и CL-29 |
| F-04 / RM-07 | `_playHaptic`/`ref.read` после `await rate` без проверки `mounted` | открыт (P2) | `if (!mounted) return` + тест с `Completer` |
| F-07 / RM-08 | `ReviewSessionEngine.start` не фильтрует `suspended` для prebuilt (Feed фильтрует) | открыт (P2) | defense-in-depth + тест |
| F-05 / RM-10 | `MatchScreen._reloadGame` не ловит ошибку `cardsByDeck` | открыт (P3) | try/catch + сообщение |
| F-06 / RM-11 | `elapsed_ms` повторного шага включает ожидание | открыт (P3) | обновлять `_shownAt` при предъявлении повтора либо задокументировать семантику |
| F-09 / RM-09 | Learning-шаги новой карточки расходуют `1 new + N repeat`; Study-режимы не ограничивают очередь лимитом | **продуктовый вопрос открыт**; семантика зафиксирована в ADR-019 §9 и `KNOWN_LIMITATIONS` L88 | решение владельца: (A) оставить и задокументировать, (B) считать шаги «одной новой», (C) ограничивать Study лимитом |
| F-10 / RM-12 | `buried` фильтруется в пуле конструктора, но не в ленте из колоды | **продуктовый вопрос открыт** (сценарий невоспроизводим: UI не пишет `buriedUntil`) | единое правило в ADR-080/044 |
| F-11 / RM-13 | leech-счётчик считает все `mode`, weak topics — только FSRS-события | **продуктовый вопрос открыт**; расхождение зафиксировано в ADR-018 §7 аддендуме и ADR-025 | решение владельца о семантике «сложности» |
| F-12 / RM-14 | `_ticker` 100 мс перестраивает экран Match с `fitFontSize` | открыт (P3) | профилирование и кэш размеров при подтверждённом jank |
| F-13/F-17 / RM-15 | медиа читаются на весь пул; `ShuffleBag._cycles` не ограничен | открыт (P3); оценка памяти зафиксирована в аддендуме ADR-080 | ограниченный кэш циклов и/или ленивая загрузка медиа при требовании «многочасовая лента» |
| RM-16 | Пробелы тестов TG-01…TG-18 | частично: TG-01/TG-02/TG-12/TG-13 закрыты RM-01/RM-02/RM-03, TG-09 частично RM-05; остальные открыты | тесты по `TEST_COVERAGE_REVIEW.md` |
| RM-20 | Комментарии в коде D-16…D-19 | открыт (P2), D-20 закрыт RM-03 | правка `lib/` отдельным этапом |
| RM-21 | Пометки «исторический снимок» в `AUDIT_REPORT.md`/`TEST_MATRIX.md` | не сделан (P3) | одна строка в шапку каждого файла |
| L292 | Ветка `FeedEndCompletion`/`allowSheetScroll: false` недостижима из UI; низкие окна не покрыты | зафиксировано как ограничение | тест/возврат в UI — только по решению о «конце ленты» |
| L293 | Нет разбивки Retry по раундам; нет Undo на экране итогов Study | зафиксировано (граница RM-05) | продуктовое решение |
| Процесс | `docs/agent-prompt.md` §4/§6 требуют коммит и обновление STATE после каждого шага; восемь этапов SM и RM шли без коммитов | зафиксировано в STATE | решение владельца о коммитах |

---

## 10. Новые наблюдения RM-04 (вне кода, к сведению следующих этапов)

1. **`FeedEndCompletion` и ветка `allowSheetScroll: false` не создаются production-путём.**
   `SessionCompletionView` вызывается только из `feed_session_screen.dart`,
   `practice_session_screen.dart` и дважды из `review_session_screen.dart`; ни один
   вызов не передаёт `allowSheetScroll: false`, а `FeedEndCompletion` не конструируется
   нигде в `lib/`. Поэтому «ограничение Feed End на низких окнах», которое упоминается
   в RM-03 §19, — риск **компонента**, а не сценарий пользователя. Зафиксировано как
   L292 с этой оговоркой; `lib/` не менялся.
2. **`session_builder.build` doc-комментарий противоречит коду** («фильтры → разминка →
   интерливинг → перемешивание» против фактического shuffle→interleave) — D-17 всё ещё
   открыт, это комментарий в `lib/` (RM-20).
3. **`lib/domain/review/daily_limits.dart:9-12`** по-прежнему не говорит, что читаются
   только FSRS-строки (D-18); фактический контракт задокументирован в ADR-019 §9 и
   `AGENTS.md`, но комментарий в коде отстаёт.
4. **`docs/agent-prompt.md` §6** («коммит после каждого зелёного шага») не выполнен ни
   для одного из восьми этапов SM и RM; это процессное расхождение, а не дефект кода, и
   в RM-04 не исправлялось (промпт — источник процесса, его правка не в области задачи).

---

## 11. Git-состояние после работы

| Параметр | До | После |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b…` | `main` / `c00a46b…` (не менялись) |
| `git status --porcelain` | **511** | **518** |
| `M` (tracked) | 114 | **121** |
| `??` (untracked) | 397 | **397** |
| Staged | 0 | **0** |
| Удалённые / переименованные | 0 / 0 | 0 / 0 |
| `git diff --stat` | 114 files, 17 904 ins, 5 781 del | **121 files, 18 287 ins, 5 794 del** |
| Коммиты / push | нет | нет; `git add`, `reset`, `clean`, `stash`, массовый `checkout` не вызывались |

Прирост — ровно **7 новых `M`**: шесть ранее чистых ADR (`ADR-008`, `ADR-018`,
`ADR-019`, `ADR-025`, `ADR-032`, `ADR-044`) и `journal/KNOWN_LIMITATIONS.md`.
`AGENTS.md`, `journal/STATE.md`, `ADR-033` уже были `M` до этапа (правки — поверх
пользовательских хунков). `ADR-079`, `ADR-080`, `ADR-081` уже были `??` (новые файлы
этапов SM), поэтому правка в них не изменила счётчик `??`. Каталог `Redesign/` целиком
untracked и показывается одной строкой, поэтому этот отчёт и
`FINAL_REMEDIATION_PLAN.md` счётчик не изменили.

### 11.1. Собственные изменения RM-04 (отдельно от ранее существовавших)

Документы (10 правок + 1 новый файл):

1. `docs/decisions/ADR-008-classic-session.md` — шапка + аддендум;
2. `docs/decisions/ADR-018-session-constructor.md` — шапка + аддендум;
3. `docs/decisions/ADR-019-statistics-and-settings.md` — §9 аддендум;
4. `docs/decisions/ADR-025-practice-mode.md` — аддендум;
5. `docs/decisions/ADR-032-test-and-typing-modes.md` — аддендум;
6. `docs/decisions/ADR-033-match-and-true-false.md` — уточнение (файл уже был `M`);
7. `docs/decisions/ADR-044-feed-browse-mode.md` — шапка + аддендум;
8. `docs/decisions/ADR-079-classic-learning-requeue.md` — аддендум (файл уже был `??`);
9. `docs/decisions/ADR-080-feed-infinite-shuffle-bag.md` — аддендум (уже `??`);
10. `docs/decisions/ADR-081-undo-after-completion.md` — аддендум (уже `??`);
11. `AGENTS.md` — три правки (уже `M`);
12. `journal/KNOWN_LIMITATIONS.md` — L20/L40/L88 + L292/L293;
13. `journal/STATE.md` — сводная запись RM-04 (уже `M`);
14. `Redesign/session_modes_audit/final/FINAL_REMEDIATION_PLAN.md` — блок статуса RM-04;
15. `Redesign/session_modes_audit/final/IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md` — **новый** (этот отчёт).

Код, тесты, `integration_test/`, схема БД, миграции, `SPEC.md`, runtime-конфигурация —
не менялись. Остальные сотни `M`/`??` — ранее существовавшие пользовательские
изменения REDESIGN/CF/SM/RM; RM-04 их не перезаписывал.

---

## 12. Подтверждение отсутствия изменений production-кода

- **`git status`**: ни одного нового пути под `lib/`, `test/`, `integration_test/`,
  `drift_schemas/`, `pubspec.yaml`; множества `M`/`??` в этих каталогах не изменились
  по составу (только счётчик `M` вырос за счёт документов, §11).
- **mtime-проверка**: файлов под `lib/`, `test/`, `integration_test/` с временем
  изменения позже начала сессии — **0**.
- **`git diff --stat -- lib test integration_test`** — те же пользовательские файлы,
  что и до этапа; новых хунков нет.
- `fvm flutter test` / `fvm flutter analyze` в RM-04 **не запускались**: поведение не
  менялось, а ни один тест не читает ADR/AGENTS/STATE (проверено поиском по `test/`:
  упоминания `ADR-` есть только в комментариях, файлов документации тесты не
  разбирают). Заявлять результаты прогона, которого не было, нельзя — поэтому здесь
  указан именно факт отсутствия прогона и причина.

---

## 13. Следующие шаги (не выполнялись в этой сессии)

1. RM-06/RM-07/RM-08 — малые правки движков (P2), каждая с тестом.
2. RM-09/F-09, F-10, F-11 — решения владельца; после решения — ADR/AGENTS и тесты.
3. RM-19 — правка `SPEC.md` владельцем (A7.3, A6.3, A7.5/A7.7, A6.4).
4. RM-20 — комментарии в коде D-16…D-19 (отдельный этап с правкой `lib/`).
5. RM-21 — пометки «исторический снимок» в `AUDIT_REPORT.md`/`TEST_MATRIX.md`.
6. RM-16 — остаточные пробелы тестов TG-03…TG-18 (по приоритетам
   `TEST_COVERAGE_REVIEW.md`).

---

## 14. Приложения

- Аудит-таблица расхождений — §4 (формат «документ → утверждение → факт → источник →
  действие»).
- Сводка замен и аддендумов — §5.1, §5.2.
- Проверенные контракты — §6.
- Открытые вопросы со статусами — §9.
- Исходные документы: `FINAL_INTEGRATION_AUDIT.md`, `CROSS_MODE_CONTRACT_MATRIX.md`,
  `DOCUMENTATION_CONSISTENCY.md`, `FINAL_REMEDIATION_PLAN.md`,
  `TEST_COVERAGE_REVIEW.md`.
