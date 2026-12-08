# AUD-18-02 — LaTeX-формула выходит за границы карточки (fixed)

**REDESIGN-20 · Wave 1.1.** Статус: **fixed** (2026-12-05, MSK).
Ветка `main`, HEAD до/после — `c00a46bfd1d04c0acf02c38fde4c18b153545098`.
Коммитов, push, reset/clean/stash/checkout, правок БД, FSRS, `review_logs`,
маршрутов, дизайн-токенов, ARB и `pubspec` нет.

**Проблема (аудит REDESIGN-18).** На 320 × 720 при системном кегле 150 %
формула `$T = 2\pi\sqrt{\dfrac{l}{g}}$` в ответе Classic шире текстовой
колонки карточки (240 px) и обрезается:

```
A RenderLine overflowed by 9.9 pixels on the right.
```

Доказательство «до» — `before/classic_formula_320x720_150pct.png` (байт-в-байт
совпадает с `Redesign/audit/final/integration/screenshots/regressions/r2_latex_overflow.png`
и `screenshots/B_classic/classic_formula_answer_320x720_150pct.png`).

---

## 1. Корневая причина

Цепочка (все звенья проверены по коду и рендерам):

1. `CardContentView` → `LatexText` (`lib/ui/cards/content/latex_text.dart`)
   для каждой inline-формулы создаёт `Math.tex(...)` и кладёт его в
   `WidgetSpan(alignment: middle)` без ограничения ширины/прокрутки.
2. Внутри `Text.rich` Flutter оборачивает **любой** `WidgetSpan`-ребёнок в
   `_RenderScaledInlineWidget` (`packages/flutter/lib/src/widgets/widget_span.dart`):
   ребёнок раскладывается на `maxWidth / textScaleFactor` и затем рисуется с
   масштабом `textScaleFactor`. При кегле 150 % и колонке 240 px формула
   получает **160 px**.
3. `Math` строит `RenderLine` (`flutter_math_fork`). Сама формула при
   `fontSize = 22 × 1.5 = 33 px` имеет собственную ширину **169.9 px**.
4. `RenderLine.performLayout` не переносит и не масштабирует выражение:
   `size = constraints.constrain(Size(mainPos, …))` (169.9 → 160) и
   `_overflow = mainPos - size.width` = **9.9 px**; `paint` клипует формулу по
   своей ширине и рисует debug-полосы: правая часть радикала/дроби теряется.
5. Тот же дефект воспроизводится во всех режимах, использующих общий рендер
   (Practice, Feed, Тест/Ввод/Верно-Неверно/Пары, cloze, варианты, diff):
   `latexTextSpans` (`latex_spans.dart`) делает ровно тот же `WidgetSpan`.
   Показательные RED-размеры: 272 px (длинная формула), 181 px (смешанный
   текст), 31 px (display-интеграл), 603/314/159 px (Study-режимы).

Это **не** CF-07 (переносы русских слов) и не размер карточки: обрезка
возникает из-за неадаптивного математического виджета, который не умеет ни
вписываться, ни прокручиваться.

## 2. Исправление

Новый общий компонент **`MathFormulaView`**
(`lib/ui/cards/content/math_formula_view.dart`):

- **A — формула помещается.** Размер не меняется, масштаб 1.0, отступов нет;
  baseline/выравнивание прежние (inline — `PlaceholderAlignment.middle`).
- **B — небольшое превышение.** Локальное уменьшение ровно до доступной
  ширины, но не ниже **0.9** — репро сжимается до **0.9417** (5.8 %), т.е.
  остаётся 141 % от базовых 22 px; высота уменьшается пропорционально.
- **C — значительное превышение.** Дальше не уменьшаем: блок занимает
  доступную ширину, выражение прокручивается по горизонтали при естественном
  размере символов. Начало видно сразу, конец достижим (тест доводит
  `ScrollPosition` до `maxScrollExtent`).

Как это сделано:

- `_RenderMathFormulaFit` (`RenderProxyBox`) в одном проходе раскладки отдаёт
  `SingleChildScrollView`-ребёнку неограниченную ширину, получает
  естественный размер (поэтому `RenderLine` **не** сообщает overflow),
  решает A/B/C и либо рисует как есть (A/C), либо масштабирует paint
  (B, `pushTransform`; hit-test/`applyPaintTransform` учитывают масштаб).
  Post-frame замера и пересборки нет — первый кадр уже итоговый.
- `SingleChildScrollView(horizontal, ClampingScrollPhysics)` создаётся всегда,
  но `Scrollable` с `ClampingScrollPhysics` не принимает drag, когда
  `minScrollExtent == maxScrollExtent`: в состояниях A/B жесты карточки
  (свайп «Верно/Неверно», тап, вертикальный скролл) не отнимаются, а в C —
  формула прокручивается жестом и не листает карточку.
- Desktop: `ScrollConfiguration.dragDevices` включает мышь (перетаскивание),
  `Shift`+колесо переводит вертикальный `PointerScrollEvent` в локальную
  горизонталь через `pointerSignalResolver` (только если прокрутка возможна;
  иначе событие уходит родителю).
- Подключено в двух точках: `latex_text.dart` (inline `WidgetSpan` и display
  `Padding`) и `latex_spans.dart` (все `CardText`/`InlineLatexText`/cloze/
  варианты/diff). `InlineLatexText`, `ClozeText`, `CardContentView`,
  Classic/Practice/Feed/Study-экраны не менялись — они наследуют поведение.
- `Math.texBreak()` не используется (в плане отклонён: части — отдельные
  `Math` с общей baseline-проблемой). Глобальный `TextScaler`, кегли,
  токены, ARB и зависимости не менялись.

## 3. Изменённые файлы

Production:

| Файл | Что |
|---|---|
| `lib/ui/cards/content/math_formula_view.dart` | **новый**: `MathFormulaView`, `kMathFormulaMinScale = 0.9`, render-объект, scroll-обвязка |
| `lib/ui/cards/content/latex_text.dart` | inline + display формулы обёрнуты в `MathFormulaView` |
| `lib/ui/cards/content/latex_spans.dart` | формулы вариантов/плиток/diff обёрнуты в `MathFormulaView` |

Тесты и инструменты:

| Файл | Что |
|---|---|
| `test/widget/cards/latex_overflow_test.dart` | **новый**, 19 тестов: три состояния компонента, репро, короткая/длинная/display, mixed, cloze, `CardContentView`, `InlineLatexText`, матрица 6 viewport × 3 масштаба, жест мыши/колеса, сохранность fallback |
| `test/widget/review/classic_latex_overflow_test.dart` | **новый**, 5 тестов: Classic 320×150 + матрица 18 рендеров, Practice, Feed, длинная формула со scroll и проверкой «карточка не листается» |
| `test/widget/study/study_mode_latex_test.dart` | +7 тестов: Тест/Ввод/Верно-Неверно/Пары/cloze на 320×150, прокрутка формулы не отвечает за карточку, короткая формула сохраняет свайп ответа |
| `test/helpers/test_fonts.dart` | `loadMathFonts()` — шрифты KaTeX для реалистичной ширины формул в тестах |

`test/helpers/test_fonts.dart` — существующий test-only хелпер «реальные шрифты
для тестов, где важна метрика текста» (создан REDESIGN-17). Изменение
**аддитивное**: добавлена `loadMathFonts()`, функция `loadTestFonts()` не
менялась; без шрифтов KaTeX `flutter_test` подменяет глифы шрифтом с шириной
1 em, и репро-ширина 169.9 px (а значит и 9.9 px overflow) не воспроизводится.
Дублировать 50 строк загрузчика в двух новых тестах не стали; другие общие
fake-хелперы не менялись.
| `tool/redesign20/render_test.dart` | harness реальных рендеров «до/после» (вне CI) |
| `tool/redesign20_spike/measure_test.dart` | замер естественной ширины формул (вне CI) |

## 4. RED → GREEN

RED (до правки; полные логи — `evidence/red-*.log`):

| Сценарий | Факт (assertion level) |
|---|---|
| `LatexText` 240 px, 150 %, репро | `A RenderLine overflowed by 9.9 pixels on the right.` |
| длинная формула | `… by 272 pixels` |
| mixed text + формулы | `… by 181 pixels` |
| display-формула | `… by 31 pixels` |
| `CardContentView` ответ | `… by 9.9 pixels` |
| `InlineLatexText` | `… by 72 pixels` |
| матрица 320×100 (длинная формула) | `… by 48 pixels` |
| Classic 320×150 / матрица / Practice | `… by 9.9 pixels` |
| Feed 320×150 | `… by 40 pixels` |
| Study Тест/Ввод | `… by 603 pixels` |
| Study Верно/Неверно | `… by 314 pixels` |
| Study Пары | `… by 159 pixels` (×4) |

GREEN: все три файла — **41 тест**, exit 0 (`evidence/green-*.log`).

## 5. Матрица и acceptance

| Проверка | Результат |
|---|---|
| 320×720 · 100/130/150, 360×800 · 100/130/150, 390×844, 430×932, 800×600, 1280×800 (18 рендеров Classic + 18 widget-матрицы) | 0 `RenderLine`/`RenderFlex` overflow |
| репро 320×150 | состояние **B**, масштаб `160/169.9 = 0.9417` (≥ 0.9), прокрутки нет, формула целиком внутри карточки |
| короткая формула (`$E=mc^2$`) | состояние **A**, `size(MathFormulaView) == size(Math)`, масштаб 1.0 |
| длинная формула (320×150) | состояние **C**, высота прежняя (масштаб 1.0), `maxScrollExtent = 271.9`, жест доводит до конца |
| display-интеграл 320×150 | **C** (271.3 px против 240; сжатие 0.885 < 0.9 — запрещено), прокрутка |
| широкие экраны 390/800/1280 × 100 % | **A** для всех четырёх формул матрицы |
| обычный текст без формул | `MathFormulaView` не появляется; `Text` прежний |
| скрытая формула (пошаговое раскрытие) | остаётся `Text`, не `Math` |
| ошибочная разметка LaTeX | прежний fallback, без крэша |
| cloze | пропуск раскрывается; длинная формула вписывается/прокручивается; сырых `{{`/`$` нет |
| жесты | Classic: drag по длинной формуле прокручивает её, карточка не меняется, ответ остаётся раскрытым; TrueFalse: drag по прокручиваемой формуле **не** отвечает, по короткой — отвечает свайпом как раньше; тап по карточке работает |
| системный кегль | не менялся; эффективный кегль B-репро ≈ 31.1 px (141 % от 22 px) |

## 6. Скриншоты «до/после»

Каталог `before/` снят на временно возвращённой legacy-проводке
(`git show HEAD:latex_text.dart`, `latex_spans.dart`); для пяти Classic-сценариев
`before/*.png` **байт-в-байт** совпадают с рендерами аудита REDESIGN-18
(FA5796…, 9C2EC8…, 8D999F…, D2D88C…, 84CDAF…). Каталог `after/` — те же
сценарии с исправлением. `screenshots/latex/` — выход harness
`tool/redesign20/render_test.dart` (вне CI). Контрольный прогон «до» в
`evidence/render-before-legacy.log` завершается ошибками `RenderLine
overflow` — это и есть воспроизведённый дефект; после возврата фикса файлы
восстановлены байт-в-байт (SHA-256 сверились), затем заново прогнаны 41
целевой и 542 связанных теста, analyze и полный набор.

- `compare_classic_320x720_150pct.png` — репро: обрезка + debug-полосы → формула целиком.
- `compare_classic_320x720_100pct.png`, `…_130pct.png`, `…_360x800_150pct.png` — паритет.
- `compare_classic_display_320x720_150pct.png`, `compare_feed_320x720_150pct.png`,
  `compare_study_test_…png`, `compare_study_truefalse_…png` — остальные режимы.
- `contact_sheet_long_formula_scroll.png` — начало и конец прокрутки длинной формулы.
- `contact_sheet_before_after.png` — обзор всех сценариев.

Пиксельный паритет (Pillow, `evidence/image-diff.txt`): fitting-случаи
отличаются на **2–6 пикселей** из 1–2 млн (max delta 2–8/255) — субпиксельная
растеризация одного глифа из-за отдельного repaint-boundary прокрутки; репро
320×150 отличается на 3.31 % (это и есть исправленная область: формула
показана целиком вместо обрезки).

## 7. Проверки

| Команда | Результат |
|---|---|
| `fvm flutter test --no-pub test/widget/cards/latex_overflow_test.dart` | 19 passed |
| `fvm flutter test --no-pub test/widget/review/classic_latex_overflow_test.dart` | 5 passed |
| `fvm flutter test --no-pub test/widget/study/study_mode_latex_test.dart` | 17 passed |
| связанные card/review/study тесты | в полном прогоне ниже |
| `fvm flutter test --no-pub` | **4123 passed + 4 skipped (live), exit 0** — `evidence/full-test.log` |
| `fvm flutter analyze --no-pub` | **No issues found!** — `evidence/analyze.log`/`analyze-final.log` |
| `fvm dart format --set-exit-if-changed …` (9 файлов) | 0 changed |
| golden-файлы проекта | не обновлялись (этих сценариев в golden нет) |

## 8. Ограничения и непроверенное

1. **Состояние C визуально «обрезано» до жеста.** Прокрутка не имеет
   постоянного индикатора/фейда: доступность конца подтверждена тестом и
   рендером, но discoverability — компромисс выбранного в плане подхода,
   отмеченный в `WAVE1_IMPLEMENTATION_PLAN.md` §3.3(3).
2. **Feed и «Тест» на 320 × 150** используют крупную типографику (ответ Feed /
   вопрос Study), поэтому даже репро-формула превышает 10 %-бюджет сжатия и
   попадает в C (прокрутка при естественном размере). Начало видно сразу.
   Это соответствует порогу 0.9, но визуально отличается от Classic-B.
3. **Nested auto-scale в cloze.** `ClozeText` кладёт `InlineLatexText` в
   `WidgetSpan`, а внутри него формула ещё раз в `WidgetSpan`: доступная
   ширина делится на кегль дважды (240 → 106.7 px). Компонент учитывает это
   как обычное ограничение; тест фиксирует.
4. **Cloze-разметка с вложенными `{}` внутри пропуска** (`{{c1::\dfrac{a}{b}}}`)
   не парсится доменным cloze-парсером — ограничение существует до задачи и
   не связано с AUD-18-02; в тестах используется формула без вложенных скобок.
5. **Тёмная тема/OpenDyslexic** для этих рендеров отдельно не снимались;
   компонент не зависит от темы (метрики шрифта и цвет наследуются).
6. **Реальные устройства/тач** не проверялись: жесты подтверждены
   widget-тестами (синтетические touch/mouse) и рендерами.
7. **Производительность** не замерялась: на формулу добавляется один
   горизонтальный `Scrollable` и один измерительный проход раскладки.
8. **Выделение текста** (selection) для формул не поддерживалось и раньше;
   компонент не добавляет/не убирает его.
9. **Границы задачи:** AUD-18-01/03/04/05 не трогались; CF-07 остаётся
   deferred; snackbar/completion/KPI не менялись.

## 9. Git

- Ветка `main`; HEAD до и после — `c00a46bfd1d04c0acf02c38fde4c18b153545098`.
- Изменены только: `latex_text.dart`, `latex_spans.dart`, `study_mode_latex_test.dart`
  (tracked); добавлены `math_formula_view.dart`,
  `latex_overflow_test.dart`, `classic_latex_overflow_test.dart` и
  тест-хелпер `test_fonts.dart` (последний уже был untracked до задачи).
- Все прочие незакоммиченные изменения рабочей копии (REDESIGN-04…18, CF-07
  spike) сохранены; reset/clean/stash/destructive checkout/commit/push не
  выполнялись. Полный status — `evidence/git-status-after.txt`.
