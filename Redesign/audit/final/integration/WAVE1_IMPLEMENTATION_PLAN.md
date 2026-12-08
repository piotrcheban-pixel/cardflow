# WAVE1_IMPLEMENTATION_PLAN — REDESIGN-19 · Wave 1

**Тип этапа.** Только план. `PLAN ONLY`, `STOP GATE`.
Production-код, тесты, `pubspec.yaml`/`pubspec.lock`, дизайн-токены,
golden-файлы, БД и маршруты **не менялись**. Коммитов и push нет.

**Срез.** Ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098`,
рабочее дерево — незакоммиченные REDESIGN-04…18 + CF-07 spike (64 modified
tracked + untracked-артефакты). Исходное состояние сохранено.

**Основа.** `Redesign/audit/final/integration/FINAL_INTEGRATION_AUDIT.md`,
`REGRESSIONS.md`, `SCREENSHOT_INDEX.md`, `TEST_SUMMARY.md`; `tool/audit18/`;
`Redesign/audit/final/ISSUES_REGISTER.md`, `FIX_PRIORITY_PLAN.md`; отчёты
Wave 1/2/3; `Redesign/journal/STATE.md`; `journal/STATE.md`.

**Дата.** 2026-12-05 (MSK).

---

## 0. Краткий итог

Wave 1 исправляет **пять** подтверждённых проблем REDESIGN-18:
`AUD-18-02` (P1, LaTeX), `AUD-18-01`, `AUD-18-03`, `AUD-18-04`, `AUD-18-05`
(P2). `AUD-18-01` включён в волну несмотря на P2: пока сообщение видно,
главная кнопка обучения молча не нажимается.

| ID | Суть | Рекомендованное решение | Основная область | Риск |
|---|---|---|---|---|
| **AUD-18-02** | формула шире текстовой колонки Classic на 320×720×150 % (`RenderLine`, 9.9 px) | локальное «вписывание» формулы `FittedBox(scaleDown)` в общем `MathFormulaView`; fitting-формулы не меняются | `lib/ui/cards/content/latex_text.dart`, `latex_spans.dart` + новый `math_formula_view.dart` | средний: общий рендер всех режимов |
| **AUD-18-01** | snackbar из предыдущего экрана полностью перекрывает док «Показать ответ»/оценки | перенос активного сообщения в существующий in-flow `SessionNotice` над доком; `StudyScene` получает слот notice; сообщения Study-режимов переводятся с `showAppMessage` на `showSessionNotice` | `session_notice.dart`, `deck_actions.dart`, `app.dart`, `study_scene.dart`, экраны Classic/Practice/Study | средний: много экранов, общий feedback |
| **AUD-18-03** | CTA «К колоде» на 320×150 частично ниже сгиба (bottom 739 при 720) | в compact-ветке completion с метриками — CTA закреплён внутри листа, содержимое прокручивается; hero не растягивает страницу | `session_completion_view.dart` | средний: общий view для 5 сценариев |
| **AUD-18-04** | KPI «К повторению» рвётся по буквам на 320×150 | измеряемые адаптивные колонки KPI: 1 колонка при 320×150, 2 на 320×130/360×150, 4 на широком при 100 % | `decks_screen.dart` + новый `decks_metrics_layout.dart` | низкий/средний: только главная |
| **AUD-18-05** | метки «Уверенно»/«Сложные» рвутся по буквам на 320×150 | измеряемые 1–3 колонки метрик завершения; на 320×150 — 2 колонки | `session_completion_view.dart` (+ helper) | низкий/средний: та же область, что 03 |

**Рекомендуемый порядок реализации:**
`AUD-18-02` → `AUD-18-01` → `AUD-18-03 + AUD-18-05` (один writer,
один файл) → `AUD-18-04` → волновая верификация.

**Почему именно так:** P1 первым; notice-инфраструктура приземляется до
проверок сессий; CTA и метки завершения делят один файл, поэтому чинятся
одним этапом; KPI независим и может выполняться параллельно с completion
отдельным исполнителем (write-scope не пересекается).

**Главные принципы, которые план фиксирует:**
- 320×720 + 150 % остаются поддерживаемой конфигурацией; clamp системного
  текста, глобальное уменьшение кегля, ellipsis вместо полного текста и
  исключение 320/150 % из матрицы запрещены.
- Каждое исправление — локальная адаптивная раскладка/поведение, а не
  глобальная перестройка интерфейса.
- Для каждой проблемы сначала создаётся красный тест, воспроизводящий
  дефект, затем минимальная правка.
- Никаких новых строк ARB в Wave 1 (все тексты уже есть); новых
  зависимостей нет; LaTeX — только `flutter_math_fork`.

---

## 1. Подготовка

### 1.1. Прочитано

- `AGENTS.md` (полностью, включая правила мобильной композиции, TDD,
  golden, запреты и ретроспективы; в т.ч. «первичные действия длинного
  экрана — в `bottomNavigationBar`», запрет глобального clamp текста,
  LaTeX только `flutter_math_fork`);
- `SPEC.md` §A8.1–A8.5 (промпт, провайдеры, парсеры, схема A8.4,
  пайплайн; LaTeX-валидация — отдельный слой, в Wave 1 не меняется);
- `journal/STATE.md` (REDESIGN-13…18, CF-07 spike, REDESIGN-04/05/17);
- `Redesign/journal/STATE.md` (REDESIGN-18, CF-07, Wave 3, completion,
  feed, главная);
- `Redesign/audit/final/ISSUES_REGISTER.md` (CF-01…CF-38, статусы и
  закрытые контракты CF-11/CF-18);
- `Redesign/audit/final/integration/FINAL_INTEGRATION_AUDIT.md`,
  `REGRESSIONS.md`, `SCREENSHOT_INDEX.md`, `TEST_SUMMARY.md`;
- `Redesign/audit/final/FIX_PRIORITY_PLAN.md`, `SCORECARD.md`;
- отчёты `Redesign/audit/fixes/wave1|wave2|wave3/*`, особенно CF-11
  (KPI статистики), CF-18 (`AppActionBar` итогов Study), CF-22
  (`RenderShiftedBox`, один проход раскладки), Practice/Study.

### 1.2. Изучен фактический harness

`tool/audit18/`:
- `support.dart` — `AuditView`, `setView`, `drainExceptions`, `classify`,
  фикстуры (`formulaCard`, `textCard`, `manySummaries`, `sessionWith`);
- `repro_test.dart` — R1 snackbar/док, R2 LaTeX, R3 in-flow notice,
  R4 completion CTA; пишет `evidence/repro.tsv` и PNG;
- `matrix_test.dart` — 313 матричных рендеров; формула и завершение
  в `B_classic`, главная — в `A_home`;
- `matrix2_test.dart`, `scenarios_test.dart`, `invariants_test.dart`.

Фактические доказательства просмотрены:
- `screenshots/regressions/r1_snackbar_over_dock.png` (бар полностью
  перекрывает синюю кнопку);
- `screenshots/regressions/r2_latex_overflow.png` (формула обрезана
  правой границей карточки, видны debug-полосы);
- `screenshots/regressions/r4_completion_320_150.png` (CTA «К колоде»
  срезан снизу, метки «Уверенн/о», «Сложны/е»);
- `screenshots/A_home/home_many_320x720_150pct.png` (`К / ПОВТОРЕНИ / Ю`);
- `evidence/repro.tsv`, `evidence/matrix.tsv`.

### 1.3. Изучены исходники и тесты

Production:
`lib/ui/cards/content/{card_content_view,latex_text,latex_spans,inline_latex_text,cloze_text,card_text}.dart`;
`lib/ui/review/classic/{classic_study_scene,classic_study_card,classic_control_dock}.dart`;
`lib/ui/review/{review_session_screen,practice_session_screen,session_notice}.dart`;
`lib/ui/review/study_frame/{study_scene,study_action_dock,study_frame_metrics}.dart`;
`lib/ui/review/completion/{session_completion_view,session_completion_theme,completion_rating_strip}.dart`;
`lib/ui/study/{typing_screen,multiple_choice_screen,true_false_screen,match_screen}.dart`;
`lib/ui/decks/{decks_screen,deck_actions}.dart`;
`lib/ui/theme/{app_theme,app_typography,app_tokens}.dart`;
`lib/ui/app.dart`; `lib/ui/components/{app_action_bar,app_layout}.dart`.

Тесты:
`test/widget/review/{review_session_screen_test,practice_session_screen_test,session_completion_view_test,classic_study_redesign_test,review_gates_test,classic_short_question_test}.dart`;
`test/widget/study/{study_frame_test,study_action_dock_test,study_mode_latex_test,study_results_cta_test,typing_mode_redesign_test,test_mode_redesign_test,true_false_mode_redesign_test,match_mode_redesign_test}.dart`;
`test/widget/cards/{latex_render_fix_test,card_content_test,card_text_test}.dart`;
`test/widget/decks/{decks_adaptive_test,decks_redesign_test,decks_polish_test}.dart`;
`test/widget/statistics_kpi_layout_test.dart` (образец проверки «слово не
рвётся»).

Flutter-зависимости (для понимания причины, не для правки):
`flutter_math_fork-0.7.4/lib/src/render/layout/line.dart` (RenderLine),
`.../widgets/math.dart` (`texBreak`), `.../doc/line_breaking.md`;
Flutter 3.47.9 `scaffold.dart`, `paragraph.dart`, `snack_bar.dart`,
`proxy_box.dart`.

### 1.4. Git

| Проверка | Значение |
|---|---|
| Ветка | `main` |
| HEAD | `c00a46bfd1d04c0acf02c38fde4c18b153545098` |
| До этапа | 64 modified tracked + большой untracked-набор (REDESIGN/audit/tool) |
| После этапа | не изменился; единственное добавление — этот план в уже untracked `Redesign/` |

Запрещённые операции не выполнялись: reset/clean/stash/destructive
checkout/commit/push.

---

## 2. Утверждённый объём и правила адаптивности

### 2.1. Состав Wave 1

| ID | Приоритет | Проблема | Почему в волне |
|---|---|---|---|
| `AUD-18-02` | P1 | LaTeX выходит за карточку на 320×720×150 % | единственный P1; формула нечитаема |
| `AUD-18-01` | P2 | snackbar полностью перекрывает кнопку «Показать ответ» | блокирует главное действие обучения |
| `AUD-18-03` | P2 | CTA завершения Classic ниже сгиба на 320×150 | финальное действие сценария требует прокрутки |
| `AUD-18-04` | P2 | KPI «К повторению» рвётся по буквам | обязательная матрица 320–390×150 % |
| `AUD-18-05` | P2 | метки «Уверенно»/«Сложные» рвутся по буквам | финальный экран режима |

Ничего нового в волну не добавляется. `AUD-18-06…10`, `StudyResultsView`,
CF-07 и прочее — §12.

### 2.2. Что запрещено

- ограничивать системный `TextScaler`/возвращать clamp 115 %;
- глобально уменьшать шрифт/токены ради overflow;
- скрывать содержимое или заменять полный текст ellipsis;
- исключать 320 px или 150 % из поддерживаемой матрицы;
- менять бизнес-логику (FSRS, `review_logs`, движки, БД), маршруты,
  схему карточки, генерацию данных;
- ослаблять/удалять тесты, ставить `// ignore:` без ADR.

### 2.3. Предпочтительные средства

Локальная адаптивная раскладка; 1 колонка для конкретной группы; смена
Row → Column; перенос целых слов; увеличение доступного пространства;
локальная прокрутка, где она семантически оправдана; локальное
вписывание математического виджета (для формулы). Решение принимается
для каждого компонента отдельно — весь интерфейс в одну колонку не
переводится.

---

## 3. AUD-18-02 — LaTeX выходит за границы карточки

### 3.1. Воспроизведение и факты

**Сценарий:** Classic, оборот карточки с ответом
`$T = 2\pi\sqrt{\dfrac{l}{g}}$`, 320×720, кегль 150 %.
**Факт:** `A RenderLine overflowed by 9.9 pixels on the right.`
Правая часть радикала/дроби уходит за текстовую колонку и обрезается
карточкой; в debug поверх формулы полосы переполнения.

Доказательства:
`Redesign/audit/final/integration/screenshots/B_classic/classic_formula_answer_320x720_150pct.png`,
`.../screenshots/regressions/r2_latex_overflow.png`,
`.../evidence/matrix.tsv` (единственный `overflow` из 313 матричных
рендеров), `.../evidence/repro.tsv` (R2).

Геометрия (из аудита и кода):
- `ClassicStudyTheme.cardWidth`: 320 − 2×20 = **280 px**;
- `ClassicStudyCard._buildAnswer` padding по бокам `AppSpacing.lg` = 20 →
  текстовая колонка **240 px**;
- ответ `AppTypography.studyAnswer` 22 px × пользовательский 150 % = 33 px;
  естественная ширина формулы ≈ **249.9 px**;
- разница **9.9 px** — ровно сообщение `RenderLine`.

**Важное уточнение по документации.** `REGRESSIONS.md` говорит, что
дефект «воспроизведён также на 320×720 100 %». В `matrix.tsv` такого
кейса нет; арифметика (≈166 px при 100 % < 240) не подтверждает
переполнение. В red-фазе 320×100 % обязательно включается в матрицу
формул; считаем утверждение о 100 % **неподтверждённым до теста**, а не
второй проблемой.

### 3.2. Фактическая цепочка рендеринга и точная причина

1. `CardContentView.build` (`lib/ui/cards/content/card_content_view.dart`)
   для стороны с формулой кладёт `LatexText(source: text, revealed: ...)`
   в `DefaultTextStyle.merge` со стилем стороны
   (`card_content_view.dart:183–206`).
2. `LatexText` (`latex_text.dart:41–97`) для каждой inline-формулы
   создаёт `Math.tex(...)` и оборачивает его в
   `WidgetSpan(alignment: middle)` (`:77–97`); display-формула идёт
   отдельным блоком (`:85–92`). Ограничения ширины/прокрутки/переноса
   нет — виджет отдаётся как есть.
3. Остальные режимы (Study, cloze, варианты, diff) используют
   `latexTextSpans` (`latex_spans.dart:42–53`), который делает то же
   самое: `WidgetSpan(child: Math.tex(...))`. Поэтому дефект общий для
   всех режимов, а не только Classic.
4. `Math.tex` строит AST; рендер — `RenderLine` из `flutter_math_fork`.
   В `RenderLine.performLayout`:
   - `size = constraints.constrain(Size(mainPos, ...))` — ширина
     зажимается до доступной (`.../line.dart:403–404`);
   - `_overflow = mainPos - size.width` — незажатая естественная ширина
     минус зажатая (`:408`);
   - `paint` при `_hasOverflow` клипует по своей ширине и вызывает
     `paintOverflowIndicator` (`:514–558`).
   То есть `Math` **не переносит** формулу и не масштабирует её: он
   рисует её шире контейнера и сообщает overflow.
5. `WidgetSpan`-ребёнок в `RenderParagraph` получает
   `BoxConstraints(maxWidth: maxWidth)` (`Flutter
   packages/flutter/lib/src/rendering/paragraph.dart:194–204`), где
   `maxWidth` — ширина текстовой колонки 240 px. Естественная ширина
   249.9 px → `RenderLine` overflow 9.9 px.
6. `Material(... clipBehavior: Clip.antiAlias)` карточки обрезает
   нарисованное, поэтому пользователь видит только часть формулы.

**Вывод.** Причина — не перенос русского слова (CF-07), не размер
шрифта и не ширина карточки вообще, а **неадаптивный математический
виджет**: `Math` не умеет ни переноситься, ни вписываться в ограничение,
а `LatexText`/`latexTextSpans` не дают ему такой адаптации.

### 3.3. Сравнение вариантов

| Вариант | Как работает | Плюсы | Минусы/риски | Решение |
|---|---|---|---|---|
| **1. Перенос по математическим операторам** | `Math.tex(...).texBreak()` (`flutter_math_fork`, TeX 18.6) → части `Math`, сложить в `Wrap`/лоточный layout | сохраняет 150 %; не режет атомы; смысл не меняется | библиотека рвёт только **внешние** `bin`/`rel` (не внутри `{}`, дробей, индексов); части — отдельные `Math` с разными высотами; `Wrap` не выравнивает по базовой линии, наивный `Wrap` ломает вертикальный ритм; для одного длинного атома/дроби всё равно нужен fallback; нужен собственный flow-renderobject | **не сейчас**; записать как будущее улучшение/ADR |
| **2. Адаптация ширины/layout формулы** — локальное `FittedBox(scaleDown)` | формула получает неограниченную ширину, затем при необходимости уменьшается до колонки; fitting-формула геометрически остаётся прежней (scale = 1) | один общий компонент на все вызовы; никогда не обрезает; не меняет смысл/токены/зависимости; 320×150 — масштаб ≈0.96, т.е. формула остаётся ~144 % от базового кегля | при экстремально длинной формуле локальный масштаб может стать мелким; это компромисс, а не обрезка | **рекомендуется** |
| **3. Локальная горизонтальная прокрутка** | `SingleChildScrollView(horizontal)` вокруг `Math` | сохраняет ровно 150 %, атомы не рвутся | формула визуально остаётся срезанной до жеста; discoverability и a11y хуже; на desktop колесо мыши по умолчанию не скроллит горизонталь; нужен индикатор/фейд | fallback, если владелец запретит локальное масштабирование |
| **4. Другие** | уменьшить padding карточки, расширить карточку, вынести display-формулу на строку | просто | 240 → 248 при padding 16 всё ещё меньше 249.9; не общее решение; display-перенос не покрывает inline | отклонено |

**Почему не вариант 1 в Wave 1.** `texBreak` в установленной версии
действительно есть (`flutter_math_fork-0.7.4/lib/src/widgets/math.dart:220–270`,
`doc/line_breaking.md`), но это «standard TeX style, only the outermost
level»: он не рвёт вложенные дроби/корни/индексы, а части — самостоятельные
`Math`-виджеты. Чтобы не потерять базовую линию и межоператорные пробелы,
нужен собственный `RenderBox` с укладкой частей по строкам и baseline-
выравниванием; это отдельный компонент с высоким визуальным риском. Для
P1-фикса в волне это несоразмерно. План фиксирует `texBreak` как
направление для отдельного ADR, если владелец потребует полный размер
для произвольно длинных формул.

### 3.4. Рекомендуемое решение

**Локальное вписывание математического виджета** через новый общий
`MathFormulaView`:

```dart
// lib/ui/cards/content/math_formula_view.dart
import 'package:material_ui/material_ui.dart';

/// Локально вписывает формулу в доступную ширину, не меняя
/// системный/карточный масштаб текста. Формула, которая помещается,
/// остаётся ровно своего размера (scaleDown никогда не увеличивает).
class MathFormulaView extends StatelessWidget {
  const MathFormulaView({
    required this.child,
    this.alignment = AlignmentDirectional.centerStart,
    super.key,
  });

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: child,
    );
  }
}
```

Точки применения:
- `latex_text.dart`:
  - inline: `inline.add(WidgetSpan(alignment: middle,
    child: MathFormulaView(child: math)))`;
  - display: `children.add(Padding(..., child:
    MathFormulaView(alignment: Alignment.center, child: math)))`;
  - скрытая формула (`clozeHiddenAnswer`) не оборачивается — это текст,
    не Math;
- `latex_spans.dart`: `WidgetSpan(alignment: middle,
  child: MathFormulaView(child: Math.tex(...)))`;
- `InlineLatexText`, `ClozeText`, `CardContentView`, `ClassicStudyCard`,
  Study-экраны **не меняются** — они наследуют поведение через общие
  функции.

Поведение:
- если естественная ширина ≤ доступной — `FittedBox` принимает размер
  ребёнка, визуально и по геометрии ничего не меняется;
- если шире — `FittedBox` отдаёт `Math` неограниченную ширину (поэтому
  `RenderLine` не сообщает overflow) и масштабирует весь виджет
  `scaleDown` до колонки; высота уменьшается пропорционально;
- `MathStyle`, `textStyle`, `parseError`, `onErrorFallback` не меняются;
- формула не обрезается, не рвётся, не переводится в текст;
- `scaleDown` никогда не увеличивает формулу (нет «раздувания» на
  широком экране).

Проверка масштаба на репро: 240 / 249.9 ≈ **0.960** → эффективный кегль
≈ 33 × 0.96 = 31.7 px (это всё ещё ~144 % от базовых 22 px). На 360×800
формула помещается (колонка 280 px) и остаётся 1.0.

**Область действия.** Решение общее для всех режимов, использующих
общий рендер: Classic/Practice (`CardContentView` → `LatexText`), Feed,
Study-режимы, cloze, варианты, diff `Ввода`, списки ошибок. Локальная
область не нужна — адаптация нужна именно общему компоненту.

**Ограничение, которое фиксируется явно.** Для экстремально длинной
формулы коэффициент может стать ниже читаемого (например, 0.5). Это
осознанный компромисс Wave 1: формула остаётся целиком, но меньше; если
владелец потребует сохранять полный кегль для любых формул, отдельной
задачей делается multiline TeX-flow (`texBreak` + baseline-layout) или
горизонтальный viewport. В Wave 1 это не реализуется и не маскируется:
в отчёте будет указано фактическое минимальное значение на тестовых
формулах.

### 3.5. Риски и меры

| Риск | Мера |
|---|---|
| Изменение общего рендера всех режимов | fitting-формулы проверяются на неизменность размеров; полный набор тестов; PNG «до/после» для Classic/Feed/Study, текстовые карточки — parity |
| `FittedBox` меняет line-height формулы даже при scale=1 | проверить `getSize(FittedBox) == getSize(Math)` для fitting-кейсов; golden/реальный рендер; при расхождении — вернуть прямую ветку для fitting-кейса нельзя без измерения, поэтому фиксируется допустимое субпиксельное расхождение, а не обрезка |
| Очень длинная формула становится мелкой | тест фиксирует фактический масштаб; ограничение в отчёте; fallback-план §3.3(3) |
| `WidgetSpan` с широким FittedBox занимает отдельную строку | допустимо: при overflow формула и так не помещается рядом с текстом; обычный текст/несколько формул проверяются |
| Cloze: формула внутри `WidgetSpan` с baseline | тест cloze с формулой в пропуске и вокруг; interaction раскрытия сохраняется |
| Ошибка парсинга LaTeX | `onErrorFallback` не меняется; fallback-текст тоже вписывается, не исчезает |

### 3.6. Тесты

**Красная фаза (до правки):**
- новый `test/widget/cards/latex_overflow_test.dart`:
  - `LatexText` в `SizedBox(width: 240)` при `textScaleFactorTestValue =
    1.5` с `$T = 2\pi\sqrt{\dfrac{l}{g}}$`;
  - ожидание: `tester.takeException()` is null; факт: строка
    `A RenderLine overflowed by 9.9 pixels on the right.` — red.
- интеграционный Classic: `ReviewSessionScreen` 320×720@150, карточка
  `formulaCard`, reveal; тот же exception.
- фиксировать в red-логе ожидаемое/полученное (assertion-level), как
  требует ретроспектива итерации 0.

**Зелёная фаза — постоянные тесты:**
1. `test/widget/cards/latex_overflow_test.dart` (новый):
   - короткая `$E=mc^2$`; репро-формула; длинная
     `$S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$`;
     смешанный текст `Найдите $x$ из $x_{1,2}=\dfrac{-b\pm\sqrt{b^2-4ac}}{2a}$ при $a\ne0$`;
     display `$$\int_0^\infty e^{-x^2}dx=\dfrac{\sqrt\pi}{2}$$`;
     несколько формул в одном тексте;
   - для каждого: нет exception, нет сырых `$…$`, `Math.parseError == null`,
     `find.byType(Math)` не меньше числа формул, `FittedBox` внутри
     `LatexText`/`InlineLatexText` присутствует, `FittedBox.size.width <=
     доступная ширина`;
   - fitting-кейс: размеры `FittedBox` и `Math` равны (scale 1);
   - overflow-кейс: `FittedBox.size.width < Math.size.width` и
     `FittedBox.width / Math.width >= 0.9` для репро; для длинной —
     зафиксировать фактическое значение, не ниже 0.7 (если ниже —
     остановиться и вернуться к варианту 3/1, не «подкручивать» тест);
   - матрица 320/360/390 × 100/130/150 и 800/1280 × 100.
2. `test/widget/review/classic_latex_overflow_test.dart` (новый):
   - Classic 320×720@150, reveal: нет exception; ответ виден; панель
     оценок появляется; формула не исчезла (`Math` найден);
   - Practice 320×150: тот же рендер;
   - Feed 320×150: формула на обеих сторонах, нет overflow (feed
     использует `CardContentView`).
3. `test/widget/study/study_mode_latex_test.dart` (дополнить):
   - длинная формула в вопросе Test/Typing/TrueFalse/Match — нет
     exception; Math на месте; raw `$` нет; cloze-кейс с формулой в
     пропуске.
4. `test/widget/cards/latex_render_fix_test.dart` (не ломать):
   - существующие проверки количества `Math`, стилей, fallback
     остаются зелёными; при необходимости добавить проверку, что
     `FittedBox` не появляется для текста без формул.
5. Реальный рендер/аудит: PNG «до» — уже есть `r2_latex_overflow.png`;
   «после» — `Redesign/audit/fixes/wave1/screenshots/latex/…` (repro +
   матрица 320/360/390×150 + display/cloze/mixed), см. §9.

**Критерий прохождения:**
- ни одного `RenderLine`/`RenderFlex` overflow на формулах во всей
  матрице;
- формула читается целиком (визуально и по размеру FittedBox в
  пределах колонки);
- fitting-формулы не изменили размер (scale = 1);
- `find.byType(Math)` и `parseError` не изменились;
- текст без формул не затронут.

### 3.7. Критерии приёмки AUD-18-02

- 320×720 × 100/130/150, 360×800 × 150, 390×844 × 150 — нет overflow
  и нет визуальной обрезки формулы;
- Classic, Practice, Feed, Test/Typing/TrueFalse/Match, cloze, mixed,
  multiple formulas — проходят;
- математический смысл не изменён (нет правки LaTeX-строки; AST и
  стиль те же);
- никакого глобального уменьшения шрифта/карточки; fitting-формулы
  пиксельно прежние (проверка размеров + рендер);
- ни одной новой зависимости и ни одного нового ARB-ключа.

---

## 4. AUD-18-01 — Snackbar перекрывает нижний док

### 4.1. Воспроизведение и факты

**Сценарий S1:** создать карточку → «Карточка создана» → в течение
времени жизни сообщения открыть колоду → «Начать сессию» → «Классика» →
нажать «Показать ответ».
**Viewport:** 390×844, 100 % (воспроизводится на любом, где виден док).

Факт из `evidence/repro.tsv` (R1):
- `SnackBar` semantics/хит-зона: `(0,774)–(390,844)`;
- кнопка «Показать ответ»: `(20,780)–(370,832)`;
- полное перекрытие; `revealedWhileSnackbar=false`; после автоскрытия
  `revealedAfterSnackbar=true`.
Скриншот: `screenshots/regressions/r1_snackbar_over_dock.png`,
`scenarios/s1_classic_answer.png`.

`REGRESSIONS.md` относит к тому же дефекту Classic/Practice/Study-режимы
и нижние доки завершения. R3 подтверждает, что **внутрисессионные**
сообщения (`SessionNoticeMixin`) корректны и панель оценок не
перекрывают; проблема — именно **глобальный SnackBar из предыдущего
экрана**, который живёт в root `ScaffoldMessenger` и переезжает через
маршрут.

### 4.2. Текущая архитектура: Scaffold, ScaffoldMessenger, Overlay, док

1. `CardFlowApp` создаёт `MaterialApp.router`; `ScaffoldMessenger`
   создаётся внутри `MaterialApp` и является **корневым** для всех
   маршрутов (`lib/ui/app.dart:220–283`).
2. `showAppMessage` (`lib/ui/decks/deck_actions.dart:31–42`) вызывает
   `ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(...)`.
   Сообщение живёт в messenger, а не в экране; при переходе на другой
   маршрут оно продолжает показываться (это и есть S1).
3. Оформление — `SnackBarThemeData(behavior: floating,
   insetPadding: ... bottom 20)` (`lib/ui/theme/app_theme.dart:355–374`).
4. В `Scaffold` floating SnackBar позиционируется от `contentBottom`,
   который учитывает `bottomNavigationBar` и `persistentFooterButtons`
   (`Flutter scaffold.dart:1047–1091`; без FAB база —
   `contentBottom`, `:1226–1245`). В экранах сессий
   `Navigator/Scaffold` **не имеет** `bottomNavigationBar`: док — это
   дочерний виджет body:
   - Classic/Practice: `ClassicStudyScene` (`classic_study_scene.dart:134–199`),
     `ClassicControlDock` последним элементом `Column`;
   - Study: `StudyScene` (`study_scene.dart:78–92`), док — последний
     элемент `Column`.
   Поэтому Scaffold считает низ экрана свободным и ставит snackbar
   ровно поверх дока. Overlay здесь ни при чём: `SnackBar` — ребёнок
   `Scaffold`, а не root Overlay.
5. У сессий уже есть правильный in-flow механизм:
   `SessionNoticeMixin` + `SessionNotice` (`lib/ui/review/session_notice.dart`),
   который живёт над доком: Classic `classic_study_scene.dart:186–197`
   (Positioned над `dockHeight`), Practice то же; сообщение
   закрывается крестиком и само исчезает через 4 с. Это наследие D4/F23:
   визуально `SessionNotice` — тот же `inverseSurface`/радиус/поля, что
   у snackbar.

### 4.3. Почему не «просто подвинуть snackbar/док»

Рассмотрены и отклонены:

| Вариант | Почему не выбран |
|---|---|
| Перенести док в `Scaffold.bottomNavigationBar` | тогда floating SnackBar действительно окажется над доком (нативное поведение Scaffold), но: (а) `bottomNavigationBar` **не поднимается над экранной клавиатурой** (`viewInsets`) — в «Вводе ответа» док с «Проверить» уйдёт под клавиатуру; (б) это перестройка 6 экранов + 2 общих сцен + safe-area, высокий риск регрессий Classic/Practice/Study; (в) completion CTA и Feed не решаются автоматически |
| Фиксированный `SnackBar.margin` с высотой дока | сообщение создаётся **до** перехода в сессию и не знает про док; маршрут меняется после; margin не пересчитывается |
| Спрятать snackbar при входе в сессию | теряется обратная связь (нарушает требование «не удалять обратную связь»); R1 показывает, что пользователь не понимает, почему кнопка не работает |
| Вложенный `ScaffoldMessenger` | root snackbar не показывается в сессии (снова скрытие feedback), а не переносится над доком |
| Собственный root-Overlay toast | новый общесистемный механизм сообщений, дублирование SnackBar/semantics; вне Wave 1 и вне необходимой области |

### 4.4. Рекомендуемое решение: adoption в in-flow SessionNotice

Сохраняем существующую систему сообщений и уже принятый `SessionNotice`,
но **переносим активное сообщение из предыдущего экрана в in-flow notice
сессии** и очищаем корневой snackbar. Сообщение остаётся видимым,
оказывается над доком и не перехватывает тапы. Дополнительно все
собственные сообщения сессионных экранов переводятся на тот же notice.

#### 4.4.1. Новый чистый компонент

`lib/ui/components/app_message_relay.dart`:

```dart
/// Последнее сообщение приложения, показанное snackbar-ом.
/// Нужен, чтобы сессионный экран мог перенести его в in-flow notice.
class AppMessageRelay {
  static String? _text;
  static DateTime? _shownAt;
  static Duration _duration = Duration.zero;

  static void remember(
    String text, {
    Duration duration = const Duration(seconds: 4),
    DateTime? now,
  });

  /// Возвращает текст, если сообщение ещё живо; всегда очищает relay.
  static String? takeActive({DateTime? now});

  static void reset(); // только для тестов
}
```

- `remember` вызывается из `showAppMessage` (4 с — дефолт SnackBar),
  из `showArchivedUndoSnackbar` (8 с) и из двух уведомлений `app.dart`
  (4 с / 12 с);
- `takeActive` учитывает прошедшее время; просроченное не показывается
  и очищается;
- никаких таймеров внутри relay — детерминированные unit-тесты.

#### 4.4.2. `showAppMessage`

`deck_actions.dart:31–42` — перед `showSnackBar`:
`AppMessageRelay.remember(message);` (визуально и API не меняется).
`showArchivedUndoSnackbar` — `remember(l10n.deckArchivedMessage,
duration: 8s)`; action «Отменить» остаётся принадлежностью deck-экрана
(см. ограничения).

#### 4.4.3. `SessionNoticeMixin`

В `session_notice.dart` добавить однократное adoption в
`didChangeDependencies`:

```dart
bool _adoptedAppMessage = false;

@override
void didChangeDependencies() {
  super.didChangeDependencies();
  if (_adoptedAppMessage) return;
  _adoptedAppMessage = true;

  final messenger = ScaffoldMessenger.maybeOf(context);
  final pending = AppMessageRelay.takeActive();
  // Очищаем и текущий, и очередь — иначе старый snackbar «вынырнет»
  // после clearSnackBars().
  messenger?.clearSnackBars();
  messenger?.removeCurrentSnackBar();

  if (pending == null) return;
  _sessionNotice = pending;
  _sessionNoticeTimer?.cancel();
  _sessionNoticeTimer = Timer(const Duration(seconds: 4), () {
    if (mounted) setState(() => _sessionNotice = null);
  });
}
```

- `clearSnackBars` + `removeCurrentSnackBar` — чтобы не было ни одного
  кадра с перекрытием и чтобы очередь не показала старое сообщение;
- `takeActive` выполняется один раз на экран; повторные
  `didChangeDependencies` (тема/локаль) ничего не делают;
- если сообщения не было, но был чужой snackbar (например, DB recovery),
  он всё равно очищается — иначе он перекрыл бы док;
- текст попадает в существующий `_sessionNotice`; `SessionNotice`
  показывается над доком (Classic/Practice уже так умеют).

#### 4.4.4. `SessionNotice`: полный длинный текст и семантика

Сейчас `SessionNotice` (`session_notice.dart:64–72`) ограничивает текст
`maxLines: 2` + ellipsis. Для требования «длинное сообщение» это
недопустимо: сообщение — временная обратная связь, но скрывать его
хвост нельзя. План:
- убрать `maxLines`/`overflow: ellipsis` у `Text(message)`, оставить
  естественный перенос;
- обернуть контейнер в `Semantics(container: true, liveRegion: true)`
  (аналог SnackBar), чтобы screen reader объявлял сообщение;
- высота notice растёт вверх (Classic overlay) или в-flow над доком
  (Study); интерактивные контролы не перекрываются; крестик работает.

#### 4.4.5. Study-режимы

`StudyScene` (`study_scene.dart:18–92`) получает optional `notice`:

```dart
Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Expanded(child: canvasChild),
    if (notice != null) notice!,
    ?bottom, // dock
  ],
)
```

Notice стоит **над доком** в потоке, поэтому не перекрывает действия;
при отсутствии дока (до выбора ответа) он у нижней границы SafeArea.
Экраны:
- `TypingScreen`, `MultipleChoiceScreen`, `TrueFalseScreen`,
  `MatchScreen` получают `with SessionNoticeMixin<...>`, передают
  `notice` в активную `StudyScene` (в Match — только в игровую ветку,
  не в итоги);
- в `TypingScreen`, `MultipleChoiceScreen`, `TrueFalseScreen`
  существующие `showAppMessage(...reviewSaveError/UndoError...)`
  заменяются на `showSessionNotice(...)`; snackbar из этих действий
  больше не создаётся;
- `Classic`/`Practice` уже используют mixin и notice — adoption
  применяется автоматически, layout не меняется.

#### 4.4.6. Поведение, которое проверяется

- **короткое сообщение:** notice над доком, текст целиком;
- **длинное сообщение:** текст переносится без ellipsis, notice растёт
  вверх (Classic) / в-flow (Study), кнопки доступны;
- **несколько сообщений подряд:** relay хранит последнее; при входе в
  сессию показывается последнее; внутри сессии новые
  `showSessionNotice` заменяют текущее; очередь SnackBar очищена;
- **во время переворота карточки:** notice — отдельный слой/строка, док
  и переворот не блокируются; reveal/rating работают;
- **изменение размера окна:** notice использует текущую геометрию
  дока/сцены; после resize остаётся над доком;
- **safe area:** Classic notice внутри `SafeArea(top:false)` сцены;
  Study — внутри `StudyScene` SafeArea; док сохраняет свои отступы;
- **телефон/desktop:** на desktop notice ограничен шириной карточки
  (Classic) / колонки Study; на телефоне — шириной экрана; snackbar
  вне сессий остаётся прежним.

### 4.5. Ограничения и риски

| Риск/ограничение | Мера |
|---|---|
| Обратная связь переносится из snackbar в notice, а не показывается как snackbar над доком | это осознанный выбор: визуально тот же inverseSurface/радиус/F23; сохраняет сообщение и не блокирует кнопку; literal snackbar-над-доком потребовал бы перестройки Scaffold и ломает клавиатуру Typing |
| Snackbar с action («Отменить» архивацию) переносится только текстом | action относится к deck-экрану; восстановление доступно в «Архиве»; зафиксировать в отчёте как ограничение, не добавлять новую функцию |
| `clearSnackBars` убирает и системные уведомления (read-only/recovery) | их текст тоже записывается в relay (`app.dart`), поэтому он переносится в notice, а не теряется; действие у них отсутствует |
| `didChangeDependencies` и setState | поля notice выставляются напрямую до первого build; таймер; guard `_adoptedAppMessage` |
| Study notice в потоке сдвигает содержимое | сообщение временное; док и кнопки остаются на месте; тест «notice.bottom <= dock.top», «reveal tap работает» |
| Сообщения, созданные извне во время сессии (не из её действий) | в текущем коде таких путей нет (`showAppMessage` в сессиях переведён на notice); app-level уведомления показываются на старте; guard-тест на отсутствие snackbar в сессии |

### 4.6. Тесты

**Красная фаза:**
- `test/widget/review/session_message_dock_test.dart` (новый):
  - повторить R1: deck → показать snackbar «Карточка создана» →
    открыть Classic → найти `SnackBar` (сейчас есть), notice нет,
    `Rect.overlaps(notice, reveal)` не проверяется — red по
    `find.byType(SnackBar)` и `revealedWhileSnackbar == false`;
  - Study: deck snackbar → `/decks/deck-1/test` → notice отсутствует,
    snackbar есть — red.
- `test/unit/ui/app_message_relay_test.dart` (новый): active/expired,
  latest wins, reset — можно писать сразу зелёными (чистая логика,
  red-фаза не обязательна; тест — контракт).

**Зелёная фаза:**
1. `session_message_dock_test.dart`:
   - S1 на 390×844, 320×720×150, 360×800×150, 800×600, 1280×800:
     `find.byType(SnackBar)` = none; `session-notice` есть; текст
     совпадает; notice rect **не пересекается** с
     `review-reveal`/`review-rating-panel`;
   - тап по reveal при видимом notice → `review-rating-panel` есть;
   - длинный текст (например, 150–200 символов): `Text.maxLines == null`,
     `Text.overflow == null`, полный текст найден; кнопки доступны;
   - два `showAppMessage` подряд до входа → notice показывает
     последнее;
   - resize 390→320 и обратно → notice над доком, нет overflow;
   - desktop 1280: notice ограничен шириной карточки/колонки, не
     на всю ширину.
2. Study:
   - `FakeReviewRepository.recordError` в Test/Typing/TrueFalse →
     `session-notice` над `StudyActionDock`, snackbar нет;
   - Match: pending deck-сообщение → notice в игровой сцене; на итогах
     notice не требуется;
   - кнопки дока доступны/нажимаются при notice.
3. Регрессии:
   - `review_session_screen_test`, `practice_session_screen_test`,
     `review_gates_test`, `study_*_redesign_test` — зелёные **без
     правки** (интеграционные кейсы notice — в новом
     `session_message_dock_test.dart`);
   - существующие snackbar-тесты вне сессий (`deck_screen_test` и др.)
     не меняются;
   - `SessionNotice` продолжает закрываться крестиком и авто-скрываться.
4. Реальный рендер: `r1` после; Classic/Practice/Study с notice;
   длинное сообщение; desktop.

**Критерий прохождения:** ни один `SnackBar` не виден на экране с
нижним доком; notice не пересекает прямоугольник первичного действия;
тап работает; текст не усечён; обратная связь не потеряна.

### 4.7. Критерии приёмки AUD-18-01

- S1 на всех viewport/scale: сообщение видно над доком, кнопка
  «Показать ответ» нажимается, ответ раскрывается;
- Classic, Practice, Test, Typing, TrueFalse, Match — без snackbar над
  доком;
- короткое и длинное сообщение читаются целиком (без ellipsis);
- несколько сообщений подряд не оставляют старую очередь;
- resize и safe area не ломают положение;
- на экранах без сессии snackbar работает как раньше;
- completion CTA не перекрыт (проверяется вместе с 03).

---

## 5. AUD-18-03 — CTA завершения Classic ниже сгиба

### 5.1. Воспроизведение и причина

**Сценарий:** Classic, 2 карточки, 320×720, 150 %, экран завершения без
прокрутки.
**Факт:** CTA «К колоде» = `(16,691)–(304,739)` при высоте области
720 → нижние **19 px** ниже сгиба (`fullyVisible=false`,
`partiallyVisible=true`).
Доказательства: `screenshots/regressions/r4_completion_320_150.png`,
`B_classic/classic_completion_320x720_150pct.png`, `evidence/repro.tsv`
(R4). В `matrix.tsv` у `classic_completion_320x720_150pct` статус `ok`:
классификатор ловит только render-exception, а «кнопка ниже сгиба» —
геометрическая находка; это не противоречие, а ограничение метода,
которое нужно закрыть тестом `Rect.bottom <= viewport.height`.

**Код:**
`lib/ui/review/completion/session_completion_view.dart`:
- `textScale = MediaQuery.textScalerOf(context).scale(1)`;
  `compact = textScale > 1.15 || size.height < 720` (`:44–45`);
- для Classic `copy.metrics` непустой; в compact-ветке
  `heroHeight = max(380, min(410, constraints.maxHeight × 0.48))`
  (`:94–97`); при 320×720×150: `max(380, 345.6) = 380`;
- `compactSheet` = `ConstrainedBox(minHeight: 720 − 380 = 340)`, внутри
  `_SummarySheet` — метрики, rating strip, note, gap, CTA
  (`:393–471`); естественная высота листа ≈359 > 340;
- `compactContent` = hero 380 + лист 359 = 739; `SingleChildScrollView`
  (`:111–127`) — CTA оказывается в конце прокручиваемого контента,
  а не закреплён.
- CTA — `FilledButton` с ключом `completion-cta` (`:445–457`).

**Причина:** в compact-сценарии с метриками hero фиксирован 380 px,
лист не имеет собственной прокрутки, а CTA не закреплён; сумма
превышает высоту, и кнопка уходит под сгиб.

### 5.2. Рекомендуемое решение

Для compact-ветки `allowSheetScroll == true` и непустых метрик
(Classic complete/time-up) собрать экран так:

- hero — сверху фиксированной высоты (как сейчас, с защитным cap);
- лист — `Expanded` на остаток высоты;
- **внутри листа**: прокручиваемое тело (метрики + rating strip +
  note) и **закреплённый CTA** внизу;
- CTA остаётся внутри белого листа (не выносим в отдельный
  `AppActionBar`), поэтому визуальный язык completion C сохраняется;
- статистика не удаляется: при нехватке высоты она прокручивается.

Схема:

```text
Column(
  SizedBox(height: heroHeight, child: hero),
  Expanded(
    child: _SummarySheet(
      fill: true,
      scrollBody: true,      // новое
      ...
    ),
  ),
)
```

`_SummarySheet(scrollBody: true)`:

```text
DecoratedBox(sheet)
  Column
    Expanded(
      SingleChildScrollView(
        key: completion-sheet-scroll,
        padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
        child: Column(metrics, rating strip, note),
      ),
    )
    Padding(
      EdgeInsets.fromLTRB(pad, gap, pad, pad),
      child: FilledButton(completion-cta),
    )
```

- `heroHeight`: оставить текущую формулу, но ограничить сверху
  `maxHeight − 96` (минимальный лист под CTA), чтобы на очень низком
  окне не получить переполнение Column; для 320×720/800×600 cap не
  срабатывает. Это защита, а не смена матрицы.
- Отступы/gap до CTA — те же, что в обычном листе (`AppSpacing.md` в
  compact / `lg` вне compact), чтобы при достаточной высоте визуально
  всё осталось прежним.
- `fill: false`/Practice metrics-empty, а также
  `allowSheetScroll: false` (Feed End, внутри `PageView`) **не
  переводятся** на новую ветку: их текущее поведение и свайп назад
  сохраняются.
- Time-up с метриками идёт тем же путём; Practice/Feed time-up — без
  метрик, вне ветки.

Почему не другие варианты:
- уменьшать heroHeight «на глаз» — hero-контент не измеряется,
  возможен overflow/скачок; cap оставлен только как защита;
- удалить/сократить метрики — запрещено;
- вынести CTA в отдельный `AppActionBar` — меняет дизайн листа и шире
  область изменений; закрепление внутри листа решает задачу точечно;
- `bottomNavigationBar` для CTA на уровне экрана — не работает для
  Feed (PageView) и меняет пять сценариев.

### 5.3. Тесты

**Красная фаза:** в новом `test/widget/review/session_completion_layout_test.dart`
(существующий `session_completion_view_test.dart` не правится) — Classic
completion в `tester.view 320×720`, `textScaleFactorTestValue = 1.5`;
ожидание `cta.bottom <= 720 + 0.5`; факт `739` — red.

**Зелёная фаза:**
1. `test/widget/review/session_completion_layout_test.dart` (новый):
   - Classic complete (2 карточки, confidence 100 %, rating counts) и
     Classic time-up (3 метрики) на 320×720 × 100/130/150,
     360×800 × 150, 390×844 × 130/150, 800×600 × 100/150,
     1280×800 × 100/150;
   - для каждого: CTA `top >= 0`, `bottom <= height + 0.5`, кнопка
     нажимается (tap → счётчик), все три метрики/значения присутствуют
     в дереве; на 320×150 `completion-sheet-scroll` имеет
     `maxScrollExtent > 0` и после `drag` до низа видны метрики/note;
   - на 800×600 (100 %) CTA виден без прокрутки — CF-18 не
     регрессирует; на 100 %/крупных экранах размеры листа совпадают с
     прежними (проверить `completion-sheet` height до/после рендера).
2. Интеграционный кейс в новом
   `session_completion_layout_test.dart` (через `ReviewSessionScreen`):
   2 карточки, 320×720×150, пройти → completion → CTA
   `bottom <= 720`, tap не требует `scrollUntilVisible`; существующий
   `review_session_screen_test.dart` не правится.
3. Practice/Feed regression: Practice completion (metrics empty) и
   Feed End (`allowSheetScroll:false`) — CTA виден, PageView-свайп
   сохранён; существующие тесты `session_completion_view_test`,
   `feed_session_screen_test` зелёные **без правки** (новые кейсы — в
   `session_completion_layout_test.dart`).
4. Реальный рендер: R4 после; 320/360/390×150; contact sheet
   «до/после».

**Критерий прохождения:** CTA полностью в видимой зоне на всех
кейсах матрицы; статистика доступна прокруткой; 800×600 и 100 %
не изменились визуально (кроме обрезки на 320×150, которая исчезла).

### 5.4. Критерии приёмки AUD-18-03

- 320×720 × 100/130/150: CTA целиком виден, нажимается без прокрутки;
- 360/390/430 × 150, 800×600, 1280×800: CTA виден;
- содержимое выше CTA прокручивается; ни одна метрика/подпись/note не
  удалена;
- Practice/Feed End и их CTA/свайпы не изменились;
- источник запуска (deck/constructor) и `context.pop()` не менялись.

### 5.5. Риски и меры AUD-18-03

| Риск | Мера |
|---|---|
| View общий для Classic complete/time-up, Practice, Feed End, Feed Time Up | ветка включается только для compact + metrics + `allowSheetScroll`; Practice (metrics empty) и Feed End (`allowSheetScroll:false`) остаются на прежних ветках; их тесты — регрессия |
| Pinned CTA меняет порядок табов/semantics | CTA остаётся в листе после прокручиваемого тела; семантика/ключ `completion-cta` сохранены; тест tap/доступности |
| `Expanded` требует ограниченной высоты | compact-ветка обёрнута в `SizedBox(height: constraints.maxHeight)`; hero cap `maxHeight − 96` |
| Уменьшение hero ломает контент на очень низком окне | cap — только защита; матрица 320×720/800×600 не затронута; при появлении нового низкого кейса — отдельный тест, не «подгонка» |
| Визуальная parity 800×600/100 % | при достаточной высоте высота листа/CTA совпадает с прежней; PNG «до/после» |
| Статистика «уехала» за прокрутку | scroll body с ключом; тест «прокрутить до низа — метрики/note видны»; ничего не удалено |

---

## 6. AUD-18-04 — KPI «К повторению» рвётся по буквам

### 6.1. Воспроизведение и причина

**Сценарий:** главная «Мои колоды», 320×720, 150 %.
**Факт:** подпись `К ПОВТОРЕНИЮ` рвётся по символам:
`К` / `ПОВТОРЕНИ` / `Ю`.
На 130 % и 360×150 дефекта нет.
Доказательства: `A_home/home_many_320x720_150pct.png` (сравн.
`home_many_320x720_130pct.png`).

**Код** `lib/ui/decks/decks_screen.dart`:
- `_DeckMetrics.build` (`:461–551`):
  `twoColumns = width < 600 || textScale >= 1.3` (`:512–514`);
- при 320×150 `twoColumns = true`, `_DeckMetrics` строит 2 × 2;
- доступная ширина: `AppPageScaffold(horizontalPadding: AppSpacing.lg)` →
  320 − 40 = **280**; вертикальный divider = 1 px + 2×8 margin = **17**;
  ячейка = (280 − 17) / 2 = **131.5 px**;
- `_MetricCell` (`:553–586`) рисует `label.toUpperCase()` стилем
  `AppTypography.deckLabelCaps` (12 px × 1.5 = 18 px, Inter 600,
  letterSpacing 0.48×1.5) без `softWrap`-ограничений; слово
  `ПОВТОРЕНИЮ` шире 131.5 → Flutter переносит внутри слова.

**Причина:** фиксированная двухколоночная сетка при 320×150 даёт
ячейку уже самого длинного слова; подпись не является неразрывной и
ломается по символам.

### 6.2. Рекомендуемое решение

Измеряемая адаптивная сетка, максимум колонок — прежний
двухколоночный/четырёхколоночный режим, но при нехватке ширины группа
переходит в **одну колонку**:

1. Новый чистый helper `lib/ui/decks/decks_metrics_layout.dart`:

```dart
int deckMetricColumns({
  required double availableWidth,
  required double widestWordWidth,
  required int maxColumns,          // 2 на телефоне/крупном кегле, 4 на широком
  double dividerExtent = 17,
  double cellSafety = 4,
}) {
  for (var columns = maxColumns; columns >= 1; columns--) {
    final cell = (availableWidth - dividerExtent * (columns - 1)) / columns;
    if (columns == 1 || cell >= widestWordWidth + cellSafety) return columns;
  }
  return 1;
}
```

2. В `_DeckMetrics`:
   - `maxColumns = (width < 600 || textScale >= 1.3) ? 2 : 4`
     — сохраняет текущий дизайн-контракт на 360/390/430/800/1280;
   - измерить каждую подпись (уже `toUpperCase`) стилем
     `AppTypography.deckLabelCaps` и `MediaQuery.textScalerOf`,
     разбить на слова, взять максимум `TextPainter.width` (создавать и
     `dispose` в build);
   - `columns = deckMetricColumns(...)`;
   - рендер:
     - `columns == 1` → `Column` из 4 ячеек (полная ширина, без
       вертикальных divider, шаг `AppSpacing.sm`);
     - `columns == 2` → текущие 2 ряда по 2 (с divider);
     - `columns == 4` → текущий ряд из 4 (на широком экране).
   - `maxColumns` не меняет поведение на 360×150/390×150/800×150
     (там останется 2), а на 320×150 даст 1.
3. Значения/подписи/`label.toUpperCase`/типографика не меняются;
   шрифт не уменьшается; ellipsis не появляется; все четыре KPI
   сохраняются.

Почему это не «ещё одна глобальная адаптация»: меняется только
`_DeckMetrics` и его чистый helper; другие экраны/токены не
затрагиваются. Почему не оставить 2 колонки и уменьшить кегль: запрет
на глобальное уменьшение; почему не ellipsis/hyphenation: запрещены
как способ сокрытия текста (CF-07 остаётся deferred).

### 6.3. Тесты

**Красная фаза:** новый
`test/widget/decks/decks_kpi_layout_test.dart`:
320×720@150, главная с 5 колодами; ожидание:
- `decks-kpi-total` и `decks-kpi-due` в одной колонке (одна над другой);
- ширина подписи `К ПОВТОРЕНИЮ` ≥ ширины самого длинного слова + 2;
факт: две колонки, ширина ячейки 131.5 < слово — red.
Дополнительно red: `RenderParagraph.didExceedMaxLines`/высота — по
образцу `statistics_kpi_layout_test.dart`.

**Зелёная фаза:**
1. `test/unit/ui/decks_metrics_layout_test.dart` (новый):
   - helper: 4 колонки при достаточной ширине, 2 при средней, 1 при
     узкой; стабильность на границах; safety; maxColumns=2; divider=17.
2. `test/widget/decks/decks_kpi_layout_test.dart`:
   - 320×720 × 100/130/150: на 150 — 1 колонка (rects `due` ниже
     `total`, ширина > 270), на 130/100 — 2; все 4 значения и подписи;
   - 360×800 × 150, 390×844 × 150, 430×932 × 130/150: 2 колонки,
     `longestWordWidth + 2 <= cell width`;
   - 800×600 × 100: 4 колонки; 1280×800 × 100 — 4;
   - 800×600 × 150/1280×800 × 150: 2 (сохранён `maxColumns=2`);
   - ни одного exception; полный текст подписи (без `…`);
   - `RenderParagraph`/`Text` без `maxLines`/ellipsis.
3. Регрессии: `decks_adaptive_test` (390/130/150 ожидает 2 колонки —
   helper сохраняет), `decks_redesign_test`, `decks_polish_test`,
   `decks_filters_test` — зелёные; другие экраны не тронуты.
4. Реальный рендер: `home_many_320x720_150pct` после (1 колонка) и
   `home_many_360x800_150pct` (2); contact sheet.

**Критерий:** ни одна подпись KPI не рвётся по буквам на матрице;
значения и четыре KPI сохранены; 390/130/150 остаётся 2 × 2; широкий
экран — 4.

### 6.4. Критерии приёмки AUD-18-04

- 320×700/720 × 130/150: слова целые; на 150 — одна колонка;
- 360/390/430 × 100/130/150 и 800/1280 × 100/130/150 — без обрезки
  и без разрыва; 4 KPI на месте;
- KPI не исчезает из-за высоты (порог `veryCompact < 560` не
  менялся);
- существующая композиция 2 × 2 на 390/150 и 4 в ряд на 800/100
  сохранена.

### 6.5. Риски и меры AUD-18-04

| Риск | Мера |
|---|---|
| `TextPainter` в build на каждом rebuild | измеряются 4 коротких подписи; painter создаётся/dispose локально; профиль не критичен; при необходимости — кэш по (locale, style, scaler) не вводится в Wave 1 без доказанной потребности |
| Другая тема/дислексия/адаптивная ступень | измерение использует фактический `AppTypography.deckLabelCaps` + `MediaQuery.textScalerOf`, а не константу; тест с 130/150 % и реальными стилями |
| 1 колонка увеличивает высоту KPI | страница — `CustomScrollView`; ничего не скрыто; проверяются все 4 значения и отсутствие overflow |
| `maxColumns` меняет существующую композицию | потолок сохраняет 2 на телефоне/крупном кегле и 4 на широком 100 %; `decks_adaptive_test` 390/130/150 — регрессия |
| Divider/ряды ломаются при 1 колонке | для 1 колонки вертикальные divider не рисуются; используется `Column` + `AppSpacing.sm`; для 2/4 — прежние строки/divider |
| Измерение самого длинного слова не учитывает letterSpacing | `TextPainter` использует тот же `TextStyle` (включая letterSpacing) и `textScaler`; safety 4 px |

---

## 7. AUD-18-05 — метки метрик завершения рвутся по буквам

### 7.1. Воспроизведение и причина

**Сценарий:** Classic, 2 карточки, 320×720, 150 %, экран завершения.
**Факт:** `Уверенно` → `Уверенн` / `о`; `Сложные` → `Сложны` / `е`.
Доказательство:
`screenshots/B_classic/classic_completion_320x720_150pct.png`,
`regressions/r4_completion_320_150.png`.

**Код** `session_completion_view.dart`:
- `_MetricsGrid` (`:474–503`) считает `columns = math.max(1, metrics.length)`,
  т.е. **всегда 3** для Classic; ширина ячейки =
  `(constraints.maxWidth − gap×2) / 3`;
- compact-лист 320: padding 16 → content 288; gap 12 → ячейка
  `(288 − 24) / 3 = 88 px`;
- `_Metric` (`:506–527`) рисует `Text(metric.label)` стилем
  `SessionCompletionTheme.metricLabel` — 12 px × 1.5 = 18 px, Inter 700,
  letterSpacing 0.5; «Уверенно» шире 88 → перенос по символам;
- `Wrap` с фиксированной шириной, поэтому третья колонка не
  перестраивается.

**Причина:** жёсткое число колонок 3 и фиксированная ширина ячейки при
узком листе; подпись не имеет возможности занять более широкую ячейку.

### 7.2. Рекомендуемое решение

Измеряемые колонки метрик (1–3) в том же файле, с чистым helper
`lib/ui/review/completion/session_completion_layout.dart`:

```dart
int completionMetricColumns({
  required double availableWidth,
  required List<double> labelWidths,
  double gap = AppSpacing.sm,
  double cellSafety = 4,
}) {
  final double widest = labelWidths.fold(0, math.max);
  var columns = 1;
  for (var candidate = 1; candidate <= labelWidths.length; candidate++) {
    final cell =
        (availableWidth - gap * (candidate - 1)) / candidate;
    if (cell >= widest + cellSafety) columns = candidate;
  }
  return columns;
}
```

В `_MetricsGrid`:
- `LayoutBuilder` получает доступную ширину;
- для каждого `metric.label` измерить `TextPainter` стилем
  `SessionCompletionTheme.metricLabel` и `MediaQuery.textScalerOf`;
- `columns = completionMetricColumns(...)`; `width =
  (available − gap×(columns−1)) / columns`;
- `Wrap` с этой шириной: при 320×150 — 2 колонки (третья метрика
  уходит на второй ряд), при 320×130 — 3, при 360×150/390/430 —
  3, на 800/1280 — 3;
- значения, hints, порядок и `twoColumns` для rating-легенды **не
  меняются**; `CompletionRatingStrip` остаётся 2 × 2 по своему
  условию.

Почему не 1 колонка всегда: на 360×150 и шире 3 колонки помещаются и
сохраняют текущую композицию; на 320×150 2 колонки — минимальное
изменение, все метрики читаемы. Почему не уменьшать кегль: запрет.
Почему не ellipsis: полный текст обязателен.

### 7.3. Тесты

**Красная фаза:** в новом `session_completion_layout_test.dart`:
320×720@150; для `Уверенно`, `Сложные`, `Время` проверить
`cellWidth >= longestWordWidth + 2`; факт: 88 < ~91 — red; также
`find.text('Уверенно')` визуально ломается. Существующий
`session_completion_view_test.dart` остаётся регрессионным и не
правится.

**Зелёная фаза:**
1. `test/unit/ui/session_completion_layout_test.dart` (новый): helper
   с ширинами 60/80/100 → 3/2/1; gap/safety; максимум = число метрик.
2. `session_completion_layout_test.dart`:
   - Classic complete и time-up: 320×720 × 100/130/150,
     360×800 × 150, 390×844 × 130/150, 430×932 × 150,
     800×600 × 100/150, 1280×800 × 100/150;
   - для каждой метки: `Text` без maxLines/ellipsis, ширина ячейки ≥
     `longestWord + 2`; все три метрики и значения присутствуют;
   - на 320×150 ровно 2 колонки (rects `confident`/`difficult` в одном
     ряду, `time` ниже), на 320×130 и 360×150 — 3; на 800/1280 — 3;
   - нет `RenderFlex`/`RenderLine` exception;
   - CTA-геометрия проверяется совместно с AUD-18-03 (тот же тест).
3. Регрессии: `session_completion_view_test` (строки/значения/типы
   completion), Practice/Feed — без изменений; `completion_rating_strip`
   не тронут.
4. Реальный рендер: completion 320×150 после; 360×150; contact sheet
   «до/после».

**Критерий:** ни одна метка не рвётся по буквам; при нехватке ширины
2 колонки; числа/подписи/семантика сохранены; большие экраны — 3
колонки.

### 7.4. Критерии приёмки AUD-18-05

- 320×720×150: «Уверенно», «Сложные», «Время» целиком; 2 колонки;
- 360/390/430 × 150: 3 колонки, без разрыва;
- 800/1280: 3 колонки, композиция не ухудшена;
- значения метрик, hints, rating strip и note не изменились;
- CTA доступен (совместно с 03).

### 7.5. Риски и меры AUD-18-05

| Риск | Мера |
|---|---|
| `_MetricsGrid` и CTA в одном файле | один writer/этап с 03; §11; общий layout-тест |
| `TextPainter` в build для 3 подписей | локальный painter + dispose; подписи короткие; без кэша в Wave 1 |
| 2 колонки на 320×150 меняют композицию (третья метрика ниже) | это и есть требуемый adaptive layout; значения/hints/порядок сохранены; PNG «до/после» |
| `rating strip` тоже двухколоночный и может конфликтовать | `CompletionRatingStrip.twoColumns` не меняется; метрики и легенда — независимые LayoutBuilder |
| Подписи/hints при 150 % выглядят иначе | проверяются `longestWordWidth + 2` для label; hint может переноситься по словам, ellipsis не появляется |
| Большие экраны теряют 3 колонки | helper возвращает 3 при достаточной ширине; тесты 800/1280×100/150 |

---

## 8. Матрица проверки

### 8.1. Базовая матрица (для всех пяти)

| Viewport | Масштабы |
|---|---|
| 320×720 | 100 %, 130 %, 150 % |
| 360×800 | 100 %, 130 %, 150 % |
| 390×844 | 100 %, 130 %, 150 % |
| 430×932 | 100 %, 130 %, 150 % |
| 800×600 | 100 %, 130 %, 150 % |
| 1280×800 | 100 %, 130 %, 150 % |

Особый контроль: **320×150** и **360×150**. Тесты всегда задают размер
через `tester.view.physicalSize` + `devicePixelRatio` и масштаб через
`platformDispatcher.textScaleFactorTestValue` (как в аудите и
`decks_adaptive_test`).

### 8.2. Дополнительные сценарии по проблемам

| Проблема | Дополнительно |
|---|---|
| AUD-18-02 | формулы: короткая, репро, длинная, mixed text+formula, display, cloze, несколько формул; Classic/Practice/Feed/Test/Typing/TrueFalse/Match; 320×100/130/150, 360×150, 390×150 |
| AUD-18-01 | короткое/длинное сообщение; два подряд; сообщение во время переворота; resize; safe area (viewPadding тестом); phone/desktop; Classic/Practice/3 Study; completion без snackbar |
| AUD-18-03 | Classic complete + time-up; Practice/Feed regression; 320×100/130/150; 800×600; CTA tap |
| AUD-18-04 | 4 KPI значения; 320×100/130/150; 360×150; 390/430; 800/1280; длинное значение (12345) |
| AUD-18-05 | Classic complete/time-up; 320/360/390 × 130/150; 800/1280; rating strip/note |

### 8.3. Что именно измеряется

- **LaTeX:** `tester.takeException()` (нет `overflowed`), размеры
  `Math`/`FittedBox`, отсутствие сырого `$`, `Math.parseError`, число
  формул.
- **Snackbar:** `find.byType(SnackBar)` (ожидается none), наличие
  `session-notice`, `Rect.overlaps` notice vs reveal/rating/dock,
  `revealedWhileNotice`, `text.maxLines == null`.
- **Completion CTA:** `cta.top >= 0`, `cta.bottom <= height + 0.5` на
  каждом viewport; `maxScrollExtent` листа; tap.
- **Текст метрик/KPI:** `tester.getSize(label).width >=
  longestWordWidth(label) + 2` (образец
  `statistics_kpi_layout_test.dart:67–117`); отсутствие ellipsis;
  `Text.maxLines == null`; отсутствие exception.
- **Колонки:** `Rect` ячеек (одна/две/три/четыре в ряду), высоты/ряды.

---

## 9. План тестирования (TDD и гейты)

### 9.1. Порядок внутри каждой проблемы

1. Написать **красный** widget/unit test с ожидаемым поведением;
2. прогнать точечно и сохранить assertion-level вывод («ожидалось X,
   получено Y»), а не только ошибку компиляции;
3. минимальная реализация;
4. зелёный точечный тест;
5. регрессионный набор затронутой области;
6. реальный PNG «после» (audit-харнесс) и сравнение с «до»;
7. только после этого — следующий этап.

### 9.2. Точные тесты

| ID | Новый/расширяемый тест | Что фиксирует |
|---|---|---|
| 02 | `test/widget/cards/latex_overflow_test.dart` (новый) | нет overflow; FittedBox; размеры; короткая/длинная/mixed/display/cloze/несколько |
| 02 | `test/widget/review/classic_latex_overflow_test.dart` (новый) | Classic/Practice/Feed 320×150, reveal, Math |
| 02 | `test/widget/study/study_mode_latex_test.dart` (дополнить) | длинные формулы во всех Study |
| 02 | `test/widget/cards/latex_render_fix_test.dart` (не ломать) | Math/стиль/fallback/cloze |
| 01 | `test/unit/ui/app_message_relay_test.dart` (новый) | active/expired/latest/reset |
| 01 | `test/widget/review/session_message_dock_test.dart` (новый) | S1, notice, overlap, taps, long, multiple, resize, desktop, Study |
| 01 | `review_session_screen_test`/`practice_session_screen_test` (не ломать) | существующие сессии остаются зелёными |
| 03 | `test/widget/review/session_completion_layout_test.dart` (новый) | CTA bottom, scroll, tap, метрики, матрица; integration через `ReviewSessionScreen` |
| 03 | `test/widget/review/session_completion_view_test.dart` (не ломать) | CTA/строки/типы completion; Practice/Feed |
| 05 | `test/unit/ui/session_completion_layout_test.dart` (новый) | helper колонок |
| 05 | `session_completion_layout_test.dart` | метки, 2/3 колонки, longest word |
| 04 | `test/unit/ui/decks_metrics_layout_test.dart` (новый) | helper колонок |
| 04 | `test/widget/decks/decks_kpi_layout_test.dart` (новый) | KPI 1/2/4 колонки, слова, значения |
| 04 | `test/widget/decks/decks_adaptive_test.dart` (не ломать) | 390/130/150 остаётся 2 × 2 |

Golden-тесты в `test/` не добавляются (QA-03 остаётся отложенным);
реальные Flutter-рендеры — audit-харнесс, как в предыдущих волнах.

### 9.3. Реальные рендеры / audit evidence

- «До» уже есть в `Redesign/audit/final/integration/screenshots/` и
  `evidence/*.tsv`; повторно не генерировать и не перезаписывать.
- «После» — отдельный лёгкий harness `tool/audit19/wave1_after_test.dart`,
  который **импортирует** `tool/audit18/support.dart`
  (`loadAuditFonts`, `setView`, `AuditRecorder`, фикстуры), а не копирует
  его; пишет PNG в `Redesign/audit/fixes/wave1/screenshots/`:
  - `latex/` — репро, короткая, длинная, mixed, display, cloze;
  - `snackbar/` — Classic/Practice/Test с notice, длинное, desktop,
    переворот, resize;
  - `completion/` — Classic 320/360/390 × 100/130/150, CTA, все метрики;
  - `home/` — KPI 320×150 (1 колонка), 320×130 (2), 390×150 (2),
    800×100 (4).
- Контактные листы «до/после» — в том же каталоге.
- Audit-харнесс не входит в CI; тег `golden`;
  запуск `fvm flutter test tool/audit19/wave1_after_test.dart --no-pub
  --update-goldens --tags golden`.

### 9.4. Полные гейты (после всех пяти)

```text
fvm flutter test --no-pub test/widget/cards test/widget/study test/widget/review test/widget/decks
fvm flutter test --no-pub --exclude-tags golden,live       # baseline 4092+1 + новые
fvm flutter analyze
fvm dart format lib test
fvm dart format --set-exit-if-changed lib test
fvm flutter test tool/audit19/wave1_after_test.dart --no-pub --update-goldens --tags golden
```

- `analyze` — 0 issues;
- `format --set-exit-if-changed` — 0 changed (без `--output=none`);
- полный прогон — все тесты, `skipped` — не больше штатного (1);
- `pubspec.yaml`/`pubspec.lock` mtime не менялись.

### 9.5. Данные тестов

- **LaTeX:** `$E=mc^2$`; `$T = 2\pi\sqrt{\dfrac{l}{g}}$`; длинная
  сумма/дробь/корень; mixed с текстом; display `$$...$$`; cloze
  `{{c1::$2n-3$}}`; несколько формул в одной карточке.
- **Completion:** `ClassicCompletion(ratedCount: 2, totalCount: 2,
  ratingCounts: ..., elapsed: ..., origin: deck/constructor)` и
  `ClassicTimeUpCompletion` с 3 метриками; Practice/Feed — regression.
- **KPI:** `manySummaries()` из audit/support или 5–10 `makeSummary` с
  значениями 300/37/228/5 и большими числами.
- **Сообщения:** короткое «Карточка создана»; длинное 150–200 символов;
  два подряд; Study — `FakeReviewRepository.recordError`.

---

## 10. Файловые границы

### 10.1. Production-кандидаты

| Проблема | Файлы | Изменение | Риск |
|---|---|---|---|
| **02** | `lib/ui/cards/content/latex_text.dart` | обернуть inline/display `Math` в `MathFormulaView` | средний |
| **02** | `lib/ui/cards/content/latex_spans.dart` | обернуть `Math` в `MathFormulaView` | средний |
| **02** | `lib/ui/cards/content/math_formula_view.dart` (новый) | `FittedBox(scaleDown)` + alignment | низкий |
| **01** | `lib/ui/components/app_message_relay.dart` (новый) | чистая память последнего сообщения | низкий |
| **01** | `lib/ui/decks/deck_actions.dart` | `showAppMessage` записывает relay; archive undo — 8 с | низкий |
| **01** | `lib/ui/app.dart` | recovery/read-only notices записывают relay | низкий |
| **01** | `lib/ui/review/session_notice.dart` | adoption в mixin; полный текст; `Semantics(liveRegion)` | средний |
| **01** | `lib/ui/review/study_frame/study_scene.dart` | optional `notice` над доком | низкий |
| **01** | `lib/ui/study/typing_screen.dart` | mixin + notice + `showSessionNotice` вместо `showAppMessage` | средний |
| **01** | `lib/ui/study/multiple_choice_screen.dart` | mixin + notice + замены сообщений | средний |
| **01** | `lib/ui/study/true_false_screen.dart` | mixin + notice + замены сообщений | средний |
| **01** | `lib/ui/study/match_screen.dart` | mixin + notice в игровой `StudyScene` | низкий/средний |
| **03** | `lib/ui/review/completion/session_completion_view.dart` | compact + metrics: pinned CTA, scroll body; hero cap | средний |
| **05** | `lib/ui/review/completion/session_completion_view.dart` | `_MetricsGrid` — измеряемые колонки | средний (тот же файл) |
| **05** | `lib/ui/review/completion/session_completion_layout.dart` (новый) | helper колонок | низкий |
| **04** | `lib/ui/decks/decks_screen.dart` | `_DeckMetrics`: измеряемые колонки, 1/2/4 | низкий/средний |
| **04** | `lib/ui/decks/decks_metrics_layout.dart` (новый) | helper колонок | низкий |

### 10.2. Тестовые кандидаты

- `test/widget/cards/latex_overflow_test.dart` (новый);
- `test/widget/review/classic_latex_overflow_test.dart` (новый);
- `test/widget/study/study_mode_latex_test.dart` (дополнить);
- `test/unit/ui/app_message_relay_test.dart` (новый);
- `test/widget/review/session_message_dock_test.dart` (новый);
- `test/widget/review/session_completion_layout_test.dart` (новый);
- `test/unit/ui/session_completion_layout_test.dart` (новый);
- `test/widget/decks/decks_kpi_layout_test.dart` (новый);
- `test/unit/ui/decks_metrics_layout_test.dart` (новый);
- существующие `session_completion_view_test.dart`,
  `review_session_screen_test.dart`, `practice_session_screen_test.dart`
  — **не править**, они остаются регрессионным контуром.
- `test/widget/decks/decks_adaptive_test.dart` — **не править**;
  новые KPI-кейсы идут в `decks_kpi_layout_test.dart`.

### 10.3. Что переиспользуется

- `SessionNotice`/`SessionNoticeMixin` — существующий in-flow механизм
  (не создавать второй);
- `ClassicStudyScene` notice-слот — не менять;
- `_SummarySheet`/`SessionCompletionTheme`/`completion-cta` — менять
  только раскладку;
- `statistics_kpi_layout_test.dart` — образец проверки слов;
- `AppActionBar` — не использовать в completion (сохраняем дизайн
  листа), но помнить правило «первичное действие длинного экрана
  закреплено»;
- `tool/audit18/support.dart` и фикстуры — переиспользовать, не
  дублировать.

### 10.4. Не трогать

- `lib/domain/**`, `lib/data/**`, `lib/api/**` (кроме отсутствия
  необходимости), БД, FSRS, `review_logs`, движки сессий, генерацию;
- `lib/ui/theme/app_tokens.dart`, `app_typography.dart` (никаких новых
  токенов/глобальных кеглей);
- `lib/ui/theme/app_theme.dart` (`SnackBarThemeData` не нужен при
  выбранном notice-подходе);
- `pubspec.yaml`/`pubspec.lock`, ARB (новых строк нет), маршруты;
- `test/helpers/**` (если тест требует новый fake — только локально в
  новом тесте, не менять общие, без необходимости);
- `tool/audit18/**` (не перезаписывать evidence);
- `README`/дизайн-систему.

---

## 11. Пересечения задач и порядок записи

| Пересечение | Задачи | Решение |
|---|---|---|
| `session_completion_view.dart` | 03 + 05 | **один writer**, один этап; сначала CTA (03), затем метрики (05), один общий тест-файл |
| `session_completion_layout_test.dart` | 03 + 05 | общий новый тест; не дублировать; существующий `session_completion_view_test.dart` не правится |
| `session_message_dock_test.dart` | 01 | новый файл; `review_session_screen_test`/`practice_session_screen_test` не правятся |
| `review_session_screen.dart` | 01 (notice уже есть), 03 (тест) | production-правка 01 отсутствует (mixin уже подключён); 03 не меняет экран, только view и новый layout-тест |
| `study_scene.dart` / Study-экраны | 01 | только 01; LaTeX меняет общий рендер, но не layout экранов |
| `latex_text.dart` / `latex_spans.dart` | 02 | только 02; другие задачи их не трогают |
| `decks_screen.dart` | 04 | только 04; может идти параллельно с completion (разные файлы) |
| `Redesign/journal/STATE.md`, `ISSUES_REGISTER.md` | все | обновляются **один раз** в конце, одним writer (Lead) |
| `tool/audit19/**` | все | один harness, один writer; не трогает audit18 |
| `test/helpers/*` | все | не менять без необходимости; если нужен новый fake — в новом тесте |

**Правило параллельности:** два исполнителя допустимы только при
непересекающихся write-scope. Безопасная пара — `02` (cards) ∥ `04`
(decks). Completion (`03+05`) и snackbar (`01`) **production-файлы не
пересекают**, но оба проверяются на общих session-сценариях; поэтому
их тесты вынесены в разные новые файлы
(`session_completion_layout_test.dart` и
`session_message_dock_test.dart`), а существующие session-тесты не
правятся. Итоговый полный прогон — последовательный.

---

## 12. Порядок реализации и контрольные точки

### Этап 0 — фиксация среза
- HEAD/ветка/status записаны; baseline `flutter test` (4092+1) и
  `analyze` подтверждены; existing uncommitted worktree сохранён.
- **Выход:** red-тесты ещё не созданы; production не менялся.

### Этап 1 — AUD-18-02 (P1)
- red `latex_overflow_test`; реализация `MathFormulaView` + два
  call-site; зелёные cards/review/study; PNG «после».
- **Выход:** формула не выходит за карточку; нет overflow; parity
  fitting-формул.

### Этап 2 — AUD-18-01
- red relay/session/study тестов; relay + adoption + StudyScene notice +
  Study-сообщения; зелёные review/study; R1 «после».
- **Выход:** snackbar не виден на сессии; notice над доком; reveal
  нажимается; длинный текст полный.

### Этап 3 — AUD-18-03 + AUD-18-05 (один writer)
- red completion CTA/меток; pinned CTA + измеряемые колонки; зелёные
  completion/Practice/Feed; R4 + PNG.
- **Выход:** CTA виден на 320×150; метки не рвутся; все метрики
  доступны.

### Этап 4 — AUD-18-04
- red KPI; helper + `_DeckMetrics`; зелёные decks/adaptive; home PNG.
- **Выход:** 1 колонка на 320×150; 2/4 сохранены.

### Этап 5 — волновая верификация
- полный прогон, `analyze`, формат, audit PNG, обновление
  `Redesign/journal/STATE.md`/`ISSUES_REGISTER.md` (статусы fixed) —
  **только после отдельной команды на реализацию**; в этом плане
  ничего не обновляется.
- **Выход:** отчёт Wave 1 с числами/скриншотами; STOP GATE.

**Условие остановки:** если красный тест не воспроизводит дефект или
правка требует изменения вне §10 — остановиться и вернуться с
доказательством, не расширять волну.

---

## 13. Критерии приёмки Wave 1 (сводно)

1. **AUD-18-02:** на 320×720×100/130/150 и 360/390×150 ни одного
   `RenderLine` overflow; формула видна целиком; fitting-формулы
   неизменны; Classic/Practice/Feed/Study/cloze/mixed проходят.
2. **AUD-18-01:** на Classic/Practice/Test/Typing/TrueFalse/Match
   snackbar не перекрывает док; сообщение видно как notice над доком;
   «Показать ответ»/оценки/действия нажимаются; текст не усечён;
   длинное/несколько/resize/safe area/desktop — ок.
3. **AUD-18-03:** CTA Classic полностью в видимой зоне на всей матрице,
   включая 320×150; статистика доступна прокруткой; Practice/Feed не
   регрессировали.
4. **AUD-18-04:** KPI без разрыва слов; 1 колонка на 320×150; 2 на
   320×130/360×150; 4 на широком 100 %; все значения сохранены.
5. **AUD-18-05:** метки завершения без разрыва; 2 колонки на 320×150;
   3 на 360/390/430/800/1280; значения/hints сохранены.
6. **Регрессии:** полный набор тестов зелёный; `analyze` 0; формат 0;
   `pubspec`/БД/FSRS/маршруты не менялись.
7. **Доказательства:** PNG «до» из audit18 + PNG «после» из audit19,
   TSV/геометрия, отчёт; ни один существующий audit-evidence не
   перезаписан.
8. **Процесс:** каждый этап — red/green/verify отдельными шагами,
   `journal/STATE.md` обновляется после зелёного этапа; коммиты/push —
   только по отдельной команде.

---

## 14. Что намеренно отложено (вне Wave 1)

- `AUD-18-06` (подсказка дока), `AUD-18-07` (H1 генерации),
  `AUD-18-08` («Картинка заменена»), `AUD-18-09` (стиль итогов Study),
  `AUD-18-10` («Без источника») — P3, отдельные задачи.
- Визуальное обновление `StudyResultsView` / единый язык итогов.
- CF-07 и переносы русских слов (deferred, NO-GO); никакого
  hyphenation/ellipsis-компромисса в этой волне.
- Обновление Flutter SDK, Liang-движок/словари, `Hyphens` API.
- FSRS, `review_logs`, БД, `schemaVersion`, движки сессий, маршруты,
  генерация данных, импорт/экспорт.
- Новые функции, новые ARB-строки, новая дизайн-система/токены,
  глобальная палитра/типографика.
- Перенос всех доков в `Scaffold.bottomNavigationBar` (потребовал бы
  keyboard-safe решения для Typing).
- Многострочный TeX-flow на `Math.texBreak()` — отдельный ADR/spike,
  если владелец потребует полный кегль для произвольно длинных формул.
- Горизонтальный viewport формулы как альтернатива локальному
  scale-down — зафиксирован в §3.3(3), не реализуется без решения.
- Перенос action-snackbar («Отменить» архивацию) в notice с action —
  action остаётся deck-специфичным.
- Feed notice adoption (в аудите не входил в AUD-18-01; отдельная
  задача при необходимости).
- Golden-эталоны в CI (QA-03), тёмная тема/OpenDyslexic/высокий
  контраст для новых состояний.

**Найденные, но не исправляемые в Wave 1 (записать, не расширять
волну):**
- `REGRESSIONS.md` утверждает воспроизведение LaTeX на 320×100 %,
  но в `matrix.tsv` такого кейса нет; red-тест 320×100 % проверит
  фактическое поведение (арифметика говорит «нет overflow»).
- `classic_completion_320x720_150pct` в `matrix.tsv` имеет `ok`,
  потому что overflow-классификатор не ловит CTA ниже сгиба; новый
  тест закрывает геометрию.
- Feed не имеет нижнего дока действий, но snackbar из deck может
  висеть над карточкой; не входит в подтверждённый AUD-18-01, отдельная
  задача.

---

## 15. Решения, которые план фиксирует (чтобы не исследовать заново)

| Вопрос | Решение Wave 1 | Причина |
|---|---|---|
| LaTeX: break vs fit vs scroll | **локальный `FittedBox(scaleDown)`** в `MathFormulaView` | минимальное безопасное изменение; формула видна целиком; fitting-кейсы не меняются; `texBreak` требует отдельного baseline-flow |
| Snackbar: native dock vs notice | **adoption в `SessionNotice`**; literal snackbar-над-доком не вводим | нативный перенос дока ломает клавиатуру Typing и широко рефакторит 6 экранов; notice уже принят (D4/F23) |
| Completion CTA | **pinned CTA внутри листа**, тело прокручивается | сохраняет дизайн C; CTA всегда доступен; статистика не удаляется |
| KPI 320×150 | **1 колонка** | 2 × 131.5 px < слово; ellipsis/clamp/hyphenation запрещены |
| Completion metrics 320×150 | **2 колонки** (измеряемые), не 3 | «Уверенно»/«Сложные» не помещаются в 88 px; 2 колонки сохраняют композицию лучше 1 |
| Новые строки/токены/зависимости | **нет** | все тексты есть; LaTeX только `flutter_math_fork`; дизайн-система не меняется |
| Golden в CI | **не добавляем** | QA-03 остаётся отложенным; используем реальные PNG audit19 |

---

## Приложение A. Заготовки implementation prompts

Ниже — границы, которые можно передать отдельными заданиями без
дополнительного исследования.

### A.1. AUD-18-02
> Реализуй `MathFormulaView` (`FittedBox(scaleDown)`) и подключи его в
> `LatexText` (inline+display) и `latexTextSpans`; не меняй
> `InlineLatexText`/`ClozeText`/`CardContentView`. Сначала красный
> `latex_overflow_test` на 320×150 с `$T = 2\pi\sqrt{\dfrac{l}{g}}$`,
> затем зелёный; проверь матрицу 320/360/390×100/130/150,
> короткую/длинную/mixed/display/cloze/несколько формул; Classic/
> Practice/Feed/Study; fitting-формулы scale=1; полный набор
> cards/review/study. Evidence — PNG после в
> `Redesign/audit/fixes/wave1/screenshots/latex/`, audit18 не трогать.

### A.2. AUD-18-01
> Введи `AppMessageRelay` (remember/takeActive/reset с инъекцией now),
> запиши в него `showAppMessage` и app-уведомления, реализуй adoption
> в `SessionNoticeMixin` (`clearSnackBars` + `removeCurrentSnackBar`,
> один раз), убери ellipsis из `SessionNotice`, добавь
> `Semantics(liveRegion)`, добавь `notice` в `StudyScene`, переведи
> сообщения Typing/MultipleChoice/TrueFalse на `showSessionNotice`,
> подключи mixin в Match. Красный тест S1 на 390×844 и 320×150:
> snackbar нет, notice над доком, reveal нажимается; длинное/несколько/
> resize/desktop/Study. Не трогай theme/Scaffold-доки/Feed.

### A.3. AUD-18-03 + AUD-18-05
> В `SessionCompletionView` для compact + metrics + `allowSheetScroll`
> сделай `_SummarySheet(scrollBody:true)` с закреплённым CTA и
> прокручиваемым телом; heroHeight ограничь `maxHeight − 96`. В
> `_MetricsGrid` измеряй labelWidths и выбирай 1–3 колонки helper-ом.
> Красные тесты: CTA bottom 739 → ≤720 на 320×150; ячейка метрики
> 88 < слова. Матрица 320/360/390/430/800/1280 × 100/130/150;
> Practice/Feed не менять; R4 PNG после. Не менять data/theme/другие
> completion kinds.

### A.4. AUD-18-04
> Добавь `deckMetricColumns` и измерение longest word в `_DeckMetrics`;
> `maxColumns = (width<600 || scale>=1.3) ? 2 : 4`; при 320×150 — 1
> колонка, при 320×130/360×150 — 2, на широком 100 % — 4. Красный тест:
> cell 131.5 < слово, 2 колонки; зелёный — 1 колонка, все 4 KPI, без
> ellipsis/overflow. Не трогай другие экраны/токены.

---

## Приложение B. Трассировка «проблема → тест → приёмка»

| ID | Красный тест | Зелёный контракт | Приёмка |
|---|---|---|---|
| 02 | `latex_overflow_test` (overflow 9.9 px) | нет exception; FittedBox width ≤ колонка; scale ≥0.9 репро | §3.7 |
| 01 | `session_message_dock_test` (SnackBar+overlap) | SnackBar нет; notice не пересекает док; tap работает | §4.7 |
| 03 | `session_completion_layout_test` (CTA 739) | CTA bottom ≤ height; scroll body; tap | §5.4 |
| 04 | `decks_kpi_layout_test` (2 колонки, 131.5) | 1 колонка 320×150; longest word+2 | §6.4 |
| 05 | `session_completion_layout_test` (cell 88) | 2 колонки 320×150; longest word+2 | §7.4 |

---

## STOP GATE

План подготовлен. Production-код, тесты, `pubspec.yaml`/`pubspec.lock`,
токены, БД, маршруты, golden-файлы и `tool/audit18/` не изменялись.
Коммитов/push нет. HEAD и `git status` не изменились (кроме добавленного
этого плана внутри уже untracked `Redesign/`).

Реализация начинается только по отдельному заданию. Все пять проблем
считаются **planned**, не fixed.
