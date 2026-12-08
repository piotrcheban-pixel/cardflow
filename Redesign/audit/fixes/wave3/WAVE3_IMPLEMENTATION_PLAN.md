# WAVE3_IMPLEMENTATION_PLAN — Practice и Study-режимы

**REDESIGN-17 · Wave 3.** План реализации (утверждён владельцем 2026-12-04;
реализация начата с Practice).
**HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`, `main`.
**Дата:** 2026-12-04 (MSK).

> **Обновление 2026-12-04.** План утверждён владельцем, STOP GATE снят,
> Q1–Q12 — «да». **Этап 0, Practice, все четыре Study-режима, CF-19, CF-20 и
> CF-22 завершены:** CF-16 fixed; CF-17 fixed 4/4 (Test/Typing/Match/True/
> False; Typing и Match приняты владельцем, True/False — визуальная приёмка
> подготовлена); **CF-19 fixed** (раскрываемая рейка 640–1023, 18 тестов);
> **CF-20 fixed** (presentation-only, 8 тестов); **CF-22 fixed** (верхняя
> привязка короткого содержания Classic, 18 тестов, 8/8 неизменных сценариев
> байт-в-байт). Отчёты —
> `PRACTICE_IMPLEMENTATION_REPORT.md`, `TEST_IMPLEMENTATION_REPORT.md`,
> `TYPING_IMPLEMENTATION_REPORT.md`, `MATCH_IMPLEMENTATION_REPORT.md`,
> `TRUE_FALSE_IMPLEMENTATION_REPORT.md`, `CF19_IMPLEMENTATION_REPORT.md`,
> `CF20_IMPLEMENTATION_REPORT.md`, `CF22_IMPLEMENTATION_REPORT.md`;
> далее GO/NO-GO CF-07 (только по отдельной команде владельца).
**Источники:** `ISSUES_REGISTER.md` (CF-07, CF-16, CF-17, CF-19, CF-20,
CF-22), `FIX_PRIORITY_PLAN.md` (волна 3), `SCORECARD.md`, отчёты Wave 1/2,
`Redesign/screens/{classic,feed,completion}/`, аудиты
`PRACTICE_AUDIT.md`, `STUDY_MODES_AUDIT.md`,
`TYPOGRAPHY_ADR_PROPOSAL.md`, `COMPONENT_REUSE_MAP.md`.

---

## 1. Точный состав Wave 3

Сверено с `ISSUES_REGISTER.md`: все шесть — **P2**, открыты; P3
(`CF-23…CF-38`) в Wave 3 **не входят** (Wave 4).

| # | ID | Приоритет | Экран | Пользовательский сценарий | Доказательство | Зависимости |
|---|---|---|---|---|---|---|
| 1 | **CF-16** | P2 | Practice | открыть «Тренировку» → вопрос/ответ/оценка → завершение | `screenshots/practice/*`; Practice = 6,1 в SCORECARD | после shared bar/dock |
| 2 | **CF-17** | P2 | Test/Typing/Match/VF | пройти каждый режим: вопрос → выбор/ввод/пара/верно-неверно → проверка → итоги | `screenshots/{test,typing,match,true_false}/*`; Study = 6,0 | после shared frame; **не одновременно с CF-16** |
| 3 | **CF-19** | P2 | Оболочка 640–1024 | 800×600: 7 иконок без подписей, hover на планшете нет | `Redesign/audit/final/screenshots/home/home_800x600_5decks.png`; код `app_sidebar.dart:484–576` | независимо |
| 4 | **CF-20** | P2 | Предпросмотр | предпросмотр после генерации: на карточке «Без источника», «Изображения вопроса (0) / Нет изображений…», «…ответа (0)…» | `generation_preview_screen.dart:1300–1317`, `1497–1508`; `redesign/final/screenshots/generation/generation_preview_390x844.png` | CF-03 fixed; presentation-only |
| 5 | **CF-22** | P2 | Classic | короткий вопрос: сцена 500, текст по центру, ~200/300 px пустоты | `classic/classic_study_card.dart:224–258`; `Redesign/audit/final/screenshots/classic/classic_390x844_question.png` | **требует разрешения** (Classic) |
| 6 | **CF-07** | P2 | Feed/Practice/Study | 150 %: длинные русские слова рвутся по символам | `screenshots/practice/long_words/*`; `contact_sheet_hyphen_probe.png`; Feed `feed_360x800_text150.png` | отдельный ADR/spike |

**Важное уточнение приоритетов.** В `FIX_PRIORITY_PLAN.md` Wave 3 — это
пункты 13–18 (CF-16, CF-17, CF-19, CF-20, CF-22, CF-07), 3–5 дней.
`CF-21` — **not reproduced**, в Wave 3 не входит. `CF-04…CF-15`, `CF-18` —
fixed/Wave 2, не переоткрывать. `CF-23…CF-38` и QA — Wave 4.

**Конфликты границ (требуют решения владельца, §12):**
- CF-22 меняет Classic, а §10 задания запрещает менять Classic B+.
  План: **не реализовывать без отдельного «да»**; ниже — точный объём.
- CF-20 меняет экран предпросмотра генерации, а §10 говорит «Генерацию не
  изменять». План: только условный рендер (presentation), ноль изменений
  пайплайна/данных/импорта.
- CF-19 меняет оболочку, а §10 — «Главную не изменять». План: только
  `AppNavRail`/`AppShell`; контент главной не трогается.
- CF-17 меняет `StudyResultsView`, а §10 — «без отдельного обоснования».
  Обоснование: экран результатов входит в сценарий CF-17, но меняется
  только представление; CF-01/CF-18 контракты сохраняются.

---

## 2. Цель и критерии успеха

**Цель:** Practice и четыре Study-режима должны читаться как один продукт
с Classic B+ / Feed C+ / Completion C: тёплый canvas, Manrope/Inter,
кобальт, мята, одна шапка, один прогресс, одна обратная связь, один док
действий — **при сохранении механики каждого режима**.

**Успех волны:**
1. Practice использует Classic-сцену/док/шапку; `SessionCard`/`ReviewToolbar`
   в Practice больше не строятся.
2. Study-режимы используют общий каркас; вопрос, обратная связь и действия
   выглядят одинаково по геометрии, но механика (варианты/ввод/плитки/
   верно-неверно) не унифицирована.
3. 360/390/430 × 100/130/150 %, 800 × 600, 1280 × 800 — без overflow,
   с читаемыми действиями.
4. CF-19/CF-20 закрыты; CF-22/CF-07 — по отдельному решению.
5. Полный прогон без регрессий, analyze 0, format 0, build успешен;
   скриншоты/регистр/журналы обновлены.

**Не цель:** новый визуальный язык, новая палитра, FSRS/движки, БД,
генерация данных, P3, golden в CI (QA-03).

---

## 3. Архитектура

```
Слой 0. Токены (не менять значения)
  AppColors.deck* + AppColors.feedback* + AppShadows + AppRadii + AppSpacing
  AppTypography: Inter/Manrope, study*; + studyTaskQuestion/studyTaskBody

Слой 1. Общий каркас Study (lib/ui/review/study_frame/)
  StudyFrameMetrics     геометрия (width, paddings, dock, thresholds)
  StudyScene            canvas + колонка + top-anchor + scroll + dock slot
  StudyActionDock       1–2 действия, pinned bottom, 130/150 → column
  StudyFeedbackPanel    correct / wrong / almost, title + child
  (StudyQuestionCard перерабатывается на месте в study_session_chrome.dart)

Слой 2. Общий chrome (аддитивно, без изменения Classic)
  ClassicStudyAppBar + info (optional)
  ClassicControlDock + revealKey (optional)
  ClassicProgressIndicator (reuse)
  ClassicStudyScene (извлечение из Classic — только по разрешению)

Слой 3. Экраны
  Practice: StudyScene? нет — ClassicStudyCard + ClassicControlDock в сцене
  Test: StudyScene + варианты + FeedbackPanel + Dock
  Typing: StudyScene + поле + Comparison + FeedbackPanel + Dock
  Match: StudyScene(scrollable:false) + stats + GridView + Completion
  VF: StudyScene + statement + binary buttons + FeedbackPanel + Dock
  StudyResultsView: canvas + panel (SessionCompletionTheme) + AppActionBar
```

**Почему не один универсальный экран:** у режимов разные единицы
взаимодействия (вариант, строка, плитка, бинарный жест) и разные данные
прогресса/итогов. Общий каркас задаёт поверхность/шапку/док/обратную
связь; тело режима остаётся его собственным.

---

## 4. Компоненты: создать / изменить / переиспользовать

### 4.1. Создать

| Файл | Что | Тесты |
|---|---|---|
| `lib/ui/review/study_frame/study_frame_metrics.dart` | ширина колонки (= Classic card width, до 880), поля 20/12, высоты кнопок 52, пороги 130 %/420 px, высота дока | unit: значения/пороги |
| `lib/ui/review/study_frame/study_scene.dart` | canvas, SafeArea, top-anchor, scroll, optional dock, `scrollable` | widget: top-anchor, scroll, dock |
| `lib/ui/review/study_frame/study_action_dock.dart` | 1–2 действия, primary/secondary, column при 130 %/420 | widget: 100/130/150, 360/390/800 |
| `lib/ui/review/study_frame/study_feedback_panel.dart` | tone + title + child, `Semantics(liveRegion)` | widget: 3 тона, текст/иконка, 150 % |
| `lib/domain/text/soft_hyphenation.dart` (CF-07, после ADR) | soft hyphens, кэш, запреты LaTeX/чисел/URL | unit 20+ слов, идемпотентность |
| `lib/ui/cards/content/hyphenating_text.dart` (CF-07) | painter дефиса на переносе | widget/golden, performance |
| `docs/decisions/ADR-079-russian-hyphenation.md` (CF-07) | ADR | — |

### 4.2. Изменить (аддитивно / представление)

| Файл | Изменение | Риск |
|---|---|---|
| `lib/ui/review/classic/classic_study_app_bar.dart` | `infoMessage`/`infoTooltip`/`onInfo` (+`review-info`), default null | низкий; Classic не передаёт |
| `lib/ui/review/classic/classic_control_dock.dart` | `revealKey` default `review-reveal` | низкий |
| `lib/ui/review/classic/classic_study_scene.dart` (если разрешат извлечение) | вынести сцену из `review_session_screen.dart` без изменения вывода | средний; golden-дифф |
| `lib/ui/review/practice_session_screen.dart` | шапка/сцена/док/прогресс | средний; тесты Practice |
| `lib/ui/study/study_session_chrome.dart` | `StudyQuestionCard` restyle; `StudyResultsView` restyle; удалить старые Workspace/Progress/Footer после миграции | средний |
| `lib/ui/study/multiple_choice_screen.dart` | StudyScene/FeedbackPanel/Dock; убрать дубль подписей | средний |
| `lib/ui/study/typing_screen.dart` | StudyScene/Dock; comparison вместо diff; readOnly | средний |
| `lib/ui/study/true_false_screen.dart` | StudyScene; кнопки column при 150 %; wording | средний |
| `lib/ui/study/match_screen.dart` | сетка ≥2 колонок, stats, scroll clamp, timer cancel, ARB времени, completion | средний |
| `lib/ui/theme/app_typography.dart` | `studyTaskQuestion` 27/37, `studyTaskBody` 17/26 | низкий |
| `lib/ui/shell/app_sidebar.dart`, `app_shell.dart` | CF-19 expandable rail | средний; main at 800 |
| `lib/ui/generation/generation_preview_screen.dart` | CF-20 zero blocks + add action | низкий; preview only |
| `lib/l10n/app_ru.arb` | при утверждении: `trueFalseWrong` → «Неверно»; CF-20 — существующие `cardFormAddQuestionImage`/`...AnswerImage` | низкий |
| `test/...` | новые тесты + точечные обновления ключей/структуры | — |

### 4.3. Переиспользовать без изменений

`ClassicStudyCard`, `ClassicControlDock`, `ClassicProgressIndicator`,
`ClassicStudyTheme`, `RatingButton`, `SessionCompletionView`,
`ReviewCompletionEmptyView`, `ReviewEmptyView`, `ReviewLoadErrorView`,
`ReviewLoadingView`, `AppActionBar`, `AppPanel`, `AppProgressBar`,
`AppStatusChip`, `CardContentView`/`CardText`/`ClozeText`/`LatexText`,
`AppColors.feedback*`, `AppShadows.card`, `AppMotion`.

---

## 5. Practice — план

### 5.1. Целевая структура

```
Scaffold(backgroundColor: canvas)
  appBar: ClassicStudyAppBar(
    title: practiceTitle, current: rated+1, total, showProgress,
    undo, why, close, infoMessage: practiceSubtitle, onInfo)
  body:
    loading/error/empty/completed — как сейчас (C-компоненты)
    иначе:
      ClassicStudyScene / Color: canvas
        ClassicStudyCard(card, width, height, revealed, onTap, media, ...)
        ClassicControlDock(revealed, showRatings, enabled, onReveal, onRating,
                            revealKey: 'practice-reveal')
```

`practice-card` — обёртка/ключ на `ClassicStudyCard` (тест тапа);
`showRatings` — после переворота (как в Classic, через `AnimationController`
или упрощённо `revealed`; в Classic оценки появляются после 320 мс —
повторить, чтобы не было «мигания» во время переворота).

### 5.2. Шаги (каждый — red → green → verify)

| Шаг | Red-тест | Правка | Приёмка |
|---|---|---|---|
| P1 | `practice_redesign_test`: в дереве `ClassicStudyCard`, `ClassicControlDock`; нет `SessionCard`/`ReviewToolbar` | app bar optional info; dock revealKey; screen | тест зелёный; старый Practice-тест обновлён только по ключам |
| P2 | прогресс: `1 / 4` на старте, `2 / 4` после; сегменты | `current = rated+1`; убрать `SessionProgressStrip` | тест + скриншот 390/800 |
| P3 | сцена: card height 500 (текст) / 640 (изображение), док снаружи | `ClassicStudyScene`/private stage; `ClassicStudyCard` | тест высоты/дока |
| P4 | ответ: echo 17/24, метка mint, scroll только при overflow | наследуется `ClassicStudyCard` | golden/скриншоты; `review_card_layout` не меняется |
| P5 | 360/390/430 × 100/130/150, 800/1280: `takeException` пуст; оценки доступны; title ellipsis | layout tweaks | matrix зелёная |
| P6 | image/formula/cloze: `CardContentView`/`CardImageView` | нет правок | widget-тесты |
| P7 | completion/empty/error: `SessionCompletionView`/`ReviewCompletionEmptyView`/`ReviewLoadErrorView` | нет правок | тесты |

### 5.3. Не менять

`PracticeSessionEngine`, `PracticeRepository`, `review_logs`,
`cards.state/fsrs_json/due`, маршрут, завершение, пусто/ошибку, haptics,
undo, клавиши.

---

## 6. Study-режимы — план

### 6.1. Общие шаги

| Шаг | Red-тест | Правка | Приёмка |
|---|---|---|---|
| S1 | `study_frame_test`: `StudyScene` top-anchor (вопрос выше 40 % высоты), canvas, колонка; `StudyActionDock` 1–2 действия; `StudyFeedbackPanel` 3 тона | новые компоненты | компонентные тесты |
| S2 | Test: `ClassicStudyAppBar` с `N / M` и сегментами; нет `StudyProgressBar`; `StudyQuestionCard` Manrope; feedback panel; нет дублей «Верно/Неверно» в вариантах | MC | `study_modes_test` + новые |
| S3 | Typing: док; на 150 % кнопки в колонке; `typing-diff` — две строки; поле readOnly | Typing | `study_modes_test`, `study_mode_latex_test` |
| S4 | VF: на 150 % кнопки в колонке, «Неверно» одной строкой; wording; feedback panel | VF | `match_and_true_false_test` |
| S5 | Match: ≥2 колонки на 360/150; stats; scroll clamp после matched; нет литералов; timer cancel | Match | `match_and_true_false_test` + новые |
| S6 | Results: canvas, Manrope, панель ≤ 560, шапки нет; CF-01/CF-18 | `StudyResultsView` | `study_results_score_test`, `study_results_cta_test` |
| S7 | Full matrix | — | скриншоты, analyze, формат |

### 6.2. Test (детали)

- `StudyScene` + `StudyQuestionCard`; удалить `StudyProgressBar` из тела;
  счётчик в шапке `current = answered == null ? answered+1 : answered`.
- Варианты: `_SpringOptionButton` сохранить (клавиши/пружина), заменить
  фон/обводку на `ClassicStudyTheme` (белая/`canvas`, выбранная — mint-soft,
  верная — `feedbackCorrect`, неверная — `feedbackWrong`); убрать подписи
  «Верно/Неверно» из строк, оставить иконку; `Semantics` с полным текстом.
- Feedback: `StudyFeedbackPanel(tone, title, child: correctAnswer)`.
- Dock: «Далее» после ответа; до ответа — нет (варианты и есть действие).
- 130–150 %: убрать текстовые «Верно/Неверно» из строки варианта (они
  отнимали ширину и рвали «Определение 4» как «Определе/ние 4»); состояние
  — цвет + иконка + `Semantics`; `CardText` без ellipsis, строка растёт по
  высоте; тест на обычном варианте 130/150 (`contact_sheet_scale.png`).

### 6.3. Typing (детали)

- `StudyScene` + input (`TextField`, `readOnly` после проверки, обычный
  цвет текста) + `StudyActionDock`:
  - до проверки: primary «Проверить», secondary «Показать ответ»;
  - после: primary «Далее», secondary «Я был прав» (если применимо).
- Feedback: `StudyFeedbackPanel` + `TypingAnswerComparison`:
  - «Ваш ответ» — нормализованный ввод (`match.normalizedInput`) с
    подсветкой лишних символов; «Правильный ответ» — `match.expected`;
  - `typing-diff`/`typing-expected` ключи сохранить;
  - `AnswerDiffView` можно оставить как helper, но не вставлять в одну
    строку без разделения.
- Клавиатура: `onSubmitted` → проверка/далее; `viewInsets`; автофокус.
- `_gaveUp`/`_iWasRight`/`_overrideCorrect` не менять.

### 6.4. True/False (детали)

- `StudyScene` + вопрос + утверждение (canvas + divider, radius 16).
- Кнопки: при `textScale ≥ 1.3` или ширине < 420 — `Column` (Верно,
  Неверно) full width; иначе `Row`; иконка слева; высота 56; подписи
  одной строкой.
- Свайп/жест сохранить; подсказка только до ответа.
- Feedback: `StudyFeedbackPanel(tone, title: «Неверно», child:
  explanation)`; ARB `trueFalseWrong` → «Неверно» (если утверждено).
- «Далее» — в `StudyActionDock`.

### 6.5. Match (детали)

- Шапка: title + close (+undo нет), без счётчика/прогресса.
- Stats: компактные плашки на токенах; `_formatDuration` для времени и
  «Лучшего» (убрать `_formatValue`-литералы).
- Grid: `columns = width >= 1600 ? 6 : width >= 900 ? 4 : width >= 560 ? 3 : 2`
  (на телефоне минимум 2; не 1); `childAspectRatio` 1.2–1.35; высота
  плитки ≤ 170; текст 2–4 строки, без ellipsis при 150 % (wrap).
- `ScrollController` + post-frame clamp после matched; `_mismatchTimer`
  сохранять/отменять.
- Плитки: canvas/surface, mint-выбор, error-ошибка; matched — удаление.
- Completion: панель (Manrope-время, mint-«лучшее», primary «Ещё раз»,
  secondary «Готово»); шапка скрыта; ключи сохранить.

### 6.6. StudyResultsView

- Canvas + панель ≤ 560; заголовок Manrope 24–28; число точности 44–48
  (`studyAccuracy`? существующий стиль/ARB), primary; подпись
  `studyResultsScore(correct,total)`; ошибки — `CardText`; действия —
  прежний `AppActionBar` (CF-18).
- `onRepeatMistakes`/`onDone`/`showMistakes`/`title` API не менять.
- Шапка на итогах скрыта.

### 6.7. Что не унифицировать

- Test — выбор из 4 вариантов (не «кнопки верно/неверно»).
- Typing — поле ввода и diff (не «варианты»).
- Match — сетка/таймер (не «вопрос+кнопки»).
- VF — бинарный жест (не «список»).
- Practice — flip + 4 оценки (не «StudyResults»).

---

## 7. CF-19 — рейка 640–1024

**Проблема:** 72–96 px, только иконки; Tooltip по hover; на планшете hover
нет; 7 безымянных иконок.

**План (M):**
- `AppNavRail` → `StatefulWidget`; collapsed 72 (иконки), expanded 200–208
  (иконка + подпись 13 px); toggle-кнопка (chevron) вверху с Tooltip
  «Развернуть навигацию»/«Свернуть».
- Default collapsed (не ломает 640–800); expanded — по нажатию; на ширине
  ≥ 800 можно default expanded? Решение: **collapsed by default**, чтобы
  не менять компоновку главной на 800; пользователь раскрывает.
- Long-press Tooltip уже работает; добавить `Semantics(label, selected,
  button)`.
- Не менять пункты/маршруты/порядок; не трогать `AppSidebar` (Drawer/wide).
- Тесты: 640/800/1024 — collapsed; toggle → подписи всех 7 пунктов;
  selected semantics; контент не overflow; golden 800×600.

---

## 8. CF-20 — предпросмотр без нулевых блоков

**План (S–M):**
- `_PreviewSide`: если `images.isEmpty` — не рисовать заголовок с `(0)` и
  строку «Нет изображений…»; вместо двух сторон — одна компактная строка
  «Добавить изображение» (TextButton.icon) на карточку, если обе стороны
  пусты; если пуста одна — компактная кнопка у соответствующей стороны.
- Использовать существующие ARB `cardFormAddQuestionImage` /
  `cardFormAddAnswerImage` (новых строк не нужно).
- `previewMarks`: «Без источника» показывать только если у прогона были
  материалы/якоря (флаг с экрана); иначе скрыть (technical noise). Если
  владелец против — оставить, но не считать блокировкой.
- Сохранить действия add/replace/remove, ключи
  `generation-preview-*-images-*`, `generation-preview-*-empty-*` (тесты
  обновить: empty-ключи исчезают), выбор карточек, импорт.
- Тесты: 390/360-150 — карточка ниже на ≥ 80 px, видны ≥ 2 карточки;
  add работает; нулевых блоков нет; «Без источника» скрыт при prompt-only.
- Риск: скрытие «нет изображений» может убрать понимание, что можно
  добавить; компактная кнопка это компенсирует.

---

## 9. CF-22 — Classic, короткий вопрос (гейт)

**Проблема:** сцена 500, текст центрирован, пусто ~200/300 px.

**Варианты:**
- **A (рекомендован):** top-anchor текстового вопроса: `centerContent:
  false` + верхний padding 24–32; сцена 500 сохраняется; док не двигается;
  изображения — без изменений; 640-image вариант не трогать.
- B: `IntrinsicHeight`-карточка — меняет высоту сцены/дока, риск тестов
  высоты; reject.
- C: уменьшить сцену до 430 — меняет B+ геометрию; reject.
- D: не исправлять в Wave 3 (перенести решение) — допустимо, если §10
  «Classic не менять» приоритетнее.

**Объём A:** `classic_study_card.dart` (`_buildQuestion` → 
`ClassicScrollBody(centerContent: hasImage ? true : false)` + padding);
`classic_study_theme.dart` (константа top offset); тесты:
`classic_study_redesign_test` (позиция вопроса), 640-image, 150 %.
**Требуется:** явное «да» владельца + golden-дифф Classic before/after.

**Реализовано (2026-12-04, Q6 «да»).** Вместо `Center` — измеряющий
`RenderShiftedBox` в один проход: `top = 0` при переполнении, `slack / 2` при
запасе < 64 (прежний центр), `32` при запасе ≥ 64. Критерий — фактическая
высота после раскладки. Флаг `anchorShortContent` включает только Classic;
изображения/occlusion и Practice исключены; сцена 500/640, док, переворот и
анимации не менялись. 18 тестов, 20 PNG «после» + 20 «до», 8/8 неизменных
сценариев байт-в-байт; отчёт — `CF22_IMPLEMENTATION_REPORT.md`.

---

## 10. CF-07 — план (отдельный трек)

1. **ADR** `ADR-079` (черновик — `TYPOGRAPHY_ADR_PROPOSAL.md`):
   рекомендация D (in-house soft hyphen + painter), E — enabler.
2. **Spike (2–3 дня, без pubspec):** `SoftHyphenator` + `HyphenatingText`
   на одном экране (Practice) за флагом/локально; замеры, golden.
3. **Решение:** если качество/перф приемлемы — внедрить в
   `CardContentView`/`CardText` для plain-сегментов; иначе — E/отложить.
4. **Тесты:** unit переносов, widget 360/390/430 × 100/130/150, LaTeX/cloze
   без изменений, дислексия, performance; guard.
5. **Нельзя:** clamp системного кегля; новая зависимость без ADR/записи в
   `docs/dependencies.md`; вмешательство в `$...$`/`{{...}}`.

---

## 11. TDD-этапы, файлы, критерии

> Каждый этап — отдельный коммит после зелёного: red → green → verify →
> docs. Полный прогон — после каждого этапа, не в середине.

### Этап 0 — защита и красная фаза (0,5 дня)
**Файлы:** новые тесты (ниже), `Redesign/audit/fixes/wave3/evidence/`.
**Red:** тесты падают по ожидаемым причинам (нет `ClassicStudyCard`,
нет `StudyScene`/панели/дока, рейка без подписей, preview с нулевыми
блоками, Classic-вопрос по центру).
**Приёмка:** падения assertion-level; baseline `flutter test`/screenshots
зафиксированы; `git status` до/после.

### Этап 1 — общий каркас (1–1,5 дня)
**Файлы:** `study_frame/*` (4), `app_typography.dart` (+2 токена), тесты
`test/widget/study/study_frame_test.dart`, `study_action_dock_test.dart`,
`study_feedback_panel_test.dart`.
**Приёмка:** компонентные тесты; существующие тесты зелёные (экраны ещё
не переключены); analyze/format.

### Этап 2 — Practice (1,5–2 дня)
**Файлы:** `classic_study_app_bar.dart` (+info), `classic_control_dock.dart`
(+revealKey), `practice_session_screen.dart`, возможно
`classic_study_scene.dart`; `test/widget/review/practice_session_screen_test.dart`,
новый `practice_redesign_test.dart`.
**Приёмка:** §5.2 + §7 PRACTICE_AUDIT; скриншоты; Classic-тесты зелёные.

### Этап 3 — Test (1 день)
**Файлы:** `multiple_choice_screen.dart`, `study_session_chrome.dart`
(`StudyQuestionCard`), `study_modes_test.dart` (+кейсы 150 %/длинный
вариант).
**Приёмка:** поведение/ключи; нет дублей; 150 %.

### Этап 4 — Typing (1–1,5 дня)
**Файлы:** `typing_screen.dart`, возможно `typing_answer_comparison.dart`
(новый компонент/виджет), `study_modes_test.dart`,
`study_mode_latex_test.dart`.
**Приёмка:** diff читаем (2 строки), док, 150 %, LaTeX.

### Этап 5 — True/False (0,5–1 день)
**Файлы:** `true_false_screen.dart`, `app_ru.arb` (wording), тесты.
**Приёмка:** 150 %, свайп, ARB.

### Этап 6 — Match (1 день)
**Файлы:** `match_screen.dart`, тесты.
**Приёмка:** 2 колонки на 360/150, scroll clamp, timer cancel, ARB,
completion.

### Этап 7 — StudyResultsView (0,5–1 день)
**Файлы:** `study_session_chrome.dart`, тесты результатов.
**Приёмка:** CF-01/CF-18 зелёные; canvas/Manrope; шапка скрыта.

### Этап 8 — CF-19 (0,5–1 день)
**Файлы:** `app_sidebar.dart`, `app_shell.dart`, `shell_test.dart`/новый.
**Приёмка:** 640/800/1024; collapsed/expanded; main не overflow.

### Этап 9 — CF-20 (0,5 дня)
**Файлы:** `generation_preview_screen.dart`, тест preview.
**Приёмка:** нулевые блоки/высота/add; генерация не затронута.

### Этап 10 — CF-22 (0,5 дня, **гейт**)
**Файлы:** `classic_study_card.dart`, `classic_study_theme.dart`, тесты.
**Приёмка:** short question top-anchor; image/640/150 без изменений.

### Этап 11 — CF-07 (spike 2–3 дня + внедрение, **гейт**)
**Файлы:** ADR-079, `soft_hyphenation.dart`, `hyphenating_text.dart`,
`card_content_view.dart`/`card_text.dart` (opt-in), тесты.
**Приёмка:** ADR утверждён; переносы с дефисом; перф/док/дислексия.

### Этап 12 — верификация и документы (0,5–1 день)
**Файлы:** `ISSUES_REGISTER.md`, `FIX_PRIORITY_PLAN.md`, оба `STATE.md`,
`README.md`, скриншоты/contact sheet, evidence.
**Приёмка:** все проверки §13; статусы fixed/partial с тестами/PNG.

---

## 11a. Матрица адаптивности (ожидаемая)

| Экран | 360 × 800 | 390 × 844 | 430 × 932 | 800 × 600 | 1280 × 800 | 130–150 % |
|---|---|---|---|---|---|---|
| Practice | Classic 320 + dock 168; ответ скроллится | 350 + dock | 390 + dock | 500/640 + dock | 880 + dock | системный кегль без clamp; шапка ellipsis+Tooltip; ответ скроллится |
| Test | вопрос-панель + 4 варианта; «Далее» в доке | то же | больше воздуха | колонка 600–880 + док | колонка 880 + док | варианты не рвут слова; док 1 кнопка |
| Typing | поле + док; 2 кнопки в ряд | то же | то же | док 2 в ряд | колонка 880 | кнопки в колонку; diff в 2 строки |
| Match | 2 колонки, плитка ≤ 170 | 2 | 3 | 4 | 4–6 | 2 колонки при 150 %; stats компактны |
| VF | 2 кнопки в ряд / колонка при 150 % | ряд | ряд | ряд + док | ряд + док | колонка; «Неверно» одной строкой |
| Results | панель на всю ширину, док | панель | панель | панель ≤ 560, док | панель ≤ 560 | число 44–48 не рвётся |
| CF-19 rail | — | — | — | collapsed 72 / expanded 200–208 | sidebar 240 | подписи 13 px |
| CF-20 preview | карточка ниже, add-кнопка | то же | то же | 2 колонки | широкая колонка | блоки не появляются |

Правила: `TextScaler` не клампится; действия — одна строка/колонка по
порогу; скролл только при нехватке; цели ≥ 44; никаких ellipsis в
названиях действий; изображения/формулы — `CardContentView`.

---

## 12. Открытые вопросы (нужно утвердить до кода)

| # | Вопрос | Рекомендация |
|---|---|---|
| Q1 | Аддитивные info/revealKey в Classic-компонентах или параллельные копии? | аддитивно; Classic не передаёт → вид не меняется |
| Q2 | Извлечь `ClassicStudyScene` из Classic-экрана (pixel-identical) или дублировать 40–60 строк в Practice? | извлечь; golden-дифф + тесты; иначе — private stage |
| Q3 | Убрать чип FSRS из Study-шапки (как Classic)? | да, это технический шум; семантика — в листе режимов |
| Q4 | Разрешить рестайл `StudyResultsView` (только представление)? | да; CF-01/CF-18 сохраняются |
| Q5 | Унифицировать слово ошибки («Ошибка» → «Неверно»)? | да, ARB |
| Q6 | CF-22 меняет Classic; разрешить top-anchor текста? | да, вариант A; image/640 не трогать |
| Q7 | CF-19: постоянные подписи на 800–1024 или раскрываемая рейка? | раскрываемая (default collapsed), чтобы не ломать главную |
| Q8 | CF-20: скрывать «Без источника» у prompt-only? | да, только при отсутствии материалов |
| Q9 | CF-07: spike D или отложить до Flutter-апгрейда? | D (spike), fallback E |
| Q10 | Подтвердить трактовку границ: presentation-only для CF-19/20/22/17 | да |
| Q11 | Разрешить точечные правки существующих тестов (ключи/структура) при сохранении поведения | да |
| Q12 | Разрешить audit-harness `tool/audit17/` (не CI, не lib/test/pubspec) | уже создан; подтвердить |

---

## 13. План тестирования

### 13.1. Unit
- `study_frame_metrics`: ширина/пороги 130 %/420/800/1280; высота кнопки/
  дока; отсутствие магических чисел в экранах.
- Прогресс: `current = rated+1` (Practice), `answered+1 / answered`
  (Study), clamp.
- Match: `columns` для 360/390/430/800/1280 × 100/130/150; clamp
  `maxScrollExtent`; локализованное время (нет `мин/с` литералов).
- `soft_hyphenation` (CF-07): 20+ слов, идемпотентность, запреты LaTeX/
  cloze/чисел/URL, minLeft/minRight.
- `TypingAnswerComparison` (если появится): корректное разделение
  equal/extra/missing без изменения матчера.

### 13.2. Widget
- **Practice:** `ClassicStudyCard`/`ClassicControlDock` в дереве;
  `SessionCard`/`ReviewToolbar` отсутствуют; `practice-card`,
  `practice-reveal`, `review-rating-*`, `review-info`, `review-undo`,
  `review-why`, `review-close`; card height 500/640; прогресс
  `1 / 4` → `2 / 4`; оценки до раскрытия отсутствуют; undo; ошибка записи;
  empty/error/completion; 360/390/430 × 100/130/150; 800/1280.
- **Study frame:** `StudyScene` top-anchor (вопрос < 40 % высоты); canvas;
  `StudyActionDock` 1–2 действия; column при 130 %/420; `StudyFeedbackPanel`
  3 тона, liveRegion; `StudyQuestionCard` Manrope/панель.
- **Test:** вопрос + 4 варианта; клавиши; правильный/неправильный; нет
  дублирующих подписей; вариант «Определение N» на 130/150 не рвётся;
  «Далее» в доке; итоги.
- **Typing:** поле/док; «Проверить»/«Показать ответ»; exact/almost/wrong;
  `typing-expected`/`typing-diff`; две подписанные строки; readOnly;
  «Я был прав»; Enter; LaTeX/cloze; 150 %.
- **VF:** выбор/свайп; две кнопки (row/column); «Неверно» одной строкой;
  feedback; «Далее»; wording; 150 %.
- **Match:** 2+ колонки на 360/150; stats; matched/mismatch; scroll clamp;
  timer cancel; completion; «Ещё раз»/«Готово»; ключи.
- **Results:** canvas/Manrope/панель; `studyResultsScore(correct,total)`;
  ошибки; `AppActionBar`; шапки нет; `onRepeatMistakes` только при ошибках;
  360/390/800.
- **CF-19:** 640/800/1024: collapsed; toggle → все 7 подписей; Semantics
  selected; контент не overflow.
- **CF-20:** нулевые блоки отсутствуют; компактная «Добавить изображение»
  работает; «Без источника» скрыт/показан по флагу; карточка ниже.
- **CF-22:** короткий вопрос top-anchor; сцена 500; image/640 не изменены;
  150 %.

### 13.3. Integration / проводка
- `practice_session_flow` (widget/integration): оценки идут только в
  `PracticeRepository` с `mode='practice'`; `review_logs` FSRS не
  пополняется; undo; завершение.
- `review_session_flow_test` (Classic) — без изменений, после миграции
  Practice/Study.
- `app_providers`/роутер — smoke: `/practice`, `/test`, `/typing`,
  `/match`, `/true-false` открываются и выходят.
- `settings`/`generation`/`import` — без изменений; CF-20 не трогает
  `GenerationRunner`.

### 13.4. Guard-тесты
- `architecture_test`: новые компоненты — только `material_ui`, M3E вне
  `lib/ui/m3e/`, domain без Flutter.
- `ru_strings_test` / ARB: нет литералов; `trueFalseWrong` после правки;
  CF-20 использует существующие строки.
- `no_webview_test`, `no_secrets_test`: без изменений.
- `study_mode_latex_test`/`card_text_test`: сырой `Text` с `$…$`/`{{` не
  вернулся; `CardText` сохранён.
- Contrast: новые компоненты используют существующие токены; при
  добавлении поверхностей — прогнать `contrast_test`.

### 13.5. Audit/golden и скриншоты
- `tool/audit17/shots_wave3_test.dart`: 25 групп, 167 PNG, матрица §5.2
  README; `--update-goldens --tags golden`; `SHOOT EXCEPTION` = провал.
- `soft_hyphen_probe_test`: 2 PNG (CF-07).
- «До/после» для CF-16/17/19/20/22: текущие PNG (Wave 3) → после
  реализации новые; contact sheets.
- Golden в CI (QA-03) — **не входит**; только audit.

### 13.6. Полные проверки волны

```text
fvm flutter analyze --no-pub                        0 issues
fvm dart format --set-exit-if-changed lib test tool 0 changed
fvm flutter test --exclude-tags golden,live          все passed, без регрессий
fvm flutter build windows --release --no-pub        cardflow.exe
fvm flutter test tool/audit17/shots_wave3_test.dart --no-pub \
  --update-goldens --tags golden                    25/25 групп, PNG обновлены
```

- Скриншот-матрица: 360/390/430 × 100/130/150; 800×600; 1280×800;
  Practice + 4 режима + результаты + пусто/ошибка; contact sheets.
- `ISSUES_REGISTER.md`: CF-16/17/19/20 — `fixed` с тестом/скриншотом;
  CF-22/CF-07 — по решению; P3 не трогать.
- `FIX_PRIORITY_PLAN.md`: Wave 3 status.
- Оба `STATE.md` и `README.md`.
- Новые зависимости: нет (CF-07 — ADR/отдельно).
- Classic/Feed/Completion visuals: без изменений (кроме CF-22 по «да»);
  golden/скриншоты до/после.

---

## 14. Риски и митигации

| Риск | Вероятность | Влияние | Митигация |
|---|---|---|---|
| Practice engine/запись сломаны | низкая | высокое | движок не менять; тесты оценок/undo/ошибок; integration |
| Classic регрессия от app bar/dock | низкая | высокое | аддитивные default; Classic-тесты; golden-дифф |
| Study keys/поведение сломаны | средняя | высокое | ключи сохранять; `study_modes_test` после каждого шага |
| Typing diff стал хуже | средняя | среднее | две подписанные строки; golden 360/150; fallback — прежний diff |
| 150 % переполнения в новом доке/сетке | средняя | среднее | matrix + `takeException`; column-порог; FittedBox только для кнопок |
| Match re-layout ломает тесты индексов | средняя | среднее | ключи `match-tile-$index` сохранить; scroll clamp |
| CF-19 рефлоу главной на 800 | средняя | среднее | default collapsed; tests 640/800/1024 |
| CF-20 потеря информации «нет изображений» | низкая | низкое | компактная «Добавить»; тест |
| CF-22 меняет Classic | средняя | высокое | гейт владельца; top-anchor только текста; golden |
| CF-07 painter drift/perf | средняя | среднее | spike; проверка ширины; fallback E/A |
| Scope creep в P3 (CF-23/32/37) | средняя | низкое | список §1; P3 не трогать |
| ARB/l10n регенерация ломает тесты | низкая | низкое | `gen-l10n`, guard `ru_strings_test` |

---

## 15. Зависимости этапов

```
Этап 0 (red tests)
  └─ Этап 1 (shared frame + tokens)
       ├─ Этап 2 (Practice)               ← Classic-компоненты (Q1/Q2)
       ├─ Этап 3 (Test) ─ Этап 4 (Typing) ─ Этап 5 (VF) ─ Этап 6 (Match)
       │     └─ Этап 7 (StudyResultsView)
       ├─ Этап 8 (CF-19)                  ← независим после 0
       ├─ Этап 9 (CF-20)                  ← независим после 0
       ├─ Этап 10 (CF-22, гейт)           ← независим
       └─ Этап 11 (CF-07, гейт)           ← ADR; после 2/3 для интеграции
Этап 12 (verify/docs) — после всех выбранных
```

CF-16 и CF-17 **не параллелить**: общий `ClassicStudyAppBar`;
Practice первым. CF-07 не смешивать с вёрсткой; CF-22 — только по «да».

---

## 16. Оценка

| Блок | Оценка |
|---|---|
| 0 — red/защита | 0,5 дня |
| 1 — каркас | 1–1,5 дня |
| 2 — Practice | 1,5–2 дня |
| 3–7 — Study | 3–4,5 дня |
| 8 — CF-19 | 0,5–1 день |
| 9 — CF-20 | 0,5 дня |
| 10 — CF-22 (гейт) | 0,5 дня |
| 11 — CF-07 (гейт) | spike 2–3 дня + внедрение 1–2 дня |
| 12 — verify/docs | 0,5–1 день |
| **Итого без CF-07** | **8–11 дней** |
| **С CF-07** | **11–16 дней** |

---

## 17. Definition of Done

1. Все утверждённые пункты §1 закрыты или явно помечены «по решению».
2. Тесты: новые red→green, существующие без ослабления; полный прогон
   зелёный; analyze 0; format 0; build успешен.
3. Скриншоты/contact sheet/manifest обновлены; «до/после» для каждого
   CF; отчёт с отклонениями.
4. `ISSUES_REGISTER.md`/`FIX_PRIORITY_PLAN.md`/оба `STATE.md`/`README.md`
   обновлены; P3 не тронуты.
5. Никаких изменений FSRS/движков/БД/генерации данных/маршрутов.
6. Владелец принял визуальный результат по PNG и подтвердил границы.

---

## 18. Файлы (полный список)

**Новые (предлагаемые):**
```
lib/ui/review/study_frame/study_frame_metrics.dart
lib/ui/review/study_frame/study_scene.dart
lib/ui/review/study_frame/study_action_dock.dart
lib/ui/review/study_frame/study_feedback_panel.dart
lib/ui/review/classic/classic_study_scene.dart        (если Q2 = да)
lib/domain/text/soft_hyphenation.dart                 (CF-07)
lib/ui/cards/content/hyphenating_text.dart            (CF-07)
docs/decisions/ADR-079-russian-hyphenation.md         (CF-07)
test/widget/review/practice_redesign_test.dart
test/widget/study/study_frame_test.dart
test/widget/study/study_feedback_panel_test.dart
test/widget/study/study_action_dock_test.dart
test/widget/study/study_adaptive_test.dart
test/widget/study/typing_answer_comparison_test.dart
test/widget/shell/rail_labels_test.dart
test/widget/generation/generation_preview_zero_blocks_test.dart
test/widget/review/classic_short_question_test.dart   (CF-22)
test/unit/text/soft_hyphenation_test.dart             (CF-07)
```

**Изменяемые:** `lib/ui/review/classic/classic_study_app_bar.dart`,
`classic_control_dock.dart`, `lib/ui/review/practice_session_screen.dart`,
`lib/ui/review/study_session_chrome.dart`,
`lib/ui/study/{multiple_choice,typing,true_false,match}_screen.dart`,
`lib/ui/theme/app_typography.dart`, `lib/ui/shell/{app_sidebar,app_shell}.dart`,
`lib/ui/generation/generation_preview_screen.dart`,
`lib/l10n/app_ru.arb` (+ generated), существующие тесты Practice/Study/
Shell/Preview, `tool/audit17/*`, документы §17.

**Не изменяются:** FSRS, `PracticeSessionEngine`, `StudySessionController`,
`ReviewSessionEngine`, `AnswerMatcher`, `DistractorGenerator`, `MatchGame`,
`TrueFalseQuestion`, `study_fsrs_policy`, `review_logs`, `drift`,
маршруты, импорт/экспорт, пайплайн генерации, главная (контент), Feed,
Completion, Classic (кроме Q1/Q2/CF-22).
