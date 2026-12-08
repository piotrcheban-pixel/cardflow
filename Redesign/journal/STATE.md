# STATE — Redesign-01: главная страница CardFlow «Мои колоды» (Google Stitch)

## 2026-12-06 — CF-40 · Адресация изображений в предпросмотре

**Статус.** **fixed**; ветка `main`, HEAD `c00a46b` не менялся; коммитов/push
нет; дерево REDESIGN-04…30 и CF-39 сохранено. STOP GATE: новая волна не
начата.

**Причина.** `_PreviewSide` → `onRemoveImage(question, imageIndex)` /
`onReplaceImage(question, imageIndex)`; `_removeImage`/`_replaceImage` читали
`_cards[index]`, то есть индекс изображения использовался как индекс карточки.
Кнопки «добавить» и иконка «Заменить» в шапке передавали `(…, 0)` и всегда
адресовали карточку 0. На карточке 0 индексы совпадают — дефект маскировался;
у N > 0 первое изображение правила карточка 0 (при `imageIndex >= _cards.length`
— `RangeError`).

**Исправление.** `_EditableCard.id` — стабильная идентичность (переживает
`_rebuildCards(merge: true)`); изображение адресуется объектом
`GeneratedCardImage` (`identical`), сторона — `question`. Callback-и
типизированы именованными параметрами `cardId`/`question`/`image`, где
`image == null` — добавление. После `await` пикера цель ищется по `cardId` и
объекту; устаревшая карточка/изображение → безопасная отмена (без fallback на
0 и без дописывания в конец). UI передаёт `card.id` и объект изображения.
Схема БД/`media_json`, FSRS, `review_logs`, генерация и Study не менялись.

**Проверки.** RED — 14 failed / 5 passed; GREEN — 20 widget (матрица 0/1/2/
последняя, вопрос/ответ, 1/3/5/12 карточек, отмена/ошибка/сбой импорта, async
×3) + 3 persistence (Drift + MediaStore, повторное чтение, переоткрытие файловой
БД); связанные наборы — 292 passed; полный `fvm flutter test --no-pub` —
**4358 passed + 4 skipped, 0 failed** (exit 0); `analyze` — No issues;
`dart format` — 0 changed. Скриншоты
«до/после» — `Redesign/audit/final/cf40/`; отчёт —
`Redesign/audit/final/CF40_IMAGE_TARGET_FIX.md`;
`ISSUES_REGISTER.md`/`REGRESSIONS.md` обновлены.

## 2026-12-06 — CF-39 · «Почему?»: восстановлен source anchor

**Статус.** **fixed**; ветка `main`, HEAD `c00a46b` не менялся; коммитов/push
нет; дерево REDESIGN-04…30 сохранено. STOP GATE: CF-40 не начат.

**Причина.** Действие в предпросмотре показывалось при
`sourceAnchorText != null`, но поле заполнял только снятый с production
v3-пайплайн (`SourceAnchorResolver`, `ContentModel`); единственный
production-путь — P1/P2 → P4 → P5 (ADR-070/ADR-075) — хранил проверенную
цитату в `sourceExcerpt` и не переносил её в якорь. `_EditableCard.toCard`
терял поле, JSON черновика его не пишет (представление предпросмотра).

**Контракт.** SPEC A6.4/A8.4: «Почему?» активна при непустом `source_excerpt`
и показывает фрагмент исходника; нормализатор проверяет дословное вхождение
цитаты в материал и обнуляет неподтверждённую, `SourceProvenanceStage`
проверяет своё юнит. Якорь = проверенная цитата своего юнита; `sourceExcerpt`
и `sourceAnchorText` — не разные источники, а проверенная цитата и её
представление предпросмотра (не дублируются в БД).

**Исправление.** Новый доменный `lib/domain/generation/source_anchor_text.dart`
(`verifiedSourceAnchorText`, `sourceAnchorSectionOf`,
`withVerifiedSourceAnchor`): anchor — только дословная цитата своего юнита
(пробелы как A8.4), раздел — реальный заголовок `headingPath` (имя файла не
считается разделом). `GenerationPPathRunner._cardFromPayload` заполняет якорь
в P4; `_restoredCard` восстанавливает его при resume из сохранённой цитаты и
текста юнита плана. Prompt-only/сканы остаются без якоря. Предпросмотр:
`whySourceTextOf` (якорь, для старых карточек — `sourceExcerpt`) определяет
условие и текст листа; `toCard` больше не теряет поля. Схема БД и формат
черновика не менялись.

**Поведение.** Без подтверждённой цитаты кнопки нет, пустой лист не
открывается («Без источника» сохранена). Две карточки одного документа
получают свои фрагменты и разделы; старые черновики/карточки открываются с
той же цитатой.

**Проверки.** RED: 4 data-pipeline (null anchor в TXT/DOCX/PDF/resume) и 4 UI
(кнопки нет при проверенной цитате). GREEN: 23/23 новых (10 unit, 6
integration, 7 widget); связанные наборы — **2022 passed**; полный
`fvm flutter test --no-pub` — **4335 passed + 4 skipped, 0 failed**;
`analyze` — No issues; `dart format` — 0 changed. Рендеры —
`Redesign/audit/final/cf39/renders/`; отчёт —
`Redesign/audit/final/CF39_SOURCE_ANCHOR_FIX.md`;
`ISSUES_REGISTER.md`/`REGRESSIONS.md` обновлены.

## 2026-12-05 — REDESIGN-30 · Final Polish

**Статус.** Завершён; ветка `main`, HEAD `c00a46b` не менялся; коммитов/push
нет; дерево REDESIGN-04…29 сохранено. STOP GATE.

**Исправлено (presentation/UX-only).** P3-01 легенда завершения —
измеряемые 1–4 колонки, подпись переносится по словам без обрезки (дефект
воспроизводился OpenDyslexic 320×720@150 %: 148,6 px в ячейке 138 px). P3-02
подсказка дока — перенос по словам + адаптивная высота дока по числу строк
(320×150 %: 188 px, остальные сочетания — прежние 168 px, переворот сцену не
двигает). P3-03 H1 генерации — `AppPageHeader.wrapTitle` (без ellipsis,
3 строки на 320×150 %). P3-04 — отдельная строка ARB «Картинка добавлена».
P3-05 — «Без источника» по проверенной цитате `sourceExcerpt` (условие
`quoteRef == null` было истинно на каждой карточке: production-нормализатор
`quoteRef` не заполняет). P3-06 — `StudyResultsView` на системе завершения
(общий лист, мятная сцена, Manrope, закреплённые действия в листе). P3-07 —
мягкие края прокручиваемой формулы (24 px, только состояние C; короткие
формулы побайтно те же). P3-08/CF-41 — KPI главной на кеглях 1,15–1,24:
раскладка по измерению, подпись due переносится.

**AUD-18-04.** **obsolete / not applicable:** старого блока KPI нет
(REDESIGN-26 → `DeckStudySummary`); 320×150 % — ячейка 134 px, «ВСЕГО
КАРТОЧЕК» 90,5 px, разрыва нет. Старый код не правился.

**Stitch-отличия R26.** Due-блок 108 (в C 116), caps 11 px (10–11), «+» 48×48
(в C 56), верх первой карточки ~282–298 (в C 260) — проверены замерами R30:
минимальные зоны (≥48) соблюдены, ухудшения UX нет → **оставлены как есть**.

**Новые находки.** `CF-39` P3 — «Почему?» недостижима (`sourceAnchorText` не
заполняется); `CF-40` P2 — замена/удаление картинки у карточки N>0 правит
карточку 0. Зарегистрированы, в R30 не исправлялись (вне презентационных
границ этапа).

**Проверки.** +8 тестовых наборов (40 проверок); полный прогон, analyze,
format — в отчёте `Redesign/audit/final/REDESIGN_30_FINAL_POLISH.md` §10.
Рендеры «до/после» — `Redesign/audit/final/r30/`, харнесс — `tool/redesign30/`.

## 2026-12-05 — REDESIGN-29 · AUD-18-05 verification

**Статус.** Проверка завершена: адаптивная сетка метрик завершения корректна;
production-код не менялся; исправлено только объяснение в отчёте REDESIGN-23.
Ветка `main`, HEAD `c00a46b` не менялся; коммитов/push нет; дерево
REDESIGN-04…28 сохранено. STOP GATE.

**Факты.** «Пройдено» входит в `CompletionMetricsGrid` только в Classic Time
Up (в Classic complete метрики — «Уверенно», «Сложные», «Время»). На
320×720@130 % лист 288 px, ячейка 88 px; «Пройдено» 83,32 px, требуется
87,32 px, запас 4,68 px → 3 колонки, 1 строка. 84,6 px — требуемая ширина
«Уверенно» (80,60 + 4), а не ячейка; поэтому потенциального противоречия
`87,32 > 84,6` нет. На 320×150 — 2 колонки; 360/390@150 — 3.

**Проверки.** Unit 25/25, widget 17/17 (+5 unit и +3 widget: Time Up
320×130/150, матрица 5 сочетаний, фактические ширина ячейки/подписи,
safety gap, число строк); `test/widget/review/` — 294/294; `analyze` — 0;
format — 0. PNG — `Redesign/audit/final/integration/audit29/`; отчёт —
`Redesign/audit/final/integration/AUD_18_05_VERIFICATION.md`;
`ISSUES_REGISTER.md`/`REGRESSIONS.md` обновлены. `AUD-18-04` и легенда
«Затрудняюсь» не затрагивались.

## 2026-12-05 — REDESIGN-28 · Возврат после глобального обучения

**Статус.** Завершено; ветка `main`, HEAD `c00a46b` не менялся; коммитов/push
нет; дерево REDESIGN-04…27 сохранено. STOP GATE.

**Причина.** Completion выводил origin из косвенного признака — наличия
`SessionPlan` (`plan == null ? deck : constructor`). `GlobalReviewPlanner`
передаёт глобальную очередь планом, поэтому после глобального обучения
показывался CTA «К конструктору». `context.pop()` уже возвращал на главную.

**Контракт.** Новый доменный `SessionOrigin { deck, constructor,
globalReview }`; `SessionPlan.origin` обязателен: `GlobalReviewPlanner` →
`globalReview`, `SessionBuilder.plan` → `constructor`, маршрут колоды →
`deck`. Completion выбирает CTA исчерпывающим `switch`; destination —
существующий стековый `context.pop()`. `SessionCompletionOrigin` — alias
доменного типа. БД/persisted-модели, FSRS, `review_logs`, очередь, лимиты и
статистика завершения не менялись.

**Поведение.** Глобально — «К колодам» → главная библиотеки; колода —
«К колоде» → своя колода; конструктор — «К конструктору» → конструктор;
Practice/Feed — прежние CTA и destinations. Визуально completion не менялся,
кроме правильного текста CTA.

**Файлы.** Production: `lib/domain/session/session_origin.dart` (new),
`session_plan.dart`, `session_builder.dart`, `lib/ui/decks/global_review.dart`,
`lib/ui/review/completion/session_completion_{data,view}.dart`,
`review_session_screen.dart`, `feed_session_screen.dart`,
`practice_session_screen.dart`, `lib/l10n/app_ru.arb` (+ gen-l10n).
Тесты: новый `test/widget/navigation/global_review_completion_test.dart`,
`session_completion_view_test`, `global_review_test`, `session_builder_test`,
`app_router_test`, review/feed screen tests; служебные harness-ы `tool/…`
(механическое обязательное поле origin). Документы: этот журнал,
`journal/STATE.md`, `ISSUES_REGISTER.md`; отчёт —
`Redesign/audit/final/completion_r28/REDESIGN_28_IMPLEMENTATION.md`.

**Проверка.** RED: «К колодам» найдено 0 при фактическом «К конструктору».
GREEN: новый набор 4/4; связанные 194/194; полный `flutter test` —
**All tests passed! +4259 ~4** (exit 0); `analyze` — 0; format 22 файлов —
0 changed. Реальные рендеры: `Redesign/audit/final/completion_r28/flutter/`
(18 PNG: 3 источника × phone/desktop × 100/150 % + цепочки completion→CTA→
destination) и `contact_sheet_cta.png`.

## 2026-12-05 — REDESIGN-26 · Реализация утверждённой C «Balanced Library»

**Статус.** Production-реализация завершена; ветка `main`, HEAD `c00a46b`
не менялся; коммитов/push нет; дерево REDESIGN-04…23 сохранено. STOP GATE.

**Сделано.**
1. **Шапка и сетка.** `AppTopHeader` — опциональные title/trailing/height;
   `AppShell` на главной отдаёт «Мои колоды» и создание (44 icon <640,
   FilledButton ≥640), `HomeChromeScope` гасит страничную шапку. `AppPageScaffold`
   получил `headerPadding: EdgeInsets.zero` для главной. `AppSizes.libraryContentWidth`
   считает реальную ширину после sidebar/rail/полей 20–24.
2. **Верх C.** `DeckStudySummary` (due 108×48 + 3 KPI; 360@100 % — одна строка;
   130–150 % — due full-width + 2–3 колонки KPI; 0 due — tint, без CTA).
3. **Сетка.** `deck_library_layout.dart`: 992→2×488, 1312→3×426,67,
   1632→4×396, 688/320→1; одиночная ≤720; 16 px gutter; архивная
   `deckGridColumns`/`AppDeckCardTile` не изменены.
4. **Карточка.** `DeckShowcaseCard` внутри переписана: монограмма, полное имя
   без ellipsis, дата, 3 счётчика, прогресс, outlined CTA/«Просмотр», меню;
   высота ~125–130 при 100 %, при 150 % — стек CTA/счётчиков; ключи сохранены.
5. **Фильтры.** `DeckFilterStrip` — `SingleChildScrollView` + Row, resolver
   вертикального колеса (страница не уезжает), ←/→ через Shortcuts/Actions,
   фокусируемая лента, fade/chevron, выбранный чип и offset сохраняются.
6. **Глобальное «Учить».** `GlobalReviewPlanner`: `cardsByDeck` всех активных
   колод → due-only → `ReviewQueue.build` (существующий порядок и reviewLimit)
   → `SessionPlan` → `/session/classic`; per-deck исследование не менялось;
   0 due/0 limit — без пустой сессии.
7. **Empty C.** Мобильный C (центрированный intro + AI) и desktop-C
   (intro + «С чего начать» + AI) с новыми ARB-строками; 800×600 — короткий
   верхний отступ, чтобы snackbar не перекрывал импорт.
8. **Тесты/рендеры.** Unit: `deck_library_layout_test` (2),
   `global_review_test` (3). Widget: `decks_r26_contract_test` (15); обновлены
   REDESIGN-04 контракты. 11 реальных PNG в
   `Redesign/audit/final/home/flutter/`; контактный лист. `analyze` 0 issues;
   полный `flutter test` — **All tests passed! +4242 ~4** (7:08).
9. **Ограничение.** После глобальной сессии существующий completion origin =
   `constructor` → CTA «К конструктору»; `SessionCompletionView` не менялся
   (вне границ R26). 0 due не включает новые карточки в глобальную кнопку.

**Отчёт.** `Redesign/audit/final/home/REDESIGN_26_IMPLEMENTATION.md`.

## 2026-12-05 — REDESIGN-25 · Главная: 3 концепции, 18 экранов (design only)

**Статус.** Design-only этап завершён; Flutter-код не менялся, реализация не начата.
Ветка `main`, HEAD `c00a46b` не менялся; коммитов/push нет; незакоммиченное дерево
REDESIGN-04…23 сохранено. STOP GATE.

**Сделано.**
1. Аудит текущей главной по коду (`decks_screen.dart`, `deck_showcase_card.dart`,
   `app_layout.dart`, `app_shell.dart`, `app_top_header.dart`, `app_tokens.dart`,
   `app_typography.dart`), SPEC A6.1/A6.2/A8.1–A8.5, журналам, ISSUES_REGISTER
   (CF-26/27/35/36, AUD-18-04) и интеграционному аудиту. Зафиксированы причины:
   сумма отступов шапки, равноправие 4 KPI, `Wrap` чипов 3+1, вертикальная карточка
   ≈265 px, `deckGridColumns` = 3 при ≥900 (325 px на 1280).
2. Созданы 3 принципиально разные концепции: A Compact Library (библиотека, 4 карточки
   на 360), B Study First (hero 37 + 3 карточки), C Balanced Library (due-блок 37 +
   компактная статистика + 3 карточки). Состояния 0/1/5 колод, 360×800 и 1280×800;
   точные рендеры, 6 контактных листов, адаптивные 320/390/430/800/1600 и 130/150 %.
3. Измерено: до первой карточки 252/300/260 px; карточка 127,6/138,3/127,2 px;
   на 1280 — 2 колонки 488 (все 5 видны), на 1600 — 3×427. Третья колонка на 1280
   отвергнута как 320 px (<360).
4. Stitch: новый проект `projects/1125964167983052639` и DS
   `assets/15306790612504950679`; 6 базовых экранов `generate_screen_from_text` +
   12 состояний `generate_variants` = 18 screen ID. Raw сохранены; точные
   360×800/1280×800 загружены в те же screen ID (`update_screen`), выборочная SHA-256
   сверка совпала. Старый проект/DS проверены и не перезаписаны.
5. Рекомендация — **C Balanced Library** (8,9/10) с переносами A (плотность карточки,
   4-позиционная статистика) и B (крупное «37» как вход в обучение); решение за
   владельцем.

**Артефакты.** `Redesign/audit/final/home/HOME_REDESIGN_CONCEPTS.md`,
`contact_sheet_{mobile,desktop,five_decks,current_vs_new,adaptation,stitch_raw}.png`,
`renders/` (18 + адаптивные), `stitch_raw/`, `stitch_html/`, `stitch_screens.json`,
`source/home.html`, `source/shot.js`, `source/make_sheets.py`.

**Ограничения.** Raw Stitch мобильный холст выше 800 (780×2004–2056); 1920/2560 —
правило формулы без отдельных PNG; dark/high-contrast/OpenDyslexic, loading/error/
provider banner/меню/лист режимов не проектировались; реальные устройства и кегль
>150 % не проверялись.

**Следующее действие.** Утверждение C (или A/B) и решений §9; затем REDESIGN-26.
До утверждения Flutter-код не менять.

## 2026-12-05 — REDESIGN-23 · Wave 1.3 · AUD-18-03 + AUD-18-05 fixed

**Статус.** Завершение сессии переработано одним владельцем общего
компонента: CTA «К колоде» всегда виден целиком (закреплён внутри листа,
прокручивается только тело), метрики завершения раскладываются измеряемыми
1–3 колонками. Ветка `main`, HEAD не менялся
(`c00a46bfd1d04c0acf02c38fde4c18b153545098`); коммитов/push нет; дерево
REDESIGN-04…22 сохранено, артефакты REDESIGN-20…22 не переписаны.

- **AUD-18-03.** RED: Classic на 320×720@150 % — `cta=(16,691)–(304,739)`,
  `bottom=739.0` при 720 (точные координаты аудита); дополнительно 320×130
  (`748`) и 800×600@100/130/150 (`617/702/732`). Фикс:
  `SessionCompletionSheet` с `pinnedCta` — hero фиксирован, лист `Expanded`,
  тело листа `SingleChildScrollView` (`completion-sheet-scroll`), CTA
  закреплён в белом листе над SafeArea. 18/18 сочетаний матрицы — CTA
  целиком в области экрана; на 320×150 прокручивается 161 px тела,
  на 800×600 — 33/118/148 px.
- **AUD-18-05.** RED: «Уверенно»/«Сложные» — 2 строки при 320×720@150 %
  (ячейка 88 px, подпись 92,38 px). Фикс:
  `completionLabelMinWidth`/`completionMetricColumns` —
  `TextPainter` в реальном `TextStyle`/`TextScaler`, ячейка ≥ самое длинное
  слово + 4 px. На 320×150 — 2 колонки; на 320×130 (84,6 ≤ 88), 360/390/430
  и 800/1280 — 3; все подписи одной строкой, значения/hints/порядок/семантика
  не менялись, ellipsis и уменьшение кегля не применялись.
- **Ветки сохранены.** Practice (без метрик) и Feed End
  (`allowSheetScroll: false`, внутри `PageView`) — прежние ветки; пиксельный
  паритет 0 изменённых пикселей (Practice 2 сценария, Feed End 3 сценария,
  Feed Time Up, non-compact 100 %). Ниже ~476 px высоты закрепление
  заменяется прежней прокруткой всей страницы.
- **Тесты.** `test/widget/review/session_completion_layout_test.dart` (14,
  включая production-проводку `ReviewSessionScreen` на 320×150) и
  `test/unit/ui/session_completion_layout_test.dart` (20). RED — 2 failed;
  GREEN — 34/34; полный прогон — **4222 passed + 4 skipped**, exit 0
  (+34 к 4188 + 4); `analyze` — 0; format — 0. Существующий
  `session_completion_view_test` не переписывался.
- **Артефакты.** `Redesign/audit/fixes/wave1/AUD-18-03-05/` — README,
  `screenshots/before|after` (15 + 15 PNG), contact sheet, геометрия
  `before/after` TSV, `pixel-diff.tsv`, RED/GREEN/полный/analyze/format/git.
  Harness — `tool/audit23/`.
- **Ограничения.** Нет fade/divider у границы прокрутки листа (на 320×150
  легенда обрезается по краю scroll-области, содержимое доступно прокруткой);
  легенда оценок по-прежнему `maxLines: 1`; окно ниже ~476 px — вне
  закреплённой компоновки; реальные устройства/тёмная тема не проверялись.
  `AUD-18-04` (KPI главной) не трогался — отдельный этап.

## 2026-12-05 — REDESIGN-22 · AUD-18-01 Refinement: R1/R2/R3 fixed

**Статус.** Refinement завершён: восстановлено действие «Отменить»
архивации, сообщение больше не перекрывает карточку в Classic/Practice/Feed,
сообщение доставляется в пустые состояния; adoption не очищает очередь
посторонних SnackBar. Ветка `main`, HEAD не менялся
(`c00a46bfd1d04c0acf02c38fde4c18b153545098`); коммитов/push нет; дерево
REDESIGN-04…21 сохранено, артефакты REDESIGN-21 не переписаны.

- **R1 Undo.** `AppMessageRelay` теперь хранит типизированное
  `AppMessage`/`AppMessageAction` (`UndoDeckArchiveAction(deckId)`) без
  `BuildContext`, callback-ов и UI-объектов. `SessionNotice` показывает
  кнопку «Отменить»; `SessionNoticeMixin.runSessionNoticeAction` вызывает
  `DeckRepository.unarchiveDeck` — ту же операцию, что снекбар до
  REDESIGN-21. Срок — 8 с (остаток от показа снекбара), повторное нажатие
  блокируется, крестик/истечение снимают действие, после успеха —
  `archiveRestoredMessage`; выполненное действие забывается
  (`AppMessageRelay.forget`), чтобы не «догнать» в следующей сессии.
- **R2 Card overlap.** Classic/Practice: notice — in-flow элемент `Column`
  между карточкой и доком; высота карточки пересчитывается после notice,
  потолок notice 40 % сцены, текст 4–6 строк с внутренней прокруткой. Feed:
  notice — отдельный `Column`-слот под PageView, выровнен по колонке
  карточки; PageView забирает остаток высоты. Flip, Feed-свайп и размеры
  карточек без сообщения не менялись. Геометрия: 6/6 сценариев
  `cardOverlap=true` до → 0 после; Feed также `dockOverlap=true` до →
  false после.
- **R3 Empty state.** `ReviewCompletionEmptyView` получил in-flow слот
  `notice`; Classic/Practice/Feed передают `buildSessionNotice()` в пустом
  состоянии. Возврат и повторный запуск не воспроизводят сообщение.
- **SnackBar isolation.** Убраны безусловные `clearSnackBars`/
  `removeCurrentSnackBar`: без сообщения messenger не трогается; с
  сообщением снимается только текущий снекбар и только если relay знает,
  что он виден (data-only флаг). Очередь посторонних SnackBar сохраняется.
- **Тесты.** +33: `test/unit/ui/app_message_relay_test.dart` (15),
  `session_undo_action_test` (8), `session_notice_card_overlap_test` (10),
  `session_notice_empty_state_test` (6),
  `session_snackbar_isolation_test` (4). RED — 23 failed / 2 passed;
  GREEN — 33/33, `test/widget/decks + review + study` — 627/627, полный
  прогон — **4188 passed + 4 skipped**, exit 0; analyze — 0; format — 0.
- **Артефакты.** `Redesign/audit/fixes/wave1/AUD-18-01-refinement/`:
  README, `screenshots/before|after` (9/11 PNG), contact sheet,
  `evidence/geometry-before|after.tsv` (включая undo 390×844 и
  320×720×150), RED/GREEN/полный/analyze/format/git. Harness —
  `tool/audit22/` (вне CI). `tool/audit18/`, `tool/audit19/` и
  `Redesign/audit/fixes/wave1/AUD-18-01/` не тронуты.
- **Ограничения.** 320×150 long notice: 4–6 строк + прокрутка, карточка
  сжимается и прокручивается; если чужой SnackBar оказался текущим, а
  сообщение relay ещё в очереди, публичный ScaffoldMessenger позволяет
  снять только текущий (очередь не очищается); реальные устройства/тёмная
  тема/нативные клавиатуры не проверялись.
- **Границы.** AUD-18-03/04/05, CF-07, completion/KPI не трогались.
  STOP GATE.

## 2026-12-05 — REDESIGN-21 · Wave 1.2: AUD-18-01 исправлен (Session Notice)

**Статус.** `AUD-18-01` — **fixed**: сообщение приложения больше не
перекрывает нижний док учебной сессии; оно показывается in-flow
`SessionNotice` над доком, кнопки остаются кликабельными. Ветка `main`,
HEAD не менялся (`c00a46bfd1d04c0acf02c38fde4c18b153545098`);
коммитов/push нет; накопленное дерево сохранено.

- **Причина.** Floating-снекбар живёт в корневом `ScaffoldMessenger` и
  переезжает через маршрут. Док Classic/Practice/Study — обычный ребёнок
  `body` (`ClassicStudyScene`/`StudyScene`), а не
  `Scaffold.bottomNavigationBar`, поэтому `Scaffold` ставит снекбар ровно
  поверх дока. RED на 390×844: `SnackBar=(0,774)–(390,844)`,
  «Показать ответ»=`(20,780)–(370,832)`, `overlap=true`,
  `revealedWhileSnackbar=false`.
- **Фикс.** `AppMessageRelay` (`lib/ui/components/app_message_relay.dart`) —
  одно активное сообщение (текст + момент + длительность, без контекста и
  таймеров); `showAppMessage`/`showArchivedUndoSnackbar`/уведомления старта
  вызывают `remember`; `SessionNoticeMixin` один раз в
  `didChangeDependencies` вызывает `takeActive`, `clearSnackBars` (синхронно)
  и `removeCurrentSnackBar` кадром позже (setState мессенджера во время
  build запрещён — подтверждено probe). `StudyScene` получил слот `notice`
  над доком с потолком 40 % высоты сцены; `SessionNotice` —
  `Semantics(liveRegion)`, текст без ellipsis (до 6 строк, дальше
  внутренняя прокрутка). Typing/Test/TrueFalse — `showSessionNotice`
  вместо `showAppMessage`; Match — миксин и notice в игровой сцене.
  Classic/Practice/Feed adoption получают автоматически, их layout не
  менялся; completion, FSRS/`review_logs`, правила ответов и маршруты не
  трогались.
- **Тесты.** `test/unit/ui/app_message_relay_test.dart` (10) и
  `test/widget/review/session_message_dock_test.dart` (22). RED — 18
  failed / 1 passed с сохранённой геометрией; GREEN — 22/22. Полный прогон —
  **4155 passed + 4 skipped (live)**, exit 0; `analyze` — **No issues
  found!**; format — 0.
- **Артефакты.** `Redesign/audit/fixes/wave1/AUD-18-01/`: README,
  `screenshots/before|after` (по 8 PNG), contact sheet,
  `evidence/geometry-before|after.tsv` (8/8 overlap до; 8/8 без overlap
  после), RED/GREEN/полный/analyze/format. Новый harness — `tool/audit19/`;
  `tool/audit18/` и AUD-18-02 не тронуты.
- **Ограничения.** Action «Отменить» архивации — только текстом (в notice;
  восстановление в «Архиве»); длинный текст в notice скроллится внутри
  6-строчной рамки; Classic/Practice/Feed остаются overlay (длинный текст
  может закрыть часть карточки, но не док); пустое состояние сессии notice
  не рисует; реальные устройства/тёмная тема/нативные клавиатуры не
  проверялись.
- **Границы.** AUD-18-03/04/05, completion/KPI и CF-07 не трогались.
  STOP GATE.

## 2026-12-05 — REDESIGN-20 · Wave 1.1: AUD-18-02 исправлен (LaTeX)

**Статус.** `AUD-18-02` — **fixed**: формула больше не выходит за карточку на
320 × 720 × 150 %. Ветка `main`, HEAD не менялся
(`c00a46bfd1d04c0acf02c38fde4c18b153545098`); коммитов/push нет; остальные
незакоммиченные изменения сохранены.

- **Причина.** Inline-формула — `Math.tex` в `WidgetSpan`; внутри `Text.rich`
  Flutter отдаёт `WidgetSpan`-ребёнку `maxWidth / textScaleFactor` (160 px при
  колонке 240 px и кегле 150 %), а естественная ширина формулы 169.9 px.
  `RenderLine` не переносит/не масштабирует выражение: `_overflow = 9.9 px`,
  правая часть радикала и дроби теряется. CF-07 (переносы) и размер карточки
  ни при чём; дефект общий для Classic/Practice/Feed/Study/cloze/вариантов.
- **Фикс.** `lib/ui/cards/content/math_formula_view.dart` — общий
  `MathFormulaView`: A — формула помещается (масштаб 1.0, отступов нет),
  B — превышение ≤ 10 % → уменьшение ровно до колонки (репро: 0.9417, кегль
  остаётся 141 % от базового), C — больше 10 % → локальная горизонтальная
  прокрутка при естественном размере (touch/мышь/Shift+колесо; жест по
  формуле не листает карточку). Измерение и раскладка — один проход
  (`RenderProxyBox`), без post-frame. Подключено в `latex_text.dart`
  (inline + display) и `latex_spans.dart`; `InlineLatexText`, `ClozeText`,
  `CardContentView` и экраны не менялись. `Math.texBreak` не используется;
  глобальный `TextScaler`, кегли, токены, ARB, зависимости не трогались.
- **Тесты.** `test/widget/cards/latex_overflow_test.dart` (19),
  `test/widget/review/classic_latex_overflow_test.dart` (5), +7 в
  `test/widget/study/study_mode_latex_test.dart`; RED-факты
  (`… by 9.9 / 272 / 181 / 31 / 72 / 48 px`; Study `603 / 314 / 159 px`)
  зафиксированы логами, GREEN — 41 тест, exit 0. Полный прогон —
  **4123 passed + 4 skipped (live)**, exit 0; `analyze` — 0; формат — 0.
- **Матрица.** 320×720 · 100/130/150, 360×800, 390×844, 430×932, 800×600,
  1280×800 — ни одного overflow; fitting-формулы (390/800/1280 × 100 %,
  320 × 100/130 %, 360 × 150 %) остались в масштабе 1.0. Паритет «после» vs
  «до» для fitting-кадров — 2–6 пикселей из 1–2 млн (max delta 2–8/255,
  субпиксельная растеризация из-за repaint-boundary прокрутки); репро-кадр
  отличается на 3.31 % — ровно область исправления.
- **Артефакты.** `Redesign/audit/fixes/wave1/AUD-18-02/`: README, `before/`
  (15 PNG с legacy-проводки; пять Classic-кадров байт-в-байт совпадают с
  `Redesign/audit/final/integration/screenshots/B_classic/…`), `after/`
  (15 PNG), `evidence/` (RED/GREEN/полный/analyze/формат/diff/git),
  `compare_*.png`, `contact_sheet_*`. Статус — `REGRESSIONS.md` §AUD-18-02.
- **Ограничения.** В C нет постоянного индикатора прокрутки (discoverability —
  компромисс плана); Feed и «Тест» на 320 × 150 из-за крупной типографики
  попадают в C (прокрутка при естественном размере), а не в B; nested
  auto-scale в cloze делит ширину на кегль дважды; cloze-пропуск с вложенными
  `{}` не поддерживается парсером (до задачи); тёмная тема/устройства/touch
  отдельно не рендерились — жесты покрыты widget-тестами.
- **Границы.** AUD-18-01/03/04/05, snackbar, completion и KPI не трогались;
  CF-07 остаётся deferred. STOP GATE.

## 2026-12-05 — REDESIGN-18: финальный интеграционный аудит (код не менялся)

**Статус.** Аудит всего редизайна после Wave 3 завершён, **STOP GATE**:
production-код, тесты, golden-файлы, БД, роуты не менялись; коммитов и push
нет. Вердикт — **CONDITIONALLY READY**. Отчёт —
`Redesign/audit/final/integration/FINAL_INTEGRATION_AUDIT.md`; регистр
находок — `REGRESSIONS.md` (AUD-18-01…10); индекс — `SCREENSHOT_INDEX.md`;
сводка прогонов — `TEST_SUMMARY.md`.

- **Числа.** 16 экранов + диалоги/листы + 4 состояния оболочки, 10 сквозных
  сценариев (81 проверка), 10 инвариантов, **389 реальных Flutter-рендеров**
  (320/360/390/430 × 100/130/150 %, 800 × 600, 1280 × 800, shell 640/1024/1600)
  на реальных шрифтах; из 358 матричных рендеров — **1** `overflow`.
- **Находки.** P1 — 1: `AUD-18-02` LaTeX-формула выходит за карточку на
  320 × 720 × 150 % (`RenderLine`, 9.9 px). P2 — 4: `AUD-18-01` плавающее
  сообщение перекрывает нижний док сессии (полное перекрытие по `Rect`, тап
  теряется), `AUD-18-03` CTA завершения Classic ниже сгиба на 320 × 150 %,
  `AUD-18-04` KPI «К повторению» рвётся по буквам, `AUD-18-05` метки метрик
  завершения рвутся по буквам. P3 — 5 (`AUD-18-06…10`: подсказка дока, H1
  генерации, текст «Картинка заменена» при добавлении, стиль итогов Study,
  недостижимая пометка «Без источника»). P0 — 0.
- **Проверки.** Полный прогон — **4092 passed + 1 skipped**, exit 0;
  `analyze` — **No issues found!**; `dart format tool/audit18` — 0 changed.
  Harness — `tool/audit18/` (только аудит, вне CI).
- **Инварианты подтверждены.** Лента не пишет `review_logs` и не меняет
  FSRS/`due`; Practice не трогает FSRS и пишет `mode='practice'`; двойное
  нажатие оценки — одна запись; отмена выхода сохраняет состояние; CTA
  завершения соответствует источнику; time-up блокирует оценки; CF-21 и
  скачок шапки Ленты не воспроизводятся.
- **Следующее действие.** Владельцу — утвердить приоритеты и план фиксов
  (`REGRESSIONS.md` + §10 отчёта). CF-07 остаётся **deferred** (NO-GO), в
  рамках аудита не трогался.

## 2026-12-05 — CF-07: Technical Spike завершён, NO-GO (переносы отложены)

**Статус.** CF-07 — **deferred** (отложено — известное ограничение):
исследование завершено, **NO-GO** для текущей реализации («U+00AD +
собственный painter» на Flutter 3.47.9 и собственные правила переноса без
словаря/паттернов). Переносы в текущей версии **не внедряются**; существующее
поведение сохранено, доступность и корректность текста не ухудшаются ради
визуального дефиса. Коммитов и push нет; production-код, тесты, golden-файлы и
Flutter SDK не менялись. Отчёт —
`Redesign/audit/final/CF07_TECHNICAL_SPIKE.md`; реестр —
`Redesign/audit/final/ISSUES_REGISTER.md` §CF-07 (статус `deferred`).

- **Почему NO-GO:** U+00AD создаёт перенос, но дефис не отображается; painter
  обрезан viewport-ом в 601 из 2039 переносов (29,5 %); собственные правила
  без словаря — precision 71,7 %, recall 88,4 %, недопустимые точки у 101 из
  153 слов; painter не покрывает WidgetSpan-сценарии LaTeX/cloze и убирает
  действие вложенной ссылки при accessibility override; штатный `Hyphens` —
  только в более поздней версии Flutter (3.50 недостаточен).
- **Дальше (не утверждено, не ТЗ):** Flutter с корректным резервом ширины
  дефиса → `Hyphens.manual` + U+00AD без painter → Liang-движок на проверенных
  словарях/паттернах → юридическая проверка лицензии источника →
  release-производительность и визуальная приёмка на реальных устройствах.
  Возврат к вопросу — отдельной задачей и отдельным решением владельца.
- **Артефакты:** `tool/cf07_spike/` (18 файлов),
  `Redesign/audit/final/cf07/` (100 файлов), отчёт — сохранены для будущего
  ADR; golden, экспериментальные тесты и логи не менялись.

## 2026-12-04 — REDESIGN-17 · Wave 3: CF-22 fixed (короткое содержимое Classic)

**Статус.** Wave 3: CF-16, CF-17 (4/4), CF-19, CF-20 и **CF-22 fixed**;
CF-07 — planned (ADR/spike), `StudyResultsView` — отдельный этап. Коммитов и
push нет; незакоммиченные изменения предыдущих редизайнов сохранены. Полный
прогон — **4092 passed + 1 skipped**, analyze 0, формат 0, Classic parity —
8/8 неизменных сценариев байт-в-байт.

### CF-22 (этот этап)

- Короткий текстовый вопрос/ответ Classic начинается под надзаголовком
  стороны: `shortContentTopInset = 32` (диапазон 24–32, Q6), сцена 500/640,
  док, переворот, анимации, изображения, LaTeX, cloze и Practice не менялись.
- Критерий — фактическая высота после раскладки: `top = 0` при переполнении,
  `slack / 2` при запасе < 64 (прежний центр), `32` при запасе ≥ 64.
  `RenderShiftedBox` в один проход раскладки, без прыжка из центра в верх.
- Флаг `anchorShortContent` включает только Classic; Practice — та же сцена
  без флага. Карточки с изображением/occlusion исключены (вариант A).
- RED: 12 тестов, 7 failed / 5 passed (assertion-level); GREEN 12/12 —
  зазор 32.0 px вместо 182 px (390×844, реальные рендеры); контракт критерия
  — 6 тестов (граница 2 × отступ, отсутствие скачка, переполнение, центр без
  флага).
- Регрессии: review/cards/study/feed 512/512; полный прогон 4092 + 1
  skipped; analyze 0; format 0. Пиксельная проверка: длинный вопрос/ответ,
  изображение, Practice ×3 и почти полная область 150 % — байт-в-байт;
  12 коротких сценариев изменились намеренно.
- Аудит: 20 PNG «после» (`audit/fixes/wave3/screenshots/cf22/`), 20 «до»
  (`audit/fixes/wave3/evidence/cf22/before/`), геометрия и parity — там же,
  contact sheets `contact_sheet_cf22_before_after.png` /
  `contact_sheet_cf22_matrix.png`.
- Отчёт: `Redesign/audit/fixes/wave3/CF22_IMPLEMENTATION_REPORT.md`.

## 2026-12-04 — REDESIGN-17 · Wave 3: Test, Typing и Match fixed (CF-17 3/4)

**Статус.** CF-16 fixed; CF-17 — **partial 3/4**: Test, Typing (принят
владельцем) и Match переведены на общий Study-каркас; True/False — pending.
Коммитов/push нет; незакоммиченные изменения предыдущих редизайнов сохранены.
Полный прогон — **4014 passed + 1 skipped**, analyze 0, формат 0, Classic
parity ниже шапки — 0 изменённых пикселей.

### Match (этот этап)

- Новый `lib/ui/study/match_grid.dart`: 2 колонки на 360/390/430 (включая
  360 × 150 %), 4 на 800×600, 5 на 1280×800; плитка 128–170 px; адаптивные
  отступы; кегль, при котором «Определение» не рвётся (OpenDyslexic).
- `match_screen.dart` на `ClassicStudyAppBar`/`StudyScene`: компактная
  статистика, mint-выбор/error-несовпадение, `ScrollController` + clamp
  после пары/роста окна, отмена тика и таймера ошибки при завершении,
  выходе и `dispose`, панель завершения (`SessionCompletionTheme` +
  `StudyActionDock`), шапка на итогах скрыта.
- Ключи `match-*` сохранены; ARB: +`matchDurationSeconds`,
  +`matchDurationMinutes`, +`matchTimeLabel`.
- Проверки: 42 новых теста (32 widget + 10 unit), 47 PNG Match, manifest 242,
  contact sheets `contact_sheet_match_{states,before_after}.png`.
  Отчёт: `Redesign/audit/fixes/wave3/MATCH_IMPLEMENTATION_REPORT.md`.

### Предыдущие этапы CF-17

- Test — `ClassicStudyAppBar`/`StudyScene`/feedback, 25 тестов, 49 PNG.
- Typing — поле/док/сравнение, 44 теста, 57 PNG; принят владельцем.
- True/False, CF-19/CF-20/CF-22/CF-07 — не начинались.

## 2026-12-04 — REDESIGN-17 · Wave 3 · Practice: CF-16 fixed

**Статус.** CF-16 реализован; порядок волны продолжается (Test → Typing →
Match → True/False → CF-19/CF-20 → CF-22 → GO/NO-GO CF-07). Коммитов/push
нет; незакоммиченные изменения предыдущих редизайнов сохранены. Отчёт:
`Redesign/audit/fixes/wave3/PRACTICE_IMPLEMENTATION_REPORT.md`.

### Что сделано

- **Шапка.** Practice на `ClassicStudyAppBar`: закрытие, центрированное
  «Тренировка», счётчик `rated+1 / total`, сегментный прогресс, undo/why,
  аддитивная кнопка «i» (`review-info`, лист `practiceSubtitle`).
  Classic не передаёт info — вид не изменился.
- **Сцена.** Новый `ClassicStudyScene` извлечён из Classic-экрана:
  `ClassicStudyCard` + `ClassicControlDock` + notice, те же размеры 500/640,
  док 168/48, `AnimatedSwitcher`, оценки после переворота (320 мс).
  Practice получает per-card `ScrollController` и ключ `practice-card`.
- **Док.** Оценки — 2 × 2 в `ClassicControlDock`, ключ `practice-reveal`;
  интервалы/FSRS не печатаются; движок, `practice`-журнал, undo, haptics и
  завершение не менялись.
- **Прогресс.** Позиция `1 / 4` → `2 / 4` + сегменты mint; `SessionProgressStrip`
  больше не используется Practice.

### Проверки

```text
Practice RED: 3 passed / 5 failed (ожидаемо)
Practice GREEN: 15 passed (8 новых + 7 существующих)
test/widget/review: 202 passed
review_session_flow: 3 passed
full: 3882 passed + 1 skipped, exit 0
analyze: No issues found!
format: 0 changed
```

**Classic parity:** сцена ниже шапки — 0 изменённых пикселей (max delta 0);
полное изображение 0,0913 % — только зона шапки (CF-02). Доказательство:
`evidence/classic-parity.txt`; «до/после» — `evidence/before/practice/` и
`screenshots/practice/`.

### Ограничения

CF-22 и CF-07 не входят в этот этап; image-golden placeholder; loading —
старый `ReviewLoadingView`; `practiceRatedLabel` не используется (ARB не
чистился); `SessionProgressStrip`/`ReviewToolbar` — legacy до Study.

### Следующее

CF-17, Test: RED общего каркаса (`StudyScene`, `StudyActionDock`,
`StudyFeedbackPanel`) + Test; затем минимальная реализация, GREEN, analyze,
визуальная проверка; далее Typing → Match → True/False.

## 2026-12-04 — REDESIGN-17 · Wave 3: аудит и план Practice/Study (код не менялся)

**Статус.** `CF-16`, `CF-17`, `CF-19`, `CF-20`, `CF-07` — planned;
`CF-22` — planned с гейтом владельца. Реализация не начата, STOP GATE.
Коммитов/push нет; незакоммиченные изменения предыдущих редизайнов
сохранены. Новые пути — `Redesign/audit/fixes/wave3/` и `tool/audit17/`.
Отчёт: `Redesign/audit/fixes/wave3/README.md`.

### Что сделано

- **Сверен состав волны.** В `FIX_PRIORITY_PLAN.md` Wave 3 — пункты 13–18:
  ровно `CF-16`, `CF-17`, `CF-19`, `CF-20`, `CF-22`, `CF-07` (все P2).
  `CF-21` — not reproduced; P3/QA — Wave 4, не входят. Зависимость
  Practice → Study (общий chrome); CF-07 — отдельный ADR.
- **Practice.** 65 реальных PNG. Подтверждён чужой каркас: `SessionCard` на
  всю высоту (~690 px vs Classic 500), серая рамка, оценки внутри нижней
  полосы, синяя полоса «оценено» вместо сегментов, шапка без счётчика.
  План: `ClassicStudyCard` + `ClassicControlDock` + Classic-шапка с optional
  info; прогресс `rated+1 / total`; движок не трогать. Аудит:
  `PRACTICE_AUDIT.md` (PA-01…PA-13).
- **Study-режимы.** 100+ PNG. Общие находки: пустота 330–380 px сверху
  (вертикальное центрирование), три разные обратной связи, действия в
  разных местах, кнопки ломаются на 150 % («Показать ответ», «Неверно»),
  diff «Ввода» нечитаем, сетка «Пар» на 360/150 — 1 колонка; итоги —
  «чужой» белый экран. План: общий каркас (`StudyScene`,
  `StudyActionDock`, `StudyFeedbackPanel`, Classic-шапка) при сохранении
  тел/ключей; `StudyResultsView` — только представление. Аудит:
  `STUDY_MODES_AUDIT.md` (SH/ST/TY/MA/VF/RS).
- **CF-19.** Раскрываемая рейка (collapsed 72 / expanded 200–208, toggle,
  Tooltip/Semantics; default collapsed, чтобы не ломать главную на 800).
- **CF-20.** Presentation-only: скрыть нулевые блоки изображений,
  компактная «Добавить изображение» (существующие ARB), «Без источника»
  только при наличии материалов.
- **CF-22.** Конфликт §10: менять Classic нельзя; рекомендуемый вариант A
  (top-anchor только текста, изображения/640 не трогать) — после отдельного
  «да».
- **CF-07.** Проблема шире Feed: Practice 130/150 % (100 % — для контраста), Study. На Flutter
  3.47.9 soft hyphen даёт перенос, но дефис не рисуется; `Hyphens` API
  появился позже (breaking change 2026-11-08). Рекомендация — spike D
  (своё soft hyphen + painter), E (upgrade) как enabler; зависимость не
  добавлять. ADR-черновик: `TYPOGRAPHY_ADR_PROPOSAL.md`.
- **Карта переиспользования.** `ClassicStudyCard`, `ClassicControlDock`,
  `ClassicProgressIndicator`, `ClassicStudyTheme`, `RatingButton`,
  `SessionCompletionView`/`ReviewCompletionEmptyView`, `AppActionBar`,
  `CardContentView`/`CardText`; аддитивные `info`/`revealKey`;
  новые — `StudyScene`/`StudyActionDock`/`StudyFeedbackPanel`/метрики.
  `COMPONENT_REUSE_MAP.md`.

### Проверки

```text
flutter test tool/audit17/shots_wave3_test.dart --update-goldens --tags golden
  25/25 групп, All tests passed; 167 PNG + 5 contact sheets
flutter analyze --no-pub            No issues found! (5.1 с)
dart format tool/audit17            0 changed
lib/test/pubspec.yaml               не изменялись (mtime-check)
```

Матрица: Practice — вопрос/ответ/прогресс/завершение/длинные слова/
изображение/формула/пусто/ошибка; Test — вопрос/ответ/итоги/пусто;
Typing — поле/верно/неверно/пусто; Match — начало/совпадение/ошибка/пусто;
VF — выбор/ответ/пусто; 360 × 800, 390 × 844, 430 × 932, 800 × 600,
1280 × 800; 100/130/150 %.

### Границы

Не менялись FSRS, `PracticeSessionEngine`, `StudySessionController`,
проверка ответов, БД, генерация, импорт, главная (контент), Classic B+
(кроме гейта CF-22), Feed C+, Completion C. P3 не тронуты. Existing
uncommitted worktree сохранён; reset/clean не выполнялись.

### Следующее действие

STOP GATE: утвердить план и Q1–Q12 (`WAVE3_IMPLEMENTATION_PLAN.md` §12).
После утверждения — этапы 0–12, красная фаза, Practice первой, Study по
одному режиму; CF-07 — после ADR/spike.

## 2026-12-04 — REDESIGN-16 · Wave 2: двенадцать P2 закрыты, CF-21 не воспроизведён

**Статус.** `CF-04`, `CF-05`, `CF-06`, `CF-08`–`CF-15`, `CF-18` — fixed;
`CF-21` — not reproduced (тело `Scaffold` уже выше панели, добавлен тест).
Wave 3 и последующие волны не начинались. Коммитов и push нет; 56 изменённых/
неотслеживаемых файлов предыдущих редизайнов сохранены. Отчёт:
`Redesign/audit/fixes/wave2/IMPLEMENTATION_REPORT.md`.

### Что сделано

- **CF-04.** `errorBuilder` → русский `RouteNotFoundScreen` (ARB
  `routeNotFoundTitle/Message/HomeAction`, «На главную» на `/`); сырой
  `GoException` и английская «Page Not Found» больше не показываются.
  Регрессия: `test/widget/navigation/route_not_found_test.dart` (5).
- **CF-05.** Вместо ряда чипов-обрезков: на <600 px и кегле ≥130 % —
  компактное меню активного раздела со всеми пятью полными названиями; на
  широком — чипы с подсказками прокрутки и минимальным подведением активной
  вкладки. Регрессия: `test/widget/settings/settings_nav_test.dart` (5);
  D22 обновлён (убран лишний `ensureVisible`, прокручивавший страницу до низа).
- **CF-06/CF-13.** «Прогресс изучения» (`Wrap`) и дата архивации (порог 360 px,
  перенос без ellipsis) читаются целиком. Регрессии:
  `deck_progress_test.dart` (5), `archive_date_test.dart` (4).
- **CF-08/CF-09/CF-10.** `GenerationSectionLabel` на `Wrap`; бейдж типа закреплён
  ещё в Wave 1; короткий AppBar-title на телефоне; строка «Изображение 1» —
  `Wrap`; баннер авто-изображений адаптивный. Регрессии:
  `generation_section_label_test.dart` (5),
  `generation_preview_header_test.dart` (5).
- **CF-11/CF-12.** KPI — одна колонка при 130–150 % на телефоне, ряды
  выровнены; heatmap не обрезает подписи месяцев (`clampMonthLabelX`).
  Регрессии: `statistics_kpi_layout_test.dart` (5),
  `statistics_charts_test.dart` (+5).
- **CF-14/CF-15.** «Читать целиком» — только при фактическом переполнении
  (`_overflow`); описание Classic — «вопрос, ответ и четыре оценки».
  Регрессии: `feed_read_full_test.dart` (5),
  `deck_modes_sheet_text_test.dart` (1).
- **CF-18/CF-21.** Действия итогов Study закреплены `AppActionBar` (2 теста);
  CF-21 не воспроизведён — 2 регрессионных теста, код не менялся.

### Проверки

```text
flutter test --exclude-tags golden,live   3874 passed + 1 skipped, exit 0
flutter analyze --no-pub                  0 issues
dart format --set-exit-if-changed         0 changed (903 файла; +tool/audit16 — 904)
flutter build windows --release --no-pub  cardflow.exe (54,5 с)
```

Golden/audit: `tool/audit16/shots_wave2_test.dart` — 14/14, 25 PNG «после»
(Dpr 2/1, реальные шрифты, 360/390/430 × 100/130/150 %, 800×600, 1280);
«до» — 15 реальных рендеров аудита REDESIGN-14/Wave 1; 14 контактных листов в
`Redesign/audit/fixes/wave2/`. Красная фаза — `evidence/red-phase-summary.md`,
`red-cf05.txt`, `red-cf15.txt`.

### Границы и ограничения

- Не менялись FSRS, `review_logs`, схема БД, маршруты (кроме `errorBuilder`),
  движки сессий, Practice, Study-режимы целиком, генерация данных,
  `ClassicStudyCard`, док и переворот. `CF-07`, `CF-16`, `CF-17`, `CF-19`,
  `CF-20`, `CF-22` и P3 — не начинались.
- CF-05: меню рассчитано на текущие русские подписи; CF-12: подпись у края
  сдвигается к нему (до ~30 px от колонки); CF-14: возможен один кадр без
  ссылки до пересчёта overflow; CF-11: плитка удержания без данных остаётся
  длинной (D6); safe-area/клавиатура/landscape на устройстве не проверялись;
  golden в CI (QA-03) нет.

### Следующее действие

STOP GATE: Wave 3 не начинать. Следующая итерация — `CF-16`/`CF-17` (каркас
Practice/Study) и `CF-19`/`CF-20`/`CF-22` по `FIX_PRIORITY_PLAN.md`.

## 2026-12-04 — REDESIGN-15 · Wave 1: три P1 из REDESIGN-14 исправлены

**Статус.** `CF-01`, `CF-02`, `CF-03` — fixed. Wave 2 и последующие волны не
начинались. Коммитов и push нет; 56 неотслеживаемых/изменённых файлов
предыдущих редизайнов сохранены. Отчёт:
`Redesign/audit/fixes/wave1/IMPLEMENTATION_REPORT.md`.

### Что сделано

- **CF-01.** Итог Study-режимов больше не инвертирован. Причина — порядок
  `placeholders` в ARB (`total, correct`) не совпадал с вызовом
  `(correct, total)`. Контракт закреплён за локализацией: ARB `correct, total`
  → `studyResultsScore(int correct, int total)`; вызовы режимов и
  `StudyResultsView` не менялись. Регрессия:
  `test/widget/study/study_results_score_test.dart` (2/8, 0/8, 8/8, 1/1; Тест,
  Ввод, Верно/Неверно, Пары).
- **CF-02.** Причина — `titleSpacing: 0` в `AppBar` (замер: gap 0,0 px на
  130/150 %). `titleSpacing` = 8 px; заголовок живёт в своей зоне, при
  сокращении полное имя доступно в Tooltip; зазоры счётчика сжаты на 8 px,
  поэтому на 360/150 % «Биология клетки» видно целиком. Высота шапки 74 px не
  изменилась; крестик, счётчик, undo, «Почему?» и прогресс сохранены;
  `ClassicStudyCard`, док и переворот не тронуты. Регрессия:
  `test/widget/review/classic_study_app_bar_test.dart`.
- **CF-03.** Причина — бейдж типа в `Expanded` (на 130 % схлопывался в
  полоску) и негибкая строка «чекбокс + подпись» (overflow 16 px на 150 %).
  Строка выбора — `Expanded` с переносом; тип карточки — intrinsic-чип в
  отдельной строке метаданных `Wrap` вместе с пометками; у `AppStatusChip`
  opt-in `wrapLabel` (перенос вместо обрезки). Регрессия:
  `test/widget/generation/generation_preview_tile_test.dart` (100/130/150 %,
  360/390, все типы, длинное название, изображения). Побочно закрыт `CF-09`.

### Проверки

```text
flutter test --exclude-tags golden,live   3825 passed + 1 skipped, exit 0
flutter analyze --no-pub                  0 issues
dart format --set-exit-if-changed          0 changed (890 files)
```

Golden/audit: `tool/audit15/shots_wave1_test.dart` — 13/13, 50 PNG
(25 «до» + 25 «после»), 4 контактных листа в `Redesign/audit/fixes/wave1/`.
«До» снято временным возвратом трёх правок на том же HEAD и восстановлением
из резервной копии (MD5 сверены; после восстановления все тесты зелёные).

### Границы и ограничения

- Не менялись FSRS, `review_logs`, схема БД, маршруты, движки сессий,
  генерация данных, Practice, настройки, статистика; `CF-04`+ не начинали.
- `ISSUES_REGISTER.md`/`FIX_PRIORITY_PLAN.md` обновлены только статусами
  CF-01…03 (плюс пометка о побочном CF-09 — без изменения его статуса).
- На 360/150 % при видимом undo и двузначном счётчике имя колоды сокращается
  эллипсисом (полное — в Tooltip). В предпросмотре строка действий изображения
  на 360/150 % сжимает «Изображение 1» в колонку по символам, баннер
  авто-изображений переполняется при тестовом шрифте — вне CF-03.

### Следующее действие

Отдельной задачей — Wave 2 (`CF-04`, `CF-05`, `CF-08`–`CF-10`, `CF-13` и др.)
по `FIX_PRIORITY_PLAN.md`, без смешивания с уже закрытыми P1.

---

## 2026-12-04 — REDESIGN-13: completion C реализован

**Статус.** Концепция C · Motivational Finish и Q1–Q9 реализованы. Один
`SessionCompletionView` используется для Classic Complete/Time Up, Practice,
Feed End (последняя страница `PageView`) и Feed Time Up; пустые review-состояния
— `ReviewCompletionEmptyView`. Отчёт:
`Redesign/implementation/completion/IMPLEMENTATION_REPORT.md`.

### Что сделано

- `lib/ui/review/completion/`: sealed UI-модель, theme-фасад, view, печать,
  rating-strip, empty. CTA origin: deck → «К колоде», constructor →
  «К конструктору», practice → «К колоде»; навигация — прежний `context.pop()`.
- Classic: terminal app bar убран; snapshot `Duration` при
  `isCompleted`/`_timeExpired`; Time Up показывает remaining и «Пройдено N %»;
  `_repeatSession`, `onAgain`, старые completion-классы удалены.
- Practice: только count и note; `_PracticeCompletedView` удалён.
- Feed: terminal app bar отсутствует; header/rail overlay скрываются на
  completion без изменения высоты `PageView`; свайп назад сохранён. Feed End —
  «Конец ленты»/«N карточек в ленте», Feed Time Up — «Остановились на карточке
  N из M»; «Просмотрено» не используется.
- Empty: дневной лимит сохраняет «Продолжить без лимита», «Тренировать»,
  «Назад»; общие `ReviewEmptyView`/`AppEmptyState`/`confirmReviewExit` и Study
  не менялись.
- ARB: единый `sessionCompletion*`; удалены только подтверждённо неиспользуемые
  `reviewSummary*`, `reviewAgainAction`, `reviewToDeckAction`,
  `feedEndTitle`, `feedEndMessage`; `reviewDone` оставлен Study.

### Проверки

```text
flutter test --exclude-tags golden,live   +3803 ~1  All tests passed
flutter analyze --no-pub                  0 issues
dart format --set-exit-if-changed         0 changed (904 files)
flutter build windows --no-pub            Release cardflow.exe
```

Golden/audit: `tool/screenshots/completion_implementation_test.dart` — 10 тестов,
17 PNG DPR 2 + контактный лист в
`Redesign/implementation/completion/screenshots/`. 130–150 %: метрики в три
колонки, легенда четырёх оценок 2 × 2; compact/empty-scroll только при нехватке
высоты. FSRS, `review_logs`, БД, маршруты, движки, статистика и Study не
менялись.

---

## 2026-12-04 — REDESIGN-12: финализация completion-плана

**Статус.** Концепция C · Motivational Finish и решения Q1–Q9 утверждены.
Документы приведены к одному контракту. Flutter-код, тесты, `pubspec.yaml`,
FSRS, `review_logs`, БД и маршруты не менялись; реализация не начата.

### Утверждённые решения

| # | Решение |
|---|---|
| Q1 | «Ещё раз» убрано; `onAgain` не передаётся; `_repeatSession` удаляется после проверки ссылок. |
| Q2 | Full-screen `SessionCompletionView` — последняя страница существующего `PageView`; header/rail скрыты; свайп назад и маршрут сохранены. |
| Q3 | «Конец ленты», «N карточек в ленте»; «Просмотрено» не используется. |
| Q4 | Feed Time Up: «Остановились на карточке N из M»; `currentPosition = index + 1`. |
| Q5 | `context.pop()`; CTA deck → «К колоде», constructor → «К конструктору», practice → «К колоде». |
| Q6 | `ReviewCompletionEmptyView` только review; общие `ReviewEmptyView`/`AppEmptyState`/`confirmReviewExit` не меняются; daily limit — 3 действия. |
| Q7 | Practice — только count и note; без истории/времени/процентов. |
| Q8 | `Duration` фиксируется в момент завершения/time-up. |
| Q9 | `StudyResultsView` и Study-режимы не меняются. |

Дополнительно: `planProgressPercent = rated/total×100` (clamp 0–100, total>0),
только Classic Time Up, `null` для Feed Time Up, без записи в БД; origin только
`deck`/`constructor`; ARB-чистка — только после глобального поиска, без
массовой чистки.

### Документы

- `Redesign/screens/completion/DESIGN_REVIEW.md` — §9 (утверждённые Q1–Q9,
  §9.1), §12, связанные §5.3, §8.4–8.5, §10, статус.
- `Redesign/screens/completion/COMPLETION_IMPLEMENTATION_PLAN.md` — §3,
  §5.1–5.5, §6, §7, §8 (+ §8.1 трассировка Q1–Q9), §9–§12.
- `journal/STATE.md`, этот файл; `README.md` — статус.
- Трассировка «решение → раздел → будущий тест» — в плане §8.1.

### Проверки

- Глобальный поиск: `_repeatSession` — один вызов в `review_session_screen.dart`;
  `onAgain` — только старый `ReviewCompletedView`; `feedEndTitle`/
  `feedEndMessage` — только старый feed end; новых источников статистики нет.
- `lib/`, `test/`, `pubspec.yaml` не изменялись; полный test/build не
  запускался, потому что продуктовый код не менялся.
- Markdown-ссылки обновлённых документов проверены.
- Реализация — после проверки STOP GATE; Flutter-код не менять.

---

## 2026-12-04 — REDESIGN-11: экран завершения сессии (дизайн)

**Статус.** Дизайн-этап завершён. Flutter-код в этой итерации не менялся;
реализация не начата. Концепция **C · Motivational Finish** и Q1–Q9 утверждены
в REDESIGN-12.

### Что сделано

1. **Аудит фактического кода.** Разобраны три раздельных сценария:
   `ReviewCompletedView`/`ReviewTimeUpView` (классика), `_PracticeCompletedView`
   (тренировка), `FeedEndCard`/inline time-up (лента), плюс общий
   `confirmReviewExit` и общий `ReviewEmptyView`. Проверены `ReviewSessionEngine`,
   `PracticeSessionEngine`, `FeedSessionEngine`, `SessionPlan`, `ReviewQueue`,
   ARB, маршруты и провайдеры. Установлено, что общего экрана завершения нет.
2. **Найдены P0-дефекты.** «Просмотрено» в ленте — это total, а не посещения;
   time-up ленты использует `index + 1`; классический time-up показывает
   `8 / 20` при 7 оценках; «Ещё раз» — не повтор сессии; тренировка не хранит
   метрики; 150 % обрезает подписи оценок.
3. **Реальные скриншоты.** 14 PNG текущего кода: классика 12/8/16/2, time-up,
   360/390/430, 130/150 %, лента (конец/time-up), тренировка, пустая сессия,
   диалог выхода; плюс `current/contact_sheet.png`.
4. **Stitch: 3 концепции × 8 состояний.** A · Calm Achievement,
   B · Progress Summary, C · Motivational Finish. 24 точных PNG 390×844 @2x,
   HTML-исходники, 18 адаптивных рендеров и контактные листы. Проект
   `5894572234049879537`, дизайн-система `assets/9044246302736534310`.
   Primary: A `8a42b2b0128c4065a9d0a3b5ddf9e4c0`,
   B `a80a7fe6bbe6496eb72acb06b0a8211f`,
   C `678625d95886475d889c34f783d86357`.
5. **Сравнение по 10 критериям:** A — 9,05, B — 9,25, C — **9,35**.
   Выбрана C; из B взята 2×2-легенда на 130–150 %, из A — один CTA и
   отсутствие праздничной геймификации. Полное обоснование —
   `Redesign/screens/completion/DESIGN_REVIEW.md`.
6. **План реализации.** `COMPLETION_IMPLEMENTATION_PLAN.md`: общий
   `SessionCompletionView`, UI-модель с инвариантами, проводка classic/practice/
   feed/time-up/empty, сохранение `context.pop()` и маршрутов, 2×2-легенда,
   тесты, файлы, риски, Q1–Q9.

### Артефакты

| Что | Где |
|---|---|
| Аудит, концепции, сравнение, спека | `Redesign/screens/completion/DESIGN_REVIEW.md` |
| План реализации | `Redesign/screens/completion/COMPLETION_IMPLEMENTATION_PLAN.md` |
| Обзор и Stitch ID | `Redesign/screens/completion/README.md` |
| Текущие рендеры (14) | `Redesign/screens/completion/current/` |
| 24 состояния + HTML + sheets | `Redesign/screens/completion/stitch/` |
| Карта Stitch | `Redesign/screens/completion/stitch/screens.json` |
| Audit-harness | `tool/screenshots/completion_audit_test.dart` |

### Ограничения

- `lib/`, `test/`, `pubspec.yaml` не изменялись этой итерацией; в рабочем
  дереве остаются изменения предыдущих редизайнов.
- Полный `flutter test`/`build` не запускался: продуктовый код не менялся.
  Audit-harness — 14/14.
- Stitch — 390 × 844; 360/430/130/150 проверены точными local HTML-рендерами,
  не отдельными Stitch-экранами.
- Лента сохраняет `PageView` и свайп назад; completion встроен как последняя
  full-screen страница с временно скрытыми header/rail (REDESIGN-12).
- «Ещё раз» удалено, feed-«просмотрено» заменено на «N карточек в ленте»
  решениями Q1/Q3 REDESIGN-12.

### Следующее действие

Отдельный TDD-срез по обновлённому `COMPLETION_IMPLEMENTATION_PLAN.md` после
STOP GATE. **Flutter-код до начала реализации не менять.**

---

## 2026-12-04 — REDESIGN-10: Feed C+ / Visual Feed (реализация)

Утверждённый C+ перенесён в Flutter для «Ленты»; Classic, FSRS, практика,
завершение, генерация, импорт, БД и модели не менялись.

- **Компоненты:** `lib/ui/review/feed/` — тема/геометрия, медиа-слот, карточка
  с двумя сторонами, вертикальная рейка, chrome (skeleton/error/empty/end),
  лист полного текста; оркестратор — `feed_session_screen.dart`.
- **Ключевые решения:** тап по карточке/картинке, отдельный зум 44 × 44;
  рейка ≤ 12 групп по 44 px; декор скрыт < 360 px и при кегле > 115 %;
  подсказка только после успешного свайпа; тень постоянна; обе стороны
  предпостроены; переворот 320 мс — мягкий 3D-crossfade (без ребра/пустого
  кадра/зеркала); изображение 52–74 % сцены, `contain`, сетка 2 × 2; на
  десктопе ≥ 760 px — две колонки.
- **Артефакты:** `Redesign/implementation/feed/IMPLEMENTATION_REPORT.md`,
  `screenshots/` (20 PNG + contact sheet), харнесс
  `tool/screenshots/feed_redesign_test.dart`, ADR-078.
- **Проверки:** полный тест — **3785 passed + 1 skipped**; analyze — 0;
  format — 0 changed; `flutter build windows --debug` — успешно.
- **Ограничения:** перенос русских слов по символам на 150 % (clamp запрещён);
  soft-crossfade вместо полного 180°; зум при нескольких изображениях — первое;
  отдельного тёмного макета нет.

---

Дата: 2026-12-03. Ветка не создавалась, коммиты не делались (этап проектирования).
Код приложения (`lib/`, `test/`, `pubspec.yaml`) **не менялся** — `git status --short -- lib test pubspec.yaml` → 0 строк.

## 1. Задача

Спроектировать новую визуальную концепцию главной страницы CardFlow (направление **Friendly Premium**,
масштаб **Evolve**) в Google Stitch, не меняя Flutter-код и бизнес-логику. Результат — три
самостоятельные концепции, сравнение и рекомендация.

## 2. Что сделано

| Шаг | Действие | Результат |
|---|---|---|
| 1 | Изучены AGENTS.md, SPEC.md (A8.1–A8.5 — про генерацию карточек, не про UI), `journal/STATE.md`, `design/PROGRESS.md` | Контекст проекта, правила «не менять код», понятно, что дизайн-система живёт в `lib/ui/theme/app_tokens.dart` |
| 2 | Найдена и разобрана реализация экрана: `lib/ui/decks/decks_screen.dart` (1476 строк), `deck_card_tile.dart`, `app_shell.dart`, `app_top_header.dart`, `lib/l10n/app_ru.arb` | Точный перечень функций, состояний, данных и ограничений экрана (раздел 3) |
| 3 | Проверены MCP-инструменты Stitch: `create_project`, `generate_screen_from_text`, `edit_screens`, `generate_variants`, `download_file`, `get_screen`, дизайн-системы | Инструменты работают; экраны создаются в 390 × 844 (скриншот 780 × 1768 @2x) |
| 4 | Создан проект `projects/5894572234049879537` и дизайн-система `assets/9044246302736534310` | Палитра #315DEB / #F8F7F2 / #FFFFFF / #A8E6CD / #252A35 / #858B98, Manrope + Inter, roundness 12 |
| 5 | Сгенерирован вариант A «Compact Dashboard» | Первая версия: холодный фон и обрезанный 4-й чип → выполнена точечная правка (тёплый фон, перенос чипов на 2 строки) |
| 6 | Сгенерированы варианты B «Deck First» и C «Friendly Overview» | C доработан отдельной правкой (компактность мятной панели, выравнивание, тёплый трек прогресса) |
| 7 | Проверка функциональной полноты макетов | Найдены пропуски: C — нет «Новая колода», B и C — нет «Импорт» → добавлены правками `edit_screens` |
| 8 | Скачаны финальные скриншоты, сохранены в `Redesign/screens/decks/`, написан `DESIGN_REVIEW.md` | Готовые артефакты и оценка |

## 3. Функциональный инвентарь текущего экрана (источник правды для реализации)

Экран `DecksScreen` (`lib/ui/decks/decks_screen.dart`), маршрут `/`:

- **Шапка приложения** (`AppTopHeader`, 56 px): бургер → `Drawer` (боковая навигация), глобальное
  действие «новая карточка» (+). На ширине ≥1024 px — постоянная панель/рейка.
- **Шапка страницы**: H1 «Мои колоды», подзаголовок `decksSubtitleDecks(N)` («1 колода в работе»),
  надзаголовок «Интервальное повторение» (только на высоком/широком окне), действия: «Новая колода»
  (`createDeckManually`) и «Импорт» (`importDeckZip`, на узком экране — пункт overflow-меню).
- **Метрики**: всего карточек = Σ `totalCards`; к повторению сегодня = Σ `dueCards`; изучено =
  Σ (`totalCards` − `newCards`); колод = число колод. На узком/низком окне — компактная строка.
- **Панель управления**: поиск (`decksQueryProvider.setSearch`, фокус из сайдбара через
  `decksSearchFocusProvider`), фильтр, сортировка (`DecksSort.due/progress/cards/name`, по умолчанию
  «По срочности»), переключатель вида «Сетка/Список»; на < 420 px сортировка и вид уходят в overflow.
- **Фильтры**: «Все», «Новые», «В процессе», «Срок наступил» — счётчики = число колод по фильтру
  (`_FilterCounts`), на узком экране `Wrap` в две строки.
- **Список колод**: карточка `AppDeckCardTile` — монограмма, название (2 строки, ellipsis),
  статус-чип («К повторению: N» / «Новые: N» / «Все повторено» / «В колоде пока нет карточек»),
  «N карточек», «Изучено N %», полоса прогресса, «Обновлена {дата}», кнопка «Учить» (открывает лист
  режимов: классика, лента, тренировка, тест, ввод, пары, верно/неверно, конструктор), «⋯»
  (переименовать, экспорт, архив, удалить). Свайп влево — архивировать с undo.
- **Состояния**: загрузка, ошибка загрузки (+повтор), пустой первый запуск (создать/импорт),
  пустой результат поиска/фильтра (сброс фильтров), баннер «провайдер не настроен».
- **Ограничения**: локаль только ru; данных для «голого» Stitch-макета ровно по демо-набору
  (1 колода, 32 карточки, 4 к повторению, 4 изучено, 13 %).

## 4. Артефакты

```
Redesign/
  screens/decks/
    VARIANT_A.md            описание, ссылки, решения, оценки A
    VARIANT_B.md            описание, ссылки, решения, оценки B
    VARIANT_C.md            описание, ссылки, решения, оценки C
    DESIGN_REVIEW.md        сравнение, функциональная матрица, рекомендация, адаптивность
    variant_A_390x844_2x.png
    variant_B_390x844_2x.png
    variant_C_390x844_2x.png
  journal/STATE.md          этот файл
```

| Вариант | Экран (Stitch) | Скриншот (ресурс) |
|---|---|---|
| A | `a71b4e0b0808428d9c945fe3b07d7b5e` | `projects/5894572234049879537/files/d5434d00c6f6475f9fd6c2b316d05edb` |
| B | `406a78c711fc4876b58638af3f399eab` | `projects/5894572234049879537/files/e7f89bd61e934be7a5715ce387251be3` |
| C | `2f3aa5c4d923467eb382413527dc2baa` | `projects/5894572234049879537/files/b0cd8bec521341ef9d7a53a29a62c23e` |

Промежуточные экраны (сохранены в проекте Stitch, не являются итоговыми):
A — `5d522873da3f4b10975196c2c913d626`; B — `d8f6fc18ad6b4242ba7f4f555e8f39d0`;
C — `9c80062c9edb4d65b5217c441afacd52`, `2d6285d1c7df48b3a694ff5c0f35b529`.

## 5. Принятые решения и отклонения

1. **Демо-данные оставлены ровно как в брифе** (1 колода / 32 карточки / 4 к повторению / 4 изучено /
   13 %). Следствие — при одной колоде нижняя треть экрана остаётся пустой во всех вариантах.
   Это свойство данных, а не компоновки; в `DESIGN_REVIEW.md` вынесено в риски (п. 5).
2. **Один размер экрана.** Stitch генерирует 390 × 844; рендеры 360 × 800 и 430 × 932 не создавались.
   Адаптивность оценена по свойствам раскладки (flex, `min-w-0`, `truncate`, `flex-wrap`, зоны 44 px).
3. **Переключатель вида «Сетка/Список» не отрисован** ни в одном варианте: на телефоне колонка одна,
   различие незначительно. Функция должна сохраниться в реализации (меню «⋯») — вынесено в п. 1
   списка доработок.
4. **Вариант A**: вместо четырёх отдельных KPI-плиток (как в текущем приложении) — одна панель 2 × 2
   с разделителями. Это осознанное улучшение компоновки, а не потеря функции: все четыре показателя
   на месте.
5. **Мята** используется только как заливка/тинт; для текста и иконок на светлом — тёмная мята
   `#0F8A6B`. В варианте C подписи `#5E8B7B` на `#E9F5EF` дают ≈ 3,6 : 1 — зафиксировано как
   единственное нарушение контраста, рекомендовано `#3F6B5C`.

## 6. Проблемы и ограничения

1. `list_screens` для проекта типа PROJECT_DESIGN возвращает пустой объект — идентификаторы экранов
   получены из ответов `generate_screen_from_text` / `edit_screens`, а не из листинга.
2. Скриншоты забирались через `download_file` (base64 в ответе MCP); файл в репозиторий попадал после
   декодирования — прямые `downloadUrl` требуют OAuth и из агента недоступны.
3. `get_project` вернул палитру, производную от design system (`surface #f9f9ff`), тогда как макеты
   явно рисуют тёплый `#F8F7F2`: цвет фона задаётся промптом/правкой, а не токеном системы. При
   переносе в Flutter фон должен стать отдельным токеном (`lightSurface = #F8F7F2`), иначе
   guard-тест контраста и текущая тема разойдутся с макетами.
4. Проверка с 4–6 колодами и с длинными названиями не выполнена (в Stitch нет «наполнения списка»
   без новой генерации).

## 7. Следующее действие

1. Утвердить основу: рекомендуется **B «Deck First»** + мятные приёмы из C (см. `DESIGN_REVIEW.md`, §5).
2. Уточнить у владельца пункт «переключатель вида сетка/список» и поведение импорта на 360 px.
3. После утверждения — отдельный срез: перенос дизайн-токенов (`#F8F7F2`, радиусы 12/16/20, Manrope
   для заголовков) в `lib/ui/theme/app_tokens.dart` + guard-тест контраста, и только затем вёрстка
   экрана. **В этой итерации Flutter-код не меняется.**

---

## REDESIGN-03 — подготовка реализации главной страницы (2026-12-03)

**Статус.** Этап подготовки. `git status --short -- lib test pubspec.yaml` → 0 строк;
Dart-код, тесты, `pubspec.yaml`, ARB и бизнес-логика **не изменялись**. Коммитов не было.

**Задача.** Подготовить точный технический план переноса утверждённого эталона
(`FINAL_DESIGN.md`, экран Stitch `aad0b34e0f424a8eb39a2153a0c96091`) во Flutter:
аудит реальной структуры, границы изменений, сохранение функций, типографика
(Manrope + существующий Inter), адаптивность, матрица проверок и риски.

### Что сделано

1. **Аудит по фактическому коду** (не по старым отчётам). Изучены: `AGENTS.md`;
   `SPEC.md` A4.1–A4.6, A6.2, A6.9, A8.1–A8.5; `journal/STATE.md`; `FINAL_DESIGN.md`,
   `DESIGN_REVIEW.md` §9; скриншоты `final_*`/`adaptive_*` (просмотрены); реальные файлы
   экрана — `decks_screen.dart` (1 476 строк), `deck_card_tile.dart` (369),
   `deck_actions.dart` (407), `deck_modes_sheet.dart` (393), `decks_ui_providers.dart` (271),
   `app_shell.dart`, `app_top_header.dart`, компоненты и токены `lib/ui/`, ARB (4 470 строк);
   тесты `test/widget/decks/*`, `exit_paths_test`; guard-тесты; `tool/screenshots/*`; CI.
2. **Установлены ключевые факты.**
   - `AppFilterChip` используется **только** экраном «Колоды» — рестайл чипа не задевает
     другие экраны (в документации упоминание конструктора не соответствует коду).
   - `AppDeckCardTile` — общая с экраном «Архив»; поэтому карточка-витрина делается
     отдельным виджетом, архив не меняется; `AppDeckMonogram` получает опциональный тон.
   - `AppStatTile` после редизайна остаётся нужен статистике; `AppEmptyState` — состоянию
     «ничего не найдено».
   - Manrope в проекте нет; источник `google/fonts` доступен (`HEAD` 200, 164 700 Б,
     `OFL.txt` 200, лицензия SIL OFL 1.1).
   - Golden-скриншотов в `test/` нет; механизм реальных рендеров уже есть в
     `tool/screenshots/` (`audit2_test.dart` → `goldens/decks_390.png` и др.), CI гоняет
     тесты с `--exclude-tags golden,live`, покрытие проверяет `tool/coverage_check.dart --min=80`.
   - `M3ETheme` проектирует `TextTheme` без потери `fontFamily` — определение шрифта
     дислексии через тему работает и в тестовой обвязке.
3. **Найдены и зафиксированы конфликты** эталона и текущего кода: глобальный фон/синий
   (`#F8F7F2`/`#315DEB` против `#F6F7F9`/`#1E4FD8`), caps 11 px против прежнего минимума 13,
   filled «Учить» против прежнего правила «одна filled на экран», «Учить» для выученной
   колоды, отсутствие «Создать» в пустом состоянии, app bar без рамки, мёртвый после
   редизайна `decksSearchVisibleProvider`. Все вынесены в решения Q1–Q7.
4. **Проверены контрасты** палитры эталона и производной тёмной темы (WCAG 2.1):
   `#646B78` на фоне 5,00; на карточке 5,36; `#315DEB`/белый 5,39; `#0C7057`/мята 5,46;
   полоса `#0F8A6B`/трек 3,61 (графика); dark-пары — 7,47–14,49. Disabled `#C7D3F8`
   (1,49 с белым) — исключение WCAG для disabled зафиксировано.
5. **Составлен план** `Redesign/implementation/DECKS_IMPLEMENTATION_PLAN.md` (10 разделов +
   приложения): аудит, текущая и целевая архитектура, файлы (обязательные / желательные /
   необязательные / вне области), план по компонентам, сохранение функциональности,
   типографика, адаптивность, матрица тестов (22 кейса) и скриншотов, риски, критерии
   приёмки, открытые решения Q1–Q7 и порядок работ.
6. **Определены границы.** Обязательные: `decks_screen.dart` (представление),
   новые `deck_showcase_card.dart` и `decks_actions_sheet.dart`, `app_filter_chip.dart`,
   `app_tokens.dart`, `app_typography.dart`, `app_layout.dart` (опциональный паддинг),
   ARB, `pubspec.yaml` + Manrope/OFL, `docs/dependencies.md`, ADR-077, 5 обновляемых и
   4 новых теста, скриншот-харнесс. Не трогаем: другие экраны, домен/данные/API, БД, FSRS,
   генерацию, маршруты, `deck_actions.dart`, `deck_modes_sheet.dart`, `archive_screen.dart`,
   глобальную палитру и оболочку (кроме явно решённых Q1/Q4/Q6).

### Артефакты REDESIGN-03

| Что | Файл |
|---|---|
| Технический план | `Redesign/implementation/DECKS_IMPLEMENTATION_PLAN.md` |
| Эталон (без изменений) | `Redesign/screens/decks/FINAL_DESIGN.md`, `final_*.png`, `adaptive_*.png` |
| Журнал | этот раздел |

### Ограничения

1. Скриншоты Flutter на этом этапе не снимались (STOP GATE: код не менялся); харнесс
   и матрица подготовлены, снимки — артефакт реализации.
2. Тёмная тема эталоном не проектировалась — в плане производные dark-токены и проверка
   контраста; финальный вид подтверждается скриншотом после реализации.
3. Шрифт Manrope ещё не добавлен: проверены только доступность источника и лицензия;
   фактическая проверка кириллицы/веса — первый шаг реализации.
4. Визуальные эталоны Stitch — только 390 px; 360/430 проверяются на Flutter-рендерах,
   а не на рендерах Stitch.

### Следующее действие

Утвердить решения **Q1–Q7** из плана (§11) и после этого начать реализацию по порядку
Приложения C. До утверждения код не меняется.


---

## REDESIGN-04 — реализация утверждённого дизайна (2026-12-03)

**Статус.** Реализовано. Решения Q1–Q7 внесены в
`Redesign/implementation/DECKS_IMPLEMENTATION_PLAN.md` (§0a) **до** написания кода;
план дополнен разделом §12 «Реализация — статус и факты». Код других экранов,
домен, данные, API, БД и маршруты не менялись.

### Что сделано

1. **A. Токены/типографика/шрифт.** Локальная палитра `AppColors.deck*` (light+dark;
   глобальные `lightSurface`/`lightPrimary` не тронуты — Q1); локальные токены
   `AppTypography.deck*` (Manrope 700 — H1 24/30, имя 19/24, цифры 18/22 и 15/20; Inter —
   тела/кнопки/чипы; caps 12 px — Q5/Q7). Manrope подключён ассетом (OFL 1.1) в
   `pubspec.yaml` и `docs/dependencies.md`. Guard `decks_contrast_test` фиксирует
   палитру, контраст и типографику (включая дислексию).
2. **B. Шапка и KPI.** H1 + подзаголовок + «Новая колода» одной строкой; на пустой базе
   CTA шапки скрыт (Q3). Все четыре KPI сохранены; на телефоне — 2 × 2 (иначе подписи
   рвутся посреди слова), на широком — 4 в строку. App Bar: опция рамки/фона (Q4), на
   главной без рамки и на тёплом фоне.
3. **C. Поиск/фильтры/лист.** Поле видно всегда, фильтр внутри; `decksSearchVisibleProvider`
   удалён после проверки ссылок, фокус — `decksSearchFocusProvider` (Q6). Новый лист «⋯»
   (`showAppSheet`): сортировка, вид, импорт; ключи `decks-sort-*`, `decks-view-*`,
   `decks-import` сохранены. Сортировка также в один тап из строки «По срочности».
4. **D. Карточка/список.** `DeckShowcaseCard` (мятная монограмма, 3 счётчика, прогресс
   «Изучено N из M» + %, «Учить»/«Просмотр» по Q2, «⋯», свайп + undo). `AppDeckCardTile`
   архива не изменена (кроме опционального `mint` у монограммы). При кегле ≥ 130 %
   счётчики вертикальны, «⋯» в строке прогресса — имя не рвётся.
5. **E. Пустое состояние.** Круг 72, `decksEmptyTitle`, «Создать колоду» (primary),
   «Сгенерировать карточки», «Импорт», плашка ИИ с действием.
6. **F. Адаптив/скриншоты.** Тесты 360/390/430 и 130/150 %, длинное имя, большие числа,
   6 колод, десктоп-смоук. 19 реальных Flutter-рендеров в
   `Redesign/implementation/screenshots/`; сравнение и отклонения —
   `Redesign/implementation/IMPLEMENTATION_REPORT.md`.

### Артефакты

| Что | Файл |
|---|---|
| Отчёт реализации | `Redesign/implementation/IMPLEMENTATION_REPORT.md` |
| План (обновлён, §0a и §12) | `Redesign/implementation/DECKS_IMPLEMENTATION_PLAN.md` |
| Скриншоты Flutter (19) | `Redesign/implementation/screenshots/` |
| ADR | `docs/decisions/ADR-077-decks-redesign.md` |
| Харнесс скриншотов | `tool/screenshots/decks_redesign_test.dart` |

### Ограничения

1. Тёмная тема макетом не проектировалась — производные токены, контраст и скриншот есть,
   дизайн-приёмка светлая.
2. 130–150 %: вертикальные счётчики и перенос «⋯» — адаптация вне макета.
3. «Просмотр» у выученной колоды — Q2, осознанное отличие от макета.
4. Мёртвые строки ARB не удалялись (отдельный шаг), golden вне CI.
5. Десктоп вне задачи (работает, не приёмочная матрица).

### Следующее действие

Визуальная приёмка владельцем по `flutter_decks_final_1deck_390x844_2x.png`,
`flutter_decks_final_5decks_390x844_2x.png`, `flutter_decks_final_empty_390x844_2x.png`.
Затем — отдельные задачи: чистка мёртвых строк ARB и (по желанию) глобальная унификация
палитры/типографики на другие экраны.

---

## REDESIGN-04.1 — финальная визуальная полировка (2026-12-03)

**Статус.** Выполнено; концепция, архитектура и бизнес-логика не менялись.

### Сделано

1. **Дубль создания убран.** `AppTopHeader` больше не содержит действие «Новая карточка»
   (параметры `onNewCard`/`showNewCard` удалены); из `AppShell` удалён мёртвый `_createCard`
   вместе с выбором колоды. Создание — крупная кнопка «Новая колода» в шапке страницы,
   на пустой базе — «Создать колоду» в пустом состоянии. Боковое меню сохранено;
   статистика/настройки не менялись.
2. **Дубль количества колод убран.** Подзаголовок «N колод в работе» удалён; KPI «Колод»
   остаётся четвёртым показателем и склоняется ICU-плюрализацией ARB
   `decksMetricDecksLabel` (1 колода / 2–4 колоды / 5+ колод).
3. **Фильтры.** На телефонах (< 600 px) при кегле ≤ 115 % — сетка 2 × 2: все четыре чипа
   видны, полуширина, высота 34 / зона 44, прежний тинт и радиус (не «тяжёлые карточки»).
   При 130–150 % сетка отключается (половина ширины не вмещает «Срок наступил» без
   обрезки) — чипы идут `Wrap` по содержимому. Проверено на 360/390/430 и 130/150 %.
4. **Интервал.** От строки «КОЛОДЫ / По срочности» до первой карточки — 20 px.

### Артефакты

| Что | Файл |
|---|---|
| Скриншоты полировки (14) | `Redesign/implementation/screenshots/final-polish/` |
| Отчёт (раздел REDESIGN-04.1) | `Redesign/implementation/IMPLEMENTATION_REPORT.md` |
| Тест контракта | `test/widget/decks/decks_polish_test.dart` |
| Харнесс | `tool/screenshots/decks_polish_test.dart` |

### Проверки

`fvm flutter test --no-pub --exclude-tags golden,live` — **3735 passed + 1 skipped**;
`analyze` — 0 issues; `format` — 0 changed; 33/33 скриншот-кейса собраны, основной набор
19 PNG перегенерирован на финальном коде.

### Ограничения

1. Сетка 2 × 2 только при кегле ≤ 115 %; на 130–150 % — естественный перенос без обрезки.
2. В макете Stitch в app bar был «+»; по решению задания он убран как дубль.
3. При кегле ≥ 130 % «Новая колода» в шапке страницы — иконка «+» (тот же CTA).
4. Однословное длинное имя колоды при 150 % на 360 px может переноситься внутри слова —
   ограничение Flutter-переноса.
5. Другие экраны/тёмная тема/десктоп — вне задачи.

### Следующее действие

Визуальная приёмка `final-polish/`; затем отдельная задача чистки мёртвых строк ARB.

---

## REDESIGN-05 — мобильные фильтры главной (2026-12-03)

**Статус.** Реализован вариант **A «Compact Chips»**. Логика фильтрации, порядок и
счётчики не менялись; карточки, шапка/KPI, поиск, сортировка, палитра, типографика,
навигация и другие экраны не затронуты.

### Сделано

1. **Stitch: три концепции** в существующем проекте `5894572234049879537` на базе
   утверждённого Deck First и его дизайн-системы: A Compact Chips
   (`fc3ea3bba2a742af96f87dd9275c0cdb`), B Minimal Tabs
   (`9dc323d84fba45cab6d6953b3027bbb0`), C Scrollable Filters
   (`b745964ee13e489b899c9484525f4f23`). PNG + HTML — `filters/stitch/`.
2. **Реальные Flutter-рендеры A/B/C** (временный переключатель) с 5 колодами:
   360/390/430, 130/150 %, активный «Новые», нулевые счётчики — 21 PNG в
   `filters/flutter_compare/`; временный код после выбора удалён.
3. **Сравнение по 10 критериям:** A — 8,5; B — 7,6; C — 7,3. Выбор A: все четыре
   фильтра видны без прокрутки/обрезки, активное состояние однозначно, язык совпадает
   с карточками; B на 360 даёт одинокий перенос и сливает счётчики, C скрывает
   четвёртый фильтр. Полное обоснование — `filters/README.md`.
4. **Реализация.** `_DeckFilters` — четыре `AppFilterChip` в `Wrap` по содержимому;
   `AppFilterChip` не менялся (34/44, Inter 13/18, белый бейдж, `#315DEB`/`#F1F4FE`).
   При 130–150 % — естественный перенос без обрезки.
5. **Скриншоты «до/после»:** `filters/before/` (сетка 2 × 2) и
   `screenshots/final-filters/` (A: 360/390/430, 130/150 %, активный/нулевые).
6. **Тесты:** новый `test/widget/decks/decks_filters_test.dart` (порядок, счётчики,
   активное состояние, зона 44 при высоте 34, отсутствие сдвигов, нулевые счётчики,
   нет переполнения на 360/390/430 и 130/150 %); `decks_polish_test` обновлён.

### Проверки

`fvm flutter test --no-pub --exclude-tags golden,live` — **3747 passed + 1 skipped**;
`analyze` — 0 issues; `format` — 0 changed. Артефакты: Stitch 3 PNG + HTML, сравнение
21 PNG, финал 11 PNG, «до» 4 PNG.

### Ограничения

1. На телефонах A даёт перенос 3 + 1 (как Stitch A): четвёртый чип отдельной строкой,
   но компактный и не растянутый — свойство концепции.
2. Stitch-макеты — из экрана до REDESIGN-04.1, использованы только как эталон фильтров.
3. Семантика счётчиков не менялась (карточка «в процессе» = total − new, фильтр —
   `inProgressCards`); нулевой пример — на пустых колодах.
4. Другие экраны/тёмная тема/десктоп — вне задачи.

### Следующее действие

Визуальная приёмка `screenshots/final-filters/`; при желании — вынести фильтры в
дизайн-систему для будущих экранов (отдельная задача).

---

## REDESIGN-07 — экран классического изучения (2026-12-03)

**Статус.** Дизайн-этап завершён; Flutter-код не менялся. Ждём утверждения
концепции и плана. Основные документы:
`Redesign/screens/classic/DESIGN_REVIEW.md`,
`Redesign/implementation/CLASSIC_STUDY_IMPLEMENTATION_PLAN.md`.

### Сделано

1. **Аудит кода и реальных рендеров.** Изучены `ReviewSessionScreen`,
   `SessionCard`, `ReviewCardView`, `ReviewToolbar`, `ReviewChrome`,
   `CardContentView`, `CardImageView`, токены и motion. Снято 21 реальный
   Flutter-скриншотов через audit-only `tool/screenshots/classic_audit_test.dart`:
   360/390/430/1280, вопрос/ответ/изображение/несколько изображений/только
   изображение/длинный ответ/формула/130–150 %.
2. **Найдены P0-проблемы:** пустая карточка при коротком вопросе, 150 % ломает
   слова, длинный ответ уходит под оценки, оборот скрывает изображение вопроса,
   переворот теряет тень и меняет композицию, прогресс означает две разные вещи.
3. **Stitch: 15 экранов** в проекте `5894572234049879537` (A Focus, B Balanced,
   C Immersive × 5 состояний). Локальные точные рендеры 390 × 844 @2x —
   `Redesign/screens/classic/stitch/`; HTML-исходники — `stitch/html/`.
   Загрузка в Stitch — `tool/update_stitch_concepts.py`.
4. **Сравнение по 10 критериям:** A — 8,0; B — 9,0; C — 8,9. Выбрана **B
   Balanced** с переносами A (оптика, крупный вопрос) и C (постоянная сцена,
   тень вне поворота); итог — **B+ / Focused Balance**.
5. **Подготовлен план реализации:** новые classic-only компоненты, fixed
   stage 500/640, нижний док 158, TDD-тесты, риски, открытые решения
   (интервалы FSRS/ADR-045, миниатюра изображения, clamp 150 %,
   shared exit-dialog и LaTeX в «Почему?»).

### Ограничения

- `lib/`, `test/`, `pubspec.yaml` не изменялись (в рабочем дереве есть
  незакоммиченные изменения предыдущих редизайнов — они не относятся к этому
  этапу).
- Никаких `flutter analyze`/`flutter test` для кода не запускалось: кода нет;
  audit-харнесс — 21/21.
- Коммитов и push нет; реализация не начата.

### Следующее действие

Утверждение B+ и решений §8 плана; затем ADR-078 и TDD-реализация.

---

## REDESIGN-08 — реализация B+ / Focused Balance (2026-12-03)

**Статус.** Реализовано только для классического изучения. Утверждённые решения
внесены без отклонений: интервалы FSRS не показываются (ADR-045), системный
кегль не клампится 1,15, миниатюра вопроса на обороте есть, общий exit-dialog и
LaTeX в «Почему?» не переоформлялись.

### Сделано

1. **Новые classic-only компоненты** (`lib/ui/review/classic/`):
   `classic_study_theme`, `classic_study_card`, `classic_control_dock`,
   `classic_study_app_bar`, `classic_progress_indicator`.
2. **Экран** `review_session_screen.dart` переведён на них: шапка 56 + 18,
   фиксированная сцена 500/640, нижний док, показ оценок через 320 мс.
3. **Типографика** `app_typography.dart`: Manrope 31/42 вопрос, Inter 22/33
   ответ, Manrope 17/24 эхо, подписи 13/18.
4. **Изображения** `card_content_view.dart`: необязательные `textAlign` и
   `onImageTap`; на обороте — миниатюра 48 × 48, если изображение вопроса есть
   и не дублируется ответом; отдельная кнопка полноэкранного просмотра.
5. **ARB:** `reviewAnswerHidden`, `reviewRatePrompt`, `reviewOpenImage`.
6. **Тесты:** новый `test/widget/review/classic_study_redesign_test.dart` (14);
   обновлены `review_session_screen_test` (сегментный прогресс),
   `review_card_layout_test` (31/22/17, док под карточкой),
   `review_gates_test` (G1/G9/G10, 320 мс, док).
7. **Скриншоты:** `before/` — 21 рендер кода HEAD; `after/` — 21 рендер нового
   кода; `compare/before_after_{390,150,image}.png`.

### Проверки

- `fvm flutter test --no-pub test/widget/review` — **143 passed**.
- `fvm flutter test --no-pub test/widget/review/classic_study_redesign_test.dart`
  — **14/14**.
- `fvm flutter test --no-pub test/integration/review_session_flow_test.dart` —
  **3/3**.
- `fvm flutter analyze --no-pub` — **No issues found!**
- `fvm dart format --set-exit-if-changed lib test tool` — **0 changed**.
- `fvm flutter test --no-pub --exclude-tags golden,live` — **3761 passed +
  1 skipped, exit 0**.
- `fvm flutter build windows --release` — успешно,
  `build/windows/x64/runner/Release/cardflow.exe`.
- Audit-харнесс: **21/21 before + 21/21 after**.

### Ограничения

1. Док 168 px вместо ориентира 158: при 150 % подпись занимает 27 px.
2. На 360 px при 150 % Flutter переносит длинные слова по символам; clamp
   запрещён, hyphenation в проекте нет; текст доступен через прокрутку.
3. Сцена с изображением на 390 — 584 px (доступная высота), на 430 — 640.
4. При нескольких изображениях кнопка полноэкранного просмотра открывает
   первое; отдельной галереи нет.
5. Тёмная тема — производные токены, отдельного дизайна B+ нет.

### Следующее действие

Визуальная приёмка `after/` и сравнений; отдельные задачи (hyphenation 150 %,
галерея изображений, тёмная тема), не входящие в REDESIGN-08.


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





