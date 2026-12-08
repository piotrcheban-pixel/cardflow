# RM-03 — адаптивность Completion и Session Constructor на компактных экранах

**Дата:** 2026-12-06 · **Ветка:** `main` · **HEAD:** `c00a46b` (без новых коммитов)
**Область:** `session_completion_*` (Classic/Practice/Time Up), `session_constructor_screen.dart`
**Статус:** completion — подтверждённый дефект исправлен; F-14 — **подтверждён** и исправлен; F-03/RM-04/RM-05 и прочие пункты плана не затрагивались.

---

## 1. Подтверждённая проблема completion

### 1.1. Что именно переполнялось

`RenderFlex overflow` возникал **не в листе и не из-за Undo**, а в `Column` hero-блока
(`lib/ui/review/completion/session_completion_view.dart`, `_Hero`): в полной (не compact) ветке
экран строил

```dart
Column(children: [Expanded(child: hero), sheet()])   // лист — натуральной высоты
```

`sheet()` — негибкий ребёнок, поэтому `Expanded`-hero получал `высота_окна − натуральная_высота_листа`
**без нижней границы**. Если лист становился выше обычного (четвёртая метрика «Повторные шаги»
SM-007, вторая кнопка Undo SM-013, сообщение об ошибке), hero сжимался ниже собственного
содержимого — фиксированной печати, заголовка, числа, подписи и подзаголовка — и переполнялся.

Ключевое уточнение к прежним отчётам: **при 150 % дефекта уже не было** — compact-ветка
(`textScale > 1.15 || height < 720`) после RM-02/`REDESIGN-23` закрепляет hero на 380–410 px,
и этого хватает (compact-содержимому нужно ≤ 371 px). Дефект жил в **полной ветке при 100–115 %**
и был тем больше, чем больше содержимое листа.

### 1.2. Измеренные потребности hero (реальные Inter/Manrope, `loadTestFonts`)

| Сценарий | Нужно hero | Отдавалось в 320×720 | Overflow |
|---|---|---|---|
| Classic, 3 метрики, 100 % | 346 | 370 | — |
| Classic, 4 метрики (SM-007), 100 % | 346 | 311 | **35 px** |
| Classic, 4 метрики + Undo, 100 % | 346 | 255 | **91 px** |
| Classic, 4 метрики + Undo, 115 % | 404 | 208 | **196 px** |
| Time Up («Время сессии истекло» + подзаголовок), 100 % | 408 | 381 | **27 px** |
| Time Up, 115 % | 434 | 357 | **77 px** |
| 390×720 @100 %: Classic + Undo | 346 | 333 | **13 px** |
| Classic + длинное сообщение (176 симв.), 100 % | 346 | 131 | **215 px** |

Точка «320×720 @100 % без Undo с тремя метриками» имеет всего 24 px запаса — поэтому старый
layout-тест её проходил, а добавление четвёртой метрики сразу давало overflow.

### 1.3. Комментарий D-20

Комментарий в `session_completion_view_test.dart` («320×720@150 переполняет hero и без Undo»)
описывал **артефакт тестового шрифта** `flutter_test` (глиф шириной 1 em): на реальных
Inter/Manrope при 150 % переполнения нет, а при 100–115 % — есть, но по другой причине.
Комментарий заменён объяснением, файл переведён на реальные шрифты, и точка 320×720@150 с Undo
включена в проверяемый набор (см. §10, §12).

---

## 2. F-14: подтверждён

**Подтверждён.** `Row` нижней панели конструктора
(`session_constructor_screen.dart`, бывш. 755–772) при ширине панели **288 px** (320 − 2×16)
требует ~437 px:

| Экран / масштаб | Overflow | Следствие |
|---|---|---|
| 320×720 @100 % | **23 px вправо** | «Начать сессию» частично за краем |
| 360×800 @150 % | **109 px вправо** | кнопка выходит за экран |
| 320×720 @130 % / @150 % | **149 px вправо** | центр Start = `Offset(350, 684)` — **вне окна 320×720**, нажатие недостижимо |

Дополнительно найден и подтверждён **второй горизонтальный overflow в том же экране**:
внутренний `Row` `DropdownButton` (лимит карточек) при 320×720 @150 % в режиме «Лента»
переполнялся на **43 px** — подпись «10 карточек в пуле» не помещалась в строку.

Формулировка аудита («возможное переполнение bottom bar на 320×720 @130–150 %») подтверждена
и расширена: overflow есть уже при **100 %**, а также на **360×800 @150 %**.

---

## 3. Реальные размеры и масштабы воспроизведения

Логические пиксели, системный `TextScaler` (`textScaleFactorTestValue`), реальные шрифты:

* completion: 320×720 @100/130/150, 360×800 @100/130/150, 390×844 @100/150,
  430×932 @100/150, 800×600 @100/150; дополнительно 320×420 @150 (низкое окно) и SafeArea 34 px;
* конструктор: те же 12 ячеек + 1536×1152, клавиатура 300 px, SafeArea 34 px.

---

## 4. Точная причина каждого переполнения

| # | Экран | Причина | Виджет |
|---|---|---|---|
| 1 | completion (полная ветка) | hero получал `остаток` после листа натуральной высоты без нижней границы; содержимому нужно 346–434 px | `Column` `_Hero` |
| 2 | completion Time Up | то же + заголовок в две строки и подзаголовок «Осталось N из M» (408–434 px) | `Column` `_Hero` |
| 3 | конструктор, нижняя панель | `Row` из двух кнопок с подписями «Сохранить пресет» + «Начать сессию» шире панели на узком экране и при увеличенном кегле | `Row` панели |
| 4 | конструктор, лимит | подпись «10 карточек в пуле» в `DropdownButton` без `isExpanded` | внутренний `Row` dropdown |

Исправление не уменьшает шрифты, не ограничивает `TextScaler`, не скрывает действия и не
использует `ClipRect`.

---

## 5. Изменения в completion

`lib/ui/review/completion/session_completion_layout.dart`

1. `kCompletionHeroFullHeight = 445` — порог, ниже которого hero берёт compact-метрики
   (полной типографике нужно до 434 px при 115 %).
2. `kCompletionHeroMinFloor = 340` — нижняя граница hero в полной ветке (потребность
   compact-содержимого ≤ 320 px при 115 % + 20 px запаса).
3. `completionHeroFloor(maxHeight, {required compact})` — compact-формула `380…410`
   или полная граница 340.
4. Компоновка листа `pinnedCta` переведена с `Expanded(SingleChildScrollView)` на
   `Column(mainAxisSize: min, mainAxisAlignment: spaceBetween, [Flexible(ScrollView), CTA])`:
   * родитель даёт точную высоту (compact-ветка) → тело занимает остаток, **CTA прижат к низу**
     (как раньше);
   * родитель даёт ограничение сверху («лист натуральной высоты, но не выше остатка») → лист
     остаётся натуральным, а при нехватке высоты **тело прокручивается**, CTA остаётся на месте.

`lib/ui/review/completion/session_completion_view.dart`

5. Единая ветка компоновки: `heroFloor` считается для обеих веток; ниже
   `heroFloor + minSheetHeight` — прежняя прокрутка всей страницы (AUD-18-03 fallback).
6. Полная ветка: `Column[Expanded(hero), ConstrainedBox(maxHeight: height − heroFloor,
   child: sheet(pinnedCta: true))]`. Лист **не может выдавить hero ниже границы**; когда
   содержимое помещается, лист остаётся натуральной высоты и композиция не меняется.
7. `_Hero` внутри `LayoutBuilder` включает compact-типографику, если фактическая высота hero
   < 445 px (раньше — только по экрану `> 1.15 || < 720`). Это устраняет переполнение Time Up
   на 100–115 %, не трогая кегли и не ограничивая `TextScaler`.
8. Ветка `allowSheetScroll: false` (Feed End внутри `PageView`) **не менялась**: вложенной
   прокрутки там нет по продуктовой причине (свайп назад к карточке).

Логика данных, `SessionCompletionData`, Undo, Time Budget, семантика CTA — не менялись.

---

## 6. Изменения в Session Constructor

`lib/ui/session/session_constructor_screen.dart`

1. `_buildBottomBar`: кнопки вынесены в локальные `Widget`, добавлен `LayoutBuilder`:
   если `_actionsRowMinWidth(context, l10n) > constraints.maxWidth` — **колонка**
   (обе кнопки на всю ширину, «Сохранить пресет» сверху, «Начать сессию» снизу — ближе к
   большому пальцу), иначе прежний `Row` со `Spacer`.
2. `_actionsRowMinWidth` — порог по **фактическим** ширинам подписей (`TextPainter` с тем же
   `TextStyle`/`TextScaler`) + поля кнопок из `filledButtonTheme`/`textButtonTheme` + зазор 16 px.
   Порог не зависит от «магического» размера экрана: длинная локализация перестраивает панель
   так же, как узкий экран.
3. `DropdownButton` лимита — `isExpanded: true` (подпись получает ширину секции и переносится).

`SessionConfig`, `SessionBuilder`, `SessionPlan`, счётчики доступности, eligibility, кнопка
«Старт» (enabled/disabled) — не менялись.

---

## 7. Доступность CTA

* completion: CTA и Undo живут в закреплённой нижней области листа и не скроллятся с телом;
  тесты проверяют прямоугольник в окне, hit-test по центру и реальное нажатие
  (`tapAt(center)` → счётчик).
* конструктор: обе кнопки проверяются тем же способом; в узкой панели они становятся
  полноширинными (touch target ≥ 44 px не уменьшается).

---

## 8. Прокрутка, SafeArea, клавиатура

* completion: при нехватке высоты прокручивается **тело листа**, CTA закреплён; при окне ниже
  `heroFloor + minSheetHeight` — прокрутка всей страницы (существующий fallback). Нижняя область
  листа в `SafeArea(minimum: bottom)`.
* конструктор: форма — единственный `ListView`; последний параметр достижим и не уходит под панель
  (тест прокручивает до конца и сравнивает с верхом панели); панель в `SafeArea(top: false)`;
  при клавиатуре 300 px `Start` остаётся в окне и hit-testable, после закрытия геометрия
  возвращается побайтно.

---

## 9. Системное масштабирование текста

`TextScaler` не ограничивается ни глобально, ни локально. Кегли не уменьшены: compact-варианты
типографики уже существовали (130–150 %, низкие окна) и теперь применяются **ещё и** при сжатии
hero по высоте. Порог панели конструктора считается тем же `TextScaler`, что и рендер.

---

## 10. Изменённые файлы

**Production**

* `lib/ui/review/completion/session_completion_layout.dart` — границы hero, компоновка листа.
* `lib/ui/review/completion/session_completion_view.dart` — ветки компоновки, адаптивный `_Hero`.
* `lib/ui/session/session_constructor_screen.dart` — нижняя панель, порог двух действий,
  `isExpanded` у dropdown.

**Tests**

* `test/helpers/adaptive_harness.dart` — **новый** общий helper: логический viewport, системный
  `TextScaler`, SafeArea/клавиатурные вставки, `expectNoFlutterError`, `expectFullyOnScreen`,
  `expectHitTestable`, `expectContained`.
* `test/widget/review/completion_adaptive_rm03_test.dart` — **новый**, 13 тестов.
* `test/widget/session/session_constructor_adaptive_rm03_test.dart` — **новый**, 10 тестов.
* `test/widget/review/session_completion_layout_test.dart` — 2 существующих теста переведены с
  «виджета прокрутки нет» на «`maxScrollExtent == 0`» (см. §12).
* `test/widget/review/session_completion_view_test.dart` — D-20: файл переведён на реальные
  Inter/Manrope (`setUpAll(loadTestFonts)`) и точка **320×720 @150 % с Undo** добавлена в
  проверяемый набор; устаревший комментарий про «переполняет hero» заменён объяснением
  (с реальными шрифтами точка проходит).

Локализация (ARB) не менялась — новых строк не потребовалось.

---

## 11. RED (до production-изменений)

### completion — `completion_adaptive_rm03_test.dart`: **8 passed, 5 failed**

| Тест | Точка | Expected → Actual |
|---|---|---|
| Classic full: матрица 6×3 | 320×720 @100 % | `takeException() == null` → `RenderFlex overflowed by 35 pixels on the bottom` |
| Classic + Undo: матрица | 320×720 @100 % | → `overflowed by 91 pixels` |
| Time Up: 320×720 @100/130/150 | 320×720 @100 % | → `overflowed by 27 pixels` |
| широкие значения 1234 / 1:04:12 | 320×720 @100 % | → `overflowed by 91 pixels` |
| Classic + длинное сообщение | 320×720 @100 % | → `overflowed by 215 pixels` |

Прошли: Practice (150 %, с Undo, с сообщением), 390×844 @150, 800×600 @150, SafeArea @150,
заблокированная Undo, низкое окно.

### конструктор — `session_constructor_adaptive_rm03_test.dart`: **1 passed, 10 failed**

| Тест | Точка | Expected → Actual |
|---|---|---|
| матрица 320 @100/130/150 | 320×720 @100 % | → `RenderFlex overflowed by 23 pixels on the right` |
| матрица 360/390/430/800 | 360×800 @150 % | → `overflowed by 109 pixels on the right` |
| каждая точка @150 % | 320×720 @150 % | → `overflowed by 149 pixels on the right`; `Row` `session_constructor_screen.dart:755`, `constraints w=288`, `Start.center = Offset(350, 684)` вне окна |
| лента + лимит минут | 320×720 @150 % | → `overlapped by 43 px` во внутреннем `Row` `material_ui/src/dropdown.dart:1691` |

---

## 12. GREEN

* `completion_adaptive_rm03_test.dart` — **13/13 passed**.
* `session_constructor_adaptive_rm03_test.dart` — **10/10 passed**.
* `session_completion_layout_test.dart` — 17/17 (2 теста обновлены, см. ниже).
* `session_completion_view_test.dart` — 15/15 (комментарий D-20 заменён проверяемым контрактом).
* `session_constructor_screen_test.dart` — 21/21, `session_constructor_flow_test.dart` — 5/5.
* `review_session_screen_test.dart` — 59/59, `practice_session_screen_test.dart` — 12/12.
* `session_undo_after_completion_flow_test.dart` — 5/5, `global_review_completion_test.dart` — 4/4.
* `unit/ui/session_completion_layout_test.dart` — 33/33, `completion_rating_strip_test.dart` — 5/5,
  `unit/review/session_completion_data_test.dart` — 7/7.
* Целевой регрессионный набор (13 файлов области): **206 passed, 0 failed**.

### Обновлённые существующие тесты (не ослабление)

1. `1280×800 и 320×720 @100 %: прежний лист, без scroll` → `… прокрутка не нужна`.
   Раньше проверялось **отсутствие виджета** `completion-sheet-scroll`; после RM-03 лист всегда
   использует одну компоновку, поэтому проверяется существо: `maxScrollExtent == 0`,
   лист прижат к низу, CTA в окне. Утверждение стало точнее, а не слабее.
2. `Practice: без блока метрик и без прокрутки` — то же (`maxScrollExtent == 0`).
3. `session_completion_view_test.dart`: `setUpAll(loadTestFonts)` + точка **320×720 @150 % с Undo**
   добавлена в набор (D-20). Раньше точка была исключена комментарием «переполняет hero» —
   с тестовым шрифтом `flutter_test` (глиф 1 em) она действительно переполнялась на 26 px именно
   поэтому; с реальными Inter/Manrope проходит. Комментарий заменён объяснением и покрытием.
   Остальные 14 тестов файла проходят без изменения утверждений.

---

## 13. Матрица после исправления (проверено тестами)

| Экран | Масштаб | Completion (Classic full / +Undo / Time Up / Practice / +notice) | Конструктор (панель, Start, форма) |
|---|---|---|---|
| 320×720 | 100 % | ✅ без overflow, CTA + Undo в окне | ✅ панель колонкой |
| 320×720 | 130 % | ✅ | ✅ |
| 320×720 | 150 % | ✅ (compact-ветка, тело листа прокручивается) | ✅ колонка, Start hit-testable |
| 360×800 | 100 % | ✅ | ✅ |
| 360×800 | 130 % | ✅ | ✅ |
| 360×800 | 150 % | ✅ | ✅ |
| 390×844 | 100 % | ✅ (композиция прежняя: лист натуральный) | ✅ |
| 390×844 | 150 % | ✅ | ✅ |
| 430×932 | 100 % | ✅ | ✅ |
| 430×932 | 150 % | ✅ | ✅ |
| 800×600 | 100 % | ✅ | ✅ |
| 800×600 | 150 % | ✅ | ✅ |
| 1536×1152 | 100 % | — (не в матрице §3.1) | ✅ колонка контента 1280, панель не растянута |
| 320×420 | 150 % | ✅ прокрутка страницы, CTA и Undo достижимы | — |

На 390×844 и 430×932 @100 % композиция не изменилась: лист остаётся натуральной высоты
(проверено `maxScrollExtent == 0`), hero растягивается, как раньше.

---

## 14. Результаты целевых тестов

```
test/widget/review/completion_adaptive_rm03_test.dart            13/13 passed
test/widget/session/session_constructor_adaptive_rm03_test.dart  10/10 passed
test/widget/review/session_completion_layout_test.dart           17/17 passed
test/widget/review/session_completion_view_test.dart             15/15 passed
test/widget/review/completion_rating_strip_test.dart              5/5 passed
test/unit/ui/session_completion_layout_test.dart                 33/33 passed
test/unit/review/session_completion_data_test.dart                7/7 passed
test/widget/session/session_constructor_screen_test.dart         21/21 passed
test/integration/session_constructor_flow_test.dart               5/5 passed
test/integration/session_undo_after_completion_flow_test.dart     5/5 passed
test/widget/review/review_session_screen_test.dart               59/59 passed
test/widget/review/practice_session_screen_test.dart             12/12 passed
test/widget/navigation/global_review_completion_test.dart         4/4 passed
```

Целевой набор вместе: **206 passed, 0 failed** (FVM 4.3.2, Flutter 3.47.9, Windows 11).

---

## 15. Полный тестовый набор

`fvm flutter test --no-pub --exclude-tags golden,live`

**4744 passed, 1 skipped, 0 failed, exit 0** (6:55) — чистый прогон на финальном дереве.
Baseline финального аудита — 4653 passed / 1 skipped.

---

## 16. `flutter analyze`

`fvm flutter analyze --no-pub` → **No issues found!**, exit 0 (81.2 s, финальное дерево).

---

## 17. Git до и после

| | До | После |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b` | `main` / `c00a46b` (без коммитов) |
| porcelain-строк | 505 | **508** |
| staged | 0 | 0 |
| modified | 114 | 114 |
| deleted / renamed | 0 / 0 | 0 / 0 |
| untracked | 391 | **394** (+3: helper + 2 новых теста) |

`git reset`, `git clean`, `git stash`, `git checkout`, `git add`, восстановление из HEAD — не
использовались; коммитов и push нет.

---

## 18. Пользовательские изменения

До начала работы в нужных файлах уже были незакоммиченные изменения:

* `lib/ui/session/session_constructor_screen.dart` — блок ADR-080 для «Ленты» (заголовок «Размер
  пула», `constructorLimitPoolValue`, скрытый `shuffle`, feed-подсказки). Diff изучен; hunks
  сохранены без изменений, правки RM-03 добавлены рядом (dropdown `isExpanded`, панель).
* `lib/ui/review/completion/` — весь каталог untracked (работа REDESIGN-13/23 и RM-02) — изменены
  только два файла и только в местах, описанных в §5.
* `lib/l10n/*`, `lib/ui/theme/app_tokens.dart`, `test/widget/session/session_constructor_screen_test.dart`,
  остальные `test/widget/review/*` — не трогались. Изменены только два теста завершения
  (`session_completion_layout_test.dart`, `session_completion_view_test.dart`), перечисленные
  в §10/§12; их изменения не удаляют утверждений, а уточняют их.

Ни один чужой hunk не перезаписан; `git status` по целевым путям показывает те же файлы, что и до
начала работы, плюс 3 новых файла.

---

## 19. Намеренно не тронуто

* **F-03 / RM-05** (разделение initial/retry результатов Study, индикация фазы) — вне RM-03.
* **RM-04** (документация ADR/STATE/KNOWN_LIMITATIONS) — не менялась; ADR не правились.
* **F-04** (`ref` после dispose), **F-07/F-08**, **F-12**, **F-17** — не затрагивались.
* **FSRS, Scheduler, движки, Undo, Time Budget, SessionBuilder/SessionConfig/SessionPlan,
  eligibility, Feed/Match/статистика/лимиты** — без изменений.
* **Feed End (`allowSheetScroll: false`)** — ветка оставлена как есть (вложенная прокрутка сломала
  бы свайп `PageView`). Известное ограничение: на окнах ниже ~500 px hero этой ветки всё ещё может
  переполняться (до RM-03 переполнялся сильнее); это не экран из области RM-03 и не покрыто
  матрицей §3.1 — кандидат в отдельный пункт плана.
* **Golden-тесты** — не запускались (тег `golden`, Linux CI); визуальная регрессия оценивалась
  геометрией и `takeException`, как в baseline.

---

## Приложение. Как проверялось

* Размеры — логические пиксели: `tester.view.physicalSize = size × dpr`,
  `devicePixelRatio`; системный масштаб — `platformDispatcher.textScaleFactorTestValue`
  (`MediaQuery.textScalerOf`), не локальные `fontSize`.
* Переполнение ловится `tester.takeException()` после каждого кадра (+ автоматический фейл
  «Multiple exceptions»); геометрия — `tester.getRect`; доступность действия —
  `hitTestOnBinding(center)` и реальный `tapAt(center)` со счётчиком.
* Шрифты — реальные Inter/Manrope (`loadTestFonts`): тестовый шрифт `flutter_test` рисует глиф
  шириной 1 em и даёт ложные переполнения (это и было причиной D-20).
