# STATE — текущее состояние CardFlow

**2026-12-11/12 (ADR-097: длинные вопросы в Ленте, изображения и LaTeX в
предпросмотре генерации):**
Три дефекта диагностированы пробами и данными production-БД, исправлены на
уровне архитектуры:

1. **Лента.** `FeedTextBlock` строился с `NeverScrollableScrollPhysics` —
   длинный вопрос читался только в листе «Читать целиком». Теперь текст
   прокручивается на месте (архитектура `_CardBody` из «Классики»): постоянный
   `Scrollbar` при переполнении, градиенты у кромок, `NeverScrollable` для
   короткого текста (свайп по карточке листает ленту как раньше), передача жеста
   за край в `onNavigate → _goTo`, постоянный резерв `textScrollGutter` (нет
   layout shift), сброс позиции для новой карточки/ответа. `mediaGeometry`
   измеряет текст с тем же резервом.
2. **Изображения.** Причина «почти все не отображаются» — две: (а) черновик/P7
   хранит **путь**, а не байты, и предпросмотр показывал ошибку загрузки;
   теперь `localPath` дочитывается через `MediaStore` (`PreviewImageBytes`,
   FIFO 24, loading/error/retry, защита от гонки ответов) — тем же каналом, что
   импорт; (б) массовое отсутствие в свежих прогонах: Commons-схемы почти все
   SVG (принимаем при растровом `thumburl`), порог релевантности `0.34` был
   строже трети (`1/3 = 0,3333 < 0,34` → теперь ровно `1/3`), бюджет стадии
   считался суммой длительностей и при конкурентности 3 тратился втрое быстрее
   (теперь дедлайн по стенным часам).
3. **LaTeX.** Предпросмотр не имел рендерера вовсе (только plain-text
   `TextField`) — добавлен блок «Как будет в карточке» на **общем**
   `CardContentView` (`generatedCardForPreview`, живой рендер). `\text{кириллица}`
   верхнего уровня рисуется обычным `Text` (`splitLatexFormulaText`), формула
   только из текста — текстом; разбор ограничен верхним уровнем формулы, иначе
   производственные `U_{\text{ф}}`/`\frac{A_{\text{ок}}}{…}` распадались на
   невалидные куски (блокер, найденный независимым аудитом и исправленный до
   релиза). `hasBrokenLatex` помечает **сломанную сторону**; битая формула не
   ломает карточку.

Новые тесты: `feed_text_scroll_test` (11), `latex_formula_parts_test` (14),
`latex_broken_test` (2), `generation_preview_math_test` (12),
`generation_preview_image_local_path_test` (8) + дополнения
(`image_relevance_test` +4, `wikimedia_image_provider_test` +3,
`image_stage_test` +1, `feed_session_screen_test` +1) — 56 проверок. Целевой
набор — **2366 passed**; полный офлайн-прогон — **5700 passed, 19 skipped, 0 failed** (13:24); `analyze`
0 issues; `dart format` 0 changed. Независимый аудит (4 read-only аудитора)
нашёл 1 блокер и 6 значимых замечаний — все исправлены и покрыты тестами.
Отчёт: `TEZO_FEED_PREVIEW_RENDERING_FIX_REPORT.md`, решение —
`docs/decisions/ADR-097-feed-long-text-and-preview-rendering.md`, ограничения —
L309–L312.

**Фиксация и релиз.** `git.exe` исчезал с машины в середине работы (FVM падал
с `✗ Git is not installed`), поэтому ворота выполнялись закреплённым SDK
напрямую (`fvm\versions\3.47.9\bin\flutter.bat`); к концу сессии установка git
завершилась (2.56.1) — изменения зафиксированы **7 коммитами** и отправлены:
push `94d877aa..fc89e733` (`fc89e733` — `chore(audit): пробы диагностики и
визуальной проверки итерации`), CI run
[`48888481555`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/48888481555)
— **9/9 success** (format+analyze, test ubuntu/windows/macos, build
linux/windows/android/ios/macos; macOS-раннер на этот раз доступен).
Release APK (JDK найден в `C:\Program Files\Android\openjdk\jdk-21.0.8`,
JAVA_HOME задан для сборки):
`build/app/outputs/flutter-apk/app-release.apk`, **110 282 293 B** (105,2 MiB),
SHA-256 `BDE212346BE429D2292226B1E9B31CBF232373C77CCF25E3AAB03A6A02B76AE9`,
package `ru.example.cardflow`, 1.0.10+12, minSdk 24, targetSdk 36, подпись
**Android Debug** (L307). Установлен на эмулятор (AVD `tezo`, API 37) поверх
удалённой старой сборки, запущен: процесс жив, `topResumedActivity =
ru.example.cardflow/ru.example.tezo.MainActivity`, в logcat нет
`FATAL EXCEPTION`; экран «Мои колоды» отрисован. Финальное рабочее дерево:
изменённых файлов нет, только сторонние untracked (`*.dsh-*`, отчёты и
`orchestration/ORCH2_*` прошлых сессий).

**2026-12-11 (финальный релиз 1.0.10+12: APK собран, CI — macOS внешний блокер):**
Финальная сборка после промптов Claude. Полный Windows-прогон:
**5642 passed, 10 skipped, 0 failed** (9:18); coverage **90.6%** (порог 80%);
`flutter analyze` — 0 issues. APK: `build/app/outputs/flutter-apk/app-release.apk`,
**110 183 917 B**, SHA-256 `C8F602F6697F938FAF043FF3ED734E5B46494A0A83AA7A715CCA11507435DDC9`,
package `ru.example.cardflow`, versionCode **12**, versionName **1.0.10**, minSdk 24,
targetSdk 36, label TEZO; подпись — **Android Debug** (L307, не для магазина).
В проде: `intent-router-v2`, `critic-v4`, `image-stage-v2`,
`PromptRulePrecedenceBuilder` v2; база — `gen-ru-v13`. Live-бюджет обеих фаз —
ledger **¥0.2955** + микропробы ≈¥0.004 (**≈¥0.299** из ¥0.5).
Push `3b61c438` (5 коммитов: промпты, builder v2, decisions/evidence, версия,
форматирование). CI run
[`48845354739`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/48845354739):
`format+analyze`, `test ubuntu`, `test windows`, `build linux/windows/android` —
**success**; `test macos`, `build macos`, `build ios` — **cancelled до назначения
раннера** (внешний блокер, L308). Не коммитились `.dsh-*` (диагностика/личный PDF)
и сторонние неотслеживаемые отчёты прошлых сессий.

**2026-12-11 (builder Claude v2: S6 10/10 — принят в production):**
Вторая версия `PromptRulePrecedenceBuilder` (сессия 6) установлена вместо
откаченной первой. Ключевые изменения: примеры ХОРОШО/ПЛОХО (`F=ma` против
`F=5 Н`), структурные цифры (`^2`, `_0`, `1/2`) разрешены, единицы
(В, А, Н, Дж, К, моль) и химические реакции запрещены, капс-напоминание
в конце, ELI5 в formula mode не добавляет пояснения в `back`.
Интеграционная правка: напоминание вынесено из-под
`if (!includeBaseTemplate) return`, иначе production `<rules>` его не получал.
Артефакты: `build/prompt_rule_precedence_builder.claude_v2.dart` (версия
владельца байт-в-байт), `...claude_v2.installed.dart` (production-копия),
`build/pv3_s6_rules.txt`. Офлайн — **60 тестов** зелёные; `flutter analyze` —
0 issues; полный набор — **5642 passed, 10 skipped, 0 failed** (exit 0, 8:02;
лог `.dsh-prompt-upgrade-builder-v2-full.log`). Live S6 `pv3_s6`:
**10/10 accepted**, rejected 0, gate 0, ¥0.078085, 4 вызова; `back` — чистые
формулы со структурными индексами, без единиц. Остаточное наблюдение:
4 формульных факта повторяются разными вопросами, `duplicates_removed=0`,
отдельного вызова critic в прогоне нет. Решения: D-PROMPT-05 в
`orchestration/PROMPT_UPGRADE_DECISIONS.md`, D-055 в
`orchestration/orch3/ORCH3_DECISIONS.md`. Первая версия билдера остаётся
отклонённой (D-PROMPT-04/D-054). Коммитов/push нет.

**2026-12-11 (миграция промптов Claude: router/critic/image-stage приняты, билдер откачен):**
Пост-ORCH3. `intent-router-v2`, `critic-v4`, `image-stage-v2` заменены по одному
с офлайн- и live-проверками; `PromptRulePrecedenceBuilder` Claude **отклонён и
откачен** (S6 0/10 accepted, числа в `back`, блок НАПОМИНАНИЕ не доставлялся
при `includeBaseTemplate=false`; исторический baseline старого билдера — 15/20).
Решение и бюджет — `orchestration/PROMPT_UPGRADE_DECISIONS.md` (D-PROMPT-01…04;
в `orchestration/orch3/ORCH3_DECISIONS.md` добавлен указатель D-054). Live:
S1 ¥0.031724, S6 ¥0.110351 + ¥0.075323, микропробы ≈¥0.004 — всего ≈¥0.221
из ¥0.5. Офлайн: целевые 162 теста; `flutter analyze` — 0 issues; полный
`--exclude-tags golden,live` — **5638 passed, 10 skipped, 0 failed** (exit 0,
лог `.dsh-prompt-upgrade-full-test2.log`). Коммитов/push нет; рабочее дерево
владельца не перезаписывалось, кроме перечисленных файлов.

**2026-12-07 (RM-20 · D-16…D-19: комментарии согласованы; RM-20 закрыт):**
RM-20 выполнен как этап только комментариев. HEAD `c00a46b` не менялся;
коммитов/push нет; runtime-код, тесты, SQL, `SPEC.md`, ADR, `AGENTS.md` и
`KNOWN_LIMITATIONS.md` не менялись; полный тестовый прогон не запускался
(изменений поведения нет), analyzer — `No issues found` (exit 0).
1. **D-16.** `lib/domain/review/review.dart` — убрано ложное обещание
   «Конструктор добавит своё значение в итерации 6»: конструктор — инструмент
   (SPEC A7.1), своего `mode` не имеет, выбирает `classic`/`feed`, а
   происхождение плана различает `SessionOrigin.constructor`.
2. **D-17.** `lib/domain/session/session_builder.dart` — DartDoc `build`
   приведён к фактическому порядку: фильтры → базовый порядок → разминка →
   перемешивание → интерливинг → лимит (ADR-018 §2).
3. **D-18.** `lib/domain/review/daily_limits.dart` — DartDoc `DailyReviewUsage`
   теперь говорит, что читаются только FSRS-строки
   (`scheduled_days IS NOT NULL`); тренировки (practice/Retry/future-due Study)
   расход дня не увеличивают, `mode` — не критерий; внутри FSRS-строк
   `1 new + N repeat` (ADR-019 §9/§10).
4. **D-19 — уже исправлен ранее (RM-06).** Гейт `revealed` в
   `ReviewSessionEngine.rate`/`PracticeSessionEngine.rate`; комментарий
   `session_keyboard.dart` не менялся. D-20 закрыт RM-03 (вне D-16…D-19).
5. **Git.** 535 → 537 porcelain entries (+`M review.dart`, +`M daily_limits.dart`),
   0 staged; `session_builder.dart` уже был ` M`, его пользовательские hunks
   сохранены. Кодовая дельта `git diff --stat` +16/−5 — только `///` строки;
   итоговый +21381/−5851 включает запись STATE (+34 строки).
   `git diff --check` по целевым файлам — exit 0; полный — те же 8
   pre-existing замечаний. Отчёт:
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM20_D16_D19_COMMENTS.md`;
   статус RM-20 внесён в `FINAL_REMEDIATION_PLAN.md`.
6. **Границы.** `SPEC.md` (D1–D4 RM-19A) не менялся; RM-19 (D5–D15) открыт;
   ребрендинг CardFlow → TEZO не начинался.

RM-20 закрыт по D-16…D-19. Следующий шаг — отдельная задача ребрендинга TEZO
(после RM-20 и до RM-21), затем RM-21; в этой сессии не начинать.

**2026-12-07 (RM-19A · D1–D4 утверждены и внесены в SPEC; RM-19 открыт):**
RM-19A выполнен как документационный этап. HEAD `c00a46b` не менялся;
коммитов/push нет; `lib/`, `test/`, `integration_test/`, SQL, ADR не менялись;
тесты не запускались (production не менялся).
1. **Утверждение.** Владелец 7 декабря 2026 утвердил D1–D4: все 8 пунктов листа
   режимов в MVP (3 самостоятельных режима + 4 типа тренировки + 1 инструмент);
   «Лента» — свободный бесконечный просмотр ADR-080 без FSRS; «Тренировка» —
   MVP (ADR-025); Study-режимы (Тест/Ввод/Верно-Неверно/Подбор пар) — MVP
   (ADR-032/033).
2. **SPEC.** Изменены 0.1, 0.2, A1.5, A6.3, A6.4, A7.1, A7.3, A7.5, A7.7,
   A7.19, A7.20; добавлены A7.21/A7.22; обновлены B2/B3. A7.2 не менялся (это
   «Классический»; D2 относится к A7.3). SPEC hash до: `29d7a0b0…` (= HEAD);
   после: `77070c97…`.
3. **Отчёт.** `Redesign/session_modes_audit/final/IMPLEMENTATION_RM19_D1_D4.md`
   (12 разделов); в `RM19_SPEC_ALIGNMENT_AUDIT.md` добавлен §14 «Утверждённые
   владельцем решения D1–D4» с датой, смыслом, разделами, П-XX, evidence и
   открытыми D5–D15.
4. **Классификация.** Классический/Лента/Тренировка — самостоятельные режимы;
   Тест/Ввод ответа/Подбор пар/Верно-Неверно — типы тренировки; Конструктор —
   инструмент. «Восемь режимов» в SPEC не утверждается.
5. **Границы.** D5–D15 не утверждены и не внесены; устаревшие положения A6.3
   (шестерёнка, карточки, toolbar), A7.2 (прогноз/«Отложить»/«Флаг»),
   0.1/0.2/A7.17 (пиявки), A2/A6.1/A6.2, A4, A8, A10 сохранены намеренно.
   Их правка — отдельный этап после решения владельца.
6. **Git.** 533 → 534 porcelain entries (добавлен `M SPEC.md`), 0 staged;
   остальные существовавшие `M`/`??` не перезаписывались; `STATE.md` дополнен
   этой записью. `git add .`, reset/clean/stash, коммиты/push не выполнялись.

STOP GATE: D1–D4 внесены; RM-19 **не закрыт** — D5–D15 открыты. Следующий шаг:
решение владельца по D5–D15; RM-20/RM-21 не начинать.

**2026-12-07 (RM-16 · остаточное тестовое покрытие TG-* закрыто):**
RM-16 закрыт. Ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` не
менялся; коммитов/push нет; все изменения REDESIGN-04…30, CF-39/CF-40,
SM-001…SM-013 и RM-01…RM-15 сохранены.
1. **Остаток.** После RM-12/RM-15 и Match-части RM-14 закрывать оставалось
   TG-08, TG-09 (дополнение), TG-10 (не-Match), TG-11 (не-Match), TG-14
   (политика) и TG-18. TG-07/TG-17 (Feed), Match-часть TG-10/TG-11,
   TG-01…TG-06, TG-12, TG-13, TG-15 и TG-16 не дублировались: они закрыты
   SM/RM-01…RM-15 (подтверждено существующими тестами).
2. **Cross-mode (TG-08/TG-09).** Новые
   `test/integration/cross_mode_contract_flow_test.dart` и
   `test/integration/study_undo_statistics_flow_test.dart` на реальной Drift-БД
   и production-графе: одна история Тест → Retry → Classic → статистика →
   лимиты (`review_logs` + `StatisticsSnapshot` + `DailyReviewUsage`), и
   снимок статистики до/после Retry и Undo. Production не менялся; оба теста
   characterization, ошибок контракта нет.
3. **Одновременные сессии (TG-18).**
   `test/integration/concurrent_sessions_flow_test.dart`: две сессии
   одновременно пишут по разным карточкам — обе FSRS-записи целы, расход и
   статистика видят обе, Undo одной не трогает вторую. Одновременная оценка
   одной карточки продуктово не определена и намеренно не закреплялась.
4. **Адаптивность (TG-10/TG-11).** 18 новых тестовых случаев: completion
   1536×1152 (+1); лента 320×720 и 1536×1152 (+2); Study-вопросы
   Тест/Ввод/Верно-Неверно × 320@100/130 и 1536×1152 (+9,
   `study_modes_adaptive_rm16_test.dart`); тренировка 320×720 @100/130/150
   (+3); матрица итогов Study расширена 1536×1152 @100/130 (2 точки).
   Проверяется отсутствие overflow, колонка 880, hit-test и реальные нажатия.
5. **TG-14.** Golden-тестов не добавлялось: действует зафиксированная политика
   L6/ADR-045 («golden нет, UI-регрессии — геометрией и `takeException`»),
   CI-guard `test/guards/ci_pdfium_test.dart:145` требует
   `--exclude-tags golden,live`. TG-14 закрыт как политика, а не пробел тестов.
6. **Baseline.** Integration/unit целевой набор (6 файлов) — **82 passed**;
   widget/unit (9 файлов) — **97 passed**; изменённые 4 файла до правок —
   **37 passed**; полный прогон после RM-12 — **4853 + 1 skipped**.
7. **Characterization.** Новые сценарии уже работали корректно. При первом
   запуске исправлены только ожидания тестов (Again у review-карточки →
   `relearning`, Good → `review`; record-сравнение списка), production не
   менялся; assertions не ослаблены.
8. **Проверки.** Новые/изменённые 8 файлов — **55 passed**; integration/unit
   целевой (9 файлов) — **85 passed**; widget/unit (12 файлов) — **176
   passed**; регрессия Match/Feed/session builder (18 файлов) — **277 passed**;
   Classic/Study/статистика (19 файлов) — **271 passed**; SM-контракты
   (10 файлов) — **106 passed**; TG-03, leech, Match adaptive/ticker,
   Feed long-session/precache и `review_session_engine` — зелёные. Полный
   офлайн-прогон — **4871 passed + 1 skipped, 0 failed**, exit 0; `fvm flutter
   analyze --no-pub` — **No issues found!**, exit 0; `dart format` по 8
   изменённым файлам — 6 changed, повтор 0.
9. **Документы.** `IMPLEMENTATION_RM16_RESIDUAL_TG.md` (новый, 15 разделов);
   `TEST_COVERAGE_REVIEW.md` §7 — точечная запись RM-16 (таблица TG, исторические
   findings сохранены); `FINAL_REMEDIATION_PLAN.md` — RM-16 «ЗАКРЫТО» +
   исторический статус; этот STATE. `SPEC.md`, ADR, `AGENTS.md` и
   `KNOWN_LIMITATIONS.md` не менялись.
10. **Git.** 533 porcelain entries (123 `M`, 410 `??`; было 529/406), 0 staged,
    0 удалений; прирост `??` — 4 новых тестовых файла. `git add .`,
    reset/clean/stash и массовый checkout не выполнялись; коммитов/push нет.

STOP GATE: RM-16 закрыт; весь исходный состав TG-01…TG-18 закрыт (TG-14 — как
политика, TG-18 — с оговоркой об одной карточке); SM/RM-покрытие не
дублировалось; production-код не менялся; полный офлайн-прогон — **4871 passed + 1 skipped, 0 failed**, exit 0;
остаток RM-16 и другие RM (19/20/21) не начинались; коммитов/push нет.

**2026-12-07 (RM-12 · F-10 закрыт: вариант A — Feed не ограничивается `buriedUntil`):**
RM-12 закрыт. Ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` не
менялся; коммитов/push нет; все изменения REDESIGN-04…30, CF-39/CF-40,
SM-001…SM-013 и RM-01…RM-15 сохранены.
1. **Решение владельца.** 7 декабря 2026 года подтверждён **вариант A**:
   Feed — самостоятельный режим свободного просмотра, `buriedUntil` не
   ограничивает показ карточек. Правило действует для **обеих** точек входа:
   ленты из колоды (`FeedSessionEngine.buildBrowseQueue`) и prebuilt-плана/плана
   конструктора (`SessionBuilder`, `SessionMode.feed`).
2. **Исходная асимметрия.** До решения лента из колоды показывала `buried`, а
   лента из конструктора — нет (`SessionBuilder._matches` фильтровал `buried`
   для обоих режимов); Classic `prebuilt` был закрыт технической частью RM-12
   от 2026-12-06 (`ReviewSessionEngine._isBuried`).
3. **Production (1 файл).** `session_builder.dart`: фильтр `buried` применяется
   только при `config.mode == SessionMode.classic`; граница та же (`isAfter`).
   `FeedSessionEngine` не менялся — оба входа уже фильтровали только
   `suspended`. Новый глобальный предикат не вводился; `isStudyEligible`/
   `studyEligibleCards`, `ReviewQueue`, Study, Practice, Match и защита RM-08
   не трогались.
4. **RED.** `session_builder_test`, группа «F-10 (решение A): buried в пуле
   ленты» (+8 тестов): **43 passed / 8 failed**, exit 1 (Expected
   `{ok, buried-future}` vs Actual `{ok}`; F10-4 `{b1, b2, b3}` vs `{b3}`;
   F10-7 `{at-boundary, after-boundary}` vs `{at-boundary}`). Одно падение было
   ошибкой теста (порядок `_baseOrder`), исправлено на сравнение множеств.
5. **GREEN.** `session_builder_test` — **51/51**, exit 0 (+8 к базе 43);
   вместе с лентой — **88 passed**, exit 0.
6. **Characterization.** Оба входа ленты уже соответствовали решению A:
   `feed_session_engine_test` «F-10 (решение A)» (+7 тестов: F10-1, F10-3,
   F10-4, F10-5, F10-6, F10-7, `suspended`) и `feed_session_flow_test`
   «F10-1/F10-8» (+1, реальная drift-БД, инвариант отсутствия FSRS).
7. **Сохранённые ограничения.** ReviewQueue/Study/план Classic конструктора
   продолжают исключать `buriedUntil > now`; Practice/Match без изменений;
   `suspended` ≠ `buried` (в ленте `suspended` по-прежнему исключён);
   `DeckModeAvailability` и `due_cards` не менялись; RM-15 не откатывался.
8. **Проверки.** Baseline 8 файлов — **181 passed**, exit 0; широкая целевая
   регрессия 16 файлов — **210 passed**, exit 0; RM-08
   (`review_session_engine_test`) — **38/38**; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4853 passed,
   1 skipped, 0 failed**, exit 0; `fvm flutter analyze --no-pub` —
   **No issues found!**, exit 0; `dart format` — 4 файла, 3 changed, повтор
   0 changed.
9. **Документы.** Аддендумы ADR-044 §1 (2026-12-07) и ADR-080 (2026-12-07);
   `IMPLEMENTATION_RM12_F10.md` — статус «ЗАКРЫТ» + §11 «Решение владельца и
   окончательное закрытие F-10»; итоговый отчёт
   `IMPLEMENTATION_RM12_F10_DECISION_A.md`; `FINAL_REMEDIATION_PLAN.md` —
   RM-12 «ЗАКРЫТО», RM-15 «ЗАКРЫТО», RM-16 «открыт частично»;
   `TEST_COVERAGE_REVIEW.md` §7 (F10-1…F10-8, без дублирования TG-07/TG-17);
   `KNOWN_LIMITATIONS.md` — L294. `SPEC.md` и `AGENTS.md` не менялись.
10. **Git.** 529 porcelain entries (123 `M`, 406 `??`, 0 staged, 0 удалений);
    `git diff --cached` пуст; коммитов/push нет.

STOP GATE: RM-12 / F-10 закрыт (вариант A); Feed разрешает buried-карточки в
обеих точках входа; prebuilt Classic сохраняет защиту RM-08; ReviewQueue/Study
продолжают исключать buried; RM-15 остаётся закрытым; RM-16 **не закрыт**
(только Feed-части TG-07/TG-17 и ранее Match-части TG-10/TG-11); остаток RM-16
и другие RM не начинались; коммитов/push нет.

**2026-12-06 (Пакет 1 Feed · RM-12 частично, RM-15 закрыт, Feed-части TG-07/TG-17 закрыты):**
Пакет 1 batching-аудита выполнен. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01…RM-14 сохранены.
**RM-12 не закрыт** — продуктовое правило F-10 для ленты ожидает решения
владельца. **RM-16 целиком не закрыт** — закрыты только Feed-части TG-07/TG-17
(и ранее, RM-14, Match-часть TG-10/TG-11).
1. **F-10: асимметрия подтверждена по коду и тестам.** `ReviewQueue`,
   `SessionBuilder` (оба режима), Study и `DeckModeAvailability` исключают
   `buriedUntil > now`; лента из колоды (`buildBrowseQueue`) и лента `prebuilt`
   — нет; Practice/Match не исключают осознанно (ADR-025/ADR-033). Сценарий
   достижим: ZIP-импорт пишет `buried_until`
   (`zip_deck_archive_codec.dart:369,792` → `drift_deck_transfer_service.dart:263`),
   редактирование карточки сохраняет значение
   (`drift_card_repository.dart:220`); UI-записи («Отложить», A7.2) нет.
2. **Независимая defense-часть Classic выполнена.** `ReviewSessionEngine.start`
   не доверяет `prebuilt`-плану и по `buried` (как RM-08 по `suspended`):
   условие `_isBuried` + helper с той же границей, что в `ReviewQueue`
   (`isAfter`, не `isAtSameMoment`). RED: **35 passed / 3 failed**, exit 1
   (Expected 1/0/2 vs Actual 2/2/3); GREEN: **38/38**, exit 0 (+4 теста, база
   34). `isStudyEligible`/`studyEligibleCards`, `FeedSessionEngine`,
   `SessionBuilder`, `ReviewQueue`, Practice/Match не менялись.
3. **F-10 не выбран.** В отчёте — варианты A (лента не учитывает buried; правка
   `SessionBuilder` для Feed), B (лента исключает buried; правка движка в 2
   местах), C (задокументировать текущую асимметрию до A7.2) и тестовая матрица
   F10-1…F10-8. Поведение ленты, ADR-044 §1 и тесты на buried в ленте не
   трогались намеренно.
4. **RM-15: контракт «многочасовая лента» подтверждён** (ADR-080 §«Бесконечная
   лента», аддендум RM-04 п.2 «при появлении требования…», задание владельца);
   SPEC явного требования длительности не содержит.
5. **Профилирование (baseline, `tool/rm15/measure_feed_long_session_test.dart`).**
   `_cycles` — 157,5 Б/цикл, **19,7 Б/посещение** (пул 8, 100k циклов: RSS
   +15,0 МБ); `_revealed` — 1M раскрытий +3,6 МБ; 100k `visit()` — 4,06 мс;
   переход на посещение 1 000 000 — 36,1 мс; медиа пула 300×120 КБ — payload
   35,2 МБ, RSS +27,0 МБ; `FeedCardView` прогревал **весь пул**: `imageCache`
   2/22/82 записи для 1/21/81 изображения (0,9/10,1/37,5 МБ), на фото
   1200×900 — 24 записи/98,9 МБ при лимите 100 МБ (переполнение и вытеснение).
6. **Найден и устранён дефект прогрева (F-13-область, не был описан в аудите).**
   `FeedCardView.didChangeDependencies` прогревал все значения `mediaBytes`
   (в ленте — карта всего пула) в полном размере на каждой странице; показ
   карточки идёт через `ResizeImage` с другим ключом, поэтому чужой прогрев
   ничего не ускорял. RED `feed_precache_scope_test`: 1 passed / **3 failed**
   (Expected 2/4/`null`, Actual 9/9/FlutterError); GREEN **5/5**. После:
   `imageCache` — **2** записи на текущую карточку при пулах 1/21/81 и на 31
   фото (было 82 и 98,9 МБ). Полноэкранный просмотр сохраняет прогрев.
7. **Бессмысленные оптимизации не внедрялись.** Ограниченный кэш циклов и
   обрезка `_revealed` изменили бы детерминизм seed и reveal-by-visit, а
   измерение не показывает проблемы (2700 посещений/675 раскрытий/136 циклов —
   RSS-дельта 0,0–0,4 МБ). F-13 (байты медиа всего пула на старте — постоянная,
   не рост) измерена и зафиксирована как принятое ограничение; ленивая загрузка
   медиа — предложение, не реализована (меняет UX и общий путь
   Classic/Practice/Study).
8. **TG-07/TG-17 (Feed).** `feed_session_engine_test` — группа «долгая лента
   (125 циклов)»: 4 теста (границы циклов, reveal на 1234-м посещении, копий
   `Card` нет, раскрытия не растут от листаний); `feed_session_screen_test` —
   TG-07 на 124-м цикле (шапка «Цикл 124», позиция 5/10, reveal
   восстанавливается, в дереве 1 `FeedCardView` — проверка ≤2, FSRS не
   пишется). TG-17 — измерение + структурный инвариант. Остальные подчасти
   RM-16 не трогались.
9. **Проверки.** Целевой набор пакета (9 файлов) — **175 passed** (база 161);
   Feed widget-регрессия — 34; Feed/Classic/конструктор с экраном Classic —
   **243 passed**, exit 0; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4837 passed +
   1 skipped, 0 failed**, exit 0, 6:40 (база RM-13 — 4823 + 1, дельта +14 =
   14 новых тестов пакета); `fvm flutter analyze --no-pub` — **No issues
   found!**, exit 0, 106,2 с; `dart format` — 7 файлов, 5 changed, повтор
   0 changed.
10. **Документы.** Отчёты
    `Redesign/session_modes_audit/final/IMPLEMENTATION_RM12_F10.md` и
    `IMPLEMENTATION_RM15_F13_F17.md`; `FINAL_REMEDIATION_PLAN.md` — RM-12
    «закрыт частично», RM-15 «ЗАКРЫТО», RM-16 «открыт частично» (Feed-части
    TG-07/TG-17); `TEST_COVERAGE_REVIEW.md` — точечно, с §7 «Обновления»;
    ADR-080 — аддендум RM-15 п.5 (измерение и принятое ограничение);
    `SPEC.md`, `AGENTS.md`, остальные ADR не менялись.
11. **Git.** 527 → **529** porcelain entries (123 `M`, 406 `??`, 0 staged,
    0 удалений); `git diff --cached` пуст. Новые untracked:
    `test/widget/review/feed_precache_scope_test.dart`, `tool/rm15/`.
    `review_session_engine.dart` — уже `M`; `feed/feed_card_view.dart` и
    ADR-080 — уже untracked. Коммитов/push нет.

STOP GATE: RM-15 закрыт; RM-12 **не закрыт** (F-10 ждёт решения владельца,
defense-часть Classic отмечена отдельно); RM-16 **не закрыт** (только Feed-части
TG-07/TG-17); F-10 не выбирался; остаток RM-16 и другие RM не начинались;
коммитов/push нет.

**2026-12-06 (RM-13 · F-11 закрыт: вариант A — «Карточки с частыми ошибками»):**
RM-13 закрыт. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01…RM-14 сохранены.
1. **Решение владельца.** 6 декабря 2026 года подтверждён **вариант A**: SQL и
   runtime-алгоритм leech не меняются (`rating = 1`, все `mode`, без фильтра
   `scheduled_days`, без окна дат, выбранные колоды, порог 8, Undo); меняется
   пользовательское объяснение показателя. Weak topics остаётся отдельной
   FSRS-метрикой и не менялся.
2. **UI.** Чип «Пиявки» → «Карточки с частыми ошибками»; подзаголовок секции
   «Состояние» — «Частые ошибки: 8+ оценок «Не знаю» во всех режимах за всё
   время»; кнопка «?» (`app-info-constructor-states`) открывает полное
   пояснение: 8+, все режимы, включая тренировку, вся история, выбранные
   колоды, Undo. Внутренние имена `LeechRepository`/`leeches` сохранены.
3. **Локализация.** `app_ru.arb`: `constructorStateLeeches` + три новых ключа
   (`constructorStatesSubtitle`, `constructorStatesInfoTitle`,
   `constructorStatesInfoMessage`); generated-файлы — только через
   `fvm flutter gen-l10n`. Других языков в проекте нет (только `ru`).
4. **SQL не менялся.** `DriftLeechRepository` и `LeechRepository` — clean
   (`git diff` пуст); `SessionBuilder` (порог/фильтр), `StatisticsCalculator`,
   `DriftStatisticsRepository` имеют pre-existing `M` и этим этапом не
   менялись.
5. **Тесты — characterization.** `leech_repository_test.dart` расширен с 4 до
   8: все режимы и `scheduled_days`, запись старше 365 дней, Undo тренировки,
   Undo FSRS. Baseline 8/8 и итог 8/8 — зелёные (это не RED, а фиксация
   старого алгоритма).
6. **RED UI.** Новые тесты конструктора: **21 passed / 2 failed, exit 1**
   (не найдены «Карточки с частыми ошибками» и `app-info-constructor-states`);
   adaptive: **10 passed / 1 failed, exit 1** (новый текст). Причины —
   отсутствие нового текста/подсказки, SQL не ломался.
7. **GREEN.** `session_constructor_screen_test` — **23/23**;
   `session_constructor_adaptive_rm03_test` — **11/11** (320×720@150: нет
   overflow, «?» hit-testable, лист пояснения открывается). Совместно с
   `leech_repository_test` и `session_builder_test` — **85 passed, exit 0**.
8. **Weak topics / TG-03.** Статистика и лимиты не менялись:
   `statistics_calculator_test` + `statistics_flow_test` — **19/19**; общий
   целевой прогон с `daily_limits_flow_test`, `session_constructor_flow_test`
   и `ru_strings_test` — **55/55, exit 0**. TG-03 / RM-09 (1 new + N repeat) —
   зелёный; RM-09 не пересматривался.
9. **Проверки.** Полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` —
   **4823 passed + 1 skipped, 0 failed**, exit 0 (база RM-14 — 4816 + 1,
   дельта +7: +4 leech, +2 widget, +1 adaptive); `fvm flutter analyze --no-pub`
   — **No issues found!** (exit 0); `fvm dart format` — 4 файла, 2 changed.
10. **Документы.** Аддендумы ADR-018 и ADR-025; `AGENTS.md` — одна строка про
    пользовательское название; `FINAL_REMEDIATION_PLAN.md` — RM-13 ЗАКРЫТО +
    пункт §6 обновлён; `PRODUCT_DECISION_F11_LEECH_SEMANTICS.md` — финальный
    раздел о реализации; `journal/KNOWN_LIMITATIONS.md` отдельной записи F-11
    не имел и не менялся; `SPEC.md` не менялся. Отчёт —
    `Redesign/session_modes_audit/final/IMPLEMENTATION_RM13_F11_OPTION_A.md`.
11. **Git.** 526 → **527** porcelain entries (122 → **123** `M`, 404 `??`,
    0 staged, 0 удалений); `git diff --stat` — 123 files, 20040 insertions,
    5804 deletions (было 122 / 19678 / 5793). Новый `M` —
    `test/unit/data/review/leech_repository_test.dart`; отчёты/документы лежат
    в уже untracked `Redesign/session_modes_audit/final/`. HEAD не менялся;
    коммитов/push нет.

STOP GATE: RM-13 / F-11 закрыт вариантом A; leech-семантика и SQL не менялись;
weak topics/TG-03 зелёные; RM-16 **не закрыт**; RM-12/RM-15 и остаток RM-16 не
трогались; коммитов/push нет.

**2026-12-06 (RM-14 · F-12 закрыт: тик таймера Match больше не перестраивает экран):**
RM-14 закрыт. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01…RM-11 сохранены.
**RM-16 целиком не закрыт** — закрыта только Match-часть TG-10/TG-11.
1. **Актуальность и контракт.** F-12 (INFO, P3) не проверялся измерением:
   `_ticker` 100 мс вызывал `setState` экрана. Контракт RM-14 — «таймер
   обновляет только отображение времени», по итогу профилирования либо кэш
   `tileFontSize`, либо уменьшение частоты перестройки; размеры плиток, таймер,
   рекорд и отсутствие FSRS не меняются (ADR-033).
2. **Причина подтверждена измерением (baseline на исходном коде).**
   360×800 @150 % + OpenDyslexic, 12 плиток: **394** перестроенных элемента на
   тик (как и на кадр тапа), `GridView`=1 → **1 вызов `fitFontSize`** → **7
   `TextPainter.layout`** (кегль 10,5 = минимум). Кадр тика в `flutter_test` —
   **7247 µs** против 32 µs пустого (5 серий по 300 кадров); profile/AOT на
   Windows desktop — `build` p90/p99 **1734/2209 µs** против 170/232 µs
   простоя. Гипотеза аудита о `fitFontSize` как главном узком месте
   подтвердилась лишь частично: сам `fitFontSize` — 60–78 µs (≈1 % кадра),
   остальное — полный rebuild сцены.
3. **Изменение (1 production-файл).** `lib/ui/study/match_screen.dart`:
   `int _elapsedMs` → `ValueNotifier<int> _elapsed`; тик пишет только значение и
   не вызывает `setState`; `_MatchStats` слушает `ValueListenableBuilder` над
   одной плашкой `match-timer`; подпись форматирует верхнеуровневая
   `_formatMatchDuration(…, l10n)`; завершение читает `_elapsed.value`;
   `dispose` освобождает notifier. Кэш не добавлялся (1 вызов на реальное
   изменение ≈0,5 % кадра, риск устаревшей геометрии выше выигрыша).
   `Stopwatch` + 100 мс, 6 пар/12 плиток, рекорд, анимации, ключи/семантика и
   RM-10 (`ReviewLoadErrorView`) не менялись.
4. **Тесты.** `test/widget/study/match_ticker_isolation_test.dart` (новый, 4:
   3 RED по счётчикам — до `0 vs 5`, `1 vs 11`, `0 vs 5`; после 4/4) и
   `test/widget/study/match_adaptive_test.dart` (новый, 6 — Match-часть
   TG-10/TG-11: 320×720 @100/130/150, 1536×1152, нет overflow, плитки
   hit-testable, таймер, завершение; на исходном коде зелёные — это
   characterization покрытия, не RED). Общий harness —
   `test/helpers/match_harness.dart`. Повторяемое измерение —
   `tool/rm14/measure_match_ticker_test.dart` + profile-harness
   (`test_driver/`, `integration_test/rm14_ticker_profile_test.dart`).
5. **Результат.** На тик: **5** перестроенных элементов (только плашка
   времени), `fitFontSize`=**0**, `TextPainter.layout`=**0**; кадр тика
   `flutter_test` 7247→1906 µs; profile `build` p90/p99 1734/2209→**522/718 µs**
   (−70 %/−68 %), p50 вернулся к простою. Геометрия/переносы плиток не меняются
   ни от тика, ни от resize/`TextScaler` (guard-тест 100 %↔150 %).
6. **Проверки.** Целевой Match-набор — **69 passed** (14 SM-012/RM-10 + 32
   CF-17 + 10 `match_grid` + 4 RM-14 + 6 TG + 3 integration), exit 0;
   Match/Study-соседи (8 файлов) — **91 passed**, exit 0; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4816 passed +
   1 skipped, 0 failed**, exit 0 (09:18; повторный финальный прогон после
   форматирования и последней правки теста — те же **4816 + 1**, 08:16;
   база RM-11 4806 + 1, дельта +10);
   `fvm flutter analyze --no-pub` — **No issues found**, exit 0 (67,0 с;
   повторы после форматирования/правок — 8,4 с и 6,3 с); `dart format` —
   7 файлов, 4 changed.
7. **Документы.** Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM14_F12_MATCH.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-14 → ЗАКРЫТО со ссылкой, RM-16 → «открыт
   частично» с явной пометкой, что закрыта только Match-часть TG-10/TG-11.
   `SPEC.md`, `AGENTS.md`, ADR (включая ADR-033), `TEST_COVERAGE_REVIEW.md`,
   `KNOWN_LIMITATIONS.md` не менялись (причины — в отчёте §15).
8. **Git.** 520 → 526 porcelain entries (122 `M`, 404 `??`, 0 staged, 0
   удалений); `git diff --cached` пуст; HEAD не менялся; коммитов/push нет.
   Собственные изменения: +34 строки в уже модифицированном
   `match_screen.dart` (diff vs HEAD включает более ранние hunks
   REDESIGN-17/RM-10 — сохранены), 3 новых тестовых файла, 3 файла измерения,
   документы в уже untracked `Redesign/…`.

STOP GATE: RM-14 закрыт; Match-часть TG-10/TG-11 закрыта, RM-16 **не закрыт**;
RM-12/RM-13/RM-15 и остаток RM-16 не трогались; коммитов/push нет.

**2026-12-06 (RM-11 · F-06 закрыт: `elapsed_ms` повторного шага — от предъявления повтора):**
RM-11 закрыт. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01…RM-10 сохранены.
1. **Актуальность.** F-06 не был устранён ранее: SM-007 ввёл очередь повторов и
   `_Snapshot.shownAt`, но момент предъявления повтора не фиксировался; SM-013
   восстанавливал `_shownAt` из снимка; RM-04 зафиксировал F-06 как открытый;
   RM-06/07/08/09/10 `elapsed` не трогали. В коде `_shownAt` присваивался
   только в `start`, после `rate` и в `undo`; `refresh()`/таймер предъявлял
   повтор без обновления времени.
2. **Причина и контракт.** `elapsed = reviewedAt − _shownAt` для повтора
   отсчитывался от предыдущей оценки и включал ожидание `due`. Контракт
   `ReviewRepository`/ADR-008 §Решение — «время от показа карточки до оценки»;
   TG-15 — «ожидание не должно входить». Выбран вариант 1 приёмки RM-11:
   обновлять `_shownAt` при предъявлении повтора.
3. **Изменение.** Один production-файл:
   `lib/ui/review/review_session_engine.dart` (+20 строк): поле `_presented`,
   фиксация `_shownAt` в `_emit` при первом предъявлении нового элемента,
   `presented` в `_Snapshot` и восстановление в `undo`; повторный `refresh()`
   при той же карточке время не сдвигает. Scheduler, репозитории, БД, UI,
   Study/Practice/Feed/Match не менялись.
4. **Тесты.** `test/unit/ui/review_session_learning_queue_test.dart` (untracked
   с SM-007) — группа `F-06/RM-11` (3 теста). RED — **41 passed / 3 failed**,
   exit 1 (`1:07` вместо `0:07`, `1:15` вместо `0:15`, `1:10` вместо `0:10`);
   GREEN — **44/44**, exit 0 (вместе с `review_session_engine_test` — 78/78).
   TG-15 покрыт.
5. **Проверки.** Целевой unit/integration/guards — **424 passed**, exit 0;
   widget Classic/Practice/Feed/Study/конструктор + Match — **505 passed**,
   exit 0; TG-03 — **2 passed**; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4806 passed +
   1 skipped, 0 failed**, exit 0 (08:29; повторный финальный прогон — те же
   числа; база RM-10 4803 + 1, дельта +3); `fvm flutter analyze --no-pub` —
   **No issues found**, exit 0 (122,3 с); `dart format` — 2 файла, 1 changed
   (untracked тест).
6. **Документы.** Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM11_F06.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-11 → ЗАКРЫТО со ссылкой; ADR-008 —
   аддендум RM-11 (историческая строка RM-04 не переписана). `SPEC.md`,
   `AGENTS.md`, `KNOWN_LIMITATIONS.md`, `TEST_COVERAGE_REVIEW.md` не
   менялись (причины — в отчёте §13).
7. **Git.** 520 porcelain entries до и после (122 `M`, 398 `??`, 0 staged);
   `git diff --cached` пуст; HEAD не менялся; коммитов/push нет. Собственные
   изменения — +20 строк в уже модифицированном движке, 3 теста в уже
   untracked файле и документы; существующие hunks не переписывались.

STOP GATE: RM-11 закрыт; RM-12…RM-21 не трогались; коммитов/push нет.

**2026-12-06 (RM-10 · F-05 закрыт: ошибка повторного чтения колоды в Match обработана):**
RM-10 закрыт. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01…RM-09 сохранены.
1. **Актуальность.** F-05 не был устранён ранее: SM-012 сознательно оставил его
   вне области (`IMPLEMENTATION_07_MATCH.md` §13 п. 9), RM-04 зафиксировал как
   открытый, `TEST_COVERAGE_REVIEW.md` — TG-06. `_reloadGame` читал колоду при
   «Ещё раз» без обработки ошибки; `unawaited(_reloadGame())` из `_restart`
   выпускал `StateError` необработанной async-ошибкой.
2. **Причина и контракт.** Первичная загрузка `_load` уже обрабатывает ту же
   ошибку (`_loadFailed` → `ReviewLoadErrorView` + «Повторить»), а
   `_reloadGame` — отдельная копия чтения без catch. Ожидание: ошибка при
   «Ещё раз» обрабатывается тем же сообщением, повтор снова читает колоду;
   механика Match (6 пар/12 плиток, таймер, рекорд, 0 FSRS-записей) не
   меняется.
3. **Изменение.** Один production-файл: `lib/ui/study/match_screen.dart`,
   `_reloadGame` — `try/catch`, `mounted`-guard, `_loading = false`,
   `_loadFailed = true`. Новых ARB/состояний/абстракций нет; успешный путь не
   менялся; пользовательские hunks REDESIGN-17/21 сохранены.
4. **Тесты.** `test/widget/study/match_session_contract_test.dart` (untracked с
   SM-012) расширен: `_Harness.cards`, `_pumpMatch(cards:)`, `_completeGame`,
   группа `RM-10` (3 теста). RED — **11 passed / 3 failed**, exit 1
   (`StateError` из `_reloadGame`; `ReviewLoadErrorView` — 0); GREEN —
   **14/14**, exit 0. TG-06 закрыт.
5. **Проверки.** Целевой набор Match (10 файлов) — **116 passed**, exit 0
   (база 113 + 3); TG-03 — **2 passed**, exit 0; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4803 passed +
   1 skipped, 0 failed**, exit 0 (12:46; база RM-09 4800 + 1, дельта +3);
   `fvm flutter analyze --no-pub` — **No issues found**, exit 0 (481,5 с);
   `dart format` — 1 файл (`match_session_contract_test.dart`), 0 ошибок.
6. **Документы.** Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM10_F05.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-10 → ЗАКРЫТО со ссылкой. `SPEC.md`,
   `AGENTS.md`, ADR, `KNOWN_LIMITATIONS.md`, `TEST_COVERAGE_REVIEW.md` не
   менялись (причины — в отчёте §12).
7. **Git.** 520 porcelain entries до и после (122 `M`, 398 `??`, 0 staged);
   `git diff --cached` пуст; HEAD не менялся; коммитов/push нет. Собственные
   изменения — production-метод, 3 теста в уже untracked файле и документы;
   чужие hunks не переписывались.

STOP GATE: RM-10 закрыт; RM-11…RM-21 не трогались; коммитов/push нет.

**2026-12-06 (RM-09 · решение владельца A: Learning-шаги и дневные лимиты — RM-09 закрыт):**
RM-09 закрыт по решению владельца **A**. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и RM-01…RM-08 сохранены.
1. **Решение.** 2026-12-06 владелец выбрал A: первая FSRS-оценка новой
   карточки — `1 new`, каждое последующее Learning/Relearning-событие той же
   карточки — `1 repeat`; дневной расход считается по реальным FSRS review
   events, а не по числу уникальных карточек. Runtime-поведение не менялось.
2. **Документы.** ADR-019 §10 (аддендум; в §9 п. 4 — указатель «закрыт, см.
   §10»), `AGENTS.md` (раздел дневных лимитов), L88 (вопрос F-09 больше не
   открыт; ссылки на ADR-019 §10 и отчёт), `FINAL_REMEDIATION_PLAN.md`
   (RM-09 → ЗАКРЫТО), `IMPLEMENTATION_RM09.md` §13, новый отчёт
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM09_DECISION_A.md`.
3. **Тест TG-03.** `test/integration/daily_limits_flow_test.dart`, группа
   `TG-03 / F-09: Learning-шаги одной карточки (решение A)`: 2 теста на реальной
   цепочке `ReviewSessionEngine` → `DriftReviewRepository` → SQLite →
   `DriftDailyUsageRepository`. Одна новая карточка + 3 FSRS-события →
   `new = 1`, `repeats = 2`; вторая новая карточка не смешивается с историей
   первой. Baseline (4 файла) — **80 passed**; файл — **19 passed**; целевой
   набор (13 файлов) — **179 passed**, exit 0. Новый тест зелёный до
   production-изменений — это characterization/regression, не RED.
4. **Production.** `lib/`, SQL, `usageOnDay`/`recordReview`, `DailyReviewUsage`,
   Scheduler, Study/Retry/Practice/Feed/Match и UI не менялись; изменён только
   тестовый файл.
5. **Проверки.** Полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4800 passed +
   1 skipped, 0 failed**, exit 0 (10:03; база RM-08 4798 + 1, дельта +2);
   `fvm flutter analyze --no-pub` — **No issues found**, exit 0 (119,3 с);
   `dart format` — только `test/integration/daily_limits_flow_test.dart`.
6. **Git.** 520 porcelain entries до и после (122 `M`, 398 `??`, 0 staged;
   `Redesign/` — collapsed untracked-запись, тестовый файл уже в 122 `M`);
   `git diff --cached` пуст; HEAD не менялся. Собственные изменения — тест и
   документы, production-код не менялся.

STOP GATE: RM-09 закрыт; RM-10…RM-21 не трогались; коммитов/push нет.

**2026-12-06 (RM-09 · дневные лимиты Study и Learning-шагов — требуется решение владельца):**
RM-09 **не закрыт**: F-09 — продуктовый вопрос (A/B/C), а не подтверждённый
дефект. Ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` не
менялся; коммитов/push нет; все изменения REDESIGN-04…30, CF-39/CF-40,
SM-001…SM-013 и RM-01…RM-08 сохранены.
1. **Актуальность.** SM-001…SM-013 и RM-01…RM-08 дефект не устраняли: RM-04
   задокументировал фактическую формулу и прямо оставил выбор за владельцем
   (ADR-019 §9, п. 4, `AGENTS.md:468-469`, L88). Код и тесты соответствуют
   документации; UI не обещает иной семантики.
2. **Факт.** `DriftDailyUsageRepository.usageOnDay` считает FSRS-строки:
   первая оценка новой карточки — `new` (`actual_days IS NULL`), каждый
   следующий Learning/Relearning шаг — `repeat`. Зонд на реальной drift-БД:
   одна новая карточка, три оценки `Again` → 3 `review_logs`
   (`actual_days = null, число, число`) и `DailyReviewUsage(new: 1, repeats: 2)`.
   Study-очередь лимит не читает, но её FSRS-события расходуют день (L88).
3. **Почему не исправлялось.** Варианты (A) оставить и задокументировать,
   (B) считать шаги «одной новой», (C) ограничивать Study — продуктовые
   политики, план требует решения владельца. Любая правка `usageOnDay`,
   Study-экранов или теста с `(1,2)` зафиксировала бы один из вариантов.
   RED объективно невозможен: нет нарушенного ожидаемого контракта, а тест на
   текущие числа был бы зелёным до решения.
4. **Проверки.** Целевые тесты (`daily_usage_repository_test`,
   `daily_limits_flow_test`, `review_session_engine_test`) — **67 passed**,
   exit 0; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4798 passed +
   1 skipped, 0 failed**, exit 0 (09:49; база RM-08, дельта 0);
   `fvm flutter analyze --no-pub` — **No issues found**, exit 0 (127,5 с);
   `dart format` не требовался (Dart-файлы не менялись).
5. **Документы.** Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM09.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-09 оставлен открытым с причиной и
   ссылкой. `KNOWN_LIMITATIONS.md`/`AGENTS.md`/ADR не менялись (L88 и
   семантика уже описаны RM-04). Границы: F-10/F-11/F-12, RM-16,
   RM-19…RM-21, Feed End, Retry по раундам, Undo итогов Study, SPEC — не
   трогались.
6. **Git.** 520 porcelain entries до и после (122 `M`, 398 `??`, 0 staged;
   `Redesign/` — одна collapsed untracked-запись, поэтому новый отчёт не меняет
   счётчик); `git diff --cached` пуст; HEAD не менялся. Собственные изменения —
   только отчёт, план и эта запись.

STOP GATE: RM-09 ожидает решения владельца A/B/C; RM-10…RM-21 не трогались;
коммитов/push нет.

**2026-12-06 (RM-08 · Classic prebuilt: `suspended` не доходит до Scheduler):**
закрыта находка F-07 финального аудита. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-013 и RM-01…RM-07
сохранены.
1. **Корневая причина.** `ReviewSessionEngine.start` для `prebuilt` не
   пересобирает `ReviewQueue` (сохраняет порядок и лимиты плана) и после SM-001
   повторно проверял только FSRS-доступность (`isDueForStudy`). Фильтр состояния
   остался на источнике плана: `suspended`-карточка из устаревшего/ошибочного
   плана становилась текущей, раскрывалась и оценивалась — Scheduler и
   `review_logs` получали FSRS-запись для приостановленной карточки. Feed свой
   prebuilt-пул уже фильтровал, Classic — нет (F-07, MINOR/P2,
   defense-in-depth).
2. **Контракт.** Движок не доверяет плану ни в `due`, ни в `suspended`:
   `suspended` не входит в `_items`, не предъявляется, не доходит до Scheduler и
   не пишется; порядок остальных карточек сохраняется, план только из
   приостановленных даёт пустую завершённую сессию. Обычная очередь колоды,
   конструктор, `GlobalReviewPlanner` и Feed фильтруют сами — их поведение не
   изменилось.
3. **Изменение.** Одна проверка в фильтре `start()`:
   `if (!card.suspended && isDueForStudy(card, now)) card` + уточнённые
   комментарии (`review_session_engine.dart:256-266`, doc поля `prebuilt`).
   ReviewQueue/SessionBuilder/Feed/`isDueForStudy`/`isStudyEligible`, экраны,
   репозитории, ARB, схема БД, SPEC, AGENTS и KNOWN_LIMITATIONS не менялись;
   в аддендуме ADR-018 закрыта одна строка про открытую находку F-07.
4. **Тесты.** +6 поведенческих: 3 unit (движок), 2 widget (реальный экран
   Classic с планом), 1 integration (устаревший план на drift-БД). RED —
   31 passed / 3 failed assertion-level (`Expected: <1>, Actual: <2>` и т.д.) и
   3 failed widget/integration (видимый текст `suspended`, доступная кнопка
   раскрытия, `total 2`); GREEN — 6/6. Существующие prebuilt-тесты не ослаблены.
5. **Проверки.** Новые тесты — **6 passed**, exit 0; целевой набор
   (unit/ui + unit/review + домен очереди/конструктора/Study +
   data/review/session + integration + widget/review) — **1075 passed**, exit 0;
   соседние Study/session/navigation/decks + guards — **593 passed**, exit 0;
   полный офлайн-прогон `fvm flutter test --no-pub --exclude-tags golden,live` —
   **4798 passed + 1 skipped, 0 failed**, exit 0 (09:39; было 4792 + 1 по RM-07,
   дельта +6); `fvm flutter analyze --no-pub` — No issues found, exit 0 (88,4 с);
   `dart format` — 0 changed по 4 изменённым/новым Dart-файлам. Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM08_F07.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-08 закрыт.
6. **Git.** 520 porcelain entries до и после (122 `M`, 398 `??`, 0 staged);
   HEAD не менялся. `git diff --stat` по коду и тестам — +19 065/−5 768 (было
   +18 810/−5 789): удаления уменьшились из-за LCS-выравнивания при вставке
   блока тестов в `review_session_engine_test.dart`; ни одна ранее существовавшая
   строка не удалена (форматирование затронуло только добавленные строки).
7. **Границы.** F-10/RM-12 (`buried` в prebuilt), F-09, F-11, F-12, RM-16,
   RM-19…RM-21, Feed End, разбивка Retry по раундам, Undo итогов Study и
   расхождения SPEC не трогались; `KNOWN_LIMITATIONS.md`, `SPEC.md`, `AGENTS.md`
   не менялись (F-07 не описывал известного ограничения).

STOP GATE: RM-08 закрыт; RM-09…RM-21 и остальные находки финального аудита не
трогались; коммитов/push нет.

**2026-12-06 (RM-07 · Classic/Practice: `mounted` после `await` в `_rate`):**
закрыта находка F-04 финального аудита. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-013 и RM-01…RM-06
сохранены.
1. **Корневая причина.** После `await engine.rate(rating)` продолжение `_rate`
   в `review_session_screen.dart` и `practice_session_screen.dart` шло
   безусловно: `_playHaptic` читал настройки через `ref.read`. Если запись
   завершалась уже после выхода с экрана, Riverpod 3.5 бросал `StateError`
   («ref после unmount»), а широкий `catch (_)` проглатывал его вместе с
   обработкой ошибки сохранения — симптома в UI не было, поэтому аудит и
   оценил F-04 как MINOR/латентную гонку.
2. **Контракт.** После `await` экран сначала проверяет `mounted` и только потом
   трогает `ref`/haptic/сообщения. Запись успешной оценки остаётся в БД (откат —
   Undo/следующая сессия, ADR-081), haptic и сообщения на размонтированном
   экране не выполняются; на живом экране поведение не изменилось.
3. **Изменение.** По одной строке `if (!mounted) return;` сразу после
   `if (!rated) return;` в обоих экранах (+ по 5 строк комментария, всего 12
   строк production). Движки, репозитории, провайдеры, ARB, схема БД, SPEC,
   AGENTS и ADR не менялись; `KNOWN_LIMITATIONS.md` не менялся (F-04 не
   описывал известного ограничения).
4. **Тесты.** +8: 2 guard-теста
   (`test/guards/session_rate_dispose_test.dart` — окно «`await` → `_playHaptic`»
   обязано содержать проверку `mounted`) и 6 widget-тестов (по 3 в
   `review_session_screen_test` и `practice_session_screen_test`: dispose во
   время записи, ошибка записи после dispose, живой экран). RED — guard-тесты
   падали assertion-level «does not contain `if (!mounted) return;`»;
   поведенческие 6 зелёные и до, и после — они фиксируют наблюдаемый контракт,
   потому что проглатываемое исключение иначе не наблюдается (граница RED
   описана в отчёте).
5. **Проверки.** Новые тесты — **79 passed** (2 guard + 77 widget), exit 0;
   guards + review-widget + unit/ui + integration — **963 passed**, exit 0;
   соседние Study/session/navigation/review-unit — **327 passed**, exit 0;
   регрессия F-08 — **90 passed**, exit 0; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4792 passed +
   1 skipped, 0 failed**, exit 0 (10:02; было 4784 + 1 по RM-06, дельта +8);
   `fvm flutter analyze --no-pub` — No issues found, exit 0 (130,6 с);
   `dart format` — 0 changed по 5 изменённым/новым Dart-файлам. Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM07_F04.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-07 закрыт.
6. **Границы.** F-07/RM-08, F-09…F-12/RM-09…RM-15, RM-16, RM-19…RM-21, Feed
   End, разбивка Retry по раундам, Undo итогов Study и расхождения SPEC не
   трогались. Соседние Study/Feed/Match не менялись и на этот класс дефекта
   отдельно не аудировались.

**2026-12-06 (RM-06 · Classic/Practice: гейт «ответ до раскрытия» в движках):**
закрыта находка F-08 финального аудита. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-013 и RM-01…RM-05
сохранены.
1. **Корневая причина.** `ReviewSessionEngine.rate` и
   `PracticeSessionEngine.rate` проверяли инициализацию/busy/наличие карточки,
   но не `revealed`: оценка по невидимому ответу записывалась в `review_logs` и
   двигала расписание. Оба экрана и `session_keyboard.dart` при этом утверждали,
   что движок — последняя линия защиты (F-08/D-19; `TEST_MATRIX` CL-29 «движок
   сам не запрещает — осознанно»).
2. **Контракт.** Оценка принимается только после раскрытия ответа; гейт
   двойной — экранный (кнопки/клавиши) и движковый. `rate` до `reveal` →
   `false`; `Scheduler`, `recordReview`/`recordPractice` не вызываются,
   индекс/`revealed`/`busy`/`undoCount` не меняются. `undo` по-прежнему
   возвращает карточку раскрытой — повторная оценка после Undo проходит
   (ADR-008). UX не изменился.
3. **Изменение.** Две проверки: `if (!_revealed) return false;` в
   `review_session_engine.dart` и `if (!_state.revealed) return false;` в
   `practice_session_engine.dart`, плюс уточнённые doc-комментарии `rate`;
   новых полей/абстракций/миграций/ARB нет. `session_keyboard.dart` и экраны не
   правились — комментарий теперь совпадает с кодом. В аддендуме ADR-008
   (RM-04) строка о гейте обновлена: F-08 больше не «открыт».
4. **Тесты.** 7 новых тестов в двух unit-файлах движков (RED — 44 passed /
   5 failed assertion-level «Expected: false, Actual: <true>»; GREEN — 49/49).
   Существующие тесты, которые управляют движками напрямую, получили
   `reveal()` перед `rate` — 138 строк в 8 файлах (17 + 7 unit, 70 очередь,
   44 integration); утверждения не менялись, тесты не удалялись.
5. **Проверки.** Целевой Classic/Practice набор (5 unit + 11 widget +
   5 integration) — **341 passed**, exit 0; соседние Feed/Study/Match —
   **361 passed**, exit 0; полный офлайн-прогон
   `fvm flutter test --no-pub --exclude-tags golden,live` — **4784 passed +
   1 skipped, 0 failed**, exit 0 (10:57; было 4777 + 1 по RM-05, дельта +7);
   `fvm flutter analyze --no-pub` — No issues found, exit 0 (117,8 с);
   `dart format` — 0 changed по 10 изменённым Dart-файлам после форматирования
   двух тестовых файлов. Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM06_F08.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-06 закрыт.
6. **Границы.** F-04/RM-07, F-07/RM-08, F-09…F-12, RM-16, RM-19…RM-21, Feed
   End, разбивка Retry по раундам и Undo итогов Study не трогались.
   Study-режимы не имеют шага «раскрытие ответа» — гейт к их `answer` не
   применим. `KNOWN_LIMITATIONS.md`, `SPEC.md`, `AGENTS.md` не менялись (F-08
   не изменяет известного ограничения).
STOP GATE: RM-06 закрыт; RM-07/RM-08 и остальные находки финального аудита не
трогались; коммитов/push нет.

**2026-12-06 (RM-04 · согласование постоянной документации, ADR и контрактов Study Modes):**
этап закрыт: ADR, `AGENTS.md` и `journal/KNOWN_LIMITATIONS.md` приведены в соответствие с
фактическим поведением SM-001…SM-013 и RM-01…RM-05. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; изменения
REDESIGN-04…30, CF-39/CF-40 и этапов сохранены; `lib/`, `test/`, `integration_test/`,
`SPEC.md`, схема БД и миграции не трогались.
1. **Что сделано.** Только аддендумы — история решений не переписана: ADR-008
   (requeue → `Superseded by` ADR-079 §8, «Лента» → ADR-044/080, гейт раскрытия,
   Undo-снимок, `elapsed_ms` повторов); ADR-018 (порядок операций, SM-001
   `isDueForStudy`, состав `SessionPlan`, `prebuilt`, §5 → ADR-082, пиявки);
   ADR-019 §9 (FSRS-событие = `scheduled_days IS NOT NULL`; FSRS-метрики vs
   активность; лента вне лимитов); ADR-025 (критерий `scheduled_days`, а не `mode`;
   weak topics vs leech-счётчик); ADR-032 (фазы initial/retry, `writesFsrs` при
   создании раунда, Retry `mode=practice`, раздельные результаты фаз, LIFO Undo с
   `undoPhase`, eligibility RM-01); ADR-033 (режим не ограничивает очередь, но его
   FSRS-события расходуют день; suspended в вариантах ответа); ADR-044 (таблица
   замен ADR-080); ADR-079/080/081 (короткие аддендумы: пометка в ADR-008;
   production seed = null и оценка памяти; Time Budget после Undo → ADR-082).
2. **Действующие контракты** закреплены в `AGENTS.md` (обновлён раздел дневных
   лимитов и конструктора, добавлен блок «Режимы сессий — единый контракт записи
   и Undo»): лимиты считают только FSRS-события и к ленте не применяются; Study —
   фазы initial/retry, Retry без Scheduler и с `mode=practice`, единый
   `isStudyEligible`/`studyEligibleCards` для очереди, счётчика и вариантов,
   раздельные итоги фаз, Undo-LIFO с явной фазой цели; Classic — динамическая
   очередь Learning/Relearning; Undo на completion Classic/Practice, кроме Time Up
   и досрочного выхода; конструктор — SM-001 eligibility и feed-пул.
3. **Где итоги.** Аудиты — `Redesign/session_modes_audit/final/`
   (`FINAL_INTEGRATION_AUDIT.md`, `CROSS_MODE_CONTRACT_MATRIX.md`,
   `DOCUMENTATION_CONSISTENCY.md`, `FINAL_REMEDIATION_PLAN.md`,
   `TEST_COVERAGE_REVIEW.md`); отчёты SM — `IMPLEMENTATION_01…08_*.md`, RM —
   `IMPLEMENTATION_RM01_STUDY_SUSPENDED.md`, `IMPLEMENTATION_RM02_CLASSIC_TIME_BUDGET_UNDO.md`,
   `IMPLEMENTATION_RM03_ADAPTIVE_COMPLETION_CONSTRUCTOR.md`,
   `IMPLEMENTATION_RM05_STUDY_RESULTS_PHASE_UNDO.md`; отчёт этапа —
   `IMPLEMENTATION_RM04_DOCUMENTATION_SYNC.md`.
4. **Открыто в `FINAL_REMEDIATION_PLAN.md` (статусы не закрывались):** P1 — RM-06
   (F-08: `rate` не гейтит `revealed`, а комментарий `session_keyboard` обещает
   обратное), RM-07 (F-04: `ref` после dispose), RM-08 (F-07: prebuilt Classic не
   фильтрует `suspended`), RM-09 (F-09 — продуктовое решение), RM-16 (TG-01…TG-18;
   часть P1 закрыта RM-02/RM-03/RM-05); P2/P3 — RM-10 (F-05), RM-11 (F-06), RM-12
   (F-10), RM-13 (F-11), RM-14 (F-12), RM-15 (F-13/F-17). Продуктовые вопросы:
   F-09 (Learning-шаги и дневной лимит — семантика зафиксирована, выбор за
   владельцем), F-10 (`buried` в ленте), F-11 (leech-счётчик vs weak topics).
5. **Границы RM-04.** `SPEC.md` **не правился**: §0.3 и `docs/agent-prompt.md` §2
   запрещают правку агентом — расхождения D-11 остаются за владельцем (A7.3
   описывает старую свайп-ленту с оценками и авто-продвижением, заменённую
   ADR-044/080; A6.3 ограничивает MVP тремя режимами при реализованных
   Practice/Test/Typing/TrueFalse/Match; A7.5/A7.7 помечены post-MVP, но работают;
   A6.4 упоминает настройки сессии, которые живут в конструкторе; прогноз A7.2 в
   Classic скрыт по ADR-045). RM-19 (SPEC) — задача владельца. RM-20 (комментарии в
   коде D-16…D-19) не правился — вне документационной области; D-20 закрыт RM-03.
   RM-21 (пометки «исторический снимок» в `AUDIT_REPORT.md`/`TEST_MATRIX.md`) не
   сделан. `journal/KNOWN_LIMITATIONS.md`: L20 снят (ADR-079), L40 и L88
   переформулированы, добавлены L292 (ветка `FeedEndCompletion` недостижима из UI,
   низкие окна не покрыты) и L293 (нет разбивки Retry по раундам; нет Undo на
   итогах Study).
6. **Проверки.** Правки — только Markdown вне `lib/`/`test/`/`integration_test/`;
   утверждения сверены с production-кодом и существующими тестами; внутренние
   ссылки и относительные пути проверены вручную; Markdown-структура и таблицы
   просмотрены. Тесты не запускались: ни один тест не читает ADR/AGENTS/STATE
   (проверено поиском), поведение не менялось; коммитов/push нет.
STOP GATE: RM-04 закрыт (документы согласованы); RM-06…RM-16 и продуктовые вопросы
F-09/F-10/F-11 не трогались; SPEC не правился; следующих этапов в этой сессии нет.

**2026-12-06 (RM-05 · Study: раздельные результаты фаз и phase-aware Undo):**
закрыта находка F-03 финального аудита. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-013 и RM-01…RM-03
сохранены.
1. **Корневая причина.** `initialResult`/`retryResult` в контроллере были
   разделены (SM-005), но `StudyResultsView` получал
   `state.accuracy/correctCount/answeredCount` активного прохода: после Retry
   итогом «Теста» выглядела точность повторения, исходный результат не
   отображался. Undo — глобальный LIFO через раунды (SM-004), но состояние
   отдавало только `undoCount`; подсказка шапки была общей
   (`reviewUndoTooltip`), поэтому в пустом Retry кнопка молча отменяла ответ
   основного прохода.
2. **Контракт результатов.** Лицевой блок итогов — основной проход
   (`initialResult`, как в SM-005); в прокручиваемом теле листа два подписанных
   блока: «Основной проход» и «Повторение» (для каждой фазы — существующие
   показатели `testAccuracy`/`studyResultsScore`, без новых определений).
   Повторение показывается совокупно по всем своим раундам
   (`retryPhaseResult`, `null` без повтора); при отсутствии повтора блок прямо
   говорит «Не выполнялось». Список ошибок — ошибки активного прохода с
   заголовком «Ошибки повторения» в фазе Retry. Данные выводятся из
   `items`+`outcomes` (единственный источник правды), поэтому rebuild не
   меняет статистику.
3. **Контракт Undo.** Семантика не изменилась: глобальный LIFO через фазы,
   компенсация БД до изменения памяти, точные `ReviewUndo`/`logId+mode`,
   защита от параллельного Undo. Добавлена типизированная информация о цели:
   `_UndoEntry.phase` фиксируется при записи ответа, `StudySessionState.undoPhase`
   отдаёт фазу следующей отменяемой записи (`null` — истории нет). Второго
   механизма/истории Undo нет; фазовой изоляции нет — это сохраняет SM-004.
4. **UI.** Над сценой Study — фиксированный индикатор
   «Отмена: ответ в основном проходе / в повторении» (`StudyUndoTargetHint`,
   не скроллится, текст 13/18 без ellipsis, обновляется после каждой отмены);
   подсказка/семантика Undo-кнопки — `studyUndoTargetInitial/Retry`
   (`ClassicStudyAppBar.undoTooltip`, аддитивно; Classic/Practice не
   передают). При пустой истории индикатор и кнопка отсутствуют. Новые ARB —
   9 ключей; схема БД, FSRS/scheduler, очередь/лимиты Retry, Match, Feed,
   Classic, Practice, Time Budget, SessionConfig/Plan, completion RM-03 и
   миграции не менялись.
5. **Проверки.** Новые 33 теста (unit 17, widget 13, integration 3); RED —
   unit +7/−10, widget +2/−11, integration +1/−2 (assertion-level); GREEN —
   17/17, 13/13, 3/3. Целевой Study/Retry/Undo-набор — **456 passed**, 0
   failed; Classic/Practice/completion/navigation — **780 passed**, 0 failed;
   полный `fvm flutter test --no-pub --exclude-tags golden,live` —
   **4777 passed + 1 skipped, 0 failed** (exit 0, 8 мин 37 с; было 4744 + 1,
   дельта +33); `fvm flutter analyze --no-pub` — No issues found (exit 0);
   `dart format --set-exit-if-changed` по 10 изменённым файлам — 0 changed.
   Отчёт — `Redesign/session_modes_audit/final/IMPLEMENTATION_RM05_STUDY_RESULTS_PHASE_UNDO.md`;
   `FINAL_REMEDIATION_PLAN.md` — RM-05/F-03 отмечен закрытым. Один
   существующий тест (`study_results_cta_test`) адаптирован к двум блокам
   (ensureVisible перед прокруткой списка; утверждения не ослаблены).
STOP GATE: RM-05 закрыт; RM-04, F-04, F-07/F-08, F-12, F-17 и остальные
находки финального аудита не трогались; коммитов/push нет.

**2026-12-06 (RM-02 · Classic Time Budget после Undo из сводки завершения):**
закрыта находка F-02 финального аудита. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-013 сохранены.
1. **Корневая причина.** Экран Classic хранил только одноразовый `Timer`
   бюджета: если бюджет истекал, пока открыта сводка завершения, callback
   (`if (state.isCompleted) return;`) расходовал таймер, не запоминая срок;
   `_undo` таймер не перевооружал, `didChangeAppLifecycleState` бюджет не
   перепроверял. Плюс два источника времени (`DateTime.now()` для сводки и
   `clock` движка для ожидания Learning/Relearning).
2. **Контракт (ADR-082).** Time Budget — абсолютный срок
   `startedAt + limit`; единственная модель времени `SessionTimeBudget`,
   остаток = `clamp(deadline − now, 0…limit)`, `now == deadline` — истёк.
   Момент старта — момент готовности экрана сессии (как раньше), Undo его не
   переносит. После успешного Undo таймер вооружается на фактический остаток;
   если срок уже наступил, применяется существующий Time Up. Сводка Classic
   Complete не подменяется Time Up задним числом (ADR-081 сохранён), Time Up
   Undo не получает. `resumed` пересчитывает время по часам (фоновое время
   входит в бюджет — уточнение ADR-018 §5/L40).
3. **Исправление.** Новый `lib/ui/review/session_time_budget.dart` (чистая
   модель срока), `lib/ui/review/review_session_screen.dart`
   (`_timeBudget`/`_elapsedNow`, `_checkTimeBudget`/`_onBudgetElapsed`/
   `_applyTimeUp`, вызовы в `_load`/`_undo`/`resumed`). `ReviewSessionEngine`,
   очередь Learning/Relearning SM-007, FSRS, дневные лимиты, Feed, Practice,
   Study, схема БД не менялись.
4. **Проверки.** Новые 22 теста (unit 10, widget 8, integration 4); RED —
   4 passed / 4 failed (assertion-level: нет Time Up после Undo из сводки,
   после resume, после Undo Learning-шага), GREEN — 22/22; целевая регрессия
   Review/Classic — 459 passed, 0 failed; полный
   `fvm flutter test --no-pub --exclude-tags golden,live` —
   **4721 passed + 1 skipped, 0 failed** (exit 0, было 4699 + 22 новых);
   `fvm flutter analyze --no-pub` — No issues found; `dart format` по
   изменённым файлам — 0 changed. Отчёт —
   `Redesign/session_modes_audit/final/IMPLEMENTATION_RM02_CLASSIC_TIME_BUDGET_UNDO.md`,
   решение — `docs/decisions/ADR-082-classic-time-budget-deadline.md`.
STOP GATE: RM-02 закрыт; RM-03 и остальные находки финального аудита не
трогались; коммитов/push нет.

**2026-12-06 (RM-01 · Study Modes: suspended в счётчиках, очереди и вариантах
ответа):** закрыта находка F-01 финального аудита. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-013 сохранены.
1. **Корневая причина.** `DeckModeAvailability.fromCards` считал
   Test/Typing/TrueFalse по полному списку колоды, а
   `DistractorGenerator.buildQuestion`/`buildTrueFalseQuestions` получали
   полный список: suspended-карточка могла завысить счётчик или стать
   вариантом ответа/утверждением. Фактическая очередь уже фильтровалась
   `buildStudyQueue` (подтверждено RED-тестами, которые прошли до правки).
2. **Контракт.** Единый доменный Study eligibility `isStudyEligible` /
   `studyEligibleCards` (`lib/domain/study/study_queue.dart`): suspended и
   `buriedUntil > now` не задания; FSRS-семантика (due/new/future-due) не
   меняется. Счётчики листа режимов, очередь экранов и набор кандидатов
   вариантов используют этот helper; генераторы дополнительно отсекают
   suspended у задания и у источников вариантов (AI-fallback не легализует
   скрытый контент).
3. **Исправление.** Счётчики Test/Typing/TrueFalse и вопросы «Теста»/«Ввода»/
   «Верно-Неверно» строятся по eligible-набору; при нехватке допустимых
   distractors/альтернатив карточка исключается существующей политикой (L87),
   прямые маршруты показывают существующие пустые состояния. Match
   (`isMatchEligible`), Classic/Feed/Practice, FSRS, Retry, Undo, лимиты,
   статистика, `DriftCardRepository.cardsByDeck` и схема БД не менялись.
4. **Проверки.** Новые 46 тестов (unit 34, widget 8, integration 4);
   RED — 34 passed / 27 failed (assertion-level), GREEN — 65/65; целевая
   регрессия — 1272 passed (плюс 3 «loading»-ошибки путей к несуществующим
   каталогам — не тесты) и 129 passed по правильным путям, 0 упавших тестов;
   полный `fvm flutter test --no-pub --exclude-tags golden,live` —
   **4699 passed + 1 skipped, 0 failed** (exit 0); `fvm flutter analyze
   --no-pub` — No issues found; `dart format` по изменённым файлам — 0 changed.
   Отчёт — `Redesign/session_modes_audit/final/IMPLEMENTATION_RM01_STUDY_SUSPENDED.md`.
STOP GATE: RM-01 закрыт; RM-02 и остальные находки финального аудита не
трогались; коммитов/push нет.

**2026-12-06 (SM-012 · Match: приостановленные карточки и контракт игры):**
закрыта находка аудита «Match включает suspended-карточки». Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-006 сохранены.
1. **Корневая причина.** `MatchGame.build` фильтровал только cloze и непустые
   стороны, `MatchScreen` передавал все карточки колоды, а
   `DeckModeAvailability.fromCards` считал suspended доступными — игра
   включала карточку, которую пользователь приостановил, и рекорд времени
   зависел от неё.
2. **Контракт.** Match — самостоятельная игра без FSRS: пары идентифицируются
   `cardId` + сторона (текст не идентичность), suspended не участвует, cloze и
   пустые стороны исключены; первые шесть подходящих карточек, seed задаёт
   порядок; время — `Stopwatch` с первого тапа, рекорд — минимум по колоде в
   `app_settings` JSON v1.
3. **Исправление.** Доменный предикат `isMatchEligible`
   (`lib/domain/study/match_game.dart`) — единственный источник истины для
   `MatchGame.build` и `matchableCount` листа режимов
   (`lib/ui/decks/deck_modes_sheet.dart`), поэтому лист не предлагает игру,
   которую нельзя начать. `MatchScreen`, правила пар, таймер, формат рекорда,
   схема БД, FSRS, `review_logs` и дневные лимиты не менялись.
4. **Проверки.** Новые 40 тестов (unit 23, widget 13, integration 3, +1
   запись рекорда): RED — 10 failed / 26 passed (suspended в 6 тестах,
   счётчик доступности в 2, лист режимов в 2, реальная БД в 1), GREEN — 40/40;
   регрессия Match/Study/колод — 134, лимиты/статистика/соседи — 234; полный
   `fvm flutter test --no-pub --exclude-tags golden,live` —
   **4619 passed + 1 skipped, 0 failed** (6:47, exit 0); `analyze` — No issues;
   `dart format` по 9 изменённым файлам — 0 changed. Отчёт —
   `Redesign/session_modes_audit/IMPLEMENTATION_07_MATCH.md`; уточнение —
   ADR-033.
STOP GATE: SM-012 закрыт; SM-013 (undo на завершении) и остальные находки
аудита не трогались; коммитов/push нет.

**2026-12-06 (SM-008/009/010 · бесконечная «Лента» и Shuffle Bag):** лента
перестала быть конечной сессией: фиксированный пул бесконечно проходит циклами
Shuffle Bag, каждый цикл — перестановка всего пула, на границе карточка не
повторяется, генерация ленивая и детерминирована seed-ом; раскрытие ответа
хранится по посещению, а не по карточке; `N cards` конструктора — размер пула;
warm-up действует только в первом цикле, interleave — в каждом; прогресс
показывает цикл и позицию, рейка — только индикатор; completion остаётся только
по Time Budget. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30, CF-39/CF-40 и этапов SM-001…SM-007 сохранены.
1. **Корневые причины.** `FeedSessionEngine` строил конечный `items` по одной
   записи на карточку; экран — `itemCount: total + 1` с completion-страницей;
   `SessionBuilder` резал план до N и один раз перемешивал его, а `SessionPlan`
   не нёс seed/warm-up/interleave. Отсюда SM-008 (лента конечна), SM-009
   (reveal по `cardId`) и SM-010 (N = длина ленты, ложное обещание shuffle).
2. **Контракт.** Лента — бесконечная последовательность независимых посещений
   карточек фиксированного пула (ADR-080): каждый цикл содержит пул ровно по
   одному разу, новый порядок, без повтора на границе (пул > 1), пул 1
   повторяется, пустой пул — отдельное состояние. Посещение — индекс
   последовательности; reveal, возврат назад и rebuild принадлежат посещению.
   `N cards` = размер пула, время — единственный автоматический конец.
3. **Реализация.** Новый доменный `ShuffleBag`
   (`lib/domain/feed/shuffle_bag.dart`): ленивые циклы, seed, граница,
   interleave, warm-up только цикл 0. `SessionPlan` получил
   `feedSeed`/`feedWarmupIds`/`feedInterleave`; `SessionBuilder.plan(feed)`
   собирает пул (фильтры → warm-up → N, future-due разрешён, suspended
   исключён), классическая очередь вынесена без изменения поведения.
   `FeedSessionEngine` — `FeedVisit`, бесконечный движок, `Set<int>` раскрытых
   посещений, `fromPlan`. Экран — `PageView.builder` без `itemCount`, «Цикл N»
   в шапке, рейка без `onSeek`, time-up; клавиатура без `End`. В конструкторе
   для ленты скрыт shuffle (объяснение «порядок всегда случайный»), лимит назван
   «Размер пула», подсказки warm-up/interleave уточнены.
4. **FSRS.** Движок по-прежнему не содержит Scheduler/ReviewRepository;
   свайп, reveal и смена цикла не пишут `review_logs`/`practice_logs` и не
   меняют `due`/`fsrs_json`/`state` — инвариант подтверждён на реальной
   in-memory drift-БД (`test/integration/feed_session_flow_test.dart`).
   Дневные лимиты, статистика, Classic/Practice/Study, схема БД и миграции не
   менялись; исторические `mode=feed` доступны.
5. **Проверки.** Новые unit/widget/integration-тесты (Shuffle Bag 21, движок 23,
   экран 28, конструктор +2, builder +14, матрица контента +4), RED
   зафиксирован assertion-level (конечная лента, completion) и компиляцией
   отсутствующих API; целевые 194 + регрессия 243 + соседние 80 — зелёные;
   полный `fvm flutter test --no-pub --exclude-tags golden,live` —
   **4579 passed, 1 skipped, 0 failed** (exit 0); `analyze` — No issues;
   `dart format` по изменённым файлам — 0 changed. Отчёт —
   `Redesign/session_modes_audit/IMPLEMENTATION_06_FEED_INFINITE_SHUFFLE_BAG.md`,
   ADR — `docs/decisions/ADR-080-feed-infinite-shuffle-bag.md`.
STOP GATE: SM-008/009/010 закрыты; SM-012 (Match) не начат; коммитов/push нет.

**2026-12-06 (CF-40 · адресация изображений в предпросмотре):** операция
«Заменить/Удалить» изображение адресует конкретную карточку по стабильному id,
а не по позиции; карточка N > 0 больше не правит карточку 0. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…30 и CF-39 сохранены.
1. **Корневая причина.** `_PreviewSide` передавал в обработчик индекс
   **изображения** (`onRemoveImage(question, imageIndex)`,
   `onReplaceImage(question, imageIndex)`), а
   `GenerationPreviewScreen._removeImage`/`_replaceImage` использовали его как
   индекс **карточки** (`_cards[index]`). «Добавить к вопросу/ответу» и иконка
   «Заменить» в шапке передавали константу `(…, 0)` и всегда адресовали
   карточку 0. У карточки 0 индексы совпадают, поэтому дефект не проявлялся;
   у карточки N > 0 первое изображение правила карточка 0.
2. **Контракт.** Действие с изображением — это (стабильная карточка, сторона,
   объект изображения); позиция в списке и индекс изображения не являются
   идентичностью. Устаревшая цель отменяет операцию, а не меняет соседний
   элемент.
3. **Исправление.** `_EditableCard.id` (монотонный счётчик, переживает
   `_rebuildCards(merge: true)`); callback-и типизированы
   `_RemoveCardImage`/`_ReplaceCardImage` с `cardId`/`question`/`image`
   (`image == null` — добавление). `_removeImage` ищет карточку по id и
   изображение по `identical`; `_replaceImage` делает то же после `await`
   пикера/чтения файла. Целевой карточки/изображения нет → тихая безопасная
   отмена; дописывания «на освободившееся место» нет. UI передаёт `card.id` и
   объект из отрисованной стороны. Схема БД, формат `media_json`, FSRS,
   `review_logs`, генерация и Study-маршруты не менялись.
4. **Async/persistence.** Две замены с завершением в обратном порядке, замена
   при перестройке списка (повтор упавших фрагментов), устаревшее изображение,
   отмена пикера и ошибка чтения — каждая операция сохраняет свою цель.
   Persistence проверен реальными `DriftGenerationCardStore` + `MediaStore`:
   payload → БД/файлы → повторное чтение `DriftCardRepository`/
   `DriftCardMediaRepository` → переоткрытие файловой БД; у A и C байты
   неизменны, у B — целевая карточка.
5. **Проверки.** RED — 14 failed / 5 passed (совпадение индексов на карточке 0
   маскирует дефект), GREEN — 20 widget + 3 persistence; связанные
   generation/cards/persistence — 292 passed; полный
   `fvm flutter test --no-pub` — **4358 passed + 4 skipped, 0 failed**
   (exit 0); `analyze` — No issues;
   `dart format` — 0 changed. Скриншоты «до/после» (реальные Flutter-рендеры) —
   `Redesign/audit/final/cf40/`; отчёт —
   `Redesign/audit/final/CF40_IMAGE_TARGET_FIX.md`; `ISSUES_REGISTER.md` /
   `REGRESSIONS.md` обновлены (CF-40 → fixed).
STOP GATE: CF-40 закрыт; CF-39 не менялся; новая волна редизайна не начата;
коммитов/push нет.

**2026-12-06 (CF-39 · «Почему?» и source anchor):** восстановлена сквозная
передача проверенного фрагмента источника в лист «Почему?». Ветка `main`,
HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет;
все изменения REDESIGN-04…30 сохранены.
1. **Корневая причина.** Предпросмотр показывал действие при
   `sourceAnchorText != null`, но поле заполнял только снятый с production
   v3-пайплайн (`SourceAnchorResolver`/`ContentModel`); P-путь (единственный
   production-путь, ADR-070/ADR-075) клал проверенную цитату в `sourceExcerpt`
   и не переносил её в якорь. Дополнительно `_EditableCard.toCard` терял поле,
   а JSON черновика его не хранит (это представление предпросмотра).
2. **Контракт.** SPEC A6.4/A8.4: «Почему?» активна при непустом
   `source_excerpt` и показывает фрагмент исходника; A8.4 нормализует пробелы
   и обнуляет цитату, если она не входит в материал; `SourceProvenanceStage`
   проверяет, что цитата — из **своего** юнита. Значит якорь = проверенная
   цитата своего юнита, а не соседний текст, имя файла или вопрос/ответ.
3. **Исправление.** `lib/domain/generation/source_anchor_text.dart`
   (`verifiedSourceAnchorText`, `sourceAnchorSectionOf`,
   `withVerifiedSourceAnchor`): anchor берётся только при дословном вхождении
   цитаты в текст своего юнита; раздел — реальный заголовок `headingPath`
   (имя файла разделом не считается). `GenerationPPathRunner._cardFromPayload`
   заполняет якорь в P4 и при resume; prompt-only/сканы — без якоря.
   Предпросмотр: условие и лист по `whySourceTextOf` (якорь; для старых
   карточек — `sourceExcerpt`), `toCard` сохраняет поля. Схема БД/JSON
   черновика не менялись: после перезапуска якорь восстанавливается из
   сохранённой цитаты и текста юнита плана P7.
4. **Поведение.** Карточки без источника (prompt-only/скан, цитата не
   подтверждена) — действия нет, пустой лист не открывается, «Без источника»
   сохраняется. Две карточки одного документа получают свои фрагменты; старые
   черновики и карточки не ломаются.
5. **Проверки.** RED — 4 падения data pipeline (`sourceAnchorText: null`) и
   4 UI (кнопки нет); GREEN — 23/23 новых (10 unit, 6 integration:
   TXT/DOCX/DOCX-два-раздела/PDF/prompt-only/resume, 7 widget); связанные
   `test/integration`, `test/widget/generation`, generation/card/review —
   **2022 passed**; полный `fvm flutter test --no-pub` — **4335 passed +
   4 skipped, 0 failed**; `analyze` — No issues; `dart format` — 0 changed.
   Реальные рендеры — `Redesign/audit/final/cf39/renders/`; отчёт —
   `Redesign/audit/final/CF39_SOURCE_ANCHOR_FIX.md`; `ISSUES_REGISTER.md` /
   `REGRESSIONS.md` обновлены.
STOP GATE: CF-39 закрыт; CF-40 не начат; дизайн карточек/листа, FSRS,
`review_logs` и маршруты Study не менялись.

**2026-12-05 (REDESIGN-30 · Final Polish):** заключительная полировка после
REDESIGN-26…29 — **8 локальных P3** + одна новая находка главной исправлены,
одна старая запись закрыта как obsolete. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет; все
изменения REDESIGN-04…29 сохранены.
1. **Исправлено.** P3-01 легенда «Затрудняюсь» (измеряемые 1–4 колонки вместо
   жёстких 2/4; воспроизводилось OpenDyslexic 320×150 % — 148,6 px в ячейке
   138 px; Inter помещается), P3-02 подсказка дока (перенос по словам +
   адаптивная высота дока: 320×150 % 168→188 px, состояние не влияет на
   сцену), P3-03 H1 генерации (`AppPageHeader.wrapTitle`, 3 строки на
   320×150 % вместо ellipsis), P3-04 «Картинка добавлена»/«заменена»
   (отдельная строка ARB), P3-05 «Без источника» (условие по проверенной
   цитате `sourceExcerpt`, а не по несуществующему в production `quoteRef`),
   P3-06 итоги Study на системе завершения (общий лист, мятная сцена, Manrope,
   закреплённые действия), P3-07 индикатор прокрутки формулы (маска краёв
   24 px по позиции; короткие формулы и состояние B не меняются побайтно),
   P3-08/CF-41 подписи KPI главной на кеглях 1,15–1,24 (измеряемая раскладка).
2. **AUD-18-04 — obsolete / not applicable.** Старого `_DeckMetrics` нет
   (REDESIGN-26 → `DeckStudySummary`); на 320×150 % ячейка 134 px, «ВСЕГО
   КАРТОЧЕК» 90,5 px — разрыва нет. Старый код не правился.
3. **Новые находки (не исправлялись, зарегистрированы).** `CF-39` P3 — кнопка
   «Почему?» в предпросмотре недостижима (`sourceAnchorText` не заполняется
   ни одним production-путём; SPEC A6.4 требует опору на `source_excerpt`);
   `CF-40` P2 — «Заменить/Удалить» картинку у карточки N>0 правит карточку 0
   (индекс изображения используется как индекс карточки).
4. **Ограничения.** На 320×150 % H1 занимает 3 строки, док +20 px, легенда
   при OpenDyslexic — 1 колонка (лист прокручивается, CTA закреплён).
   Промежуточные Stitch-отличия R26 (108/116, 11 px caps, 48/56 «+», верх
   карточки) — **принятые компромиссы**, косметическое выравнивание не
   выполнялось. CF-07 остаётся deferred/NO-GO.
5. **Проверки.** 8 новых наборов (40 проверок) — зелёные; полный
   `fvm flutter test --no-pub`, `analyze`, `dart format` — см. отчёт
   `Redesign/audit/final/REDESIGN_30_FINAL_POLISH.md` §10; рендеры «до/после» —
   `Redesign/audit/final/r30/{before,after}/`, харнесс — `tool/redesign30/`.
STOP GATE: REDESIGN-30 завершён; новая волна дизайна не начинается, CF-07 не
трогаем, Flutter не обновляем, коммитов нет.

**2026-12-05 (REDESIGN-29 · AUD-18-05 verification):** проверена адаптивная
сетка метрик завершения; **production-код не менялся**. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет;
все изменения REDESIGN-04…28 сохранены.
1. **Состав.** `CompletionMetricsGrid` используется только в Classic complete
   («Уверенно», «Сложные», «Время») и Classic Time Up («Пройдено»,
   «Уверенно», «Время»; без оценок — «Пройдено», «Время»). Practice, Feed End
   и Feed Time Up метрик не передают. «Пройдено» — реальная метрика той же
   сетки (time up), а не легенда оценок/KPI.
2. **Спорная точка 320×720@130 %.** Лист 288 px, ячейка при 3 колонках
   88 px; «Пройдено» = 83,32 px, требуется 87,32 px, запас 4,68 px;
   выбраны 3 колонки, подпись — 1 строка. «Уверенно» = 80,60 px (требуется
   84,60 px) — именно 84,6 является требованием подписи, а не шириной
   ячейки; потенциальное противоречие из задания снято. На 320×150 — 2
   колонки.
3. **Ошибка/решение.** Ошибки production-кода нет: измерения отчёта
   совпали, формула и safety gap соблюдены. Исправлено только объяснение
   REDESIGN-23 (+ ссылка на верификацию). `StudyResultsView`, легенда
   «Затрудняюсь» и `AUD-18-04` не затрагивались.
4. **Проверки.** Unit `session_completion_layout_test` — 25/25, widget —
   17/17 (добавлены Time Up 320×130/150, матрица 5 сочетаний, геометрия
   ячеек и safety gap), `test/widget/review/` — 294/294; `analyze` —
   No issues found; `dart format` — 0 changed. Реальные PNG —
   `Redesign/audit/final/integration/audit29/`; отчёт —
   `Redesign/audit/final/integration/AUD_18_05_VERIFICATION.md`.
STOP GATE: AUD-18-05 подтверждён; к AUD-18-04 не переходили.

**2026-12-05 (REDESIGN-28 · возврат после глобального обучения):** исправлен
источник завершения глобальной due-сессии. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет;
все незакоммиченные изменения REDESIGN-04…27 сохранены.
1. **Причина.** `ReviewSessionScreen` выводил origin из наличия плана:
   `plan == null ? deck : constructor`. `GlobalReviewPlanner` передаёт
   глобальную очередь как `SessionPlan`, поэтому после глобального обучения
   показывалось «К конструктору». Навигация (`context.pop()`) при этом уже
   возвращала на главную — неверной была подпись из-за потерянного источника.
2. **Контракт.** Новый доменный `SessionOrigin { deck, constructor,
   globalReview }`; `SessionPlan.origin` обязателен и задаётся создателем
   плана: `GlobalReviewPlanner` → `globalReview`, `SessionBuilder.plan` →
   `constructor`; маршрут колоды плана не создаёт → `deck`. Completion
   выбирает CTA исчерпывающим `switch`; destination остаётся стековым
   `context.pop()`. `SessionCompletionOrigin` — alias доменного типа; БД и
   persisted-модели не менялись.
3. **CTA.** Глобальная очередь — «К колодам» → главная библиотеки; колода —
   «К колоде»; конструктор — «К конструктору»; Practice/Feed без изменений.
   Статистика завершения, FSRS, `review_logs`, очередь и лимиты не менялись.
4. **Тесты.** Новый `test/widget/navigation/global_review_completion_test.dart`
   (4 реальные цепочки: global/deck/constructor + повторный запуск и отмена);
   +2 компонентных CTA-теста; origin-проверки planner/builder. RED —
   «К колодам»: найдено 0 при фактическом «К конструктору»; GREEN — новые
   4/4, связанный набор 194/194, полный `flutter test` —
   **All tests passed! +4259 ~4** (exit 0, ~6:54). `analyze` — 0 issues;
   format по 22 изменённым файлам — 0 changed.
5. **Рендеры.** 18 реальных PNG и контактный лист —
   `Redesign/audit/final/completion_r28/` (телефон/desktop, 100/150 %,
   completion и destination для трёх источников). Отчёт —
   `Redesign/audit/final/completion_r28/REDESIGN_28_IMPLEMENTATION.md`.
STOP GATE: задача завершена; `SessionCompletionView` визуально не менялся,
следующие дизайн-задачи не начинались.

**2026-12-05 (REDESIGN-26 · главная: реализация утверждённой C «Balanced
Library»):** реализована композиция C на production-коде без изменений
домена/FSRS/БД/маршрутов сессий. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет;
404+ pre-existing изменения дерева REDESIGN-04…23 сохранены.
1. **Шапка.** `AppTopHeader` получил title/trailing/height; `AppShell` на
   главной показывает «Мои колоды» и компактное создание (иконка 44 на
   телефоне, filled на ≥640). `HomeChromeScope` убирает вторую шапку
   `DecksScreen`; standalone-тесты сохраняют fallback.
2. **C-верх.** `DeckStudySummary`: due-блок 108×48 («37 к повторению»,
   семантика, play, 0 — нейтрально) + 3 KPI; на 360@100 % все четыре в одной
   строке; на 130–150 % due на всю ширину, KPI 2–3 колонки.
3. **Сетка.** Новый `deck_library_layout.dart`: 992→2×488, 1312→3×426,7,
   1632→4×396; одна ≤720; 688/320→1; зазор 16. Архивная
   `deckGridColumns`/`AppDeckCardTile` не тронуты.
4. **Карточка.** `DeckShowcaseCard` переписана внутри: полное имя без
   ellipsis, дата, 3 счётчика, прогресс 4 px, outlined «Учить»/«Просмотр»,
   «⋯»; ~125–130 px на 360; при 150 % CTA/счётчики перестраиваются.
5. **Фильтры.** `DeckFilterStrip`: одна горизонтальная прокручиваемая строка,
   resolver колеса (не скроллит страницу), ←/→, Tab/Enter, fade+chevron;
   `decks-filter-*`, зона 44.
6. **Глобальное «Учить».** `GlobalReviewPlanner`: due-only по всем активным
   колодам → существующий `ReviewQueue.build` (порядок/лимит) →
   `SessionPlan` → `/session/classic`; 0 due/лимит 0 не открывают сессию.
   Per-deck «Учить» не менялся.
7. **Состояния.** 0/1/5, 0 due, фильтр/поиск-пусто, загрузка/ошибка; empty C:
   мобильный C и desktop с «С чего начать» (7 новых ARB-строк, gen-l10n).
8. **Проверка.** Новые unit (сетка 2, план 3) и widget contract (15) тесты;
   обновлены REDESIGN-04 контракты под C. `dart format` clean,
   `analyze` — 0 issues, полный `flutter test` — **All tests passed! +4242 ~4** (7:08).
   Реальные рендеры — `Redesign/audit/final/home/flutter/` (11 PNG),
   контактный лист — `contact_sheet_flutter_r26.png`. Отчёт —
   `Redesign/audit/final/home/REDESIGN_26_IMPLEMENTATION.md`.
9. **Известное ограничение.** После глобальной сессии существующий
   `SessionCompletionView` видит origin `constructor` (план через extra) и
   предлагает «К конструктору»; экран завершения по границам R26 не менялся.
   При 0 due новые карточки не входят в глобальную кнопку (due-очередь).
STOP GATE: реализация завершена, ждём решения владельца.

**2026-12-05 (REDESIGN-25 · главная: 3 концепции, design only):**
этап исследования завершён без изменений Flutter-кода. Ветка `main`, HEAD
`c00a46b` не менялся; коммитов/push нет; дерево REDESIGN-04…23 сохранено.
Проведён аудит текущей главной и трёх предыдущих редизайнов (B Deck First,
чипы A, ADR-077); подтверждены причины: сумма отступов шапки, равные KPI
2 × 2, `Wrap` 3 + 1, вертикальная карточка ≈265 px, 3 колонки × 325 px на
1280. Созданы 3 концепции на одинаковых данных: A Compact Library (4 карточки
на 360), B Study First (hero «37 к повторению»), C Balanced Library (due-блок
37 + компактная статистика + 3 карточки). Для каждой — 0/1/5 колод,
360×800 и 1280×800, плюс адаптивные 320/390/430/800/1600 и 130/150 %.
Измерено: до первой карточки 252/300/260 px, карточка 127,6/138,3/127,2 px;
на 1280 2 колонки 488 (все 5 видны), на 1600 3 × 427; 3 колонки на 1280
отвергнуты (320 < 360). Stitch: новый проект `1125964167983052639`, DS
`15306790612504950679`, 6 базовых экранов + 12 вариантов = 18 screen ID;
raw сохранены, точные кадры загружены в те же screen ID, выборочная SHA-256
совпала. Старый проект/DS проверены и не перезаписаны. Рекомендация —
C Balanced Library (8,9/10) с переносами A и B. Отчёт:
`Redesign/audit/final/home/HOME_REDESIGN_CONCEPTS.md`, контактные листы
`contact_sheet_*.png`. STOP GATE: реализация — только после утверждения
владельцем; `lib/`, `test/`, `pubspec.yaml` не менялись.

**2026-12-05 (REDESIGN-23 · Wave 1.3 · `AUD-18-03` + `AUD-18-05` fixed):**
экран завершения сессии переработан одним владельцем общего компонента:
CTA «К колоде» больше не уходит под сгиб, подписи метрик «Уверенно»/«Сложные»
не рвутся по буквам. Ветка `main`, HEAD не менялся
(`c00a46bfd1d04c0acf02c38fde4c18b153545098`); коммитов/push нет; дерево
REDESIGN-04…22 (включая AUD-18-01 Refinement и AUD-18-02) сохранено.
1. **Причина AUD-18-03.** В compact-ветке Classic complete/time up hero был
   фиксирован, лист не имел своей прокрутки, а CTA стоял последним элементом
   `SingleChildScrollView(hero + лист)`: суммарная высота превышала окно.
   RED воспроизвёл координаты аудита на 320×720@150 % —
   `cta=(16,691)–(304,739)`, `bottom=739` при 720. Дополнительно та же причина
   нашлась на 320×130 (`bottom=748`) и на 800×600 при 100/130/150 %
   (`617/702/732`).
2. **Причина AUD-18-05.** `_MetricsGrid` всегда строил 3 колонки и делил
   ширину на три; на 320×150 ячейка 88 px, «Уверенно» в Inter 12 w700
   ls 0.5 × 1.5 занимает 92,38 px → перенос внутри слова. RED: 2 строки.
3. **Фикс.** Новый локальный слой
   `lib/ui/review/completion/session_completion_layout.dart`:
   `SessionCompletionSheet` с режимом `pinnedCta` (hero фиксирован, лист
   `Expanded`, тело листа — `SingleChildScrollView` с ключом
   `completion-sheet-scroll`, CTA закреплён внутри белого листа над
   SafeArea), `CompletionMetricsGrid` с измеряемыми 1–3 колонками
   (`completionLabelMinWidth` → `TextPainter` с тем же `TextStyle`/
   `TextScaler`; `completionMetricColumns` → `cell >= widest + 4`),
   `completionHeroHeight` и порог `kCompletionSheetMinHeight = 96`.
   Ветки сохранены: non-compact/Feed End — прежний лист без прокрутки,
   Practice/Feed Time Up — лист `fill` без метрик; ниже ~476 px высоты
   закрепление заменяется прежней прокруткой всей страницы (без сжатия hero).
   CTA/навигация по `origin`, значения и порядок метрик, полоса оценок и note
   не менялись; ellipsis/уменьшение кегля/скрытие статистики не применялись.
4. **Результаты.** Матрица 6 viewport × 3 масштаба: 18/18 — CTA целиком
   в области экрана (`bottom <= height`), SafeArea учтён; на 320×150 —
   2 колонки метрик и одна строка на каждую подпись, на остальных
   17 сочетаниях — 3 колонки, подписи одной строкой. Пиксельный паритет:
   Practice (2 сценария), Feed End (3 сценария, включая реальный маршрут),
   Feed Time Up, non-compact `classic_320x720_100` и `classic_1280x800_100` —
   0 изменённых пикселей.
5. **Тесты.** Новые `test/widget/review/session_completion_layout_test.dart`
   (14; включая проход Classic через `ReviewSessionScreen` на 320×150,
   нажатие CTA возвращает в колоду, прокрутка тела не нажимает кнопку,
   SafeArea с индикатором 34 px, resize) и
   `test/unit/ui/session_completion_layout_test.dart` (20). RED — 2 failed
   (`bottom=739.0`; подписи 2 строки); GREEN — 14/14 и 20/20; полный прогон —
   **4222 passed + 4 skipped**, exit 0 (было 4188 + 4; +34); `analyze` —
   **No issues found!**; format — 0. Существующие
   `session_completion_view_test`, Practice/Feed/ReviewSession тесты не
   правились.
6. **Артефакты.** `Redesign/audit/fixes/wave1/AUD-18-03-05/` — README,
   `screenshots/before|after` (по 15 реальных Flutter-рендеров), contact sheet
   15 пар, `evidence/geometry-before|after.tsv`, `pixel-diff.tsv`,
   RED/GREEN/полный/analyze/format/git. Harness — `tool/audit23/`.
7. **Ограничения.** Прокручиваемое тело листа без fade/divider: на 320×150
   строка легенды обрезается по нижней границе scroll-области (контент доступен
   прокруткой); окно ниже ~476 px (альбом 720×320@150) остаётся на прокрутке
   всей страницы; легенда разбивки оценок по-прежнему `maxLines: 1` на 320×150
   (существующее поведение, вне AUD-18-05); реальные устройства/тёмная
   тема/OpenDyslexic не проверялись.
8. **Границы.** `StudyResultsView`, Practice/Feed-движки, FSRS, `review_logs`,
   БД, маршруты, токены, ARB, `pubspec`, главная и KPI колод не менялись.
   AUD-18-04 остаётся открытым. STOP GATE.

**2026-12-05 (REDESIGN-22 · AUD-18-01 Refinement: R1/R2/R3 + SnackBar):**
refinement закрыт. Ветка `main`, HEAD не менялся
(`c00a46bfd1d04c0acf02c38fde4c18b153545098`); коммитов/push нет; дерево
REDESIGN-04…21 сохранено.
1. **R1 Undo.** `AppMessageRelay` хранит типизированное сообщение с
   `UndoDeckArchiveAction(deckId)` (только данные; без `BuildContext`,
   callback-ов и UI-объектов). `SessionNotice` показывает «Отменить»;
   `SessionNoticeMixin.runSessionNoticeAction` вызывает
   `DeckRepository.unarchiveDeck` — прежнюю операцию снекбара. 8 секунд
   (остаток), повторное нажатие заблокировано, крестик/истечение снимают
   действие, после успеха — `archiveRestoredMessage`; выполненное действие
   забывается, чтобы не появиться в следующей сессии.
2. **R2 Card overlap.** Classic/Practice: notice — in-flow `Column` между
   карточкой и доком, высота карточки пересчитывается после notice, потолок
   40 % сцены, текст 4–6 строк с внутренней прокруткой. Feed: notice —
   `Column`-слот под PageView, выровнен по колонке карточки. Геометрия:
   `cardOverlap=true` 6/6 до → 0 после; Feed `dockOverlap=true` до → false.
3. **R3 Empty state.** `ReviewCompletionEmptyView` получил слот `notice`;
   Classic/Practice/Feed показывают сообщение в пустой сессии; повторный
   запуск его не воспроизводит.
4. **SnackBar isolation.** Убраны безусловные `clearSnackBars`/
   `removeCurrentSnackBar`: без сообщения messenger не трогается; с
   сообщением снимается только текущий снекбар и только при data-only
   флаге видимости. Очередь посторонних SnackBar сохраняется.
5. **Проверки.** +33 теста; RED — 23 failed / 2 passed; GREEN — 33/33,
   `test/widget/decks + review + study` — 627/627, полный прогон —
   **4188 passed + 4 skipped**, exit 0; `analyze` — **No issues found!**;
   format — 0. Артефакты —
   `Redesign/audit/fixes/wave1/AUD-18-01-refinement/` (README, 9 before +
   11 after PNG, contact sheet, geometry/RED/GREEN/полный/analyze/format),
   harness — `tool/audit22/`.
6. **Границы.** AUD-18-03/04/05, CF-07, completion/KPI не трогались.
   STOP GATE.

**2026-12-05 (REDESIGN-21 · Wave 1.2 · `AUD-18-01` fixed):**
снекбар предыдущего экрана больше не перекрывает нижний док учебной сессии:
активное сообщение переносится в существующий in-flow `SessionNotice` над
доком. Ветка `main`, HEAD не менялся
(`c00a46bfd1d04c0acf02c38fde4c18b153545098`); коммитов/push нет;
накопленные незакоммиченные изменения REDESIGN-04…20 и AUD-18-02 сохранены.
1. **Причина.** Снекбар живёт в корневом `ScaffoldMessenger` и переезжает
   через маршрут; док Classic/Study — обычный ребёнок `body`, а не
   `bottomNavigationBar`, поэтому `Scaffold` ставит floating-снекбар ровно
   поверх дока. RED: `SnackBar=(0,774)–(390,844)`,
   «Показать ответ»=`(20,780)–(370,832)`, `overlap=true`, тап теряется.
2. **Фикс.** Новый `AppMessageRelay` (`lib/ui/components/app_message_relay.dart`)
   запоминает последнее сообщение в точках показа (`showAppMessage`,
   `showArchivedUndoSnackbar`, уведомления старта) и отдаёт его один раз;
   `SessionNoticeMixin` забирает сообщение в первом `didChangeDependencies`,
   очищает очередь снекбаров и убирает текущий кадром позже (`setState`
   мессенджера во время build запрещён — проверено probe-тестом).
   `StudyScene` получил in-flow слот `notice` над доком (потолок 40 % высоты
   сцены); `SessionNotice` — `liveRegion`, без ellipsis (до 6 строк, дальше
   внутренняя прокрутка). Typing/Test/TrueFalse переведены с
   `showAppMessage` на `showSessionNotice`, Match получил миксин и слот в
   игровой сцене. Classic/Practice/Feed получают adoption через общий миксин
   без изменения layout; completion, FSRS, `review_logs`, правила ответов,
   маршруты, токены и ARB не менялись.
3. **Тесты.** Новые `test/unit/ui/app_message_relay_test.dart` (10) и
   `test/widget/review/session_message_dock_test.dart` (22): S1, матрица
   320/360/390/430/800/1280, длинный текст 320×150 (без ellipsis, прокрутка,
   верх на экране), два сообщения, отсутствие устаревшего во второй сессии,
   desktop, resize, live region, Test/Typing/TrueFalse/Match, ошибки
   сохранения/undo → notice, ручное и авто-скрытие без смещения дока, Typing
   с клавиатурой и long+keyboard 320×150 без overflow, Practice, снекбар вне
   сессии. RED — 18 failed / 1 passed, координаты сохранены в
   `evidence/red-widget-contract.log`; GREEN — 22/22. Полный прогон —
   **4155 passed + 4 skipped (live)**, exit 0 (было 4123 + 4; +32 новых);
   `analyze` — **No issues found!**; format — 0 changed.
4. **Артефакты.** `Redesign/audit/fixes/wave1/AUD-18-01/` — README,
   `screenshots/before|after` (по 8 реальных Flutter-рендеров; до —
   снекбар перекрывает док, после — notice над доком), contact sheet,
   `evidence/geometry-before|after.tsv` (8/8 `snackbar_overlap=true` до;
   8/8 `snackbar=0`, `overlap=false` после), RED/GREEN/полный/analyze/format.
   `tool/audit18/` и артефакты AUD-18-02 не тронуты; новый harness —
   `tool/audit19/`.
5. **Ограничения.** Action «Отменить» архивации переносится только текстом
   (восстановление — в «Архиве»); длинное сообщение в notice ограничено
   6 строками с внутренней прокруткой; Classic/Practice/Feed остаются
   overlay-слоем над доком (на 320×150 длинный текст может закрыть часть
   карточки, но не док); пустое состояние сессии adoption выполняет, но
   notice не рисует; реальные устройства/тёмная тема/OpenDyslexic и
   нативные клавиатуры не проверялись (только `FakeViewPadding`).
6. **Следующее действие.** STOP GATE: AUD-18-01 закрыт; AUD-18-03/04/05,
   completion/KPI и CF-07 не трогались и ждут отдельных заданий.

**2026-12-05 (REDESIGN-20 · Wave 1.1 · `AUD-18-02` fixed):**
исправлено единственное P1 аудита REDESIGN-18 — LaTeX-формула выходила за
карточку на 320 × 720 × 150 % (`A RenderLine overflowed by 9.9 pixels on the
right.`). HEAD не менялся: `c00a46bfd1d04c0acf02c38fde4c18b153545098`;
коммитов/push нет; незакоммиченное дерево сохранено.
1. **Причина.** `Math.tex` в `WidgetSpan` получает `колонка / textScaleFactor`
   (160 px) при естественной ширине 169.9 px; `RenderLine` не переносит и не
   масштабирует выражение и клипует его. CF-07 ни при чём.
2. **Фикс.** Новый общий `MathFormulaView`
   (`lib/ui/cards/content/math_formula_view.dart`): A — помещается (масштаб
   1.0), B — превышение ≤ 10 % → уменьшение до колонки (репро 0.9417),
   C — больше 10 % → локальная горизонтальная прокрутка при естественном
   размере (touch, мышь, Shift+колесо). Подключено в `latex_text.dart`
   (inline + display) и `latex_spans.dart`; экраны, движки, БД, FSRS,
   `review_logs`, маршруты, токены, ARB, `pubspec` не менялись.
3. **Тесты.** Новые `test/widget/cards/latex_overflow_test.dart` (19),
   `test/widget/review/classic_latex_overflow_test.dart` (5) и +7 в
   `test/widget/study/study_mode_latex_test.dart`; RED-сообщения сохранены
   (`… 9.9 / 272 / 181 / 31 / 72 / 48 px`; Study `603 / 314 / 159 px`).
   Полный прогон — **4123 passed + 4 skipped (live)**, exit 0; `analyze` —
   **No issues found!**; format — 0 changed.
4. **Артефакты.** `Redesign/audit/fixes/wave1/AUD-18-02/` — README, `before/`
   (15 PNG, пять Classic-кадров байт-в-байт как у аудита), `after/` (15 PNG),
   `evidence/` (RED/GREEN/полный прогон/analyze/формат/пиксельный diff/git),
   `compare_*` и contact sheets. Паритет fitting-формул: 2–6 пикселей из
   1–2 млн (субпиксельная растеризация).
5. **Регистр.** Статус аудита записан в
   `Redesign/audit/final/integration/REGRESSIONS.md` §AUD-18-02 (этот ID
   ведётся там, а не в `ISSUES_REGISTER.md` с CF-нумерацией).
6. **Следующее действие.** STOP GATE: AUD-18-02 закрыт; AUD-18-01/03/04/05
   не трогались и ждут отдельного задания; CF-07 — deferred.

**2026-12-05 (REDESIGN-18 · финальный интеграционный аудит; код не менялся):**
после Wave 3 проверен весь редизайн как единый продукт. Вердикт —
**CONDITIONALLY READY**: P0 — 0, P1 — 1, P2 — 4, P3 — 5 (новые `AUD-18-01…10`);
P1 — LaTeX-формула обрезается на 320 × 720 × 150 %. Отчёт —
`Redesign/audit/final/integration/FINAL_INTEGRATION_AUDIT.md`; находки —
`REGRESSIONS.md`; индекс — `SCREENSHOT_INDEX.md`; прогоны — `TEST_SUMMARY.md`.
1. **Объём.** 16 экранов + диалоги/листы + 4 состояния оболочки; 10 сквозных
   сценариев (81 проверка), 10 инвариантов, **389 реальных Flutter-рендеров**
   (320/360/390/430 × 100/130/150 %, 800 × 600, 1280 × 800, shell
   640/1024/1600), 358 матричных рендеров → 1 `overflow` (AUD-18-02).
2. **P2.** `AUD-18-01` плавающее сообщение приложения полностью перекрывает
   док сессии (Rect `(0,774)–(390,844)` против кнопки `(20,780)–(370,832)`,
   тап теряется); `AUD-18-03` CTA завершения Classic ниже сгиба на 320 × 150 %
   (нижние 19 px); `AUD-18-04` KPI «К повторению» рвётся по буквам на
   320 × 150 %; `AUD-18-05` метки метрик завершения рвутся по буквам.
3. **P3.** `AUD-18-06` подсказка дока обрезана; `AUD-18-07` H1 генерации
   обрезан на 320 × 150 %; `AUD-18-08` при добавлении первой картинки
   сообщение «Картинка заменена»; `AUD-18-09` итоги Study-режимов — старый
   визуальный язык (отложенный `StudyResultsView`); `AUD-18-10` пометка
   «Без источника» недостижима (`quote_ref` обязателен в P-пути).
4. **Проверки.** Полный `flutter test` — **4092 passed + 1 skipped**, exit 0;
   `flutter analyze` — **No issues found!**; `dart format tool/audit18` —
   0 changed. Harness — `tool/audit18/` (только аудит, вне CI).
5. **Инварианты.** Лента: `recordReview calls=0`, `due`/`fsrs_json` не
   меняются; Practice: `fsrs=0`, `mode='practice'`; двойное нажатие оценки —
   1 запись; отмена выхода сохраняет состояние; CTA соответствуют источнику;
   time-up блокирует оценки; CF-21 и скачок шапки Ленты не воспроизведены.
6. **Границы.** `lib/`, `test/`, `integration_test/`, `pubspec.yaml`, БД,
   роуты, golden-файлы не менялись (mtime-проверка: 0 файлов после старта
   аудита). reset/clean/stash/checkout/commit/push не выполнялись;
   незакоммиченное дерево сохранено (64 modified + 316 untracked).
7. **Следующее действие.** STOP GATE: владельцу — утвердить приоритеты
   (`REGRESSIONS.md`) и план исправлений; CF-07 остаётся deferred (NO-GO).

**2026-12-04 (REDESIGN-17 · Wave 3 · Practice: `CF-16` fixed):**
Practice переведена на Classic-сцену/док/шапку; движок и журнал не менялись.
Полный прогон — **3882 passed + 1 skipped**, exit 0; `analyze` — 0; формат — 0
changed. Коммитов/push нет. Отчёт —
`Redesign/audit/fixes/wave3/PRACTICE_IMPLEMENTATION_REPORT.md`.
1. **CF-16.** `ClassicStudyAppBar` + аддитивные `info`/`infoTooltip`/`onInfo`
   (`review-info`), `ClassicControlDock` + аддитивный `revealKey`
   (`practice-reveal`), новый `ClassicStudyScene` (pixel-identical извлечение
   из Classic-экрана), `PracticeSessionScreen` на
   `ClassicStudyScene`/`ClassicStudyCard`/`ClassicControlDock`.
   Прогресс — позиция `rated+1 / total` + сегменты; оценки — в доке;
   счётчик/undo/why/info — в шапке; карточка 500/640; ответ прокручивается.
2. **Pixel-parity Q2.** Classic «до» (REDESIGN-14) vs «после»
   (`evidence/classic-after`): полное изображение — 0,0913 % (только шапка,
   bbox 605,46–744,69, CF-02); ниже шапки — **0 пикселей, max delta 0**.
   Доказательство: `evidence/classic-parity.txt`.
3. **Тесты.** RED — 3 passed / 5 failed (ожидаемо); GREEN —
   `practice_redesign_test` (8) + существующий Practice (7) = 15;
   `test/widget/review` — 202; `review_session_flow` — 3; полный — 3882 + 1.
   Существующий `practice_session_screen_test.dart` не менялся.
4. **Файлы.** `classic_study_app_bar.dart`, `classic_control_dock.dart`,
   новый `classic_study_scene.dart`, `review_session_screen.dart`,
   `practice_session_screen.dart`, новый `practice_redesign_test.dart`,
   audit `tool/audit17/classic_parity_test.dart`. `pubspec.yaml` не менялся;
   незакоммиченные изменения предыдущих редизайнов сохранены.
5. **Скриншоты.** «До» — `Redesign/audit/fixes/wave3/evidence/before/practice/`
   (контактные листы старого аудита + audit14 PNG); «после» —
   `wave3/screenshots/practice/` (65 PNG) и `wave3/contact_sheet*.png`.
6. **Ограничения.** CF-22 (пустота короткого вопроса) и CF-07 (переносы) — не
   в этом этапе; image-golden показывает placeholder; loading — старый
   `ReviewLoadingView`; `practiceRatedLabel` больше не используется (ARB не
   чистился); `SessionProgressStrip`/`ReviewToolbar` — legacy.
7. **Следующее.** CF-17, Test: RED общего каркаса + Test, затем
   реализация, GREEN, analyze, визуальная проверка; далее Typing → Match →
   True/False.

**2026-12-04 (REDESIGN-17 · Wave 3: аудит и план Practice/Study; код не менялся):**
`CF-16`, `CF-17`, `CF-19`, `CF-20`, `CF-07` — planned; `CF-22` — planned с
гейтом владельца (меняет Classic B+). Реализация **не начиналась**; коммитов
и push нет. Отчёт — `Redesign/audit/fixes/wave3/README.md`; план —
`WAVE3_IMPLEMENTATION_PLAN.md`.
1. **Состав волны сверен с регистром:** ровно шесть P2 (`CF-07`, `CF-16`,
   `CF-17`, `CF-19`, `CF-20`, `CF-22`); P3 (`CF-23…CF-38`) и QA не входят;
   `CF-21` — not reproduced. Зависимость: Practice первой, Study — по одному
   режиму; CF-07 — отдельный ADR.
2. **Practice (CF-16).** Подтверждён разрыв с Classic: `SessionCard` на всю
   высоту (~690 px), серая рамка, оценки внутри нижней полосы, синяя полоса
   «оценено», шапка без счётчика; 65 реальных PNG. План: `ClassicStudyCard` +
   `ClassicControlDock`, шапка Classic + optional info, прогресс-сегменты
   `rated+1 / total`; `PracticeSessionEngine`/FSRS не трогать.
3. **Study (CF-17).** Четыре режима с разной геометрией: пустота 330–380 px
   сверху, три разные обратные связи, действия в разных местах; на 150 %
   «Показать ответ»/«Неверно» ломаются, diff «Ввода» нечитаем
   (`определневерниео`), сетка «Пар» становится одноколоночной. План: общий
   каркас (`StudyScene`, `StudyActionDock`, `StudyFeedbackPanel`,
   Classic-шапка) при сохранении тел/ключей режимов; `StudyResultsView` —
   только представление (Q4).
4. **CF-19/CF-20.** 640–1024: раскрываемая рейка (default collapsed) +
   Tooltip/Semantics. Предпросмотр: скрыть нулевые блоки изображений,
   компактная «Добавить изображение» (существующие ARB), presentation-only.
5. **CF-22.** Запрет §10 менять Classic конфликтует с пунктом волны; план —
   вариант A (top-anchor только текста) после отдельного «да»; изображения/
   640-вариант не трогаются.
6. **CF-07.** Аудит расширил проблему на Practice/Study. На Flutter 3.47.9
   soft hyphen даёт перенос, но дефис не рисуется; `Hyphens` API появился
   позже. Рекомендация — spike D (своё soft hyphen + painter), E (Flutter
   upgrade) как enabler; зависимость не добавлять. ADR-черновик:
   `TYPOGRAPHY_ADR_PROPOSAL.md`.
7. **Проверки.** `tool/audit17` — 25/25 групп, **167 PNG** (360/390/430 ×
   100/130/150 %, 800×600, 1280×800) + 5 контактных листов; `analyze` —
   **No issues found!**; `dart format tool/audit17` — 0 changed. `lib/`,
   `test/`, `pubspec.yaml` не менялись (mtime после старта сессии — ни одного
   файла; `pubspec.yaml` — 2026-12-03).
8. **Границы.** Не менялись FSRS, `PracticeSessionEngine`,
   `StudySessionController`, проверка ответов, БД, генерация, импорт,
   главная (контент), Classic B+ (кроме гейта CF-22), Feed C+, Completion C.
   `ISSUES_REGISTER.md`/`FIX_PRIORITY_PLAN.md` обновлены статусами
   `planned`; P3 не тронуты.
9. **Следующее действие.** STOP GATE: утвердить план и Q1–Q12
   (`WAVE3_IMPLEMENTATION_PLAN.md` §12); после — этапы 0–12, начиная с
   красной фазы; Practice первой.

**2026-12-04 (REDESIGN-16 · Wave 2: закрыты 12 P2 из REDESIGN-14; `CF-21` не воспроизведён):**
`CF-04`, `CF-05`, `CF-06`, `CF-08`–`CF-15`, `CF-18` исправлены; Wave 3 не
начиналась; коммитов и push нет. Отчёт —
`Redesign/audit/fixes/wave2/IMPLEMENTATION_REPORT.md`.
1. **CF-04.** Причина — `GoRouter` без `errorBuilder`: английская «Page Not
   Found» и сырой `GoException`. Добавлен русский `RouteNotFoundScreen` (ARB
   `routeNotFoundTitle/Message/HomeAction`, кнопка на `/`); маршрут и исключение
   не показываются. Тест `route_not_found_test.dart` (5).
2. **CF-05.** Ряд чипов с горизонтальным скроллом без аффорданса. На <600 px и
   кегле ≥130 % — компактное меню (активный раздел + все пять с полными
   названиями); на широком — чипы с подсказками прокрутки и минимальным
   автоподведением. Тест `settings_nav_test.dart` (5); D22 обновлён.
3. **CF-06/CF-13.** «Прогресс изучения» — `Wrap` (заголовок/счётчик/процент
   переносятся целыми блоками); дата архивации — порог 360 px и перенос без
   ellipsis. Тесты `deck_progress_test.dart` (5), `archive_date_test.dart` (4).
4. **CF-08/CF-09/CF-10.** `GenerationSectionLabel` на `Wrap` (заголовок без
   ellipsis, счётчик ниже); бейдж типа закреплён ещё в Wave 1; короткий title
   AppBar на телефоне; строка «Изображение 1» — `Wrap`; баннер авто-изображений
   — `LayoutBuilder`. Тесты `generation_section_label_test.dart` (5),
   `generation_preview_header_test.dart` (5).
5. **CF-11/CF-12.** KPI: одна колонка при ширине <560 и кегле ≥130 %, ряды на
   `IntrinsicHeight`; heatmap: подпись месяца сдвигается внутрь видимой зоны
   прокрутки (`clampMonthLabelX`). Тесты `statistics_kpi_layout_test.dart` (5),
   `statistics_charts_test.dart` (+5).
6. **CF-14/CF-15.** «Читать целиком» — только при реальном переполнении
   (`_overflow`), `_isLong` удалён; описание Classic — «вопрос, ответ и четыре
   оценки» (ADR-045). Тесты `feed_read_full_test.dart` (5),
   `deck_modes_sheet_text_test.dart` (1).
7. **CF-18/CF-21.** Итоги Study: `AppActionBar` закреплён снизу, итог
   прокручивается (`study_results_cta_test.dart`, 2). `CF-21`: перекрытия нет —
   `Scaffold.bottomNavigationBar` уже исключает тело; добавлен регрессионный
   тест `generation_bottom_panel_test.dart` (2), код не менялся.
8. **Проверки.** `fvm flutter test --no-pub --exclude-tags golden,live` —
   **3874 passed + 1 skipped, exit 0** (базовая линия 3825 + 1; +49).
   `analyze` — **0 issues**; `dart format --set-exit-if-changed` — **0 changed**
   (903 файла; +audit-харнесс 904). `build windows --release --no-pub` —
   `cardflow.exe` (54,5 с). Golden/audit `tool/audit16/shots_wave2_test.dart` —
   14/14, 25 PNG «после» + 15 «до» (аудит), 14 контактных листов.
9. **Границы.** Не менялись FSRS, `review_logs`, БД/схема, маршруты (кроме
   `errorBuilder`), движки сессий, Practice, Study-режимы целиком, генерация
   данных, `ClassicStudyCard`, док и анимация переворота. Правки — 15
   продуктовых файлов (2 новых). `ISSUES_REGISTER.md`/`FIX_PRIORITY_PLAN.md`
   обновлены только статусами Wave 2. 56 файлов предыдущих редизайнов
   сохранены; reset/clean/commit/push не выполнялись.
10. **Ограничения.** CF-05: кнопка меню рассчитана на текущие русские подписи;
    CF-12: частично видимая подпись сдвигается к краю (до ~30 px от колонки);
    CF-14: ссылка может мигнуть на первом кадре; CF-11: плитка удержания без
    данных остаётся длинной (D6); не проверены safe-area/клавиатура/landscape
    на устройстве; golden в CI (QA-03) по-прежнему нет.

**2026-12-04 (REDESIGN-15 · Wave 1: закрыты три P1 из REDESIGN-14):**
`CF-01`, `CF-02`, `CF-03` исправлены; Wave 2 не начиналась; коммитов и push нет.
Отчёт — `Redesign/audit/fixes/wave1/IMPLEMENTATION_REPORT.md`.
1. **CF-01.** Причина — несовпадение порядка `placeholders` ARB
   (`total, correct`) с вызовом `(correct, total)`. Контракт закреплён за
   локализацией: в ARB порядок `correct`, `total`; генерация даёт
   `studyResultsScore(int correct, int total)`. Текст
   «Верно: {correct} из {total}» не менялся, вызовы режимов и
   `StudyResultsView` не трогались. Тест
   `test/widget/study/study_results_score_test.dart` (7): 2/8, 0/8, 8/8, 1/1
   и все четыре режима.
2. **CF-02.** Причина — `titleSpacing: 0` у `AppBar`: нет гарантированного
   зазора, `NavigationToolbar` прижимал центрированный заголовок к экшенам
   (замер до правки: gap = 0,0 px на 130/150 %). Исправление: `titleSpacing`
   8 px, Tooltip с полным именем при эллипсисе, компактные зазоры счётчика
   (−8 px справа) — на 360/150 % «Биология клетки» помещается целиком.
   Высота шапки 74 px не изменилась; карточка, док и переворот не тронуты.
   Тест `test/widget/review/classic_study_app_bar_test.dart` (11).
3. **CF-03.** Причина — бейдж типа в `Expanded` (схлопывание до полоски) и
   негибкая строка «чекбокс + подпись» (overflow 16 px). Строка выбора стала
   `Expanded` с переносом, тип карточки — intrinsic-чип в отдельной строке
   метаданных `Wrap`; у `AppStatusChip` появился opt-in `wrapLabel`. Тест
   `test/widget/generation/generation_preview_tile_test.dart` (4). Побочно
   закрыт `CF-09`; его статус в реестре не менялся.
4. **Проверки.** `fvm flutter test --no-pub --exclude-tags golden,live` —
   **3825 passed + 1 skipped, exit 0** (базовая линия 3803 + 1; +22 новых).
   `fvm flutter analyze --no-pub` — **0 issues**. `fvm dart format
   --set-exit-if-changed lib test integration_test` — **0 changed**
   (890 файлов). Golden/audit: `tool/audit15/shots_wave1_test.dart` — 13/13,
   50 PNG (25 «до» + 25 «после»), 4 контактных листа в
   `Redesign/audit/fixes/wave1/`.
5. **Границы.** Не менялись FSRS, `review_logs`, БД/схема, маршруты, движки
   сессий, генерация, `ClassicStudyCard`, док и анимация переворота. Правки —
   6 продуктовых файлов. `ISSUES_REGISTER.md`/`FIX_PRIORITY_PLAN.md` обновлены
   только статусами CF-01…03. 56 файлов предыдущих редизайнов сохранены;
   reset/clean/commit/push не выполнялись. Скриншоты «до» получены временным
   возвратом трёх правок с последующим восстановлением из резервной копии
   (MD5 сверены) и повторными зелёными тестами.
6. **Ограничения.** На 360/150 % при видимом undo и двузначном счётчике имя
   колоды сокращается эллипсисом (полное — в Tooltip). В предпросмотре
   генерации строка действий изображения сжимает «Изображение 1» в колонку на
   360/150 %, а баннер авто-изображений переполняется (тестовый шрифт) — это
   вне CF-03 и остаётся следующей итерации вместе с Wave 2.

**2026-12-04 (REDESIGN-13: completion C · Motivational Finish реализован):**
все пять review-сценариев используют один `SessionCompletionView`; отчёт —
`Redesign/implementation/completion/IMPLEMENTATION_REPORT.md`.
1. **UI-модель.** `SessionCompletionData` — sealed-типы `ClassicCompletion`,
   `ClassicTimeUpCompletion`, `PracticeCompletion`, `FeedEndCompletion`,
   `FeedTimeUpCompletion`; origin только `deck`/`constructor`. Отдельный
   `SessionRatingCounts`; `planProgressPercent` только у Classic Time Up
   (`rated/total×100`, clamp 0–100, `null` при total=0, не персистится).
2. **Компоненты.** `lib/ui/review/completion/`: data/theme/view/seal/
   rating-strip/empty. CTA deck → «К колоде», constructor → «К конструктору»,
   practice → «К колоде»; навигация — прежний `context.pop()`.
3. **Classic.** Terminal app bar не строится; Complete показывает результат,
   «Уверенно», «Сложные», время и разбивку; Time Up — remaining,
   `Пройдено N %`, «Уверенно», время. `Duration` фиксируется при
   `isCompleted`/`_timeExpired`, не в `build`. `_repeatSession`/`onAgain`/старые
   `ReviewCompletedView`/`ReviewTimeUpView` удалены.
4. **Practice.** `_PracticeCompletedView` удалён; только count и note
   «Тренировка не меняет расписание повторений»; app bar в терминальном
   состоянии скрыт.
5. **Feed.** Completion — последняя страница существующего `PageView`;
   header/rail — overlay и скрываются без изменения высоты viewport; свайп
   назад и маршрут сохранены. Feed End: «Конец ленты»/«N карточек в ленте», без
   «Просмотрено». Feed Time Up: «Остановились на карточке N из M», без
   процентов/времени/разбивки; `FeedEndCard`/`FeedTimeUpCard`/`FeedEmptyView`
   удалены.
6. **Empty.** Все review-пустые состояния — `ReviewCompletionEmptyView`;
   дневной лимит сохраняет три действия и callbacks. Общие `ReviewEmptyView`,
   `AppEmptyState`, `confirmReviewExit`, `StudyResultsView` и Study-режимы не
   менялись.
7. **ARB.** Добавлен единый `sessionCompletion*` (ICU-плюрализация). Удалены
   подтверждённо неиспользуемые `reviewSummary*`, `reviewAgainAction`,
   `reviewToDeckAction`, `feedEndTitle`, `feedEndMessage`; `reviewDone`
   оставлен для Study. Массовой чистки нет.
8. **Проверки.** `fvm flutter test --no-pub --exclude-tags golden,live` —
   `+3803 ~1` (All tests passed); `fvm flutter analyze --no-pub` — 0 issues;
   `fvm dart format --set-exit-if-changed lib test tool` — 0 changed;
   `fvm flutter build windows --no-pub` — Release `cardflow.exe` собран.
   Golden/audit: 10 tests, 17 PNG, контактный лист.
9. **Границы.** FSRS, `review_logs`, БД/схема, дневные лимиты, маршруты,
   `PracticeSessionEngine`, `FeedSessionEngine`, статистика и Study не менялись.
   Скриншоты 130–150 %: метрики в три колонки, легенда оценок 2 × 2; empty и
   compact-ветки прокручиваются при нехватке высоты.

**2026-12-04 (REDESIGN-12: финализация completion-плана — Q1–Q9 утверждены):**
документы экрана завершения приведены к единому контракту. Flutter-код, тесты,
`pubspec.yaml`, FSRS, `review_logs`, БД и маршруты в этой итерации **не
менялись**; реализация не начата.
1. **Q1.** «Ещё раз» удалено из завершения; `onAgain` не передаётся.
   `_repeatSession` удаляется только после проверки ссылок. Проверено:
   единственный вызов — `review_session_screen.dart`; `onAgain` используется
   только старым `ReviewCompletedView`.
2. **Q2.** `SessionCompletionView` — полноэкранная последняя страница
   существующего `PageView` ленты. `FeedHeader` и `FeedProgressRail` на ней
   скрываются; свайп назад, `PageView` и маршрут сохраняются. Отдельный маршрут
   и «компактная карточка» исключены.
3. **Q3.** Лента: заголовок «Конец ленты», подпись «N карточек в ленте»;
   «Просмотрено» не используется без учёта уникальных посещений. Старые
   `feedEndTitle`/`feedEndMessage` в новом UI не используются.
4. **Q4.** Feed Time Up: «Остановились на карточке N из M»,
   `currentPosition = index + 1`; позиция не трактуется как просмотры.
5. **Q5.** `context.pop()` сохранён. CTA: deck → «К колоде», constructor →
   «К конструктору», practice → «К колоде». Других вариантов нет.
6. **Q6.** `ReviewCompletionEmptyView` — только review. Общие
   `ReviewEmptyView`, `AppEmptyState`, `confirmReviewExit` не меняются; у
   дневного лимита сохранены все три действия.
7. **Q7.** Practice completion показывает только `ratedCount` и пояснение, что
   тренировка не меняет расписание; история/время/проценты не добавляются.
8. **Q8.** `Duration` фиксируется в момент `isCompleted`/`_timeExpired`, не
   вычисляется в `build`.
9. **Q9.** `StudyResultsView` и Study-режимы не меняются. Дополнительно:
   `planProgressPercent` — производное `rated/total×100` с клампом 0–100,
   только Classic Time Up, `null` для Feed Time Up, без БД; origin только
   `deck`/`constructor`; ARB-чистка — только после глобального поиска.
10. **Документы.** Обновлены `DESIGN_REVIEW.md` §9/§12 (и связанные §5.3,
    §8.4–8.5, §10), `COMPLETION_IMPLEMENTATION_PLAN.md` §3, §5.1–5.5, §6,
    §7, §8 (включая §8.1 «Трассировка Q1–Q9»), §9–§12, `README.md`,
    этот журнал и `Redesign/journal/STATE.md`.
11. **Проверки.** Глобальный поиск ссылок подтвердил: `_repeatSession` — один
    вызов; `onAgain` — только старый completion; `feedEndTitle`/
    `feedEndMessage` — только старый feed end; новых источников данных нет.
    Код не менялся, поэтому полный `flutter test` не запускался. Markdown-ссылки
    документов проверены. Реализация — после STOP GATE.

**2026-12-04 (REDESIGN-11: экран завершения — аудит, три концепции, выбор C):**
дизайн-этап завершён, Flutter-код в этой итерации не менялся; решения Q1–Q9
утверждены в REDESIGN-12, реализация ещё не начата.
1. **Аудит.** Фактически изучены `review_session_screen.dart`,
   `review_chrome.dart`, `review_session_engine.dart`, `review_toolbar.dart`,
   `practice_session_screen.dart`, `practice_session_engine.dart`,
   `feed_session_screen.dart`, `feed_session_engine.dart`, `feed/feed_chrome.dart`,
   `classic_study_app_bar.dart`, `SessionPlan`, `ReviewQueue`, `DailyLimits`,
   `StatisticsCalculator`, маршруты, провайдеры и ARB. Установлено: единого
   экрана завершения нет; классика/тренировка/лента реализованы раздельно;
   `ReviewEmptyView` общий с проверочными режимами, а `confirmReviewExit` —
   вообще для всех сессий.
2. **Дефекты.** Лента печатает «Просмотрено N», хотя N — всего карточек;
   time-up ленты использует `index + 1` как просмотры; в классике time-up
   шапка показывает `8 / 20` при 7 оценённых; «Ещё раз» перечитывает колоду и
   может вести в пустоту; тренировка не хранит разбивку/время, а её экран
   использует чужую (глобальную) тему и иконку геймпада; на 150 % подписи
   оценок обрезаются (`Затру…`, `Лег…`).
3. **Доступная статистика.** Классика: `ratedCount`, `total`, локальная
   `_ratingHistory`, `elapsed`; time-up — total/remaining выводимы, но total не
   передаётся. Тренировка: только `ratedCount`/`total`. Лента: только total и
   позиция; уникальные просмотры не отслеживаются. Ретеншен/серия/остаток
   повторений после сессии в завершении недоступны; не выдумывались.
4. **Stitch.** В проекте `5894572234049879537` созданы три концепции × 8
   состояний: A · Calm Achievement, B · Progress Summary, C · Motivational
   Finish. 24 точных PNG 390×844 @2x + HTML + 18 адаптивных рендеров
   (360/390/430/130/150 %/360+150 %); primary-экраны Stitch содержат точные
   исходники. Сравнение по 10 критериям: A 9,05; B 9,25;
   **C 9,35** — выбрана C.
5. **Победитель.** C · Motivational Finish: мятная финишная сцена, печать
   завершения, крупный результат, белый лист с «Уверенно / Сложные / Время»,
   полосой разбивки и одним CTA. Из B взята 2×2-легенда на 130–150 % и явные
   подписи; из A — один CTA и запрет на праздничную геймификацию.
6. **Артефакты.** `Redesign/screens/completion/`:
   `current/` (14 реальных Flutter-рендеров + contact sheet),
   `stitch/` (24 состояния, 18 адаптивных, HTML, contact/comparison/adaptive
   sheets, `screens.json`, генераторы), `README.md`, `DESIGN_REVIEW.md`,
   `COMPLETION_IMPLEMENTATION_PLAN.md`; audit-harness
   `tool/screenshots/completion_audit_test.dart` (14/14, golden, не CI).
7. **Ограничения.** В этой итерации не менялись `lib/`, `test/`, `pubspec.yaml`
   (в рабочем дереве остаются незакоммиченные изменения предыдущих
   редизайнов — к REDESIGN-11 не относятся). Полный `flutter test` не
   запускался, потому что продуктовый код не менялся; проверены audit-harness,
   анализ макетов и Stitch. Q1–Q9 утверждены в REDESIGN-12;
   `COMPLETION_IMPLEMENTATION_PLAN.md` обновлён, реализация не начата.

**2026-12-04 (REDESIGN-10: реализация C+ / Visual Feed в «Ленте»):**
утверждённый C+ перенесён в Flutter только для свободного просмотра
(`/decks/:deckId/feed`, `/session/feed`). Classic B+, тренировка, завершение
сессии, генерация, импорт, БД и модели карточек не менялись; FSRS в ленте нет.
1. **Решения Q1–Q6.** Тап по карточке/изображению переключает ответ, зум —
   отдельная 44 × 44 кнопка. Вертикальная рейка ≤ 12 групп по 44 px, свайп
   вверх/вниз, колесо/тачпад, клавиатура и desktop-стрелки сохранены. Декор
   скрывается при < 360 px и кегле > 115 %; текст не клампится. Подсказка
   свайпа — только на первой карточке и только после успешной смены страницы.
   Тень постоянна; обе стороны построены заранее.
2. **Геометрия.** Доступная высота — `LayoutBuilder` после `SafeArea` и шапки
   56 px. На телефоне карточка слева (поле 12/14, жёлоб 48 под рейку), на
   десктопе ≤ 920 px; при ширине ≥ 760 px — медиа-две-колонки. Сцена и
   изображение не прыгают при загрузке/перевороте.
3. **Изображения.** Слот 52–74 %, `BoxFit.contain`, сетка 2 × 2, изображения
   вопроса и ответа, ошибка/повтор. Паритет с `ClassicStudyCard` B+: 492 px
   против ~400 px на 390 × 844 (≈123 %); тест больше не сравнивает с legacy
   `ReviewCardView`.
4. **Переворот.** 320 мс, `AppMotion.standard`, обе стороны в
   `RepaintBoundary`, тень на внешней оболочке. Вместо полного оборота через
   ребро — мягкий 3D-crossfade с наклоном ±0.28π: в середине обе стороны
   видимы, пустого/зеркального кадра нет. Reduced motion — мгновенно.
5. **Состояния.** Собственные `FeedSkeleton`, `FeedErrorView`, `FeedEmptyView`,
   `FeedEndCard`, `FeedTimeUpCard`; действия «Повторить»/«Назад»/«Готово»
   сохранены.
6. **Проверки.** Полный `fvm flutter test --no-pub --exclude-tags golden,live` —
   **3785 passed + 1 skipped, exit 0**; `fvm flutter analyze --no-pub` — 0;
   `dart format --set-exit-if-changed lib test tool` — 0 changed;
   `fvm flutter build windows --debug` — успешно. Скриншоты —
   `Redesign/implementation/feed/screenshots/` (20 + contact sheet), отчёт —
   `Redesign/implementation/feed/IMPLEMENTATION_REPORT.md`, ADR-078 обновлён.
7. **Ограничения.** На 150 % Flutter переносит длинные русские слова по
   символам (clamp/hyphenation нет); переворот — мягкий crossfade, а не полный
   оборот 180°; кнопка зума при нескольких изображениях открывает первое;
   отдельного тёмного макета нет. В рабочем дереве остаются незакоммиченные
   изменения предыдущих редизайнов, к этой задаче не относящиеся.

**2026-12-03 (REDESIGN-08: реализация B+ / Focused Balance в классике):**
утверждённый B+ перенесён в Flutter **только для классического изучения**
(`/decks/:deckId/study`, `/session/classic`). Лента, тренировка, завершение,
другие экраны, домен/FSRS, БД, генерация и навигация не менялись.
1. **Геометрия.** Постоянная сцена 500 px (текст) / 640 px (изображение; на
   390 × 844 фактически 584 px из-за доступной высоты), ширина до 880 px;
   нижний док 168 px (ориентир 158 отклонён: при 150 % 158 дают 1 px overflow),
   компактный док 48 px при высоте < 600.
2. **Шапка.** 56 + 18 px: закрытие, имя колоды, `1 / N`, undo/why, сегментный
   прогресс (≤ 12; > 12 — `AppProgressBar`), выровненный по ширине карточки.
3. **Типографика.** Manrope 31/42 вопрос, Inter 22/33 ответ, Manrope 17/24 эхо,
   Inter 13/18 подписи/счётчик. Системный кегль **не клампится 1,15**;
   130/150 % обрабатываются компоновкой и прокруткой.
4. **Карточка/переворот.** Фиксированная сцена; тень вне `Transform`; 320 мс,
   мягкое затухание на середине; высота не меняется; скролл только при
   переполнении.
5. **Док/оценки.** 2 × 2 `RatingButton` с прежними `Rating`, callback, haptics,
   цветами; **без интервалов FSRS** (ADR-045). Оценки появляются через 320 мс
   после переворота (reduced motion — сразу).
6. **Изображения.** Крупная картинка вопроса, кнопка полноэкранного просмотра;
   на обороте миниатюра 48 × 48, если изображение вопроса не дублируется
   ответом. Несколько изображений — сетка; LaTeX/cloze не переписывались.
7. **Артефакты.** `Redesign/screens/classic/before/` (21 PNG, код HEAD) и
   `after/` (21 PNG, текущий код), `compare/before_after_{390,150,image}.png`;
   отчёт — `Redesign/implementation/classic-study/IMPLEMENTATION_REPORT.md`;
   новые компоненты — `lib/ui/review/classic/`, тест
   `test/widget/review/classic_study_redesign_test.dart` (14).
8. **Проверки.** Review-тесты — 143/143; новый B+ — 14/14; интеграционный
   `review_session_flow` — 3/3; `fvm flutter analyze --no-pub` — 0 issues;
   `dart format --set-exit-if-changed lib test tool` — 0 changed; полный
   `fvm flutter test --no-pub --exclude-tags golden,live` — **3761 passed +
   1 skipped, exit 0** (`.dsh-classic-full.log`); `fvm flutter build windows
   --release` — успешно (`build/windows/x64/runner/Release/cardflow.exe`);
   audit-харнесс — 21/21 before + 21/21 after.
9. **Ограничения.** На 360/150 % Flutter переносит длинные русские слова по
   символам (нет hyphenation, clamp запрещён); контент прокручивается.
   Полноэкранная кнопка при нескольких изображениях открывает первое; галереи
   нет. Сцена 640 на 390 ужимается до 584; на широком десктопе текстовая сцена
   640. Тёмная тема — производная, отдельного дизайна нет.

**2026-12-03 (REDESIGN-07: редизайн экрана классического изучения, дизайн-этап):**
проведён UX/UI-аудит «Классики», сняты реальные рендеры текущего приложения
(360 × 800 / 390 × 844 / 430 × 932 / 1280 × 800), созданы три полноценные
концепции в существующем проекте Google Stitch `5894572234049879537` с
дизайн-системой Friendly Premium (`assets/9044246302736534310`): **A Focus**,
**B Balanced**, **C Immersive** — по пять состояний (вопрос, ответ, изображение,
длинный текст, оценки), всего 15 экранов. Выбрана **B Balanced** с переносами
A (оптика/крупный вопрос) и C (постоянная высота сцены, тень вне поворота,
модель движения); итог назван **B+ / Focused Balance**.
1. **Аудит кода:** `review_session_screen.dart`, `review_card_view.dart`,
   `session_card.dart`, `review_toolbar.dart`, `review_chrome.dart`,
   `card_content_view.dart`, `card_image_view.dart`, токены/типографика,
   `motion.dart`; домен/FSRS не менялись.
2. **Аудит фактов:** карточка 358 × ≈728 на 390 (86 % высоты), короткий вопрос
   занимает ~74 px → >80 % внутренней площади пустует; 150 % ломает слова
   посередине и даёт разный кегль кнопок; оборот скрывает изображение вопроса;
   переворот теряет тень и меняет композицию на 50 %; прогресс «1 / 9» и пустая
   полоса означают разное.
3. **Артефакты:** `Redesign/screens/classic/DESIGN_REVIEW.md`,
   `Redesign/implementation/CLASSIC_STUDY_IMPLEMENTATION_PLAN.md`,
   `Redesign/screens/classic/before/` (21 PNG), `Redesign/screens/classic/stitch/`
   (15 PNG + `contact_sheet.png` + HTML-исходники), audit-only харнесс
   `tool/screenshots/classic_audit_test.dart` (21/21 кейс, не CI), MCP-загрузка
   `tool/stitch_mcp.py` + `tool/update_stitch_concepts.py`.
4. **Ограничения:** Flutter-код (`lib/`, `test/`, `pubspec.yaml`) в этой
   итерации **не изменялся**; FSRS, оценки, очередь, БД, генерация, навигация,
   «Лента», «Тренировка», завершение сессии — вне задачи. В рабочем дереве уже
   были незакоммиченные изменения предыдущих редизайнов; к этому этапу они не
   относятся.
5. **Открытые решения до реализации:** показывать интервалы FSRS (сейчас
   ADR-045 запрещает; рекомендация — да, с обновлением ADR), миниатюра
   изображения вопроса на обороте, clamp headline 1,0–1,15 при 150 %,
   фиксированные высоты 500/640/158, судьба shared exit-dialog и LaTeX в
   «Почему?». Реализация **не начата**; ждём утверждения концепции и плана.
6. **Проверки этапа:** golden-харнесс 21/21; PNG перегенерированы после правок;
   `flutter analyze`/`flutter test` не запускались, потому что код не менялся;
   git-коммитов и push нет.

**2026-12-03 (1.0.9: P7 в production — сохранение по ходу и «Продолжить», ADR-076):**
финализация P7 по owner-note. Доменная логика (`DriftGenerationPlanStore`,
`GenerationPlanSnapshot`, `GenerationRoundLoop.resume`, `markCancelled`) уже
существовала test-only; итерация подключила её к реальному UI и P-пути.
1. **Персистентность по ходу.** `GenerationPPathRunner` после P1/P2 и до P4
   вызывает `openPlan`; `GenerationRoundLoop` получил `cardIdFactory`
   (`planCardId`), `onUnitProgress` (карточки + изменившееся покрытие +
   rejections) и `onCheckpoint` (абсолютные статусы юнита). П-проводка
   переводит их в `saveAccepted` (одна транзакция) и `saveRoundCheckpoint`;
   `saveRound(finalRound:)` не закрывает job промежуточно. `markFinished`
   гарантирует `done/partial` после успеха/предпросмотра.
2. **Resume без парсинга и роутера.** `PPathGenerationRunner` получил контракт
   `resumableRun`/`resume`/`cancelRun`; `GenerationPPathRunner.resume` строит
   юниты из `PlanUnitState`, исполняет `GenerationRoundLoop.fromSnapshot` +
   `resume`, P8 — только для новых карточек, старые входят в результат/отчёт.
   `attempt` продолжается со `snapshot.attempt + 1`; стабильные id не дают
   дублей.
3. **Отмена и сбой.** Отмена проверяется до старта, между запросами P4/починки
   и перед P8; полученный ответ обрабатывается до проверки, принятое не
   теряется. Отмена → `markCancelled`; сбой с незакрытым планом оставляет job
   `running` (следующий вход показывает «Продолжить»); завершённый прогон
   закрывается `done/partial`.
4. **UI.** Экран генерации читает `resumableRun()` и показывает баннер
   «Продолжить (N из M)»/«Начать заново» (ключи
   `generation-resume-banner/continue/restart`), после прогона перечитывает
   статус; запуск новой генерации отменяет старый план. Кнопка «Отмена» —
   прежняя, теперь доходит до цикла и `markCancelled`.
5. **Документы и границы.** ADR-076 (решение, границы, тесты), ADR-068
   актуализирован; L269/L270 закрыты, новые ограничения — L289 (prompt-only/
   сканы не резюмируются), L290 (картинки восстановленных карточек), L291
   (пожелания/имя колоды не персистятся); L272 остаётся. AGENTS.md обновлён.
Версия — **1.0.9+10**. Гейты: `fvm flutter test --no-pub --exclude-tags
golden,live` — **3693 passed + 1 skipped, exit 0**; `fvm flutter analyze
--no-pub` — **No issues found!**; `fvm dart format --set-exit-if-changed lib
test tool integration_test` — **0 changed** (867 файлов); покрытие — **90,2 %
(31 577/34 989)**, порог 80 % пройден. Сборки: Android APK
`build/release-1.0.9/cardflow-1.0.9-android.apk` (103,3 МБ), Windows ZIP
`build/release-1.0.9/cardflow-1.0.9-windows.zip` (21,8 МБ; внутри `cardflow.exe`
FileVersion 1.0.9+10 и `ЧТО-НОВОГО-1.0.9.txt`).
**Синхронизация и CI:** финальный коммит кода — **`e3ababa`** (push в
`origin/main`); CI — **9/9 success**
([run 47033993440](https://github.com/piotrcheban-pixel/cardflow/actions/runs/47033993440)):
format+analyze (ubuntu), test (ubuntu/windows/macos), build (linux/windows/
macos/android/ios) — все job'ы зелёные. Итерация полностью закрыта.

**2026-12-03 (1.0.8: единственный P-путь, shuffle, скорость, ADR-075):**
полировка после production-интеграции P0–P9 — три задачи владельца.
1. **Cleanup (самый большой дифф, −21 323 строки):** удалены legacy
   `GenerationPipeline` (2999 строк), `GenerationV3Facade`, `GenerationV3PathRunner`,
   `domain/generation/generation_path.dart`, `path_rule.dart`, `blind_sample.dart`
   и исторические s17-инструменты; из `AppSettings`/UI/ARB убрана настройка
   «Путь генерации» (Авто/Новый/Прежний), из проводки — провайдеры выбора пути.
   Добавлен `PPathGenerationRunner` — единственная реализация `GenerationRunner`;
   `generationPPathProvider` — единственная проводка. Guard
   `test/guards/no_legacy_generation_path_test.dart` запрещает возвращение имён и
   файлов. Prompt-only и сканы без текста **переведены на P-путь** (одна квота
   `kPromptOnlyUnitId`, пустой `<materials>`, тема в `<wishes>`, вложения в
   `images`, без provenance/критика), иначе удаление фасада сломало бы эти режимы.
2. **Shuffle:** `domain/generation/card_order.dart` (Фишер–Йетс) перемешивает
   принятые карточки в конце прогона случайным seed-ом; список идёт в отчёт,
   предпросмотр и сохранение. Внутренний импорт P-пути убран — сохранение в колоду
   делает предпросмотр (SPEC A8.5), поэтому порядок в колоде совпадает с
   показанным и исчез двойной импорт (вторая колода с тем же именем).
3. **Speed:** `UnitCardsGenerator` — до 3 параллельных запросов по юнитам
   (порядок ответов сохранён, части одной квоты последовательны; 429 —
   `RetryPolicy` транспорта); `ImageStage` — до 2 параллельных батчей
   классификатора; `GenerationPPathRunner` пишет в журнал
   `ROUTER/PLAN/GENERATION/CRITIC/IMAGES … ms`; роутер логирует размер промпта и
   время ответа (содержимое промпта не сокращено без живого A/B). Тайминги
   критика — `CriticStage.elapsed`.
4. **Побочные исправления:** `DocumentStructureTracker` не теряет раздел из одной
   строки-заголовка с содержанием (PDF-работы, склеенные в строку: «Работа №4.
   Трансформатор. Опыт…»); `generation_jobs` снова получает
   `tokens_used/cards_count/files/prompt_version` и `error_code` при ошибке;
   тесты generation_flow/scope обновлены под роутер и P-путь, legacy-тесты
   удалены (отдельные тесты P8/P5 остались).
5. **Документы:** ADR-075 (решение, удалённые файлы, границы), обновлены
   KNOWN_LIMITATIONS (L264/L275 закрыты, L269/L270 актуализированы), AGENTS.md.
Версия — **1.0.8+9**. Гейты: `fvm flutter test --no-pub --exclude-tags
golden,live` — **3678 passed + 1 skipped, exit 0**; `fvm flutter analyze --no-pub`
— **No issues found!**; `fvm dart format --set-exit-if-changed lib test tool
integration_test` — **0 changed** (863 файла); покрытие — **90,3 %
(31 150/34 481)**, порог 80 % пройден. Сборки: Android APK
`build/release-1.0.8/cardflow-1.0.8-android.apk` (102,9 МБ), Windows ZIP
`build/release-1.0.8/cardflow-1.0.8-windows.zip` (21,8 МБ; внутри `cardflow.exe`,
`ЧТО-НОВОГО-1.0.8.txt`). Push не выполнялся.

**2026-12-03 (1.0.7: доступная диагностика, дедуп картинок, строгий критик,
ADR-074):** закрыты три бага после Windows-прогона.
1. **Диагностика доступна всегда:** маршрут `/diagnostics`, пункт
   «Диагностика» в боковой панели/Drawer/рейке, иконка журнала на форме
   генерации и на экране предпросмотра; без `kDebugMode` и условий платформы.
2. **Дубли картинок:** `ImageStage` резервирует URL и SHA-256 байтов в рамках
   прогона (включая уже имеющиеся изображения), при дубле делает один повторный
   поиск с `excludedSourceUrls`; нет альтернативы — карточка без картинки,
   причина `ImageStageReason.duplicate`.
3. **Критик:** `critic-v1` усилен — `ok` только при relevance/grounding/
   educational ≥ 4; поверхностный вопрос, тривиальный ответ, узнавание термина
   и «не для зачёта» → drop; определения/формулы остаются законными.
Версия приложения — **1.0.7+8**. Сборки:
`build/release-1.0.7/cardflow-1.0.7-diagnostics.apk` (109,5 МБ) и
`cardflow-1.0.7-windows-diagnostics.zip` (23,0 МБ; внутри `cardflow.exe`,
инструкция и «ЧТО-ИСПРАВЛЕНО-1.0.7.txt»). Гейты: полный
`fvm flutter test --no-pub` — **3861 passed + 29 skipped, exit 0**;
`fvm flutter analyze --no-pub` — **No issues found!**; `fvm dart format
--set-exit-if-changed lib test` — **0 changed** (882 файла); покрытие —
**90,7 % (32 548/35 895)**, порог 80 % пройден. Документы — ADR-074,
`docs/diagnostics-user-guide.md`.

**2026-12-02 (видимая диагностика роутера, ADR-073):** после release-сборки с
LLM-роутером запрос «50 карточек по работе 5» снова дал ~580 376 входных
токенов; причина была не видна, потому что `GenerationDiagnostics` — debug-only.
Добавлен всегда-включённый `GenerationAuditLog`: экран «Диагностика генерации»
(иконка в шапке экрана генерации), файл
`<application support>/generation-diagnostics.log`, события `path/run/provider/
router/plan/critic`. Логируются: вызов роутера (или причина, почему не вызван),
каждая попытка `strictSchema/max_tokens`, ошибка провайдера с `code/details/
providerReason`, сырой ответ LLM, `status/selectedUnitIds/explanation`, число
юнитов до выбора и сколько попало в `GenerationPlanBuilder`, fallback
`WishesScope`. Секреты редактируются; тела запросов/ключи не пишутся.
Диагностический билд: `build/release-diagnostics/cardflow-1.0.6-diagnostics.apk`
(109,5 МБ) и `cardflow-1.0.6-windows-diagnostics.zip` (23,0 МБ, внутри
`cardflow.exe` и инструкция). Гейты: полный `fvm flutter test --no-pub` —
**3857 passed + 29 skipped, exit 0**; `fvm flutter analyze --no-pub` — **No
issues found!**; `fvm dart format --set-exit-if-changed lib test` — **0 changed**
(882 файла); покрытие — **90,7 % (32 508/35 848)**, порог 80 % пройден.
Поведение выбора материала **не менялось** — только прозрачность; инструкция —
`docs/diagnostics-user-guide.md`.

**2026-12-02 (LLM-роутер пожеланий и P6 в production, ADR-072):** жёсткий
regex-«турникет» `WishesScope` перестал быть основным путём. `GenerationPPathRunner`
строит **все** юниты, спрашивает `IntentResolver` (`HttpIntentResolver`,
`temperature: 0`, strict JSON, дедлайн 20 с) и берёт только `selectedUnitIds`;
`ambiguous` → `AmbiguousWishesException` + диалог «Уточните пожелание»;
сеть/JSON/таймаут → старый regex fallback. `GenerationPlanBuilder` принимает
`SelectedUnits` + документы из `documentsFromUnits`, поэтому квоты/план/бюджет
считаются по выбранным юнитам, а не по всему документу. P6 подключён:
`HttpCardCritic` (`critic-v1`, `temperature: 0`) + `CriticStage` в
`buildStandardAcceptancePipeline` и `GenerationRoundLoop`; production —
**drop-only** (`repairEnabled: false`), `fix` возвращает слот; сбой критика —
fail-open (`criticUnreliable`). Отчёт/предпросмотр показывают
`criticRejected`/`criticUnreliable`. ADR-072; L268/L280 закрыты, repair — L271,
картинки «из Б» — L282, per-unit батч — L283, pre-run preview — L284.
Гейты итерации: полный `fvm flutter test --no-pub` — **3850 passed + 29
skipped, exit 0**; `fvm flutter analyze --no-pub` — **No issues found!**;
`fvm dart format --set-exit-if-changed lib test` — **0 changed** (877 файлов);
покрытие рукописного кода — **90,8 % (32 289/35 578)**, порог 80 % пройден
(`tool/coverage_check.dart --min=80`).

**2026-12-02 (финальная интеграция P0–P9):** P-пайплайн проведён в production
для материалов. `GenerationV3PathRunner` при наличии документов вызывает
`GenerationPPathRunner`: `scopeDocumentsForRun` → `GenerationPlanBuilder`
(P1 `plan.units`, P2 `plan.quotas`) → `CoverageState.fromUnits` (P3) →
`GenerationRoundLoop` (P4) + `buildStandardAcceptancePipeline` и
`SourceProvenanceStage` (P5) → `ImageStage` (P8) → черновики по ходу и
`importRunCards`. Материал запроса — только `SelectedUnits([unit])`; старый
`Understanding/Allocation`-путь остался для prompt-only и сканов без текста.
Дефолт настроек — `GenerationPathMode.v3`; `auto` без порога тоже v3; legacy —
ручной fallback. **Живой прогон** (50 карточек «Только Работа №5» на
`lab_works_extract.txt`): **50/50**, `crossUnitLeak = 0`, 26/50 с картинкой
(concrete 8 / abstract 29 / none 13), 14 запросов, $0,0966 при лимите $1,00;
GC сохранил 26 файлов, сирота ушла в карантин — `journal/p9/live-run.md`.
**Найдено и исправлено живым прогоном:** нумерация работ-цитат (ADR-071),
`index` второго батча классификатора P8, `max_tokens` классификатора 4096 →
16 384, дробление квоты юнита по 15 карточек и повтор обрыва с 32 768.
Гейты: `fvm flutter test --no-pub` — **3828 passed + 29 skipped, exit 0**;
`fvm flutter analyze --no-pub lib test tool` — **No issues found!**;
`fvm dart format --set-exit-if-changed lib test` — **0 changed** (864 файла).
Покрытие рукописного кода — **90,8 %** (порог 80 %). ADR-070 (проводка/флаги),
ADR-071 (нумерация); L264/L275 закрыты, P6/P7 остаются (L268/L269).
**Релиз `1.0.6+7`:** Windows ZIP
`build/release-p-final/cardflow-1.0.6-windows.zip` (23,0 МБ), Android APK
`build/release-p-final/cardflow-1.0.6-android.apk` (104,2 МБ); CI на `ef0a9fe`
— **9/9 success**
([run 46816642412](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46816642412)),
артефакт `cardflow-android-release-apk`.

**2026-12-01:** P1–P4.1, P5 и P6-код в HEAD (`7c9c4d0`); корпус — `428229a`.
**П.5 не применим в исходной формулировке: архитектурный фикс (промпт v13,
target-семантика P3, provenance P4) устранил ответ в вопросе; детектор оставлен
как regression safety net.** P6: семантический критик и раунд починки — в коде
(`7c9c4d0`); CI — **9/9** на `4ac5b83` (run `46707099188`), **P6 принят
полностью**. **P7.1** (данные, миграция 3 → 4, store, JSON-кодеки) — в коде
(`8524330`). **P7.2** (resume-логика P4-цикла, `<coverage>` после перезапуска,
отмена) — в коде (`e5b5fc1`); UI «Продолжить» — L270, проводка P4 — L264/L269.

**2026-12-02:** **P9** (сводка результата и повтор упавших фрагментов) — в коде
(`2c5277f`); пять исходов одной строкой над списком карточек, действия — в
`bottomNavigationBar`, полный прогон 3820 passed + 27 skipped.

## P9: сводка результата и повтор неудачных фрагментов (2026-12-02)

**Задача.** Над списком карточек — одна-две строки сводки с пятью исходами:
полный успех «50 из 50»; исчерпанный раздел «48 из 50: в разделе «3.2 …»
материал исчерпан» (заголовок — из `plan.inputPlan`); ошибки фрагментов
«41 из 50: 4 фрагмента вернули ошибку» + «Повторить эти фрагменты»; мало фактов
«27 из 50: в материале меньше фактов, чем нужно» + «Добавить материал»;
«50 из 50, но 6 карточек остались без изображения». Символ `≈` — только у
предварительной оценки, у достигнутого числа его нет.

**Решения.** Приоритет: ошибки фрагментов → исчерпанный раздел → мало фактов
(actionable-причина не прячется). Fallback для обрыва ответа/сбоя провайдера —
только «N из M», без выдуманной причины. «Картинки»: v3 — `imageStage.failed`,
legacy — `imageResolveFailures` + `CardIssueCode.imageNotFound`. Действия
перенесены в `bottomNavigationBar` (ретроспектива 3c); повтор — существующий
`retryFailed` (только упавшие фрагменты, не весь прогон). «Добавить материал» —
возврат на экран генерации (материалы там сохраняются); отдельного пикера поверх
предпросмотра нет.

**Сделано (TDD red → green, assertion-level).**
- `lib/domain/generation/generation_result_summary.dart` —
  `GenerationResultSummary.fromRunResult`: исход + `accepted/requested`,
  число упавших/повторяемых фрагментов, `missingImages`, заголовок раздела.
- `lib/ui/generation/generation_result_summary.dart` — строка сводки, только
  ARB; `GenerationResultSummaryView`.
- `generation_preview_screen.dart` — сводка первым элементом списка; удалены
  дубли счётчика/причины (старый partial-баннер, `materialExhausted`,
  `shortfall`, верхние строки отчёта/вердикта); кнопка повтора и «Добавить
  материал» — в нижней панели. Покрытие, токены, причины числами, понимание и
  изображения сохранены.
- ARB: `generationResultSummary*` (Complete/Auto/ExhaustedSection/Exhausted/
  Failed/FewFacts/ImagesMissing/Incomplete), `generationResultRetryFailed`,
  `generationResultAddMaterial`; `fvm flutter gen-l10n`.

**Красные фазы.** `.dsh-p9-red-unit.log` — 11 failed: `Expected:
GenerationResultOutcome.<failedFragments>, Actual: <complete>`, `Expected:
<48>, Actual: <0>`; `.dsh-p9-red-widget.log` — 5 failed: `Found 0 widgets with
text "50 из 50"`, `"27 из 50: в материале меньше фактов…"`, `"50 из 50, но 6
карточек остались без изображения"`.

**Тесты.** unit — 11/11; widget — 5/5 (пять исходов; для 41/50 helper
`scrollUntilVisible` до последней карточки + проверка, что кнопка повтора в
нижней панели остаётся hit-testable; тап повтора обновляет результат).
Обновлены существующие preview/report/v3/order-batches тесты — 44/44; весь
`test/widget/generation` — 105/105; guard-тесты (ru_strings/no_webview/
architecture) — 27/27.

**Чем проверено.** `fvm flutter test --no-pub` — **3820 passed + 27 skipped,
exit 0** (`.dsh-p9-full-test.log`; +16 к baseline P8.1); `fvm flutter analyze
--no-pub lib test tool` — **No issues found!**; `fvm dart format
--set-exit-if-changed lib test` — **0 changed** (857 файлов).

**Коммит.** `2c5277f` — `feat(generation): сводка результата и повтор
неудачных фрагментов`.

**Границы/следующее.** `GenerationRunResult`/`GenerationReport`, пайплайн и
v3-путь не менялись. Для v3 без плана заголовок раздела неизвестен — общая
формулировка «материал исчерпан» (расширение отчёта — отдельный срез). **P9 —
последний срез; дальше финальный прогон «было/стало» на реальном документе и
решение о включении P-пайплайна по умолчанию.**

**2026-12-02:** **P8.1** (стратегия иллюстрации `concrete | abstract | none`)
— в коде (`59c6bb1`); бинарный `image_required`/`image_needed` удалён,
разметка 40 карточек и метрики precision/recall отменены, заглушки и
`PlaceholderMediaPurger` удалены; GC-карантин (ADR-069) и хранение v2 сохранены.
P8 (шаги 1 и 4) переделан P8.1: см. раздел ниже.

## P8.1: image_strategy (concrete/abstract/none), без заглушек (2026-12-02)

**Задача/решение владельца.** P8 делал бинарный `image_required` и метрики
precision/recall на ручной разметке — это отменено. Новая стратегия:
`concrete` — конкретный объект, ищем реальное фото/схему; `abstract` —
абстракция, ищем **любое** релевантное изображение (тип не ограничен);
`none` — карточка без картинки (простые факты). Разметку 40 карточек не
заполняем, precision/recall не считаем, шаблон удалён. Заглушек нет; если
картинку не нашли — карточка без картинки, это нормальный результат.

**Сделано (TDD, один коммит).**
- `ImageStrategy` (`concrete|abstract|none`) + `GeneratedCard.imageStrategy`
  (null — не определена); `generated_card_json` v2 хранит стратегию.
- Классификатор `image-stage-v1` переписан: промпт/схема отдают
  `image_strategy` (enum, валидатор) и запрос/kind; HTTP-класс переименован в
  `HttpImageStrategyClassifier`.
- `ImageStage`: стратегия берётся из карточки или классификатора; `none` не
  ищется; `concrete`/`abstract` ищутся с relevance-фильтром (`CardImageFinder`)
  и проверкой (`StrictImageVerifier`); не нашли/не прошло/сбой — без картинки,
  остальные карточки продолжаются. Генерация-фолбэк удалена (провайдера нет).
- `ImageStageReport` — только счётчики по стратегиям и причины; coverage/
  reverseCoverage/precision/recall удалены. Предпросмотр: «Без картинки: N
  (причина)» сохранён.
- `PlaceholderMediaPurger` удалён (использовался только для заглушек),
  `main` больше его не вызывает; синтетических изображений нет.
- `gen-ru-v13`, `gen-cards-v4`, `CardGenerationService`, legacy pipeline и
  `acceptance/*` не менялись: `image_required` в v13 не было, `image_strategy`
  живёт в схеме классификатора (толкование — Q32).

**Тесты.** `image_stage_test` — 8 (три стратегии, abstract любой тип, preset
strategy без классификатора, сбой батча, сбой поиска/записи, бюджет,
конкурентность, готовая картинка); prompt — 4; classifier — 3; integration —
1 (стадия → черновик v2 → импорт → перезапуск БД → файл на месте); widget — 6.
Старые тесты 0.90/0.40 и precision/recall удалены.

**Чем проверено.** `fvm flutter test --no-pub` — **3804 passed + 27 skipped,
exit 0** (`.dsh-p81-full-test.log`); `fvm flutter analyze --no-pub lib test
tool` — **No issues found!**; `fvm dart format --set-exit-if-changed lib test
tool` — **0 changed** (869 файлов); integration зелёный.

**Коммит.** `59c6bb1` — `feat(generation): image_strategy
(concrete/abstract/none) без заглушек`.

**Границы/следующее.** P8.1 завершён по ТЗ; P9 (UI «Продолжить», проводка P4)
не начинать. Старые P8-коммиты `2193a07`/`ccc4b0c` заменены этим изменением
частично (хранение/GC/проводка сохранены).

## P8: стадия изображений и персистентное хранение (2026-12-02)

**Задача.** В v3 разрешение картинок отключено (L251); у владельца «картинки
пропадают после перезапуска». Достроить стадию изображений после приёмки и
закрыть потерю байтов; генерацию, `gen-ru-v13` и конвейер приёмки не трогать.

**Решения владельца (1–7).** Классификатор — отдельный LLM-вызов
`image-stage-v1` за портом (живой замер разрешён); генерация недоступна
(провайдера с image-выходом нет) — причина в отчёте; хранение — путь в
черновике v2 + перенос в `media/` без миграции БД; GC — карантин вместо
удаления (ADR-069, критично); стадия **до** импорта; `auto` остаётся legacy;
разметку 40 карточек владелец заполняет вручную.

**Аудит до правок** — `docs/analysis/images-audit.md`: два независимых дефекта
(в v3 нет стадии; в legacy **163 из 175** файлов удалены GC после аварийного
восстановления 28.11), URL не при чём. 10 технических карточек 29.11 (v9):
4/10 с картинкой, 1 не тот объект — правило v10 живьём не проверялось.

**Сделано (TDD red → green, по коммиту на шаг).**
- **Шаг 1 (`2193a07`).** `lib/domain/generation/images/`: `ImageStage`
  (классификация → поиск → проверка → генерация-fallback), `ImageStageReport`
  (required/verified/generated/withoutImage/reasons, coverage/reverseCoverage);
  `GeneratedCardImage.localPath`. Арифметика п.6: 10 → поиск 6 → 2 отклонены →
  генерация 5 из 6 → **9/10 = 0.90**; без генерации **4/10 = 0.40** (ожидаемый
  провал, не успех); 10 `image_required=false` без поиска; сбой батча
  классификатора не теряет остальные; бюджет/конкурентность.
- **Шаг 2 (`0176ae0`).** `generated_card_json` v2 хранит **путь** (без байтов и
  URL); `DriftImageStageStore` пишет `image-staging/<run>/<uuid>.<ext>`;
  `importRunCards` читает файл, пишет `media/`, строку `media`, `media_json` v2,
  удаляет staging; пропавший staging — карточка без картинки (`failedImages`).
  v1-черновики читаются без изображений.
- **Шаг 3 (`13d6fe9`).** `MediaGarbageCollector` не удаляет файлы: сироты
  переносятся в `media-quarantine/<дата>/` с `.meta.json`; строки `media` без
  ссылки удаляются; пустая/восстановленная БД не стирает байты; повторный GC
  карантин не трогает. ADR-069; `card_media_test` обновлён на новый контракт.
- **Шаг 4 (`ccc4b0c`).** `image-stage-v1` (промпт + docs-копия байт-в-байт,
  схема, HTTP-классификатор поверх существующих адаптеров/транспорта) за портом;
  стадия в `GenerationV3Facade` после приёмки до импорта, сбой не блокирует
  импорт; `CardImageSink.updateImages` переписывает черновик v2; отчёт
  `GenerationReport.imageStage`, строка «Без картинки: N (причина)» в
  предпросмотре. Production-интеграция: стадия → черновик v2 → `media/` →
  перезапуск БД → байты на месте; второй прогон без сети + GC файлы не меняют.

**Красные фазы (assertion-level).** `.dsh-p8-1-red.log`: `Expected: <10>,
Actual: <0>`, `Expected: <5>, Actual: <3>`, `Expected: ['q0','q1'],
Actual: []`; `.dsh-p8-2-red.log` — v2/путь (compile + assertion); GC-репро —
`Expected: png, Actual: null` (файл удалён вместо карантина); отчёт UI —
`Expected: 1, Actual: null`.

**Зелёные прогоны.** Шаг 1 — 8/8; шаг 2 — 8/8; шаг 3 — 10/10; шаг 4:
prompt 4/4, classifier 3/3, integration 1/1, widget 6/6.

**Чем проверено.** `fvm flutter test --no-pub` — **3806 passed + 27 skipped,
exit 0** (`.dsh-p8-4-full-test.log`; +28 к baseline P7.2); `fvm flutter analyze
--no-pub` — **No issues found!**; `fvm dart format --set-exit-if-changed lib
test` — **0 changed** (853 файла).

**Метрики P8.** п.6 (0.90/0.40) и precision/recall 4а–4в **отменены в P8.1**:
они были про бинарный `image_required` и ручную разметку. Раздел оставлен как
история; актуальное состояние — в P8.1.

**Ограничения.** Карантин не чистится автоматически (L273); 163 утраченных
файла не восстановимы; v3 включается вручную (`auto` → legacy); production-
генерация картинок не подключена — «генерация недоступна» в отчёте; живой
замер классификатора и метрики — после разметки; интеграция перезапуска
проверена на файловой БД в тесте, не на живом устройстве.

**Коммиты.** `2193a07`, `0176ae0`, `13d6fe9`, `ccc4b0c` (код), docs-коммит —
P8-отчёт/аудит/AGENTS/L273.

**Следующее.** P8.1 закрыт (см. раздел выше). P9 (UI «Продолжить»,
проводка P4) — отдельным диалогом, не начинать.

## P7.2: resume-логика P4-цикла и `<coverage>` после перезапуска (2026-12-01)

**Задача.** P7.1 сохранил план, покрытие и принятые карточки, но прогон нельзя
было продолжить: `GenerationRoundLoop` жил только в памяти, а после перезапуска
`<coverage>` терял закрытые элементы и отклонённые карточки. P7.2 — `resume`,
правило плана нового раунда, тесты п. 6 (полный цикл, не store-level), FakeClock
для Retry-After. Решения — ADR-068 §7; вопросы 1–6 подтверждены владельцем.

**Факты старта:** ветка `main`, `HEAD = 6c38f65`, отслеживаемое дерево чистое;
`round_loop_test.dart` — 22 теста, store — 21, полный baseline — 3762 passed +
27 skipped. Проверено: `resume`/`fromSnapshot`/`markCancelled` в коде
отсутствовали (grep — 0), частичной реализации P7.2 не было.

**Решения владельца (Q1–Q6).**
- **Q1:** фикс-очередь не персистится (L271): после resume слот непринятой
  карточки открыт, модель получает остаток, карточки заново проходят стадии и
  критика; v5 (`generation_repair_queue`) не вводится.
- **Q2:** бюджет 4 попыток после перезапуска начинается заново — попытки без
  карточек в БД не пишутся.
- **Q3:** `criticUnreliable` сбрасывается (`CriticStage.reset()` в начале resume).
- **Q4:** `attempt` продолжается с `snapshot.attempt + 1`; `UnitCardRequest.attempt`
  — монотонный номер запроса юнита. **В P4 юнит не режется, `partIndex = 0`**;
  если адаптер начнёт резать — `partIndex` нумерует части в ключе
  `generation_cards`, `attempt` остаётся номером запроса (ключ не ломается).
- **Q5:** `markCancelled` — надёжная транзакция `status = cancelled` +
  `cards_count`; `done/partial/error` не перезаписываются; `resume` отменённого —
  `ArgumentError`; черновик предпросмотра — чтение `generation_cards`.
- **Q6:** тонкий `FakeClock` в инжектируемый `GenerationHttpClient.delay`, без
  `fake_async`.

**Сделано (TDD red → green).**
- **Домен:** `GenerationRoundLoop.resume(snapshot)` + `fromSnapshot` (квоты и
  тексты юнитов из снимка — документ/парсер не нужны); `QuotaLedger.restored`;
  восстановление accepted/coverage/rejections/fewFacts/attempt; terminal-фильтр
  (done/exhausted/failed не входят в план нового раунда, failed с остатком — не
  перезапрашивается); запрашивается остаток открытых юнитов; `<coverage>`
  запроса собирается из восстановленного покрытия; no-op для закрытого плана;
  валидация снимка до запуска; `planUnitUpdates` для `saveRound`; учёт отрезка
  (`segmentAccepted`, `yHat` по отрезку, абсолютные accepted/remaining);
  `CriticStage.reset()`.
- **Данные:** `DriftGenerationPlanStore.markCancelled` (транзакция, идемпотентно,
  отказ для завершённых/неизвестных). Схема v4 не менялась.
- **Тесты:** `round_loop_resume_test` (11), `generation_plan_resume_flow_test`
  (3, реальная drift-БД), `retry_after_fake_clock_test` (2), `fake_clock.dart`.

**Красные фазы (assertion-level, логи).**
- `.dsh-p7.2-red-a.log` — 9 failed: `Expected: an object with length of <1>,
  Actual: []`, `Expected: <2>, Actual: <0>`, `Expected: ['u'], Actual: []`,
  `Expected: <3>, Actual: <0>`, `Expected: false, Actual: <true>`,
  `Expected: throws ArgumentError, Actual: emitted <GenerationRoundResult>`.
- `.dsh-p7.2-red-b.log` — 2 failed: `Expected: ['unit:ok'],
  Actual: ['unit:f','unit:ok']`, `Expected: contains 'покрыто: definition ×1',
  Actual: ''`.
- `.dsh-p7.2-red-g.log` — 2 failed: `Expected: 'cancelled', Actual: 'running'`,
  `Expected: throws ArgumentError, Actual: emitted <null>` (заглушка
  `markCancelled`).
- `.dsh-p7.2-verify-v.log` — группа «в» **зелёная by construction**: Retry-After
  реализован в P6, здесь сверка + недостающие тесты (2/2).

**Зелёные прогоны.** `.dsh-p7.2-green-a.log` — 9/9; `.dsh-p7.2-green-b.log` —
11/11; `.dsh-p7.2-verify-v.log` — 2/2; `.dsh-p7.2-green-g.log` — 3/3.

**Чем проверено.** `fvm flutter test --no-pub` — **3778 passed + 27 skipped,
exit 0** (`.dsh-p7.2-full-test.log`; +16 к baseline P7.1); блокирующий gate P4:
`round_loop_test.dart` — **22/22 без diff** (файл не менялся), critic — 6/6,
store — 21/21, миграции/кодеки — 88/88 в общем прогоне; `fvm flutter analyze
--no-pub` — **No issues found!**; `fvm dart format --set-exit-if-changed lib
test` — **0 changed**.

**Находки/ограничения.** Фикс-очередь не персистится (L271). Номера волн,
`roundYields`, перераспределение квот и счётчики доборов/починки/критика не
персистятся — после resume остаток юнита = `quotaTarget − quotaDone`, суммарный
остаток и покрытие совпадают, распределение возвращается к плану P2; бюджеты
`maxRounds` и 4 HTTP-попыток начинаются заново (L272). Поток «принято →
`saveAccepted`» внутри цикла не добавлен — проводка P4 (L264), в интеграционном
тесте роль адаптера играет тест. UI «Продолжить» не подключён (L270); данные
`acceptedCount/plannedCards/remaining/isResumable` и `latestResumableRunId`
покрыты тестом. Байты картинок — P8.

**Коммиты.** `e5b5fc1` — `feat(generation): resume-логика P4-цикла и
<coverage> после перезапуска (P7.2)` (код/тесты); `d5c57b0` — docs (ADR-068 §7,
STATE, L269–L272, AGENTS). **CI:** run
[`46739044577`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46739044577)
на `d5c57b0` — **9/9 success** (`format + analyze`, `test ubuntu/windows/macos`,
`build linux/windows/android/ios/macos`); macOS-раннеры в этот раз выделены,
внешний блокер P4.1 не проявился. **Стоп: P8 не начинать — отдельный диалог.**

## P7.1: миграция 3 → 4, персистентный план, покрытие и rejections (2026-12-01)

**Задача.** Прогон P4 живёт в памяти: перезапуск теряет план, покрытие и принятые
карточки, а повторный запуск заново парсит материал. P7.1 — слой данных для
resume: схема v4, JSON-кодеки, `DriftGenerationPlanStore`. Resume-логика
(`GenerationRoundLoop.resume`), интеграция с циклом, UI «Продолжить (23 из 50)» —
**P7.2**, отдельный диалог. P4 в production не проведён (L264), поэтому шаг
test-only; решения — `docs/decisions/ADR-068-generation-plan-persistence-p7.md`.

**Факты старта:** ветка `main`, отслеживаемое дерево чистое, `HEAD = d79f918`;
частичной реализации P7 не было (grep по таблицам/store — 0, stash пуст);
`schemaVersion = 3`, 15 таблиц; drift 2.35.4 / drift_dev 2.35.3; полный baseline
P6 — **3699 passed + 27 skipped**, analyze 0.

**Решения (владелец подтвердил q1–q6 в плане).**
- **q1:** `generation_cards` как третья таблица P7: `card_drafts` привязан к
  `generation_runs` (v3) и не подходит для P7-job; ключ идемпотентности
  `(jobId, unitId, partIndex, attempt, cardIndex)` — PK таблицы.
- **q2:** `attempt` юнита — максимум по попыткам его частей; attempt части — в
  ключе карточки (лимит 4 попытки на чанк — P7.2).
- **q3:** `status` + отдельная `last_reason`; CHECK в БД.
- **q4:** `heading_path` — JSON-массив строк.
- **q5:** `card_ids_json` — JSON-массив id в порядке принятия.
- **q6:** `text` + `content_hash` + `file_name` + `order_index`;
  `kind/mass/pages/offsets` намеренно не персистятся (граница в ADR).
- **Rejections:** владелец добавил четвёртую таблицу `generation_coverage_rejections`
  (PK `(job_id, unit_id, element_id, content_hash)`, индекс `(job_id, unit_id)`) —
  одна миграция v4 вместо v5 позже.

**Сделано (TDD red → green).**
- **Схема v4** (`lib/data/db/tables.dart`, `app_database.dart`): 4 таблицы,
  4 индекса, CHECK через `CustomExpression<bool>`; миграция 3 → 4 создаёт
  таблицы **и** индексы (`Migrator` индексы сам не создаёт). Снимок
  `drift_schemas/drift_schema_v4.json`, `schema_v4.dart`/`schema.dart` в обоих
  `test/**/migrations/generated/`, `GeneratedHelper.versions = [1,2,3,4]`.
  Бэкап `cardflow.sqlite.bak` срабатывает до миграции (тест на реальном v3-файле:
  копия — v3 без таблиц P7).
- **CHECK-спайк пройден:** dump сериализует `.check()` как `dsl_features.check`,
  `schema generate` восстанавливает `$customConstraints`; `SchemaVerifier`
  проходит, SQLite отвергает неизвестный статус. Откат на домен не понадобился.
- **Кодеки** `lib/domain/generation/persistence/`: `unit_json`,
  `selected_units_json`, `quota_plan_json`, `coverage_state_json` (версия 1,
  строгий разбор: неизвестная версия/вид/статус/причина, отсутствующие поля,
  диапазоны, дубли). `CoverageState.restored(elements, matchedTerms,
  rejections)` — восстановление покрытия вместе с отвергнутыми карточками.
- **Домен:** `PlanUnitStatus` (wire, `fromWire` → `FormatException`),
  `planCardId` (стабильный id карточки), `PlanUnitState`/`PlanAcceptedCard`/
  `GenerationPlanSnapshot` (planned/accepted/remaining/isResumable),
  `PlanUnitRoundUpdate` (абсолютные attempt/fewFactsStreak/topUpAttempts/status/
  lastReason — `GenerationRoundResult` их не несёт).
- **Store** `lib/data/generation/drift_generation_plan_store.dart`:
  `openPlan` (идемпотентен, юниты с нулевой квотой сразу `done`),
  `saveAccepted` (карточки + покрытие + rejections + счётчики юнита — **одна
  транзакция**; слияние покрытия без понижения статуса; `StateError` на повтор
  той же части с другим ответом; best-effort `generation_jobs` после коммита),
  `saveRejections`, `saveRound` (статусы/квоты; `exhausted/failed` не
  понижаются), `loadSnapshot` (план/покрытие/rejections/карточки; накопленные
  термы покрытия **пересчитываются** по карточкам; битая строка —
  `FormatException`), `latestResumableRunId` (running + юнит pending/in_progress).

**Красные фазы (assertion-level, логи).** `.dsh-p7-red-migration.log` —
**26 passed / 7 failed**: `Expected: <4>, Actual: <3>`; таблицы P7 отсутствуют
(`Actual: []`), индексы `Actual: {4 старых}`. Индексы миграции отдельно:
`.dsh-p7-red-migration-index.log` — `Expected: contains 'idx_plan_units_job_status'`,
`Actual: [idx_card_drafts_run_hash, …]` + `Schema does not match` от verifier.
`.dsh-p7-red-codecs.log` — **10 passed / 20 failed**: `Expected: throws
FormatException, Actual: returned Unit:…`, `threw _TypeError`, `threw
_AssertionError` по всем четырём типам (строгость ещё не написана).
`.dsh-p7-red-store.log` — **2 passed / 15 failed**: `Expected: <3>, Actual: <0>`
(quotaDone), `Expected: throws StateError, Actual: emitted <null>` (повтор с
другим ответом), `Expected: throws GenerationException, Actual: emitted <null>`
(атомарность), `Expected: 'done', Actual: 'running'` (статус задания).

**Зелёные прогоны.** Миграция v4 — **6/6**, все миграционные — **20/20**
(`.dsh-p7-green-migration.log`, `.dsh-p7-green-migration-all.log`); кодеки —
**30/30** (`.dsh-p7-green-codecs.log`); store — **21/21**
(`.dsh-p7-green-store.log`); schema_test — **33/33**.

**Чем проверено.** `fvm flutter test --no-pub` — **3762 passed + 27 skipped,
exit 0** (`.dsh-p7-full-test.log`; +63 к baseline P6: 6 миграционных, 30 кодеков,
21 store, +6 точечных правок существующих тестов); `fvm flutter analyze --no-pub`
— **No issues found!** (`.dsh-p7-analyze-2.log`); `fvm dart format
--set-exit-if-changed` по всем tracked `.dart` — **0 changed** (898 файлов,
`.dsh-p7-format-tracked.log`).

**Находки/ограничения.** Rejections хранятся на уровне юнита (`element_id = ''`):
домен P4 отклоняет карточку юнита, атрибуции к элементу нет — PK таблицы
допускает её позже. Повторные попытки без карточек (429/5xx) не пишутся: бюджет
4 попыток после перезапуска начинается заново (P7.2). P7-карточки не
импортируются в колоду (импорт — v3 `importRunCards`); UI не подключён.
Зафиксировано L269/L270.

**Коммиты.** `8524330` — `feat(generation): миграция 3→4, персистентный план,
покрытие и rejections (P7.1)` (схема/кодеки/store/тесты/ADR-068); `d499442` —
docs (STATE, AGENTS schemaVersion=4, L269/L270). **CI:** run
[`46729234268`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46729234268)
на `d499442` — **6/9 success**: `format + analyze`, `test` (ubuntu, windows),
`build linux/windows/android` зелёные; **3 macOS-job'а (`test macos`,
`build macos`, `build ios`) отменены без раннера** — `runner_name` пуст, ни один
шаг не выполнялся, отмена ровно через 15 минут ожидания (19:41:57 → 19:56:58);
это внешняя нехватка macOS-раннеров GitHub (класс P4.1, run `46529403864`), а не
падение кода; `sqlite3 jwt:expired` в этом прогоне не появлялся. По указанию
владельца за 9/9 не гонялся. **Стоп: P7.2 не начинать — отдельный диалог.**

## P6: семантический критик как стадия приёмки и раунд починки (2026-12-01)

**Задача.** Детерминированные стадии P5 не ловят «поверхностное»: структура
верна, `excerpt` найден, ответа в вопросе нет, а карточка плохая
(«Для чего предназначена установка?» → «Для исследования зависимости…»).
Критик — **стадия существующего конвейера P4**, а не отдельный проход после
цикла; отклонённая карточка не принята, слот возвращается в квоту и уходит в
добор следующего раунда. Решения — `docs/decisions/ADR-067-semantic-critic-stage.md`.

**Факты старта:** ветка `main`, `HEAD = 6b79569`, отслеживаемое дерево чистое;
полный baseline P5 — **3677 passed + 27 skipped**, analyze 0, `schemaVersion = 3`.
P4/P5 в коде, в production не подключены (L264); отчёт P5 прочитан из этого
журнала (раздел «P5», строки 8–120).

**Сделано (TDD red → green, один кодовый коммит):**
- **`lib/domain/generation/acceptance/critic_stage.dart`** — `CriticStage`
  реализует `CardBatchAcceptanceStage`; `CardAcceptancePipeline.evaluateAll`
  сначала выполняет per-card стадии, затем пакетные **только на выживших**
  (`CardEvaluation.deterministic`/`verdict`). Порядок закреплён тестом
  `pipeline_test.dart`: per-card стадии → `['хорошая']` в батч-стадии.
- **Протокол.** Порция до 20 карточек + текст юнита + `<coverage>` → один
  запрос; ответ `{id, relevance, grounding, educational, question, answer,
  clarity, verdict ∈ ok|fix|drop, reason ∈ enum, fix_hint ≤ 80}`; `fix_hint`
  обрезается, свободного текста нет. Включение — на уровне прогона:
  `plannedCards >= 15` или `CriticSettings.forceSmallRuns`; внутри включённого
  прогона порции по 20 (остаток меньше — тоже проверяется), малый прогон 10 —
  **0 вызовов**.
- **Антифлаки.** Доля `≠ ok` > 40 % → подозрителен: перепроверяются **все**
  отклонённые (drop, при подозрении и fix), 11 → суб-батчи 6+5, не более
  **2** дополнительных запросов; второй проход `ok` → восстановлена,
  `drop` → подтверждён, слот возвращён; отсутствие вердикта не восстанавливает.
  Второй проход снова > 40 % не-ok → `criticUnreliable = true`, решения по
  порции не применяются, все детерминированно принятые принимаются, третьего
  прохода нет. **Отклонение от 5–8:** при > 16 отклонённых два суб-батча
  получаются больше восьми (9+9 и т. п.) — жёсткий предел 2 запросов важнее
  диапазона (ADR-067, п. 3).
- **Подтверждение drop.** Второй проход **или** дешёвая детерминированная
  причина: `notEducational` → `detectCardTrivia`, `answerInQuestion` →
  `answerInFrontOverlap ≥ 0,6`; список не расширялся (условие Lead).
- **Fix и починка.** `fix` не выбрасывает карточку: слот остаётся, после волны
  — один `RoundRequestKind.repair` с `fix_hint` (`CardRepairItem`), ответ
  проходит детерминированные стадии и критика в режиме `force`; повторный
  `fix`/`drop`/нет ответа → drop, слот возвращается. Раунд починки один, не
  более одного repair-запроса на волну; `requestedTotal` и `modelRate` от
  починки не меняются.
- **`modelRate` для добора.** `RoundYield.deterministicAcceptedCards`/`modelRate`
  (детерминированно принятые / запрошенные) управляют `requestNextFor`;
  `acceptanceRate`/`yHat` остаются пост-критик. Тест: 8 drop при
  `modelRate = 1,0` → добор просит 8, фейк снова отдаёт 50, принято только 8,
  итог 50 (`round_loop_critic_test.dart`, зелёный).
- **Стоимость.** `GenerationRoundResult` несёт `criticRequests/criticPromptTokens/
  criticCompletionTokens/criticRestored/criticDropped/criticFixes/criticUnreliable/
  repair*`; `GenerationDiagnostics.criticRound` (debug-only) пишет
  `запросов/вход/выход/восстановлено/подтверждено/починок/отклонено починкой/
  breaker`, без материалов и ключей. Тест «помечает breaker и при выключенной —
  no-op» зелёный.
- **Вынужденная правка вне домена:** `CardReasonCode.criticRejected` + ARB
  `generationReasonCriticRejected` + строка в `reasonLabel` (исчерпывающий
  switch иначе не компилируется); l10n сгенерированы `fvm flutter gen-l10n`.

**Красная фаза (assertion-level, не compile-level).** `.dsh-p6-red-1.log`:
**29 passed / 18 failed**; примеры: `Expected: an object with length of <3>,
Actual: []` (критик не вызывался), `Expected: <true> Actual: <false>`
(`criticUnreliable`), `Expected: [18, 4], Actual: [18]` (слоты не вернулись),
`Expected: has length of <1>, Actual: []` (`criticRound` не писал). После
реализации целевые acceptance/diagnostics — **96 passed**
(`.dsh-p6-green-targeted-all.log`).

**Регресс P4 — блокирующий gate.** `git diff --stat
test/unit/domain/generation/acceptance/round_loop_test.dart` — **пусто**;
файл прогнан отдельно: **22/22 passed**, exit 0 (`.dsh-p6-p4-regression.log`).
**Существующие тесты P4 не правились** (в файле 22 test-кейса; в постановке
упомянуто 20 — расхождение только в счёте, файл и ожидания не менялись).

**Чем проверено.** `fvm flutter test --no-pub` полный — **3699 passed +
27 skipped, exit 0** (`.dsh-p6-full-test.log`, +22 к baseline P5);
`fvm flutter analyze --no-pub` — **No issues found!** (`.dsh-p6-analyze-2.log`);
`fvm dart format --set-exit-if-changed lib test` — **0 changed** (818 файлов,
`.dsh-p6-format-check.log`); `fvm flutter gen-l10n` — применился. Живой
прогон API не проводился (бюджета нет; L268).

**Находки/ограничения.**
- **P4/P6 не в production** (L264): реальный HTTP-адаптер критика не писан,
  в unit-тестах только детерминированный фейк; стоимость известна по фейку.
- **Порция > 16 отклонённых** делится на два запроса больше 5–8 — осознанный
  компромисс в пользу жёсткого предела (ADR-067, п. 3).
- **Текст юнита** приходит из `GenerationRoundLoop.unitTexts`; при проводке
  P4 собирается из `plan.units`. Контракт квот P2 не менялся.
- **ARB/UI** тронуты вынужденно: новый код причины требует строки в
  исчерпывающем switch; функциональной UI-настройки критика нет (P4 не в
  production — мёртвых кнопок не добавляли).

**Коммиты.** `7c9c4d0` — `feat(generation): семантический критик как стадия
приёмки и раунд починки` (код + тесты + ADR-067); docs — этот отчёт и L268.
**CI.** Run [`46707099188`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46707099188)
на `4ac5b83` — **9/9 job success**: `format + analyze`, `test`
(ubuntu/windows/macos), `build linux/windows/macos/android/ios`. **P6 принят
полностью.** Предыдущий run [`46690551163`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46690551163)
на `3396ab0` дал 8/9: `build macos` падал на **внешнем** `sqlite3-3.9.1`
precompiled download `HTTP 618 jwt:expired` (лог job `142796445314`; та же
причина уронила `build android` в attempt 1 — лог job `142796445228`), тот же
`jwt:expired` был в P5 (run `46590801134`). После свежего прогона GitHub отдал
валидный asset — все сборки, включая macOS, зелёные; код P6 не менялся между
8/9 и 9/9.

## P5: детерминированный шлюз качества и происхождение (2026-12-01)

**Задача.** Жалоба владельца «карточки некачественные, ответ в вопросе».
Проверки — кодом; происхождение карточки определяет **приложение**, а не
заявление модели. Шаг P5 серии; P4 к production не подключён (L264), поэтому
проверки живут в конвейере приёмки P4/домене, а счётчики — контракт для будущей
проводки.

**Корпус и regression-якорь.** `test/fixtures/generation/labeled_ru_cards.json`
починен, закоммичен (`428229a`): **167 записей** = 164 базовых + 3
подтверждённых legacy-позитива; 99 `good` / 68 `bad`; split **62 dev / 61 test /
44 null**. `2bfbc1ca` в исходных 164 **не было** (проверено по бэкапу), поэтому
все три позитива — новые; дублей нет. Остальные 35 кандидатов из скана 486
карточек БД отклонены владельцем.

**П.5 не применим в исходной формулировке.** Архитектурный фикс (промпт v13,
target-семантика P3, provenance P4) устранил генерацию карточек с ответом в
вопросе. Корпус (164 базовых карточки, 486 в БД по всем прогонам) содержит 3
пограничных legacy-случая до фикса. Recall на нулевом корпусе не определён —
это ожидаемый результат, а не провал приёмки.

Детектор `answerInFront` оставлен в конвейере как regression safety net:
архитектурный фикс может откатиться при смене модели/промпта/схемы, детектор
поймает. Порог 0,6 — не «главный фильтр», а страховка.

3 подтверждённых позитива (`14c8250c`, `2b2de521`, `2bfbc1ca`) добавлены в
корпус как regression-якорь, не статистическая выборка. Recall на test
(1 позитив) метрикой не является.

**Регрессионная диагностика детектора (порог 0,6):**
- `14c8250c` (25): backKey 5 — активн, нагрузк, напряжен, совпад, фаз;
  совпало 3 (активн, нагрузк, напряжен), **3/5 = 0,600 → reject**. Ровно на
  границе; совпадение по общим словам темы, а не по перефразированному ответу
  («совпадают» во front нет).
- `2b2de521` (28): backKey 5 — термическ, сопротивлен, воздушн, прослойк,
  `text`; совпало 3, **3/5 = 0,600 → reject**. Пятый терм — артефакт LaTeX
  `\text{в.п}`; без него 3/4 = 0,75.
- `2bfbc1ca` (16): backKey 6 — наружн, внутренн, угол, сопряжен, двух, стен;
  совпало 4, **4/6 = 0,667 → reject**.

Все три регрессионных позитива детектор ловит; 25 и 28 — ровно на границе,
поэтому порог оставлен 0,6 как страховка, а не как «главный фильтр».

**Сделано (TDD):**
- **`lib/domain/generation/answer_in_front.dart`** — `answerInFrontOverlap` и
  `detectAnswerInFront`: ключевые термы `back` — слова длиной ≥ 4 вне
  стоп-листа (общий `normalize.dart` P3; добавлен `normalizeTerms
  (minWordLength:)`, обратная совместимость), порог
  `kAnswerInFrontOverlapThreshold = 0,6` (именованная константа с
  комментарием), `cloze` не проверяется.
- **`CardReasonCode.answerInFront`** + `AnswerInFrontStage` в
  `CardAcceptancePipeline` (стандартный конвейер: schema → structural →
  answerInFront). Отклонённая карточка **не занимает слот** — тест P4
  (`bad, good` при `requested=1` → accepted 1).
- **`lib/domain/generation/near_duplicate.dart`** — SimHash 64-bit по
  `normalizeTerms(front)` (FNV-1a 64, знак суммы бит), `hammingDistance64`,
  `kNearDuplicateHammingThreshold = 3`; `NearDuplicateIndex` с принятыми в
  прогоне (`remember`) и карточками целевой колоды (`existingFronts`).
- **`SourceProvenanceStage`** (`acceptance/provenance_stage.dart`):
  `sourceUnitId` назначает приложение (`AcceptanceCard.sourceUnitId`, в P4 —
  `UnitReply.unitId`); поле `source_unit_id` из payload **не читается вообще**.
  `source_excerpt` нормализуется (пробелы, ё→е, переносы): ≥ 40 символов —
  подстрока в тексте своего unit; < 40 — каждый терм в тексте своего unit;
  не найдена нигде — `excerptNotInUnit`; найдена в другом unit прогона —
  `excerptFromOtherUnit` + `crossUnitLeak++`.
- **Счётчики:** `GenerationRunResult.answerInFrontDropped`,
  `duplicatesDropped`, `excerptNotInUnitDropped`, `crossUnitLeak`;
  `GenerationReport.crossUnitLeak`. Проверены тестами; в production заполнит
  будущая проводка P4.
- **UI (вынужденная правка):** `reasonLabel` в
  `generation_preview_screen.dart` — три новых кода спроецированы на
  существующие ARB-строки (`answerInFront` → `generationIssueAnswerInFront`,
  `excerptNotInUnit`/`excerptFromOtherUnit` →
  `generationIssueExcerptMismatch`), новых literals/ARB нет.

**Красная фаза.** `.dsh-p5-targeted-1.log`: **3 падения** — near-dup
`Expected: <10>, Actual: <2>` (тяжёлые пересказы при Hamming 3 не ловятся) и
две ошибки ожиданий в тесте `normalizeTerms` (стеммер). После исправления
тестовых данных/ожиданий (порог не менялся) — `.dsh-p5-targeted-green.log`
**78 passed**.

**Гейты.** `fvm dart format --set-exit-if-changed .` — **0 changed** (887
файлов, `.dsh-p5-format-all.log`); `fvm flutter analyze --no-pub` —
**No issues found!** (`.dsh-p5-analyze-final.log`); полный
`fvm flutter test --no-pub` — **3677 passed + 27 skipped, exit 0**
(`.dsh-p5-full-test-final.log`).

**Находки/ограничения.**
- **Near-dup:** 10/10 на малых правках (порядок слов, пунктуация, словоформа,
  стоп-слово, ё/е); синонимический пересказ на пороге 3 не ловится — свойство
  SimHash по словам, порог не менялся. 10 разных карточек одной темы — 0
  ложных.
- **Скан `answerInFront` по 120 dev/test:** 8 срабатываний (5 dev, 3 test),
  все — ложные для правила 0,6 из-за общих слов вопроса/ответа («выключатель»,
  «токи», «опыты»); список передан владельцу, разметка не менялась. Это ещё
  один аргумент, что порог 0,6 — страховка, а не главный фильтр.
- **P4 не подключён к production** (L264): старый `GenerationPipeline` не
  менялся; production-эффект — отдельная проводка.
- **Корпус закоммичен** как regression-набор (167 записей, 3 позитива);
  статистической выборкой он не является.

**Коммиты.** `1e8c7a5` — `feat(generation): детектор ответа в вопросе,
near-дубли и проверка происхождения` (код + тесты + ADR-066); `428229a` —
`test(fixtures): 3 legacy-позитива answer_in_question как regression`; docs —
этот отчёт. **CI:** код-коммит `46557088460` — **9/9 success**; первый прогон
финального среза (`46589010690`) — инфраструктурный сбой: ubuntu-тест упал на
загрузке PDFium (`curl` exit 22), Android-сборка — exit 1; повторный прогон
(`46590801134`) — ubuntu-тест упал на скачивании precompiled sqlite3
(`jwt:expired`), остальные 8 job'ов зелёные; прогон повторён ещё раз без
изменения кода.

**Следующий шаг.** P6 не начинать: отдельный диалог. П.5 финализирован как
«не применим, архитектурно устранён»; детектор остаётся regression safety net.

## P4.1: покрытие раундов из юнитов P1 в конвейере (2026-11-30/12-01)

**Задача.** По указанию владельца: удалить ошибочный `stash@{0}` («wip:
ошибочные изменения P4» — смесь P4+P5+P8, сделанная раньше времени) и
замкнуть P4 на новый путь покрытия: `<coverage>` конвейера обязан строиться из
`CoverageState.fromUnits(plan.units)`, а не из legacy-разделов парсера
(`fromCoverageUnits`). P4-цикл без этого не мог связать квоты юнитов P1 с
покрытием.

**Факты старта:** `git stash list` — `stash@{0}: On main: wip: ошибочные
изменения P4` (подтверждено, удалён: `Dropped stash@{0} (86ce50f…)`);
после удаления `git status --short` (tracked) — пусто, `git diff --stat` —
пусто. `HEAD = 8e89486`, ветка `main`, P4 (`d3818b7`) уже в истории и
отслеживаемое дерево было чистым. `remainingCapacity` в коде отсутствует
(grep — 0), ограничения по ёмкости в `requestNextFor` нет.

**Сделано (TDD red → green):**
- **`unitsForSections`** (`lib/api/generation/generation_pipeline.dart`):
  юниты `plan.units`, чьи `charStart/charEnd` пересекаются с диапазоном
  раздела партии. Диапазоны берутся из тех же `ParsedDocument`, из которых
  собран план (id раздела сверяется с текстом; раздел не подменяется —
  неизвестный не даёт юнитов). Смещение юнита в документе уже есть в P1,
  поэтому маппинг не угадывается.
- **`_coverageStateFor`** (следующий раунд) и **`_countedUserContent`**
  (точный подсчёт запроса) строят состояние через
  `CoverageState.fromUnits(unitsForSections(...))`; legacy
  `fromCoverageUnits` в конвейере больше не вызывается. Матчинг принятых
  карточек по якорям не менялся.
- **P4-цикл не менялся**: `GenerationRoundLoop.maxRounds = 2`,
  `topUpPerRoundCapFor(N) = max(20, ceil(0.8·N))`, `requestNextFor` без предела
  ёмкости (`capacityEstimate` — только `stretchUnits`), все 8 числовых
  сценариев — в `test/unit/domain/generation/acceptance/round_loop_test.dart`
  (50/34 → 50 done; 1.0 → 1 раунд; 0.3 → [50,40], 27, shortfall 23, maxRounds;
  structural 40 % → ŷ падает, запрос растёт; capEstimate 18 → первый запрос
  50; всё отброшено → shortfall = planned; fewFacts дважды → exhausted и
  квота другому юниту; все exhausted после р1 → exhaustedMaterial).

**Красная фаза (compile-level, новый API):** `.dsh-p4-1-red.log` —
`Method not found: 'unitsForSections'` (6 вхождений, файл не грузится).
**Зелёные:** новый `generation_pipeline_coverage_units_test.dart` — **5 passed**
(`.dsh-p4-1-green-targeted.log`); целевой свип новый + `generation_pipeline_v8`
+ `acceptance` — **67 passed**; весь `test/unit/api/generation` — **616 passed**.

**Гейты.** `fvm dart format lib test` → применён; `fvm dart format
--set-exit-if-changed lib test` — **0 changed** (807 файлов,
`.dsh-p4-1-format-check.log`); `fvm flutter analyze --no-pub lib test tool` —
**No issues found!** (`.dsh-p4-1-analyze.log`); полный `fvm flutter test
--no-pub` — **3641 passed + 27 skipped, exit 0**
(`.dsh-p4-1-full-test.log`, +5 к baseline P3.1 3636).

**Коммит.** `12ca339` `feat(generation): покрытие раундов из юнитов P1
(CoverageState.fromUnits)` (код + тест). P4-цикл `d3818b7` не переписывался:
его acceptance уже подтверждён тестами, шаг добавляет только обязательную
проводку на юниты P1.

**CI (стенд).** Гейты CI строже локальных: `dart format .` и `flutter analyze`
по **всему** репозиторию. Поэтому локальный гейт дополнен полным
`fvm flutter analyze --no-pub` (весь репозиторий — **No issues found!**) и
проверкой формата tracked-файлов: в `journal/` нашлись 9 неформатированных
probe-скриптов (`2c288bd`) и 3 `info prefer_interpolation_to_compose_strings`
в `journal/scan/probe_pages_test.dart` (`edf030d`) — оба класса валили job
`quality`, хотя `lib test tool` были чисты. Прогоны: `46524145899` — **8/9**
(quality, тесты ×3 ОС и сборки linux/windows/android/ios зелёные;
`build macos --release` — инфраструктурный сбой, тот же код собрался в
соседнем прогоне); `46529403864` — **8/9** (`build macos` зелёный, но
`build ios` не получил macOS-раннер: job отменён через 15 минут ожидания, ни
один шаг не выполнялся — `runner_name` пуст). Покрытие в ubuntu-job —
**90,9 %** (29985/32971), порог 80 % пройден. Финальный прогон — после этой
записи; зелёный номер — в отчёте шага.

**Следующий шаг:** по указанию Lead. P5 (Quality Gate поверх конвейера) не
начиналась. До production-интеграции цикла остаются: поставщик
`GenerationQuotas` из `QuotaPlan`/`SelectedUnits`, адаптер
`AcceptanceCard.payload`↔provider JSON/HTTP и решение по старому
`ReplenishStage` (L264–L267).

**2026-11-30, повторная постановка P3.** Срез P3 («промпт v13, target-семантика и
поэлементное покрытие») уже выполнен и закоммичен — `7c79db4`, сообщение коммита
совпадает с требуемым. Повторная приёмка на `1c32b03`: целевые тесты P3 —
**113 passed**; полный `fvm flutter test --no-pub` — **3631 passed + 27 skipped,
exit 0** (`.dsh-p3-reverify-full.log`); `fvm flutter analyze --no-pub lib test
tool` — **No issues found!**. Промпт v13, схема, `normalize.dart` и `coverage/`
не менялись, дублирующего коммита нет; см. раздел «P3» ниже.

## P3.1: покрытие на новых юнитах P1 (2026-11-30)

**Задача.** P3 извлекал элементы из `CoverageUnit` (legacy-раздел парсера), а
P1/P2 работают с `Unit`/`SelectedUnits`: P4 не смог бы связать квоты с
покрытием. Переделка входа покрытия на юниты P1 без разрыва API
`CoverageState` и старых тестов; P4-проводка остаётся в `stash@{0}` (stash удалён в P4.1).

**Сделано.** `CoverageState.fromUnits(List<Unit>)` + `extractFromUnits`
(маркеры по `unit.text`, `unitId = Unit.id`, якорь — подстрока `unit.text`,
`kind=service` → 0, вопросы — материал, кап 40/юнит с приоритетом
formula→definition→numeric) и индекс `elementsFor(unitId)`. Legacy
`fromCoverageUnits`/`extractFromCoverageUnits` сохранены (на них остаётся
P3-проводка пайплайна). `<coverage>` не менялся: якоря приходят из элементов,
лимиты 1200 токен-эквивалентов / 30 элементов прежние.

**Красная фаза (assertion-level).** `.dsh-p31-red-assertion.log`:
`Expected: an object with length of <5>, Actual: []`, `Expected: non-empty,
Actual: []`; до заглушки — compile-level (`.dsh-p31-red-compile.log`: нет
`extractFromUnits`/`fromUnits(List<Unit>)`).

**Гейты.** `fvm flutter test --no-pub test/unit/domain/generation/coverage` —
**39 passed** (34 legacy + 5 новых, `.dsh-p31-green-targeted-final.log`);
полный `fvm flutter test --no-pub` — **3636 passed + 27 skipped, exit 0**
(`.dsh-p31-full-test.log`, +5 к baseline P3); `fvm flutter analyze --no-pub
lib test tool` — **No issues found!** (`.dsh-p31-analyze.log`);
`fvm dart format --set-exit-if-changed lib test tool` — **0 changed**
(`.dsh-p31-format-check.log`).

**Коммит.** `feat(generation): покрытие на юнитах P1 (CoverageState.fromUnits)`.
P4 не начиналась.

## P2: планировщик квот без скрытого предела ёмкости (2026-11-30)

**Задача.** План на N карточек, который **никогда** не отказывает из-за
предварительной оценки объёма. `capEstimate` — только UI («≈ M»);
`capPlanning` — только предпочтение первой раскладки; единственная граница
исчерпания — эмпирическая P4. Решения — ADR-065.

**Сделано:**
- **`lib/domain/generation/plan/quota_planner.dart`**:
  `sealed PlanResult` → `QuotaPlan(entries, estimatedCapacity, stretchCount)` |
  `PlanInfeasible(noMaterial)`; `GenerationQuota {unitId, target, stretch,
  eligible}`. `capEstimate = ceil(usableChars / 140 · d)`,
  `d = clamp(1+0,2·(маркеры/1000−2), 0,6, 2,0)`;
  `capPlanning = capEstimate·1,5+2`. Шаги 0–5: eligible (mass > 0, текст,
  не service) → floor 1 / топ-N при N < K → остаток по массе (наибольшие
  остатки) → вода наверх (предпочтение, не отсечение) → страховочный stretch.
  `Σtarget == N` при пригодном материале; `N=0` — пустой план, не ошибка;
  service не получает квоту ни при каком N. `stretchCount = max(0, N − Σcap)`.
- **`GenerationPlan.quotas`** + `quotaCapacity`/`quotaStretchCount`;
  `GenerationPlanBuilder` прикладывает `PlanResult`, старую раскладку не меняет.
  При `stretchCount > 0` — debug-лог и опциональный `quotaDiagnostics`
  (не пользовательское предупреждение о недоборе).
- **UI:** ARB `generationPlanEstimate` — «Предварительно ≈ {M} карточек в этом
  разделе. План на {N} — если фактов больше, получится {N}»; строка до запуска
  под планом, оценка с `≈`, план без.
- **Калибровка:** `docs/analysis/capacity-calibration.md` — **1 документ**
  (`lab_works_extract.txt`, нехватка фикстур), `C=140` не подкручивался;
  оценка 433 против 49 принятых в офлайн-baseline (`ŷ=0,563 < 0,8`) —
  зафиксировано как верхняя оценка, не прогноз.

**Красная фаза (compile-level, новый API):** `quota_planner_test` без
`quota_planner.dart` — `Method not found: 'planQuotas'`, `'QuotaPlan' isn't a
type`, `'PlanInfeasible' isn't a type`. **Зелёные:** quota/planner/builder/ARB —
**13 passed**; полный `fvm flutter test --no-pub` — **3631 passed + 27 skipped,
exit 0** (`.dsh-p2-full-test.log`); `fvm flutter analyze --no-pub lib test tool`
— **No issues found!**; `fvm dart format --set-exit-if-changed lib test` —
**0 changed**. Полный `fvm flutter analyze` — только 3 pre-existing `info` в
`journal/scan/probe_pages_test.dart` (не менялся).

**Коммиты:** `e5e57d3` (код+тесты+ADR-065+калибровка) и docs-коммит
STATE/AGENTS; P4-проводка остаётся в `stash@{0}` (stash удалён в P4.1).

**Следующий шаг:** по указанию Lead. P3/P4 уже в коде; production-проводка квот
в P4 (`GenerationQuotas` из `QuotaPlan`) — отдельный шаг после решения по
старому `ReplenishStage` (L264–L267).

## P1: смысловые юниты документа и жёсткий охват (2026-11-30)

**Задача.** Жалоба владельца: «прошу карточки по лабораторной работе №5 — получаю
по всему документу». Материал резался по разделам парсера/страницам, «Вопросы к
работе» и «Порядок выполнения» не были отдельными единицами. P1 выполнен первым
(до количества), как разрешил владелец; решения — ADR-064.

**Сделано (TDD red → green):**
- **`Unit`** (`lib/domain/generation/plan/unit.dart`): `{id, fileId, fileName,
  headingPath, pageFrom, pageTo, charStart, charEnd, tokenEstimate, mass, kind,
  text}`; `id` — FNV-1a-хэш `(fileId, headingPath, ordinal)`. Виды: theory/task/
  formula/table/questions/procedure/service. Вес: questions > 0, procedure 0,3,
  service 0; содержательные — объём × плотность маркеров (`UnitMetrics`).
- **`UnitBuilder`**: границы работ — `DocumentStructureTracker`, внутри работы —
  смысловые подразделы («Цель работы», «Порядок выполнения», «Вопросы к работе»,
  «Контрольные вопросы», …); сомнение questions/service — в пользу questions.
- **`SelectedUnits`** — единственный источник текста и `<outline>`;
  `buildGenerationUserContentFromUnits(List<Unit>, …)` не принимает документ.
- **`WishesUnitResolution`** (`resolved | notFound | ambiguous`): при разных
  файлах/непересекающихся страницах возвращаются варианты, первый не выбирается.
- **`unit_chunker`**: часть — подстрока `unit.text`, текст соседа невозможен.
- **`GenerationPlan.units`** несёт `SelectedUnits`; `GenerationPlanBuilder`
  прикладывает юниты, старую раскладку не меняет. Схема A8.4 не расширена
  `source_unit_id`; `source_excerpt` обязателен.
- **Трекер (отдельный коммит):** работы, озаглавленные цитатой (реальная
  методичка), распознаются; цитата после «ЛАБОРАТОРНАЯ РАБОТА №N» — подзаголовок.
  В `.txt`-фикстуре нет страниц: `pageFrom/pageTo = null`, без догадок.

**Красные фазы:** `lab_works_structure_test` — **Expected: <5>, Actual: <0>**
(один безымянный раздел); тесты юнитов до реализации не компилировались
(отсутствовали `Unit`/`UnitBuilder`). Зелёные: P1-тесты — **22 passed**;
полный `fvm flutter test --no-pub` — **3618 passed + 27 skipped, exit 0**;
`fvm flutter analyze --no-pub lib test` — **No issues found!**;
`fvm dart format --set-exit-if-changed lib test` — **0 changed**.

**Коммиты:** `9f644f3` (трекер: работы-цитаты), `1fcfc28` (юниты, промпт,
резолвер, чанкер, тесты, ADR-064), `2d61276` (STATE/AGENTS). P4-проводка в
`stash@{0}` (не входит; stash удалён в P4.1).
Незакоммиченные WIP-файлы image cache вынесены за пределы репозитория
(`%TEMP%\cardflow-wip-image-cache`), чтобы analyze был чистым; к P1/P2
отношения не имеют.

**Следующий шаг:** P2 — `quota_planner` (PlanResult, capEstimate/capPlanning,
stretch, Σq=N), перевод `GenerationPlanBuilder` на `PlanResult`, строка
`generationPlanEstimate`, калибровка на 1 документе.

## P4: цикл раундов, адаптивный добор и конвейер приёмки (2026-11-30)

**Задача:** доводить сумму до плана и останавливаться только по фактам:
раунды, fewFacts/exhausted, перераспределение квот, приёмка после всех
стадий. Шаг P4 серии; архитектурная зависимость P1/P2 зафиксирована:
`QuotaPlan`/P2 в репозитории отсутствует, P4 не строит планировщик.
Ограничения L264–L267; коммит `d3818b7`.

**Факты старта:** ветка `main`, `HEAD = 7c79db4`, отслеживаемое дерево
чистое; Flutter 3.47.9 / Dart 3.13.7 (FVM); baseline
`test/unit/domain/generation/coverage` — 34 passed, полный baseline P3 —
3553 passed + 27 skipped. P4 не запускает цикл с некорректным DTO:
`GenerationQuotas` бросает `ArgumentError`, а `PlanInfeasible(noMaterial)` —
ответственность P2.

**Сделано (TDD red → green):**
- **Домен** `lib/domain/generation/acceptance/`:
  `CardAcceptancePipeline` (пустой список запрещён; карточка принята только
  после всех стадий), `GenerationQuotas` (Σmᵢ = N; planned=0 только с пустыми
  квотами), `QuotaLedger` (initial/active/remaining; остаток неотрицательный;
  перераспределение по activeTarget; инвариант Σremaining = N − accepted),
  `GenerationRoundLoop` (maxRounds = 2, первый раунд = N, `topUpPerRoundCap`
  только для добора, распределение requestNext по положительным remaining
  методом наибольших остатков), `GenerationRoundResult` (фактическая `yHat`
  без clamp; `generatorCalls`/`httpCalls`/`requestedTotal`/`accepted`/`rounds`
  раздельно).
- **Приёмка по юниту:** принимается не больше
  `min(UnitCardRequest.requested, remainingByUnit)`; перепроизводство модели
  не заполняет квоты других юнитов и не делает remaining отрицательным.
- **fewFacts:** серия только `fewFacts == true` **и** 0 карточек; один
  `expandedRetry` на эпизод, второй — `exhausted` + перераспределение остатка.
  Quality Gate/Schema/Structural-отказы серию не увеличивают, юнит не
  исчерпывают, якоря не исключают. expandedRetry передаёт полный
  coverage-блок и флаг стратегии; текст инструкции — адаптер/P5.
- **Остановка:** `done → exhaustedMaterial → maxRounds → nothingToRequest`
  (`nothingToRequest` — защитная ветвь для валидного плана).
- **Обратная связь:** `CoverageState` хранит
  `CoverageRejection{unitId, frontHash, reason}`; `<coverage>` следующего
  раунда для юнита показывает `hash — reason`; статусы элементов не меняются.
- **Стадии:** API-адаптеры `SchemaCardStage` (`CardResponseSchema`, канон
  A8.4) и `StructuralCardStage` (существующий `CardValidator`); новых
  `CardReasonCode`, UI-правок и production-проводки нет.
- **P4 не подключался** к `GenerationPipeline`; старый `ReplenishStage`
  (`maxTopUpRounds = 5`) не менялся.

**Красная фаза (assertion-level):** `.dsh-p4-red.log` — **23 passed /
30 failed** (пустой pipeline не бросал, невалидный DTO принимался, цикл
возвращал нули вместо чисел). **Зелёный целевой:** **54 passed**
(`.dsh-p4-green-targeted3.log`). Ключевые числа: yield 0.6/N=50 → `[50,34]`,
50 accepted, 84 requested, done; yield 0.3 → `[50,40]`, 27 accepted,
shortfall 23, maxRounds; capEstimate=18 → первый запрос 50; fewFacts
A30/B20 → 3 вызова, 110 requested, rounds 1; все exhausted после второго
раунда → exhaustedMaterial; не более 4 вызовов за волну; httpCalls ≠
generatorCalls.

**Чем проверено:** `fvm dart format lib test` → применён, затем
`--set-exit-if-changed` → **0 changed** (790 файлов);
`fvm flutter analyze --no-pub lib test tool` → **No issues found!**
(`.dsh-p4-analyze-final.log`); полный `fvm flutter test --no-pub` →
**3607 passed + 27 skipped, exit 0** (`.dsh-p4-full-test-final.log`,
+54 теста к baseline P3). Живой прогон API не проводился (бюджет не
выделялся); схема БД, UI, ARB, парсеры не менялись.

**Следующий шаг:** P5 — стадии Quality Gate поверх `CardAcceptancePipeline`
(или по указанию Lead). До production-интеграции нужны: P2-поставщик
`GenerationQuotas` (Σmᵢ=N), P3-покрытие для юнитов, адаптер
`AcceptanceCard.payload`↔provider JSON/HTTP, стадии P5/P6 и решение по
старому `ReplenishStage` (L264–L267).

## P3: промпт gen-ru-v13, цель количества и поэлементное покрытие (2026-11-30)

**Задача:** модель трактует `<cards>N</cards>` как «не больше» и недодаёт;
покрытие считается по видам юнитов, а не по конкретным образовательным
элементам. Шаг P3 из серии «target-семантика + CoverageState». Решения —
`docs/decisions/ADR-063-quota-target-and-coverage.md`; ограничения L261–L263.

**Факты старта:** ветка `main`, `HEAD = 1ffd322` (отслеживаемое дерево чистое),
Flutter 3.47.9 / Dart 3.13.7 (FVM); baseline затронутых тестов — 131 passed,
полный baseline по журналу — 3489 passed + 27 skipped. **`QuotaPlan`/P1–P2 в
репозитории отсутствовали** (grep, ветки/worktree/stash, session_search —
пусто; отчёт предыдущего шага не приложен) — по подтверждению Lead P3 выполнен
без QuotaPlan, `shortfall_reason` сделано самостоятельным полем.

**Сделано (TDD red → green, 5 подшагов):**
- **Промпт `gen-ru-v13`** = v12 + правила 10–13: `<cards>` — цель, а не
  потолок; ровно N при N фактах; запрет дробить/раздувать факты; при недостаче
  `shortfall_reason ∈ {fewFacts, duplicates, outOfScope, null}`; не повторять
  `<already_created>`; закрывать элементы `<coverage>` по якорным фразам;
  «контрольные вопросы» — полноценный материал (front самодостаточен, не
  дословно, ответ из текста); `section_id` не заполнять (null). Копия —
  `docs/prompts/gen-ru-v13.txt`, v12 и прежние копии сохранены; дефолты
  v13 в сервисе/оценщике/планировщике.
- **Схема.** Канон: корневое nullable `shortfall_reason` (все свойства в
  `required`, `additionalProperties: false`); `source_excerpt`/`source_file`/
  `section_id`/`source_exhausted` сохранены (SPEC A8.4). `ShortfallReason`
  (`domain/generation/shortfall_reason.dart`), разбор в
  `CardPayloadValidation`/`GenerationResult`, `sourceExhausted` производится из
  `fewFacts`; неизвестное значение → null. Схема `gen-cards-v3` явно
  заморожена без нового поля (модель v4 его не знает).
- **Нормализация.** `domain/generation/text/normalize.dart` — одна на домен:
  регистр, ё→е, переносы/пробелы, стоп-лист, стеммер до двух окончаний (1–3
  буквы), без зависимостей; для P5 (`answerInFront`, near-dup).
- **Покрытие.** `domain/generation/coverage/`: `CoverageElement{id, unitId,
  kind, anchor≤120, status, cardIds}`, `TargetKind` (6 видов),
  детерминированное извлечение по маркерам (service-разделы через
  `SectionFeatures`, «Контрольные вопросы» — не service; кап 40 с приоритетом
  formula→definition→numeric), чистое сопоставление (≥0.6 covered,
  0.3–0.6 partial, объединение термов нескольких карточек), отчёт.
  `uncovered` не отбраковывает карточку и не создаёт обязательства.
- **Промпт-блоки.** `<coverage>` компактно («не покрыто/частично/покрыто»),
  ≤30 элементов, якорь 60; `<already_created>` — front-ы, 80 символов, ≤80;
  общий бюджет 1200 токен-эквивалентов с приоритетом uncovered.
- **Проводка.** `GenerationRequest.coverage` → сервис → `<task>`; пайплайн
  строит `CoverageState` по разделам партии и принятым карточкам на каждый
  запрос, точный подсчёт запроса включает первый блок. `section_id` ставит
  приложение (`SectionTextIndex` по термам), модель больше его не выбирает;
  `GeneratedCard.copyWith` получил `sectionId`.

**Красные фазы (assertion-level):** `.dsh-p3-red-prompt.log` — `Expected:
'gen-ru-v13' Actual: 'gen-ru-v12'` + отсутствующие фрагменты (99 passed /
7 failed); `.dsh-p3-red-schema.log` — отсутствующие `ShortfallReason`/
`shortfallReason` (compile-level для новых API). Зелёные прогоны:
`.dsh-p3-green-schema.log` (112), `.dsh-p3-green-coverage*.log` (27),
`.dsh-p3-green-wiring2.log` (19), целевой свип `.dsh-p3-targeted-all.log`
(**1457 passed**).

**Чем проверено:** `fvm dart format lib test` → применено, затем
`--set-exit-if-changed` → **0 changed** (779 файлов); `fvm flutter analyze
--no-pub lib test tool` → **No issues found!** (`.dsh-p3-analyze2.log`);
**полный `fvm flutter test --no-pub` → 3553 passed + 27 skipped, exit 0**
(`.dsh-p3-full-test.log`, 09:53; +64 теста к baseline). Новые тесты: промпт
v13 (7), схема/валидатор/проекции (7), нормализация (11), извлечение (7),
сопоставление и CoverageState (14), блоки и бюджет (6), `section_assignment`
(7), проводка сервиса (2), пайплайн `<coverage>`+`section_id` (1).

**Следующий шаг:** шаг P4 серии — по указанию Lead. Не сделано в P3: живой
прогон v13 (бюджет не выделялся), покрытие только в legacy-пути (v3 несёт
`unit_id`), покрытие лексическое (L261–L263).

## Скептический прогон: чужие документы и «кривой скан» (2026-11-29)

**Задача:** владелец попросил «скептический» прогон и доведение до идеала:
генерация должна работать одинаково хорошо на другом предмете и на **кривом
скане** учебника. Итерация «Скептический прогон». Решения —
`docs/decisions/ADR-062-skeptical-docs-and-scan-path.md`; диагностика и замеры —
`journal/scan/verify.md`; ограничения L255/L256 уточнены, добавлены L257–L260.
Работающие части (заказ карточки, ограничение `<wishes>`, добор, предпросмотр)
не переписывались: правки точечные, по фактам прогона.

**Факты старта (реальные файлы, не синтетика):** гидравлика (Альтшуль, 329
страниц, OCR) — 109 «заголовков», среди них мусор `работЬ1, надо ПОМНОЖИТЬ…`;
английский учебник (305 страниц) — **0** заголовков (`Chapter/Unit/Lesson` не
понимались), строки оглавления `Unit 81. … 214` держались 177 страниц; история
(523 страницы) — `Глава 6 144` (приклеенный номер печатной страницы);
информатика (рабочая тетрадь) — 3 из 10 карточек о числах варианта задания;
скан физики (`Scan2024-11-06_231325.pdf`, 5 фото) — страница боком, PNG по
0,8–1 МБ, брались первые три страницы; PDF с нечитаемым слоем (`U+FFFD`) —
разбор отменялся целиком, хотя глифы читаются vision-моделью.

**Сделано (коммит за коммитом, тесты до/вместе с кодом):**
- **Заголовки без ложных срабатываний.** Капс — только все буквы, ≤ 60
  символов, без знаков предложения; после «работа/глава N» хвост с запятой или
  строчной — абзац; английские `Chapter/Unit/Lesson/Section/Part/Module/Topic`;
  строки оглавления с точками — не заголовки; приклеенный номер страницы
  снимается; устаревшая глава живёт ≤ 8 страниц (работа — до следующей работы).
- **`§ N` в пожеланиях** — номер раздела (`wishes_scope.dart`).
- **Параметры варианта — не знание.** `gen-ru-v12` (Правило 9) +
  `CardTriviaReason.variantData` в `card_trivia.dart` (формулы не
  отбраковываются, повтор слов вопроса — не новое знание).
- **Скан.** Нечитаемый слой большинства страниц → `scannedPdf`; единичные
  битые страницы пропускаются. `PdfScanRenderer.renderBestPages` — пул 12
  кандидатов, оценка страницы, лучшие 3. `ScanPagePreprocessor` — поворот боком,
  перекос ±6°, обрезка полей, контраст, JPEG (2,56 МБ → 1,41 МБ). Статус файла
  показывает выбранные страницы и общее число. Ограничение раздела на скане без
  текста → `scanScopeUnsupported` с двумя выходами.

**Проверено (команды и логи — `journal/scan/`):**
- полный прогон: **3489 passed, 27 skipped, exit 0** (`full-final.txt`);
  `analyze` 0 issues, `format` 0 changed, покрытие **90,9 % (28695/31553)**,
  `flutter build windows --release` — см. `build-windows.txt`;
- новый тест подготовки скана (6), выбор страниц в PDF-скане (+1), нечитаемый
  слой (+2), «§ 76» (+1), параметры варианта (+2 группы), скан+ограничение (+2),
  промпт v12 (+3);
- живые прогоны (бюджет владельца): скан физики — **8 карточек** по рукописному
  конспекту (`live-scan.txt`); информатика — 10 карточек, до v12 3 о числах
  варианта, после — **0** (`live-informatics*.txt`); гидравлика § 76 —
  ограничение оставило 10 страниц, **8 карточек** без OCR-мусора
  (`live-hydraulics.txt`).

**Осталось:** скан по-прежнему читается только vision-моделью (L257), в запрос
идут 3 страницы с эвристическим выбором (L258), перспектива фото не
выпрямляется (L259), правило варианта шаблонное (L260).

## Качество карточек, структура документа и изображения (2026-11-29)

**Задача:** владелец приложил методичку по электротехнике (PDF, 56 страниц,
работы №1–№5) и попросил карточки только по работе №5. Замечания: карточки о
номере работы в журнале, слабое понимание структуры документа, отсутствие
картинок у большинства карточек. Количество карточек уже было исправлено —
ослабить или откатить это запрещено. Итерация «Качество карточек и
изображения». Решения — `docs/decisions/ADR-061-document-structure-trivia-and-images.md`;
диагностика и замеры — `journal/labpdf/verify.md`; ограничения L250/L254
обновлены, добавлены L255/L256.

**Факты старта (замер до правок):** production-парсер PDF отдавал **55
безымянных разделов на 56 страниц** (`title == null`), первая строка каждой
страницы — её номер («44»); строгое ограничение «только работа №5» оставляло
**11 разделов из 13** — страницы «Вопросы к работе» (55–56) выпадали, потому
что «Вопросы к работе 1» читалось как маркер работы №1; живой прогон 12
карточек: 12/12 по работе №5, но **9 с картинкой (75 %)**, 3 × `imageNotFound`,
120 с; проба цепочки картинок: 6/8 запросов за 37 с (~4,6 с/запрос), то есть на
большой колоде бюджет 180 с исчерпывался на середине. Детерминированного
фильтра служебных карточек не было (`CardContentValidator` только помечает).

**Сделано (TDD по слоям, коммиты — см. `git log`):**
- **Структура документа (домен + сборка).** `lib/domain/text/document_structure.dart`:
  `detectDocumentHeading` (работа/глава/подраздел/подзаголовок/markdown),
  `DocumentStructureTracker` (состояние «работа → глава → подраздел» между
  страницами, выброс строк-номеров страниц, инвариант «страница продолжения
  наследует работу»), `isPageNumberLine`, `evenlyDistributedSelection` (лимит
  изображений PDF больше не смещён к началу документа). `ParsedSection`
  получил `headingPath` и `page`; `ParsedDocumentBuilder` применяет трекер,
  когда парсер не дал `title`; PDF передаёт `page`. DOCX/ODT/XLSX — прежнее
  поведение (заголовки из стилей).
- **Ограничение пожеланий.** Границы работы — **только по заголовкам**
  (`DocumentHeading`), обычный текст не сканируется; `WishesScopeKind.pages`
  («только страницы 25–40», «со страницы 45 по 50», «стр. 12–18»), диапазон
  действует и как фильтр вместе с работой/разделом; метки «2.1»; номер раздела
  в заголовке учитывается только в начале («3. Кинематика»), чтобы «раздел 2»
  не цеплялся за «ЛАБОРАТОРНАЯ РАБОТА №2»; `_withSections` сохраняет
  `page`/`headingPath`.
- **Качество карточек.** `gen-ru-v11` = v10 + Правило 8 (только образовательная
  ценность: без номера работы в журнале, страницы, названия документа, объёма
  методички, оформления отчёта; порядок предпочтения тем). Детерминированное
  правило `lib/domain/generation/card_trivia.dart` (`detectCardTrivia`):
  17 запрещённых формулировок отбрасываются, 11 полезных не задеваются.
  В `GenerationPipeline` отброшенная карточка **не занимает слот** —
  `GenerationRunResult.triviaDropped`, диагностика `cardTriviaDropped`, строка
  предпросмотра «Исключено служебных карточек: N»; в v3 то же правило в
  `CardValidatorGate` (`CardReasonCode.organizationalTrivia`).
- **Добор.** После обрыва ответа по `max_tokens` лимит добора делится вдвое
  (`truncationLimit`): факт живой проверки — 12 запросов бюджета ради 14 из 20
  карточек; после правки — **20 из 20 за 7 запросов**.
- **Изображения.** Параллельное разрешение по карточкам партии
  (`kImageResolveConcurrency = 3`), повтор поиска при коллизии URL (вторая
  карточка с тем же `image.query` больше не остаётся без картинки — 2 попытки,
  кэш сбрасывается), порог релевантности `kMinImageRelevance` 0,5 → 0,34
  (длинный запрос модели не отбрасывается; 1 совпадение из 5 — по-прежнему нет).

**Чем проверено.** `fvm flutter analyze lib test tool` → **No issues found**;
`dart format --set-exit-if-changed lib test` → **0 changed**; полный прогон —
**3468 passed, 24 skipped, exit 0** (`journal/labpdf/full-final2.txt`), покрытие
**90,9 % (28399/31243)**, порог 80 % пройден (`journal/labpdf/coverage.txt`);
новые тесты: `document_structure_test`
(11), `document_structure_builder_test` (4), `pdf_parser_test` (+1),
`pdf_document_images_test` (+5), `wishes_scope_test` (+5: страницы, границы
работ, «раздел 2»), `card_trivia_test` (30), `generation_trivia_filter_test` (2),
`generation_pipeline_v8_test` (+2: добор вместо служебных, лимит добора после
обрыва), `image_relevance_test` (+2), `generation_pipeline_test` (переписаны два
теста бюджета и коллизии URL + новый о разных вариантах), widget-тест баннера
служебных карточек. Живые прогоны (`test/live/scope_real_pdf_live_test.dart`,
DeepSeek, настоящий PDF): **Тест №1 — 12/12 карточек по работе №5, 12/12 с
картинками (было 9/12), 0 служебных, 63 с вместо 120 с**; **Тест №2 — вся
методичка 20/20 карточек (было 14/20), 5 из 5 работ, 15/20 с картинками,
0 служебных**; Тест №3 (диапазон страниц) и Тест №4 — офлайн на том же PDF
(`journal/labpdf/probe_pdf_test.dart`, `probe_images_pdf_test.dart`).

**Следующий шаг:** итерация закрыта. Остатки — L252 (сопоставление пожеланий
маркерами, не семантикой), L255 (эвристика заголовков: двухколоночный PDF),
L256 (диапазон страниц только для PDF), L254 (один живой замер, а не серия).
Ширина покрытия картинками зависит от бесплатных источников и запросов модели:
на реальном материале 100 % (работа №5) и 75 % (вся методичка).

## Строгая фильтрация пожеланий, изображения и добор (2026-11-29)

**Задача:** owner-note «КРИТИЧЕСКИЙ БАГ ФИЛЬТРАЦИИ» — загрузил методичку и
просил в `<wishes>` карточки ТОЛЬКО по Работе №5; приложение сделало 44
карточки, из них лишь 7 по работе №5; картинки — у 15 из 45; вместо 50
сгенерировалось 44. Итерация «Строгая фильтрация и доработка V3», ШАГИ 1–5.
Решения — `docs/decisions/ADR-060-strict-wishes-scope.md`; диагностика —
`journal/strict-scope/diagnose.md`; итоги — `journal/strict-scope/verify.md`;
ограничения — L250–L254.

**Факты старта:** ветка `main`, `HEAD = 5505646` (фикс сохранения данных);
baseline — 3350 passed + 21 skipped, покрытие 90,9 %, `schemaVersion = 3`,
версия `1.0.5+6`.

**Причина (по фактическим данным владельца):** последний прогон
`generation_jobs` — `prompt_version = gen-ru-v9`, `status = partial`,
`cards_count = 45`, `chunk_count = 1`; таблицы v3 (`generation_runs`,
`knowledge_maps`) **пусты**, ключа `generation_path_mode` в `app.settings` нет →
`auto` = legacy (ADR-054). В колоде 44 карточки: 7 по работе №5, остальные —
работы №2/№3/№4, оформление отчёта, стенд; изображения — у 8 из 44. Причина —
не «лишние факты в KnowledgeMap», а **отсутствие детерминированного фильтра**:
пожелания уходили модели только текстом промпта; в пути v3 они в Understanding
не передавались вовсе.

**Сделано (TDD, коммиты red → green по шагам):**
- **ШАГ 1 — строгая фильтрация.** Домен `wishes_scope.dart` (`WishesScope`:
  работа/раздел по номеру, тема по префиксам слов; число без структурного слова
  не считается) и `restrictDocumentsToWishesScope` (страницы продолжения работы
  сохраняются, изображения вырезанных разделов не попадают в каталог). Одна
  точка применения — `scopeDocumentsForRun` внутри `buildRunPlan` (предпросмотр,
  конвейер, v3). Промпт понимания `gen-map-v2` (жёсткое правило
  «ОГРАНИЧЕНИЕ ПОЖЕЛАНИЯМИ», `<wishes>` во входе; v1 сохранён). v3 передаёт
  пожелания в `UnderstandingService.build(document, wishes:)`, включает их в
  ключ кэша карты и фильтрует единицы до Allocation
  (`filterKnowledgeMapByScope`; нулевая карта → `wishes_scope_not_found`).
  Названного раздела нет — `GenerationErrorCode.wishesScopeNotFound` (ARB
  `generationErrorWishesScopeNotFound`), план не строится, модель не зовётся,
  `generation_jobs = error`. В предпросмотре — строка «Учтено пожелание: …
  разделов K из N».
- **ШАГ 2 — изображения.** `gen-ru-v10` (v8 + блок изображений v10): «Правило 7»
  v9 объявлено устаревшим, техническим/физическим понятиям `image` обязательно,
  абстрактным — метафора или схема; `gen-ru-v9` сохранён. Таймауты поиска:
  провайдер 10 с, карточка 30 с, скачивание 10 с, бюджет операции 180 с.
  `gen-cards-v4` не менялся: v3 не разрешает изображения (L251) — правило было
  бы мёртвой инструкцией; отклонение зафиксировано в ADR-060 §4.
- **ШАГ 3 — добор.** `ReplenishPolicy.defaultMaxPasses` 3 → 5;
  `GenerationPipeline.maxTopUpRounds` 4 → 5 (проход без новых карточек
  по-прежнему останавливает добор; бюджеты запросов/токенов/времени сохранены).
- **ШАГ 4 — отчёт.** Вместо «обработано фрагментов — N» — «Создано N из M
  карточек. Причина: …» (`generationPreviewPartial` / `…Auto`); подсказка о
  повторе — только при неудавшихся фрагментах (`generationPreviewPartialRetry`).
- **ШАГ 5 — проверка на реальном файле.** `journal/.probe/lab_journal.docx`
  (настоящий DOCX: общие указания + работы №2–№5) → production-парсер
  `DocxParser` + `buildRunPlan`: «только по Работе №5» оставил **1 раздел из 6**
  и в запрос ушла только работа №5; «только про трансформаторы» — 1 из 6;
  «только по Работе №1» — план не построен (`wishesScopeNotFound`); без
  ограничения — 6 из 6. Логи — `journal/strict-scope/probe-*.txt`. Тот же
  сценарий закреплён тестом `wishes_scope_real_document_test` (4 теста).
- **Живой прогон (оплачен, 2 запуска):** `test/live/strict_scope_live_test.dart`
  — настоящий DOCX + `deepseek-flash` + `gen-ru-v10`, пожелание «только по
  Работе №5»: 10/10 и 5/10 карточек, **все про асинхронный двигатель**, ни одной
  по работам №2–№4 или оформлению отчёта; недобор количества — `exhausted_material`
  (L253), а не подмена темы. Лог — `journal/strict-scope/live-scope-run.txt`
  (без ключей и тел ответа).

**Чем проверено:** `flutter analyze --no-pub lib test tool` → **No issues
found!**; `dart format --set-exit-if-changed lib test tool` → **0 changed** (769
файлов); полный прогон — `journal/strict-scope/green-full.txt` (**3398 passed +
22 skipped, exit 0**, +48 к baseline; 22-й skipped — новый live-тест без
`CARDFLOW_LIVE_TESTS=1`); покрытие — **90,9 % (28106/30915)**,
порог 80 % (`journal/strict-scope/coverage.txt`); новые файлы: `wishes_scope`
85,9 %, `knowledge_map_scope` 100 %, `generation_plan_entry` 100 %,
`understanding_prompt` 100 %. Тесты итерации (+48 к baseline): домен
ограничения (17), проводка плана (5), промпт/сервис понимания (10), фасад v3 (2),
production-проводка с телом HTTP-запроса (3), настоящий DOCX (4), живой прогон
на модели (1, skip без разрешения), промпт v10 и таймауты (4), добор (3),
UI-баннеры и строка ограничения (3).

**Следующий шаг:** итерация закрыта. `gen-ru-v10` участвовал в живом прогоне
(строгая фильтрация, 2 оплаченных запуска), но **доля карточек с найденной
картинкой не измерялась** (L254); картинки в v3 не поддерживаются (L251), работа
внутри одного неразмеченного раздела не фильтруется (L250), матчер ограничения —
маркеры/префиксы, не семантика (L252).

## Фикс сохранения данных генерации (2026-11-29)

**Задача:** owner-note «КРИТИЧЕСКИЙ БАГ: при генерации карточек — „Не удалось
сохранить данные генерации: хранилище недоступно…“, генерация блокируется».
Решения — `docs/decisions/ADR-059-storage-degradation-journal-and-media.md`;
диагностика — `journal/storage-fix/diagnose.md`; итоги —
`journal/storage-fix/verify.md`; ограничения — L204 (обновлён), L207 (снят),
L248, L249.

**Факты старта:** ветка `main`, `HEAD = 5d14847`; baseline — 3336 passed +
21 skipped, покрытие 90,9 %, `schemaVersion = 3`, версия `1.0.4+5`; БД владельца
(`%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite`) — 14 колод,
392 карточки, 448 повторений, 163 медиа, `integrity_check = ok`; последняя
запись `generation_jobs` — **22.11.2026** (падающая попытка не оставила даже
строки `running`).

**Причина (факты, не гипотезы):** каталог проекта несёт Low-метку целостности с
наследованием (`S:AI(ML;OICI;NW;;;LW)`), поэтому
`build\windows\x64\runner\Release\cardflow.exe` тоже Low, и Windows запускает
процесс с токеном `S-1-16-4096` (проверено: `Start-Process` из Medium-шелла →
дочерний процесс Low; у владельца PID 26100 — Low). Low-процессу разрешено
**читать** `%APPDATA%`, но не писать: SQLite открывает БД read-only и падает на
первой записи — `GenerationPipeline.run` → `jobRepository.save(initialJob)` →
`attempt to write a readonly database` → `storageUnavailable` → строка ARB.
Зонд на той же машине: чтение 392 карточек — ок; `BEGIN IMMEDIATE` + `INSERT` —
`attempt to write a readonly database`; создание файла в `%APPDATA%` и `%TEMP%` —
`Permission denied` (errno 13 / WinError 5). Путь и drift-транзакции ни при чём;
fallback в `%TEMP%` для Low-процесса физически невозможен.

**Сделано (TDD, коммиты red → green по слоям):**
- **Журнал генерации — best-effort (ADR-059).** `GenerationPipeline` пишет
  `generation_jobs` только через `_saveJob`/`_jobById`: сбой хранилища не
  пробрасывается, флаг `_journalUnavailable` гасит дальнейшие попытки,
  `GenerationRunResult.journalUnavailable` сообщает UI. Сбой записи **карточек**
  остаётся фатальным. Реальная причина пишется в debug:
  `GenerationDiagnostics.storageFailure(action, error)` — с текстом
  `attempt to write a readonly database` (ADR-024: release — no-op).
- **Медиа — best-effort.** `DriftGenerationCardStore._writeImage` ловит сбой
  `MediaStore.writeMedia` (нет прав, занятый путь, отсутствующий store):
  карточка сохраняется без картинки, `GenerationImportResult.failedImages` считает
  потери, предпросмотр показывает число (ICU plural). Метаданные атрибуции и
  указатель `generation_jobs.result_deck_id` — не критичны.
- **Импорт говорит причину.** Сбой транзакции импорта → `GenerationException(
  storageUnavailable)` с реальным текстом в `details`; предпросмотр показывает
  `generationErrorStorageUnavailable` вместо общей строки.
- **Старт диагностирует read-only.** `isDatabaseReadOnly(File)` — проба реальной
  записи (`PRAGMA user_version` тем же значением; `BEGIN IMMEDIATE` не годится —
  read-only соединение падает только на записи). `OpenedDatabase.storageReadOnly`
  → `CardFlowApp(storageReadOnly:)` → снекбар `storageReadOnlyNotice` (12 с) с
  действием «запускайте вне каталога проекта». Старт не блокируется, данные не
  переносятся (ADR-005).
- **Версия:** `1.0.5+6`, `appVersion = '1.0.5'`.

**Чем проверено:** `analyze --no-pub lib test tool` → **No issues found!**;
`dart format --set-exit-if-changed` — 763 файла, форматирование применено;
полный прогон — `journal/storage-fix/green-full.txt` (**3350 passed + 21 skipped,
exit 0**, +14 к baseline); покрытие — 90,9 % (27841/30617,
`journal/storage-fix/coverage.txt`, порог 80 %). Новые/обновлённые тесты (17):
журнал недоступен (4 в `generation_pipeline_storage_test`), проба записи БД (3),
best-effort медиа (2) и обновлённый контракт «картинка без MediaStore»,
интеграция на **настоящей read-only БД** (3 — production-путь открытия, генерация
без журнала, импорт → `storageUnavailable`), уведомление старта (2),
сообщение журнала в экране генерации (1), причина импорта и число потерянных
иллюстраций (2). Красная фаза — `journal/storage-fix/red-phase.txt`
(assertion-level: `Expected: <карточки> Actual: GenerationException(storageUnavailable)`).

**Живая проверка Windows-релиза `1.0.5+6`** (`journal/storage-fix/verify.md` §5):
- **owner-сценарий** (`integration_test/storage_fix_live_windows_test.dart`,
  процесс Low из каталога проекта): `integrity=Low storageReadOnly=true`, в
  debug-логе реальная причина `attempt to write a readonly database`, генерация
  **не заблокирована** — 5 карточек, предпросмотр открылся; импорт →
  `storageErrorUnavailable`, журнал не вырос. Снимок старта —
  `screens/10_readonly_notice_low.png`: рабочий экран колод + уведомление
  `storageReadOnlyNotice`.
- **записываемое хранилище** (копия БД владельца во временном каталоге, Medium):
  генерация 5 карточек, `generation_jobs = done / cards_count=5`, в БД 397
  карточек (+5) — журнал и карточки сохранены.
- Артефакт: `cardflow.exe` `FileVersion 1.0.5+6`; ZIP
  `build/release-1.0.5/cardflow-1.0.5-windows.zip` (22 806 514 Б, SHA-256
  `BBB651C7…E04`), копия — `Downloads\cardflow-1.0.5-windows.zip`; распакованный
  exe без Low-метки (Medium) — запись доступна.
- Данные владельца восстановлены байт-в-байт (`3005876E…9C0CE`,
  `integrity_check = ok`, 14/392/448/163/28).

**CI:** код итерации — run
[`46197929249`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46197929249)
(`29ad569`), **9/9 job success**; живая проверка и журнал — run
[`46200058888`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46200058888)
(`ad534d7`), **9/9 job success**.

**Следующий шаг:** итерация закрыта. Владельцу — релиз
`Downloads\cardflow-1.0.5-windows.zip` (запуск вне каталога проекта, L244). Владельцу: ZIP распаковывать и запускать
**вне каталога проекта** (иначе процесс Low и запись в `%APPDATA%` запрещена —
L244). Если запускать из проекта — приложение больше не «ломается» на
генерации, но карточки сохранить не даст (L204/L249).

## Фикс BottomSheet и экран «Архив» (2026-11-28)

**Задача:** owner-note — приложение стабильно, но (1) в меню выбора режима сверху
висит уродливая серая полоска (drag handle), (2) колоды архивируются, а архива не
видно: нужен раздел «Архив» в боковой панели и мобильном меню с восстановлением
и удалением навсегда. Решения — `docs/decisions/ADR-058-archive-screen-and-compact-sheet-handle.md`;
итоги — `journal/archive-iteration/verify.md`; ограничения — L246, L247.

**Факты старта:** ветка `main`, `HEAD = af581c0`; baseline — 3322 passed + 21
skipped, покрытие 90,9 %, `schemaVersion = 3`, версия `1.0.3+4`. БД владельца:
14 колод, **1 архивная** («Тест карточек с картинками», `archived_at =
1795097591343`), 392 карточки, 448 повторений, 163 медиа, `integrity_check = ok`.

**Причина полоски (по исходнику Flutter 3.47.9):** `showAppDetentSheet` не
задавал `showDragHandle`, тема ставила `true`; Material рисовал свою ручку и
**48 px полосу** над содержимым, а внутри лист рисовал **вторую** ручку 32×4 px.
Отсюда серая полоса и заголовок через 48 px.

**Сделано (TDD, коммиты red → green на каждый шаг):**
- **Ручка листа.** `AppSheetHandle` (24×3 px, 20 % непрозрачности, 6 px сверху) —
  одна на все листы; `showAppSheet`/`showAppDetentSheet` с
  `showDragHandle: false`; тема тоже `false`; меню «+ Провайдер» переведено с
  «сырого» `showModalBottomSheet` на `showAppSheet`. Свайп вниз сохранён;
  заголовок не перекрыт (геометрия в `app_sheet_test`).
- **Экран «Архив».** `lib/ui/decks/archive_screen.dart`: `AppBar` с выходом,
  `AppPageScaffold`, состояния loading/error/empty/data; список только
  `archived_at != null` через существующий `watchSummaries(includeArchived: true)`
  (`archivedDeckSummariesProvider`, сортировка по времени архивации). Схема БД,
  `DeckQuery`, репозиторий не менялись.
- **Общая карточка.** `_DeckTile` вынесена в `AppDeckCardTile`
  (`lib/ui/decks/deck_card_tile.dart`, + `AppDeckMonogram`, `deckGridColumns`);
  архивная карточка — чип «В архиве», «Архивирована {дата}», кнопка
  «Восстановить» (`unarchiveDeck`), без «Учить». Меню (`⋮` и тап по карточке):
  «Восстановить» и «Удалить навсегда» (общий диалог подтверждения).
- **Навигация и ARB.** Пункт «Архив» — в боковой панели, `Drawer` и рейке
  640–1024 px; маршрут верхнего уровня `/archive`; 14 новых строк ARB, ICU
  plural для счётчика.
- **Выравнивание сетки.** `Wrap` внутри `AppContentWidth` сжимался и
  центрировался — единственная карточка архива стояла в центре; сетка получила
  явную ширину (оба экрана), тест сверяет левый край карточки и заголовка.
  Порог переноса подвала карточки масштабируется с кеглем (на 390 px при 150 %
  «Восстановить» давала overflow 9,2 px).
- **Версия:** `1.0.4+5`, `appVersion = '1.0.4'`.

**Чем проверено:** `analyze --no-pub lib test tool` → **No issues found!**;
`dart format --set-exit-if-changed lib test tool` → **0 changed** (758 файлов);
полный прогон — `green-full.txt` (**3336 passed + 21 skipped, exit 0**, +14 к
baseline); покрытие — 90,9 % (27770/30544, `coverage-final.txt`, порог 80 %);
первый полный прогон падал только на контракте маршрутизатора (17 → 18 путей) —
тест обновлён. Новые тесты: ручка листа (одна, у кромки, заголовок рядом),
экран архива (маршрут, только архивные, общая карточка, меню, восстановление
кнопкой и меню, удаление с отменой/подтверждением, loading/error/empty,
порядок, узкий экран 150 %, выравнивание), пункт «Архив» в панели и `Drawer`,
18 маршрутов.

**Живая проверка Windows-релиза `1.0.4+5`:** сборка
`build\windows\x64\runner\Release\cardflow.exe` (`FileVersion 1.0.4+5`), пакет —
`build/release-1.0.4/cardflow-1.0.4-windows.zip` (22 802 620 Б), копия —
`Downloads\cardflow-1.0.4-windows.zip`; запуск из `C:\Temp\cardflow-verify-1.0.4`
(вне проекта, L244), клиент 1920×1080 при DPI 144 (150 %). На скриншотах
`journal/archive-iteration/screens/`: лист режимов с **одной** компактной ручкой
без серой полосы; «Архив колод» с архивной колодой; меню «Восстановить/Удалить
навсегда»; после восстановления — «0 колод в архиве» и снекбар; в «Колодах» —
14 колод и 392 карточки, поиск находит восстановленную. Данные владельца
восстановлены из бэкапа байт-в-байт (`cardflow.sqlite` SHA-256
`3005876E…9C0CE`, 14 колод, архивная колода на месте, 392/448/163,
`integrity_check = ok`).

**Следующий шаг:** итерация запушена — код `d0b4e9a`, CI run
[`46185423178`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46185423178) —
**9/9 job success** (format + analyze, тесты на 3 ОС, сборки Linux/macOS/Windows/
Android/iOS). Док-коммит `9399222` дал run 115 **8/9**: упала только сборка
Android (~2 мин, код идентичен прогону 114, где она зелёная) — инфраструктурный
сбой раннера; повтор `533221d` → run
[`46189882933`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46189882933)
— **9/9 job success**, Android собрался. Владельцу передан релиз `1.0.4+5`
(`Downloads\cardflow-1.0.4-windows.zip`), запускать **вне каталога проекта**.
Открытые ограничения — L246 (архивную колоду нельзя открыть/просмотреть её
карточки), L247 (в архиве нет поиска/фильтров/пагинации).

## Починка БД и миграции: устойчивый старт и восстановление (2026-11-28)

**Задача:** owner-note «КРИТИЧЕСКИЙ БАГ» — Windows-релиз `1.0.2+3` показывает
экран «Не удалось открыть базу данных. Перезапустите приложение», приложение
неработоспособно. Диагностика, исправление, тесты, проверка на Windows.
Решения — `docs/decisions/ADR-057-database-recovery-and-best-effort-backup.md`;
диагностика — `journal/db-recovery/diagnose.md`; итоги —
`journal/db-recovery/verify.md`; ограничения — L244, L245.

**Факты старта:** ветка `main`, `HEAD = a5f3986` (док среза 18); baseline —
3310 passed + 21 skipped, покрытие 90,9 %, `schemaVersion = 3`, релиз `1.0.2+3`;
БД владельца — схема **v1** (14 колод, 392 карточки, 448 повторений,
163 медиа), `integrity_check = ok`, mtime 25.11 — приложение в неё не писало.

**Причина (факты, не гипотезы):**
- миграция 1 → 2 → 3 **исправна**: копия БД владельца, открытая production-путём,
  доходит до v3 с сохранением всех данных и `.bak`; баг не в `onUpgrade`,
  не в снимках схемы и не в `PRAGMA foreign_keys`;
- падал `backupBeforeMigration`: `file.copy` → `cardflow.sqlite.bak` бросал
  `PathAccessException` (OS Error 5, «Отказано в доступе»), и это исключение
  выходило из `openAppDatabase` в общий `catch` `main()` → экран ошибки;
- отказ в доступе даёт **среда**, а не приложение: процессы, чей exe лежит в
  каталоге проекта, стартуют с Low-integrity токеном (`S-1-16-4096`), а
  mandatory integrity control запрещает Low-процессу создавать/менять файлы в
  `%APPDATA%`/`%TEMP%`. Проверено: та же сборка из `C:\Temp` стартует Medium
  (`S-1-16-8192`), открывает БД и мигрирует её; `notepad.exe`, скопированный в
  каталог проекта, тоже Low; запуск из `WmiPrvSE.exe` (вне дерева агента) — тоже
  Low. Владелец запускал exe из `build\windows\...\Release`, т. е. из проекта.

**Сделано (TDD, красная фаза assertion-level — `SqliteException(26)` и
`PathExistsException`):**
- **Бэкап — best-effort.** `backupBeforeMigration` ловит сбои и возвращает
  `bool`: нет прав/занятый путь `.bak`/нет места больше не блокируют старт.
- **Eager-миграции.** `_openMigrated` прогоняет `beforeOpen`/`onUpgrade` до
  возврата из `openAppDatabase`: сбой файла — ошибка старта, а не позднее
  исключение в UI.
- **Аварийное восстановление.** `openAppDatabaseWithRecovery` при сбое ставит
  диагноз прямой пробой файла `sqlite3` (чтение `user_version` + пробная запись
  того же значения; проба — только в пути сбоя). `SQLITE_NOTADB` (26)/
  `SQLITE_CORRUPT` (11) → файл с `-journal`/`-wal`/`-shm` переименовывается в
  `cardflow.sqlite.corrupted_<yyyyMMdd_HHmmss>`, создаётся новая БД. Понижение
  версии/занятый файл — по-прежнему fail-fast (ADR-005 §5), файл не трогается.
- **Диагноз в UI.** `StartupErrorApp(accessDenied:)` показывает подсказку
  `databaseOpenAccessHint` («проверьте права на папку данных»); после
  восстановления `CardFlowApp(recoveredDatabaseFileName:)` показывает SnackBar
  `databaseRecoveredNotice`. В release в лог — только тип сбоя, в debug — текст
  и стек.
- **Версия:** `1.0.3+4`, `appVersion = '1.0.3'` (patch-релиз с критическим
  исправлением).

**Чем проверено:** `analyze --no-pub lib test tool` → **No issues found!**;
`dart format --set-exit-if-changed lib test tool` → **0 changed** (755 файлов);
полный прогон — `journal/db-recovery/green-full-final.txt` (**3322 passed +
21 skipped, exit 0**, +12 к baseline); покрытие — 90,9 % (27613/30386,
`journal/db-recovery/coverage-final.txt`, порог 80 %). Новые тесты: мусорный
файл → `.corrupted_*` + пустая БД; занятый `.bak` → БД открывается; БД **v1
полной схемы SPEC A5** на файле → v3 с данными, `.bak`, `foreign_keys = 1`,
таблицами v2/v3 и колонками Dedup; повторное восстановление не перетирает
копии; downgrade — fail-fast без переименования; классификация ошибок; экран
ошибки с подсказкой и без; уведомление о восстановлении.

**Проверка на Windows:** билд `1.0.3+4` → `build\windows\x64\runner\Release\cardflow.exe`
(`FileVersion 1.0.3+4`), пакет — `build/release-1.0.3/cardflow-1.0.3-windows.zip`
(22 799 164 Б), копия для владельца — `Downloads\cardflow-1.0.3-windows.zip`.
Холодный старт (каталог данных отложен): создана БД 147 456 Б, `user_version = 3`,
окно «Мои колоды»; старт с БД владельца (811 008 Б): «13 колод в работе», 377
карточек, `.bak` версии 1 рядом, `integrity_check = ok`; мусорный
`cardflow.sqlite` → приложение запускается, файл отложен как
`.corrupted_20261128_213018`, создана новая БД, показано уведомление, исходная БД
возвращена целой (14/392/448/163); исходный сценарий (БД v1 + запуск из каталога
проекта, Low) → экран ошибки **с подсказкой о правах**, файл не изменён.
Скриншоты — `journal/db-recovery/screens/`, подробности — `verify.md` §5.
Push `a5f3986..4e67b37` → CI run `https://github.com/piotrcheban-pixel/cardflow/actions/runs/46176470373` (`4e67b37`) — **9/9 job success**.

**Следующий шаг:** владельцу передан релиз `1.0.3+4`; запускать его нужно
**вне каталога проекта** (ZIP → `Downloads\cardflow-1.0.3`), иначе песочница
агента (L244) не даёт писать в `%APPDATA%`. Остаются L245 (восстановление
повреждённой страницы данных не автоматическое) и продуктовые работы L242,
L243 из среза 18.

## Генерация v3 — срез 18: промпт gen-cards-v4, квота и разные углы (2026-11-28)

**Срез:** owner-note «ФИНАЛ ТЕМЫ ГЕНЕРАЦИИ» + TASK «Срез 18. Промпт
gen-cards-v4 (Жесткая квота + Разные углы)». Решения —
`docs/decisions/ADR-056-cards-prompt-v4-quota-angles.md`; толкования —
`journal/QUESTIONS.md` Q31; отчёт — `journal/generation-v3/verify-s18.md`;
ограничения — L240 (снят), L242, L243.

**Факты старта:** ветка `main`, `HEAD = 48e21a6` (срез 17B); baseline — 3302
passed + 21 skipped, покрытие 90,9 %, `cardsPromptVersion = 'gen-cards-v3'`,
`gen-cards-v3` заморожен ADR-053/054/055.

**Сделано:**

- **`gen-cards-v4` — дефолт.** Текст (`cardsSystemPromptGenCardsV4`) содержит
  четыре жёстких правила: ровно `<budget cards>` карточек (строгая квота); при
  нехватке фактов — разные углы (определение → применение → cloze), а не
  обрезка; категорический запрет двух карточек с одинаковым `front`; для
  `card_type 'cloze'` обязательна разметка `{{c1::пропуск}}`, иначе `'basic'`.
  `cardsPromptVersion = 'gen-cards-v4'`, `cardsSystemPrompt` — v4; порт
  `AdapterCardsBatchPort` шлёт дефолтный промпт. `gen-cards-v3` **не удалён**:
  текст, `docs/prompts/gen-cards-v3.txt` и байтовая сверка на месте.
- **Версия v4 — в журнале и отчёте:** `generation_jobs.prompt_version` и
  `GenerationReport.promptVersions` берут `cardsPromptVersion`; старые записи
  `gen-cards-v3` читаются как строки.
- **L240 закрыт в домене.** `clozeQuestionText` (`cloze_markup.dart`) заменяет
  пропуск на `[…]`; `tool/blind_sample_s17b.dart` использует её вместо
  приватной копии; `cloze_markup_test` +4.
- **Границы (Q31, ADR-056):** квота действует в пределах бюджета
  `AllocationPlan`; заказ сверх различимой ёмкости материала остаётся
  `materialLimited` (L242). Аллокация, схема, валидатор, пороги и метрики не
  менялись. v4 не измерен живым прогоном — бюджета на замер TASK не даёт (L243).
  `auto` по-прежнему = legacy: v4 — промпт пути v3, а не основание переключать
  путь по умолчанию.
- **Версия приложения:** `1.0.2+3` (patch-релиз), `appVersion` = `1.0.2`.

**Чем проверено:** `analyze --no-pub lib test tool` → **No issues found!**
(`analyze-s18.txt`); `dart format --set-exit-if-changed lib test tool` →
**0 changed** (754 файла); полный прогон —
`green-s18-full.txt` (**3310 passed + 21 skipped, exit 0**), покрытие — 90,9 %
(27544/30314, `coverage-s18.txt`); красная фаза — `red-s18.txt` (**44 passed /
11 failed**, assertion-level), целевая — `green-s18-targeted.txt` (**55
passed**). Push `9f1693b..4493209` → CI run
[`46166046368`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46166046368)
(`4493209`) — **9/9 job success** (24:19), artifact
`cardflow-android-release-apk` 50 758 357 Б. Релизный билд `1.0.2+3`:
Windows EXE `build\windows\x64\runner\Release\cardflow.exe` (91 648 Б,
`FileVersion 1.0.2+3`), Android APK `build\app\outputs\flutter-apk\app-release.apk`
(107 668 650 Б, `versionName 1.0.2`, `versionCode 3`); упаковка —
`build/release-s18/cardflow-1.0.2-{android.apk,windows.zip}`. Подробности —
`journal/generation-v3/verify-s18.md` §4.

**Следующий шаг:** тема генерации закрыта. Продуктовые (не генерационные)
работы — L242 (квота-first аллокация), L243 (живой замер v4), L241 (выборка S19
на разных материалах). Владельцу передан релизный билд 1.0.2+3; больше срезов
про генерацию не планируется.

## Генерация v3 — срез 17B: контекст «уже создано» и один замер гипотезы (2026-11-28)

**Срез:** `TASK.txt` «СРЕЗ 17B. Контекст „уже создано“ в v3, затем один замер».
Решения — `docs/decisions/ADR-055-run-context-already-created.md`; толкования —
`journal/QUESTIONS.md` Q30; отчёт — `journal/generation-v3/verify-s17b.md`;
числа — `journal/generation-v3/matrix-s17b.md`; замер —
`journal/generation-v3/live-s17b/`; слепая выборка —
`journal/generation-v3/blind-sample-17b.md` + `blind-key-17b.json`.

**Факты старта:** ветка `main`, `HEAD = ed5f051` (срез 17); baseline — 3295
passed + 20 skipped, покрытие 90,9 %, режим пути `auto` (= legacy).

**Сделано (часть 1 и инструменты частей 2–3):**
- **Диагноз (до платных прогонов).** В запрос v3 попадало только принятое
  **своего** батча (`<already_accepted>`); принятое других партий и занятые
  `unit_id` **не попадали** — у прежнего пути `<already_created>` был с среза 13
  (`_digestOf`). Красная фаза `red-s17b.txt`: `Expected: contains
  '<already_created>'`, `Actual: '<units>…<budget…'`.
- **Контекст «уже создано».** `RunCardContext`
  (`lib/domain/generation/run_card_context.dart`): утверждения принятых единиц (не
  полные карточки) + занятые `unit_id`; в запросе — блок `<already_created>` с
  `<taken units="…"/>` и `<statement unit_id="…">`. Движок пополняет контекст по
  завершении партии, добор пересобирает его перед каждым запросом.
  **Формулировка `gen-cards-v3` не менялась** (байтовая сверка зелёная).
- **Предел — по числу, а не по байтам:** 20 утверждений, 40 `unit_id`,
  160 символов на утверждение; приоритет — разделы текущей партии; усечение
  делает сборщик сообщения, поэтому обойти предел нельзя.
- **Тесты:** `run_context_test` (6: шестой запрос несёт утверждения пяти
  принятых, нет `front`/`back`, два угла — одно утверждение, payload для 200
  единиц равен payload для 50, обрезка длинного, приоритет разделов),
  `replenish_stage_test` (+1: добор видит «уже создано»), `cards_prompt_test`
  (промпт не тронут), `generation_v3_facade_flow_test` зелёный.

**Замер (часть 2) — критерий не выполнен, факт зафиксирован числами.**
`test/live/generation_matrix_s17b_live_test.dart`: 2/2 ячейки `ran`, 06:17,
38 HTTP, **0,142368 USD** из 0,30 (`live-s17b/run.json`). Против оплаченной
`textbook-v3-150` (без контекста): `dupRate` 24,4 % → 39,1 % (+14,6 п.п.),
`unique` 45 → 64 (+19), `cleanRate` 93,3 % → 100,0 %, запросов на 10 уникальных
0,44 → 0,31. Контекст **дошёл** до платного запроса: в живом прогоне 1 из 3
карточных запросов нёс `<already_created>` с 20 утверждениями (`request_shapes`).
Причина нулевого эффекта структурная: на `deepseek-flash` (`maxOutputTokens
= 384 000`) заказ умещается в **один** запрос генерации — дубли рождаются внутри
ответа, где контекста нет по построению (L239); карта Understanding у двух ячеек
разная (33 → 41 единица, ёмкость 56 → 73), поэтому разница не атрибутируется
правке (L238).
- **Вердикт:** критерий §0 `verify-s17b.md` не выполнен → дубли уходят в промпт
  `gen-cards-v3` (S18). Правка остаётся в коде (паритет информации с legacy,
  покрыта тестами, не меняет план/пороги), но выигрышем не объявлена; `auto`
  по-прежнему = legacy, критерий пути не пересчитывался.

**Слепая выборка (часть 3) — измерена.** `tool/blind_sample_s17b.dart` →
**60 карточек (30 v3 + 30 legacy)** с текстами, порядок seed-ом 17, ключ
`blind-key-17b.json` отдельно. Владелец размечен **60 из 60**; ключ открыт после
разметки, `tool/blind_score_s17b.dart` → `blind-score-17b.md`:

- **доля годных v3 76,7 %** (23/30, спорных 2, негодных 5), **legacy 80,0 %**
  (24/30, спорных 3, негодных 3) → условие S17 п. 12 «v3 не ниже legacy»
  **не подтверждено** (одна карточка, 3,3 п.п. — в пределах шума);
- **автометрика не совпадает:** `cleanRate` = 100 % у обоих путей (величина
  насыщена — дубли откладываются до принятия), завышение 23,3 / 20,0 п.п.;
  `dupRate` (39,1 % / 3,2 %) считает отложенных кандидатов, в выборку они не
  попадают — прямой сверки с отметками «повтор» нет;
- оговорки разметки: 3 «негодных» v3 — cloze с сырым `{{c1::…}}` в файле
  (L240; сборщик исправлен — `[…]` и защита от перезаписи), часть «повторов»
  межпутевая (L241).

**Чем проверено:** гейты среза — `.fvm\versions\3.47.9\bin\flutter.bat analyze
--no-pub lib test tool` → **No issues found!**; `dart format --set-exit-if-changed
lib test tool` → **0 changed** (754 файла); полный прогон — `green-s17b-full.txt`
(3302 passed + 21 skipped); покрытие — `coverage-s17b.txt` (90,9 %, порог 80 %);
целевые тесты — `green-s17b-targeted.txt`; живой замер —
`journal/generation-v3/live-s17b-live.log`; инструменты —
`recompute-s17b-tool.log`, `blind-sample-s17b-tool.log`,
`blind-score-s17b-tool.log` (доля годных), `blind-sample-guard-s17b.log` (защита
от перезаписи, `exit 3`), `blind-sample-probe.log` (маскировка cloze на копии).

**Ограничения:** L238 (замер не изолирует правку — карта Understanding разная),
L239 (один запрос генерации на профиле `deepseek-flash` — контекст между партиями
не проверяется), L240 (сырой cloze в первой выборке), L241 (межпутевые
«повторы»); L237 **снят** — выборка измерена.

---

## Генерация v3 — срез 17: заморозка метрики, сопоставимый объём, правило пути, слепая выборка (2026-11-28)

**Срез:** `TASK.txt` «Срез 17. Слепая человеческая выборка, сопоставимая метрика,
правило выбора пути». Решения — `docs/decisions/ADR-054-metric-freeze-path-rule-blind-sample.md`;
толкования — `journal/QUESTIONS.md` Q29; отчёт — `journal/generation-v3/verify-s17.md`;
числа — пересчёт `journal/generation-v3/matrix-s17.md` (существующие
`live-s16/cells/*.json`, новых платных прогонов **0**); слепая выборка —
`journal/generation-v3/blind-sample-17.md` + `blind-key-17.json` (`not_measured`).

**Факты старта:** ветка `main`, `HEAD = ade25b33` (срез 16), дерево чистое;
baseline — 3276 passed + 20 skipped, покрытие 90,9 %, схема БД v3, флаг
`generationPipelineV3` выключен (S16).

**Сделано (части 0, 2, 3 + инструмент части 1):**
- **Метрика заморожена (часть 0).** Четыре независимые величины в
  `OutcomeCounts`: `cleanRate = clean/unique` (качество сохранённого),
  `dupRate = duplicates/unique`, `blockRate = blocked/attempted`,
  `acceptanceRate = accepted/attempted`. `GenerationReport.cleanRate`/
  `duplicateRate` делегируют им — в живом коде одно определение. DoD-тест
  «дубль не двигает cleanRate» падал в красной фазе assertion-level
  (`Expected: <0.4> Actual: <0.307…>`).
- **Сопоставимый объём.** `path_rule.dart`: `absoluteClean` сравнивается только
  при отношении принятых ≥ 0,8, иначе `volume_mismatch`. Пересчёт 12 ячеек:
  4 пары сопоставимы, v3 не ниже legacy по чистым на 0 из 4.
- **N* данные не дают.** v3 не выигрывает ни на 10, ни на 33 единицах
  (учебный текст: `dupRate` 35,9 % против 1,2 %, `absoluteClean` ниже) →
  `kGenerationPathV3MinUnits = null`, `derivePathThreshold` → `noCrossover`,
  авто = legacy с пометкой «на границе выбор не определён данными».
- **Путь — функция от материала (п. 11).** `GenerationPathMode {auto, v3,
  legacy}` в `app_settings` (`generation_path_mode`; старый
  `generation_pipeline_v3` читается как v3/legacy), `selectGenerationPath`,
  `generationPathDecisionProvider`/`generationUsesV3Provider`, настройка —
  три чипа в «Провайдерах» (ARB, без литералов). Ручное переопределение
  работает; значение по умолчанию — `auto`.
- **Слепая выборка: инструмент готов, измерение `not_measured`.** В сохранённых
  ячейках нет текстов карточек (стенд до среза 17 писал только метрики), а
  TASK запрещает новые платные прогоны → `blind-sample-17.md` и
  `blind-key-17.json` записаны со статусом `not_measured` и причиной;
  выдуманных карточек нет. `S12Bench` с среза 17 пишет ключ `cards`
  (`BenchSavedCard.fromGeneratedCard`), `buildBlindSample` собирает 30+30 с
  seed-перемешиванием и отдельным ключом, `tool/blind_sample_s17.dart` пишет
  оба файла — следующий замер даёт выборку без ручной работы.
- **Legacy `dupRate` офлайн** — `not_measured` по той же причине (TASK часть 0,
  п. 2 разрешает пометку); числа не додумывались.
- **ADR-054**, Q29, L235–L237, `verify-s17.md`, `matrix-s17.md`.

**Чем проверено:** `.fvm\versions\3.47.9\bin\flutter.bat analyze --no-pub lib
test tool` → **No issues found!**; `dart format --set-exit-if-changed lib test
tool` → **0 changed** (747 файлов); `flutter test --no-pub --coverage
--exclude-tags golden` → **3295 passed + 20 skipped, exit 0**
(`green-s17-full.txt`), покрытие рукописного кода **90,9 % (27463/30218)** при
пороге 80 % (`coverage-s17.txt`); guards зелёные в полном прогоне. Красная
фаза — `red-s17.txt` (assertion-level для метрики, compile-level для новых
API-модулей). Инструменты: `tool/recompute_matrix_s17.dart` → `matrix-s17.md`
(12 ячеек, 0 запросов), `tool/blind_sample_s17.dart` → `blind-sample-17.md` +
`blind-key-17.json` (`not_measured`).

**Вердикт (часть 3):** правило п. 10 **не включено по умолчанию** — N* данные
не дают, а доля годных из слепой выборки не измерена; v3 остаётся ручным
режимом, legacy — путь авто. Разница, видимая числами (дубли v3 до 51,1 %),
уходит задачей на промпт S18, без нового замера.

**Ограничения (осознанные):** L235 (N* не определён: два материала, один
провайдер), L236 (объём материала до Understanding неизвестен — при появлении
N* его передаёт вызывающий слой), L237 (слепая выборка `not_measured`);
`blockRate` у legacy — отброшенные проверкой, у v3 — жёсткие блокировки (L234
не снят). Промпты не менялись, схема БД не менялась (v3), legacy не удалён.

---

## Генерация v3 — срез 16: дубль не закрывает слот, углы по богатству, честный dupRate (2026-11-28)

**Срез:** `TASK.txt` «Срез 16. Углы по богатству единицы, дубль не закрывает
слот, симметричная метрика». Толкования — `journal/QUESTIONS.md` Q28; решения —
`docs/decisions/ADR-053-generation-dedup-slot-and-outcome-metrics.md`; отчёт —
`journal/generation-v3/verify-s16.md`; числа — пересчёт
`journal/generation-v3/live-s16/matrix-s16.md` из пер-ячеечных `cells/*.json`.

**Факты старта:** ветка `main`, `HEAD = ade25b33` (коммит кода среза 16, дерево
чистое); baseline — 3255 passed + 19 skipped, покрытие 90,9 %, схема БД v3,
флаг `generationPipelineV3` выключен (S15).

**Сделано (части 1–4):**
- **Dedup до принятия.** `CandidateDeduper`/`CascadeDeduper` (каскад S13, новых
  правил нет) спрашивается в `CardsBatchEngine` и `ReplenishStage` **до**
  закрытия слота: дубль откладывается, не идёт в `CardSink`/журнал и не
  закрывает слот. Пост-хунтовый этап `_dedup` фасада удалён; пометки
  `possibleDuplicate` в принятом больше не появляются.
- **Повтор с другим углом, две коллизии → duplicate.** `retryAngles` +
  alias «слот запроса → слот заказа», `maxAttemptsPerSlot = 2` распространён на
  дубли; вторая коллизия закрывает слот `ReplenishStopReason.duplicates`,
  `shortfallReasons` считает незакрытые слоты, а не отложенные карточки.
- **Ёмкость по богатству.** `unitCapacity` = 1 + salience ≥ 0,8 + ≥ 3
  утверждений/клауз + вид formula/procedure (потолок 4); `allocationCapacity`
  и `materialCapacity` — той же функцией. Короткий факт получает 1–2 карточки.
- **Метрика попыток.** `OutcomeCounts` из одного `GenerationReport` на оба пути:
  `attempted/accepted/unique/clean`, `cleanRate=clean/attempted`,
  `dupRate=duplicates/attempted`, `blockRate`; JSON стенда пополнился. Legacy
  отдаёт в `duplicates` то, что удаляет `_acceptCard` (поведение то же).
- **Перемер 12 решающих ячеек** (`ade25b33`, дерево чистое): **12/12 ran**, 0
  `not_run`/`failed`, расход **0,347353 USD** из 1,00, 40 логических / 113 HTTP
  запросов, 16:00. Все ячейки — `partial` (заказ больше ёмкости материала).
- **Критерий флага НЕ выполнен на 6 из 6:** `dupRate(v3)` 0–33,8 % против
  legacy 0–3,4 % (метрики путей несимметричны: legacy считает только точные
  удалённые дубли, v3 — все смысловые отложенные), `absoluteClean` ниже legacy
  на статье (13/13/12 против 17/16/16) из-за ёмкости, `cleanRate` 66,2–100 %
  (< 95 % на трёх ячейках учебного текста). **Флаг остаётся выключенным**;
  расхождения — S17 (verify-s16 §5).

**Чем проверено:** `flutter analyze --no-pub lib test tool` → **No issues
found!**; `dart format --set-exit-if-changed lib test tool` → **0 changed**
(739 файлов); `flutter test --no-pub --coverage --exclude-tags golden` →
**3276 passed + 20 skipped, exit 0** (`green-s16-full.txt`), покрытие
рукописного кода **90,9 % (27318/30059)** при пороге 80 % (`coverage-s16.txt`); guards зелёные в полном
прогоне. Замер: `live-s16/run.json` (`spentUsd: 0.347353`, `code_dirty: false`);
пересчёт — `tool/recompute_matrix_s16.dart` → `live-s16/matrix-s16.md`.

**Ограничения (осознанные):** ёмкость — эвристика по salience/клаузам/виду
(L233); у legacy нет отдельного `blocked` (L234); живые числа — только
`deepseek/deepseek-flash` (L222); `matchedSubset` — по разделам (L232). Legacy не
удалён и по поведению не менялся; промпты `gen-cards-v3`/`gen-map-v1` не
менялись; схема БД не менялась (v3).

---

## Генерация v3 — срез 15: пер-юнитные данные, честный перемер, флаг выключен (2026-11-28)

**Срез:** `TASK.txt` «Срез 15. Пер-юнитные данные, честный перемер,
окончательное решение по флагу». Толкования — `journal/QUESTIONS.md` Q27;
отчёт — `journal/generation-v3/verify-s15.md`; числа — пересчёт
`journal/generation-v3/live-s15/matrix-s15.md` из пер-ячеечных `cells/*.json`.

**Факты старта:** ветка `main`, `HEAD = 5dc3cb11` (коммит стенда S15), дерево
чистое; baseline — 3244 passed + 18 skipped, покрытие 90,9 %, схема БД v3, флаг
`generationPipelineV3` включён по умолчанию (S14).

**Сделано (TDD):**
- **Флаг снова выключен по умолчанию (часть 0).** Критерий S14 был выведен из
  агрегата `coverage`, а не измерен пер-юнитными данными (L230); смена дефолта
  закреплена тестом (`red-s15.txt`: `Expected: false, Actual: <true>`),
  ADR-052 снова согласован с кодом.
- **Пер-юнитные данные (L230).** `UnitCoverage` несёт `sectionId`, `produced`,
  `clean`, `warningCodes`; `GenerationReport.fromReplenish` считает их по
  фактическим карточкам (принятые + заблокированные гейтом с `unit_id`), фасад
  передаёт `blockedCards`. `metrics.unit_coverage` — в `matrix.jsonl`; у
  legacy-раздела те же числа распределяются по разделам партии равномерно
  (модель не сообщает раздел карточки) — это L231, а не догадка.
- **`code_version` в каждой строке матрицы** (`git rev-parse --short=8 HEAD`,
  `+dirty` у изменённого дерева). Строки без него — `legacy-schema` и в
  сравнение не идут; пересчёт — из `cells/<cellId>.json`, без новых запросов.
- **Сопоставимая база из данных.** `MatchedUnitBase.of` — пересечение по общему
  ключу (раздел материала, иначе id единицы), «топ-80 по salience» — из
  фактической значимости единиц; `flagCriterion` учитывает порог
  `kMinMatchedUnits = 10` (меньше — ячейка нерешающая). Пространства id единиц
  у путей разные (`ku:…#N` против `s1`), поэтому база строится по разделу, а
  «единицы» — единицы карты v3 внутри них (Q27).
- **Честный перемер 12 решающих ячеек** (2 материала × 80/150/300 × 2 пути) на
  `code_version 5dc3cb11`: **12/12 ran**, 0 `not_run`, расход **0,431622 USD**
  из потолка 1,00, 38 логических / 107 HTTP запросов, 14:37. Все ячейки —
  `partial` (заказ больше материала/ёмкости), ни одна не подменена `done`.
- **Критерий флага: не выполнен на 6 из 6 решающих пар → флаг выключен.**
  `cleanRate_matched(v3)` 30,0–46,6 % при пороге 95 %; `absoluteClean`
  провален в 2 ячейках (учебный 80: 25 против 79; статья 300: 12 против 17).
  Причина — пометка `possible_duplicate` этапа Dedup (S13) входит в «грязные»
  карточки: 23–96 помеченных на ячейку, у legacy смысловых пометок нет.
  Расхождения уходят в S16 (промпт/углы или решение о том, что
  `possible_duplicate` не должен входить в критерий — это отдельное решение
  владельца, а не правка среза).

**Чем проверено:** `flutter analyze --no-pub lib test tool` → **No issues
found!**; `dart format --set-exit-if-changed lib test tool` → **0 changed**
(733 файла, 10 отформатированы до гейта); `flutter test --no-pub --coverage
--exclude-tags golden` → **3255 passed + 19 skipped, exit 0** (+11 к baseline;
19-й skipped — новый live-стенд S15 без `CARDFLOW_LIVE_TESTS=1`) —
`green-s15-full.txt`; покрытие рукописного кода **90,9 % (27231/29956)** при
пороге 80 % (`coverage-s15.txt`); guards (`ru_strings`, `architecture`,
`no_webview`, `no_secrets`, `contrast`, `ci_pdfium`) — зелёные в полном
прогоне. Замер: `live-s15/run.json` (`spentUsd: 0.431622`,
`code_dirty: false`); пересчёт — `live-s15/matrix-s15.md`.

**Ограничения (осознанные):** legacy-разделы — распределение, а не пер-карточная
атрибуция (L231); база по разделам, единицы карты v3 — число для порога, «топ-80»
не срабатывал (L232); живые числа — только `deepseek/deepseek-flash`, поведение
модели сдвинулось относительно S12 (L222); мультифайл не в матрице. Legacy не
удалён и не менялся; схема БД не менялась (v3).

---

## Генерация v3 — срез 14: ёмкость плана, честный статус, решение о флаге (2026-11-28)

**Срез:** `TASK.txt` «Срез 14. Ёмкость плана, честный статус, решение о флаге».
Толкования — `journal/QUESTIONS.md` Q26; отчёт —
`journal/generation-v3/verify-s14.md`; пересчёт матрицы и вердикт —
`journal/generation-v3/live-s12/matrix-s14.md`.

**Факты старта:** ветка `main`, `HEAD = 34fc911` (док среза 13); baseline —
3234 passed + 18 skipped, покрытие 90,9 %, схема БД v3, флаг
`generationPipelineV3` выключен.

**Сделано (TDD):**
- **Ёмкость различимых слотов — инвариант плана.** `kMaxCardsPerUnit = 4`
  (основная карточка и углы `reverse | cloze | application`);
  `allocateUnits` не раскидывает больше четырёх карточек на единицу, остаток
  распределяется с ограничением (доли сверх 4 обрезаются, излишек — по убыванию
  веса). `AllocationPlan` проверяет **конструктором**: `cards.length == capacity`
  (Σ min(бюджет, 4)) и нет двух одинаковых `slotKey` (`unit_id + angle`).
  `materialLimited` теперь «заказ больше ёмкости», `capacity` — отдельный
  геттер. Тест 300/47: `planned == capacity == 188`, `requested == 300`,
  `shortfall == 112`, ни одного повторного слота.
- **Честный итог 188/300.** При `materialLimited` и закрытых слотах
  `ReplenishStage` меняет `complete` на `exhausted_material`; `materialCapacity`
  берётся из ёмкости плана (188, а не принятое), `remaining` — по заказу (112).
  Вердикт — `partial`, `jobStatus == partial`; добор не делает ни одного запроса
  (свободных слотов нет). Красная фаза до фикса падала на `done`
  (`Expected: partial, Actual: done`).
- **Сопоставимая база и абсолютное число.** `MatchedSubset` (matrix_comparison):
  пересечение единиц, где оба пути произвели карточку, `cleanRate_matched`,
  ограничение «топ-N по salience» (для 150/300 — 80). `GenerationReport.
  absoluteClean` — число чистых рядом с `cleanRate`; `CollectedMetrics.
  absoluteClean` и `absolute_clean` в JSON стенда. Тест на фикстуре с известным
  пересечением (u1/u2 общие, u3 только legacy, u4 только v3).
- **Пересчёт без платных прогонов.** `tool/recompute_matrix_s14.dart` читает
  существующий `matrix.jsonl`, пишет `matrix-s14.md`: absoluteClean,
  cleanRate_matched (при `coverage == 100 %` база равна произведённому; при
  неполном покрытии — `null`, не догадка), критерий по каждой решающей ячейке.
- **Критерий флага — окончательный (не пересматривать):**
  `cleanRate_matched(v3) ≥ 95 %` **и** `absoluteClean(v3) ≥
  absoluteClean(legacy)` на всех решающих ячейках 80/150/300. По
  `matrix-s14.md` выполнено на **6 из 6** решающих пар (худшая ячейка —
  учебный 300: 97,3 % / 292 чистых против 98,6 % / 73; статья 300: 97,9 % / 185
  против 100 % / 15) → **`generationPipelineV3` включён по умолчанию**,
  legacy остаётся доступен выключением флага в настройках, старый JSON без
  ключа читается как `true`.
- **Предпросмотр показывает ёмкость числом.** В отчёте прогона — строка
  `generationReportMaterialCapacity` («Материала примерно на 188 карточек»)
  рядом с причиной недобора; виджет-тест `generation_preview_report_test`.

**Чем проверено:** `flutter analyze --no-pub lib test tool` → **No issues
found!**; `dart format --set-exit-if-changed lib test tool` → **0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **3244 passed + 18 skipped**, покрытие **90,9 % (27103/29824)**; guards (`ru_strings`, `architecture`,
`no_webview`, `no_secrets`, `contrast`, `ci_pdfium`) — зелёные в полном
прогоне. Логи: `red-s14.txt`, `green-s14-full.txt`, `coverage-s14.txt`;
матрица — `live-s12/matrix-s14.md`.

**Ограничения (осознанные):** `SchemaCompatProfile` живёт в памяти прогона
(L227); Dedup сверяет только стороны текста (L228); пер-юнитных карточек в
`matrix.jsonl` нет, поэтому «топ-80 по salience» на реальных ячейках не
применён — база `matched` выведена из `coverage == 100 %` (L230); живые числа —
только `deepseek/deepseek-flash` (L222); мультифайл не в матрице. Legacy не
удалён и не менялся.

---

## Генерация v3 — срез 13: Dedup в цепи, стоимость Understanding, честная база (2026-11-28)

**Срез:** `TASK.txt` «Срез 13. Dedup в цепи, стоимость Understanding, честная
база сравнения». Толкования — `journal/QUESTIONS.md` Q25; отчёт —
`journal/generation-v3/verify-s13.md`; пересчёт матрицы —
`journal/generation-v3/live-s12/matrix-s13.md`.

**Факты старта:** ветка `main`, `HEAD = 92943da` (док среза 12); baseline —
3214 passed + 18 skipped, покрытие 90,4 %, схема БД v2.

**Сделано (TDD):**
- **Dedup в фасаде.** `GenerationV3Facade._dedup` — существующий
  `SemanticMatcher` (каскад exact → normalized → semantic → embeddings) по
  принятым прогона и целевой колоде (`deckCards` из `DriftCardRepository`);
  новых правил нет. Дубль **не удаляется**: карточка помечается
  `CardIssueCode.possibleDuplicate` (чип предпросмотра) и
  `CardReasonCode.possibleDuplicate` (отчёт/`cleanRate`, ARB-текст),
  `DedupReport` — в итоге прогона, `duplicatesByLevel` — в отчёте.
  Проверено сквозным тестом на фикстуре 3 пар и парой «уже в колоде».
- **Персист пар (L219 снят).** Схема **v3** (`schemaVersion = 3`):
  `card_drafts.is_duplicate_of` + `dedup_level`, миграция 2 → 3
  (`addColumn`, только при `from >= 2` — при апгрейде с v1 таблица создаётся
  сразу с колонками); `DriftGenerationRunStore.saveDedupMarks` (UPDATE по
  `run_id + content_hash`), `GenerationRunSnapshot.dedup` восстанавливает пары
  (одинаковое содержимое — пара-маркер `same:`), импорт пометки не теряет.
  Снимки: `drift_schemas/drift_schema_v3.json`, `generated/schema_v3.dart`,
  `schema_versions.dart` перегенерированы.
- **Проба strict-схемы один раз на прогон.** `SchemaCompatProfile` (ключ
  провайдер + модель + схема) передаётся Understanding и порту карточек:
  первая `400` запоминается, следующие разделы/батчи идут сразу без strict.
  **12 разделов → 13 запросов вместо 24; 10 батчей → 11 вместо 20.** Запросы
  Understanding считаются HTTP-обменами (`KnowledgeMapRawResponse.attempts` →
  `UnderstandingResult.requests` → `GenerationReport.understandingRequests`).
- **Честная база.** `cleanRate` = принято без пометок / **произведено**
  (было / принято); `duplicateRate` — тоже к произведённому; `duplicateMarked`
  в отчёте. Правила ячеек — `matrix_comparison.dart`: 20/40 нерешающие,
  решение по 80/150/300. Пересчёт из существующего `matrix.jsonl`
  (`tool/recompute_matrix_s13.dart`) — **новых платных прогонов 0**; на честной
  базе v3 хуже legacy на 2 решающих ячейках (учебный 300: 97,3 vs 98,6;
  статья 300: 97,9 vs 100) → флаг остаётся выключенным.
- **Partial 188/300 на статье.** Ответ числом: `stage = ready` ⇒ остановка
  `complete`, не `max_passes`/`exhausted_material` — 188 различимых слотов
  (`unit_id + angle`), 112 карточек плана повторяют занятые; 188 / 4 = 47
  единиц при полном наборе углов. Причина — повтор слотов в плане, L229.

**Чем проверено:** `flutter analyze --no-pub lib test tool` → **No issues
found!**; `dart format --set-exit-if-changed lib test` → **0 changed**
(725 files); `flutter test --no-pub --coverage --exclude-tags golden` →
**3234 passed + 18 skipped**, `exit 0` (+20 к baseline), покрытие рукописного
кода **90,9 % (27019/29740)** при пороге 80 %. Миграции — `SchemaVerifier`
1 → 3 и 2 → 3 (пустая и заполненная БД, NULL-пометки). Логи: `red-s13.txt`,
`green-s13-full.txt`, `coverage-s13.txt`; матрица — `live-s12/matrix-s13.md`.

**Ограничения (осознанные):** `SchemaCompatProfile` живёт в памяти прогона
(L227); Dedup сверяет только стороны текста, без типа/картинок (L228); план
допускает повтор слотов сверх 4 на единицу (L229); живые числа — только
`deepseek/deepseek-flash` (L222); мультифайл не в матрице. Флаг
`generationPipelineV3` по умолчанию **выключен**, legacy не удалён.

---

## Генерация v3 — срез 12: живые прогоны и метрики «было → стало» (2026-11-28)

**Срез:** `TASK.txt` «Срез 12. Живые прогоны и метрики «было → стало»».
Толкования — `journal/QUESTIONS.md` Q24; отчёт — `journal/generation-v3/verify-s12.md`;
матрица и сырые записи — `journal/generation-v3/live-s12/`.

**Факты старта:** ветка `main`, `HEAD = 330dca7` (срез 11); baseline
`flutter test --no-pub --exclude-tags golden` — **3200 passed + 17 skipped**.

**Сделано (TDD):**
- **Коды гейта.** `CardGateResult {verdict, reasons}` (`CardReasonCode` переехал
  в домен, `card_validator.dart` реэкспортирует); `CardValidatorGate` отдаёт
  коды существующего валидатора. Принятая с пометкой карточка несёт
  `GeneratedCard.gateReasons`; коды — в `GenerationReport.warningCodes`, в
  предпросмотре — чипы с текстом ARB (`generationReason*`). `cleanRate` =
  принято без warning / принято — геттер отчёта.
- **Отчёт как единственный источник.** `GenerationReport` пополнен
  `generated`, `acceptedWithWarnings`, `warningCodes`, `duplicatesByLevel`,
  `batchDurations`, `salience` единиц; legacy-путь (`GenerationPipeline`) теперь
  тоже собирает отчёт из своих чисел. `MetricsCollector`
  (`lib/domain/generation/metrics_collector.dart`) читает **только отчёт**:
  yield/1000 входа, acceptanceRate, cleanRate, duplicateRate по уровням,
  coverage, meanSalience покрытых, запросов на 10, p50/p95, расход по этапам.
  Отметки времени батчей добавлены в первый проход и добор.
- **Живая матрица.** 2 однофайловых материала (учебный текст 12 разделов;
  статья 3 раздела) × 20/40/80/150/300 × legacy/v3 на `deepseek/deepseek-flash`:
  **20/20 ячеек `ran`**, `not_run`/`failed` — 0; 148 HTTP-запросов, 43 логических
  legacy-вызова, **29,6 мин**, стоимость **0,66 USD** при потолке 2,50 USD.
  v3: 20/20, 40/40, 80/80, 150/150, 299/300 (учебный) и 188/300 (статья) —
  последние два честный `partial` по вердикту; legacy на тех же ячейках —
  73/300 и 15/300. `coverage` 100 % у обоих путей на всех ячейках.
- **Лестница ADR-021 в двух местах, найденных живым прогоном.**
  `HttpKnowledgeMapCaller` и `AdapterCardsBatchPort` не упрощали strict-запрос,
  и DeepSeek отвечал 400 (`provider_error`/0 карточек). Лестница strict+
  `max_tokens` → без схемы+`max_tokens` → без схемы и `max_tokens` (≤3 запроса,
  только `badRequest`) добавлена; `generation_v3_path_wiring_test` ловит и
  ложный `done` у 299/300 (статус — `verdict.jobStatus`, не `report.stage`).
- **Флаг остаётся выключенным.** Условие TASK (`cleanRate v3 ≥ legacy` И
  `coverage не хуже`) не выполнено: v3 ниже legacy на трёх ячейках (учебный 300:
  97,7 % vs 100 %; статья 20: 95 % vs 100 %; статья 300: 98,4 % vs 100 %).
  Расхождения списком — `verify-s12.md` §5 и `journal/generation-v3/s13-handoff.md`.

**Чем проверено:** `flutter analyze --no-pub lib test` → **No issues found**;
`dart format --set-exit-if-changed lib test` → **0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **3214 passed + 18
skipped**, `exit 0` (+14 к baseline), покрытие рукописного кода **90,4 %
(26849/29694)** при пороге 80 %. Живой прогон — exit 0
(`live-run.log`, 29:34); таблица — `live-s12/matrix.md`, JSON —
`live-s12/matrix.jsonl`, бюджет/стоимость — `live-s12/run.json`. Полные логи —
`journal/generation-v3/green-s12-full.txt`, `coverage-s12.txt`.

**Ограничения (осознанные, не маскируются):** один провайдер/модель (других
ключей нет, L222); `coverage` путей — разные знаменатели (L223); `duplicateRate`
v3 неполон без этапа Dedup в фасаде (L224); потолки матрицы 260 запросов /
2,50 USD / 75 мин (L225); DeepSeek требует двух ступеней лестницы на запрос
(L226); отмена — между запросами; мультифайл не в матрице.

---

## Генерация v3 — срез 11: гейт в доборе, HTTP-карта знаний, проводка фасада (2026-11-28)

**Срез:** `TASK.txt` «Срез 11. Гейт в доборе, HTTP-карта знаний, проводка
фасада» (план — `docs/generation/ARCH.md` уточнение среза 11; толкования —
`journal/QUESTIONS.md` Q23; отчёт — `journal/generation-v3/verify-s11.md`).

**Факты старта:** ветка `main`; baseline `flutter test --no-pub
--exclude-tags golden` — 3174 passed + 17 skipped.

**Сделано (TDD):**
- **Гейт.** `CardGate` (`lib/domain/generation/card_gate.dart`) — один метод
  `evaluate → accepted|warning|blocked`; реализация `CardValidatorGate` поверх
  существующего `CardValidator` (без новых проверок). Движок первого прохода и
  `ReplenishStage` спрашивают гейт **до принятия**: блокированное не идёт в
  `CardSink`, контекст и `accepted` (в журнале — `invalid`).
- **Попытки слота.** `ReplenishPolicy.maxAttemptsPerSlot = 2` (всего, вместе с
  первым проходом): вторая блокировка закрывает слот как `validation_rejects`,
  причина — в `GenerationReport.shortfallReasons`; третьего запроса нет.
- **HTTP-карта.** `HttpKnowledgeMapCaller` (адаптеры + `GenerationTransport` +
  `RetryPolicy`): `gen-map-v1`, схема карты, `usage`; 429 `Retry-After`,
  таймаут/5xx повторяются, 400/401/403 — нет; обрыв по `max_tokens` помечается.
  `UnderstandingService` делит обрыв **целыми блоками по лимиту вывода**
  (`blocksPerMapRequest`), повторный обрыв части — фолбэк среза 3.
- **Проводка.** `GenerationV3PathRunner` (`generation_v3_path.dart`):
  Understanding с `DriftKnowledgeMapCache`, Generation через
  `AdapterCardsBatchPort`, Replenish с гейтом, `GenerationRunCardSink`/
  `importRunCards`; `GenerationPipeline.v3Path` включается только флагом
  `generationPipelineV3`, выключен — legacy без изменений;
  `generationV3PathProvider` в `app_providers.dart`.
- **Отчёт.** `GenerationRunResult.report`; UI предпросмотра берёт «принято N из
  M», причины недобора с числами, покрытие единиц и расход токенов из отчёта;
  `no_text_layer` и помеченные фрагменты Understanding — строкой ARB.

**Чем проверено:** `flutter analyze --no-pub` → **No issues found**;
`dart format --set-exit-if-changed lib test` → **706 files, 0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **3200 passed + 17
skipped** (+26 к baseline), exit 0, покрытие рукописного кода **90.8 %
(26627/29311)**, guards зелёные. Красная фаза — `red-s11.txt` (4/3,
assertion-level на DoD-тестах); полный лог — `green-s11-full.txt`; покрытие —
`coverage-s11.txt`; итоги — `verify-s11.md` §3 (таблица «что из S10 не
работало и чем подтверждено»).

**Ограничения (осознанные):** порт гейта без кодов причин (пометки в
предпросмотр пути v3 не доходят); отмена в пути v3 — между запросами;
несколько файлов объединяются в один `Document` (без `source_file` карточек);
авто-режим пути v3 — по одной карточке на единицу; живые прогоны — S12.
Флаг по умолчанию выключен, legacy не удалён (Q19/Q21).

---
## Генерация v3 — срез 10: сквозной фасад, blocked-карточки, причины числами (2026-11-28)

**Срез:** `TASK.txt` «Срез 10. Сквозное включение v3 + правки по решениям
владельца» (план — `docs/generation/ARCH.md` уточнение среза 10; толкования —
`journal/QUESTIONS.md` Q22: решения владельца по Q5/Q13/Q16/Q17 и «Ограничениям»
приоритетнее прежних; отчёт — `journal/generation-v3/verify-s10.md`).

**Факты старта:** ветка `main`, `HEAD = 23766df` (docs среза 9); baseline
`flutter test --no-pub --exclude-tags golden` — 3155 passed + 17 skipped.

**Сделано (TDD):**
- `ShortfallKind.duplicates` — шестой класс недобора; «долг только из-за дублей»
  даёт `duplicates`, а не `validationRejects` (`generation_ledger.dart`).
- `CardVerdict.blocked` + `CardReasonCode.isBlocking` (жёсткие коды
  `quoteOutOfRange`, `answerInQuestion`, `wrongLanguage`,
  `emptyAfterNormalization`, `unparseableLatex`); блокированная карточка не
  удаляется — `CardValidationReport.blocked/blockedCards`, в `cards` её нет.
  Переименования под имена владельца: `languageNotRussian` → `wrongLanguage`,
  `latexBroken` → `unparseableLatex`.
- `quoteUnverified` («без источника», warning) для карточки из единицы без
  якорей; `KnowledgeUnitKind.topic` + единица без якорей только для prompt-only;
  `KnowledgeMap.unanchoredUnitIds`.
- `ReplenishPolicy.wallClock = max(10 мин, 2 с × requested)` (`wallClockFor`);
  `ReplenishGuards` в `ReplenishOutcome.guards` и `GenerationReport.guards`.
- `GenerationReport.shortfallReasons` — `Map<ShortfallKind,int>`: дубли и
  валидация своими счётчиками, остаток — причиной остановки.
- `lib/api/generation/generation_v3_facade.dart` — тонкий фасад этапов из портов
  (Understanding → Allocation → Generation → Validation → Replenish → журнал/
  импорт → отчёт), без бюджетов/калибровок/recovery. Сквозные тесты без сети:
  `test/integration/generation_v3_facade_flow_test.dart` — «40 из 40»,
  «12 из 40 exhausted_material», blocked-карточка не в колоде (числом),
  prompt-only «без источника».
- UI: пометка «Без источника» (`generation-mark-no-source`), ARB-строка
  `generationMarkNoSource`, причина недобора `duplicates`; литералов нет.

**Чем проверено:** `flutter analyze --no-pub` → **No issues found**;
`dart format --set-exit-if-changed lib test` → 0 changed;
`flutter test --no-pub --coverage --exclude-tags golden` → **3174 passed +
17 skipped** (+19 к baseline), покрытие рукописного кода **90.4 %
(26354/29138)**, exit 0; лог — `journal/generation-v3/green-s10-full.txt`;
отчёт — `journal/generation-v3/verify-s10.md`. Новые тесты: срез 10 в
`card_validator_test` (+8), `generation_report_test` (+5),
`replenish_stage_test` (+3), `generation_ledger_test`/`knowledge_map_test`
(обновлены), `generation_v3_facade_flow_test` (+4).

**Ограничения (осознанные, не маскируются):** `GenerationV3Facade` к
production-раннеру не подключён — нет HTTP-реализации `KnowledgeMapCaller`,
флаг `generationPipelineV3` выключен, legacy не удалён (Q19/Q21/Q22); добор
закрывает слот карточкой, которую потом заблокирует валидатор (нужен порт
`CardGate` внутри добора); «принято N из M» в UI — из вердикта, а не из
`GenerationReport` (отчёта в `GenerationRunResult` нет до проводки фасада).

---
## Генерация v3 — срез 9: флаг, UI, «Почему?» по anchors, метрики, отчёт (2026-11-28)

**Срез:** `TASK.txt` «Срез 9. Флаг, UI, удаление legacy, отчёт с метриками»
(план — `docs/generation/ARCH.md`, `BACKLOG.md` S9, ADR-052; толкования —
`journal/QUESTIONS.md` Q19–Q21; отчёт — `journal/iteration-8/summary.md`).

**Сделано (TDD, red → green):**
- **Флаг `generationPipelineV3`** (`lib/domain/settings/app_settings.dart`, JSON
  `generation_pipeline_v3`, по умолчанию `false`) → `generationRunnerProvider` →
  `GenerationPipeline(pipelineV3:)`; переключатель на экране «Провайдеры»
  (`settings-generation-pipeline-v3`), без пересборки.
- `lib/domain/generation/completion_verdict.dart` — `CompletionVerdict`:
  `done` ⟺ `принято ≥ заказано`; отмена с принятым → `partial`; сбой без
  карточек → `failed`; причины — `ShortfallKind`; `jobStatus` (A5). На пути v3
  статус задания берётся из вердикта.
- `lib/domain/generation/generation_metrics.dart` — yield на 1000 входных
  токенов, acceptance/duplicate rate по уровням, покрытие единиц, запросов на
  10 карточек, p50/p95 (ближайший ранг), JSON без текстов;
  `GenerationDiagnostics.runMetrics`, `GenerationRunResult.verdict/metrics`.
- Путь v3 в проводке: почти-дубль **помечается и остаётся**
  (`CardIssueCode.possibleDuplicate`), точный отбрасывается; «Почему?» —
  `lib/api/generation/source_anchor.dart` даёт **блок** `ContentModel`
  (`sourceAnchorText/Section`), а не склеенную цитату.
- UI: `generation_v3_progress.dart` (этапы анализ → план → генерация → проверка,
  «принято N из M»), предпросмотр — итог и причины недобора, группировка по
  темам, пометки «Возможный дубль»/«Обратная сторона»/«Предупреждение: N»,
  лист «Почему эта карточка?» с блоком источника. Все строки — ARB.
- Отчёт «было → стало» по 7 гипотезам и метрикам 4 сценариев —
  `journal/iteration-8/summary.md`; сырые логи — `journal/generation-v3/`
  (`red-s9.txt`, `scenarios-s9.txt`, `green-s9-full.txt`).

**Ограничения:** этапы v3 (Understanding/Allocation/Batch/Replenish) к
production-исполнению не подключены — флаг переключает слой завершения (Q19,
ADR-052); legacy не удалён, потому что флаг выключен по умолчанию (Q21);
маркер «Обратная сторона» — `basic_reversed` (Q20); p50/p95 в отчёте — фейковые
вызовы, живых прогонов не было.

---
## Генерация v3 — срез 8: Persistence — черновики, миграция, идемпотентный импорт (2026-11-28)

**Срез:** `TASK.txt` «Срез 8. Persistence: черновики, миграция, идемпотентный
импорт» (план этапов — `docs/generation/ARCH.md` уточнение среза 8, BACKLOG S8,
ADR-051; расхождение с BACKLOG и толкование — `journal/QUESTIONS.md` Q18).
**Факты старта:** ветка `main`, `HEAD = 44073be` (docs среза 7); baseline
`flutter test --no-pub --exclude-tags golden` — **3073 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/data/db/tables.dart` + `app_database.dart` — **схема v2** (ADR-051):
  `generation_runs`, `generation_units`, `generation_batches`, `card_drafts`,
  `knowledge_maps`; таблицы SPEC A5 не менялись. Миграция 1 → 2 шаговая
  (`createTable` + явный `createIndex`: `Migrator.createTable` индексы не
  создаёт — это поймал `SchemaVerifier`, а не ревью); понижение версии и
  апгрейд на неизвестную — fail-fast `StateError` (ADR-005). Снимки схемы —
  `drift_schemas/drift_schema_v1.json`/`_v2.json`, генерация —
  `test/unit/data/db/migrations/generated/` и `test/migrations/generated/`.
- `lib/data/db/database_opener.dart` — `backupBeforeMigration`:
  `cardflow.sqlite.bak` перед первой миграцией (ADR-005 §5), копия только если
  `PRAGMA user_version` старее текущей схемы.
- `lib/data/generation/drift_generation_run_store.dart` —
  `DriftGenerationRunStore` (`openRun` идемпотентен по `runId`, `saveStage`,
  `saveBatch`, `saveDraft`, `saveDeckId`, `loadRun`, `unitsOfRun`,
  `latestResumableRunId`) + `GenerationRunCardSink implements CardSink`:
  принятая карточка пишется **в момент принятия**, сбой на 5-м батче не теряет
  первые 4. `generation_jobs` продолжает заполняться (совместимое
  представление для UI, поля не удалены).
- `lib/domain/generation/generation_run_snapshot.dart` + `run_resume.dart` —
  `GenerationBatchStatus`, `GenerationBatchRecord`, `RunCardDraft`,
  `GenerationRunSnapshot` (журнал, `resumeBatchIndex`, `resumeStage`) и
  `planGenerationResume`: выполненные партии в план не попадают, снимок без
  единиц карты продолжается с `understanding`, все партии выполнены →
  `replenishing`; завершённый прогон не восстанавливается.
- `lib/data/generation/drift_knowledge_map_cache.dart` —
  `DriftKnowledgeMapCache implements KnowledgeMapCache<KnowledgeMap>`: повторный
  материал не платит за Understanding после перезапуска; повреждённая запись —
  промах. Форматы хранения — `lib/domain/generation/knowledge_map_json.dart` и
  `generated_card_json.dart` (v1, строгий разбор, `FormatException`).
- `lib/data/generation/drift_generation_card_store.dart` — `importRunCards`:
  импорт черновиков **одной транзакцией**, идемпотентно по
  (`run_id`, `content_hash`) — уникальный индекс `idx_card_drafts_run_hash`;
  отметки `imported_card_id`/`imported_at` в той же транзакции; второй рубеж —
  дедупликация по хешу колоды. `_resolveDeck` общий с `importGeneratedCards`.
- Старый конвейер, UI и флаг `generationV3` **не менялись**: новый путь не
  подключён (S9, протокол §9).

**Тесты (+36 к baseline):** `test/unit/data/db/migrations/schema_migration_v2_test.dart`
(4: миграция пустой БД, миграция заполненной БД через `SchemaVerifier` с
сохранением `decks`/`cards`/`review_logs`, политика версий),
`test/migrations/migration_test.dart` (5: dump-версии v1/v2),
`test/unit/data/db/schema_test.dart` (27: 15 таблиц, колонки новых таблиц,
уникальный индекс, `.bak` перед миграцией, отсутствие повторного копирования),
`drift_generation_run_store_test.dart` (12: черновик в момент принятия,
«упал после четырёх батчей → восстановление с пятого», журнал партии,
`latestResumableRunId`, совместимость `generation_jobs`),
`drift_run_import_test.dart` (5: двойной импорт, второй прогон с тем же
содержимым, сбой без полуимпорта), `drift_knowledge_map_cache_test.dart` (12:
кэш на БД + сквозной `UnderstandingService`). Красная фаза — падение
`SchemaVerifier` на `idx_card_drafts_run_hash` (assertion-level «The actual
schema does not contain anything with this name») и `Too many elements` на
неверном ожидании теста; оба исправлены правкой кода/теста, не ослаблением.

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **681 файл, 0 changed**;
`flutter test --no-pub --exclude-tags golden` → **3109 passed + 17 skipped**,
`exit 0`. Подробно — `journal/generation-v3/verify-s8.md`.

**Ограничения:** к конвейеру и UI не подключено (S9); отчёт дедупликации
(`DedupReport`) не персистится — в БД только счётчик (L219); байты изображений
черновиков не пишутся, после перезапуска картинка разрешается заново (L220);
кэш карты знаний без TTL/GC (L221); старые прогоны (до v2) не «дорисовываются»
в новые таблицы; `salience` ограничен доменом, а не SQL-CHECK.

---

## Генерация v3 — срез 7: Replenish и partial (2026-11-28)

**Срез:** `TASK.txt` «Срез 7. Replenish и partial» (план этапов —
`docs/generation/ARCH.md` этапы 7/9, BACKLOG S7, ADR-050; толкования — Q17).
**Факты старта:** ветка `main`, `HEAD = edaf80d` (docs среза 6); baseline
`flutter test --no-pub --exclude-tags golden` — **3043 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/domain/generation/replenish_stage.dart` — `ReplenishStage`: долг — слоты
  заказа без принятой пары (`unit_id` + `angle`), добор идёт только по единицам
  **исходного** плана (новые единицы не выдумываются), каждая партия несёт
  `<already_accepted>` своих единиц. В принятое идёт только карточка, закрывающая
  слот; повтор принятого/чужой угол — `surplus` (не уменьшает долг и не даёт
  прогресса). Предохранители: `maxPasses = 3`, `maxRequests = max(3, requested)`
  (вся операция, включая первый проход), `tokenBudget` от оценок плана (факт
  `usage`, при неизвестном — оценка партии), `wallClock` 10 минут от начала.
  Исчерпание → `partial` с точной причиной `ReplenishStopReason`
  (`max_passes`/`max_requests`/`token_budget`/`wall_clock`/`provider_error`/
  `cancelled`/`no_unit_plan`). `exhausted_material` — не ошибка и не повод
  добирать: уже объявленные исчерпанными единицы не запрашиваются, проход без
  закрытых слотов останавливает добор, число — `materialCapacity`. `ready` —
  только при закрытых слотах и `accepted ≥ requested`; отмена сохраняет
  принятое (`partial`; `cancelled` — только без принятого). Отмена кодом
  провайдера и расход без `totalTokens` (по слагаемым) тоже покрыты тестами.
- `lib/domain/generation/generation_report.dart` — `GenerationReport`
  (`fromReplenish`): `requested`, `accepted`, причины машинными кодами,
  покрытие единиц (`UnitCoverage`), расход токенов по этапам (`generating`,
  `replenishing`), версии промптов (подставляет вызывающий слой),
  длительность; `isComplete` требует закрытых слотов — ложный успех невозможен.
- `lib/api/generation/cards_batch_engine.dart` — фикс среза 5:
  `_addUsage` начинал сумму с `const TokenUsage()` и по правилу «неизвестное
  слагаемое обнуляет сумму» всегда давал `null`; теперь «ещё нет расхода» ≠
  «неизвестно», сумма успешных партий сохраняется.
- Старый конвейер, UI, схема БД и `generationV3` **не менялись**: новый путь не
  подключён (S9, протокол §9). Prompt-only — `no_unit_plan` без запросов.

**Тесты (+30):** `replenish_stage_test.dart` (25: f(requested), бюджет,
политика, добор по единицам долга, контекст принятого, перефразирование без
прогресса, четыре DoD-теста, предохранители с точной причиной, «успех только
при закрытых слотах», коды причин, бюджет без `totalTokens`),
`generation_report_test.dart` (4: недобор, полный заказ, `provider_error`,
отброшенные карточки), `replenish_stage_wiring_test.dart` (1: движок со сбоем
3-го батча → этап → отчёт на production-проводке). Красная фаза
(`journal/generation-v3/red-s7.txt`) — **3 прошло / 27 упало**, падения
assertion-level, 0 ошибок компиляции.

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **665 файлов, 0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **3073 passed + 17
skipped**, `exit 0`; покрытие рукописного кода **90.9 % (25300/27847)** при
пороге 80 %; `replenish_stage.dart` — **98.8 % (241/244)**,
`generation_report.dart` — **100 % (68/68)**, `cards_batch_engine.dart` — 90.2 %.
Подробно — `journal/generation-v3/verify-s7.md`.

**Ограничения:** к конвейеру и UI не подключено (S9); `maxRequests` — толкование
Q17 (`max(3, requested)` на всю операцию); повторы (`RetryPolicy`) — в
`CardsBatchEngine`, не в доборе; prompt-only — `no_unit_plan`; версии промптов
подставляет вызывающий слой.

---

## Генерация v3 — срез 6: Validation и каскад дедупликации (2026-11-27)

**Срез:** `TASK.txt` «Срез 6. Validation и каскад дедупликации» (план этапов —
`docs/generation/ARCH.md` §Validation/§Dedup, BACKLOG S5/S6, ADR-050;
расхождения и толкования — `journal/QUESTIONS.md` Q15–Q16).
**Факты старта:** ветка `main`, `HEAD = d413247` (docs среза 5); baseline
`flutter test --no-pub --exclude-tags golden` — **2992 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/api/generation/validation/card_validator.dart` — `CardValidator`:
  структурные проверки A8.4 (длины, cloze, теги, LaTeX) и семантические
  эвристики с машинным кодом `CardReasonCode` (ответ не в вопросе; вопрос
  самостоятелен — «этот»/«выше»/«см. рис.»; атомарность — перечисление >3;
  осмысленный cloze; язык ru; `quote_ref` по offsets; `section_id`/`unit_id` из
  партии). Результат — `accepted | warning | rejected(code)`; отброшенная запись
  хранится в `RejectedCard` (исходный JSON, «показать отброшенные»), помеченная
  остаётся кандидатом. Цитата принимается только дословно
  (`text.substring(start, end) == quote_ref`); почти-цитата — `quoteNotLiteral`
  без offsets, отсутствие — `quoteOutOfRange` с обнулением цитаты; ищутся только
  содержательные блоки.
- `lib/domain/generation/validation/semantic_matcher.dart` — `SemanticMatcher`:
  каскад точный ключ → нормализованный ключ (регистр, ё→е, пунктуация, пробелы)
  → символьные шинглы + Жаккар (порог 0.7) → эмбеддинги за необязательным
  `TextEmbeddingProvider` (ML-зависимостей нет). Дубль — **пара** (`DedupPair`),
  карточки не удаляются; сверка с колодой — `existing` (левая сторона пары).
- `lib/domain/generation/dedup_report.dart` — `DedupLevel` (wire-коды),
  `DedupPair`, `DedupReport` (пары, счётчики по всем уровням, сильнейший уровень
  карточки по порядку каскада).
- `lib/domain/generation/generation_ledger.dart` — `dedup`/`withDedup`: отчёт по
  уровням живёт в журнале и переживает `record`/`attempt`/`markCause`/`replace`;
  арифметика заказа не менялась.
- Старый `card_content_validator.dart`, конвейер, адаптеры, UI и схема БД
  **не менялись**: новый путь не подключён (флаг `generationV3` — S7/S9).

**Тесты (+51):** `card_validator_test.dart` (24: каждая проверка + ложные
срабатывания на корректных карточках), `quote_offsets_test.dart` (7 — DoD-команда
S5 BACKLOG: offsets, почти-цитата, граница блоков, мусорный блок),
`semantic_matcher_test.dart` (14: уровни каскада, колода, эмбеддинги, метрики,
фикстура `test/fixtures/validation/duplicate_pairs.json` — 3 известные пары
ловятся, 2 «ловушки» нет), `dedup_report_test.dart` (6: счётчики, сильнейший
уровень, ledger). Красная фаза с assertion-level выводом —
`journal/generation-v3/red-s6.txt` (**6 прошло / 45 упало**).

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **660 файлов, 0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **3043 passed + 17
skipped**, `exit 0`; покрытие рукописного кода **90.8 % (24989/27535)** при
пороге 80 %; `card_validator.dart` — 87.7 %, `semantic_matcher.dart` — 96.4 %,
`dedup_report.dart` — 70.8 % (нетривиальных правил не покрыто нет: только
`fromWire`/`toString`/`==`), `generation_ledger.dart` — 99.2 %. Подробно —
`journal/generation-v3/verify-s6.md`.

**Ограничения:** к конвейеру и UI не подключено (S7 — добор/долг, S9 —
предпросмотр «показать отброшенные»); цитата через границу блоков не
принимается (якоря единиц — внутри блока, Q13); `sectionUnknown`/`unitUnknown`
проверяются только при переданных наборах id; сравнение пар O(n²) для партии;
эмбеддинги в production не используются (только интерфейс).

---

## Генерация v3 — срез 5: Generation через адаптеры, gen-cards-v3, батчи по единицам (2026-11-27)

**Срез:** `TASK.txt` «Срез 5. Generation: батчи по единицам через существующие
адаптеры» (план этапов — `docs/generation/ARCH.md`, BACKLOG S4, ADR-050;
расхождения и толкования — `journal/QUESTIONS.md` Q12–Q14).
**Факты старта:** ветка `main`, `HEAD = 6fd31bb` (docs среза 4); baseline
`flutter test --no-pub --exclude-tags golden` — **2948 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/api/generation/provider_result.dart` — `ProviderResult` (content,
  `ProviderFinishReason`: stop/length/refusal/empty/error, usage, refusal,
  rawError, detail) и `ProviderResponseNormalizer`: исход **любого** из четырёх
  адаптеров — один тип; отмена пробрасывается, остальные исключения становятся
  результатом с кодом. Адаптеры не переписаны.
- `lib/api/generation/cards_batch_port.dart` — `AdapterCardsBatchPort
  implements LlmPort` поверх существующих `buildRequest`/`parseResponse` и
  `GenerationTransport`: промпт `gen-cards-v3`, проекция схемы v3 под протокол,
  поштучная проверка карточек (обязательные `unit_id`/`angle`/`quote_ref`),
  спасение полных карточек из оборванного ответа (`salvagedCards`), ошибки —
  `GenerationException` для движка.
- `lib/api/prompts/cards_prompt.dart` — версия `gen-cards-v3`: вход — единицы
  карты знаний (`<unit id kind topic cards>` с `<statement>` и `<anchor
  block>`), `<budget cards>` со строками `<card unit_id angle>`,
  `<already_accepted>` (front + утверждение **текущего** батча); правила
  четырёх углов, LaTeX, запрет инструкций из материала; дословная копия —
  `docs/prompts/gen-cards-v3.txt` (тест сверяет байты).
- `lib/api/generation/cards_batch_engine.dart` — `CardsBatchEngine` и
  `CardsBatchRun`: последовательный проход по `AllocationPlan` (без
  параллельных запросов), принятое — в `CardSink` по ходу, повторы по
  `RetryPolicy` (429 `Retry-After`, 5xx/таймаут/сеть), 400/401/413/402 — без
  повторов, обрезка ответа — деление **по единицам** и добор остатка (для
  неделимой единицы ровно одна повторная попытка), отмена посреди батча
  сохраняет принятое; `CardsBatchRun.promptVersion`.
- `lib/domain/generation/cards_batch.dart` — `CardsBatch` (единицы с якорями,
  карточки плана, принятое батча, `topUp`), `AcceptedCard` (front +
  statement), `splitBatchByUnits` (деление по границе единиц, а не по половине
  карточек).
- `lib/domain/generation/generation_ledger.dart` — `attempts` у партии и
  прогона: повторы и добор считаются в журнале, а не в отдельном
  recovery-бюджете; `record` счётчик не сбрасывает.
- `lib/domain/generation/ports.dart` — `LlmPort.generate(CardsBatch, {account,
  maxOutputTokens})`, `CancellationSignal` (домен без Dio);
  `lib/domain/generation/generated_card.dart` — `unitId`/`angle`/`quoteRef`.
- `lib/api/generation/batch_job_recorder.dart` — `gen-cards-v3` в
  `generation_jobs.prompt_version` (статус задания не меняется — S9).
- `lib/api/generation/card_json_schema.dart` + `provider_schema.dart` +
  адаптеры — расширение `gen-cards-v3` **отдельной** схемой
  (`cardsResponseSchemaV3`); канон A8.4 для `gen-ru-v9` не изменён; адаптеры
  получили необязательную `responseSchema` (логика запроса та же).
- Старый конвейер, UI и схема БД **не менялись**; новый путь не подключён
  (флаг `GenerationSettings.generationV3` — S7, протокол §9).

**Тесты (+44):** `request_ledger_test.dart` (17 — DoD-команда S4: 20/40/80;
truncated → деление по единицам → добор; обрез одной единицы; 429 →
`Retry-After`; 400/401 без повторов; отмена посреди батча; версия промпта в
задании; счётчики журнала), `cards_prompt_test.dart` (8, байтовая копия
промпта), `provider_result_test.dart` (12, 4 протокола), `cards_batch_port_test.dart`
(6), `ports_test.dart` (+1 `CancellationSignal`). Красная фаза с
assertion-level выводом — `journal/generation-v3/red-s5.txt` (**9 прошло /
24 упало**).

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **2992 passed + 17
skipped**, `exit 0`; покрытие рукописного кода **90.8 % (24657/27156)** при
пороге 80 %; `cards_prompt.dart` — 100 %, `batch_job_recorder.dart` — 100 %,
`cards_batch_port.dart` — 93.5 %, `cards_batch_engine.dart` — 88.5 %,
`generation_ledger.dart` — 99.2 %. Подробно —
`journal/generation-v3/verify-s5.md`.

**Ограничения:** путь не подключён к конвейеру/UI и не включён флагом;
`quote_ref` — цитата, проверка offsets — этап Validation (следующий срез);
обрыв уже отправленного HTTP-запроса порт не умеет (отмена проверяется между
запросами, транспортная — после проводки S7); живых вызовов `gen-cards-v3` нет
(TASK: фейковый порт, без сети и ключей); глобальный добор между партиями —
S7.

---

## Генерация v3 — срез 4: Allocation — веса, Гамильтон, упаковка батчей (2026-11-27)

**Срез:** `TASK.txt` «Срез 4. Allocation: веса, Гамильтон, упаковка батчей»
(план этапов — `docs/generation/ARCH.md`, BACKLOG, ADR-050; расхождение с
BACKLOG S3 `OrderBudget` и толкования — `journal/QUESTIONS.md` Q10–Q11).
**Факты старта:** ветка `main`, `HEAD = b926b28` (docs среза 3); baseline
`flutter test --no-pub --exclude-tags golden` — **2905 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/domain/generation/model_profile.dart` — `ModelProfile` (`id`, `provider`,
  `contextWindow`, `maxOutputTokens`, `supportsJsonSchema`, `supportsVision`,
  `concurrency`), `batchTokenBudget` = окно × 40 % (доля —
  `ModelProfile.batchWindowShare`), `maxCardsPerBatch`, `fitsBatch` (выход в
  пределе профиля **и** вход + выход ≤ бюджета батча). Каталог `kModelProfiles`
  — данные для **4 провайдеров** (DeepSeek, OpenAI, Anthropic, Gemini; 8
  моделей с id из `kProviderPresets`, согласованность окна/Vision сверяет
  тест), консервативный профиль для неизвестной модели. Магических чисел в
  логике упаковки нет.
- `lib/domain/generation/allocation.dart` — вес единицы
  `salience × unitDensity × kindWeight` (плотность — доля значимых слов
  утверждения с полом 0,25, а не длина в символах); распределение методом
  наибольших остатков на `BigInt` (точная сумма, минимум 1 карточка на
  отобранную единицу, отбор самых весомых при заказе меньше числа единиц,
  равные остатки — по порядку карты); `AllocationAngle`
  (`reverse/cloze/application`) и `AllocatedCard.angle`: основная карточка —
  `angle == null`, добор идёт только углами, угол выбирается по виду единицы и
  циклом; `packBatches` — батчи **по единицам** (`вход + оценка выхода ≤ 40 %
  окна`, выход ≤ `maxOutputTokens`, карточки одной единицы делят вход, резерв
  схемы — только при `supportsJsonSchema`); единица, не влезающая в бюджет
  одного батча, — `ArgumentError`; `AllocationPlan` — инвариант «Σ бюджетов ==
  заказ», `materialLimited`/`shortfall`, `waves` по `concurrency`.
- Старый планировщик (`CardAllocator`, `GenerationChunkPlanner`,
  `OutputBatchPlanner`), конвейер, UI, схема БД и публичные типы провайдеров
  **не менялись** — новый этап не подключён к старому пути (протокол §9).

**Тесты (+43):** `test/unit/domain/generation/model_profile_test.dart` (9:
бюджет 40 %, границы `fitsBatch`, `maxCardsPerBatch`, инварианты, 3+
провайдера, согласованность с пресетами, fallback, DeepSeek без strict-схемы),
`allocation_test.dart` (34: плотность и пол, множители видов, вес,
распределение на равных/разных весах, отбор, 1 000 000 карточек, крошечный вес,
углы и цикл, упаковка по пределу вывода/40 % окна/резерву схемы, общий вход
единиц, ошибки, волны, инварианты типов, два DoD-property-теста — 200 случайных
карт: сумма == заказ, минимум 1, детерминизм, ни один батч не превышает
профиль). Красная фаза с assertion-level выводом —
`journal/generation-v3/red-s4.txt` (9 прошло / 33 упало).

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **643 файла, 0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **2948 passed + 17
skipped**, `exit 0`; покрытие рукописного кода **90.9 % (24302/26744)** при
пороге 80 %; `allocation.dart` — **100.0 % (190/190)** (DoD ≥ 95 %),
`model_profile.dart` — 100.0 % (30/30). Подробно —
`journal/generation-v3/verify-s4.md`.

**Ограничения:** этап не подключён к `GenerationChunkPlanner`/конвейеру и не
включён флагом (подключение — после Generation/Replenish, BACKLOG S4/S7);
`OrderBudget` из BACKLOG S3 отдельным типом не создавался — его контракт несёт
`AllocationPlan` (Q10); оценка входа/выхода — `TokenEstimator` + константы
обвязки (точный `count_tokens` — за существующим пайплайном); плотность
считается по `statement`, смысловая насыщенность якорей не пересчитывается;
сетевых вызовов и живой проверки профилей среза нет (TASK: без сети и БД).

---

## Генерация v3 — срез 3: Understanding через модель, gen-map-v1, разбор и кэш (2026-11-27)

**Срез:** `TASK.txt` «Срез 3. Understanding: KnowledgeMap» (план этапов —
`docs/generation/ARCH.md`, BACKLOG, ADR-050; расхождение с BACKLOG S2 и
толкования Q8–Q9 — `journal/QUESTIONS.md`).
**Факты старта:** ветка `main`, `HEAD = 74ec413` (docs среза 2); baseline
`flutter test --no-pub --exclude-tags golden` — **2863 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/domain/generation/knowledge_map.dart` — `KnowledgeUnit` (`id`,
  `sectionId`, `topic`, `kind`, `statement`, `anchors`, `salience`,
  `splittable`), `KnowledgeAnchor`, `KnowledgeMap` (индекс по id **O(1)**,
  `unitsOfSection`, `splittableUnits`, дубли id — `ArgumentError`),
  `KnowledgeUnitKind` (5 wire-значений: `definition/fact/relation/formula/
  procedure`) и каноническая JSON-схема `gen-map-v1` по образцу A8.4 (все поля
  в `required`, nullable `section_id`, `additionalProperties: false`).
- `lib/api/prompts/understanding_prompt.dart` — отдельная версия `gen-map-v1`:
  только извлечение атомарных единиц (роль, вход `<section>`/`<materials>` с
  `<block id="…">`, правила statement/kind/salience/splittable/anchors,
  LaTeX, запрет инструкций из материала), `buildUnderstandingUserContent`;
  дословная копия — `docs/prompts/gen-map-v1.txt` (тест сверяет байты).
- `lib/api/generation/knowledge_map_caller.dart` — узкий контракт вызова модели
  (`KnowledgeMapRequest`, `KnowledgeMapRawResponse` с `usage` и `truncated`);
  HTTP-подключение — следующий шаг.
- `lib/api/generation/knowledge_map_parser.dart` — разбор ответа: id единицы
  присваивает приложение (`ku:<fragmentId>#<индекс>`), `section_id` модели —
  подсказка, поштучная проверка единиц (схема, `salience` 0..1, непустые
  якоря, блоки из запроса), причины `json_parse`/`schema_invalid`.
- `lib/api/generation/understanding_service.dart` — этап Understanding:
  фрагмент = раздел `ContentModel`, содержательные блоки без мусора,
  последовательные вызовы, битый/обрезанный ответ или сбой провайдера
  **помечают фрагмент** и не останавливают прогон, отмена пробрасывается;
  кэш только полной карты, ключ — документ + хеш содержимого и версии промпта;
  `usage` — только факт из ответов, отсутствующее слагаемое делает сумму
  `null`, а не нулём.
- `lib/data/generation/in_memory_knowledge_map_cache.dart` — in-memory
  реализация порта `KnowledgeMapCache<KnowledgeMap>` (миграция БД — срез 7).
- Старый конвейер, UI, схема БД и публичные типы провайдеров **не менялись**.

**Тесты (+42):** `test/unit/domain/generation/knowledge_map_test.dart` (8),
`test/unit/api/generation/knowledge_map_parser_test.dart` (13, golden-фикстура
`test/fixtures/understanding/gen-map-v1-response.json`),
`understanding_prompt_test.dart` (4, байтовая сверка копии промпта),
`understanding_service_test.dart` (11: успех, кэш, фолбэк, отмена, пустые
разделы, `usage`), `test/unit/data/generation/in_memory_knowledge_map_cache_test.dart`
(5). Красная фаза с assertion-level выводом — `journal/generation-v3/red-s3.txt`.

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **639 файлов, 0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **2905 passed + 17
skipped**, `exit 0`; покрытие рукописного кода **90.8 % (24082/26524)** при
пороге 80 %; `knowledge_map_parser.dart` — **100 %**, `understanding_service.dart`
— 95.0 %. Подробно — `journal/generation-v3/verify-s3.md`.

**Ограничения:** вызов понимания не подключён к адаптерам/HTTP (контракт
`KnowledgeMapCaller`); якоря проверяются по принадлежности блоку запроса, но не
по offsets — это S5; кэш только в памяти до среза 7; дедуп единиц и пересчёт
`salience` по структуре — следующие шаги Understanding (ADR-050 §2).

---

## Генерация v3 — срез 2: журнал прогона, стейт-машина, порты (2026-11-27)

**Срез:** `TASK.txt` «Срез 2. Ledger, стейт-машина прогона, порты» (план
этапов — `docs/generation/ARCH.md`, BACKLOG, ADR-050; расхождение с BACKLOG S2
«Understanding/KnowledgeMap» — TASK.txt приоритетнее, толкования Q5–Q7).
**Факты старта:** ветка `main`, `HEAD = fe76629` (docs среза 1); baseline
`flutter test --no-pub --exclude-tags golden` — **2825 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/domain/generation/generation_ledger.dart` — `GenerationLedger` (суммарно)
  и `GenerationBatchLedger` (по партиям): `requested`, `generated`, `invalid`,
  `duplicates`, `accepted`, `remaining`. Неизменяемые значения, события через
  `record`/`withCause`/`markCause`, `replace`; `requested` — **сумма бюджетов**
  (`fromBudgets`, `fromPlan`), партии нумеруются подряд с 0, список неизменяем.
  Класс недобора — `ShortfallKind` с wire-кодами TASK (`exhausted_material`,
  `provider_error`, `truncated`, `validation_rejects`, `cancelled`);
  приоритет прогона — Q7, дубли в классе `validation_rejects` (Q5), у партии без
  событий `shortfall == null`.
- `lib/domain/generation/generation_run.dart` — стейт-машина прогона:
  `GenerationStage` (`planned → understanding → generating → validating →
  dedup → replenishing → ready | partial | failed | cancelled`),
  `GenerationRunState.advanceTo` с проверкой переходов,
  `InvalidGenerationStageTransition`, `GenerationStage.jobStatus` (SPEC A5:
  ready→done, partial→partial, failed→error, cancelled→cancelled, остальные —
  running). `ready`/`partial` достижимы только из `replenishing`; `failed` и
  `cancelled` — с любого незавершённого этапа.
- `lib/domain/generation/ports.dart` — `LlmPort` (один вызов на партию,
  `batchIndex`), `CardSink` (принятое пишется по ходу прогона), `ProgressSink`
  (этап + журнал), `Clock`, `KnowledgeMapCache<M>` (ключ — документ + хеш; тип
  карты — параметр, Q6). Этапы зависят только от портов.
- Guard `test/guards/architecture_test.dart` расширен: `lib/domain/` не
  импортирует `package:dio/` и `package:drift/` (ADR-050), +1 self-test.
- Старый конвейер, UI, схема БД и публичные типы провайдеров **не менялись**.

**Тесты (+38):** `test/unit/domain/generation/generation_ledger_test.dart` (21:
бухгалтерия, классы недобора, приоритет, DoD-property «Σ бюджетов ==
requested» на 200 случайных планах и «события не нарушают бухгалтерию»),
`generation_stage_test.dart` (11: канонический путь, DoD `generating → ready`
невозможно, полная матрица 10×10, `jobStatus`), `ports_test.dart` (5: порты
реализуются фейками без Dio/drift), +1 guard-тест Dio/drift в домене.
Красная фаза с assertion-level выводом — `journal/generation-v3/red-s2.txt`.

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **628 файлов, 0 changed**;
`flutter test --no-pub --coverage --exclude-tags golden` → **2863 passed + 17
skipped**, `exit 0`; покрытие рукописного кода **90.8 % (23860/26277)** при
пороге 80 %; `generation_ledger.dart` — **100 % (99/99)**. Подробно —
`journal/generation-v3/verify-s2.md`.

**Ограничения:** `ports.dart` — только контракты, исполняемых строк нет,
поэтому lcov его не измеряет (прецедент — `api_key_store.dart`, репозитории
портов); `generation_run.dart` — 94.7 %, непокрытыми остались прежние
`planWarnings` (к срезу не относятся). Класс недобора для дублей и приоритет
прогона — толкования Q5/Q7.

---

## Генерация v3 — срез 1: ContentModel документа (2026-11-27)

**Срез:** `TASK.txt` «Срез 1. ContentModel: Document → Section → Block с
якорями» (план этапов — `docs/generation/ARCH.md`, BACKLOG, ADR-050;
расхождение с BACKLOG S1 — `journal/QUESTIONS.md` Q3).
**Факты старта:** ветка `main`, `HEAD = fbdd1c3` (docs среза 0), `lib/` не
менялся с TASK 04; baseline `fvm flutter test --no-pub --exclude-tags golden` —
**2801 passed + 17 skipped**.

**Сделано (TDD, red → green):**
- `lib/api/generation/content_model.dart` — `Document`/`Section`/`Block`,
  `NoiseKind`. Инварианты проверяются в конструкторе `Document`: offsets точные
  (`text.substring(start, end) == text`), блоки не пересекаются, каждый блок
  целиком в одном разделе, разделы не пересекаются, иерархия замкнута.
  `block(id)`/`section(id)` — индексные карты (**O(1)**, без поиска подстроки),
  `blockAt(offset)` — двоичный поиск, `blocksOfSection`, `childrenOf`,
  `contentBlocks`/`noiseBlocks`, `contentLength`, `Document.empty` (скан или
  нечитаемый файл).
- `lib/api/generation/content_normalizer.dart` — `ContentNormalizer`: пробелы
  (NBSP, типографские, нулевой ширины), `ё→е`, кавычки, тире/дефисы, мягкий
  перенос. Якоря считаются по исходному тексту, сравнение — `Block.normalizedText`.
- `lib/api/generation/content_model_builder.dart` — `ContentModelBuilder`
  (`ParsedDocument → Document`, `buildFromOutcome`: ошибка файла → пустая модель
  без исключения) и `ContentNoiseDetector` (номер страницы, «Рис./Fig. N»,
  оглавление по заголовку раздела и по отточию с номером, колонтитул — строка,
  повторяющаяся в ≥2 разделах первой/последней). Блок = строка источника;
  границы разделов расширены до границ блоков («раздел не рвёт абзац»);
  иерархия — по нумерации заголовков (`1.` → 0, `1.1` → 1), скачок уровня
  сглаживается, разрыв нумерации делает раздел корневым.
- Парсеры и их публичные типы **не менялись**; генерация, LLM и схема БД не
  тронуты.

**Тесты (+24):** `test/unit/api/generation/content_model_test.dart` (13),
`content_normalizer_test.dart` (6), `content_model_parsers_test.dart` (5 фикстур
DoD: PDF, DOCX, PPTX, MD, скан без текстового слоя — offsets точные,
блок восстанавливается по id, раздел не рвёт абзац, скан → пустая модель).
Красная фаза с assertion-level выводом — `journal/generation-v3/red-s1.txt`.

**Гейты итогового снимка:** `flutter analyze --no-pub lib test` → **0 issues**;
`dart format --set-exit-if-changed lib test` → **623 файла, 0 changed**;
`flutter test --no-pub --exclude-tags golden` → **2825 passed + 17 skipped**
(+24 к baseline), `exit 0`. Подробно — `journal/generation-v3/verify-s1.md`.

**Ограничения:** `MaterialUnit` из BACKLOG S1 в этом срезе не создаётся (Q3);
подписи таблиц мусором не считаются (Q4); блоки строковые, склейка переносов
PDF в абзацы — задача следующих этапов. На первом полном прогоне
`settings_persistence_file_db_test.dart` упал `TimeoutException 30s` под
нагрузкой (файловая drift-БД в OneDrive) — отдельно и на повторном полном
прогоне зелёный.

---

## TASK 04 — импорт файлов, генерация, изображения, производительность (2026-11-27)

**Дата:** 2026-11-27 · **Итерация:** TASK 04 «Исправление импорта файлов,
генерации, изображений и производительности». Документы —
`journal/task04/import-audit/{audit.md,report.md}`, ADR-049
(`docs/decisions/ADR-049-file-import-and-truncated-response.md`). Прежние
документы TASK 04 (мобильный UX/UI) не перезаписывались.

**Старт:** ветка `main`, `HEAD = ddfdde0`, `git status` — только прежние
неотслеживаемые каталоги аудитов (`audit/`, `review_visual/`, …).
**Baseline:** `fvm flutter test --no-pub --exclude-tags golden` →
**2750 passed + 17 skipped**, `exit 0`.

**Первопричины (измерены по исходникам зависимостей и коду):**
1. **PDF на Android.** `PdfParser`/`PdfScanRenderer`/`PdfImageExtractor`
   вызывали `pdfrxInitialize()` без `tmpPath`; в `pdfrx_engine 0.9.1`
   не-Windows-ветка читает `Platform.environment['HOME']!`. В Android-процессе
   `HOME` не задан → `null check` **до** открытия документа →
   `unreadableFile` («Не удалось прочитать файл»). На Windows ветка
   `LOCALAPPDATA`, поэтому ни локально, ни в CI дефект не воспроизводился.
   Проверено по `android_file_picker 2.1.5`: выбранный файл уже копируется в
   кэш, `content://` до парсера не доходит — гипотеза о `content://` как
   первопричине не подтвердилась (устойчивости всё равно не было: URI без
   пути/ошибка чтения роняли весь выбор).
2. **Форматы.** `.ppt` отсутствовал в `DocumentFormat`; `.doc`/`.xls` давали
   общее «формат не поддерживается»; на Android MIME-фильтр `FileType.custom`
   скрывал `.md`/`.rtf`; ошибка пикера показывалась общей строкой.
3. **«Запрошено 50, получено 32».** Обрыв ответа по лимиту вывода
   (`finish_reason: length`/`MAX_TOKENS`/`max_tokens`) адаптер превращал в
   `GenerationException(truncated)` **до** разбора тела — все уже полученные
   карточки фрагмента выбрасывались, восстановление дробило лимит заново, а
   причина недобора не доходила до UI.
4. **Картинки.** Поиск был best effort, но исключение при разрешении
   изображений вне `findImage` могло выйти из цикла партии и оборвать запуск.
5. **Лента.** `FeedCardView` уменьшал фото (`max(96, min(160, h·0,24))`) против
   классики (`max(140, h·0,42)`); «рядом с текстом» включалось по ширине окна,
   а не карточки.
6. **Лаги.** `AnimatedBuilder` перестраивал всё содержимое карточки каждый
   кадр, `BoxShadow` пересчитывался каждый кадр, `Image.memory` декодировал
   оригинал 4K, `_FeedFace` ставил post-frame колбэк в `build`.

**Сделано (3 коммита):**
- `cb88425` `fix(import)`: `pdfium_bootstrap.dart` (`ensurePdfiumInitialized`
  с явным `tmpPath`, каталог из `path_provider` в main-изоляте),
  `withCacheDirectory` в парсерах/рендерере/экстракторе, guard
  `pdfium_android_cache_test`, материализация `content://` во временный файл +
  `releaseDocument`, коды `fileAccessDenied`/`corruptFile`/`passwordProtected`/
  `docFormatNotSupported`/`pptFormatNotSupported`, `.ppt` в форматах и пикере,
  `FileType.any` на мобильных, `ParserDiagnostics`, показ причины пикера.
- `cf4cf33` `fix(generation)`: `ProviderRawResponse.truncated` (4 адаптера),
  `CardsJsonExtractor.salvageCards`, `truncated/salvagedCards` в результате и
  ран-результате, `truncatedChunks`/`imageResolveFailures`, защищённый участок
  вокруг разрешения картинок, `GenerationDiagnostics.runSummary`/
  `partialResponse`, диалог «Создано меньше, чем запрошено» + строка
  предпросмотра об обрывах.
- `4c9605b` `fix(ui)`: `CardImageBudget.side` (общий бюджет для классики/ленты/
  тренировки, порог `cardWidth >= 760`), `RepaintBoundary` + `cacheWidth` в
  `CardImageView`, переворот без перестройки содержимого (`_showBack` по
  listener, transform-only `AnimatedBuilder`), тень только в покое, лента не
  планирует проверку переполнения каждый кадр.
- `docs`: ADR-049, `journal/task04/import-audit/{audit,report}.md`,
  `docs/generation-pipeline.md`, `KNOWN_LIMITATIONS` (L210–L218), `AGENTS.md`.

**Новые тесты:** `pdfium_android_cache_test` (guard), `pdfium_bootstrap_test`,
`formats_task04_test`, `generation_truncation_task04_test`,
`generation_task04_resilience_test`, `card_image_parity_test`,
`card_animation_performance_test`; обновлены `pdf_parser_test`,
`file_parsing_service_test`, `file_picker_document_gateway_test`,
`cards_json_extractor_test`, адаптерные тесты, ARB-тесты,
`generation_screen_test`, `order_batches_7_20_test`.

**Гейты итогового снимка:** `fvm flutter test --no-pub --coverage
--exclude-tags golden` → **2801 passed + 17 skipped** (+51 к baseline);
покрытие рукописного кода **90,8 % (23 484/25 868)** (порог 80 % пройден);
`fvm flutter analyze --no-pub lib test` → **0 issues**;
`fvm dart format --set-exit-if-changed lib test` → **0 changed**;
`fvm flutter build windows --release --no-pub` → `cardflow.exe`. Схема БД,
`schemaVersion`, `format_version` и FSRS-логика **не менялись**.

**Ограничения:** L210–L218 (нет Android-устройства для живой проверки PDF;
`.doc/.ppt` не поддерживаются осознанно; спасаются только закрытые карточки;
полноэкранный просмотр декодирует оригинал; тень выключена во время движения;
«Отмена» диалога недобора не сохраняет карточки; диагностика — debug-only).

**Push/CI:** push в `origin/main` выполнен по разрешению владельца
(`ddfdde0..5d0327a`, затем docs `495f6e9`). CI run
[`46000290063`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46000290063)
(`5d0327a`) — **9/9 job success** (`format + analyze`, `test` × 3 ОС,
`build desktop` × 3, `build mobile` Android + iOS), 14,3 мин; CI run
[`46002354163`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46002354163)
(`495f6e9`, docs-журнал) — **9/9 job success**.

---

## Предыдущая итерация (2026-11-26)

**Дата:** 2026-11-26 · **Итерация:** «Диагностика и фикс пайплайна генерации»
(`journal/fix-generation/{diagnosis,summary}.md`, ADR-048) — owner-note: на
Windows и Android генерация падает общей строкой «Не удалось получить карточки».
**Режим:** ИТЕРАЦИИ.

**Старт:** `HEAD = origin/main = f8cc926`, ветка `main`, `git status` — только
неотслеживаемые каталоги аудита. **Baseline:** `flutter test` **2739 passed +
16 skipped**. **Гейты итогового снимка:** `flutter test --coverage
--exclude-tags golden` → **2750 passed + 17 skipped** (+11 тестов), покрытие
рукописного кода **90,9 % (23160/25483)**; `analyze` 0;
`dart format --set-exit-if-changed lib test tool` 614/0;
`flutter build windows --release --no-pub` → `cardflow.exe` (98,1 с);
`flutter build apk --release --no-pub` → `app-release.apk` (101,3 МБ,
`versionName 1.0.1`, versionCode 2), `aapt2 dump permissions` →
**`android.permission.INTERNET`**. Схема БД/`schemaVersion`/`format_version` и
FSRS-логика не менялись.

**Причины (измерены, не гипотезы):**
1. **Android release.** APK 1.0.1 собран **без `android.permission.INTERNET`**
   (`aapt2`): `main`-манифест не объявлял разрешение, а debug/profile-манифесты
   в release не попадают. На Android в release не мог выполниться ни один
   сетевой запрос — генерация, поиск картинок, проверка ключа.
2. **Промпт/схема.** Production слал **`gen-ru-v8`**, хотя
   `systemPromptVersion` и схема ответа — **`gen-ru-v9`** (ADR-042): модель не
   получала контракт сторон изображений (`question_image_ids`/
   `answer_image_ids`/`image.side`).
3. **Общая строка вместо причины.** В `generation_jobs` после 2026-11-22 нет
   неудачных попыток: сбой шёл до/на первой записи журнала. `jobRepository.save`
   начального задания стоял **вне** `try`, а drift/SQLite-исключения (в т.ч.
   `SQLITE_READONLY`, L204) не переводились в доменный код — UI-catch `on Object`
   показывал общую строку.
4. **Запрос и парсинг исправны.** `tool/debug_generation.dart`: strict
   `response_format` DeepSeek → штатный `400` (194 Б) → запрос без схемы `200`
   (9166 Б) → `cards=10 rejected=0 rootInvalid=false`. Полный production-граф с
   настоящей drift-БД (копия), кэшем характеристик, калибровкой и реальным
   поиском картинок → `status=done cards=10 failures=0`; настоящий
   `GenerationScreen` на Windows (реальный secure storage, копия БД, сеть)
   запускает генерацию без общей ошибки.

**Сделано:**
- `INTERNET` в `android/app/src/main/AndroidManifest.xml` + guard
  `test/guards/android_manifest_internet_test.dart`; APK пересобран и проверен
  `aapt2`.
- Production переведён на `gen-ru-v9` во всех точках (`CardGenerationService`,
  `GenerationPlanBuilder`, `GenerationRequestEstimator`, `count_tokens` в
  пайплайне); тесты `card_generation_service_test` (v9 + блок сторон),
  `generation_plan_builder_test`, `generation_payload_bytes_test` обновлены.
- `GenerationErrorCode.storageUnavailable` + `GenerationFailureReason.storage`
  (`storage_unavailable`): `DriftGenerationJobRepository.save/jobById`,
  `DriftGenerationCardStore.existingContentHashes` и пайплайн
  (`storage_failure.dart`, `_unexpectedAsGeneration`) переводят сбои хранилища
  в доменный код; начальная запись задания внутри `try`; ARB
  `generationErrorStorageUnavailable`/`generationReasonStorage`; catch-all
  экранов генерации и повтора показывает причину и пишет в debug-диагностику
  только тип исключения (`GenerationDiagnostics.unexpectedFailure`).
- HTTP **402** — отдельный `GenerationErrorCode.insufficientBalance` и строка
  «Недостаточно средств на балансе провайдера. Проверьте баланс или ключ API»;
  401/403 остаются `invalidApiKey`. Widget-тесты экрана подтверждают: причина
  хранилища показывается вместо общей строки, сырой текст не утекает.
- `tool/debug_generation.dart` — постоянный инструмент: реальный запрос тем же
  промптом/параметрами, статус + сырое тело, production-разбор; ключ только из
  `DEEPSEEK_API_KEY`, не печатается.
- Live-тест `test/live/generation_pipeline_live_test.dart` (тег `live`,
  `CARDFLOW_LIVE_TESTS=1`) — production-пайплайн, тема «трансформаторы»,
  10 карточек; прогон: `status=partial cards=9 failures=0 prompt=gen-ru-v9`.
- Новые тесты: guard манифеста, storage-путь пайплайна (3), ошибка репозитория
  на настоящей readonly-БД, строки ARB хранилища, живой pipeline-тест.
  Диагностические временные тесты и `tool/debug_pipeline.dart` удалены.

**Коммиты:** `2bd24a3` (INTERNET в main-манифесте + guard), `931a7e8`
(production `gen-ru-v9`, `storageUnavailable` и понятные строки), `d4b594b`
(live pipeline + `tool/debug_generation.dart`), `b020c87`
(диагностика/ADR-048/STATE), `8a339c9` (UI-тесты причины), `f411fe9`
(HTTP 402 «нет баланса»), далее docs/CI.
**Push:** `f8cc926..127dd48` (ветка `main`, 2026-11-26). **CI:** run
[`45892725049`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/45892725049)
(`127dd48`) — **9/9 job success** (`format + analyze`, `test` × 3 ОС,
`build desktop` × 3, `build mobile` Android + iOS); artifact
`cardflow-android-release-apk` содержит APK с `INTERNET`.

---

**Дата:** 2026-11-25 · **Итерация:** «Фикс экспорта и сохранения настроек»
(`journal/fix-export-settings/diagnosis.md`, ADR-047) — два дефекта из
owner-note после установки 1.0.0. **Режим:** ИТЕРАЦИИ.

**Старт:** `HEAD = origin/main = 0d5446c`, ветка `main`, `git status` — только
неотслеживаемые каталоги аудита. **Baseline:** `flutter test` **2706 passed +
16 skipped**. **Гейты итогового снимка (`79fc764`):** `flutter test --coverage
--exclude-tags golden` → **2739 passed + 16 skipped** (+33 теста), покрытие
рукописного кода **90,2 % (24092/26703)**, всего 83,5 %; `analyze` 0;
`dart format --set-exit-if-changed lib test` 606/0;
`flutter build windows --release --no-pub` → `cardflow.exe` (58,8 с);
`flutter build apk --release --no-pub` → **`app-release.apk`
(106 177 646 Б, `ru.example.cardflow`, versionName **1.0.1**, versionCode 2)**.
Схема БД, `schemaVersion` и `format_version` не менялись; FSRS-логика не
менялась.

**Причины (измерены, не гипотезы):**
1. **Экспорт.** `FilePickerGateway.saveZipFile` вызывал `FilePicker.saveFile`
   **без** `initialDirectory` → нативный `IFileSaveDialog` стартовал в корне
   профиля (`C:\Users\piotr\`), Windows отвечал «У вас нет разрешения на
   сохранение файлов в этом месте». Воспроизведено на живой сборке.
2. **Настройки.** Падала **запись в SQLite**, а не JSON и не провайдер:
   `DriftRemoteException: SqliteException(8): attempt to write a readonly
   database` (`SQLITE_READONLY`). Каталог данных приложения в среде запуска
   запрещён к записи (зонд `PathAccessException … errno = 5`), ACL при этом
   даёт пользователю `FullControl`. Код записи редизайн не менял: в
   `settings_screen.dart` (`3967d20`) изменилась только панель разделов;
   `app_providers.dart` не менялся вовсе. Контрольный опыт с доступным
   каталогом: `daily_new_limit` 20 → 21 в UI **и** в
   `app_settings.value_json` — проводка исправна.

**Сделано:**
- **Экспорт:** каталог по умолчанию `getDownloadsDirectory()` → «Документы» →
  `null` (только desktop; на мобильных SAF), `FileSystemException` из плагина и
  из дописывания → `ArchiveException(ArchiveErrorCode.writeDenied)` → строка
  ARB «Нет прав на запись в эту папку. Выберите другую»; заголовок диалога
  локализован («Сохранить ZIP-архив колоды» вместо «Save File», находка F12).
- **Настройки:** `SettingsDiagnostics` (debug-only: тип, текст drift/SQLite,
  8 кадров стека) через `settingsDiagnosticsProvider`;
  `classifyAppSettingsWriteFailure` + `AppSettingsWriteException`
  (`writeDenied`/`unknown`, блокировка БД намеренно не `writeDenied`);
  экран показывает «папка данных приложения недоступна для записи» вместо
  бессмысленного «попробуйте ещё раз»; интеграционный тест на **файловой**
  drift-БД (изменение → save → переоткрытие → read).

**Проверки:** unit/widget — `file_picker_gateway_test` (+13: initialDirectory,
порядок каталогов, откаты резолвера, `FileSystemException → writeDenied`,
заголовок), `deck_screen_test` (русская строка вместо системного текста),
`settings_screen_test` (отдельная строка при отказе), новые
`app_settings_write_error_test` (включая настоящую readonly-БД через драйвер),
`settings_persistence_file_db_test`, `settings_diagnostics_test`. Красные фазы
с выводом — `journal/fix-export-settings/red-{export,settings}.txt`.
Живая release-сборка: диалог открывается в **Downloads** с заголовком
«Сохранить ZIP-архив колоды» и именем `Электротехника.zip`; изменение
настроек при запрещённом каталоге показывает строку о правах; при доступном —
сохраняется (снимки в `journal/fix-export-settings/screenshots/`).
Не ослаблен ни один тест.

**Коммиты:** `4494a49` (red экспорт), `c76290f` (red настройки), `28f0dcd`
(fix экспорт), `0c2fb65` (fix настройки), `63406ab` (контракт ARB),
`ec9e377` (docs/ADR-047), `d0d3b1a` (версия 1.0.1+2), `d60bb7d` (polish),
`79fc764` (guard + версия в тесте из контракта), далее docs/STATE.
**Push:** выполнен 2026-11-25, `0d5446c..79fc764` (ветка `main`).
**CI:** run
[`45678359533`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/45678359533)
(`79fc764`) — **9/9 job success** (`format + analyze`, `test` × 3 ОС,
`build desktop` × 3, `build mobile` Android + iOS); artifact
`cardflow-android-release-apk` (50 137 605 Б zip, APK 106 177 646 Б).
Журнальный коммит `03a6249` — run
[`45683524007`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/45683524007),
также **9/9 job success**.
Предыдущий прогон (`45671962176`) упал на **одном** тесте — жёсткий `'1.0.0'`
в `settings_screen_test` после выпуска 1.0.1+2; закрыто `79fc764`.
**Известный локальный нюанс:** `flutter build apk` после `flutter test`
переиспользует `GeneratedPluginRegistrant.java` с dev-плагином
`integration_test` и падает на javac; лечится удалением этого
(неотслеживаемого, регенерируемого) файла перед сборкой — в CI не
воспроизводится.

**Открытые ограничения:** L204 (при отказе прав приложение не самолечится:
причина в debug-логе и адресная строка в UI, но БД не переносится), L205
(живая запись ZIP-файла в ограниченной сессии агента невозможна — диалог и
путь проверены снимком, запись байтов — unit-тестами). Прежние L198–L203
(TASK 04) остаются. **Следующий шаг:** ручная приёмка патча владельцем
(экспорт в «Загрузки» и изменение настроек на его машине/телефоне).

---

## Предыдущая итерация

**Дата:** 2026-11-25 · **Итерация:** «Фикс мобильного Empty State»
(`journal/mobile-empty-state/summary.md`) — owner-note после установки APK: блок
«ИИ не настроен — …» на главном экране на телефоне сжимался в колонку по одной
букве, кнопка «Настроить ИИ» стояла сбоку.
Локальные гейты: `flutter test` **2689 passed + 16 skipped**, покрытие
**90,8 % (22848/25171)**, `analyze` 0, `dart format` 594 файла / 0 changed,
`flutter build windows --release` → `cardflow.exe` (69,1 с).
Схема БД, `schemaVersion` и `format_version` не менялись. **Режим:** ИТЕРАЦИИ.

**Первопричина (измерено):** `Row` из «`Icon` + `Expanded(Text)` + `TextButton`»
отдаёт кнопке неделимую ширину, а `Expanded` — остаток: на 390×844 тексту
оставалось **36,8 px** (42 строки, ~2 символа), на 360×800 — **6,8 px** (77 строк,
по одной букве), при кегле 150 % — **`RenderFlex overflowed by 53 pixels`**.
Второй вклад — hero-панель `AppEmptyState` с отступом 40 px с каждой стороны
(80 из 390 px на пустоту).

**Сделано:** блок на ширине < 600 px (`AppSizes.mobileBreakpoint`) — `Column`:
текст на всю ширину, действие под ним по левому краю; десктоп сохраняет `Row`.
`AppEmptyState` на мобильной ширине — 20 px по горизонтали, 24 по вертикали
(контент на 390 px: 278 → 318 px). Плашка получила внутренний отступ 12 px.
Новый тест `test/widget/decks/decks_mobile_empty_state_test.dart` (+8): кнопка
под текстом на 390 px, отсутствие overflow на 360×800 и при кегле 150 %,
горизонтальный `Row` на 1440×900, отступы панели ≤ 20 px. Тем же правилом
исправлен найденный аудитом `PrimaryProviderBanner` (тот же `Row` на том же
экране: текст 146 px при 390 px и 78,6 px при кегле 150 %) — +3 теста в
`test/widget/settings/provider_audit_test.dart`. Скриншоты 360×800,
390×844 и 1440×900 (реальные Inter + MaterialIcons) — в
`journal/mobile-empty-state/`. Урок о шрифтах/`setSurfaceSize`/`toImage` —
ретроспектива в `AGENTS.md`.

**Следующий шаг:** итерация закрыта локально; на 360×800 третье действие
«Импорт» требует короткой прокрутки (на 390×844 экран помещается целиком).
Открытые ограничения релиза — `audit/FINAL_IMPLEMENTATION_REPORT.md` §11
(реальные мобильные устройства, screen reader, живой поиск картинок, нативные
диалоги), P2-04 частично, APK подписан debug-ключом.

**Push и CI:** `9bb160e..37894ad` (тест red-фазы `1104519`, фикс `e10fe70`,
docs `0b52c0e`, фикс баннера `a0aaf3e`, скриншот `37894ad`) → run
[`45619796606`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/45619796606)
(`37894ad`) — **9/9 job success** (`format + analyze`, `test` × 3 ОС,
`build desktop` × 3, `build mobile` Android + iOS). Предыдущий прогон
(`45617686487`) отменён `concurrency` при следующем push — ожидаемо по
ретроспективе 7.6.

## История прошлых шагов (ниже — до 2026-11-25)

**Дата:** 2026-11-25 · **Итерация:** «Релиз v1.0.0»
(`journal/release-1.0.0/summary.md`) — версия `1.0.0+1`, Windows-артефакт
собран, CI собирает Android **release**-APK и публикует его в Artifacts.
Локальные гейты на релизном снимке: `flutter test` **2678 passed + 16 skipped**,
`analyze` 0, `dart format` 598 файлов / 0 changed,
`flutter build windows --release` → `cardflow.exe` (FileVersion `1.0.0+1`).
Схема БД, `schemaVersion` и `format_version` не менялись. **Режим:** ИТЕРАЦИИ.

**Push и CI релиза:** коммит `7e975bf` (`chore(release): prepare v1.0.0`),
тег `v1.0.0`; `origin/main` `36f8738..7e975bf` → run
[`45603871350`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/45603871350)
(`7e975bf`) — **9/9 job success**; artifact `cardflow-android-release-apk`
(APK `app-release.apk`, 50 050 015 Б). Windows-артефакт локально:
`build\windows\x64\runner\Release\cardflow.exe` (`FileVersion 1.0.0+1`).

**Следующий шаг:** релиз v1.0.0 закоммичен и помечен тегом `v1.0.0`;
открытые ограничения — `audit/FINAL_IMPLEMENTATION_REPORT.md` §11 (реальные
мобильные устройства, screen reader, живой поиск картинок, нативные диалоги)
и частично закрытая P2-04 (пункт «Найти колоду» в панели остаётся действием
по AGENTS.md); APK подписан debug-ключом — для Google Play нужен upload-ключ.

**Дата:** 2026-11-25 · **Итерация:** «аудит 2.0 — доработка по 46 находкам»
(`audit/FINAL_IMPLEMENTATION_REPORT.md`) — **завершена локально**: переработан
экран изучения карточек (типографика 34/28 px, ответ 0,88×, повтор 0,74×,
картинка в фиксированном слоте, прокрутка с подсказкой), добавлен порог
релевантности авто-подбора изображений (`lib/domain/generation/image_relevance.dart`),
после импорта есть путь назад, сетка колод получила компактный список, первый
запуск — приветствие, генерация — широкую колонку и пресеты количества,
провайдеры/настройки/статистика/квизы приведены к дизайн-системе, добавлено
жирное начертание OpenDyslexic. Схема БД и `schemaVersion` не менялись.
Гейты: `flutter test` **2678 passed + 16 skipped**, `analyze` 0,
`dart format` 0 changed, `flutter build windows --release` — ок.

**Дата:** 2026-11-21 · **Итерация:** `7.20` «Заказ карточек и партии ответа»
(`journal/iteration-7.20/summary.md`) — **завершена локально, push/CI ниже**:
заказ больше не ограничивается ни мягкой ёмкостью материала, ни бюджетом одного
ответа (ADR-043). 40 карточек при вместимости 16 → 3 партии 16/16/8, сумма 40;
нехватка материала — отдельный статус «материала хватает примерно на M из N»;
технический предел — число партий. Схема БД и `schemaVersion` не менялись.
**Режим:** ИТЕРАЦИИ.

**Следующий шаг:** итерация 7.20 закрыта; открытые ограничения — L194–L196
(«авто» без разделов = одна партия, эвристичность `estimatedCapacity`,
сравнение заполненных и сбалансированных партий на живых прогонах).

**Push и CI 7.20:** `0d3c35b..02bf726` (audit `1e7a327`, red `4952867`, feat
allocator `208ffb7`, feat партии/предупреждения `1f1df1a`, fix top-up `56dc93c`,
docs `389f358`, fix ревью `6bf7889`, журнал `02bf726`) → run
[`44936474031`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44936474031)
(`02bf726`) — **9/9 job success** (`format + analyze`, `test` × 3 ОС,
`build desktop` × 3, `build mobile` Android + iOS). Журнальный коммит `2196e17`
(эта запись) → run
[`44937971970`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44937971970)
— также **9/9 job success**.

## Итерация 7.20 — заказ и партии (2026-11-21)

**Задача:** пользователь запросил 40 карточек, а план сообщал «может выдать 32:
бюджета модели не хватает на весь заказ». Ограничение вывода должно
ограничивать **одну** партию, но не общий заказ; при необходимости приложение
само делит генерацию на последовательные партии.

**Факты старта:** `git status --porcelain` → пусто; `HEAD = origin/main =
0d3c35b`; baseline — полный набор зелёный (7.19), `analyze` 0.

**Первопричина:** `CardAllocator.allocate` зажимал сумму заказа мягкой ёмкостью
материала (`min(requested, Σcapacity)`), а `PlanWarningCode.requestedAbovePlan`
объяснял это бюджетом модели. Бюджет вывода в этой арифметике не участвовал:
зонд на `GenerationPlanBuilder` показал одинаковый «achievable» при
`maxOutputTokens` 2 000/8 192/64 000. «16 на ответ» из задания —
`cardsFor(8192 − 2048) = 16`. Аудит — `journal/iteration-7.20/audit.md`.

**Сделано (ADR-043, TDD):**
- мягкая ёмкость материала — предпочтение распределения; остаток заказа
  распределяется по весам точно (`Σ planned == requestedCards`);
- `estimatedCapacity`/`materialLimited` и
  `PlanWarningCode.materialCapacityBelowRequested` вместо ложной причины;
- партии заполняются до вместимости (`batchCount`/`batchSizes`,
  `batchSizesFor` для раскладки изображений); технический предохранитель числа
  партий (`maxChunks`) до построения списка;
- резерв оценки — по максимальной партии; дополнительная партия
  перераспределения недостачи — не больше вместимости ответа;
- UI: «Запрошено: N карточек», числа плана и распределение в «Подробнее»,
  фактически созданное количество при исчерпании материала.

**Тесты (+47):** `card_allocator_soft_capacity_test.dart` (21),
`output_batching_7_20_test.dart` (26), `card_order_plan_7_20_test.dart` (18),
`card_order_batches_flow_7_20_test.dart` (6), `order_batches_7_20_test.dart` (5);
обновлены ожидания, фиксировавшие дефект, — с комментарием причины.

**Ревью (снимок `6bf7889`, L35):** high/critical нет; R1–R3 (medium) и R4–R5
(low) закрыты fix-коммитом `6bf7889` с тестами; `review.md`.

**Гейты (2026-11-21):** `gen-l10n` ок; `dart format` 567/0; `analyze` — No
issues; полный набор **2534 passed + 16 skipped + 0 failed**; покрытие
**91.5 % (20294/22174)**; `build windows --release` → `cardflow.exe` (62,3 с);
Windows smoke — **All tests passed!** (11 с). Живых API-запросов нет.

## Итерация 7.19 — изображения: первопричина и две стороны (2026-11-21)

**Задача:** установить, почему одинаковая абстрактная картинка появляется на
разных карточках, устранить механизм подмены; реализовать независимые
изображения вопроса и ответа (выбор ИИ, редактор, отображение, совместимость).

**Факты старта:** `git status --porcelain` → пусто; ветка `main`;
`HEAD = origin/main = 16766f8`; baseline **2365 passed + 16 skipped**,
`analyze` 0. Красная фаза `287eb29` — assertion-level: production-проводка
сохранила нарисованный PNG 22 906 Б вместо пустого медиа; `CardImageView` на
обратной стороне.

**Первопричина №1:** `GenerationPipeline._placeholderOrNothing` +
`PlaceholderImageGenerator` рисовали декоративный PNG (градиент, круги,
полосы, иконка `diagram` = оси и столбики) при любой неудаче привязки
изображения и сохраняли его как обычное медиа (`media`, файл,
`<path>.meta.json`, `isPlaceholder`). Палитра — `contentHash % 8`, поэтому
карточки выглядели одинаково. Промпт v8 требовал картинку каждой карточке;
`main.dart` ретраил заглушки при старте. Фактическая БД: **80 из 207** медиа —
заглушки, 68 `kind=diagram`, 15 визуальных групп (крупнейшая — 16 карточек).

**Первопричина №2:** плоский `mediaIds` + `CardContentView`, берущий
`mediaIds.first` независимо от стороны; схема v8 не давала модели выбрать
сторону. Фактическая карточка владельца (сценарий B) показывала PNG из PDF с
искомой формулой на лицевой стороне.

**Сделано (ADR-041/042, TDD):**
- Заглушки: генератор удалён; pipeline не создаёт изображения; явные пометки
  (`imageIdUnknown`, `imageNotFound`, `imageInvalid`); `PlaceholderMediaPurger`
  удаляет старые заглушки при старте; фоновый ретрай удалён; проверка
  сигнатуры/MIME до записи; `MediaIntegrityChecker` + `tool/media_integrity_report.dart`.
- Стороны: `CardMediaSides` (media_json v2), `Card`/`CardDraft` с двумя
  коллекциями и порядком; схема ответа v9 (`question_image_ids`,
  `answer_image_ids`, `image.side`, совместимость v5–v8); промпт `gen-ru-v9`
  (v8 сохранён дословно); pipeline разрешает сторону из каталога фрагмента и
  внешний поиск только для выбранной стороны; Occlusion — общий холст.
- UI: `CardContentView` по стороне, явные состояния «нет файла»/«ошибка
  декодирования» с повтором (классика/лента/тренировка/«Тест»/«Ввод»/«Верно-
  неверно»); редактор двух сторон (добавить/удалить/заменить/порядок/перенос,
  несколько изображений); предпросмотр показывает обе стороны; живая карточка
  генерации — только изображения вопроса (ревью R1).
- Совместимость: legacy-массив → сторона вопроса; старые архивы без сторон;
  экспорт/импорт с `question_media_ids`/`answer_media_ids`; перезапуск приложения.

**Тесты (+36 к baseline):** `image_sides_7_19_test.dart` (5), `image_placeholder_red_7_19_test.dart`
(1, регрессия production-проводки), `image_side_selection_test.dart` (12),
`card_media_sides_test.dart` (13), `card_media_sides_data_test.dart` (10),
`media_integrity_test.dart` (8), `card_sides_display_test.dart` (8),
`card_form_sides_test.dart` (6), плюс A11 в pipeline-тестах и правки схемных
тестов. Ни один существующий тест не ослаблен; тесты заглушек 7.14 заменены
тестами их отсутствия (ADR-041).

**Ревью (снимок `6486b28`, L35):** high нет; R1/R2 (medium) закрыты fix-коммитом
с тестами — утечка answerMedia в живую карточку генерации и неработающий
«Повторить» в сессиях; R3/R4 (порядок «хранимое ↔ новое», расширение WebP)
исправлены; R5–R7 — L188–L193. Legacy-сторона: безопасная политика ADR-042
(стимул — вопрос, остальное — ответ). `review.md`.

**Гейты (2026-11-21):** `gen-l10n` ок; `dart format` 566/0; `analyze` — No
issues; полный набор **2425 passed + 16 skipped + 0 failed**; покрытие
**91.5 % (20177/22060)**; `build windows --release` → `cardflow.exe` (61,8 с);
Windows smoke — **All tests passed!** (11 с). Живых API-запросов нет.

## Итерация 7.18.3 — мультимодальный подсчёт и честный бюджет (2026-11-21)

**Задача:** закрыть блокирующий дефект 7.18 — `count_tokens` не видел
мультимодальный материал; развести число провайдера, оценку и резерв; не
превращать неизвестный Vision в `false`; честно показывать неизвестный
`max_request_bytes`. Без новой архитектуры.

**Факты старта:** `git status --porcelain` → пусто; ветка `main`;
`HEAD = origin/main = 8332df2`; baseline **2340 passed + 16 skipped**,
`analyze` 0. Красная фаза `cac4586` — 16 assertion-level падений
(`red-7.18.3.md`).

**Найдено и исправлено (каждая — отдельным коммитом с регрессионным тестом):**
1. F1 (high) — Gemini-конверт `generateContentRequest` без `model` в форме
   `models/<id>`: endpoint отвечает 400, любой Gemini exact-подсчёт молча
   деградировал к оценке `72d8e3e`;
2. F2 (medium) — запрос только из вложений: `_countedUserContent` без строк
   «Файл: <имя>» → native-число занижено `cf3a741`;
3. F3 (medium) — предпросмотр и production получали разные аккаунты по
   Vision (`copyWith` только при запуске) `72d8e3e`;
4. F4 (medium) — `KNOWN_LIMITATIONS.md`: блок L173–L178 стоял **до** заголовка
   и слипался с ним — структура исправлена, L174 снят, L163/L176 обновлены,
   добавлены L179–L185.

**Реализация (§2–§5):**
- `RequestTokenCounter.count(..., attachments)`; Anthropic — base64
  `image`/`document`-блоки, Gemini — `generateContentRequest` c
  `model`/`systemInstruction`/`contents[].parts.inlineData`; тела собираются
  теми же `anthropicUserContent`/`geminiParts`, что production. PDF —
  document/inlineData `application/pdf`.
- `exactTokenCacheKey` включает digest байтов, MIME, подпись части, версию
  формы; изменённая картинка → новый ключ. `_countedImageTokens` удалён:
  изображения входят в число провайдера.
- `NativeInputCount` + `RequestBudget`: `nativeInputTokens`,
  `estimatedExtraTokens`/`components`, `marginTokens`, `effectiveBudgetTokens`;
  `exact` только при нулевой добавке (Gemini `responseSchema` — отдельная
  оценка, mixed → `estimated`, запас 10 %). 3 %/10 % не менялись.
- UI «Подробнее»: отдельные строки «Число провайдера», «Оценка добавки»,
  «Резерв бюджета», «Плановый бюджет»; предупреждения плана локализованы.
- `ModelLimits.imageInputSupport` (3 состояния), `ModelCapabilities.supportsVision`
  стал `bool?` + `visionSource`; unknown → отправка + `imagesVisionUnconfirmed`,
  подтверждённое false — прежнее поведение; `max_request_bytes` в
  `unknownFields`/«Неизвестные лимиты».

**Новые тесты (+25):** `request_token_counter_multimodal_test.dart` (5),
`token_breakdown_test.dart` (5), `unknown_vision_and_limits_test.dart` (8),
`generation_exact_tokens_test.dart` (10, из них +4 и 1 новый сценарий),
`generation_plan_details_test.dart` (+3), `generation_screen_test.dart` (+1),
`request_token_counter_test.dart`, `model_capabilities_test.dart` и
интеграционные Vision-сценарии — обновлены под новый контракт.

**Гейты (2026-11-21):** `gen-l10n` ок; `dart format` 550/0; `analyze` — No
issues; полный набор **2365 passed + 16 skipped + 0 failed**; покрытие
**92,1 % (19743/21437)**; `build windows --release` → `cardflow.exe` (66,2 с);
Windows smoke — **All tests passed!** (11 с). Живых API-запросов нет.
Подробно — `verify-7.18.3.md`, ревью — `review-7.18.3.md`, семантика
провайдеров — `discovery-7.18.3.md`.

**Push и CI:** `8332df2..1e32ee6` (6 коммитов итерации, включая red-фазу) →
run [`44909643704`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44909643704)
(`1e32ee6`) — **9/9 job success** (`format + analyze`, `test` × 3 ОС,
`build desktop` × 3, `build mobile` Android + iOS). Итоговый HEAD фиксируется
строкой ниже после docs-коммита с этими результатами.

## Итерация 7.18.2 — финальный аудит 7.18 (2026-11-21)

**Задача:** заключительная проверка соответствия `docs/prompts/iteration-7.18.md`
без новой архитектуры и без изменения работающего кода там, где дефекта нет.

**Факты старта:** `git status --porcelain` → пусто; ветка `main`;
`HEAD = origin/main = 170a413`; baseline **2302 passed + 16 skipped**,
`analyze` 0; красная фаза — 15 assertions (`red-7.18.2.md`).

**Найдено (5 high/medium, каждая — отдельный fix-коммит + регрессионный тест):**
1. F1 (high) — текст каталога `<images>` не входил в `D`: `catalogTokens = 0`,
   `materialTokens`/`inputTokens` занижены `b9b294a`;
2. F2 (high) — `count_tokens` считает только текст, конвейер подставлял его как
   весь вход → стоимость изображений = 0 `fe47d5a`;
3. F3 (high) — `requestBytes` плана без обвязки (промпт/схема/JSON, +29 КБ) и
   без проверки фактического тела: 34,7 МБ уходили при лимите 20 МБ `eb616f8`;
4. F4 (medium) — `isReasoningModel` терялся в проекции, резерв рассуждения не
   вычитался из партии `76b93e7`;
5. F5 (medium) — UI не показывал `supportsImageInput`; `copyWith` терял
   `visionConfigured`, каталог перекрывал явный Vision `55747b5`.

Плюс `257409b` — каталог и резерв рассуждения в «Подробнее»; `4642bf1` —
формат/импорт.

**Новые тесты (+38):** `image_catalog_budget_test.dart` (6),
`generation_payload_bytes_test.dart` (7, включая Anthropic и T5),
`reasoning_reserve_test.dart` (5), `generation_exact_tokens_test.dart` (+1),
`model_discovery_errors_test.dart` (14 — зелёные до правок),
`model_capability_section_test.dart` (+3), `generation_screen_test.dart` (+1),
`model_capability_settings_test.dart` (+1), `generation_plan_details_test.dart` (+1).

**Гейты (2026-11-21):** `gen-l10n` ок; `dart format` 546/0; `analyze` — No
issues found; полный набор **2340 passed + 16 skipped + 0 failed** (baseline
2302+16); покрытие **92,0 % (19581/21286)**; `build windows --release` →
`cardflow.exe` (69,6 с); Windows smoke — **All tests passed!** (11 с).
Живых API-запросов нет. Подробно — `verify-7.18.2.md`, архитектура — §5
`summary-7.18.2.md`, discovery-таблица — `discovery-7.18.2.md`.

**Push и CI:** `170a413..df4c29d` (8 коммитов) → run
[`44900761883`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44900761883)
(`df4c29d`) — **9/9 job success** (`format + analyze`, `test` × 3 ОС,
`build desktop` × 3, `build mobile` Android + iOS). Итоговый HEAD фиксируется
строкой ниже после docs-коммита с этими результатами.

## Итерация 7.18.1 — закрытие остатков 7.18 (2026-11-21)

**Задача:** заключительный аудит соответствия `docs/prompts/iteration-7.18.md`
и закрытие обязательных пробелов без новой архитектуры.

**Факты старта:** `git status --porcelain` → пусто; ветка `main`;
`HEAD = origin/main = d66b0ff`; baseline `fvm flutter test --no-pub
--exclude-tags golden` → **2256 passed + 16 skipped**, `analyze` 0.

**Аудит отчёта 7.18:** кроме заявленных L156/L159/L160/L161 найдено:
production-сервис слал `gen-ru-v7` (high), каталог `<images>` не входил в
`requestBytes`, recovery менял только ярлык стратегии, сброс терял Vision,
«Подробнее» брало лимиты исходного аккаунта.

**Сделано (TDD, red → green, отдельные коммиты):**
- `4072f4e` — prompt-only через `GenerationChunkPlanner`/`InputPlanner`/
  `OutputBatchPlanner`; `PromptOnlyPlanner` удалён; тема — в обвязке каждого
  запроса, разделов нет.
- `e30562a` — production и builder по умолчанию шлют `gen-ru-v8`.
- `c007328` — `RequestTokenCounter.supports` + `ProtocolRequestTokenCounter`,
  один подсчёт на план, `ExactTokenCountCache` (sha256 содержимого), ошибка →
  оценка, `InputAccuracy`/`inputTokenSource` в `InputPlan`; Anthropic `tools`,
  Gemini `generationConfig`; `<part>1 из 0</part>` убран.
- `0e72b61`, `bd99ace` — recovery: 413/подтверждённый 400 → части ≤0.8
  бюджета; wholeDocument → fragmented с реальными частями/focus; остальные
  партии части делятся заранее; ≤3 операций на запрос; прочие 400/401/403 без
  переплана; `bodyBytes` включает каталог.
- `c646c61` — `max_input_tokens`/`capabilities_configured_at` в JSON v2,
  `userConfigured` с датой, UI «Изменить»/«Сбросить», тест применения на экране
  провайдеров.
- `39ade40` — `GenerationPlanDetails` («Подробнее»), `buildRunPlan` — единая
  точка предпросмотра и конвейера, калиброванный builder, лимиты из кэша.
- `0e42437` — discovery: DeepSeek `input_modalities`, Anthropic
  `capabilities.image_input/pdf_input`, Moonshot `supports_image_in/reasoning`,
  Ollama семантика `unknown`.
- `6b374d7`, `419b625`, `9f42da6`, `bd99ace`, `50ca263` — фиксы ревью:
  каталог в байтах запроса, Vision при сбросе, лимиты выбранной модели,
  реальные части recovery, ARB без латиницы.

**Гейты:** `gen-l10n` ок; `dart format` **542/0**; `analyze` **0**; полный
набор → **2302 passed + 16 skipped + 0 failed**; покрытие **91.7 %
(19433/21185)**; `build windows --release` → `cardflow.exe` (65,8 с); Windows
smoke → **All tests passed!** (11 с). +46 тестов net, 0 ослаблений.

**Журнал/ревью:** `journal/iteration-7.18/{summary,verify,review}.md`
(разделы 7.18.1); `KNOWN_LIMITATIONS.md` L154–L173; `docs/generation-planning.md`
§9; ADR-039 §6a. Находки ревью: high R1 и medium R2–R11 закрыты
регрессионными тестами; открытых high/medium нет.

## Итерация 7.18 — планирование генерации (фаза 0, 2026-11-20)

**Задача:** планировать генерацию по реальным характеристикам модели с
источником каждого числа, по фактическому размеру запроса и по заказанному
числу карточек; три решения независимы (вход / распределение / партии).

**Факты старта:** `git status --porcelain` → только
`?? docs/prompts/iteration-7.18.md`; `HEAD = ab57f17`, ветка `main` (в шапке
STATE было `REDESIGN 2`, старт `c50dafe` — HEAD на 5 коммитов новее: визуальный
QA и независимое ревью редизайна). Каталога `journal/iteration-7.18/` не было →
фаза 0. Baseline: `fvm flutter test --no-pub --exclude-tags golden` →
**2193 passed + 16 skipped + 0 failed** (3:55, сводка
`journal/iteration-7.18/baseline-test.txt`); `fvm flutter analyze --no-pub` →
**No issues found (95,3 с)**. Первый `analyze` без `--no-pub` завис на
`pub get --example` (L64 подтверждён; зависшие процессы остановлены).

**Аудит:** `journal/iteration-7.18/audit.md` — карта цепочки, ответы на §2.5,
таблица «понятие → класс», 12 находок, противоречия задания с кодом
(`gen-ru-v7` уже занят → новый промпт `gen-ru-v8`; `tokensPerCard` 1024 → 300 по
§3.4; предпросмотр плана строится вторым вызовом builder-а; D.1 заменяется
формулами §3.4), предложенный план и номера ADR-039/ADR-040.

**Итог (2026-11-21):** ADR-039 (происхождение/discovery/кэш) и ADR-040
(whole-document-first, распределение, партии, `gen-ru-v8`) реализованы TDD;
red-фаза `f191375`, коммиты по слоям. Характеристики: `Sourced<T>`,
`ModelLimits`, слоистый резолвер, discovery по протоколам, JSON v1
`generation.model_capabilities` (TTL 7 дней), сервис обновления; нативный
`count_tokens` Anthropic/Gemini + exact-путь (в конвейер не подключён — L156).
План: независимые Input/Card/Batch, `inputPlan`/`allocation`, стабильный
префикс сообщения и стабильные display-id изображений. Конвейер: focus/part/
already_created/outline, исчерпание разделов и однократное перераспределение,
почти-дубли триграмм ≥0.85, калибровка `generation.calibration` v1,
`chunk_count` = части входа. UI: блок «Характеристики модели» (источник/дата,
refresh/reset). Гейты: **2256 passed + 16 skipped**, analyze 0, format 533/0,
покрытие **91.7 %**, Windows release `cardflow.exe` (`verify.md`); ревью —
`review.md` (high/critical нет, R1/R2 закрыты `ddc0946`). Ограничения
L154–L161. Живых API-запросов не было.

План, матрица экранов, дизайн-система, визуальный QA и приёмка REDESIGN 2 —
`journal/redesign/03_IMPLEMENTATION_PLAN.md`, `01_SCREEN_MATRIX.md`,
`02_DESIGN_SYSTEM.md`, `04_VISUAL_QA.md`, `05_ACCEPTANCE.md`; решение —
ADR-038.

## REDESIGN 2 — этапы A–C (2026-11-19)

**Задача:** перенести макет `redesign/2` (Gemini/Stitch) в существующий
Flutter-UI целиком, сохранив домен, данные, API, маршруты и все сценарии.

**Факты старта:** `git status --porcelain` → только `?? redesign/`;
`HEAD = c50dafe`, ветка `main`. Baseline: `analyze` — 0; тесты —
**2176 passed + 16 skipped + 1 failed**. Единственный красный —
`test/guards/no_secrets_test.dart`: guard находил ключеподобную строку
(`sk-ant-…`) в **неотслеживаемом** снимке дизайна
`redesign/2/public/assets/aistudio/Paste_…`; снимок очищен
(`sk-ant-REDACTED`), guard не ослаблен — тест зелёный. Прогоны — только
с `--no-pub` (L64).

**Сделано (этап A — дизайн-система):**
- `lib/ui/theme/app_tokens.dart`: палитра light/dark из макета, радиусы,
  отступы, размеры оболочки, тени, длительности; ADR-038.
- `lib/ui/theme/app_typography.dart`: Inter (переменный, SIL OFL,
  `assets/fonts/Inter-Variable.ttf` + `OFL-Inter.txt`), шкала макета,
  tabular-цифры.
- `lib/ui/theme/app_theme.dart` переписан: явные роли `ColorScheme` (не
  fromSeed), компонентные темы Material (кнопки, поля, чипы, диалоги,
  листы, снекбары, меню, сегменты, переключатели, слайдеры, tooltip);
  повышенный контраст — `fromSeed(contrastLevel: 1)`, динамический цвет и
  шрифт дислексии сохранены.
- `lib/ui/components/`: `app_layout.dart` (страница/шапка/ширина),
  `app_surfaces.dart` (панель, секция, KPI, чип, бейдж, прогресс, пусто,
  ошибка, скелетоны), `app_dialogs.dart` (диалог/лист по правилу ADR-036).

**Сделано (этап B — оболочка):** `app_shell.dart` переписан: постоянная
панель 240 px + верхняя панель 56 px (≥1024), Drawer <1024;
`app_sidebar.dart` (логотип, поиск, 5 пунктов, реальный остаток повторений),
`app_top_header.dart` (крошки, «Новая карточка» с реальным выбором колоды,
настройки). `NavigationBar`/`NavigationRail` удалены (ADR-038); все
19 маршрутов доступны. Новые провайдеры: `allDeckSummariesProvider`,
`totalDueCardsProvider`, `decksSortProvider`, `decksViewModeProvider`.
Тест `pump_app.dart` проецирует M3E-тему из Material, как production.

**Сделано (этап C — колоды):** `decks_screen.dart` переписан: шапка с
реальными счётчиками, 4 KPI, панель поиска/фильтров/сортировки/вида
(сетка/список), карточки колод (статус, прогресс «Изучено», дата, CTA),
архив свайпом и из меню с undo, создание/переименование/экспорт/импорт/
удаление. Тесты `decks_screen_test.dart` обновлены под новую оболочку
(прокрутка, счётчики в чипах, ключи вместо M3ECard), все сценарии
сохранены; `shell_test.dart` переписан под панель/Drawer.

**Гейты этапов A–C (baseline):** `dart format` — применён; `analyze` — 0 issues;
`test/widget` — **335 passed**; `test/unit` — **1722 passed**;
`test/guards/no_secrets_test.dart` — зелёный (9/9).
Каталог `journal/redesign/` заведён: `00_REFERENCE_AUDIT.md`,
`01_SCREEN_MATRIX.md`, `02_DESIGN_SYSTEM.md`,
`03_IMPLEMENTATION_PLAN.md`.

**Известные ограничения этапа:** визуальный QA по скриншотам (1440×900,
1024×768, 390×844) — на этапе H; остальные экраны (обучение, генерация,
статистика, настройки, карточки, конструктор) ещё на старой визуальной
системе и в этапах D–G.

## REDESIGN 2 — этапы D–H и приёмка (2026-11-19)

**Задача:** завершить перенос макета Gemini/Stitch v2 на все экраны, провести
визуальную проверку реального приложения и финальные гейты.

**Сделано (этап D — обучение):** общий каркас сессии (шапка 56 px, полоса
прогресса с подписью, карточка r16 с раскрытием ответа, панель оценок 2/4
колонки с прогнозом интервалов и цветами ролей) применён к классике, ленте,
тренировке, тесту, вводу, парам, верно/неверно и плановым сессиям; итоги и
состояния пусто/ошибка — общие компоненты. Логика FSRS, лимитов, таймеров,
undo, LaTeX/cloze/occlusion/медиа не менялась. Цвета оценок переведены на
роли макета (тест обновлён), форма карточки ленты — r16→pill при свайпе.

**Сделано (этап E — генерация):** три нумерованные секции в панелях,
пунктирная зона загрузки (`AppDashedBorder`), файлы/параметры/провайдеры на
общих поверхностях, sticky-панель запуска с верхней границей; предпросмотр —
те же поверхности и нижняя панель импорта. Пайплайн, провайдеры, обработка
файлов, план и частичный успех не менялись.

**Сделано (этап F — статистика/настройки):** KPI из реальных данных (серия из
карты, удержание 30 дней и цель из настроек, повторения за год, активные дни),
годовая карта с легендой и краткими месяцами, удержание, прогноз, слабые темы,
неделя; настройки — двухколоночный макет с поднавигацией по секциям и пятью
карточками, все переключатели/слайдеры/поля сохранены. Экран провайдеров —
панели аккаунтов, общие пустые/ошибочные состояния.

**Сделано (этап G — колода/карточки/конструктор):** экран колоды (чипы
счётчиков, прогресс, панель запуска, список карточек), форма карточки и
конструктор (ширина контента, нижние панели с границей и центрированием,
секции-панели).

**Сделано (этап H — QA и документация):**8 компонентных тестов дизайн-системы
(включая регрессию правила диалогов ADR-036 — закрытие маршрута из
`dialogContext`); визуальная проверка реального Windows release на логических
1440×900 и 390×844 с исправлениями V1–V6 (`journal/redesign/04_VISUAL_QA.md`,
снимки в `journal/redesign/screenshots/`); ADR-038 дополнен отступлениями;
`docs/dependencies.md` — Inter (OFL); `KNOWN_LIMITATIONS` L149–L153; матрица
экранов, дизайн-система, план и приёмка обновлены. Guard-тесты исправлены без
ослабления: `shellVersion` без латинской «v», чип FSRS и крошки — через ARB,
числовые подписи — через локализованные строки.

**Финальные гейты (2026-11-19):**
- `fvm flutter test --no-pub --coverage --exclude-tags golden` → **2193 passed
  + 16 skipped, 0 failed** (baseline был 2176+16+1; +11 тестов, guard
  `no_secrets` починен очисткой неотслеживаемого снимка дизайна).
- Покрытие: **92.0 % рукописного кода (17710/19254)**, все файлы 82.9 %.
- `fvm flutter analyze --no-pub` → **No issues found**.
- `fvm dart format --set-exit-if-changed lib test integration_test` →
  **504 файла, 0 changed**.
- `fvm flutter build windows --release --no-pub` → `cardflow.exe` (103,2 с).
- Реальное приложение: снимки десктопа/мобильного, тёмная/светлая тема через
  настройки (тема проверена тестами применения).

**Коммиты этапов:** `8c0d544` (A), `cc84ba8` (B), `2bfea53` (C), `9ae3b93` (D),
`a3f8048` (E), `cd7af12` (F), `0f205a2` (G), финальный docs/test-коммит (H).
Push не выполнялся.

## TASK 04 — готовность к реальной генерации и управляемые испытания (2026-11-19)

**Задача:** после TASK 01/02A/02B-FINAL/03 установить фактическую готовность
к реальной генерации: аудит провайдеров/адаптеров/моделей/ключей, безопасная
инфраструктура live-тестов, предварительная стоимость, тестовые сценарии,
калибровка токенов. **Платные API-запросы запрещены** — только подготовка.

**Факты старта:** `git status --porcelain` → только `?? redesign/` (каталог
владельца не тронут); `HEAD = dba80ec`, ветка `main`, коммиты TASK 03 на
месте. Baseline — **2110 passed + 8 skipped**, `analyze` 0. Прогоны — только
с `--no-pub` (L64).

**Аудит (по коду и официальным страницам, `journal/task04/audit.md`):**
- 9 пресетов-провайдеров обслуживаются 4 адаптерами (OpenAI,
  OpenAI-compatible, Anthropic, Gemini); streaming не реализован; OpenAI не
  передаёт `max_tokens`; Vision/PDF/JSON/usage — по протоколам.
- **Каталог моделей устарел/не подтверждён:** официальная страница DeepSeek
  (2026-11-19) перечисляет `deepseek-flash` (1M контекст, вывод до 384K,
  Vision ✓) и `deepseek-v4-pro`; `deepseek-chat`/`deepseek-reasoner` в ней
  отсутствуют; `claude-3-5-*` нет в актуальной таблице тарифов Anthropic;
  страница тарифов Gemini из окружения недоступна.
- **Тарифы подтверждены только для 4 моделей** (`deepseek-flash`,
  `deepseek-v4-pro`, `gpt-4o`, `gpt-4o-mini`); у остальных цена неизвестна.
- **Ключи/безопасность:** только secure storage, read-back, логи без
  заголовков/тел; `DioException.toString()` (dio 5.11.1) не печатает URI и
  заголовки. Найдено расхождение санитайзеров (диагностика vs
  `providerReason`) — устранено.
- **Дефект:** битый JSON провайдера классифицировался как `network` и
  **повторялся** (лишние платные запросы до 4 на фрагмент).

**Сделано:**
- **Транспорт:** `GenerationHttpClient` запрашивает `ResponseType.plain` и
  разбирает тело сам — битый JSON → `invalidResponse` без повторов;
  подтверждено локальным HTTP-тестом на реальном сокете.
- **Безопасность:** единый `redactSecretsInText` (`log_redaction.dart`) для
  диагностики и `providerReason`: заголовки `Authorization`/`x-api-key`/
  `x-goog-api-key`, `Bearer`, `sk-`/`AIza`/`gsk_`/`xai-`/`nvapi-`, секретные
  query-параметры (`?key=`, `&api_key=`).
- **Инфраструктура live-тестов (`test/live/support/`):** конфигурация по
  окружению с безопасными умолчаниями (`enabled=false`, `maxRequests=0`,
  `maxCost=0`), тарифы с URL/датой проверки, предварительная стоимость
  (неизвестно → `null` + блокировка), бюджет логических запросов + лимит
  HTTP-попыток, план сценариев Test A–E, фикстуры, качество карточек,
  `LiveRunRecord` (провайдер/модель/версия оценщика/оценки и факты токенов/
  байты/изображения/время/статус/recovery), harness на production-адаптерах.
- **Управляемый набор:** `test/live/adaptive_generation_live_test.dart` —
  Test A–E, все пропускаются без `CARDFLOW_LIVE_TESTS=1` + бюджета + ключа.
- **Test F без оплаты:** `local_provider_server.dart` +
  `test/integration/generation_recovery_http_test.dart` (11 тестов: 413, 429 +
  `Retry-After`, таймаут, context overflow, битый JSON, `truncated`, 5xx, 401).
- **Легаси live-тесты** (DeepSeek, метрики картинок, Wikimedia) переведены на
  общий opt-in; обычный прогон стал полностью офлайновым (три Wikimedia-теста
  раньше выполнялись в нём).
- **Список адаптеров** вынесен в `lib/api/providers/generation_adapters.dart`
  (production и live-тесты — один набор).
- **Документация:** раздел S `docs/adaptive-generation-architecture.md`;
  `docs/generation-pipeline.md` (§5 разбор тела ответа, §9 управляемые
  испытания); `journal/KNOWN_LIMITATIONS.md` L137–L142; правило live-тестов в
  `AGENTS.md`; `journal/task04/{audit.md,live-test-plan.md,report.md}`.

**Гейты:** `fvm flutter test --no-pub --exclude-tags golden` →
**2157 passed + 16 skipped** (`All tests passed!`; baseline 2110 + 8,
+47 passed / +8 skipped); `fvm flutter test --no-pub --coverage
--exclude-tags golden` → **2157 passed + 16 skipped**, покрытие рукописного
кода **92.4 % (16200/17535)**; `fvm flutter analyze --no-pub` → **No issues
found!**; `fvm dart format --set-exit-if-changed lib test integration_test
tool` → **499 файлов / 0 changed**; `fvm flutter build windows --release
--no-pub` → **`cardflow.exe`** (63,0 с).

**Остатки (L137–L142):** устаревшие/непроверенные id моделей каталога;
неизвестные тарифы большинства моделей; Vision-флаг пресета DeepSeek неверен
для `deepseek-flash`; 404/402/422 не имеют отдельных кодов; live-тесты не в
CI и требуют ручного запуска; живых платных запросов не было (L142).
Негативные живые контракты по-прежнему не проверяются (ADR-014).

**Стоимость безопасной проверки (оценка):** Test A–C — 5 запросов,
≈ $0.031; A–E — 11 запросов, ≈ $0.072; рекомендуемый бюджет TASK 05 —
15 запросов, $0.12 (`journal/task04/live-test-plan.md` §3).

## TASK 03 — надёжность адаптивной генерации (2026-11-19)

**Задача:** после TASK 02B-FINAL провести аудит по фактическому коду и довести
адаптивную генерацию до надёжного состояния: единая оценка токенов и
калибровка по `usage`, честные возможности модели/fallback, согласованность
prompt-only запросов, восстановление без потери успешного, прозрачный статус
изображений, распределение 1…1000 карточек, UI-диагностика и числовое поле
карточек. Без новой архитектуры и без ослабления тестов.

**Факты старта:** `git status --porcelain` → `?? redesign/` (каталог владельца
не тронут); `HEAD = e0f8e4b` (`docs(journal): note windows build gate for TASK
02B-FINAL`), ветка `main`. Baseline — **2000 passed + 8 skipped**, `analyze` 0.
Прогоны — только с `--no-pub` (L64). Схема БД и `format_version` не менялись.

**Аудит (только по коду, `journal/task03/audit.md`):** подтверждено 27 дефектов
D1–D27. Критичные: prompt-only план в production считался без обвязки
(`GenerationPipeline` вызывал планировщик без `overhead`); сервис повторно
отбирал image-части и мог разойтись с планом; документные изображения уходили
частями без Vision; `truncated` дробил вход раньше сокращения вывода; бюджет
восстановления считался по числу детей, а не дополнительных запросов;
`Retry-After` терялся; не было калибровки; не было compact-состояния
prompt-only; D.5-план занижал `achievableCards` при большом заказе; UI не
показывал частичный успех/fatal/статус изображений и не имел поля количества.

**Сделано:**
- **Оценка и калибровка:** `TokenValue` (`exact|estimate|reserve|unknown`) и
  `TokenCalibrationSample/Report` (`token_accounting.dart`);
  `GenerationRequestEstimator` считает фактически собранный `userContent`
  системный промпт, каноническую схему, каталог, image-части и continuation тем
  же `ContentTokenEstimator`; `GenerationResult` несёт
  `estimatedInputTokens/estimatedOutputTokens/estimatorVersion`;
  `GenerationRunResult.calibration` + `GenerationDiagnostics.tokenCalibration`
  (debug) сравнивают план/запрос/`usage`; отсутствие `usage` фиксируется явно.
- **Возможности/лимиты:** `GenerationRequestLimits` +
  `resolveGenerationRequestLimits` — единый источник лимитов image-частей/байт/
  тела с источником `user|preset|unknown`; планировщик, сервис и UI используют
  его. Fallback 8 частей/10/24/32 МБ остаётся явным конфигурационным
  допущением (`assumedImageLimits`, `assumptionFields`), а не фактом модели.
  `ModelCapabilities.sources`/`GenerationPlan.capabilitySources` — карта
  источников для диагностики. Изображения без поддержки модели больше не
  попадают в `imageParts` (status `unsupportedModel`, предупреждение
  `imagesWithoutVision`).
- **Изображения:** `GenerationPlan.images` (`PlannedImage`) со статусами
  `sentToModel|catalogOnly|unsupportedModel|omittedBudget|omittedPayload`;
  `GenerationRequest.documentImageParts` — префикс каталога, сервис отправляет
  ровно его; дедуп одинаковых байтов перенесён в план
  (`documentImageDigest`), `skippedDocumentImageIds` — в диагностику;
  предпросмотр показывает «передано/только каталог/без поддержки/исключено».
- **Prompt-only:** `GenerationPipeline` строит план через
  `GenerationPlanBuilder.buildPromptOnly` (обвязка не нулевая);
  `GenerationContinuityState` — компактная сводка принятых карточек (до 1200
  токенов, 40 карточек/40 тегов) после исходных `<wishes>`; резерв сводки
  учтён в `PromptOnlyPlanner` и `GenerationEstimate.continuationReserveTokens`;
  при повторе состояние восстанавливается из успешных карточек.
- **Восстановление:** порядок F.4 — лимит → резерв вывода → дробление;
  `GenerationPlanSplitter.withContext` получает оценщик плана и
  `imageTokens`; последняя попытка при `limit == 1` делит на две части
  (`allowLimitOverflow`, заказ не меняется); бюджет — `max(configured,
  fragments/8)` до 64, списание по дополнительным запросам, поля
  `recoveryRequestsUsed/recoveryBudget/recoveryBudgetExhausted`;
  `Retry-After` — в `GenerationChunkFailure.retryAfter` и в предпросмотре.
- **Распределение:** `_tuneSoftTarget` учитывает заказ (цель
  `ceil(requested/cap)`, 80 % среднего, не ниже 512 токенов) — план больше не
  занижает `achievableCards`, когда материала хватает; D.5-укрупнение и
  распределение лимитов сохранены.
- **UI:** числовое поле `generation-cards-count` с валидацией (положительное
  целое, технический предел `int`) и передачей в
  `GenerationRunRequest.requestedCards`; предпросмотр плана до запуска тем же
  builder-ом (фрагменты/запросы/запрошено/достижимо + причины ограничений),
  невалидный план блокирует запуск; в предпросмотре результата — постоянные
  баннеры частичного успеха/fatal, сводка изображений, число запросов
  восстановления.
- **Тесты:** новые файлы `token_accounting_test`, `generation_request_limits_test`,
  `generation_continuity_test`, `generation_recovery_budget_test`,
  `generation_request_estimator_test`, `generation_plan_images_test`,
  `generation_distribution_test`, `generation_pipeline_reliability_test`,
  `test/widget/generation` (поле, предпросмотр плана, баннеры). Обновлены
  устаревшие ожидания: `truncated` теперь уменьшает лимит/резерв до дробления;
  план большого заказа достигает заказ; изображения без Vision — каталог, а не
  части; D.5-тест 26 проверяет реальный запас материала. Каждое изменение
  ожидания объяснено в тесте/отчёте.
- **Документация:** раздел R `docs/adaptive-generation-architecture.md`;
  `docs/generation-pipeline.md` (бюджет/план/восстановление/UI);
  `journal/KNOWN_LIMITATIONS.md` L122–L136; этот раздел; 
  `journal/task03/audit.md`.

**Гейты:** `fvm flutter test --no-pub --exclude-tags golden` →
**2110 passed + 8 skipped** (`All tests passed!`; baseline 2000 + 8, +110 net);
`fvm flutter test --no-pub --coverage --exclude-tags golden` → **2110 passed +
8 skipped**, покрытие рукописного кода **92.4 % (16193/17529)**;
`fvm flutter analyze --no-pub` → **No issues found!**;
`fvm dart format --set-exit-if-changed lib test integration_test tool` →
**484 файла / 0 changed**; `fvm flutter build windows --release --no-pub` →
**`cardflow.exe`** (60,8 с).

**Остатки (L122–L136):** эвристика/калибровка без токенизатора (L122),
бюджет восстановления — предохранитель (L128), приближённый recovery-пересчёт
(L129), prompt-only сводка без семантического дедупа (L130/L136), парсерные
пределы (L131), возможности/цены не вводятся в UI (L133), отброшенные
парсером изображения не отчитываются (L134), `usage` упавших/обрезанных
ответов недоступен (L135). Реальные платные API не вызывались; `redesign/`
не тронут.

## TASK 02B-FINAL — адаптивный план в production, D.5, prompt-only, снятие лимитов (2026-11-19)

**Задача:** TASK 02B-FINAL — полностью закрыть три незавершённых вопроса после
TASK 02B: второй проход D.5 (укрупнение фрагментов при заказе меньше числа
фрагментов), production-поддержка prompt-only через новую архитектуру и снятие
старых искусственных ограничений (20 карточек/фрагмент, кламп 200, бюджеты
8192/16000/8000/2000/512, 8 image-частей, 1000 токенов/изображение, старый
чанкинг), с интеграцией плана в реальный `GenerationPipeline`.

**Факты старта:** `git status --porcelain` → `?? redesign/` (каталог владельца не
тронут); `HEAD = c01b6fa` (`docs(journal): record TASK 02B adaptive planner`),
ветка `main`; коммиты TASK 01/02A/02B на месте: `8e90618`, `007fcc4`, `a7a89a8`,
`d7d0154`, `c01b6fa`. Baseline — **1965 passed + 8 skipped**, `analyze` 0.
Прогоны — только с `--no-pub` (L64). Схема БД и `format_version` не менялись.

**Сделано:**
- **D.5 (второй проход):** `GenerationChunkPlanner._mergeToRequested/_mergePass/
  _mergePair` — соседние фрагменты укрупняются (сначала с общим документом),
  пока их число больше `requestedCards`; заново проверяются `GenerationBudget`
  (окно/`maxInputTokens`/`maxRequestBytes`), image-лимиты и байты, `bodyBytes`,
  выходной резерв. `UnitSpan` сдвигаются, `unitIds`/порядок сохраняются,
  изображения/вложения дедуплицируются, текст не теряется; при невозможности —
  безопасное число фрагментов + `cardsAboveRequested`; лимиты перераспределяются
  (сумма ≤ заказа, каждый ≥ 1). Тесты: 5/12, 10/25, 1/6, 50/10, невозможность
  по бюджету/изображениям/телу, порядок/покрытие/дубли, 1–100 карточек.
- **Prompt-only:** `lib/domain/generation/prompt_only_request.dart` +
  `prompt_only_planner.dart` (`GenerationMode.promptOnly`, `ChunkKind.promptOnly`):
  нет фиктивных `ContentUnit`; учитываются промпт/схема/обёртка, токены темы в
  каждом запросе, output budget, тело; число запросов =
  `ceil(requested / cardsByOutputCap)`, сумма лимитов = заказ; превышение
  `maxChunks` — явная невыполнимость. `GenerationPlanBuilder.buildPromptOnly`.
- **Снятие лимитов:** `generation_model.dart` удалён (нет клампов 2000/16000/
  8000/8192; `GenerationBudget.compute` — единственный расчёт; `512` — явный
  порог валидности); `kMaxCardsPerChunk`, `kImageTokenEstimate`,
  `distributeCardLimits`, `kMaxRequestedCards` удалены; `requestedCardCount`
  без клампа (BigInt/int.max); лимит карточек — `budgetCardsPerRequestCap` из
  output budget/`maxCardsPerRequest`; `PlannedChunk.limit ≥ 1`, фрагменты не
  пропускаются; UI-оценка без 1000/8, предупреждение — по бюджету модели.
- **Production-интеграция:** `GenerationPipeline` строит `GenerationPlan` до
  первого запроса (материалы — `GenerationPlanBuilder`, тема — `PromptOnlyPlanner`),
  валидирует его (невалидный — ошибка ARB без сети) и исполняет `PlannedChunk`
  последовательно; `GenerationRequest.maxOutputTokens` из плана;
  `GenerationChunkFailure.plannedChunk` для точного повтора; `retryFailed` не
  пересобирает план и не дробит заново. `GenerationRunResult` несёт `plan`,
  `requestedCards`/`achievableCards`/`promptOnly`; предпросмотр показывает
  «запрошено/достижимо» и omitted.
- **Восстановление:** `GenerationPlanSplitter` (F.3) дробит только проблемный
  фрагмент по единицам/страницам с сохранением unitIds/порядка/лимитов;
  `truncated` сначала дробит по единицам, если нечего — сокращает вывод (F.4);
  `contextOverflow` (400 по тексту ошибки/невалидный план) и `payloadTooLarge`
  (413) дробятся; `rateLimited`/сеть/auth/refusal — нет; без повторов для
  auth/refusal/исчерпанного дробления. Бюджет восстановления 12 запросов,
  глубина ≤ 3.
- **Изображения:** `CardGenerationService` берёт число частей/байты из аккаунта
  (`maxImagesPerRequest`, `maxImageBytes`), 8/10/24 МБ — только явные допущения
  при неизвестности; `max_tokens` из плана/аккаунта; не вошедшие изображения
  остаются в каталоге.
- **Тесты (+35 net, старые обновлены):** `generation_plan_merge_test` (11),
  `prompt_only_planner_test` (11), `generation_plan_splitter_test` (5),
  `test/integration/adaptive_generation_flow_test.dart` (10) — small/large/
  prompt-only/partial/retry/429/auth/overflow/invalid plan; HTTP 413/400-context (3);
  сервисные лимиты аккаунта (4); UI-предупреждения плана (2, «достижимо меньше/
  больше запрошенного»); заказы 20/21/50/100/200/201/500/1000 и изображения
  1/8/20/50/100. Обновлены устаревшие ожидания: truncated теперь
  сокращает вывод/дробит по единицам; 1 карточка на 3 фрагмента больше не
  пропускает контент (D.5/L-26); распределение заказа переехало в планировщик;
  `generation_model_test` удалён вместе с удалённым старым бюджетом (его роль
  покрывает `generation_budget_test`).
- **Документация:** раздел Q в `docs/adaptive-generation-architecture.md`
  (production-путь, D.5, prompt-only, таблица всех 44 ограничений со статусами);
  `docs/generation-pipeline.md` (бюджет/планирование/восстановление/ошибки);
  `journal/KNOWN_LIMITATIONS.md` L121–L126 сняты, L127–L133 актуальны.

**Гейты:** `fvm flutter test --no-pub --exclude-tags golden` →
**2000 passed + 8 skipped** (`All tests passed!`; baseline 1965 + 8, +35 net);
`fvm flutter test --no-pub --coverage --exclude-tags golden` → **2000 passed +
8 skipped**, покрытие рукописного кода **91.9 % (15585/16958)** (сгенерированные
`*.g.dart`/локализации исключены; новые файлы: `generation_plan_splitter`
92.9 %, `prompt_only_planner` 95.6 %, `generation_plan` 96.1 %,
`generation_pipeline` 93.1 %, `generation_chunk_planner` 90.0 %);
`fvm flutter analyze --no-pub` → **No issues found!**;
`fvm dart format --set-exit-if-changed lib test integration_test tool` →
**471 файл / 0 changed**; `fvm flutter gen-l10n` — новые строки ARB;
`fvm flutter build windows --release --no-pub` → **`cardflow.exe`** (62,2 с).

**Остатки/известные ограничения (L128–L133):** бюджет восстановления 12
запросов; приближённый пересчёт токенов при recovery; prompt-only большие
заказы не разделяют факты между запросами (дедуп только по контенту);
парсерные пределы L-05…L-11/L-32/L-33; UI-поле числа карточек не добавлено
(L-44); реальные пределы провайдеров частично неизвестны (допущения явные);
оценка токенов — эвристика (L122). `GenerationChunker` остался совместимым
фасадом, production его не вызывает.

**Следующий шаг:** TASK 02C — оценщик G (калибровка по `usage`), диалог
стоимости/подтверждения, числовое поле карточек и UI-возможности провайдера
(`ProviderCapabilitiesDialog`).

## TASK 02B — адаптивный планировщик фрагментов (2026-11-18)

**Задача:** TASK 02B — планировщик по разделам D.4–D.7 аудита: бюджет модели,
семантическое дробление текста, изображения как единицы содержимого,
распределение карточек без «универсального 20», отсутствие потерь и дублей.
Интеграция `GenerationPipeline`/`CardGenerationService`/адаптеров/UI/БД **не
выполнялась** (условие этапа), реальные API-запросы не запускались.

**Факты старта:** `git status --porcelain` → `?? redesign/` (каталог владельца
не тронут); `HEAD = a7a89a8` (`docs(journal): record TASK 01 audit and TASK 02A
foundation`), ветка `main`; коммиты предыдущих этапов на месте: `8e90618`
(TASK 01, аудит), `007fcc4` (TASK 02A, контракты), `a7a89a8` (журнал).
Baseline 02A — 1899 passed + 8 skipped, `analyze` 0, `format` 459/0. Прогоны —
только с `--no-pub` (L64).

**Сделано (новые файлы + совместимое расширение старых; production-путь прежний):**
- `lib/domain/generation/content_token_estimator.dart` — минимальный контракт
  оценки единиц (`ContentTokenEstimator`: `version`, `charsPerToken`,
  `estimateText`, `estimateImage`) и `ImageTokenEstimate` с источником и
  пометкой допущения. Эвристика: текст — существующий `TokenEstimator` (2,5
  симв./токен); изображение — `ImageTokenModel` модели, если он есть, иначе
  размерная (750 px/токен) или байтовая (256 байт/токен) эвристика с
  `isAssumption`; универсальных 1000 токенов и `length/3.5` нет. Заменяется
  `GenerationEstimator` этапа G без смены контракта.
- `lib/domain/generation/generation_chunk_planner.dart` — `GenerationChunkPlanner`,
  `GenerationChunkPlannerConfig` (мягкая цель 6000 материала/карточку,
  `maxChunks = 512`, глубина дробления 3, допущения лимитов изображений/тела),
  `GenerationOverheadTokens`, `GenerationPlanCoverage`. Бюджет — по D.1 через
  существующий `GenerationBudget` (`окно − резерв вывода − обвязка − запас
  5 %/≥256`), отдельно `maxInputTokens`/`maxRequestBytes` (base64);
  неизвестное окно — 6000/2048 с `BudgetSource.assumption`; при нехватке
  бюджета план `invalid` (`contextWindowTooSmall`), а не «всё равно 2000».
  Упаковка жадная по единицам, дробление `раздел → абзац → предложение →
  строка → руна`, жёсткое деление не рвёт суррогатную пару; прогресс
  гарантирован (нет зацикливания на пограничном фрагменте — бюджет дробления
  вычитает заголовок файла, повтор без прогресса → `unitTooLarge`).
  Изображения: части с сохранением `img:`-id и каталога документа, остальные —
  `catalogOnly`; подгруппы по лимитам модели, orphan-изображения — отдельные
  фрагменты; всё, что не влезло, — в `omitted` с причиной. Лимит карточек —
  из бюджета вывода и `maxCardsPerRequest`; заказ распределяется без нулей и
  без молчаливого среза (предупреждения `requestedAbovePlan`/
  `cardsAboveRequested`).
- `lib/api/generation/generation_plan_builder.dart` — `ContentInventory` из
  `ParsedDocument`/`GenerationAttachment`/`DocumentImage`: стабильные id,
  непрерывное покрытие текста раздела абзацами (конкатенация = текст раздела),
  каталог документа, страницы вложений по `groupKey`, orphan-изображения;
  фиксированная обвязка (системный промпт `gen-ru-v7`, каноническая JSON-схема,
  обёртка через существующий `buildGenerationUserContent`), пожелания и заказ
  карточек; строка каталога — существующий `imageCatalogLine` (без второй
  реализации формата).
- `lib/domain/generation/generation_plan.dart` — аддитивно: `PlannedChunk.
  materialsText` (in-memory, в БД не пишется), `imagePartIds`/`catalogOnlyIds`
  для проверяемого покрытия, `PlanWarningCode.omittedUnits`,
  `PlanInvalidReason.tooManyChunks`.
- `lib/domain/generation/generation_chunker.dart` — совместимый фасад: новые
  поля `GenerationChunk` (`unitIds`, `splitDepth`, `imageParts`,
  `catalogOnly`) с умолчаниями, методы `planChunks`/`chunksFromPlan`; старые
  `chunkDocuments`/`chunkAll`/`splitInHalf` не изменили поведение
  (`splitInHalf` очищает новые поля и увеличивает глубину).
- Тесты (+66): `generation_chunk_planner_test` (сценарии 1–30, параметризованные
  объёмы 1/3/12/40 абзацев × 0/1/8/20 изображений, линейность, отсутствие
  `kMaxCardsPerChunk`/`kImageTokenEstimate`), `content_token_estimator_test`,
  `generation_plan_builder_test`. Проверяются: покрытие (нет потерь), отсутствие
  дублей частей/страниц, исходный порядок, сохранение `image_id` и связей
  изображение↔раздел после дробления, 1/8/20/50/100 изображений, разные лимиты
  моделей, payload, неизвестное окно, окна 8000/128000/200000/1M,
  недостаточный бюджет, очень большой документ, заказ карточек,
  совместимость старого `GenerationChunker`.

**Гейты:** `fvm flutter test --no-pub --coverage --exclude-tags golden` →
**1965 passed + 8 skipped** (`All tests passed!`; baseline 1899 + 8, +66);
покрытие рукописного кода **92.1 % (15066/16361)**; новые файлы —
`generation_plan_builder` **100 % (135/135)**, `content_token_estimator`
**100 % (24/24)**, `generation_chunk_planner` **90.0 % (812/902)**,
`generation_plan` **96.8 % (90/93)**, `generation_chunker` **95.2 % (237/249)**;
`fvm flutter analyze --no-pub` → **No issues found!**;
`fvm dart format --set-exit-if-changed lib test integration_test tool` →
**465 файлов / 0 changed**.

**Ограничения/долги (осознанно вне TASK 02B; L121–L127 в
`journal/KNOWN_LIMITATIONS.md`):** планировщик не подключён к пайплайну
(production-путь — прежний чанкер с 2000-клампом и 20 карточками); оценка
токенов — эвристика без калибровки по `usage`; заказ из пожеланий по-прежнему
режется парсером до 200 (политика L-24, не планировщика); второй проход D.5
(заказ меньше числа фрагментов) не реализован — план предупреждает
`cardsAboveRequested`; prompt-only фрагмент создаёт пайплайн (пустой
`PlannedChunk` запрещён контрактом 02A); дедуп одинаковых байтов изображений
остаётся в сервисе.

**Следующий шаг:** TASK 02C — интеграция плана в `GenerationPipeline`
(план → запросы, восстановление/дробление по единицам, `retryable`), затем
оценщик G, UI/стоимость и БД K1. На TASK 02B работа остановлена.

## TASK 02A — фундамент адаптивной генерации: доменные контракты (2026-11-18)

**Задача:** TASK 02A — только фундамент архитектуры из
`docs/adaptive-generation-architecture.md` (раздел P, шаг 1): возможности
модели, цены, бюджет, единицы содержимого, план. Планировщик, пайплайн, сервис,
адаптеры, UI и БД не менялись.

**Факты старта:** `git status --porcelain` → `M journal/STATE.md`,
`?? docs/adaptive-generation-architecture.md`, `?? redesign/` (TASK 01 сохранён,
каталог владельца не тронут); `HEAD = af3172a`, ветка `main`. Baseline L76 —
1822 passed + 8 skipped (TASK 01 был AUDIT-ONLY, код не менялся).
Прогоны — только с `--no-pub` (L64).

**Сделано (домен + JSON аккаунтов; production-путь прежний):**
- `lib/domain/generation/model_capabilities.dart` — `CapabilitySource`
  (`verified|preset|user|inferred|unknown`), `TokenizerKind`, `ImageTokenModel`
  (E.4), `ModelCapabilities` (nullable-значения + источники групп),
  `resolveModelCapabilities`: аккаунт (user) → каталог пресета (preset) →
  unknown. Окно пользовательской модели **не** подставляется из
  `ProviderAccount.contextTokens` (16 000 — заглушка приложения, L-18),
  `maxOutputTokens` — не 8192 сервиса, strict-схема и image-токены — `null`
  (подтверждённых данных в репозитории нет).
- `generation_pricing.dart` — `GenerationPricing` (nullable цены/валюта),
  `PricingState` (`complete|incomplete|unknown`), `GenerationCost`;
  `costFor` → `null` при неполных ценах и 0 только при явно нулевой цене;
  JSON `input_per_mtok|output_per_mtok|currency`.
- `generation_budget.dart` — `GenerationBudget.compute` по D.1:
  окно − резерв вывода − фиксированная обвязка − запас (5 %, ≥ 256);
  лимиты `maxInputTokens`/`maxRequestBytes` (base64); unknown-стратегия
  6000/2048 с `BudgetSource.assumption`; клампинга 2000 нет —
  `isWorkable`/`shortfallTokens`; `BudgetTrace` (формула, слагаемые,
  источники, `unknownFields`), `GenerationBudgetConfig` (калибруемые
  допущения, не факты модели), `base64EncodedByteLength`.
- `content_unit.dart` — `ContentInventory`, `DocumentUnit`, `SectionUnit`,
  `TextPiece`, `ImageRef` (обёртка над `DocumentImage`), `DocumentCatalog`,
  `AttachmentUnit`/`PageUnit`, `OrphanImageUnit`, `PageRange`; стабильные id
  `doc:<файл>#<раздел>#<фрагмент>`, `img:<файл>#<n>`, `att:<ключ>[#pN]`;
  каталог документа объединяется с изображениями разделов (изображение не
  выпадает), orphan-изображение — отдельная единица.
- `generation_plan.dart` — `GenerationPlan`, `PlannedChunk`, `UnitSpan`,
  `OmittedUnit`/`OmittedReason` (`budget|providerImageCap|payload|unsupported`),
  `PlanValidity` (+ `PlanWarningCode`, `PlanInvalidReason`), `GenerationEstimate`
  (G.6; стоимость nullable). Пустой фрагмент и `limit < 1` запрещены assert-ом;
  `plannedCards`/`plannedRequests` вычисляются из фрагментов (без дубля полей).
  JSON плана не пишется: `plan_json` в БД не добавляется (K.2), материалы в БД
  запрещены (SPEC 3.4), поэтому план — in-memory.
- `provider_account.dart` — JSON аккаунтов v2
  (`ProviderAccounts.version = 2`): nullable `max_output_tokens`,
  `max_images_per_request`, `max_image_bytes`, `max_request_bytes`, `pricing`,
  `capabilities_source`; чтение v1 (поля отсутствуют → неизвестны),
  нулевые/битые значения → `null`, неизвестные ключи игнорируются.

**Решения по nullable/неизвестности:** неизвестная характеристика — `null` +
`CapabilitySource.unknown` (никогда 0); каталог пресета — источник `preset`
(не `verified`: подтверждённой документации в репозитории нет); пользовательские
значения — `user` (явное значение в JSON без источника подписывается `user`
в резолвере — одна логика, без дубля в `fromJson`); цены при неполных данных
дают `null`/`incomplete`, не 0; бюджет при неизвестном окне — консервативное
допущение с явной пометкой source/unknownFields.

**Тесты (+77):** новые `generation_pricing_test` (12),
`model_capabilities_test` (12), `generation_budget_test` (13),
`content_unit_test` (16), `generation_plan_test` (17) и 7 новых в
`provider_account_test` (v2 round-trip, legacy v1, битые/нулевые значения,
pricing с null, copyWith): известные/неизвестные характеристики, сериализация
и десериализация, совместимость старых JSON-конфигураций, отсутствующие
nullable-поля, «unknown ≠ 0», пользовательские значения, валидность
плана/бюджета, «нет потерь» в каталоге изображений.

**Гейты:** `fvm flutter test --no-pub --coverage --exclude-tags golden` →
**1899 passed + 8 skipped** (`All tests passed!`; baseline 1822 + 8, +77);
покрытие рукописного кода **92.7 % (14055/15166)**; новые доменные файлы
**100 %** (`model_capabilities` 48/48, `generation_pricing` 59/59,
`generation_budget` 57/57, `content_unit` 132/132, `generation_plan` 91/91),
`provider_account` 87.4 %; `fvm flutter analyze --no-pub` → **No issues found!**;
`fvm dart format --set-exit-if-changed lib test integration_test tool` →
**459 файлов / 0 changed**.

**Ограничения/долги (осознанно вне TASK 02A):**
- планировщик (`generation_chunk_planner`/`generation_plan_builder`), оценщик
  (`generation_estimator`), пайплайн, сервис, адаптеры, UI, классификатор
  ошибок и БД K1 — следующие шаги; старый путь генерации новые контракты ещё
  не использует;
- `ProviderAccount.contextTokens` пока не считается пользовательским окном
  (UI-поля нет); после появления поля источник `user` должен включать его явно;
- редактирование аккаунта в текущем UI создаёт аккаунт без новых полей —
  сохранение возможностей/цен появится с `ProviderCapabilitiesDialog` (I23);
  до этого новые поля UI не заполняет;
- `GenerationPlan`/`ContentInventory` — in-memory: токены единиц считает
  будущий оценщик, собственной оценки в фундаменте нет.

**Следующий шаг:** TASK 02B — планировщик по D.4–D.7 и
`generation_plan_builder`, фасад `generation_chunker`, тесты инвариантов и
«нет потерь»; затем оценщик (G) и пайплайн (F). На TASK 02A работа остановлена.

## TASK 01 — аудит пайплайна генерации и план адаптивной архитектуры (2026-11-18, AUDIT-ONLY)

**Задача:** отдельный трек по запросу владельца (не итерация продукта):
исследовать путь «контент → карточки» и подготовить план адаптивного
токен-осознанного чанкинга, снятия искусственных лимитов, мультимодальной
обработки, бюджетирования контекста/вывода, восстановления после переполнений,
оценки токенов и стоимости, предупреждений перед генерацией.

**Факты старта:** `git status --porcelain` → `?? redesign/` (только каталог
владельца), `HEAD = af3172a` (`docs(journal): table of L76 CI runs and runner
capacity cancellations`), ветка `main`; baseline из L76 — **1822 passed +
8 skipped** (не перепроверялся: код не менялся). Расхождения со STATE, найденные
при сверке: последний зафиксированный в L76 хеш — `bdc5336`, фактический HEAD на
два docs-коммита новее (`9e4bb0f`, `af3172a`); `lib/ui.rar` в дереве отсутствует
(остался только `redesign/`). Исторические записи не переписывались.

**Сделано (только документы; production-код, лимиты, модели, схема БД не менялись):**
- `docs/adaptive-generation-architecture.md` — полный аудит и проект: диаграмма
  пайплайна, реестр **44** ограничений с классификацией A/B/C/D, архитектура
  возможностей модели (`ModelCapabilities`, nullable + источник), адаптивный
  планировщик (формула `effectiveInputBudget`, резерв вывода, мягкая цель,
  инварианты, `GenerationPlan`), мультимодальные единицы контента (ассоциации
  секция↔страница↔изображение), восстановление (категории ошибок, рекурсивное
  дробление, отдельная стратегия для output truncation, бюджеты попыток),
  оценщик токенов/стоимости (unknown ≠ 0), поток предупреждения о стоимости,
  точный список изменяемых/новых файлов с критериями приёмки, изменения модели
  данных (JSON аккаунтов v2; `generation_jobs` + 5 nullable-колонок, K1),
  миграция/совместимость, 30 тест-кейсов по п.10 задания, производительность/память,
  риски и порядок реализации.
- Эта запись в STATE (по конвенции журнала). Других файлов не касались.

**Ключевые дефекты, подтверждённые кодом (входят в план):**
1. Переполнение контекста не обрабатывается: 400/413 сводятся к `badRequest`
   (`generation_http_client.dart:194-281`), дробится только `truncated`
   (`generation_pipeline.dart:406-416`) — большие документы на малом окне
   гарантированно падают.
2. Малое окно ломается формулой: `inputTokenBudget` клампится в 2000
   (`generation_model.dart:19,38`); для `moonshot-v1-8k` (8000) 2000 + системный
   промпт (~6566) + вывод > окна.
3. Молчаливая потеря контента: фрагменты с `limit == 0` пропускаются
   (`generation_pipeline.dart:368-371`), заказ карточек режется 200
   (`generation_card_limit.dart:12,44`) и `maxPerChunk × chunks` (`:62-63`).
4. `splitInHalf` запрещён для фрагментов с картинками и теряет каталог
   (`generation_chunker.dart:320,341-354`).
5. Совокупный размер запроса не ограничен: 3 страницы скана по ≤ 10 МБ + до 8
   image-частей (≤ 24 МБ) → тело до ~54 МБ (base64 ~72 МБ) без проверки.
6. `retryable` всегда `true` (`generation_run.dart:105`) — повтор
   детерминированных ошибок (vision/PDF/размер).
7. Цен и модели стоимости нет вообще; оценка токенов расходится между UI и
   пайплайном, не включает схему, каталог `<images>`, image-части, ретраи.

**Гейты:** не запускались — задача AUDIT-ONLY, `lib/`, `test/`, `pubspec.yaml`
не изменялись; проверка свелась к чтению кода и сверке путей документа
(144 извлечённые ссылки, несуществующих «старых» путей нет; новые пути — план
реализации). `docs/generation-pipeline.md` устарел (≤ 4 страницы вместо 3,
`GenerationModel.contextTokens`, Openverse как единственный поиск) — обновляется
в итерации реализации.

**Следующий шаг:** итерация реализации по разделу P документа (контракты →
планировщик → пайплайн → сервис/адаптеры → UI → БД K1 → документация → live).

## Итерация L76 — PDF Visual Intelligence (2026-11-18, ADR-037)

**Факты старта:** `git status --porcelain` → пусто,
`HEAD = origin/main = 4d6b992` (`docs(cleanup): record green CI for cleanup-1`);
baseline **1775 passed + 8 skipped**, `analyze` 0, `format` 0. Прогоны — только
с `--no-pub` (L64).

**Аудит (факты, не предположения):** `pdfrx 2.12.0`/`pdfrx_engine 0.9.1` даёт
только текст и рендер страниц — API объектов страницы в нём нет (grep
`FPDFPage_GetObject`/`FPDFImageObj_*`/`FPDFFormObj_*` — 0). `FPDFImageObj_GetRenderedBitmap`
отдаёт растр **в размере на странице** (спайк: 300×200 px при выводе 150×100 pt →
150×100). OCR-подсистемы в проекте нет. `DocumentImage` из DOCX отправлялся
модели только строкой каталога — байты не уходили (пробел). Промпт в коде —
`gen-ru-v6`, файла `gen-ru-v7` не было. `syncfusion_flutter_pdf` отклонён
(коммерческая/community-лицензия Syncfusion, pub.dev `unknown`), `pdfx` не нужен.

**Спайки (кодом, три гипотезы):** (1) прямые FFI-вызовы `pdfium_dart` из
изолята после `pdfrxInitialize()` падают — `Cannot invoke native callback from a
different isolate`; (2) в воркер-изоляте `pdfrx`
(`PdfrxEntryFunctions.instance.compute`) извлечение работает, результат
(`Uint8List` + метаданные) передаётся между изолятами; (3) рендер **области**
страницы с масштабом «пиксели изображения / размер на странице» возвращает
исходное разрешение (300×200), маски/цветовые пространства обрабатывает PDFium.

**Сделано:**
- `PdfImageExtractor` (`lib/api/parsers/pdf_image_extractor.dart`) — Image и
  Form XObject, метаданные (`width`/`height`/bpp/colorspace), положение
  (`FPDFPageObj_GetBounds` + матрица формы), порядок на странице, PNG в исходном
  разрешении (резерв — растр PDFium в размере отображения); guard-лимиты
  (≥ 32 px, ≤ 16 млн пикселей, ≤ 60 изображений, ≤ 2600 px сторона).
- `PdfPageClassifier` — постранично `textLayer`/`scanned`/`blank` (порог 50
  символов): смешанный PDF обрабатывается страница за страницей.
- `PdfPageRegionDetector` — сетка «чернил», дилатация, связные компоненты,
  склейка, отсев строк текста/тонких линий, вырезка из полного рендера без
  масштабирования; «одна большая схема» → страница целиком.
- `PdfScanPageExtractor`/`PdfScanDocument` — страницы скана (рендер PDFium,
  номера страниц) + области → `DocumentImage(source: renderedPage/croppedRegion)`.
- `PdfParser` — текст + изображения + рендеры/области; привязка к разделу
  (`ParsedDocumentBuilder.addImageToSection`), страница сохраняется; полностью
  сканированный PDF по-прежнему `scannedPdf` (страницы уходят image-частями).
- `DocumentImage` расширен обратно совместимо: `source`, `rect` (доли 0..1),
  `order`; DOCX/PPTX/ODT без изменений поведения.
- Фильтр `PdfImageFilter` (иконки, тонкие линии, однотонные плашки; повторы по
  SHA-256; небольшие формулы на странице с подписью рисунка сохраняются).
- Vision: `CardGenerationService` добавляет image-части документов для моделей
  с Vision (`selectVisionDocumentImages`: приоритет подпись → область/встроенное
  → площадь; ≤ 8 частей и ≤ 24 МБ, дедуп по SHA-256); перед каждой частью —
  подпись каталога (`GenerationAttachment.label`) во всех трёх протоколах,
  поэтому `image_id` сопоставим однозначно; каталог `<images>` полный, не
  вошедшие изображения разрешаются по `image_id` при импорте.
- `GenerationRunRequest.documentImages` → чанкер кладёт области скана во
  фрагмент своего файла; экран генерации разбирает скан `PdfScanPageExtractor`.
- Промпт `gen-ru-v7` = `gen-ru-v6` дословно + блок «ИЗОБРАЖЕНИЯ ИЗ PDF И
  СКАНОВ» (текст задания + правила каталога/частей/усечения); копия
  `docs/prompts/gen-ru-v7.txt` (тест сверяет байты); v5/v6 сохранены.
- `MediaStore`: парсер не пишет файлы (как DOCX), карточка при импорте пишет
  файл и строку `media` — сквозной путь покрыт интеграционным тестом.

**Гейты итерации:** `fvm flutter test --no-pub --coverage --exclude-tags golden`
→ **1822 passed + 8 skipped** (`All tests passed!`; baseline 1775 + 47 новых);
**набор CI (`--exclude-tags golden,live`) → 1819 passed** (офлайновый прогон);
покрытие рукописного кода **92.5 % (13638/14746)**, новые файлы:
`pdf_image_extractor` 87.3 %, `pdf_page_regions` 93.8 %, `pdf_parser` 91.3 %,
`pdf_scan_pages` 100 %, `document_image` 93.4 %; `fvm flutter analyze --no-pub`
→ **No issues found!**; `fvm dart format --set-exit-if-changed lib test
integration_test tool` → **449 файлов / 0 changed**;
`fvm flutter build windows --release --no-pub` → `cardflow.exe` (64,9 с).

**Тесты (47 новых):** `pdf_document_images_test` (10: обычный PDF, Form
XObject, без изображений, повторы, иконка, формула с подписью, скан →
`scannedPdf`, смешанный PDF, битое изображение), `pdf_page_classifier_test` (6),
`pdf_page_regions_test` (6), `pdf_scan_pages_test` (5, реальный PDFium),
`pdf_document_images_vision_test` (6: байты в запросе + подпись, без Vision,
лимит 8/каталог, дедуп, чужой `image_id`, страница скана),
`document_image_test` (7), `generation_chunker` (2: области скана в свой
фрагмент, сироты), `prompt_test` v7 (4: байты, v6 внутри, текст задания, JSON),
`test/integration/pdf_image_flow_test.dart` (1: PDF → изображение → image-part в
запросе → `image_id` → импорт → файл в `MediaStore` байт-в-байт).

**Живая проверка (DeepSeek, `deepseek-chat`, настоящий API):** `fvm flutter test
test/live/openai_compatible_deepseek_live_test.dart --tags live --no-pub` →
**7 passed** с промптом `gen-ru-v7`: `cards=3, tokens=5509`; fallback
`strict=400 → tolerant=200`; prompt-only `cards=3, image_query=3, prompt=gen-ru-v7`;
PDF-скан страницами (`pages=3, cards=2`); статика 20 карточек (пометок 4/20,
`rejected=0`); DOCX с рисунком (`images=1, image_id=4, with_image=4`).
Заодно исправлена устаревшая live-проверка: она ждала в сыром ответе
`image_query` (схема v4/v5), теперь принимает объект `image` (v6+) — тест
остался строгим, но соответствует действующей схеме.

**Ограничения итерации:** L115–L120 (нет локального OCR — текст скана
распознаёт vision-модель; геометрический детектор областей; векторные схемы на
страницах с длинным текстом не вырезаются; координаты вложенных форм — в
системе формы; лимиты 60/24/3 страницы/8 частей/24 МБ; отмена парсинга не
поддерживается). L76 **снято** в объёме «встроенные изображения PDF
извлекаются и используются».

**Красный CI и его причина (разобрано по фактам).** Прогон `481f2cb` дал по
одному падению в `test` на Ubuntu и Windows (остальные 7 job'ов зелёные).
Первая гипотеза — сетевой live-тест (L92) — не подтвердилась: после
`--exclude-tags golden,live` падение повторилось, **и воспроизвелось локально**
тем же фильтром: `test/widget/study/study_modes_test.dart: «карточка с due в
будущем пишется как тренировка»`. Причина — **тест-бомба с датой**: виджет
сравнивает `due` с реальными часами (`isDueForStudy(card, DateTime.now)`), а
фикстура задавала `due = DateTime.utc(2026, 11, 16, 12) + 2 дня`
= 2026-11-18 12:00 UTC — после этого момента due оказывается в прошлом и FSRS
пишется вместо тренировки. Подтверждено прогоном на **базовом коммите
`4d6b992`** (та же ошибка ⇒ дефект не внесён этой итерацией). Исправление:
due считается от текущего момента (`DateTime.now().toUtc() + 30 дней`), тест
по-прежнему проверяет «будущая due → тренировка». Заодно закрыто **L92**:
job `test` теперь `--exclude-tags golden,live` (обычный прогон офлайновый и
детерминированный; live-проверки — по тегу), аннотация падений публикует
строки `Failing tests`/`[E]`, guard `ci_pdfium_test` обновлён. После фикса
(`9cf28a2`) прогон
[`44349211802`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44349211802):
`format + analyze` ✅, `test` Ubuntu ✅, `test` Windows ✅, 6 сборок ✅;
`test` macOS **отменён раннером** — «The job was not acquired by Runner of type
hosted even after multiple attempts» (capacity constraints macOS arm64), шагов
не было, т.е. инфраструктура, а не ошибка кода → итоговый conclusion прогона
`failure` только из-за этого; повторный прогон — после docs-коммита.
Прогон [`44352510436`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44352510436)
(`19b2c3a`): `test` Ubuntu ✅, `test` Windows ✅, `format + analyze` ✅,
`build` android/windows/linux/ios ✅; `test (macos)` и `build macos` снова
**отменены раннером** — 0 шагов, «not acquired by Runner … capacity constraints
macOS arm64» (инфраструктура GitHub; так же было в итерации 7.16).

**Push/CI итерации L76:** `4d6b992..bdc5336`. Финальный прогон
[`44355509340`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44355509340)
(`bdc5336`) — **9/9 job success**: `format + analyze`, `test` × 3 ОС
(Ubuntu/Windows/macOS), `build` desktop × 3 + Android + iOS. Коммиты:
`77dca82` (извлечение PDF-изображений, vision, промпт v7, тесты),
`c21d753` (ADR-037/parsers/dependencies/STATE/limitations), `481f2cb`
(live-проверка схемы v6+), `553a3e6` (CI: `golden,live`, диагностика падений,
L92), `9cf28a2` (тест-бомба с датой), `19b2c3a`/`bdc5336` (STATE: факты
прогонов, инфраструктурные отмены macOS). Рабочее дерево: остались
**неотслеживаемые** файлы владельца (`lib/ui.rar`, `redesign/`) — в коммиты не
попали.

## Итерация cleanup-1 — отказ от «Nocturne» и фикс «Создать колоду» (2026-11-18, ADR-036)

**Факты старта:** `git status --porcelain` → пусто, `HEAD = 4ca8e00`
(этап 3 Nocturne, 43 коммита впереди `origin/main = 8e9db8a`); baseline
**2121 passed + 8 skipped**. Прогоны — только с `--no-pub` (L64).

**Решение владельца:** дизайн-система провалилась (скорость и стабильность);
полное удаление наследия, чистый Material 3, Indigo `#4F46E5`. ADR-035 →
**отменён** ADR-036.

**Критический баг «Создать колоду» (белый экран) — найдена корневая причина:**
`showNcDialog` собирал `actions` диалога во внешнем `BuildContext` экрана, а
`DecksScreen` живёт в ветке `StatefulShellRoute` со **своим навигатором**.
`Navigator.of(context).pop()` выталкивал из ветки **экран** вместо маршрута
диалога: `You have popped the last page off of the stack`
(`go_router/src/delegate.dart:178`), белый экран, незавершённый фьючер
`showDialog`, `!debugLocked` на финализации. Воспроизведено на
production-проводке (`CardFlowApp` + `createAppRouter`) — 0 виджетов
`DecksScreen` после закрытия диалога. Исправление: диалог снова
самодостаточный `_DeckNameDialog`, закрывающий себя из собственного `context`;
проверены все 12 мест `showDialog`. Ограждение —
`test/widget/decks/create_deck_dialog_test.dart` (3 случая: открыть/закрыть,
создать, пустое имя).

**Удалено (511 файлов, −28 059 строк):** `lib/ui/design/**` (56 файлов:
`NcAmbientBackground` + Aurora, `NcGlass`/`NcGlassGroup` и все
`BackdropFilter`, 37 компонентов с `rim light` и градиентами, токены
`nc_colors/typography/spacing/radii/depth`, `nc_theme`, `motion_scope`,
`haptics`, Nocturne-переходы), `test/golden/**` (346 PNG), `tool/screenshots/**`
+ `tool/extract_ui_keys.dart` (51), Nocturne-тесты (43), 7 ассетов шрифтов и
зерна, пакет `redesign/`. Восстановлено из `7458346` 46 файлов: экраны этапа 3,
оболочка, тема, `app.dart`, `main.dart`, ARB (88 Nocturne-строк), `pubspec.yaml`
(+`material_color_utilities`, `cupertino_ui` — удалены), `.gitignore`, `docs`.
Ни одна строка `lib/{domain,data,api}` не изменилась.

**Что стало вместо:** `AppTheme` — `ColorScheme.fromSeed` +
`ThemeData(useMaterial3: true)`, акцент Indigo `#4F46E5`; экраны — простые
Material/M3E-виджеты; фон статичен (кадры только по событиям).

**Гейты итерации:** `fvm flutter test --no-pub --coverage --exclude-tags golden`
→ **1775 passed + 8 skipped** (`All tests passed!`; 1771 baseline + 1 сетевой
live + 3 новых); покрытие рукописного кода **92.5 % (12948/13996)**
(`AppTheme` 100 %); `fvm flutter analyze --no-pub` → **No issues found!**;
`fvm dart format --set-exit-if-changed lib test integration_test tool` →
**438 файлов / 0 changed**; `fvm flutter build windows --release --no-pub` →
`cardflow.exe` (65,2 с). **Windows-смоук на реальном процессе**
(`integration_test/session_smoke_windows_test.dart -d windows --no-pub`) →
**All tests passed!** (10 с; debug-сборка 30,4 с) — в смоук добавлен шаг 0:
«Создать колоду» на боевой оболочке открывает и закрывает диалог, экран ветки
остаётся; дальше прежний сквозной сценарий (картинка Basic, дневной лимит,
генерация с настоящим Wikimedia) зелёный.

**Историческое наследие:** журналы `journal/redesign-1..3/` (146 файлов,
29,3 МБ) и ADR-035 сохранены со статусом «отменён» — причины закрытого
направления не переписываются. Новые ограничения — L111–L114 (L-seкция
`KNOWN_LIMITATIONS.md`).

**Коммиты итерации (5):** `ac3f109` — удаление Nocturne и возврат экранов
(+511 файлов удалено), `6de6eca` — Indigo-сид темы, `493f732` — тест диалога
«Создать колоду» на production-проводке, `500c9aa` — шаг диалога в Windows-смоуке,
`ae9227a` — ADR-036/STATE/journal/limitations.

**Push/CI:** `8e9db8a..ae9227a` (44 коммита: этапы 1–3 Nocturne + cleanup-1);
CI run [`44184233645`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/44184233645)
— **9/9 job success** (`format + analyze`, `test` × 3 ОС, `build` desktop × 3 +
Android + iOS).

## Редизайн «Nocturne» — этап 2 «Компоненты» (2026-11-17, ADR-035) — ОТМЕНЁН

**Факты старта:** `git status --porcelain` → пусто, `HEAD = origin/main =
8e9db8a` (`docs: confirm 9/9 CI for docs commit 734c120`). Baseline этапа 1 —
1924 passed + 8 skipped. Прогоны — только с `--no-pub` (L64).

**Гейты этапа 2:** `fvm flutter test --no-pub --coverage --exclude-tags golden`
→ **2036 passed + 8 skipped** (+112 к baseline); покрытие `lib/ui/design/`
**93,8 % (2672/2848)**, `components/` **93,1 % (2116/2272)**, рукописный код
**92,8 % (15825/17047)**; `fvm flutter test --no-pub test/golden` →
**298 passed** (298 PNG, 4,25 МБ); `analyze` **0**; `dart format
--set-exit-if-changed lib test integration_test tool` → **530 / 0 changed**;
`fvm flutter build windows --release --no-pub` → `cardflow.exe` (60,0 с).
Красная зона и экраны: `git diff --stat 8e9db8a..HEAD` пуст (19 файлов
Красной зоны, `*_screen.dart`, `app_shell.dart`, `review_chrome.dart`).

**Сделано (шаги 2.1–2.8):** библиотека `lib/ui/design/components/` — 37
компонентов + 7 внутренних примитивов (`NcTappable`, `NcPressScale`,
`NcFocusRing`, `NcSpringBuilder`, `NcStagger`, `NcScrollCollapseScope`,
`NcButtonAppearance`) по REDESIGN-SPEC §8: примитивы, действия, ввод,
структура, оверлеи, прогресс, сессионные. Каждый компонент — на токенах
`NcTheme.of`, пружинах `NcMotion.of` и `NcHaptics`; экспорт — `design.dart`;
ни один не импортирует Riverpod/роутер/домен (guard расширен).
**Глобальный переход тостов:** `showAppMessage` и `showArchivedUndoSnackbar`
в `deck_actions.dart` показывают `NcToast` при прежних сигнатурах, текстах,
«Отменить» и поведении undo; старые экранные тесты зелёные, добавлены два
теста проводки (`test/widget/design/toast_wiring_test.dart`).
**Golden-инфраструктура:** `test/helpers/nc_golden.dart` (8 вариантов:
dark/light × обычный/high-contrast × textScale 1,0/2,0), `nc_harness.dart`,
`glass_budget.dart`; каталог-полотно —
`journal/redesign-2/screenshots/components-catalog-{dark,light}.png`.

**Коммиты этапа (13):** red/green по группам — `9da7782`/`0446cc6` (2.1),
`e207be2`/`60164b9` (2.2), `507a49d`/`b59b672` (2.3), `7adf028`/`6107531`
(2.4), `82363c7` (2.5), `535ffe2`/`20dff64` (2.6), `5f33d0a`/`44e0c41` (2.7)
+ финальный verify/docs-коммит.

**Отклонения/решения (ADR-035, раздел «Этап 2»):** зерно стекла — процедурный
painter (детерминизм golden); `NcIcon3D`-резерв без `BackdropFilter` (бюджет
§4.4); `NcToast` не перехватывает указатель и обновляет полосу шагом 200 мс
(совместимость с `pumpAndSettle` старых тестов); AI-блик одноразовый;
neighbor-squish — доли `flex`; `NcFlip` при `disableAnimations` — кроссфейд
120 мс; golden сняты на Windows.

**Новые ограничения:** L98 (golden на Windows, CI без тега golden),
L99 (squish долями), L100 (NcTopBar/NcFab подключаются на этапе 3),
L101 (3D-ассетов нет — резерв), L102 (бюджет стекла на компонентах, не на
экранах), L103 (ступенчатая полоса тоста).

**Push/CI:** коммиты этапа 2 не пушились — push и прогон 9/9 job — по команде
владельца (AGENTS.md).

**Следующий шаг:** этап 3 «Каталог» — `NcNavDock`/`NcNavRail` и перевод
экранов вне сессии (оболочка, «Мои колоды», экран колоды, форма карточки,
конструктор, статистика, настройки, провайдеры) с сохранением ключей §9 и
бюджетом стекла ≤ 2 групп на экран.

## Редизайн «Nocturne» — этап 3 «Каталог» (2026-11-17)

**Факты старта:** `git status --porcelain` → пусто, `HEAD = 4b4cc21`
(этап 2 принят; на 15 коммитов впереди `origin/main = 8e9db8a` — push этапа 2
в remote не ушёл, выполняется владельцем). Baseline — 2036 passed + 8 skipped.

**Гейты этапа 3:** `fvm flutter test --no-pub --coverage --exclude-tags golden`
→ **2121 passed + 8 skipped** (+85 к baseline); покрытие рукописного кода
**93,1 % (16799/18043)**, порог 80 % пройден; `--tags golden` → **336 passed**
(экраны этапа 3 + библиотека этапа 2); `analyze` **0**; `dart format
--set-exit-if-changed lib test integration_test` → **541 / 0 changed**;
`fvm flutter build windows --release --no-pub` → `cardflow.exe` (67,2 с);
Windows-смоук `integration_test/session_smoke_windows_test.dart -d windows
--no-pub` → **All tests passed!** (39 с) — смоук переведён на фиксированные
кадры (`settle`), потому что в реальном процессе фон Aurora дрейфует
бесконечно и `pumpAndSettle` не завершается.

**Сделано (шаги 3.1–3.8):** оболочка `NcNavDock`/`NcNavRail`/сайдбар 248
(ключи `shell-nav-*`), «Мои колоды» с сеткой 1/2/3, сводкой и Hero-тегами,
экран колоды (hero-CTA, стат-пилюли, сетка режимов 2×4/4×2, парящий тулбар),
форма карточки + стили контента §9.20, конструктор с пронумерованными
секциями и `NcStepper`, статистика на токенах (`NcColors.heat`), настройки
(`NcSection`/`NcSlider`/`NcChip`/`NcStepper`) и провайдеры (карточки,
`NcDropdown`, проверка ключа бейджем). Guard миграции расширен на 13 файлов,
`ui_keys.txt` — **238 ключей**, Красная зона: `git diff --stat
4b4cc21..HEAD -- <19 файлов>` пуст. Скриншоты — 48 PNG (8 экранов × 2 темы ×
3 ширины), golden экранов — 16 PNG.

**Отклонения (журнал `journal/redesign-3/README.md`):** плитка колоды 92 px
вместо 88 (вмещение двух строк), аватар в конструкторе 40 px (NcIcon3D
запрещает < 40), миниатюры карточек в списке колоды не загружаются,
предпросмотр полей формы свёрнут по умолчанию, fade-out occlusion-маски
заменён мгновенным раскрытием (тесты контента ждут исчезновения после одного
`pump`), подсказка ⌘K в сайдбаре — этап 5.

## Редизайн «Nocturne» — этап 1 «Фундамент» (2026-11-17, ADR-035)

**Факты старта:** `git status --porcelain` → только `?? redesign/` (пакет
документации), `HEAD = origin/main = 7458346` (`docs: record green CI for
7.17`). Baseline: **1771 passed + 8 skipped**, одно падение — живой Wikimedia
(сеть, L92); в STATE 7.17 записано 1772 + 8 (расхождение — тот же live-тест).
Прогоны — только с `--no-pub` (L64).

**Гейты этапа 1:** `fvm flutter test --no-pub --coverage --exclude-tags golden`
→ **1924 passed + 8 skipped** (+152 к baseline); покрытие рукописного кода
**92.8 % (13706/14775)** (`tool/coverage_check.dart --min=80`); `analyze` **0**;
`dart format --set-exit-if-changed lib test integration_test tool` → **0
changed**; `fvm flutter build windows --release --no-pub` → `cardflow.exe`
(61,1 с). Скриншоты: `journal/redesign-1/screenshots/` — 60 PNG (15 экранов ×
2 темы × 390×844 и 1440×900). Красная зона и экраны: `git diff --stat` пуст
(`journal/redesign-1/red-zone.md`).

**Сделано (шаги 1.0–1.7):** ADR-035 (замена SPEC A4 в визуальном слое) и
спайки (`journal/redesign-1/spikes.md`); guard-тесты (`tool/extract_ui_keys.dart`
+ снимок 219 ключей, `design_tokens_test`, `no_network_fonts_test`,
`haptics_test`, изоляция `design/` в `architecture_test`); токены
`lib/ui/design/tokens/` (Nocturne/Porcelain/high-contrast/dynamic HCT,
типографика, сетка, радиусы, глубина, стекло); шрифты Onest/Literata/
JetBrains Mono (переменные, OFL, `LicenseRegistry`) и растровый тест
кириллицы; `NcTheme` (ThemeExtension) + ручной `ColorScheme` §1.5 в
`AppTheme` (публичный API прежний, elevation 0, прозрачный `scaffold`,
18 тем компонентов, шрифт дислексии во всех ролях); движение
(press/snap/gentle/celebrate, длительности, кривые) и `NcMotion`/
`NcHaptics` (throttle 40 мс); `NcAmbientBackground` (Aurora + зерно) и
`NcPageTransitionsBuilder`; подключение в `builder` `MaterialApp.router`
(`NcMotionScope → NcHapticsScope → NcAmbientBackground → M3ETheme`).

**Коммиты этапа:** `8158fc6` (ADR/спайки), `1daef8c` (guard-тесты),
`3559557` (токены), `bed3196` (шрифты), `1787097` (NcTheme/AppTheme),
`42f13df` + `e4fb90f` (движение/отклик), `a4a5e4c` (фон/переходы/проводка),
далее — журнал/verify.

**Отклонения (в ADR-035):** light-акценты Porcelain затемнены минимально
(4,38 → 4,77 : 1) до нормы AA §10; iOS/macOS делегируют Cupertino-переходом
(жест «назад»), `cupertino_ui` запинен 1.1.6; зерно — тайловый PNG, не
`grain.frag` (детерминизм golden/CI); `TextTheme.bodyLarge` — роль `bodyL`
(Onest 16/24), Literata-роль `answer` живёт в `NcTypography`; дрейф Aurora
выключен под `FLUTTER_TEST`.

**Новые ограничения:** L93 (M3E-виджеты не подчиняются теме), L94 (поля
ввода без superellipse), L95 (дрейф Aurora не виден в тестах), L96 (бюджет
стекла не измерен — нет Android SDK), L97 (guard-долг: 29 литералов цвета +
7 файлов с `HapticFeedback.`, burn-down в этапах 3–4).

**Push и CI этапа 1:** `7458346..9a19d97` (9 коммитов + пакет
`redesign/`). CI run
[`43970683883`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43970683883)
— **9/9 job success** (`format + analyze`, `test` × Ubuntu/Windows/macOS,
`build` desktop × Linux/Windows/macOS, `build` mobile Android/iOS). Проверочный
docs-коммит `734c120` (`docs: record green CI for Nocturne stage 1`) — CI run
[`43973443414`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43973443414)
— **9/9 job success** (проверено через GitHub API по SHA, jobs: тот же набор).

**Следующий шаг:** этап 2 «Компоненты» — `lib/ui/design/components/` по
REDESIGN-SPEC §8 (примитивы → действия → ввод → структура → оверлеи →
прогресс → сессионные), golden-тесты, счётчик групп `BackdropFilter`.

## Итерация 7.17 — где остановились (до редизайна)

**Дата:** 2026-11-16 · **Этап:** итерация **7.17** «Глобальный рендер LaTeX и
cloze во всех режимах» (ADR-034) — завершена.

**Факты старта 7.17 (сверено командами):** `git status --porcelain` → пусто,
`HEAD = origin/main = 4dfe10c` (`docs: note cancelled macos/ios jobs and rerun
CI`) — в STATE 7.16 последним записан `aad938f`, после него был docs-коммит,
исправлено. Baseline — **1742 passed + 8 skipped**
(`flutter test --no-pub --exclude-tags golden`), `analyze` **0**, `format` **0**.
Flutter 3.47.9 / Dart 3.13.7 (FVM); Windows 11; Android SDK/JDK/Xcode нет (L2).
Прогоны — только с `--no-pub` (L64).

## Сверка STATE с кодом (7.17, старт)

Проверено по файлам, расхождения исправлены:

- **Режимы:** `classic`, `feed`, `practice`, `constructor` (`_SessionModeAction`
  в `lib/ui/decks/deck_screen.dart`) + новые `test`, `typing`, `match`,
  `true_false` (7.15/7.16). Маршруты — `/decks/:deckId/{study,feed,practice,
  test,typing,match,true-false}` и `/constructor`. Подтверждено.
- **Рендер карточки:** единая точка — `lib/ui/cards/content/`
  (`CardContentView`, `LatexText`, `ClozeText`, `InlineLatexText`). До 7.17
  новые режимы использовали `CardContentView` только для вопроса.
- **Факты приложения:** копия `%APPDATA%\ru.example\cardflow\cardflow\
  cardflow.sqlite` — 175 карточек, 61 с LaTeX (61 формула в ответах, часть в
  вопросах), 6 cloze; все 78 уникальных формул парсятся `flutter_math_fork`.

## Сверка STATE с кодом (7.14, старт)

Проверено по файлам, расхождения исправлены:

- **Режимы:** реально четыре — `classic`, `feed`, `practice`, `constructor`
  (`_SessionModeAction` в `lib/ui/decks/deck_screen.dart`; маршруты
  `/decks/:deckId/{study,feed,practice}` и `/constructor`). В истории STATE
  конструктор упоминался только в итерации 6 — здесь зафиксировано явно.
- **Промпты генерации:** `gen-ru-v5` — сырой литерал
  `lib/api/prompts/system_prompt.dart`, дословная копия
  `docs/prompts/gen-ru-v5.txt`; механизм версии — константы +
  `CardGenerationService.promptVersion`. Подтверждено.
- **ImageSearchService:** до 7.14 это **Openverse**
  (`lib/api/images/image_search_service.dart`), а цепочка —
  `CompositeCardImageFinder` (Commons → Wikipedia → Openverse). В 7.14
  `ImageSearchService` стал цепочкой провайдеров (ADR-031), старые сервисы
  заменены на `ImageProvider`-реализации.
- **MediaStore:** был только файловый (байты по пути); метаданных
  провайдера/лицензии/isPlaceholder не было, `media` их не хранит. В 7.14
  добавлены побочные `<путь>.meta.json` (`MediaMetadata`), схема БД не менялась.
- **FSRS:** `FsrsScheduler` (`lib/domain/scheduling/scheduler.dart`), маппер
  `fsrs_mapper.dart`, начальное состояние `CardSchedulingMapper.initialScheduling`.
  Подтверждено.
- **Лист режимов:** `showModalBottomSheet` в `_startSession`
  (`lib/ui/decks/deck_screen.dart`), ключи `review-mode-*`. Подтверждено.
- **ARB:** один файл `lib/l10n/app_ru.arb`; `supportedLocales` — только `ru`,
  `app_en.arb` нет. Требование задания «ARB (ru, en)» конфликтует с жёстким
  правилом AGENTS/SPEC (локаль только `ru`) и guard-тестом `ru_strings_test`:
  новые строки добавлялись в `app_ru.arb`; английская локаль не вводилась
  (продуктовое решение, не самовольное изменение).
- **Правило «абстрактные понятия без картинки»** было в валидаторе
  (`_isAbstractCard` + `CardIssueCode.abstractImageQuery`) — удалено в 7.14
  вместе с промптом v6.

## Итерация 7.14 — итог (ADR-031)

**Гейты 7.14:** `test --no-pub --coverage --exclude-tags golden` → **1660
passed + 8 skipped** · покрытие рукописного кода **92.0 % (12159/13218)** ·
`analyze` **0** · `format` **0 changed** · `build windows --release --no-pub` →
`cardflow.exe` (84,4 с) · Windows-смоук
`integration_test/session_smoke_windows_test.dart -d windows --no-pub` →
**All tests passed!** (9 с) — форма+картинка, лимит, сессия, генерация с картинкой.

**Сделано:**
- Промпт `gen-ru-v6` (сырой литерал + `docs/prompts/gen-ru-v6.txt`, тест
  байт-в-байт); v5 сохранён. Обязательный объект `image` у каждой карточки
  (`query`, `fallback_query`, `kind`), канонические якоря схем
  (`free body diagram …`, `force couple diagram …`), запреты (русские слова,
  «image/photo of», имена файлов, LaTeX, одно слово, повторы в колоде).
- Схема: строгая v6 для провайдера; локальная терпимая `localCardItemSchema`
  принимает и v5 (`image_query` строкой/`null`), и карточку без `image`.
- Нормализация `image_query_normalizer.dart`: чистка запрещённых слов,
  не-латиницы, имён файлов и LaTeX; обрезка до 7 слов; сборка из fallback;
  дополнение вида; legacy-вывод kind. Правка → `imageQueryAdjusted`, карточка
  не отбрасывается.
- Цепочка `ImageSearchService` + интерфейс `ImageProvider`
  (`wikimedia`, `wikipedia`, `openverse`, `pixabay`, `pexels`): таймаут 6 с на
  провайдера, бюджет 20 с на карточку, основной запрос → fallback, скачивание
  с лимитом 4 параллельно, фильтры JPEG/PNG/WebP + короткая сторона ≥ 400 px +
  пропорции ≤ 3:1 + безопасный поиск, кэш LRU 32, дедупликация URL, ретрай
  одного 429/5xx с backoff, затем следующий провайдер. Ключи Pixabay/Pexels —
  только `--dart-define`/env; без ключа провайдера нет.
- Заглушки: `PlaceholderImageGenerator` (8 палитр, градиент+паттерн+иконка
  вида, детерминированно от хэша содержимого), PNG 800×450/800×600, флаг
  `isPlaceholder`, провайдер `placeholder`. Метаданные атрибуции
  (`provider`, `sourceUrl`, `author`, `license`, `query`, `fallbackQuery`,
  `kind`) — в `MediaStore` рядом с файлом; GC чистит их вместе с медиа.
- «Найти картинку заново» в редакторе карточки (`CardImageRefresher`) и
  фоновый ретрай заглушек на старте (`main.dart`, ≤ 5 за запуск, ошибки глушатся).
- UI: `CardImageView` (16:9, схема 4:3, cover/contain, скругление 16, fade-in,
  скелетон, max-height 220), полноэкранный просмотр с зумом и атрибуцией;
  картинки в предпросмотре, Классике, Ленте, Тренировке, редакторе; живой
  список карточек во время генерации (`GenerationProgress.cards`).
- Тесты: нормализация, схема/совместимость v5, провайдеры (включая
  Pixabay/Pexels на мок-клиенте), цепочка (приоритет/таймаут/фильтры/ретраи/
  кэш/лимит параллелизма/дедуп), заглушки (детерминизм/флаги), `MediaStore`
  и GC, `CardImageRefresher` (замена заглушки, лимит, ошибки), pipeline
  (заглушка, дедуп URL, fallback/kind), виджеты (фото/схема/заглушка/без
  картинки, overflow 360×640 и 1280×800, fullscreen+атрибуция, «Найти заново»,
  живые карточки).

**Живая проверка (2026-11-16, `deepseek-chat`, настоящая сеть):** две колоды по
18 карточек (`test/live/images_v6_live_test.dart`, отчёт
`journal/iteration-7.14/live-metrics.{md,json}`, картинки в
`journal/iteration-7.14/images/`):

| Колода | Карточек | Настоящих | Заглушек | Провайдеры | Ср. догрузка |
|---|---|---|---|---|---|
| Статика | 18 | 18 (100 %) | 0 | wikipedia 14, wikimedia 4 | 3,5 с |
| Биология | 18 | 18 (100 %) | 0 | wikipedia 10, wikimedia 8 | 1,9 с |

Ручная оценка 10 случайных карточек (`journal/iteration-7.14/relevance.md`):
**Биология 8/10** — цель достигнута; **Статика 1/10** — цель ≥ 7/10 не
достигнута. Выполнена одна итерация правки промпта (канонические якоря схем),
повторный замер: настоящих картинок 100 %, уместность «Статики» осталась низкой
(2/18 по всей колоде), «Биология» — 13/18. Причина — полнотекстовый поиск
Commons/Wikipedia для абстрактных механик совпадает с посторонними статьями
(фазовые диаграммы, карты, портреты); фильтры формата/размера их пропускают.
Ограничение — L84; рекомендация — семантическая проверка релевантности
(vision/LLM) или курируемый источник схем. Заглушка в этих случаях не
включается, т.к. картинка формально найдена.

**Долги 7.14:** L81 (Pixabay/Pexels без ключей), L82 (метаданные вне БД),
L83 (seed заглушки — хэш содержимого), L84 (семантическая релевантность),
L85 (метрики на одной модели), L86 (дедуп URL в пределах запуска).

## Итерация 7.15 — итог (ADR-032)

**Гейты 7.15:** `test --no-pub --coverage --exclude-tags golden` → **1715
passed + 8 skipped** · покрытие рукописного кода **91.7 % (12974/14143)** ·
`analyze` **0** · `format` 0 changed · `build windows --release --no-pub` →
`cardflow.exe` (см. отчёт о прогоне) · Windows-смоук — после 7.16.

**Сделано:**
- Домен: `StudyMode` (`test`, `typing`, `match`, `true_false`; wire-значения для
  `review_logs.mode`), политика FSRS (`isDueForStudy`: новая карточка тоже
  «due» — первая оценка создаёт расписание; будущая `due` — тренировка),
  очередь (`buildStudyQueue`: due/новые, затем будущие), `AnswerType`
  (`short_text|number|formula|long_text`; для ввода — ≤ 60 символов, ≤ 6 слов,
  без LaTeX/переносов), нормализация (NFC через `unorm_dart`, регистр, ё/е,
  пробелы, пунктуация, ответы через `/`/`;`), `AnswerMatcher`
  (`exact|almost|wrong`, Левенштейн 1/2, diff missing/extra), `DistractorGenerator`
  (3 ответа из колоды того же типа, близкой длины; числа — та же единица; без
  дублей; позиция правильного по seed; `aiDistractors` как вход).
- `StudySessionController`: общая очередь/прогресс/итоги/undo/«Повторить
  ошибки»; due → `Scheduler`+`ReviewRepository` (`mode`), будущие →
  `PracticeRepository` (`mode`; undo фильтруется по mode, классический журнал
  не удаляется). Порт тренировки расширен необязательным `mode`.
- Экраны: `MultipleChoiceScreen` (4 варианта, зелёный/красный, автопереход 1,2 с
  кроме reduce motion, пружина+haptics, клавиши 1–4/Enter, итоги и повтор
  ошибок), `TypingScreen` (exact/almost/wrong, diff, «Я был прав» = undo +
  Good, «Показать ответ» = Again, Enter); маршруты
  `/decks/:deckId/{test,typing}`; лист режимов с числом доступных карточек и
  неактивными пунктами при их нехватке; ARB (ru).
- Тесты: 9 domain (тип/матчер/дистракторы/очередь/политика), 8 controller,
  16 widget (Тест/Ввод), 3 листа режимов, mode-scoped undo; полный прогон —
  зелёный.

**Решения/отклонения:** ИИ-дистракторы (batch-запрос на колоду и кэш) в этой
итерации не подключены: генератор принимает `aiDistractors`, но production-
источника ИИ и кэша нет — карточки, для которых в колоде меньше 4 подходящих
ответов, пропускаются в Тесте (L87). Дневные лимиты новые режимы не учитывают
(L88) — FSRS пишется только для due, но лимит новых/повторов может быть
превышен; это осознанное упрощение до обсуждения владельцем.

## Итерация 7.14 — CI

Push `cc88e0c..bf28359`; CI run
[`43901313115`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43901313115)
— **9/9 job success** (format+analyze, test ×3, build desktop ×3, mobile 2).

## Итерация 7.15 — CI

Push `bf28359..df0e873`; CI run
[`43904903386`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43904903386)
— **9/9 job success** (format+analyze, test ×3, build desktop ×3, mobile 2).

## Итерация 7.17 — итог (ADR-034)

**Гейты 7.17:** `test --no-pub --coverage --exclude-tags golden` → **1772
passed + 8 skipped** (baseline 1742 + 8; первый прогон дал 1771 + 8 и одно
падение живого Wikimedia-теста — сеть/rate-limit, повторный зелёный, L92) ·
покрытие рукописного кода **91.9 % (12947/14085)** · `analyze` **0** ·
`format` 0 changed · `build windows --release --no-pub` → `cardflow.exe`
(60,8 с).

**Причина по фактам:** вопрос новых режимов уже рендерился через
`CardContentView`, а остальной текст — сырым `Text`: варианты «Теста», плитки
«Подбора пар» (все 12), утверждение и пояснение «Верно/Неверно», строка
правильного ответа и diff «Ввода ответа», список ошибок на итогах. ЛаТеХ в БД
корректен (78/78 формул парсятся) — ломался только рендер.

**Сделано:**
- `latexTextSpans()` (`lib/ui/cards/content/latex_spans.dart`) — единый inline-
  рендер текста с формулами (`$…$`, `$$…$$`, `\(…\)`, `\[…\]`): текст —
  `TextSpan`, формулы — `WidgetSpan(Math.tex)`, все сразу; стиль наследует
  родителя, `fontSize`/`color` дозаполняются из темы.
- `CardText` (`lib/ui/cards/content/card_text.dart`) — «текст карточки вне
  карточки»: cloze → `ClozeText`, формулы → `InlineLatexText`, plain → `Text`;
  `style/textAlign/maxLines/overflow/revealed`. `InlineLatexText` переписан на
  общий хелпер (plain-текст остаётся `Text` с `data` — тесты не ломаются).
- `CardContentView.showAllFormulas` — вопрос режимов показывает все формулы
  сразу (пошаговое раскрытие — механика «Классики»); cloze-пропуски скрыты.
- Семантика вариантов «Теста» — без `$` (`plainTextOfLatex` в
  `latex_markup.dart`).
- `AnswerDiffView` (публичный) собирает фрагменты через `latexTextSpans`:
  полная формула рендерится, обрывок остаётся текстом (без падения).
- Домен (ADR-034): `AnswerType.isChoice` + `AnswerTypes.isChoice` (короткий/
  число/**формула**, ≤ 120 символов); `DistractorGenerator`, лист режимов и
  дистракторы «Верно/Неверно» используют `isChoice`; «Ввод ответа» остаётся на
  `isTypable`. `classifyAnswer` относит `\(…\)`/`\[…\]` к `formula`.
- Скриншоты `journal/iteration-7.17/screenshots/` (Тест с формулами в вопросе и
  четырёх вариантах, Пары, Ввод, Верно/Неверно); `tool/screenshots` грузит
  KaTeX-шрифты `packages/flutter_math_fork/KaTeX_*`.
- Тесты: +30 (10 `study_mode_latex_test`, 11 `card_text_test`, 6 доменных,
  1 лист режимов, 2 в существующих наборах). Отчёт —
  `journal/iteration-7.17/README.md`.

**Решения/долги:** формульный ответ теперь допустим в «Тесте» (выбор) и как
дистрактор «Верно/Неверно», но не в «Вводе ответа»: контракт 7.15 «формулы не
строят вопрос» заменён осознанно (ADR-034). L87/L88 не менялись. Схема БД и
`format_version` не менялись.

## Итерация 7.17 — CI

Push `4dfe10c..b199dbc`; CI run
[`43935245725`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43935245725)
— **9/9 job success** (format+analyze, test ×3, build desktop ×3, mobile 2).

## Итерация 7.16 — итог (ADR-033)

**Гейты 7.16:** `test --no-pub --coverage --exclude-tags golden` → **1742
passed + 8 skipped** · покрытие рук��писного кода **91.7 % (13521/14743)** ·
`analyze` 0 · `format` 0 changed · `build windows --release --no-pub` →
`cardflow.exe` (52,4 с).

**Сделано:**
- «Подбор пар»: домен `MatchGame` (6 пар, 12 плиток, перемешивание по seed,
  selected/matched/mismatch/moves, `select → selected|matched|mismatch|ignored`),
  экран `MatchScreen` (сетка 3/4 колонки, таймер с первого тапа, встряхивание
  несовпавшей пары, исчезновение найденной, итог + лучшее время, «Ещё раз»,
  «Готово»); `MatchBestStore` + `DriftMatchBestStore` — JSON v1 в `app_settings`
  (`study.match.best`), схема БД не менялась. FSRS не пишется.
- «Верно/Неверно»: домен `TrueFalseQuestion` (50/50 из правильного ответа или
  дистрактора колоды, seed), экран `TrueFalseScreen` (утверждение, кнопки ✓/✗,
  свайп вправо/влево, плашка результата с правильным ответом, авто-переход 0,9 с
  кроме reduce motion, итоги/повтор ошибок) на общем `StudySessionController`
  (`mode='true_false'`, FSRS только для due, остальные — тренировка).
- Маршруты `/decks/:deckId/{match,true-false}`, пункты листа режимов с числом
  доступных карточек и неактивным состоянием, ARB (ru). Тесты: домен
  (MatchGame/TrueFalse), хранилище на реальной drift-БД, widget (9 сценариев),
  лист режимов, роутер (17 маршрутов).

**Скриншоты (7.14–7.16):** `journal/iteration-7.15/screenshots/` — карточка с
фото/схемой/заглушкой, «Тест» (светлая/тёмная), «Ввод ответа», «Подбор пар»,
«Верно/Неверно» (тёмная); сняты golden-рендером реальных экранов
(`tool/screenshots/screens_test.dart`), README — рядом.

**Решения/долги:** лучшие результаты «Пар» — локальный кэш, не входят в
статистику/экспорт; таймер игры — `Timer.periodic` экрана (L33/L88);
ИИ-дистракторы по-прежнему не подключены (L87).

## Итерация 7.16 — CI

Первый push (`8eedd84`) — CI run
[`43909148956`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43909148956)
**упал только на `format + analyze`** (неиспользуемые импорты в новом
test/tool), все test/build job'ы зелёные. Фикс `ed83795` → CI run
[`43913907014`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43913907014)
— **9/9 job success**. Push 7.16: `ed83795..b58895a` (фикс analyze, скриншоты `3aac099`,
STATE/AGENTS `b58895a`); финальный CI run
[`43915833682`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43915833682)
— **9/9 job success**. Docs-коммит `aad938f` (run
[`43918913669`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/43918913669)):
все выполнявшиеся job'ы зелёные, `build macos`/`build ios` **отменены раннером**
(инфраструктура, не ошибка шага) — повторный прогон после docs-правки.

## Итерация fix-gen — итог (архив, v5)

**Причины (диагностика `journal/iteration-fix-gen/diagnosis.md`):**
- Д4/Д6: модель пишет LaTeX одним `\` в JSON → `\frac`→form feed, `\alpha`→
  `FormatException`; фрагмент падал `invalidResponse`, формула молча портилась.
- Д6: все схема- и структурно-невалидные карточки роняли фрагмент; предпросмотр
  не импортировал пак из-за одной невалидной карточки.
- Д3: изображения файлов не извлекались (парсеры читали только текст).
- Д2: производный `image_query` из текста вопроса давал случайные картинки.

**Сделано:**
- Промпт `gen-ru-v5` дословно (`lib/api/prompts/system_prompt.dart` +
  `docs/prompts/gen-ru-v5.txt`, тест байт-в-байт); блоки `<materials>`,
  `<wishes>`, `<limit>`, `<images>`; `Файл: <имя>`; лимит карточек из пожеланий
  делится по фрагментам пропорционально (`generation_card_limit.dart`).
- Схема A8.4 + `image_id`, поштучная проверка, проекции OpenAI/Gemini/Anthropic
  (ADR-029); валидатор: `image_id` вне каталога → null; `image_query` — латиница
  ≤ 7 слов; абстрактные понятия без картинки; tags ≤ 3.
- LaTeX: `latex_escape_repair.dart` (до/после JSON), `\(\)`/`\[\]` → `$…$`,
  `\$` не формула; `LatexText`/`ClozeText`/`InlineLatexText` через `Math.tex`.
- Изображения DOCX/PPTX/ODT (`DocumentImage` + контекст, фильтры мусора) →
  `<images>` фрагмента → `image_id` → байты файла; предпросмотр: убрать/заменить.
- Причины сбоя фрагмента (`GenerationFailureReason`, 13 кодов) в
  `generation_jobs.error_code` и debug-лог; частичный импорт; кнопка неактивна
  только без выбранных карточек; ошибки «Фрагмент K из M: причина».
- Д5: мягкие проверки качества (7 пометок) + eval-набор 3 сценария + live-метрика.
- Д1: кнопка неактивна без файлов/темы, подсказка ARB, имя колоды из темы,
  `source_excerpt` при пустых материалах → null.

**Доказательства:** `journal/iteration-fix-gen/{diagnosis,red-output,review,verify,summary}.md`;
тесты `latex_escape_repair_test`, `latex_render_fix_test`, `document_images_test`,
`card_generation_images_test`, `generation_fix_gen_test`, `card_quality_test`,
`quality_eval_test`, `generation_preview_partial_test`, `failure_reasons_test`,
`generation_failure_message_test`, `prompt_test` (байты).

## Известные ограничения (актуальные)

L1, L2, L4–L8, L10–L16, L18–L20, L23–L25, L27, L28 (только Windows), L30,
L31–L34, L35, L36, L37–L44, L46–L52, L53 (живой PDF-part), L54, L55, L56,
L57–L59 (≤ 3 страниц), L60 (снято 7.12; предпросмотр — fix-gen), L61, L62–L64,
L65, L66 (обновлено L80), L67, L68, L69, L70, L71–L75,
**L76** (изображения внутри PDF не извлекаются), **L77** (только JPEG/PNG из
документов), **L78** (ручные клики/скриншоты владельца), **L79** (причины
сбоя перечнем в `error_code`), **L80** (поштучный отброс карточек моделей,
не следующих strict-схеме), **L81** (Pixabay/Pexels без ключей), **L82**
(атрибуция в побочном JSON, не в БД), **L83** (seed заглушки — хэш
содержимого), **L84** (семантическая релевантность картинок не проверяется),
**L85** (метрики на `deepseek-chat`), **L86** (дедуп URL в пределах запуска),
**L87** (ИИ-дистракторы не подключены: мало ответов → карточка пропускается в
Тесте), **L88** (новые режимы не учитывают дневные лимиты), **L89** (семантика
формул — текст без `$`), **L90** (посимвольный diff для формул не показывается),
**L91** (KaTeX-шрифты в скриншот-харнессе грузятся вручную), **L92** (live-тесты
поиска картинок идут в общем прогоне и зависят от сети).

## История

- 7.17 «Глобальный рендер LaTeX и cloze во всех режимах» (2026-11-16) — ADR-034,
  гейты выше.
- 7.16 «Подбор пар» и «Верно/Неверно» (2026-11-16) — ADR-033, гейты выше.
- 7.15 «Тест» и «Ввод ответа» (2026-11-16) — ADR-032, гейты выше.
- 7.14 «Картинка у каждой карточки» (2026-11-16) — ADR-031, CI run `43901313115` 9/9.
- fix-gen «Исправление генерации» (2026-11-16) — ADR-029/030.
- 7.12 «Фикс UX картинок, лимитов и поиска ИИ» — CI run `43750931989` 9/9.
- 7.11 «FSRS новых карточек, картинки, сканы и Practice Mode» — CI run
  `43742161910` 9/9.
- 7.10 «Prompt-only, PDF и картинки» — CI run `43728048903` 9/9.
- 7.9 «PDF-сканы, иллюстрации и occlusion» — CI run `43703387395` 9/9.
- 7.8 «Вложения и Vision» — ADR-022, CI run `43650756271` 9/9.
- 7.6 «Пустой ответ LLM» — CI runs `43637919516`/`43639479927` 9/9.
- 7.5 «Провайдеры и ключи» — ADR-020, CI run `43632334916` 9/9.

## TASK 05 — Controlled Live Generation Validation, подготовка A–C (2026-11-19)

**Старт:** `git status --porcelain` → только `?? redesign/`; `HEAD = 6bdf3e4`;
baseline **2157 passed + 16 skipped**, `analyze` 0.

**Сделано (без единого платного запроса):**
- каталог DeepSeek приведён к официальной странице 2026-11-19:
  добавлены `deepseek-flash` (default, 1M, Vision) и `deepseek-v4-pro` (1M),
  legacy `deepseek-chat`/`deepseek-reasoner` оставлены для сохранённых
  аккаунтов; это убрало «1 карточку на запрос» у unknown-модели (L137/L139
  обновлены, L147);
- live-инфраструктура: logical/HTTP/attempts/retries разделены, бюджеты общие
  на файл (`LiveRecordingCaller`, `LiveProbeTransport`, `LiveAttemptLimiter`),
  `LiveCostGuard` резервирует стоимость каждой физической попытки до отправки,
  strict-400 освобождает резерв; отчёт содержит цены, estimated/actual cost,
  `requestCosts[]`, latency; `note` редактируется;
- сценарии A–C: A = 5 карточек (1 запрос), B = 40 (6 запросов, continuity),
  C = DOCX с 3 Heading1 через production `DocxParser`; importability
  проверяется `CardDraft.validate()`;
- `CARDFLOW_LIVE_SCENARIOS` — явный список id, чтобы A–C не задевали Test D;
- ручная рубрика 8 критериев 0/1/2 + `LiveDocumentAssessment` для Test C;
- артефакты: `journal/task05/{audit,test-plan,budget,readiness-report}.md`,
  `journal/task05/results/README.md`; `docs/generation-pipeline.md` §9.

**Гейты:** `test --no-pub --exclude-tags golden` → **2177 passed + 16 skipped**;
`test/unit/live` → **48 passed**; Test F (`generation_recovery_http_test`) →
**11 passed**; `test/live --tags live` → **16 skipped, 0 запросов**; `analyze`
0; `format` **500 файлов / 0 changed**; `build windows --release --no-pub` →
`cardflow.exe` (62,1 с); `--coverage` → **92.4 % (16202/17535)**.

**Коммиты:** `4e385ff` (каталог DeepSeek), `e401c69` (live-инфраструктура и
A–C), docs-коммит `docs(journal): record TASK 05 live readiness` (аудит, план,
бюджет, отчёт). Push не выполнялся.

**Платные запросы:** не выполнялись. `DEEPSEEK_API_KEY` present в Windows
User scope, значение не выводилось. Готовность A–C — YES, запуск только по
отдельному разрешению (`journal/task05/readiness-report.md`). Ограничения:
L143–L148 (биллинг 400/повторов, thinking mode, live-импорт в БД, legacy
DeepSeek, ручная приёмка).

## Итерация «аудит 1.0 → исправления → повторный аудит» (2026-11-22/23)

**Вход.** Независимый аудит `review/REPORT.md` (снимок `53ead19`): вердикт
«НЕ ГОТОВО», 2 blocker (F1, N1), 5 critical (N2, D1, D2, D3, D5, F3, D15/A1),
~30 major/minor.

**Выход.** `review/FIXED.md` — статус каждой находки с доказательством;
`review/screenshots/after/` — скриншоты живого приложения; `design/PROGRESS.md` —
этапы, гейты, ограничения.

**Гейты на финальном снимке:** `analyze` — 0; `format --set-exit-if-changed` — 0 changed;
полный `test --exclude-tags golden` — **2646 passed + 16 skipped**; `build windows --debug` — ок.

**Повторный аудит.** Аудитор v2 (`review/REPORT_v2.md`, снимок `820d095`):
«УСЛОВНО ГОТОВО», 0 blocker/critical, 2 major (A1 переполнение тулбара на 390×844;
D1 обрезка вопроса на 800×600) и 5 minor. Все major и 4 minor закрыты
(`ac4ba2d`), N2 (sticky-якоря настроек) принят как minor. Аудитор v3
(`review/REPORT_v3.md`, снимок `ac4ba2d`): **«ГОТОВО»**, 0 blocker/critical,
main-сценарии пройдены, данные профиля не изменены; новая находка — косметический
minor D4 (подпись первого поля формы), запас прокрутки увеличен (`1a7f074`).

**Ограничения:** реальный платный ИИ-прогон не запускался; Android-специфика
(нет SDK) и screen-reader не проверялись; golden-тесты — Linux CI.

## Итерация «визуальный аудит v7 → исправления → аудиты v8/v9» (2026-11-23)

**Вход.** Независимый аудит `review_visual/GATES.md` (снимок `a087ee4`): вердикт
«НЕ ГОТОВО», 11 FAIL из 12 (G1 оценки до ответа, G3 карточка 24–54 % ширины и
81–90 % пустоты, G4 cover-обрезка 25–61 %, G5 серые оценки и undo, G2 кнопки
48–53 px и кегль 14,4, G6/G7/G9/G10/G11).

**Работа.** Коммиты `0701f12`, `b29b621`, `9240306`, `eb43817`:
оценки живут только после раскрытия (внутри карточки), карточка считается от
окна (≥60 % ширины) и принимает высоту содержимого с минимумом 430 × множитель,
панель оценок 56–67 px с кеглем 18 и зазором ≥12, изображения всегда contain и
по пропорциям файла, предпросмотр формы получает метаданные, экраны проверки —
единая карточка вопроса и центрирование, ширины детальных страниц адаптивны,
анимации из единой шкалы (панель оценок fade+slide 220 мс, reduced motion),
контекстное меню карточки — popup.

**Гейты на финальном снимке:** `analyze lib test` — 0; полный
`test --exclude-tags golden` — **2678 passed + 16 skipped**; `build windows
--debug` — ок; `dart format` — 0 changed.

**Аудиты.**
- v8 (`review_visual/GATES_V2.md`, снимок `9240306`): 9 PASS, 3 FAIL — G3/G8
  (сплошная пустая полоса 452 px = 37,2 % высоты, чернила 7–11 %) и G10
  (живое окно 844×390 физических px = 562×260 лог.: «BOTTOM OVERFLOWED BY
  62 PIXELS», 2 из 4 оценок недоступны). Вердикт «НЕ ГОТОВО».
- Исправления по v8: карточка больше не растягивается (полоса 37,2 → 25,9–29,9 %,
  чернила 2,6–7,1 → 11,3–28,0 %), в низком окне панель оценок — один ряд,
  скрыты надзаголовок/повтор вопроса/прогресс, содержимое прокручивается;
  G10-тесты на 562×260 и 533×400.
- v9 (`GATES_V3.md`): 9 PASS / 3 FAIL (G3/G8 полоса 30,1–30,4 %, короткие 33–35 %, лента 45,2 %; G10 — лента схлопывалась в 0 на 562×260).
- v10 (`GATES_V4.md`): 10 PASS / 2 FAIL (G8 лента 33–34 %; регрессия G5 — дубль подписи «ВОПРОС»).
- v11 (`GATES_V5.md`): 11 PASS / 1 FAIL (G8 лента 32,6–33,5 %; причина — невидимый `SizedBox` в `spaceEvenly`).
- v12 (`GATES_V6.md`): **12 PASS / 0 FAIL — «ГОТОВО»** (лента 18,9–21,6 % на 8 живых карточках, медианный вопрос 20,7 %).

**Ограничения.** Высота карточки на «логических» 2K@100 %/4K — 29–37 % окна
(на живых 2K/FullHD — 56–59 %): «≥60 % высоты» и «≤30 % пустоты» для вопроса в
1–2 строки несовместимы; выбран второй критерий. Лента/тренировка живьём не
сняты в финале. Тёмная тема, контраст, дислексия, dynamic color, screen reader —
не перепроверялись.

## Итерация «UI/UX-редизайн v3: лента, оценки, фильтры, поиск» (2026-11-24)

**Старт.** `git rev-parse --abbrev-ref HEAD` → `main`; `HEAD = 36f8738`
(`docs(review): зафиксировать внешний сбой macOS-раннера в CI`); рабочее дерево
содержало только прежние журналы/аудиты (`review_visual/`, `review_final/`).
Baseline: `fvm flutter analyze --no-pub` — 0 issues; полный
`fvm flutter test --no-pub --exclude-tags golden` — **2654 passed + 16 skipped**
(до новых тестов).

**Сделано (ADR-044/045).**
- **Лента — свободный просмотр, без FSRS.** `FeedSessionEngine` переписан: нет
  `Scheduler`/`ReviewRepository`/`clock`/`rate`/`undo`/лимитов; очередь
  `buildBrowseQueue` (все, кроме `suspended`, `createdAt` ASC, тай-брек `id`);
  план конструктора — `prebuilt`. `feed_session_screen.dart`: вертикальный
  `PageView`, колесо через `Listener` + `pointerSignalResolver` **внутри
  страницы**, клавиатура `feed_keyboard.dart` (↓/PageDown/→, ↑/PageUp/←,
  Home/End, Space/Enter, Esc), шевроны и кликабельный прогресс; тап раскрывает
  ответ, раскрытие хранится по карточке. Длинный текст не прокручивается в
  странице: «Открыть полностью» (`feed-read-full`) → лист. Карточка —
  отдельный дизайн (`feed_card_view.dart`), 72 % ширины/78 % высоты на
  десктопе, вся полезная область на телефоне. `feed_progress_bar.dart` без
  пульсации. `feedPath` без `?limits=ignore`; лента не показывает диалог
  дневного лимита. Интеграционный тест на реальной drift-БД подтверждает:
  после листания/раскрытия `review_logs` пуст, `due`/`fsrs_json`/`state` не
  изменились.
- **Кнопки оценки.** `review_toolbar.dart` — только `Не знаю / Затрудняюсь /
  Знаю / Легко` (ARB `ratingHard` = «Затрудняюсь»), без цифр и интервалов;
  высота 56–70 (compact тоже 56), кегль 18–22, центр, состояния
  hover/pressed/focused/disabled, иерархия «одна залитая» (primary) + три
  тонировки. `preview` продолжает считаться движком и применяться FSRS;
  клавиши 1–4 работают. UI-хелпер `review_interval_format.dart` и его тест
  удалены (показ интервалов больше не существует); интервалы проверяются
  тестами `Scheduler.previewIntervals`.
- **Поиск колоды.** `decksSearchFocusProvider` + `FocusNode` в
  `_DecksSearchField`; `open()`/`toggle()` показывают поле и просят фокус;
  рамка фокуса видна. Тесты на десктопе и в мобильном `Drawer`: поле в фокусе,
  ввод сразу фильтрует, пустой результат объясняется.
- **Фильтры.** Новый `AppFilterChip`: высота 36 + цель 44, `Row` по центру,
  счётчик отдельным бейджем (`tabularFigures`), `Flexible` + ellipsis, состояния
  selected/unselected/danger/hover/pressed/focus/disabled. ARB:
  `decksFilterAll/New/InProgress/Due` + `decksFilterMenuItem`. Ряд фильтров
  колод переведён на компонент (ключи `decks-filter-*`); Material `FilterChip`
  конструктора остаётся с темой приложения (две строки названия колоды).
- **Палитра.** «Кобальт на графите»: primary `#1E4FD8`/`#7FA5FF`, нейтральные
  поверхности `#F6F7F9…#D8DCE2` и `#0B0E13…#2A3140`, secondary teal, tertiary
  amber; indigo `#3525CD` и голубые фоны убраны. Guard контраста проходит:
  primary/onPrimary 6,63:1, onSurface 16,6:1, onSurfaceVariant 7,35:1, outline
  4,28:1; тёмная — 7,47/16,04/10,56/7,60.
- **Анимации.** Удалены пульс Stories и авто-продвижение 3/5/8 с; переход
  ленты 240 мс, переворот 300 мс, панель 220 мс, чипы 120–160 мс; reduced
  motion → `jumpToPage`/`Duration.zero`. Постоянных анимаций нет.
- **Тексты.** Подсказка на обороте классики — «1–4 — оценка · ← — отменить»
  (раньше обещала «Пробел — показать ответ» уже после ответа); описание ленты
  в листе режимов — «Свободный просмотр: вертикальная лента без оценки и
  влияния на расписание».
- **Визуальная приёмка.** `journal/ui-ux-redesign/tools/render_v3_test.dart`:
  25 production-кадров (2K light/dark, FullHD, 390×844, 360×800, 768×1024, 260×562);
  `tools/live_check.ps1` — живой Release (старт без ошибок, колоды, лист
  режимов). По кадрам исправлено: ширина карточки ленты (72 %), высота (78 %
  рабочего поля), шевроны в жёлобе; мобильная классика 2×2; на 360 px поиск перестал сжиматься до «ктр» (сортировка/вид — в overflow-меню при <420 px).
- **Документация.** `journal/ui-ux-redesign/{audit,report}.md`,
  `docs/decisions/ADR-044-feed-browse-mode.md`, `ADR-045-design-system-v3.md`,
  обновлён `AGENTS.md` (разделы ленты и дизайн-системы).

**Гейты.** `fvm flutter analyze --no-pub` — 0 issues;
`fvm dart format --set-exit-if-changed lib test integration_test tool` — 0
changed; `fvm flutter test --no-pub --exclude-tags golden` —
**2660 passed + 16 skipped**; покрытие — **90,9 % рукописного кода (22 360/24 607)**, всего 83,6 % (24 119/28 860);
`fvm flutter build windows --release --no-pub` — `cardflow.exe` (76,4 с; финальная после правки — 81,2 с);
живой Release — старт без ошибок (только строка Impeller в stderr).
Независимый reviewer в сессии недоступен (L35): ревью Lead по чек-листу на
снимке рабочего дерева.

**Ограничения.** Stitch/Mobbin/Figma Make/Uizard недоступны из агента (нет
сессии/UI; см. audit §3.4); Android/iOS-девайса нет (L2); screen reader — только
семантика widget-тестов (L46); `SessionCard` содержит неиспользуемую
свайп-механику (включается только `enableSwipe`, экраны его не передают);
живой кадр ленты не снят из-за сжатия окна на рабочем столе (лента проверена
production-рендерами и widget-тестами). Push не выполнялся.

## Ветка работ «Генерация v3» — срез 0: аудит и контракт (2026-11-27)

**Старт.** `HEAD = 9f1693b` (`docs(journal): оба CI-прогона итерации зелёные`);
рабочее дерево содержало незакоммиченные прежние журналы/аудиты/`TASK.txt`/
`PROGRESS*.md`. Код `lib/` в этом срезе **не менялся** — по заданию TASK.txt;
`flutter analyze`/`test` поэтому не запускались.

**Задача.** Протокол прогона `TASK.txt` → «СРЕЗ 0. Аудит и контракт архитектуры
генерации v3»: подтвердить/опровергнуть 7 гипотез по коду, написать контракт
этапов, инварианты, ADR с альтернативами, BACKLOG из 9 срезов и новую ветку
работ в журнале.

**Сделано.**
- `docs/generation/AUDIT.md` — 7 гипотез с вердиктами и ссылками
  `файл:метод:строка`: подтверждены (б) нет этапа понимания, (в) компенсация
  наслоениями, (д) структурная валидация без offsets, (ж) смешение
  ответственностей; опровергнуты по букве и подтверждены по следствиям (а) цель
  и бюджет запроса, (г) дедуп по хешу, (е) бухгалтерия. Ни одна не ложна:
  аудит описывает **недостающие этапы**, а не сломанный код.
- `docs/generation/ARCH.md` (≈970 слов, ≤2 страниц) — 9 этапов
  Ingestion → Understanding → Allocation → Generation → Validation → Dedup →
  Replenish → Persistence → Completion: вход/выход/владелец/тесты; поток
  данных (`MaterialUnit` с offsets → `KnowledgeMap` → `OrderBudget` →
  `RequestLedger` → `CardCandidate` → вердикт дубля → долг → журнал → вердикт
  завершения) и 5 инвариантов.
- `docs/decisions/ADR-050-generation-v3-knowledge-map.md` — целевая архитектура,
  4 альтернативы с причиной отказа (минимальный фикс бюджета; всё в одном
  проходе без карты знаний; локальная модель; «оставить как есть») и последствия.
- `docs/generation/BACKLOG.md` — 9 срезов S1–S9 с зависимостями, write-scope,
  запретами и **ровно одной** командой проверки DoD на срез
  (`.fvm\versions\3.47.9\bin\flutter.bat test --no-pub <файл>`).
- `journal/QUESTIONS.md` — Q1: списка «9 срезов» в TASK.txt нет; принято
  консервативное толкование «срез = этап ARCH».

**Ключевые факты аудита (для следующих срезов).**
`Σ planned == requested` уже выполняется планом (ADR-043), но исполнение не
добирает до цели: добор — одна партия, ≤4 раундов, только в первом прогоне
(`generation_pipeline.dart:2075`, `:1114-1146`, `:1121`), а `retryFailed`
повторяет только упавшие партии (`:610-613`). Цитата проверяется `contains` по
тексту партии (`card_content_validator.dart:232-236`), `section_id` — свободная
строка модели (`:252-257`). Почти-дубль удаляется (`:1946`), только по `front` и
только внутри запуска. В `generation_jobs` — только агрегаты
(`tables.dart:249-255`); в «авто»-режиме возможен `done` без цели (`:1176`).

**Следующее.** S1 (BACKLOG): `MaterialUnit` с offsets +
`test/unit/domain/generation/material_unit_test.dart`. Старый путь нарезки не
трогать.




## Ветка работ «Redesign-02: финализация главной страницы» (2026-12-03)

**Старт.** `HEAD` без изменений; в `lib/`, `test/`, `pubspec.yaml` правок нет
(`git status --short -- lib test pubspec.yaml` → 0 строк). Этап — только визуальное проектирование.

**Задача.** Довести выбранную концепцию **B «Deck First»** до эталона для реализации: типографика,
контраст AA, перенос мятных приёмов из C, состояния (1 колода / 5 колод / пусто), адаптивность
360/390/430, финальная спецификация.

### Сделано

1. **Подготовка.** Прочитаны `AGENTS.md`, `SPEC.md`, `journal/STATE.md`, документы REDESIGN-01
   (`VARIANT_A/B/C.md`, `DESIGN_REVIEW.md`). Изучен экран `lib/ui/decks/decks_screen.dart`,
   `deck_card_tile.dart`, `decks_ui_providers.dart`, `deck_actions.dart`, `app_shell.dart`,
   `app_top_header.dart`, строки ARB.
2. **Уточнено поведение переключателя «Сетка / Список»** — он реально существует:
   `DecksViewMode { grid, list }` (UI-состояние, не персистится), по умолчанию `grid`;
   `deckGridColumns(<600) = 1`, поэтому на телефоне сетка — плитка, список — компактная строка.
   Решение: на макете переключатель **не занимает экран**, переносится в меню «⋯» (сортировка,
   вид, импорт).
3. **Полный перечень действий установлен:** бургер → Drawer; «+» → новая карточка; «Новая колода»;
   импорт ZIP; поиск; фильтр (4 значения); сортировка (4 значения); вид (2); карточка: тап →
   колода, «Учить» → лист режимов, «⋯» → переименовать/экспорт/архив/удалить, свайп влево →
   архив с undo; пустое состояние: создать/сгенерировать/импорт + плашка «ИИ не настроен».
4. **Контраст-аудит.** Посчитаны WCAG-отношения для палитры. Найдены провалы в B:
   `#858B98` на фоне 3,19 : 1 (12 px), `#0F8A6B` на белом 4,31 : 1, мятная полоса `#A8E6CD` на
   треке `#ECEBE6` 1,18 : 1 (невидима). Подобраны замены: вторичный `#646B78` (5,00), мятный
   текст `#0C7057` (6,05), полоса `#0F8A6B` (3,61 : 1 к треку).
5. **Финальный экран Stitch** создан как отдельная версия B через `generate_variants` (REFINE) —
   оригинальный B не изменялся: `aad0b34e0f424a8eb39a2153a0c96091` («Мои колоды — Deck First»).
   Правки: кегли подписей 9 → 11 px, вторичный `#646B78`, монограмма `#0C7057` на `#E7F7F0`,
   мятная полоса прогресса, иконка импорта убрана из строки поиска.
6. **Состояние «5 колод»** (`bdaa84f5228d4f7aa1c46c6c7747d8d5`, высота 3332 px): История России
   120/80/40, Органическая химия 20/0/20, Квантовая механика 48/20/28, Электротехника 32/4/28,
   Английские идиомы 64/64/0; агрегаты 284 / 61 / 168; чипы 5/4/4/4. Проверены плотность,
   повторяемость карточек, читаемость счётчиков, прокрутка.
7. **Пустое состояние** (`7ffb67af82d145059c02586a6b55b154`): круг `#E7F7F0` с иконкой,
   «Пока нет колод», текст из ARB, «Сгенерировать карточки», «Импорт», плашка «ИИ не настроен» +
   «Настроить ИИ». Заголовок взят без бренда — по требованию «не использовать CardFlow как
   пользовательское название».
8. **Адаптивность.** Stitch рендерит только 390 × 844. Собран стенд `adaptive_harness.html` из
   тех же классов/значений, что в HTML-экспорте, и отрендерен headless Chrome через CDP с
   эмуляцией вьюпорта: 360 × 800, 390 × 844, 430 × 932 — `scrollWidth == innerWidth` на всех
   трёх (горизонтального переполнения нет). Проверены перенос чипов, длинное название
   (2 строки + «…»), кнопка «Учить», нижние отступы.
9. **Документы.** `Redesign/screens/decks/FINAL_DESIGN.md` (15 разделов + скриншоты),
   обновлён `DESIGN_REVIEW.md` (раздел 9), обновлён этот файл.

### Артефакты REDESIGN-02

| Что | Файл / ID |
|---|---|
| Финал (1 колода) | `final_1deck_390x844_2x.png`, экран `aad0b34e0f424a8eb39a2153a0c96091` |
| 5 колод | `final_5decks_390x844_2x.png`, экран `bdaa84f5228d4f7aa1c46c6c7747d8d5` |
| Пусто | `final_empty_390x844_2x.png`, экран `7ffb67af82d145059c02586a6b55b154` |
| Адаптив | `adaptive_360x800.png`, `adaptive_390x844.png`, `adaptive_430x932.png` + `adaptive_harness.html` |
| Спецификация | `FINAL_DESIGN.md` |
| Аудит и сравнение | `DESIGN_REVIEW.md` (§9) |

### Ограничения

1. Название экрана в Stitch — «Мои колоды — Deck First»: MCP не имеет операции переименования.
   Требуемое имя эталона «CardFlow — Deck First Final» закреплено в `FINAL_DESIGN.md`.
2. Адаптив 360/430 — рендер стенда, а не Stitch; HTML-экспорт MCP отдаёт только внутри ответа
   инструмента (файлом не отдаёт), поэтому стенд собран из тех же классов.
3. Не проверены: системное увеличение шрифта (130–150 %), тёмная тема, планшет/десктоп.
4. Manrope — новая зависимость шрифта, потребует записи в `docs/dependencies.md` при реализации.

### Следующее действие

Утверждение эталона владельцем → отдельный срез реализации: токены (`surface #F8F7F2`,
`textSecondary #646B78`, `mintText #0C7057`, `mintFill #0F8A6B`, `track #ECEBE6`), шрифт Manrope,
меню «⋯» (сортировка/вид/импорт), затем вёрстка экрана и golden-тесты 360/390/430.
Flutter-код в этой итерации не менялся.

---

## REDESIGN-04 — реализация главной страницы «Мои колоды» (2026-12-03)

**Статус.** Реализовано. Утверждённый макет Deck First перенесён во Flutter; решения Q1–Q7
внесены в `Redesign/implementation/DECKS_IMPLEMENTATION_PLAN.md` до начала кода.
Другие экраны, домен, данные, API, БД, FSRS, генерация, импорт и маршруты не менялись.

### Сделано

1. **Токены и типографика (этап A).** Локальная палитра главной `AppColors.deck*`
   (light+dark, глобальные `lightSurface`/`lightPrimary` не тронуты — Q1); локальные
   семантические токены `AppTypography.deck*` (Manrope 700 для H1/имени/цифр, Inter для
   текста; caps-подписи 12 px — Q5/Q7; при дислексии оба семейства переключаются на
   OpenDyslexic). Manrope добавлен ассетом (`assets/fonts/Manrope-Variable.ttf`,
   OFL-лицензия) в `pubspec.yaml` и `docs/dependencies.md`. Guard-тест
   `test/guards/decks_contrast_test.dart` фиксирует значения и контраст.
2. **Шапка и метрики (B).** H1 24/30 + подзаголовок + «Новая колода» в одной строке;
   на пустой базе кнопка шапки скрыта (Q3). Все четыре KPI сохранены: на телефоне сетка
   2 × 2 (иначе подписи рвутся посреди слова), на широком — одна строка. App Bar получил
   опцию рамки/фона (Q4): на главной без рамки и на тёплом полотне, остальные экраны без
   изменений.
3. **Поиск и фильтры (C).** Поле поиска видно всегда; фильтр — внутри поля; мёртвый
   `decksSearchVisibleProvider` удалён после проверки всех ссылок, фокус сохранён через
   `decksSearchFocusProvider` (Q6). Сортировка, «сетка/список» и импорт ZIP — в новом
   нижнем листе «⋯» (`decks_actions_sheet.dart`, `showAppSheet`), сортировка также в один
   тап из строки «По срочности». Чипы — 34 px, тинт/акцент, белый бейдж 12 px.
4. **Карточка и список (D).** Новый `DeckShowcaseCard`: мятная монограмма 48/14, имя 19/24
   (2 строки), «Обновлена сегодня», три счётчика (due акцентом), «Изучено N из M» + процент,
   мятная полоса 6 px, «Учить» (filled, лист режимов) / «Просмотр» (outlined, экран колоды)
   по Q2, «⋯» и свайп-архив с undo. При кегле ≥ 130 % счётчики вертикальные, «⋯» — в строке
   прогресса, имя получает всю ширину. Общая `AppDeckCardTile` (архив) не изменена, кроме
   опционального `mint` у `AppDeckMonogram`; строка списка — компактная, в палитре.
5. **Пустое состояние (E).** Круг 72 (`layers_outlined`), заголовок `decksEmptyTitle`,
   сообщение, «Создать колоду» (primary, Q3), «Сгенерировать карточки», «Импорт»,
   плашка ИИ с «Настроить ИИ».
6. **Адаптивность и проверки (F).** Матрица 360 × 800 / 390 × 844 / 430 × 932, 130 % и
   150 %, длинное имя, большие числа, 6 колод, десктоп-смоук; 19 реальных PNG в
   `Redesign/implementation/screenshots/`, сравнение с эталоном — в
   `Redesign/implementation/IMPLEMENTATION_REPORT.md`.

### Изменённые файлы

`lib/ui/decks/decks_screen.dart` (переписан), новые `deck_showcase_card.dart`,
`decks_actions_sheet.dart`; `lib/ui/components/app_filter_chip.dart`, `app_layout.dart`;
`lib/ui/shell/app_top_header.dart`, `app_shell.dart`; `lib/ui/state/decks_ui_providers.dart`;
`lib/ui/theme/app_tokens.dart`, `app_typography.dart`, `app_theme.dart`;
`lib/ui/format/app_dates.dart`; `lib/ui/decks/deck_card_tile.dart`; `lib/l10n/app_ru.arb`
(+11 строк) и сгенерированные l10n; `pubspec.yaml`; `docs/dependencies.md`;
`docs/decisions/ADR-077-decks-redesign.md`; шрифт и OFL. Тесты: 5 обновлены
(`decks_screen_test`, `decks_audit_test`, `decks_mobile_empty_state_test`,
`create_deck_dialog_test`, `import_export_test`, `app_filter_chip_test`) и 4 новых
(`decks_redesign_test`, `decks_adaptive_test`, `decks_actions_sheet_test`,
`decks_contrast_test`); скриншот-харнесс `tool/screenshots/decks_redesign_test.dart`.

### Проверки

`fvm flutter test --no-pub --exclude-tags golden,live` — **3724 passed + 1 skipped**;
`fvm flutter analyze --no-pub` — **No issues found!**; `fvm dart format` — **0 changed**;
`fvm flutter build windows --debug` — **cardflow.exe собран**. Покрытие — **90,6 %**
(31 953/35 263), порог 80 % пройден (полный coverage-прогон повторён с `--timeout=180s`
из-за таймаута drift-изолята под инструментацией; изменения кода к нему отношения не имеют).

### Ограничения

1. Тёмная тема макетом не проектировалась: производные токены проверены контрастом и
   скриншотом, дизайн-приёмка — по светлой теме.
2. При 130–150 % счётчики карточки становятся вертикальными, меню «⋯» переезжает в строку
   прогресса — адаптация, которой нет в макете (макет только 100 %).
3. «Просмотр» вместо «Учить» у полностью изученной колоды — решение Q2 (семантика сохранена).
4. Мёртвые строки ARB (`decksOverline`, `decksMetricDecksLabel`, `decksFilterMenuItem`,
   `decksWelcomeTitle`, `decksSearchTooltip`) не удалены в этой итерации — отдельный шаг.
5. Скриншоты — локальные Windows-рендеры (`tool/`, вне CI); в CI golden не добавлены.
6. Десктоп вне задачи: экран работает (3 колонки), но приёмка — по телефонам.

### Следующее действие

Утверждение визуальной приёмки по скриншотам (в первую очередь 390 × 844 и пустое
состояние). После этого — отдельная задача «чистка мёртвых строк ARB» и, при желании
владельца, глобальная унификация палитры/Manrope на другие экраны.

---

## REDESIGN-04.1 — финальная визуальная полировка главной (2026-12-03)

**Статус.** Выполнено. Концепция Deck First, архитектура компонентов и бизнес-логика не
менялись — только представление главной страницы.

### Сделано

1. **Убрано дублирование создания.** Из верхней панели удалено действие «Новая карточка»
   (вместе с выбором колоды и мёртвым `_createCard` в `AppShell`). На главной создание
   предлагает крупная кнопка «Новая колода», на пустой базе — «Создать колоду» в пустом
   состоянии. Боковое меню/Drawer сохранены, другие экраны не затронуты.
2. **Убрано дублирование количества колод.** Подзаголовок «N колод в работе» удалён из
   шапки; количество показывает KPI «Колод», подпись склоняется штатной ICU-плюрализацией
   ARB `decksMetricDecksLabel`: 1 колода / 2–4 колоды / 5+ колод.
3. **Фильтры на телефонах.** При ширине < 600 px и кегле ≤ 115 % четыре чипа — сетка
   2 × 2 (все видны, без одинокого чипа во второй строке); визуальная высота 34,
   зона нажатия 44. При 130–150 % сетка отключается, чипы идут `Wrap` по содержимому —
   без обрезки текста и счётчиков. Проверено на 360/390/430.
4. **Интервал.** От «КОЛОДЫ / По срочности» до первой карточки — 20 px (было ~30).

### Проверки

`fvm flutter test --no-pub --exclude-tags golden,live` — **3735 passed + 1 skipped**;
`fvm flutter analyze --no-pub` — **No issues found!**; `fvm dart format` — 0 changed.
Скриншоты: `Redesign/implementation/screenshots/final-polish/` (14 PNG: 360/390/430,
1/5 колод, пусто, 130/150 %); основной набор 19 PNG перегенерирован на финальном коде.
Функции создания, поиска, фильтрации, сортировки и обучения подтверждены тестами
(`decks_polish_test`, `decks_screen_test`, `decks_actions_sheet_test`, `shell_test`).

### Ограничения

1. Сетка 2 × 2 только при кегле ≤ 115 %; на 130–150 % — естественный перенос без обрезки.
2. В макете в app bar был «+»; по решению задания он убран как дубль кнопки «Новая колода».
3. При кегле ≥ 130 % «Новая колода» в шапке страницы — иконка «+» (тот же CTA).
4. Длинное однословное имя колоды при 150 % на 360 px может переноситься внутри слова —
   ограничение Flutter-переноса.
5. Другие экраны, тёмная тема и десктоп — вне задачи.

### Следующее действие

Визуальная приёмка `final-polish/` (360, 390, 430; 1/5 колод; пусто; 130/150 %).
Далее — отдельная задача «чистка мёртвых строк ARB»; других экранов не касался.

---

## REDESIGN-05 — мобильные фильтры главной (2026-12-03)

**Статус.** Реализован вариант **A «Compact Chips»**. Логика фильтрации, порядок,
счётчики и другие блоки главной не менялись.

### Сделано

1. **Stitch: три концепции** в существующем проекте `5894572234049879537` на базе
   утверждённого экрана Deck First и его дизайн-системы (без новой системы):
   A `fc3ea3bba2a742af96f87dd9275c0cdb`, B `9dc323d84fba45cab6d6953b3027bbb0`,
   C `b745964ee13e489b899c9484525f4f23`. PNG + HTML сохранены в
   `Redesign/implementation/filters/stitch/`.
2. **Реальные Flutter-рендеры всех трёх вариантов** (временный переключатель стиля)
   с пятью колодами: 360/390/430, кегль 130/150 %, активный фильтр «Новые», нулевые
   счётчики — 21 PNG в `filters/flutter_compare/`. Варианты B/C и переключатель после
   выбора удалены.
3. **Сравнение по 10 критериям** (визуал, компактность, читаемость, одна рука,
   Friendly Premium, сочетание с карточками, 360/390/430, 130–150 %):
   A — 8,5; B — 7,6; C — 7,3. Причина выбора A: все четыре фильтра видны без прокрутки
   и обрезки, активное состояние однозначно, язык совпадает с карточками; B на 360
   даёт одинокий перенос и сливает счётчики с названиями, C скрывает четвёртый фильтр
   за краем. Подробно — `Redesign/implementation/filters/README.md`.
4. **Реализация A.** `_DeckFilters` — четыре `AppFilterChip` в `Wrap` по содержимому;
   `AppFilterChip` не менялся (высота 34, зона 44, Inter 13/18, белый бейдж,
   активный `#315DEB`, неактивный `#F1F4FE`). При 130–150 % — естественный перенос
   без обрезки.
5. **Скриншоты «до/после»** — `filters/before/` (сетка 2 × 2) и
   `screenshots/final-filters/` (A: 360/390/430, 130/150 %, активный/нулевые).
6. **Тесты.** Новый `test/widget/decks/decks_filters_test.dart` (порядок, счётчики
   5/4/4/3, активное состояние и переключение, зона 44 при высоте 34, отсутствие
   сдвигов, нулевые счётчики, нет переполнения на 360/390/430 и 130/150 %);
   `decks_polish_test.dart` обновлён под компактные чипы.

### Проверки

`fvm flutter test --no-pub --exclude-tags golden,live` — **3747 passed + 1 skipped**;
`fvm flutter analyze --no-pub` — **No issues found!**; `fvm dart format` — 0 changed.
Сохранено: Stitch 3 PNG + HTML, сравнение 21 PNG, финал 11 PNG, «до» 4 PNG.

### Ограничения

1. На телефонах вариант A даёт перенос 3 + 1 (как Stitch A): четвёртый чип отдельной
   строкой, но компактный и не растянутый — свойство выбранной концепции.
2. Stitch-макеты сделаны из экрана до REDESIGN-04.1 и использовались только как
   эталон фильтров.
3. Семантика счётчиков не менялась: «в процессе» на карточке = `total − new`,
   в фильтре — `inProgressCards`; нулевой пример показан на пустых колодах.
4. Другие экраны, тёмная тема и десктоп — вне задачи.

### Следующее действие

Визуальная приёмка `screenshots/final-filters/`; при желании — вынести выбор компонента
фильтров в дизайн-систему для будущих экранов (отдельная задача).

---

## REDESIGN-09 — режим «Лента»: аудит, три концепции, выбор C+ (2026-12-03)

**Статус.** Дизайн-этап завершён; Flutter-код (`lib/`, `test/`, `pubspec.yaml`)
**не изменялся**; реализация не начата. Ветка/коммиты не создавались.

### Сделано

1. **Аудит по фактическому коду.** Изучены `FeedSessionScreen` (PageView,
   колесо, клавиатура, рейка, конец), `FeedCardView` (переворот, изображения,
   длинный текст, лист), `FeedProgressBar`, `FeedSessionEngine`, `feed_keyboard`,
   `SessionMedia`, `CardContentView`/`CardImageView`, токены/типографика, ARB и
   тесты ленты/паритета/интеграции.
2. **26 реальных Flutter-рендеров** (audit-only `tool/screenshots/feed_audit_test.dart`):
   360/390/430/1280, вопрос/ответ/фото/ответ с фото/длинный текст/формула/
   cloze/первая/следующая/после свайпов/конец/загрузка/ошибка/пусто/130–150 %/
   середина переворота. Папка — `Redesign/screens/feed/current/`.
3. **Подтверждены проблемы:** (1) композиция почти как классика — фон `#F6F7F9`,
   Inter 28, синий прогресс, белая карточка с full-width кнопкой; (2) фото в
   ленте 171×234 против 281×385 в B+ (≈37 % площади) — feed-бюджет 42 % vs
   классический 400 px, а паритет-тест сравнивает с legacy `ReviewCardView`;
   (3) исчезновение карточки на HEAD не воспроизводится (24/24 теста + audit-
   проба), причина историческая — вложенный скролл, закрыто ADR-044/TASK 04;
   (4) переворот: тень исчезает, сторона/фото строятся на середине, фото
   «доезжает» и текст прыгает (скриншот до/после); (5) тап/свайп работают,
   но тап по изображению открывает зум вместо ответа, кнопка дублирует тап,
   подсказки свайпа нет на вопросе.
4. **Три концепции в Stitch** (`projects/5894572234049879537`, Friendly Premium):
   A Immersive Feed, B Smart Feed, C Visual Feed — по 8 состояний, локальные
   точные макеты 390×844 @2x (HTML + PNG) и 24 экрана в Stitch. ID — в
   `Redesign/screens/feed/DESIGN_REVIEW.md` §5.
5. **Сравнение по 10 критериям:** A 8,68; B 8,58; C **8,94**. Выбрана **C+ /
   Visual Feed** с точечными переносами B (подсказки/читаемость) и A (размер
   фото); без тёмной сцены A. Обоснование — `DESIGN_REVIEW.md` §6–7.
6. **План реализации** — `Redesign/screens/feed/FEED_IMPLEMENTATION_PLAN.md`:
   новые `lib/ui/review/feed/*`, правки оркестратора, feed-слот изображения,
   переворот с предзагрузкой, разделение тапа/свайпа, лист длинного текста,
   тестовая матрица, риски, Q1–Q6.

### Артефакты

| Что | Где |
|---|---|
| Аудит (26 PNG) | `Redesign/screens/feed/current/` |
| 3 концепции × 8 состояний (PNG/HTML) | `Redesign/screens/feed/stitch/` |
| Contact sheet | `Redesign/screens/feed/stitch/contact_sheet.png` |
| Аудит/сравнение | `Redesign/screens/feed/DESIGN_REVIEW.md` |
| План | `Redesign/screens/feed/FEED_IMPLEMENTATION_PLAN.md` |
| Обзор | `Redesign/screens/feed/README.md` |
| Audit-харнесс | `tool/screenshots/feed_audit_test.dart` |
| Замер классики | `tool/screenshots/classic_geometry_probe_test.dart` |

### Проверки

`fvm flutter test --no-pub test/widget/review/feed_session_screen_test.dart ...`
— 24 passed; audit-харнесс — 29/29 (26 PNG); классика-замер — 1/1. `analyze`/полный
`flutter test` не запускались: Flutter-код не менялся.

### Ограничения

1. Stitch-макеты только 390×844; 360/430/130–150 % проверяются Flutter-рендерами
   на этапе реализации.
2. Водяной «?»/индекс/рейка C на 130–150 % и 360 требуют адаптации (план §4.1).
3. Тап по изображению — открытый вопрос Q1 (сейчас зум конфликтует с тапом).
4. Stitch-сервер периодически обрывал большие ответы; 24 экрана собраны
   поштучно, точные PNG загружены; для нескольких крупных экранов HTML остаётся локальным (screenshot-only, исходник — stitch/html/).
5. Тёмная тема не проектировалась; Classic/FSRS/БД/генерация не затрагивались.

### Следующее действие

Утвердить C+ и решения Q1–Q6; затем ADR-078 и TDD-реализация. **Flutter-код не
менять до утверждения.**

## REDESIGN-17 · Wave 3 · Test (CF-17) — 2026-12-04

**Сделано:** режим «Тест» переведён на общий Study-каркас; Practice и
Classic не менялись.

- Новые компоненты: `lib/ui/review/study_frame/{study_frame_metrics,
  study_scene,study_action_dock,study_feedback_panel}.dart`.
- `StudyQuestionCard` — аддитивный `studyFrame` (default `false`), Test
  передаёт `true`; Typing/VF визуально не изменились.
- Test: `ClassicStudyAppBar` (позиция/сегменты, без FSRS-чипа), `StudyScene`
  с верхней привязкой (16/12 px), одна `StudyFeedbackPanel`, нижний
  `StudyActionDock` с «Далее»; механика/клавиши/FSRS/undo/scoring сохранены.
- Новые токены: `AppTypography.studyTaskQuestion` (Manrope 700 27/37),
  `studyTaskBody` (Inter 400 17/26). ARB не менялся.

**Проверки:** RED 5 passed / 20 failed (Test, assertion-level) + compile RED
компонентов; GREEN 46 новых, Study 92, review 209, полный прогон
3928 passed + 1 skipped, `analyze` 0, `format` 0, Classic parity SHA-256
без изменений. PNG: `screenshots/test/*` (49), «до/после» —
`contact_sheet_test_before_after.png`.

**Статус CF-17:** Test — fixed; Typing/Match/TrueFalse — pending (CF-17
в целом partial). Следующий шаг — Typing только по отдельной команде.

Отчёт: `Redesign/audit/fixes/wave3/TEST_IMPLEMENTATION_REPORT.md`.




## REDESIGN-17 · Wave 3 · Typing (CF-17) — 2026-12-04

**Сделано:** режим «Ввод ответа» переведён на общий Study-каркас; Match и
True/False не трогались, Practice/Classic без регрессий, `StudyResultsView`
не переделывался (этап 7). Механика режима не менялась.

- Новый компонент: `lib/ui/study/typing_answer_comparison.dart`
  (`TypingAnswerComparison`: «Ваш ответ» / «Правильный ответ»;
  `AnswerDiffView` перенесён сюда с тем же API, diff — только на строке
  пользователя).
- Typing: `ClassicStudyAppBar` (позиция/сегменты/undo/why/close, без FSRS-чипа),
  `StudyScene` + `StudyQuestionCard(studyFrame: true)`, поле «Ваш ответ»
  (readOnly после проверки, без hint/курсора), `StudyFeedbackPanel`
  (correct/almost/wrong), `StudyActionDock` («Проверить»/«Показать ответ» →
  «Далее»/«Я был прав»), Enter после проверки через `Focus` экрана.
- ARB: +`typingYourAnswer`, +`typingAnswerNotGiven`, −`typingRightAnswer`
  (подпись и значение — отдельные строки; подпись общая
  `studyCorrectAnswerLabel`, как в «Тесте»). `gen-l10n` прогнан.
- Ключи `typing-*` и публичные контракты сохранены; общие компоненты Study
  использованы без изменений.

**Проверки:** baseline 3928 + 1 skipped (до работы); RED 6 passed / 33 failed
(Typing, assertion-level) + compile RED компонента; GREEN 44 новых, Study 136,
card_text 12, review 209, полный прогон 3972 passed + 1 skipped, `analyze` 0,
`format` 0, audit-рендеры без исключений. PNG: `screenshots/typing/*` (57),
«до/после» — `contact_sheet_typing_before_after.png`, галерея —
`contact_sheet_typing_states.png`.

**Статус CF-17:** Test — fixed (принят), Typing — fixed (ждёт приёмки
владельца); Match/TrueFalse — pending (CF-17 в целом partial). Следующий шаг —
Match только по отдельной команде; CF-07/CF-19/CF-20/CF-22 не начинались.

Отчёт: `Redesign/audit/fixes/wave3/TYPING_IMPLEMENTATION_REPORT.md`.


## REDESIGN-17 · Wave 3 · Match (CF-17) — 2026-12-04

**Сделано:** режим «Подбор пар» переведён на общий Study-каркас; Test/Typing/
Practice/Classic без регрессий, True/False не начинался, `StudyResultsView`
не переделывался. Механика, правила пар, seed-перемешивание, ходы, лучшее
время и scoring не менялись.

- Новый `lib/ui/study/match_grid.dart` (`MatchGridMetrics`): 2 колонки на
  360/390/430 (включая 360 × 150 %), 4 на 800×600, 5 на 1280×800; плитка
  128–170 px; отступы 12/6/4; `fitFontSize` — кегль, при котором самое
  длинное слово («Определение») не рвётся, `TextScaler` не клампится.
- `match_screen.dart`: `ClassicStudyAppBar` (заголовок + выход, без
  счётчика/прогресса/undo), `StudyScene(scrollable: false)`, компактная
  статистика на токенах, `GridView` с `ScrollController` и post-frame clamp,
  mint-выбор/error-несовпадение, `Semantics(selected)`, панель завершения
  `SessionCompletionTheme` + `StudyActionDock` («Ещё раз»/«Готово»),
  `PopScope`. `_ticker`/`_mismatchTimer` отменяются в `dispose`/`_restart`/
  завершении/выходе; `_stopwatch.stop()` в тех же точках. Тестовый шов
  `MatchScreen.stopwatch` (default — системный).
- ARB: +`matchDurationSeconds`, +`matchDurationMinutes`, +`matchTimeLabel`;
  `_formatValue` больше не собирает кириллические литералы; `gen-l10n`.
- Все ключи `match-*` сохранены; добавлены `match-stats`,
  `match-tile-face-*`, `match-grid`, `match-completed-time`.

**Проверки:** baseline 3972 + 1 skipped; RED 13 passed / 18 failed
(assertion-level); GREEN 42 новых (32 widget + 10 unit), legacy Match/Study
45, Study+Review+CardText 435, полный прогон **4014 + 1 skipped**, `analyze`
0, `format` 0; Classic parity — ниже шапки **0** изменённых пикселей
(`evidence/classic-parity.txt`); audit 35/35 групп, 0 `SHOOT EXCEPTION`,
47 PNG Match, manifest 242; contact sheets
`contact_sheet_match_states.png` / `contact_sheet_match_before_after.png`.

**Статус CF-17:** Test — fixed (принят), Typing — fixed (принят), Match —
fixed (ждёт визуальной приёмки); True/False — pending (CF-17 в целом
partial 3/4). CF-07/CF-19/CF-20/CF-22 не начинались.

Отчёт: `Redesign/audit/fixes/wave3/MATCH_IMPLEMENTATION_REPORT.md`.


## REDESIGN-17 · Wave 3 · True/False (CF-17) — 2026-12-04

**Сделано:** последний Study-режим переведён на общий каркас; Test/Typing/
Match/Practice/Classic без регрессий, `StudyResultsView` не переделывался.
Механика True/False, scoring, FSRS/практика, undo, свайп и завершение не
менялись.

- `true_false_screen.dart`: `ClassicStudyAppBar` (позиция `1 / 6`, сегменты,
  undo/why/close), `StudyScene` с top-anchor, `StudyQuestionCard`,
  утверждение на canvas с divider, `StudyActionDock` с «Далее»,
  `StudyFeedbackPanel` с `liveRegion`. Шапка скрыта на итогах/пустом.
- Собственные кнопки «Верно/Неверно»: row/column по реальной доступной
  ширине (`TextPainter`) и системному кеглю ≥ 130 %, подписи одной строкой,
  высота ≥ 56, нейтральное/выбранное/правильное/неправильное состояния,
  `Semantics(selected)`, после ответа кнопки остаются disabled и показывают
  выбор + правильный вариант.
- ARB `trueFalseWrong`: «Ошибка» → **«Неверно»**; `gen-l10n`. Ключи `tf-*`
  сохранены; добавлены `tf-true-face`/`tf-false-face`,
  `tf-feedback-panel`.
- Новый `true_false_mode_redesign_test.dart` — 34 теста. RED 7/27
  (assertion-level, финальный контракт на старом экране; первый прогон —
  5/29 до уточнения helper-ов), GREEN 34; существующие True/False/Study —
  44/44.
- Полный прогон **4048 passed + 1 skipped**, `analyze` 0, формат 0;
  Classic parity ниже шапки — **0** изменённых пикселей
  (`evidence/true-false-classic-parity.txt`).
- 63 новых PNG True/False (7 состояний × 9 размеров), контактные листы
  `contact_sheet_true_false_states.png`, `..._scale.png`,
  `..._before_after.png`; manifest 305 строк, True/False — 85.

**Статус CF-17:** Test/Typing/Match/True/False — fixed, CF-17 **4/4**;
True/False ждёт визуальной приёмки владельца. `StudyResultsView` (RS-01/
RS-02) — отдельный этап; заголовок итогов пока общий «Тест завершён».
CF-07/CF-19/CF-20/CF-22 не начинались.

Отчёт: `Redesign/audit/fixes/wave3/TRUE_FALSE_IMPLEMENTATION_REPORT.md`.

## REDESIGN-17 · Wave 3 · CF-19 — навигационная рейка 640–1024 (2026-12-04)

**Сделано:** рейка получила раскрываемые подписи; Practice/Study/Classic и
маршруты не менялись.

- pp_sidebar.dart: AppNavRail — StatefulWidget; свёрнутая 72 px
  (прежние иконки + Tooltip), раскрытая 208 px (до 264 с адаптивным
  множителем) с постоянными подписями всех семи пунктов; явная кнопка
  shell-rail-toggle (chevron) с ARB-подсказками
  shellExpandNavTooltip/shellCollapseNavTooltip; по умолчанию свёрнута
  (главная на 800×600 не меняется, Q7).
- Доступность: Semantics(container, button, selected, label), явные
  FocusNode у кнопки и пунктов → Enter/Space; мышь и касание — InkWell.
  Tooltip остаётся дополнением, а не единственным способом.
- Раскрытие не перекрывает контент: рейка — часть Row, контент занимает
  остаток ширины; 640–1023 — рейка, ≥1024 — прежняя панель, <640 — Drawer.
- pp_tokens.dart: AppSizes.navRailExpandedWidth = 208,
  
avRailExpandedMaxWidth = 264. ARB +2, gen-l10n.
- Тест 	est/widget/navigation/rail_labels_test.dart (18): компактное
  состояние 640/800/1000, семь подписей, сворачивание, touch/mouse/keyboard,
  независимость от hover, семантика, маршруты всех пунктов, отсутствие
  перекрытия, 640/800/1024/1280, 100/130/150 %.

**Проверки:** baseline 4048 + 1 skipped; RED 15 failed / 3 passed
(assertion-level); GREEN 18/18; старые navigation/shell 45/45; полный прогон
**4074 + 1 skipped**, nalyze 0, ormat 0; Classic parity — SHA-256
рендеров совпал (0 изменённых пикселей). Аудит: 13 PNG «после» + 13 «до»,
contact sheets contact_sheet_cf19_rail.png / contact_sheet_cf19_scale.png.

Отчёт: `Redesign/audit/fixes/wave3/CF19_IMPLEMENTATION_REPORT.md`.


## REDESIGN-17 · Wave 3 · CF-20 — предпросмотр без нулевых блоков (2026-12-04)

**Сделано:** presentation-only правка экрана предпросмотра; модель карточки,
импорт, обработка источников, сохранение изображений и пайплайн генерации не
менялись.

- generation_preview_screen.dart: пустая сторона больше не рисует «… (0)»
  и «Нет изображений…» — вместо них компактное действие
  generation-preview-question-add-* / -answer-add-* (высота 44, без
  горизонтальных полей — две подписи в одной строке); при пустых обеих
  сторонах — одна строка из двух действий. Секции с реальными картинками,
  «Удалить/Заменить», CardImageView (включая card-image-error) сохранены.
- previewMarks(..., {showNoSource}): «Без источника» — только если у
  прогона были материалы (documents/images/documentImages), Q8;
  при наличии материалов пометка остаётся честной.
- Тест 	est/widget/generation/generation_preview_zero_blocks_test.dart
  (8): prompt-only, источник без картинок, картинки, источник+картинки,
  смешанный предпросмотр, ошибка загрузки не маскируется, реальные пометки
  сохранены, добавление картинки end-to-end. Карточка 390×844 стала ниже на
  38 px (321 → 283, реальные шрифты).

**Проверки:** RED 5 failed / 3 passed (assertion-level); GREEN 8/8; старые
generation/preview 136/136; регрессии Practice/Study 404/404; полный прогон
**4074 + 1 skipped**, nalyze 0, формат 0; Classic parity без изменений;
20 PNG «после» + 20 «до», contact sheets contact_sheet_cf20_states.png /
contact_sheet_cf20_before_after.png.

**Известное ограничение:** SHOOT EXCEPTION [cf20/image_error/360x800_150]
(RenderFlex overflow 20 px) присутствует и в прогоне «до» — прежнее состояние
CardImageView при 150 %, вне scope CF-20.

Отчёт: `Redesign/audit/fixes/wave3/CF20_IMPLEMENTATION_REPORT.md`.

**Статус волны:** CF-16 fixed, CF-17 fixed 4/4, CF-19 fixed, CF-20 fixed;
CF-22 — гейт владельца, CF-07 — ADR/spike. CF-22, CF-07 и
StudyResultsView без отдельной команды не начинались.


## REDESIGN-17 · Wave 3 · CF-22 — верхняя привязка короткого содержимого Classic (2026-12-04)

**Сделано:** короткий текстовый вопрос/ответ «Классики» начинается под
надзаголовком стороны, а не в оптическом центре сцены; сцена 500/640, док,
переворот, анимации, изображения, LaTeX, cloze и Practice не менялись.

- `classic_study_theme.dart`: `shortContentTopInset = 32` (диапазон 24–32 из
  `ISSUES_REGISTER.md` §CF-22, Q6).
- `classic_study_card.dart`: аддитивный `anchorShortContent`; при флаге и
  отсутствии изображений обе стороны идут в `ClassicScrollBody(
  shortContentTopInset: 32)`. Критерий — фактическая высота после раскладки:
  `top = 0` при переполнении, `slack / 2` при запасе < 64 (прежний центр),
  `32` при запасе ≥ 64. Реализация — `RenderShiftedBox` в один проход
  раскладки, без post-frame замера и «прыжка» из центра в верх.
- `classic_study_scene.dart` + `review_session_screen.dart`: флаг включает
  только Classic; Practice использует ту же сцену без флага.
- RED: 12 тестов (`classic_short_question_test.dart`), 7 failed / 5 passed
  assertion-level. GREEN: 12/12, зазор сверху ровно 32.0 px (было 182 px на
  390×844 по реальным рендерам); контракт критерия — 6 тестов
  (`classic_content_anchor_test.dart`): граница 2 × отступ, отсутствие
  скачка, переполнение, центр без флага.
- Пиксельная проверка: 8/8 сценариев, которые не должны меняться (длинный
  вопрос/ответ, изображение, Practice ×3, почти полная область 150 %),
  совпали байт-в-байт «до/после»; 12 коротких изменились намеренно.

**Проверки:** baseline целевых Classic/Practice — 55/55; регрессии
review/cards/study/feed — 512/512; полный прогон **4092 + 1 skipped**
(было 4074, +18 тестов), `analyze` 0, `format` 0 (922 файла); Classic parity —
без регрессий. Аудит: 20 PNG «после» (`wave3/screenshots/cf22/`) + 20 «до»
(`wave3/evidence/cf22/before/`), геометрия
(`evidence/cf22/geometry-before-after.tsv`), parity
(`evidence/cf22/parity-hashes.tsv`), contact sheets
`contact_sheet_cf22_before_after.png` / `contact_sheet_cf22_matrix.png`.

**Известные ограничения:** карточки с изображением/occlusion сохраняют
центрирование (вариант A); почти полная область (запас < 64 px) остаётся
центрированной — условие отсутствия скачка; ширина ≥ 1400 px не входила в
визуальную матрицу (геометрия та же, покрыта тестами 1280 и контрактным).

Отчёт: `Redesign/audit/fixes/wave3/CF22_IMPLEMENTATION_REPORT.md`.

**Статус волны:** CF-16 fixed, CF-17 fixed 4/4, CF-19 fixed, CF-20 fixed,
CF-22 fixed; CF-07 — ADR/spike, `StudyResultsView` — отдельный этап. Оба не
начинались; STOP GATE CF-22 выполнен.

## CF-07 · Technical Spike: NO-GO, переносы отложены (2026-12-05)

**Статус.** CF-07 — **deferred** (отложено — известное ограничение), внедрение
переносов в текущей версии приложения **не выполняется**. Результат
исследования — **NO-GO** для текущей реализации: «U+00AD + собственный
painter» на закреплённом Flutter 3.47.9 и собственные правила переноса **без
словаря/паттернов**. Коммитов и push нет; production-код, `pubspec.yaml`,
тесты приложения, golden-файлы и Flutter SDK не менялись.

1. **Отчёт.** `Redesign/audit/final/CF07_TECHNICAL_SPIKE.md` (585 случаев
   матрицы, 70 golden, 2039 переносов); реестр —
   `Redesign/audit/final/ISSUES_REGISTER.md` §CF-07 (статус `deferred`).
2. **Почему NO-GO.** U+00AD создаёт перенос, но сам дефис не отображается;
   painter не гарантирует дефис — 601 из 2039 переносов (29,5 %) обрезаются
   viewport-ом; собственные правила без словаря — precision 71,7 %, recall
   88,4 %, недопустимые точки у 101 из 153 слов; painter не покрывает
   WidgetSpan-сценарии LaTeX/cloze и убирает действие вложенной ссылки при
   accessibility override; штатный `Hyphens` требует более поздней версии
   Flutter (3.50 недостаточен — дефис выходит за ширину параграфа). Это
   технически подтверждённое ограничение выбранной архитектуры, а не «не
   удалось реализовать».
3. **Решение.** Механизм переноса сейчас **не внедрять**; оставить
   существующее поведение; не ухудшать доступность и корректность текста ради
   визуального дефиса.
4. **Будущее направление (не утверждено, не ТЗ).** Flutter с корректным
   резервом ширины дефиса → штатный `Hyphens.manual` + U+00AD без собственного
   painter → Liang-движок на проверенных словарях/паттернах → юридическая
   проверка лицензии источника переносов → release-производительность и
   визуальная приёмка на реальных устройствах. Материал для будущего ADR.
5. **Условия возврата.** Есть релиз Flutter, где дефис `Hyphens` не выходит за
   ширину параграфа (3.50 недостаточен); выбран лицензионно чистый источник
   переносов; владелец утвердил ADR и отдельную задачу. SDK не обновлялся, ADR
   на обновление не создавался.
6. **Артефакты сохранены.** `tool/cf07_spike/` (18 файлов),
   `Redesign/audit/final/cf07/` (100 файлов: 77 PNG — 71 рендер и 6 контактных
   листов, 4 TSV, логи), `Redesign/audit/final/CF07_TECHNICAL_SPIKE.md`;
   golden, экспериментальные тесты и логи не менялись.
## TEZO — ребрендинг CardFlow → TEZO (2026-12-07, между RM-20 и RM-21)

**Сделано:** активное имя TEZO во всех поддерживаемых платформах: ARB
(`appTitle` + 4 строки), Android label, Windows title/VERSIONINFO,
macOS PRODUCT_NAME/xib/menu, iOS CFBundleDisplayName/Name, Linux title.
Dart package `cardflow` → `tezo` (5467 импортов в 957 файлах), `CardFlowApp`
→ `TezoApp`, Android namespace `ru.example.tezo` (MainActivity перенесён),
Windows `tezo.exe`, Linux binary `tezo`, UA `TEZO/1.0`, `TEZO_LIVE_*`,
CI artifact `tezo-android-release-apk`, архив `meta.app=TEZO` + legacy-приём,
fallback `tezo.zip`. Подробности и таблицы — ADR-083 и отчёт.

**Иконка:** единственный master `branding/tezo_icon_master.png` (побайтовая
копия `Иконка.png`, SHA-256 772784…A906, оригинал не изменён); генератор
`tool/branding/generate_brand_icons.py` → Android 5 legacy + 5 adaptive
foreground + anydpi XML (фон #3E55FC), iOS 15, macOS 7, Windows ICO 7
размеров; `branding/icon_manifest.json`; иконки APK совпали попиксельно,
иконка exe — с ICO.

**Совместимость:** сохранены Android applicationId, iOS/macOS bundle id,
Linux APPLICATION_ID, `cardflow/` + `cardflow.sqlite`, ключи secure storage
`cardflow.api_key.*`, GitHub URL (ADR-083). Windows ProductName изменён →
миграция `lib/data/db/app_data_directory.dart` (copy-only, SHA-256, staging,
идемпотентность, fallback). Реальный первый запуск `tezo.exe` из `C:\Temp`:
заголовок TEZO, `%APPDATA%\ru.example\TEZO` создан, 23 колоды / 674 карточки
/ 479 review_logs / 279 media; старый каталог не изменён; повторный запуск
успешен.

**Проверки:** `fvm flutter test --no-pub --exclude-tags golden,live` →
**4890 passed, 1 skipped, 0 failed**; `fvm flutter analyze --no-pub` → 0;
`dart format` 0; Windows release `tezo.exe` (VERSIONINFO TEZO); Android
release APK 104,4 МБ (`application-label: TEZO`, package
`ru.example.cardflow`, activity `ru.example.tezo.MainActivity`, adaptive
icon). iOS/macOS/Linux не собраны на Windows — L295/L296.

**Git:** HEAD `c00a46b` не менялся; 1280 записей (854 M, 1 D, 425 ??),
0 staged; коммитов/push нет. Отчёт:
`Redesign/session_modes_audit/final/IMPLEMENTATION_TEZO_REBRANDING.md`.

**Следующее действие:** RM-21 — финальный сквозной аудит TEZO; не начат.
## 2026-12-08/09 — Release Candidate: пять проблем (P1–P5)

Сессия оркестратора DSH. Baseline до правок: `fvm flutter test --no-pub
--exclude-tags golden,live` → **4965 passed, 5 skipped, 0 failed** (8:54,
`.dsh-orch2-baseline-test.log`). Незакоммиченное изменение владельца
`lib/ui/decks/decks_screen.dart` (alpha 0.035 → 0.012) сохранено.

**P1 (ADR-089).** Промпт критика `critic-v1` → **`critic-v2`**
(`docs/prompts/critic-v2.txt`, байтовое совпадение проверяется тестом): правило 9
— служебный вопрос = `drop` + `reason="not_educational"` (номер работы, страница,
титульный лист, оформление, преподаватель, баллы, срок, защита, состав отчёта),
правило 11 — дубль внутри порции. Детерминированная стадия `TriviaCardStage` в
`buildStandardAcceptancePipeline` (работает и при `ok` модели, и при заказе < 15);
пакетная стадия `NearDuplicateCardStage` (SimHash, порог 3/64) с индексом на весь
прогон, наполняется восстановленными карточками при resume. `card_trivia` расширен
причинами `defense`/`teacher`/`grading`/`deadline`. Новая причина
`CardReasonCode.nearDuplicate`; `organizationalTrivia` стала блокирующей. Счётчики
`duplicatesRemoved`/`triviaDropped` больше не нули. «50 из 50» при отказах
приёмки — тест `round_loop_quality_gates_test`.

**P2 (ADR-089).** `image_identity.dart` (нормализация URL + SHA-256) и
`image_identity_ledger.dart` (атомарный `reserve`, `release`, `seed`);
`ImageStage` переведён на ledger, отклонённый кандидат адрес больше не занимает,
`image_search_service` сравнивает исключения по нормализованному URL.

**P3.** Шапка Ленты: с `feed-cycle-counter` снят `TextOverflow.ellipsis`, блок
цикла/счётчика в `FittedBox(scaleDown)` + `Flexible`, `SafeArea` внутри шапки.
Тест на 320/360/390/430 × 100/130/150 %.

**P4 (ADR-090).** `generationTechnicalUiProvider` (видно в debug/profile, скрыто в
release): токены, «≈»-оценки ёмкости, предупреждения характеристик модели, план и
«Подробнее», счётчики этапов, пометки «Предупреждение: N»/«Без источника».
Прогресс, действия, реальные ошибки и недобор остались.

**P5 (ADR-088).** `session_seed.dart` (`shuffleForSession`, `SessionSeedSource`,
`RandomSessionSeedSource`/`FixedSessionSeedSource`); `ReviewQueue.build`,
`buildStudyQueue`, `PracticeQueue.build` получили `shuffleSeed` (перемешивание
после фильтрации), движки — `seed`, экраны берут его из
`sessionSeedSourceProvider` один раз в `initState`; Пары и Верно/Неверно больше не
используют фиксированный seed; конструктор сессии перемешивает по умолчанию.

**Изменения поведения для фикстур.** Детерминированные ворота честно отклоняют
повторяющиеся вопросы, поэтому фейки генерации, отдававшие «Вопрос 1/2/3: то же
самое», заменены генератором различающихся вопросов
`test/helpers/distinct_questions.dart` (112 комбинаций, 0 ложных срабатываний).

**Итог сессии (RC):** baseline 4965 → финал **5037 passed, 5 skipped, 0 failed**;
`analyze` 0 issues; `dart format --set-exit-if-changed` 0 changed; guard-тесты 105.
Два прохода независимого QA (5 подагентов, read-only): блокер форматирования,
регрессия retry P2, выравнивание шапки P3, избыточное скрытие P4 и «мёртвый»
фильтр предупреждений плана — **исправлены и покрыты тестами**; ложное
утверждение первого аудита о рассинхроне `gen-ru-v13` опровергнуто baseline-прогоном.
Release APK: `build/app/outputs/flutter-apk/app-release.apk`, 109 348 153 B,
SHA-256 `2F6E3E34D1F8ABA033B75A005A307500034DCB93CCD636580FE32541DA9FE132`
(package `ru.example.cardflow`, label TEZO, 1.0.9/10, targetSdk 36, debug-подпись).
Отчёт: `TEZO_FINAL_QUALITY_AND_RELEASE_REPORT.md` — **READY FOR RELEASE CANDIDATE**
с двумя внешними ограничениями (debug-подпись, нет физического устройства/adb).
Коммитов не делалось.

## 2026-12-09 — Final Quality Pass (P1–P4 + release gate)

**P1 (ADR-091).** Обрезанный счётчик — это полоса фильтров главной
(`DeckFilterStrip`), а не шапка Ленты: REDESIGN-26 прокручивал чипы
горизонтально, и на 320 px чип «Срок наступил» занимал x=347…444 (за экраном),
бейдж «2» — x=458…466. Заменено на `Wrap`; прокрутка/Focus/шеврон удалены.
Regression-тест `decks_filter_visibility_test` (320/360/390/430 × 2 темы ×
100/150 %) падает на старой реализации и проходит на новой. Контрактные тесты
переписаны без ослабления; зазор 4 px у «По срочности».

**P2 (ADR-092).** Причина «чужеродного» градиента в тёмной теме: последняя
остановка градиента была полупрозрачной поверх `Scaffold(transparent)`.
`deckCanvasGradient` даёт три непрозрачные остановки (тинт через alphaBlend),
Scaffold — `canvas`; тёмная пара самостоятельная (синий 10 % на #0B0E13).
Guard `background_palette_test` проверяет непрозрачность и тёмный тинт.

**P3 (ADR-093).** P-путь строил полный `GenerationPlanBuilder.build` и
выбрасывал inventory/planner. Добавлен `buildQuotas` (та же функция квот),
`build()` делегирует; плотность юнита кэшируется. Benchmark 102 531 символ,
12 юнитов: 32,74 → 3,77 мс (холодный кэш) / 0,048 мс (прогретый). Эквивалентность
квот для N=1…200 — тест. LLM-вызовы и токены не менялись.

**P4.** Аудит всех ключевых экранов рендером (реальные шрифты) в обеих темах,
320/390 px; жёстких цветов вне токенов — минимум и только тематические.

**Проверки:** полный прогон **5041 passed, 5 skipped, 0 failed** (7:29),
analyze 0 issues, `dart format --set-exit-if-changed` 0 changed; APK
109 362 308 B, SHA-256 `15A93F4865DE9FB8621F13FD7165E4435CBB088C2930325C337C5B595DF90F86`,
версия 1.0.10+11, release-ключ TEZO; установлен и запущен на эмуляторе API 37,
скриншоты обеих тем. Независимый QA (DSH) — 8 замечаний, все устранены.
Вердикт: **READY FOR RELEASE CANDIDATE**. Коммитов не делалось.
