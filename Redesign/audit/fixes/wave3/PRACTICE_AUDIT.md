# PRACTICE_AUDIT — «Тренировка» против Classic B+

**Задача:** REDESIGN-17 · Wave 3 · аудит режима Practice.
**HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`, ветка `main`.
**Дата:** 2026-12-04 (MSK).
**Режим:** только аудит и планирование. `lib/`, `test/`, `pubspec.yaml` не изменялись;
добавлены только audit-артефакты `Redesign/audit/fixes/wave3/` и audit-harness
`tool/audit17/` (в CI не входит).

> **Статус после Practice-этапа.** CF-16 реализован (REDESIGN-17, Practice).
> Текст ниже фиксирует состояние **до** переработки; `screenshots/practice/`
> теперь содержит **после**. «До» сохранено в `evidence/before/practice/`
> (контактные листы старого аудита и три PNG REDESIGN-14); отчёт реализации —
> `PRACTICE_IMPLEMENTATION_REPORT.md`.

---

## 1. Метод

1. Прочитан фактический код экрана и его зависимостей:
   `lib/ui/review/practice_session_screen.dart` (382 строки),
   `practice_session_engine.dart`, `review_chrome.dart`,
   `review_card_view.dart`, `session_card.dart` (1193 строки),
   `review_toolbar.dart`, `classic/*`, `feed/*`, `completion/*`,
   `app_typography.dart`, `app_tokens.dart`.
2. Собран audit-harness `tool/audit17/shots_wave3_test.dart`: реальные
   Flutter-рендеры (не HTML/Stitch), шрифты Inter/Manrope/OpenDyslexic
   подложены, состояние данных — фейки production-интерфейсов.
3. Матрица Practice: **65 PNG** — вопрос, ответ, прогресс, завершение,
   длинные слова, изображение, формула, пусто, ошибка загрузки; размеры
   360 × 800, 390 × 844, 430 × 932, 800 × 600, 1280 × 800; масштабы
   100 / 130 / 150 %.
4. Просмотрены рендеры (не только код), сверены с Classic B+ из
   `Redesign/implementation/classic-study/` и утверждённым Completion C.
5. Сверено с `ISSUES_REGISTER.md` (`CF-16`), `FIX_PRIORITY_PLAN.md`
   (волна 3, п. 13), ADR-025 (движок Practice) и ADR-045 (только действия).

Ограничение harness: изображения в golden-рендерах показывают
placeholder/состояние ошибки — `Image.memory` декодируется асинхронно, а
audit-харнесс не выполняет реальный `runAsync`. Это ограничение есть и в
предыдущих волнах; слот изображения проверяется отдельно на устройстве/
widget-тестом с `CardImageBudget`. В аудите это отмечено (PA-10), а не
выдано за дефект вёрстки.

---

## 2. Карта экрана (факт)

```
PracticeSessionScreen
  PopScope → Scaffold(appBar: ReviewSessionAppBar)          ← 56 px, без прогресса
    _buildBody
      loading  → ReviewLoadingView
      error    → ReviewLoadErrorView
      total=0  → ReviewCompletionEmptyView        (утверждённый C)
      completed→ SessionCompletionView            (утверждённый C)
      иначе:
        Column
          SessionProgressStrip                    ← «1 / 4» + синяя полоса
          Expanded → Center → SizedBox(cardWidth)
            KeyedSubtree('practice-card')
              ReviewCardView → SessionCard        ← старый каркас
                вопрос / ответ + footer band
                  ReviewToolbar (2 × 2 / 4 × 1)   ← оценки ВНУТРИ карточки
          SessionNotice
```

Ключевые решения движка (не менять): `PracticeSessionEngine` — раскрытие,
`rate`, `undo`, `busy`; пишет только `practiceRepository` с `mode='practice'`,
не трогает FSRS/`due`/`state`. UI обязан сохранить: запрет оценки до
раскрытия, undo, haptics, клавиши, завершение.

---

## 3. Наблюдения

Severity: **S1** — визуальный разрыв с продуктом; **S2** — заметный дефект
адаптивности/читаемости; **S3** — гигиена/ограничение.

### PA-01 · S1 · Чужой каркас карточки (CF-16)
**Сценарий:** открыть `/decks/:id/practice`, вопрос → ответ.
**Ожидание (Classic B+):** сцена фиксированной высоты 500 (640 с
изображением), белая поверхность без рамки, мягкая тень; действия — в
отдельном нижнем доке; текст не уходит под кнопки.
**Факт:** `SessionCard` на всю высоту тела (на 390 × 844 ≈ 690 px), серая
рамка `scheme.outline`, нижняя полоса `surfaceContainerLow` внутри карточки;
`ReviewToolbar` живёт в этой полосе. При длинном ответе текст прокручивается
**под** кнопками (answer, 360/150: видно ≈ 7 строк из 17, остальное за
полосой оценок).
**Доказательство:** `screenshots/practice/question/390x844_100.png`,
`answer/390x844_100.png`, `answer/360x800_150.png`,
`answer/800x600_100.png`.
**Код:** `practice_session_screen.dart:328–372`;
`session_card.dart:521–536` (рамка), `655–739` (footer band),
`session_card.dart:178–187` (кегли).
**Целевое:** `ClassicStudyCard` + `ClassicControlDock` (register CF-16);
движок Practice не меняется.

### PA-02 · S1 · Верхняя панель не Classic
**Сценарий:** любой шаг тренировки.
**Ожидание:** 56 px + 18 px прогресса; закрытие, имя/название режима,
счётчик `1 / N`, undo, «Почему?»; прогресс — сегменты mint (≤ 12) или
непрерывная полоса.
**Факт:** `ReviewSessionAppBar` 56 px: слева «Тренировка», справа «?» и
цитата; счётчика и прогресса в шапке нет; undo появляется только после
оценки; название не центрировано. Прогресс — отдельной строкой в теле.
**Доказательство:** `question/390x844_100.png` vs
`Redesign/audit/fixes/wave1/CF-02/after/classic_360x800_text150_question.png`.
**Код:** `practice_session_screen.dart:235–250`; `review_chrome.dart:23–231`.
**Целевое:** одна шапка с Classic-геометрией;Practice сохраняет свою
кнопку «i» (`review-info`) и заголовок «Тренировка».

### PA-03 · S1 · Прогресс: другое значение и другая геометрия
**Сценарий:** старт (0 оценок) и после первой оценки.
**Ожидание:** позиция текущей карточки `1 / 4` + сегменты; первая оценка →
`2 / 4` и заполнен первый сегмент.
**Факт:** `SessionProgressStrip`: подпись 15 px и **непрерывная синяя**
полоса 6 px; на телефоне «1 / 4», на широком — «Пройдено 0 из 4»
(`AppSizes.mobileBreakpoint`), то есть одна и та же семантика оформлена
двумя разными подписями. На старте полоса пустая — визуально «ничего не
сделано», хотя пользователь уже на карточке 1.
**Доказательство:** `question/390x844_100.png`, `progress/390x844_100.png`,
`progress/800x600_100.png`, `question/1280x800_100.png` («Пройдено 0 из 4»).
**Код:** `practice_session_screen.dart:310–324`;
`review_chrome.dart:556–596`; `app_tokens.dart` (progressHeight = 6).
**Целевое:** `ClassicProgressIndicator(current = rated + 1, total)` в шапке;
подпись `N / M` наследует `AppTypography.studyCounter`.

### PA-04 · S1 · Оценки внутри карточки, а не в доке
**Сценарий:** раскрыть ответ.
**Ожидание:** док под карточкой: подпись «Насколько легко вспомнилось?» +
2 × 2 «Не знаю / Затрудняюсь / Знаю / Легко»; карточка не теряет высоту под
текст.
**Факт:** оценки — нижняя полоса внутри карточки; на 800 × 600 они идут
одним рядом 4 × 1 и отделены серой полосой; подписи действий — единственный
контент, прогноза интервалов нет (это правильно, ADR-045).
**Доказательство:** `answer/390x844_100.png`, `answer/800x600_100.png`.
**Код:** `practice_session_screen.dart:361–366` (`ReviewToolbar`);
`session_card.dart:706–739`, `951–975` (`_CardFooterBand`).
**Целевое:** `ClassicControlDock` (`revealed`, `showRatings`, `enabled`,
`onReveal`, `onRating`) — те же `RatingButton`, те же ключи
`review-rating-*`.

### PA-05 · S2 · Оборот: эхо вопроса и метки стороны
**Сценарий:** ответ на 360/150 и 390/100.
**Ожидание (Classic):** эхо Manrope 600 17/24 muted, до 2–3 строк;
разделитель; метка «ОТВЕТ» mint 13/18; ответ Inter 22/33.
**Факт:** эхо крупное (≈ 20,7 px на телефоне) и центрированное, занимает
2–4 строки; метка «ОТВЕТ» — синяя (primary), не mint; разделитель
`outlineVariant`; ответ 24,6 px.
**Доказательство:** `answer/390x844_100.png`, `formula_answer/390x844_100.png`.
**Код:** `session_card.dart:766–770` (echo style), `_SideLabel` (accent),
`app_typography.dart` (только Inter-шкала — study-токены не используются).
**Целевое:** `ClassicStudyCard` (эхо 17/24 + миниатюра вопроса, метка mint).

### PA-06 · S2 · Русские переносы по символам (CF-07)
**Сценарий:** 360 × 800, 130/150 %, карточка с длинными словами.
**Ожидание:** перенос по слогам с дефисом или хотя бы без разрыва
посередине слова.
**Факт:** при 130 % `высокотем/пературная`; при 150 % —
`высокот/емпературная`, `сверхп/роводимость`,
`низкотемператур/ная`, `электротехни/ческая` — без дефиса. На
100 % в этом фикстуре слова ещё помещаются целиком (карточка 350 px,
кегль 28), поэтому дефект проявляется на поддерживаемых 130–150 % и в
узких колонках Study/Feed. Это не дефект вёрстки Practice, а системное
ограничение Flutter 3.47.9 (см. `TYPOGRAPHY_ADR_PROPOSAL.md`), но Practice —
первый экран, где оно воспроизводится массово (карточка уже, кегль крупнее).
**Доказательство:** `long_words/360x800_130.png`, `…_150.png`
(100 % — для контраста, разрывов нет); `answer/360x800_150.png`;
`contact_sheet_typography.png`; `contact_sheet_hyphen_probe.png`.
**Код:** `session_card.dart:178–179` (28 px), `642–654` (стиль);
`app_typography.dart` (нет переносов).
**Целевое:** CF-07 — отдельный ADR и отдельный TDD-этап; Practice
переиспользует общий механизм.

### PA-07 · S2 · Пустая сцена короткого вопроса
**Сценарий:** вопрос из двух строк на 390 × 844.
**Ожидание:** карточка 500 px, вопрос оптически по центру; пустота
ограничена, док отделён.
**Факт:** карточка ≈ 690 px, вопрос по центру — сверху и снизу по
~250–280 px пустого поля; глаз теряет вопрос. Это та же болезнь, что CF-22
у Classic, но усиленная высотой карточки.
**Доказательство:** `question/390x844_100.png`, `question/1280x800_100.png`.
**Код:** `session_card.dart:394–413` (высота = вся доступная),
`336–372` (Expanded Center).
**Целевое:** Classic-сцена 500/640 устраняет вакуум без новой механики.

### PA-08 · S2 · Типографика Practice — старая система
**Сценарий:** сравнить вопрос/ответ/метки с Classic.
**Факт:** вопрос — Inter 600 28/1.32; ответ — 0,88 × вопроса ≈ 24,6;
эхо — 0,74 ≈ 20,7; метки — `overline` 14,5; вопрос Classic — Manrope 700
31/42, ответ Inter 400 22/33, эхо Manrope 600 17/24, метки 13/18.
**Доказательство:** `question/390x844_100.png` vs Classic after.
**Код:** `session_card.dart:178–187`, `642–654`; `app_typography.dart:319–400`
(study-токены уже есть, Practice их не использует).
**Целевое:** только `AppTypography.study*`; новых кеглей не вводить, кроме
`studyTask*` для Study-режимов (см. план).

### PA-09 · S2 · Холодная палитра и тяжёлая рамка
**Сценарий:** любой шаг.
**Ожидание:** тёплый canvas `#F8F7F2`, белая карточка, мягкая тень,
граница только у изображения/фокуса.
**Факт:** canvas — глобальный `#F6F7F9`; карточка белая с серой рамкой
`outline` 1 px; тень Material-стиля; нижняя полоса `surfaceContainerLow`.
**Доказательство:** все PNG Practice; `app_tokens.dart`
(`lightSurface = #F6F7F9`, `deckCanvas = #F8F7F2`).
**Код:** `practice_session_screen.dart:234` (Scaffold без backgroundColor);
`session_card.dart:521–536`.
**Целевое:** `Scaffold(backgroundColor: ClassicStudyTheme.canvas)` +
`ClassicStudyCard` (без рамки); палитру не дублировать.

### PA-10 · S3 · Изображения: аудит ограничен harness
**Сценарий:** карточка с изображением вопроса.
**Факт:** на рендере — placeholder/«Изображение недоступно / Повторить»
из-за асинхронного декодирования в golden-тесте; реальный слот не
оценивается по PNG. Код Practice использует старый `SessionCard` +
`CardContentView`; у Classic — бюджет `CardImageBudget`, кнопка
полноэкранного просмотра, миниатюра на обороте.
**Доказательство:** `image/390x844_100.png`, `image/360x800_150.png`;
Classic after `390x844_image_portrait.png`.
**Код:** `session_card.dart:680–700`; `card_content_view.dart`;
`classic_study_card.dart:191–262` (эталон).
**Целевое:** после перехода на `ClassicStudyCard` поведение изображений
наследуется; приёмка — widget-тесты `card_image_parity_test` + рендер на
устройстве, не по golden.

### PA-11 · S3 · Формулы
**Сценарий:** карточка-формула, ответ раскрыт.
**Факт:** формула рендерится `flutter_math_fork` по центру, не обрезается;
дефекта нет. При переходе на ClassicStudyCard блок формулы должен остаться
в `CardContentView` (`showAllFormulas: true`), без пошагового раскрытия.
**Доказательство:** `formula_answer/390x844_100.png`.
**Целевое:** без изменений рендера; guard `study_mode_latex_test`/`card_text_test`
не ослаблять.

### PA-12 · S3 · Завершение, пусто, ошибка — уже утверждённый C
**Сценарий:** пройти 2 карточки; пустая колода; ошибка загрузки.
**Факт:** `SessionCompletionView` (Completion C, mint, seal, note, CTA
«К колоде»), `ReviewCompletionEmptyView` (mint seal), `ReviewLoadErrorView`
(белая панель) — визуально согласованы с Classic/Feed; менять не нужно.
Ограничение: пустое состояние — белая карточка во весь экран; «печать
успеха» в пустом состоянии — P3 `CF-23`, вне Wave 3.
**Доказательство:** `completion/390x844_100.png`, `empty/390x844_100.png`,
`error/390x844_100.png`.
**Код:** `practice_session_screen.dart:267–287`.

### PA-13 · S3 · Управление: undo / «Почему?» / «i»
**Факт:** undo и цитата — в шапке; «i» открывает пояснение режима
(без FSRS). При переносе в Classic-шапку нужно сохранить `review-info`,
`review-undo`, `review-why`, `review-close`, `practice-reveal`,
`practice-card` (см. план, §5).
**Код:** `practice_session_screen.dart:236–249`.
**Целевое:** добавить в Classic-шапку optional info-слот (additive), не
менять вид Classic без info.

---

## 4. Сравнение с Classic B+

| Критерий | Classic B+ | Practice (факт) | Разрыв |
|---|---|---|---|
| Сцена | 500 / 640, фикс | вся высота тела (~690) | большой |
| Поверхность | тёплый canvas, белая без рамки | холодный canvas, белая с рамкой | большой |
| Вопрос | Manrope 700 31/42 | Inter 600 28 | заметный |
| Ориентация | центр сцены + док | центр всей области + footer | заметный |
| Ответ | 22/33, эхо 17/24, миниатюра | 24,6, эхо 20,7, без миниатюры | заметный |
| Оценки | док вне карточки | footer внутри | большой |
| Прогресс | сегменты mint, позиция | синяя полоса, «оценено» | большой |
| Шапка | 56+18, всё в одной | 56, прогресс в теле | большой |
| Завершение | C | C | нет |
| Анимация | тень вне поворота, 320 мс | тень исчезает, 300 мс | заметный |

---

## 5. Что переиспользовать и что не копировать

**Переиспользовать без изменений:**
- `ClassicStudyCard` (`lib/ui/review/classic/classic_study_card.dart`) —
  сцена, переворот, скролл только при переполнении, эхо, миниатюра.
- `ClassicControlDock` (`classic_control_dock.dart`) — reveal/ratings,
  компактный режим, `RatingButton`.
- `ClassicStudyTheme` — палитра/геометрия (не создавать третью палитру).
- `ClassicProgressIndicator` — сегменты/непрерывная полоса.
- `AppTypography.study*`, `AppColors.feedback*`, `AppShadows.card`,
  `SessionCompletionView`, `ReviewCompletionEmptyView`,
  `ReviewLoadErrorView`, `ReviewLoadingView`.

**Добавить аддитивно (default = прежнее поведение):**
- `ClassicStudyAppBar`: необязательные `infoMessage` / `infoTooltip` /
  `onInfo` (иконка `review-info`); Classic не передаёт — вид не меняется.
- `ClassicControlDock`: необязательный `revealKey` (Practice передаёт
  `practice-reveal`), чтобы не ломать существующий контракт тестов.
- `ClassicStudyScene` — **только если владелец разрешит** извлечение
  поддерева из `review_session_screen.dart` без изменения пикселей
  (Classic-регрессия golden-диффом). Иначе Practice дублирует 40–60 строк
  раскладки, но **не** карточку/док.

**Не копировать механику:**
- не переносить FSRS-прогноз, интервалы, `Rating`-семантику Classic в
  движок Practice;
- не подключать `scheduler`/`ReviewRepository`;
- не менять заголовок режима, «i»-пояснение, завершение и кнопки оценок.

---

## 6. Требования к целевой Practice

| Состояние | Требование |
|---|---|
| Вопрос | сцена 500 (текст) / 640 (изображение); метка «ВОПРОС»; вопрос Manrope 31/42; тап и кнопка «Показать ответ»; док с подписью «Ответ скрыт» |
| Ответ | эхо 17/24 muted + миниатюра вопроса; divider; ответ 22/33; скролл только при переполнении; 2 × 2 оценок в доке; без интервалов/клавиш |
| Прогресс | `rated + 1 / total` в шапке; сегменты ≤ 12, иначе полоса; семантика «Карточка N из M» |
| 360/390/430 | карточка = ширина − 40; док 168; при 360/150 вопрос и док помещаются, ответ прокручивается |
| 800 × 600 | компактный док 48 (высота < 600? — 600 не компакт; проверить на 599) / сетка 2 × 2; карточка ≤ доступной высоты |
| 1280 × 800 | карточка 500/640, ширина до 880; док под карточкой, не на всю ширину окна |
| 130 / 150 % | системный кегль без clamp; заголовок шапки эллипсис + Tooltip; подписи оценок не обрезаются; ответ прокручивается |
| Изображение | бюджет Classic; fullscreen по кнопке; на обороте миниатюра 48; ошибка/повтор — существующий `CardImageView` |
| Формула | `CardContentView(showAllFormulas: true)`; блочная формула без обрезки |
| Длинные слова | CF-07: слоговой перенос (ADR); до внедрения — не ухудшать |
| Завершение | `SessionCompletionView` без изменений (count + note + CTA) |
| Пусто/ошибка/загрузка | прежние компоненты; фон — тёплый canvas; шапка скрыта в терминальных состояниях, как в Classic |
| Доступность | цели ≥ 44; семантика карточки/счётчика/прогресса; reduced motion; фокус оценок; шрифт дислексии наследуется |
| Движение | 320 мс по Classic; тень на внешней обёртке; оценки появляются после переворота; `AppDurations`/`AppMotion.reduce` |

**Не менять:** `PracticeSessionEngine`, `PracticeRepository`, `review_logs`,
`cards.state/fsrs_json/due`, маршруты, завершение, пусто/ошибку, ARB-тексты
завершения.

---

## 7. Критерии приёмки

1. На 390 × 844 в дереве Practice есть `ClassicStudyCard` и
   `ClassicControlDock`; `SessionCard`/`ReviewToolbar` в Practice не
   используются; card height = 500 для текста, 640 для изображения (или
   доступная высота).
2. Шапка: `review-close`, `review-undo` (условно), `review-why` (условно),
   `review-info`, счётчик `N / M`, прогресс-сегменты; высота 56 + 18.
3. Прогресс: на старте `1 / 4` и первый сегмент mint; после оценки `2 / 4`.
4. Оценки: до раскрытия `review-rating-*` в дереве нет; после — четыре
   кнопки в доке; `practice.ratings` пишутся как прежде.
5. Undo возвращает карточку раскрытой; ошибка записи показывает ARB-текст.
6. Завершение — прежний `SessionCompletionView` (count/note/CTA).
7. 360 × 800, 390 × 844, 430 × 932, 800 × 600, 1280 × 800 при
   100/130/150 % — без overflow/исключений; ответ прокручивается; оценки
   доступны; заголовок не наезжает на счётчик.
8. Изображение/формула/cloze — без регрессий (widget-тесты + ручная
   проверка).
9. `flutter analyze` — 0; полный прогон без регрессий; скриншот-матрица
   обновлена.
10. `test/widget/review/practice_session_screen_test.dart` обновлён только
    в части ключей/структуры; поведение (оценка/undo/ошибка/empty/
    completion) сохранено; новые тесты — в §5 плана.

---

## 8. Индекс доказательств

| Что | Файлы |
|---|---|
| Мастер-лист | `contact_sheet.png` (16 ячеек) |
| Масштабы | `contact_sheet_scale.png` |
| Десктоп | `contact_sheet_desktop.png` |
| CF-07 | `contact_sheet_typography.png`, `contact_sheet_hyphen_probe.png` |
| Practice PNG | `screenshots/practice/{question,answer,progress,completion,long_words,image,formula,formula_answer,empty,error}/` |
| Код | `practice_session_screen.dart`, `session_card.dart`, `review_chrome.dart`, `classic/*` |
| Отчёты | `Redesign/implementation/classic-study/IMPLEMENTATION_REPORT.md`, `Redesign/audit/final/SCORECARD.md` (Practice = 6,1) |
