# FEED-IMPLEMENTATION-PLAN — C+ · Visual Feed

**Статус:** план, не реализация. `lib/`, `test/`, `pubspec.yaml` не изменялись.
Начать реализацию можно только после утверждения концепции C+ и решений Q1–Q4.

Основание: [`DESIGN_REVIEW.md`](DESIGN_REVIEW.md). Концепция: **C+ / Visual Feed**
(композиция C, подсказки B, размер изображения A).

---

## 1. Текущая архитектура Feed Mode

```
FeedSessionScreen (lib/ui/review/feed_session_screen.dart, 696 строк)
  ├─ _load(): cardsByDeck | plan.cards → deckById → loadSessionMedia
  ├─ FeedSessionEngine (feed_session_engine.dart) — без FSRS
  ├─ _FeedHeader (56) + FeedProgressBar (44) + Expanded PageView
  │   ├─ PageScrollPhysics, itemCount total+1 (end page)
  │   ├─ каждая страница: Listener(onPointerSignal) → Center → SizedBox(cardWidth, cardHeight)
  │   └─ FeedCardView (feed_card_view.dart, 749 строк)
  │       ├─ _FeedFace: NeverScrollable SingleChildScrollView + overflow fade
  │       └─ AnimatedBuilder → Transform rotateY → RepaintBoundary(face)
  ├─ _FeedNavRail (≥1000 px), _FeedEndView, _FeedTimeUpView
  └─ ReviewLoadingView / ReviewLoadErrorView / ReviewEmptyView / ReviewPlanMissingView
```

Точные контракты — `DESIGN_REVIEW.md` §10. Бизнес-логика (`FeedSessionEngine`,
`loadSessionMedia`, маршруты, план конструктора, тайм-бюджет) **не меняется**.

---

## 2. Целевая архитектура C+

```
lib/ui/review/feed/
  feed_theme.dart          локальные токены C+ (canvas #F8F7F2, ink, mint, rail, type scale)
  feed_stage.dart          страница ленты: фон, шапка, рейка, карточка, позиция
  feed_card.dart           белый постер / мятный ответ, композиция вопроса и ответа
  feed_image_slot.dart     слот изображения 52–74 % высоты, contain, placeholder
  feed_progress_rail.dart  вертикальная рейка/сегменты, семантика, onSeek
  feed_hint.dart           «Тап — ответ · свайп ↑↓ — листать» / «Тап — вопрос…»
  feed_reader_sheet.dart   «Читать целиком» (showAppSheet, только здесь скролл)
  feed_chrome.dart         шапка, скелетон, ошибка, пусто, конец, тайм-аут
```

`feed_session_screen.dart` остаётся оркестратором (загрузка, PageView, колесо,
клавиатура, выход); представление выносится в `feed/`. `feed_card_view.dart`
заменяется на `feed_card.dart` + `feed_image_slot.dart` (старый файл можно
удалить после переноса тестов, но не в одном шаге).

`FeedProgressBar` (горизонтальные сегменты) сохраняется как fallback/desktop или
заменяется `FeedProgressRail` с теми же семантикой и `onSeek`; решается Q2.

### Что сохраняется как есть

- `FeedSessionEngine`, `buildBrowseQueue`, `prebuilt`, `visit`, `toggleRevealAt`;
- `loadSessionMedia`/`reloadSessionMedia`, `CardContentView`, `CardImageView`,
  `showCardImageFullscreen`, cloze/LaTeX/occlusion;
- маршруты, `PopScope`, `confirmReviewExit`, `SessionExitKind.feed`, тайм-бюджет;
- `feed_keyboard.dart`, `PageView` + `PageScrollPhysics`, `pointerSignalResolver`;
- `ReviewLoadingView`/`ReviewLoadErrorView`/`ReviewEmptyView` (можно обернуть в
  feed-скелетон, но не менять их контракт).

### Что перерабатывается

- композиция страницы: C-постер, рейка, счётчик, мятный ответ;
- изображение: единый feed-слот, предзагрузка, placeholder;
- переворот: предзагрузка обеих сторон, кросс-фейд, постоянная тень;
- длинный текст: градиент + лист, без вложенного скролла;
- конец/загрузка/ошибка: в визуальном языке C+;
- типографика/токены: локальные feed-токены, Manrope/Inter, мята.

---

## 3. Как исправляются проблемы

### 3.1. «Похоже на классику»

- C-постер: другой ритм (индекс, водяной «?», рейка, крупная типографика),
  мятный ответ, круглая кнопка вместо full-width primary.
- Фон `#F8F7F2`, Manrope 36/48 вопрос, мята; не копировать шапку/прогресс
  классики.
- Убрать full-width кнопку «Показать ответ» с карточки: тап + подсказка +
  круглая кнопка.
- Classic Mode не трогать; feed-токены локальные (`AppColors.feed*`,
  `AppTypography.feed*`), глобальную палитру не менять.

### 3.2. «Маленькие изображения»

Причина: feed использует `CardImageBudget.side` (42 %), классика B+ — 400 px;
legacy-паритет-тест сравнивал не с B+.

Решение:

1. Новый `FeedImageSlot`:
   - `mediaHeight = clamp(cardHeight * 0.56, 300, cardHeight * 0.74)`;
   - ширина — 100 % карточки; `BoxFit.contain`; фактические пропорции;
   - для ответа с фото — 52–56 % (чтобы остался текст), для вопроса — до 74 %;
   - никогда не уменьшать фото ради компактности; текст переносится ниже.
2. Предзагрузка: `precacheImage` для фото текущей, следующей и **обеих сторон**
   текущей карточки; `cacheWidth` по слоту × DPR; `gaplessPlayback`.
3. Placeholder: нейтральная поверхность карточки + скелетон, без «прыжка»
   композиции; ошибка — существующий `_ImageErrorState` с повтором.
4. Паритет-тест обновить: сравнивать с `ClassicStudyCard` (B+), а не только с
   legacy `ReviewCardView`; порог — feed ≥ 85 % высоты фото классики на телефоне
   (целевое 100–110 % для C-слота).
5. Не обрезать (`cover` запрещён для пользовательских изображений); не
   апскейлить; не менять качество файла.

### 3.3. «Карточка исчезает»

- Инвариант: в любой момент после settle на экране карточка `state.index`;
  `PageController.page` синхронизирован с `_visibleIndex`; после `onPageChanged`
  `engine.visit(index)`.
- Не вкладывать вертикальный `Scrollable` в страницу; внутренний скролл только
  `NeverScrollableScrollPhysics`; длинный текст — лист.
- Колесо: один аккумулятор, порог 40, сброс 220 мс; событие забирается
  `pointerSignalResolver` внутри страницы.
- `pageHeight` — из `LayoutBuilder`/доступной высоты, не `MediaQuery.size.height`;
  учитывать safe area.
- Тесты: fling/wheel/keyboard/rail/resize/rapid; проверять, что после каждого
  перехода на экране есть `FeedCardView` с ожидаемым текстом, а не пустой кадр.
- Guard: `PageController.hasClients` перед `animateToPage`; отмена `_animating`
  в `finally`; никаких `setState` после dispose (`mounted`).

### 3.4. Переворот

- Обе стороны строятся заранее (question + answer) и лежат в `RepaintBoundary`;
  ответ с фото предзагружается до старта анимации.
- Сторона выбирается на 0.5 (edge-on), внешняя геометрия фиксирована; высота
  карточки не зависит от контента.
- Тень остаётся (или плавно меняется), не исчезает на все 280 мс.
- Кросс-фейд 60–80 мс у краёв, без резкой смены контента; `Transform` только
  двигает готовый растр; `AnimatedBuilder` не пересобирает `CardContentView`.
- Reduced motion — мгновенная смена стороны.
- Тесты: mid-flip (50 %), «на 400 мс фото на месте», размеры до/после равны,
  `RepaintBoundary` identity, отсутствие `setState` во время кадра, 150 %.

### 3.5. Тап и свайп

- Тап по карточке (включая текст) — toggle; повторный — вопрос.
- Свайп — только `PageView`; карточка не имеет собственного вертикального
  скролла; тап-слоп Flutter не даёт мелкому drag переключить.
- Тап по изображению: **решение Q1** — предлагается «на вопросе = раскрыть
  ответ, зум — кнопкой-раскрытием; на ответе = fullscreen». Иначе конфликт
  «тап по карточке» и «зум» сохраняется.
- Длинный текст: «Читать целиком» → лист; только лист скроллится.
- Подсказка жестов: на вопросе и ответе, короткая, не перекрывает контент;
  first-run можно показывать один раз (Q4).
- Кнопка «Показать ответ» убирается или становится вторичной круглой кнопкой;
  тап по карточке остаётся главным.

### 3.6. Длинный текст и лист

- В карточке — `Text` с maxLines/градиентом; определение переполнения через
  `TextPainter`/`ScrollMetrics` (не каждый кадр).
- «Читать целиком» — `showAppSheet` с `SingleChildScrollView`; заголовок,
  вопрос (приглушённо), ответ, изображения; закрытие возвращает ту же карточку.
- Никакого вложенного скролла в `PageView`; клавиатура/колесо не конфликтуют.

### 3.7. Конец, загрузка, ошибки

- Конец: C-постер «09», «Лента пройдена», «Просмотрено N карточек · колода»,
  «Расписание повторений не изменилось», primary «Готово»; рейка 9/9.
- Загрузка: скелетон C-карточки (белый постер, бледный индекс, 2–3 строки,
  нижняя полоса), не generic card.
- Ошибка: та же композиция + «Повторить»; пустая колода — C-пусто с действием
  «Назад»; план отсутствует; тайм-аут — постер с количеством.
- Не менять тексты ARB без необходимости; новые — только из ARB (`ru`).

---

## 4. C+ в деталях

### 4.1. Композиция

```
┌--------------------------------------------------┐ 390×844
│ ←   БИОЛОГИЯ КЛЕТКИ                     01 / 09  │ 56
│                                            •     │ rail 82…770
│ ┌----------------------------------------------┐ │
│ │ — ВОПРОС                              01    │ │ белая карточка
│ │                                              │ │ 14 / 22 поля
│ │  Что такое                                   │ │ Manrope 36/48
│ │  митохондрия?                                │ │
│ │                                              │ │
│ │  Тап по карточке — ответ          (eye 54)   │ │ низ
│ └----------------------------------------------┘ │
└--------------------------------------------------┘
```

- Карточка: `#FFFFFF`, radius 28, shadow `0 8px 26px rgba(37,42,53,.07)`,
  left 14/right 22 (место рейки), top 60, bottom 16.
- Рейка: 9 точек 6 px (active 10 + ring), линия 2 px `#ECEBE6`; семантика
  «1 из 9»; hit-зона 44 px, если Q2 = clickable.
- Типографика: Manrope 700 36/48 (−1 px), ответ Manrope 600 26/38; тело/подписи
  Inter 15/22, 12/16; caps 11/14 +0.1em; минимальный кегль 11.
- Мята: ответ `#E7F7F0`, label/text `#0F8A6B`; вопрос белый.
- Водяной «?»: Manrope 700 190 px `#F5F2EA`, скрывать при 130 %/360, если
  пересекается с текстом.
- Изображение: панель 600/768 (вопрос), 540/768 (ответ) — clamp; `contain`;
  белёсый фон только под изображением, не «рамка».
- Длинный текст: 17/30, max 500 px, градиент, нижняя полоса «Читать целиком».
- Кнопка: 54 px circle `#315DEB`, eye/arrow 22; на ответе — мята.
- Тень только одна; рамок нет (кроме 1 px у media, если нужно).

### 4.2. Состояния и переходы

| Состояние | Композиция | Анимация |
|---|---|---|
| Вопрос | белый постер, индекс, watermark, hint + circle | вход 200 мс fade/slide 8 px (reduced motion — нет) |
| Вопрос + фото | image 74 %, sheet внизу, вопрос 25/34 | изображение fade-in 180 мс, без layout shift |
| Ответ | мятный постер, label, 26/38, quote, hint | flip 280 мс, кросс-фейд 70 мс |
| Ответ + фото | image 54–56 %, sheet 20/30 | фото предзагружено |
| Длинный текст | 17/30, fade, read bar | лист 320 мс |
| Формула | `E₀=mc²` 60 px, mint rule, caption | без анимации |
| Переход | карточка сдвинута вверх/сжата, next card видна, rail 2 | PageView 240–280 мс, `Curves.easeOutCubic` |
| Конец | «09», title, count, note, Готово | fade 200 мс |

---

## 5. Файлы и изменения (после утверждения)

### Новые

- `lib/ui/review/feed/feed_theme.dart`
- `lib/ui/review/feed/feed_stage.dart`
- `lib/ui/review/feed/feed_card.dart`
- `lib/ui/review/feed/feed_image_slot.dart`
- `lib/ui/review/feed/feed_progress_rail.dart`
- `lib/ui/review/feed/feed_hint.dart`
- `lib/ui/review/feed/feed_reader_sheet.dart`
- `lib/ui/review/feed/feed_chrome.dart`
- `test/widget/review/feed/feed_redesign_test.dart`
- `test/widget/review/feed/feed_image_slot_test.dart`
- `test/widget/review/feed/feed_interaction_test.dart`
- `test/widget/review/feed/feed_animation_test.dart`
- `tool/screenshots/feed_redesign_test.dart`
- `docs/decisions/ADR-078-feed-redesign.md`

### Изменяемые

- `lib/ui/review/feed_session_screen.dart` — оркестратор, LayoutBuilder,
  rail, new stage, end/loading/error.
- `lib/ui/review/feed_card_view.dart` — заменить/делегировать; после переноса
  удалить или оставить shim на один релиз.
- `lib/ui/review/feed_progress_bar.dart` — fallback/desktop или замена.
- `lib/ui/review/feed_keyboard.dart` — без изменений (только тесты).
- `lib/l10n/app_ru.arb`, `app_localizations*.dart` — новые подсказки/строки.
- `lib/ui/theme/app_typography.dart` — локальные feed-токены (не глобальные).
- `test/widget/review/feed_*_test.dart`, `card_image_parity_test.dart`,
  `feed_flip_test.dart`, `feed_session_screen_test.dart` — обновить под C+.
- `test/integration/feed_session_flow_test.dart` — без изменения инварианта.

### Не трогать

`lib/ui/review/classic/**`, `review_session_screen.dart`, `session_card.dart`
(кроме общих `CardContentView`/`CardImageView`, если нужен необязательный
параметр), FSRS/домен/данные/БД/генерация/импорт/навигация/завершение сессии.

---

## 6. Тестовая матрица

| Группа | Кейсы |
|---|---|
| Рендер | 360/390/430 × вопрос/ответ/фото/ответ+фото/длинный/формула/переход/конец; 1280; 130/150 % |
| Изображения | portrait/landscape/multiple/empty/error; contain; без обрезки; `cacheWidth`; фото ответа на 400 мс уже на месте |
| Жесты | tap; double tap; small drag; fling up/down; wheel; keys; rail seek; resize; rapid swipes; no blank |
| Переворот | mid-flip 50 %; размеры до/после; тень; RepaintBoundary; reduced motion; 150 % |
| Длинный текст | fade; «Читать целиком»; лист скроллится; лента под листом не листается; возврат |
| Конец/состояния | конец; loading; error+retry; empty; plan missing; time-up; exit dialog |
| Инварианты | no `review_logs`, no `due`/`fsrs_json` change; all non-suspended; plan order; reveal per card |
| Доступность | семантика «1 из 9», изображение, кнопки ≥44; контраст; ru; text scale |
| Guard | no raw `Text(front/back)`; `flutter analyze` 0; format; coverage ≥80 |
| Golden/audit | `feed_redesign_test.dart` 32+ рендеров, тег `golden`, не CI |

---

## 7. Риски и смягчение

| Риск | Смягчение |
|---|---|
| Декодирование фото на кадр позже | `precacheImage` текущей/следующей/ответа, placeholder без layout shift, `cacheWidth` |
| Конфликт тапа по фото и раскрытия | Q1: явное решение; кнопка-раскрытие зума; тест |
| Потеря кликабельного прогресса | Q2: рейка с 44 px зонами или fallback-сегменты; `onSeek` сохраняется |
| 150 % ломает постер | скрывать watermark/index/рейку, крупный кегль, перенос; тесты |
| Safe area/высота | `LayoutBuilder` + `MediaQuery.padding`, не `size.height` |
| Длинный текст/лист | только лист скроллится; `NeverScrollable` в карточке; тест |
| Производительность | RepaintBoundary, один Transform, без setState на кадр, `cacheWidth` |
| Classic/общие компоненты | feed-компоненты локальные; `CardContentView` не менять без необходимости |
| Тёмная тема | производные feed-токены; приёмка светлая; отдельный срез |
| Stitch ≠ Flutter | эталон 390; 360/430/130–150 — Flutter-рендеры, отчёт |

---

## 8. Критерии приёмки

1. C+ воспроизведён на 360/390/430 и 130/150 % без обрезки/перекрытий.
2. Изображение ≥ 85 % высоты фото классики B+ на телефоне (цель 100–110 %),
   без обрезки и повторного декодирования на перевороте.
3. Тап/повторный тап/свайп/колесо/клавиши/рейка работают; после settle всегда
   видима карточка `state.index`.
4. Ответ показывает только ответ; длинный текст открывается листом.
5. Переворот без исчезновения тени, скачков размера и «доезжающего» фото.
6. Конец/loading/error/empty — в языке C+, без мёртвых действий.
7. Все контракты §10 DESIGN_REVIEW сохранены; Classic/FSRS не изменены.
8. `flutter analyze` 0; `flutter test --exclude-tags golden,live` зелёный;
   coverage ≥ 80; format 0 changed; audit-харнесс зелёный.

---

## 9. Открытые решения (нужны до кода)

- **Q1.** Тап по изображению: (a) раскрыть ответ + отдельная кнопка зума
  (рекомендуется), (b) сохранить fullscreen, (c) на ответе fullscreen, на
  вопросе раскрытие.
- **Q2.** Прогресс: (a) вертикальная рейка с 44 px hit-зонами и `onSeek`
  (рекомендуется, сохраняет функцию), (b) рейка декоративна, кликабелен только
  счётчик, (c) горизонтальные сегменты B вместо рейки.
- **Q3.** Водяной «?» и индекс: скрывать при 130 %/360 или показывать всегда
  (риск пересечения).
- **Q4.** Подсказка жестов: на каждой карточке или только first-run/после
  бездействия.
- **Q5.** Тень при перевороте: постоянная или плавное затухание до 40 %.
- **Q6.** Нужен ли отдельный «feed-скелетон» вместо `ReviewLoadingView` (рекомендуется).

---

## 10. Порядок работ (TDD, после утверждения)

1. ADR-078 + Q1–Q6; зафиксировать контракты/границы.
2. Токены/типографика feed + guard контраста.
3. `FeedImageSlot` + предзагрузка + тесты паритета с `ClassicStudyCard`.
4. `FeedCard`/`FeedStage` (вопрос/ответ/фото/формула) + golden-аудит.
5. Переворот (обе стороны, кросс-фейд, тень) + тесты.
6. Длинный текст/лист; loading/error/empty/end.
7. Рейка/прогресс/жесты/клавиатура/колесо; фикс исчезновения.
8. 360/430/130–150/safe area; полировка; скриншоты; отчёт; STOP GATE.
