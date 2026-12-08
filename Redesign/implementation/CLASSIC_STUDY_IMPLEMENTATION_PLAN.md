# CLASSIC_STUDY_IMPLEMENTATION_PLAN — REDESIGN-07

**Дата:** 2026-12-03  
**Основание:** `Redesign/screens/classic/DESIGN_REVIEW.md`, концепция **B Balanced + A Focus + C motion**.  
**Статус:** план; реализовано в REDESIGN-08 (см. примечание ниже).

> **REDESIGN-08 (2026-12-03): реализовано.** Актуальные факты — в
> [`classic-study/IMPLEMENTATION_REPORT.md`](classic-study/IMPLEMENTATION_REPORT.md).
> Отличия от плана: токены вынесены в `classic_study_theme.dart`; док фактически
> **168 px** (158 давали 1 px overflow при 150 %); тап по изображению вопроса
> раскрывает ответ, полноэкранный просмотр — отдельной кнопкой; на 390 × 844
> сцена с изображением — 584 px по доступной высоте. Остальные решения
> (500/640, отсутствие clamp, оценки без интервалов) выполнены.
**Область:** только классический режим (`/decks/:deckId/study` и `/session/classic`).

---

## 0. Инварианты, которые нельзя нарушать

1. **FSRS, очередь, оценки, интервалы, запись `review_logs`, undo, дневные лимиты,
   лимит минут, завершение сессии — без изменений.** Новый UI только читает
   `ReviewSessionState` и вызывает существующие `reveal/rate/undo`.
2. **Не меняются:** `lib/domain/**`, `lib/data/**`, `lib/api/**`, схема БД,
   генерация, импорт/экспорт, навигация, «Лента», «Тренировка», экран
   завершения сессии.
3. **Классика и только классика.** `SessionCard`, `ReviewCardView`,
   `ReviewToolbar`, `ReviewSessionAppBar` используются ещё в «Тренировке»/
   «Ленте»; менять их глобально нельзя. Для classic создаются отдельные
   компоненты, старые остаются для других режимов.
4. **Никаких новых зависимостей.** LaTeX — существующий `flutter_math_fork`;
   Material — только `package:material_ui/material_ui.dart`; M3E — только через
   `lib/ui/m3e/`.
5. **Никаких литералов в UI.** Все строки — `AppLocalizations`/ARB (`ru`).
6. **Доступность:** зона ≥44 px, контраст ≥4,5:1 (текст) / ≥3:1 (границы),
   reduced motion, семантика; без `// ignore`.
7. **Никаких мёртвых кнопок/заглушек.** Undo/«Почему?»/выход/изображение/
   fullscreen сохраняются.
8. **TDD и гейты:** красный тест → минимальная реализация → зелёный;
   `fvm flutter test`, `analyze`, `dart format`, покрытие ≥80 %.
9. **Никаких изменений `lib/` на этапе согласования.** Этот файл — план, не
   разрешение.

---

## 1. Целевая архитектура

```
ReviewSessionScreen (Scaffold)
├─ ClassicStudyHeader (PreferredSizeWidget 56 + 18)
│  ├─ close 44 · deck title · counter · [undo] · [why]
│  └─ ClassicProgressSegments (9 × 4 px / continuous fallback)
├─ Expanded
│  └─ ClassicStudyStage (max width 350, safe area)
│     ├─ ClassicStudyCard (fixed height 500 / 640)
│     │  ├─ ClassicQuestionFace
│     │  └─ ClassicAnswerFace (flip)
│     └─ ClassicControlDock (fixed height 158)
│        ├─ ClassicDockMeta
│        ├─ reveal primary OR ClassicRatingDock
│        └─ remaining cards
└─ SessionNotice
```

Ключевое отличие от текущего экрана: **панель оценок вынесена из карточки в
фиксированный нижний док**. Карточка не содержит footer, её высота постоянна
для обеих сторон (500 px; 640 px для карточек с изображением). Это убирает
скачок размера при перевороте и освобождает текст от панели.

### 1.1. Почему фиксированная высота

- Высота **не меняется при перевороте**: 500 px для вопроса/ответа/длинного
  текста; 640 px, если у карточки есть изображение (вопрос/ответ).
- 500/640 선택:
  - 390 × 844: header 74 + card 500 + gap 16 + dock 158 + safe 20 ≈ 768 — есть
    запас; 640 работает с image-only.
  - 360 × 800: 500 + 158 + 74 ≈ 732 — помещается.
  - 150 %: карточка не растёт, растёт контент и включается скролл; док растёт
    по контенту в пределах 158 (± 8) и не перекрывает карточку.
- Если тест на 360 × 800 / 150 % покажет нехватку, высота карточки становится
  `min(500, availableHeight - dockHeight - gaps)`; 500 — **цель**, не ценой
  обрезки.

### 1.2. Док фиксированной высоты

- 158 px — базовая высота для 2 × 2 (label 22 + ratings 124 + 12 padding).
- В состоянии вопроса док тот же: контент прижат к низу, сверху воздух;
  кнопка «Показать ответ» не прыгает при перевороте.
- При 150 % док 166–176 px; карточка уменьшается на разницу, не наезжает.
- `AnimatedSwitcher` 160 мс между reveal и ratings; высота контейнера
  фиксирована, поэтому карточка не двигается.

---

## 2. Новые и изменяемые файлы

### 2.1. Новые (classic-only)

| Файл | Назначение |
|---|---|
| `lib/ui/review/classic/classic_study_tokens.dart` | локальные токены: canvas, paper, mint, rating fills, размеры 500/640/158, радиусы; light/dark |
| `lib/ui/review/classic/classic_study_header.dart` | верхняя панель 56 + 18, close, title, counter, undo/why, semantics |
| `lib/ui/review/classic/classic_progress_segments.dart` | 9 сегментов / fallback continuous; current vs completed; semantics |
| `lib/ui/review/classic/classic_study_stage.dart` | ширина, safe area, card + fixed dock, keyboard insets |
| `lib/ui/review/classic/classic_study_card.dart` | поверхность 500/640, тень снаружи, flip, fixed dimensions, reduced motion |
| `lib/ui/review/classic/classic_question_face.dart` | label/вопрос/изображение, оптика, `CardContentView` с Manrope |
| `lib/ui/review/classic/classic_answer_face.dart` | recap 17/24, divider, answer 22/33, mini-thumb, long scroll |
| `lib/ui/review/classic/classic_control_dock.dart` | fixed 158, meta, reveal/rating switcher, remaining |
| `lib/ui/review/classic/classic_rating_dock.dart` | 2 × 2, labels + intervals, hierarchy, states |
| `lib/ui/review/classic/classic_rating_button.dart` | 58 px, 14/18 + 13/16, focus/pressed/disabled, no FittedBox |
| `lib/ui/review/classic/classic_scroll_body.dart` | inner scroll, 3 px scrollbar, 48 px fade, overscroll |
| `lib/ui/review/classic/classic_question_media_thumb.dart` | 48 × 48 миниатюра вопроса на обороте |

Разбиение можно укрупнить: минимум 4 файла (`classic_study_screen.dart` с
header/stage/dock, `classic_study_card.dart`, `classic_rating_dock.dart`,
`classic_study_tokens.dart`). Дробить без необходимости не надо; главное —
не менять общие компоненты.

### 2.2. Изменяемые

| Файл | Что |
|---|---|
| `lib/ui/review/review_session_screen.dart` | `build`/`_buildBody`: classic header/stage/dock вместо `ReviewSessionAppBar` + `SessionProgressStrip` + `ReviewCardView`/`ReviewToolbar`; та же загрузка/ошибка/пусто/время/engine; `_reveal/_rate/_undo/_confirmExit/_retry` не меняются |
| `lib/ui/cards/content/card_content_view.dart` | **обратно совместимые** параметры `questionTextAlign`/`answerTextAlign` (default — текущее поведение) и, если нужно, `revealMediaOnAnswer`; «Лента»/«Тренировка» не меняют вид |
| `lib/ui/cards/content/card_image_view.dart` | без изменения API; использовать существующий fullscreen; при необходимости выделить `CardImageTapTarget` / счётчик для галереи |
| `lib/ui/theme/app_tokens.dart` | no global palette change; при необходимости expose `AppShadows.cardSoft`? Лучше токены classic в отдельном файле |
| `lib/ui/theme/app_typography.dart` | добавить `classicQuestion`, `classicAnswer`, `classicEcho`, `classicCaption`, `classicRatingLabel`, `classicRatingInterval` (локальные, как `deck*`) |
| `lib/l10n/app_ru.arb` + generated | новые ключи: `classicQuestionLabel`, `classicAnswerLabel`, `classicRevealHint`, `classicRemainingCards(count)`, `classicRatePrompt`, `classicScrollHint`, `classicImageOpen`, `classicImageCount`, `classicLastCard`, `classicUndo`, и т. п.; переиспользовать `ratingAgain/Hard/Good/Easy`, интервалы |
| `tool/screenshots/classic_audit_test.dart` | аудит уже есть; добавить states новой концепции не в CI |
| `journal/STATE.md` | запись о дизайне и следующем шаге |

### 2.3. Что **не** трогаем

- `lib/ui/review/session_card.dart` — «Лента»/«Тренировка»/тесты.
- `lib/ui/review/review_card_view.dart` — practice.
- `lib/ui/review/review_toolbar.dart` — practice.
- `lib/ui/review/review_chrome.dart` — общий app bar/empty/error/completed;
  изменения диалога выхода — только если добавим optional tone и тесты для
  feed/practice (см. §8).
- `lib/ui/review/feed_session_screen.dart`, `practice_session_screen.dart`.
- `lib/domain/**`, `lib/data/**`, `lib/api/**`, `pubspec.yaml`.

---

## 3. Пошаговый план (TDD)

### Шаг 0. Решения и ADR (до кода)

- Утвердить B+ и высоты 500/640/158.
- Решить **интервалы**: показывать (ADR-045 обновить) или нет. В плане ниже
  интервалы — опция `showIntervals`, включаемая только после решения.
- Решить **миниатюру изображения вопроса** на обороте.
- Решить **headline clamp** при 150 %.
- Зафиксировать: диалог выхода / sheet «Почему?» — в этой итерации или
  отдельной. Если в этой, тесты feed/practice обязательны.

**Артефакт:** ADR-078 «Classic study screen: B+ composition and motion» (новая
запись после утверждения). В ADR зафиксировать отказ от глобальной панели
оценок в карточке, fixed stage, интервалы (если да), ответ с миниатюрой.

### Шаг 1. Токены и типографика

**Тесты (red):**
- `test/widget/review/classic_study_tokens_test.dart`:
  - контраст: text `#252A35`/canvas, secondary `#646B78`/paper, white/good,
    mint/easy, error/again, track — ≥4,5:1 для текста и ≥3:1 для границ;
  - светлая/тёмная пары;
  - размеры 500/640/158 и радиусы.
- `AppTypography` unit: Manrope вопрос, Inter ответ; 31/42, 22/33,
  17/24, 14/18, 13/16; нет кеглей <13 (кроме caps/интервалов? — по решению;
  целевой минимум 12).

**Реализация:** `classic_study_tokens.dart` (или локальные функции в
`classic_study_theme.dart`), токены типографики; без глобальных изменений.

> **Минимум кегля.** В PNG второстепенные caps/интервалы нарисованы 11–12 px
> как графический приём Friendly Premium. В коде проект запрещает кегли ниже
> 13 (`AppTypography.caption`), поэтому в реализации поднимаем их до 13 px и
> подтверждаем тестом 2 × 2 / 150 %, что подписи и интервалы не обрезаются.
> Это осознанное расхождение макета и реализации в пользу доступности;
> визуальная приёмка должна это подтвердить.

### Шаг 2. Header и прогресс

**Тесты:**
- `classic_study_header_test.dart`:
  - высота 56 + 18; close 44; title ellipsis, tooltip;
  - counter tabular; undo/why появляются только при доступности;
  - 9 сегментов при total ≤12; continuous при >12;
  - текущий сегмент соответствует `ratedCount + 1`; semantics label;
  - 360/390/430, 130/150 %; нет overflow, title не перекрывает counter.
- Widget test на интеграцию: экран всё ещё вызывает `_confirmExit`, undo.

**Реализация:** `ClassicStudyHeader`, `ClassicProgressSegments`; в
`review_session_screen.dart` заменить общий AppBar только для classic.
`showClose`/`undoEnabled`/`whyExcerpt` логика сохраняется.

### Шаг 3. Stage и card surface (без flip)

**Тесты:**
- `classic_study_stage_test.dart`:
  - ширина 350 на 390, 320 на 360, 390 на 430;
  - card 500/640, dock 158, safe area, no overflow;
  - контент не выходит за ClipRRect;
  - доля экрана и отсутствие «пустого контейнера» — измерение content rect.

**Реализация:** `ClassicStudyStage`, `ClassicStudyCard` (пока без flip):
поверхность, тень снаружи, двойной `ClipRRect`, `RepaintBoundary`.

### Шаг 4. Question face

**Тесты:**
- `classic_question_face_test.dart`:
  - label 12/13, вопрос 31/42;
  - короткий вопрос центрируется; длинный — start, scroll при переполнении;
  - 130/150 %: headline clamp; слова не рвутся посередине (тест на
    `RenderParagraph` / переносы: для тестовой строки нет строки без пробела
    длиннее ширины? Практически — проверка `didExceedMaxLines` и переносов);
  - `CardContentView`/LaTeX/cloze сохранены;
  - изображение 400/340, `BoxFit.contain`, tap-open; image-only.
- Golden 390/360 (tag `golden`).

**Реализация:** `ClassicQuestionFace`; `CardContentView` с `questionStyle` и
opt-in alignment; никаких raw `Text(card.front)`.

### Шаг 5. Answer face

**Тесты:**
- `classic_answer_face_test.dart`:
  - recap 17/24, answer 22/33; divider/labels;
  - длинный ответ: scroll, scrollbar, fade; ничего не уходит под dock;
  - question media thumb 48, tap fullscreen; occlusion не ломается;
  - формулы; несколько изображений; image-only;
  - 150 % — inner scroll, не overflow; `maxScrollExtent > 0` только при
    необходимости.
- Golden 390 (short/long/formula/image).

**Реализация:** `ClassicAnswerFace`, `ClassicScrollBody`,
`ClassicQuestionMediaThumb`; `CardContentView` с `answerStyle`; LaTeX через
существующий `LatexText`.

### Шаг 6. Control dock и оценки

**Тесты:**
- `classic_control_dock_test.dart`:
  - fixed height 158, reveal/ratings swap без сдвига карточки;
  - question: primary 52, «Ответ скрыт», «Осталось N» (ICU 1/2/5);
  - answer: 2 × 2, 58 px, labels 14/18, intervals 13/16 (если включены),
    цели ≥44, цвета/hierarchy, focus/pressed/disabled;
  - 4 кнопки не одинаково яркие: good primary, easy mint, hard neutral,
    again error-soft; `FittedBox` отсутствует; labels не обрезаны;
  - 150 %: 2 × 2, растёт высота, все подписи видны, интервалы не обрезаны;
  - callbacks: `Rating.again/hard/good/easy` в правильном порядке.
- Integration: оценка пишется через `ReviewSessionEngine.rate`, FSRS
  не пересчитывается в UI; undo.
- Golden 390 question/answer/rating.

**Реализация:** `ClassicControlDock`, `ClassicRatingDock`,
`ClassicRatingButton`; `AnimatedSwitcher` 160 мс; `state.preview` (если
интервалы разрешены); busy блокирует; haptics остаются в screen.

### Шаг 7. Переворот и движение

**Тесты:**
- `classic_flip_test.dart`:
  - 320 мс; в середине сторона меняется; текст не зеркальный;
  - размеры карточки до/после одинаковы (500/640);
  - тень не исчезает (проверка decoration);
  - dock не двигается;
  - reduced motion — мгновенно; `pump` + `pump(320ms)`, не `pumpAndSettle`;
  - 3 кадра (0, 0.5, 1) — no overflow.
- Performance smoke: side face built once; `RepaintBoundary`; no setState per
  frame.

**Реализация:** `ClassicStudyCard` flip по образцу `_SessionCardState`, но:
тень снаружи, constant size, crossfade 40–60 мс, панель оценок вне карточки.
`SessionCard` не менять.

### Шаг 8. Изображения и длинный контент

**Тесты:**
- `classic_images_test.dart`: portrait/landscape, 1/2/3, image-only, text+image,
  error/retry, fullscreen, `cacheWidth`, 360/150 %.
- `classic_long_content_test.dart`: 600/1200/3000 символов; scroll only when
  needed; ratings visible; reveal resets scroll; no bleed.
- `classic_formula_test.dart`: inline/block, `$` not visible, 150 %,
  formula wider than column → horizontal scroll, no overflow.

**Реализация:** image gallery/pager, question thumb, scroll body; use existing
`CardImageView`/fullscreen; no placeholder images.

### Шаг 9. Состояния, диалоги, адаптив

- Loading skeleton под новую сетку.
- Error/empty/limit/time-up — существующие, только токены; тесты.
- Exit dialog: optional classic tone (safe primary, danger text); feed/practice
  unchanged; tests for all three call sites.
- «Почему?»: `CardText` for excerpt (if in scope); test raw `$` absent.
- ≥760 desktop: card 760–880, image side-by-side; 4-column ratings or 2 × 2 at
  150 %; test at 1280 × 800.
- 360/390/430 × 1.0/1.3/1.5; safe areas; no overflow.
- Orientation/height 800; keyboard; system back; PopScope.
- Progress >12 fallback.

### Шаг 10. Verify и артефакты

1. `fvm dart format lib test tool integration_test` (write) + set-exit check.
2. `fvm flutter analyze --no-pub` — 0.
3. `fvm flutter test --no-pub --exclude-tags golden,live` — all green.
4. Coverage `fvm dart run tool/coverage_check.dart --min=80`.
5. `fvm flutter test tool/screenshots/classic_redesign_test.dart --update-goldens`
   — 360/390/430, states, 130/150, desktop; PNG в
   `Redesign/implementation/classic/screenshots/`.
6. Full app smoke (Windows) or widget integration route.
7. Update `journal/STATE.md`, DESIGN_REVIEW status, README.
8. Stop for visual approval before push (AGENTS: push only at end and by
   confirmation). Do not push without owner.

---

## 4. Компоненты: контракты

### 4.1. `ClassicStudyHeader`

```dart
ClassicStudyHeader(
  deckName: String?,
  current: int,
  total: int,
  undoEnabled: bool,
  onUndo: VoidCallback,
  whyExcerpt: String?,
  onClose: VoidCallback,
  onWhy: VoidCallback?,
)
```

- `PreferredSize` 74 px; no bottom border.
- `Semantics` for counter/progress.
- optional icons; no dead buttons.
- title ellipsis; tooltip full.

### 4.2. `ClassicStudyStage`

```dart
ClassicStudyStage(
  cardHeight: double, // 500/640
  card: Widget,
  dock: Widget,
  onTapCard: VoidCallback?,
)
```

- maxWidth 350; 20 px page padding; safe area; dock fixed.
- no nested scroll except card body.

### 4.3. `ClassicStudyCard`

```dart
ClassicStudyCard(
  front: Widget,
  back: Widget,
  revealed: bool,
  height: double,
  onTap: VoidCallback?,
  reduceMotion: bool,
  flipKey: Key?,
)
```

- constant size; shadow outside; 3D flip; crossfade at midpoint; reduced motion.
- no rating/actions inside.

### 4.4. `ClassicRatingDock`

```dart
ClassicRatingDock(
  enabled: bool,
  preview: Map<Rating, Duration>?,
  showIntervals: bool, // product gate
  onRating: ValueChanged<Rating>,
)
```

- 2 × 2, 58 px min, labels 14/18, intervals 13/16; `Semantics` order.
- primary good; other tones; disabled state; no FittedBox.

### 4.5. `ClassicControlDock`

```dart
ClassicControlDock(
  revealed: bool,
  current: int,
  total: int,
  remaining: int,
  onReveal: VoidCallback,
  ratingDock: Widget,
)
```

- fixed 158; meta; `AnimatedSwitcher`; no keyboard instructions on mobile.
- `remaining` plural via ARB.

### 4.6. `ClassicScrollBody`

- `ScrollController`; `NotificationListener<ScrollMetricsNotification>`;
- persistent scrollbar only when `maxScrollExtent > 0`; fade; hint;
- reset to 0 when face changes / new card; dispose.

---

## 5. Тест-план (сводка)

| Файл | Что проверяет |
|---|---|
| `test/unit/ui/classic_study_tokens_test.dart` | контраст, размеры, типографика |
| `test/widget/review/classic_study_header_test.dart` | header, progress, undo/why, 360/430, 150 % |
| `test/widget/review/classic_question_face_test.dart` | short/long, images, LaTeX, 150 % |
| `test/widget/review/classic_answer_face_test.dart` | recap/answer, scroll, mini-thumb, formulas |
| `test/widget/review/classic_control_dock_test.dart` | fixed dock, reveal/rate swap, remaining |
| `test/widget/review/classic_rating_dock_test.dart` | 2 × 2, colors, intervals, sizes, callbacks, 150 % |
| `test/widget/review/classic_flip_test.dart` | 320 ms, midpoint, shadow, size, reduced motion |
| `test/widget/review/classic_images_test.dart` | 1/2/3 images, portrait, image-only, fullscreen |
| `test/widget/review/classic_long_content_test.dart` | scroll only when needed, no bleed |
| `test/widget/review/classic_states_test.dart` | loading/error/empty/limit/time-up/desktop |
| `test/guards/classic_contrast_test.dart` | AA/3:1 guard |
| `test/widget/review/review_session_screen_test.dart` | существующие сценарии без регрессий |
| `test/widget/review/review_gates_test.dart` | клавиши/оценки/undo/FSRS не изменились |
| `test/integration/classic_session_flow_test.dart` | `reveal → rate → next`, `review_logs`/FSRS fake unchanged |
| `tool/screenshots/classic_redesign_test.dart` | PNG 19–25 состояний (не CI) |

**Golden:** tag `golden`; шрифты с кириллицей явно; генерировать/проверять на
Linux CI по правилам проекта. Не добавлять golden в CI в этом шаге, если
инфраструктура не готова; PNG для приёмки — локально.

**Нельзя:** удалять/ослаблять существующие тесты; менять ожидания
`ReviewQueue`, `FSRS`, `review_logs`; понижать coverage.

---

## 6. Сохраняемые функции (матрица)

| Функция | Где остаётся | Тест |
|---|---|---|
| Показать/скрыть ответ | `ReviewSessionEngine.reveal` | существующий + classic |
| 4 оценки и FSRS | `_rate`/`ReviewSessionEngine.rate` | `review_gates_test`, engine |
| Undo | `_undo`/`undo` | existing |
| Haptics | `_playHaptic`, `reviewHapticFor` | existing |
| Клавиши 1–4/пробел | `handleReviewSessionKey` | existing |
| Выход с диалогом | `_confirmExit` | existing |
| «Почему?» | `whyExcerpt`/sheet | existing + optional LaTeX |
| Дневные лимиты | `_load` | existing |
| Лимит минут | `_startBudgetTimer` | existing |
| Пусто/ошибка/загрузка | `_buildBody` | existing |
| Завершение/сводка | `ReviewCompletedView` | untouched |
| Изображения/fullscreen | `SessionMedia`/`CardImageView` | classic images |
| Occlusion | `CardContentView` | existing |
| Локаль ru/ARB | l10n | `ru_strings_test` |
| M3E/тема/contrast | theme | guards |

---

## 7. Риски и меры

| Риск | Вероятность | Мера |
|---|---|---|
| Сломать «Тренировку»/«Ленту» общими компонентами | высокая | новые classic-компоненты; `SessionCard`/`ReviewToolbar` не менять |
| Скачок размера карточки при перевороте | высокая | fixed 500/640; тест размеров до/после; док fixed |
| Длинный ответ не помещается / обрезается | высокая | inner scroll, fade, scrollbar; тесты 600/1200/3000; 150 % |
| 150 % ломает слова | высокая | headline clamp 1,0–1,15; body scroll; тест 360/390 |
| Оценки не помещаются | средняя | 2 × 2, label 14, no FittedBox; 150 % |
| Интервалы противоречат ADR-045 | высокая | решение владельца; `showIntervals` gate; без ADR не включать |
| Изображение вопроса теряется на обороте | средняя | миниатюра 48; product decision |
| Тень/3D дёргаются | средняя | shadow outside; crossfade; reduced motion; golden/frames |
| Прогресс неверно понят | средняя | current position semantics; label; test 1/N |
| Диалог выхода задел другие режимы | средняя | optional tone, tests feed/practice |
| Перегрузка header при undo+why+long deck | средняя | trailing 44, title ellipsis, tooltip; 360 test |
| Производительность изображений | средняя | existing cacheWidth/RepaintBoundary; no rebuild per frame |
| Тёмная тема | средняя | tokens + contrast guard + screenshot |
| Потеря фокуса клавиатуры после flip | низкая | FocusNode, test keyboard |

---

## 8. Открытые решения (стоп-гейт)

1. **Интервалы FSRS.** Показывать как secondary label? Если да — обновить
   ADR-045/SPEC и добавить `showIntervals`; если нет — удалить вторую строку из
   макетов до реализации. **Рекомендация:** да, потому что это смысл FSRS и
   запрос владельца; подписи действий остаются главными.
2. **Миниатюра вопроса на обороте.** Добавлять? Рекомендация: да, 48 × 48,
   tap fullscreen; иначе пользователь не проверит ответ по схеме.
3. **Headline clamp 150 %.** Рекомендация: `TextScaler` до 1,15 для display;
   body/ответ 1,5. Если владелец требует полный 1,5 — нужна типографическая
   альтернатива (hyphenation/другой перенос), которой нет в Flutter из коробки.
4. **Диалог выхода / sheet «Почему?».** В этой итерации или отдельно? Если в
   этой — тесты feed/practice и отдельный ADR на shared dialog.
5. **Сегменты >12 карточек.** Fallback continuous — согласовать.

---

## 9. Критерии приёмки

- [ ] Визуальная приёмка владельцем: 390 question/answer/image/long/rating,
      360, 430, 150 %.
- [ ] Карточка 500/640 не меняет размер при перевороте.
- [ ] Вопрос/ответ не выходят за карточку; нет raw `$…$`/`{{…}}`.
- [ ] Длинный контент прокручивается только при необходимости; оценки всегда
      доступны.
- [ ] Изображения: portrait/landscape/2–3/only; fullscreen; не меньше 140 px
      для сетки.
- [ ] 4 оценки: FSRS-маппинг, порядок, callbacks, haptics, undo, клавиши.
- [ ] 360/390/430 × 100/130/150 % — без overflow; words not broken mid-word
      (display clamp).
- [ ] Все прежние тесты зелёные; analyze 0; format 0; coverage ≥80 %.
- [ ] `git diff` не содержит `lib/domain`, `lib/data`, `lib/api`, БД, FSRS,
      feed/practice/completion.
- [ ] ADR-078 (или решение) и `journal/STATE.md` обновлены.
- [ ] Push — только после отдельного подтверждения.

---

## 10. Что делать после утверждения

1. Зафиксировать решения §8.
2. Создать ADR-078.
3. Красные тесты шагов 1–2 (токены, header) и отдельных коммитов.
4. Реализовать B+ итерациями: токены → header → stage/card → question →
   answer → dock/ratings → flip → images/formulas → states/adaptive.
5. Прогнать гейты, снять реальные PNG, обновить STATE, остановиться для
   визуальной приёмки. Не начинать push/релиз без подтверждения.
