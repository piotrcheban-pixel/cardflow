# AUD-18-05 · Верификация адаптивной сетки метрик завершения

**REDESIGN-29 · 2026-12-05**
**Ветка:** `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(до и после не менялся). Коммитов и push нет.
**Статус:** `AUD-18-05` — **verified**; ошибки Production-кода нет,
исправлена только формулировка отчёта REDESIGN-23.
**Production-код не менялся.** `StudyResultsView`, легенда «Затрудняюсь»,
`AUD-18-04` не затрагивались.

---

## 1. Итог

| Вопрос | Ответ |
|---|---|
| Входит ли «Пройдено» в `CompletionMetricsGrid` | **Да**, но только в сценарии Classic Time Up; в Classic complete этой метрики нет |
| Где измеряется «Пройдено» | В том же `CompletionMetricsGrid` через `completionMetricMinWidths`/`completionLabelMinWidth` по фактическому `TextStyle` и `TextScaler` |
| Используется ли её ширина для выбора колонок | **Да**, для Time Up в `minCellWidths` передаётся ширина «Пройдено» |
| Доступная ширина ячейки на 320×130 | **88,0 px** (лист 288 px, 3 колонки, gap 12); 84,6 px — это *требуемая* ширина «Уверенно» (80,60 + 4), а не ширина ячейки |
| Требуемая ширина «Пройдено» на 320×130 | 83,32 + 4 = **87,32 px** ≤ 88 px; фактический запас **4,68 px** |
| Выбрано колонок на 320×130 | **3** — и для Classic complete, и для Classic Time Up |
| Число строк подписей | **1** во всех 30 проверенных позициях «сценарий × подпись» |
| Ошибка в коде | **Нет** |
| Ошибка в отчёте | Только в объяснении: число 84,6 принято читателем за ширину ячейки, а более широкая подпись Time Up («Пройдено») в этом объяснении не названа |
| Решение | **report correction only**, production fix не требуется |

---

## 2. Фактический состав метрик

Единственный источник метрик — `SessionCompletionView._copyFor`
(`lib/ui/review/completion/session_completion_view.dart:152–259`). В сетку
они попадают через `SessionCompletionSheet` (`metrics.isNotEmpty` →
`CompletionMetricsGrid`, `session_completion_layout.dart:249–253`).

| Сценарий завершения | `SessionCompletionData` | Метрики в сетке | Примечание |
|---|---|---|---|
| Classic complete | `ClassicCompletion` | «Уверенно» (если есть оценки), «Сложные», «Время» | `confidencePercent` всегда есть у завершённой сессии; в этой сетке **нет** «Пройдено» |
| Classic Time Up | `ClassicTimeUpCompletion` | «Пройдено» (если `planProgressPercent != null`), «Уверенно» (если есть оценки), «Время» | Основной сценарий с «Пройдено» |
| Classic Time Up без оценок | `ClassicTimeUpCompletion` с пустой разбивкой | «Пройдено», «Время» | 2 метрики; тот же алгоритм |
| Practice complete | `PracticeCompletion` | — | Блок метрик отсутствует |
| Feed End | `FeedEndCompletion` | — | Блок метрик отсутствует, `allowSheetScroll: false` |
| Feed Time Up | `FeedTimeUpCompletion` | — | Блок метрик отсутствует |

Других создателей `CompletionMetric` в `lib/` нет. В `ReviewSessionScreen`
оба варианта (complete/time up) передают `SessionCompletionView` без
`allowSheetScroll` (по умолчанию `true`); в Practice и Feed метрик нет.
`SessionCompletionView` не смешивает наборы: `switch (data.kind)` создаёт
метрики только для `classic`/`timedOut`.

### 2.1. Параметры подписей

| Поле | Значение |
|---|---|
| Компонент | `CompletionMetricsGrid` → `_CompletionMetricCell` → `Text(metric.label)` |
| `TextStyle` | `SessionCompletionTheme.metricLabel(context)`: `Inter` (`AppTypography.deckTextFamily`), `fontSize: 12`, `height: 16/12`, `fontWeight: FontWeight.w700`, `letterSpacing: 0.5`, цвет `muted` |
| `TextScaler` | `MediaQuery.textScalerOf(context)`; в контрольных сценариях 1.0 / 1.3 / 1.5 (фактический кегль 12,0 / 15,6 / 18,0 px) |
| Направление | `TextDirection.ltr` (локаль `ru`) |
| Измерение | `completionLabelMinWidth` — `TextPainter` по самому длинному слову, тот же `TextStyle` и `TextScaler`; для однословных подписей — вся подпись |
| Safety gap | 4 px (`_metricCellSafety`) |
| Gap колонок | 12 px (`AppSpacing.sm`) |
| Формула ячейки | `cell = (availableWidth − 12 × (columns − 1)) / columns` |
| Условие колонки | `cell >= widestLabel + 4`; выбирается максимальное `columns` в `1…N` |

Фактический `TextStyle` из `RenderParagraph` в widget-тесте:
`family: Inter, size: 12.0, weight: FontWeight.w700, letterSpacing: 0.5`;
`TextPainter` по этому же стилю совпадает с фактической шириной
`RenderParagraph` (расхождение < 0,01 px).

### 2.2. Измеренные ширины подписей (Inter 12 / w700 / ls 0.5)

| Подпись | Набор | 100 % | 130 % | 150 % |
|---|---|---:|---:|---:|
| Уверенно | Complete + Time Up | 62,92 | 80,60 | 92,38 |
| Сложные | Complete | 61,40 | 78,77 | 90,35 |
| Время | Complete + Time Up | 41,83 | 53,63 | 61,49 |
| Пройдено | Time Up | 65,01 | 83,32 | 95,52 |

Значения совпадают с таблицей REDESIGN-23 и воспроизведены текущим
production-кодом на реальных шрифтах (`assets/fonts/Inter-Variable.ttf`).

---

## 3. Доступная ширина и контрольная матрица

### 3.1. Откуда берётся `availableWidth`

`CompletionMetricsGrid` стоит внутри `SessionCompletionSheet`:

* compact-ветка (pinned CTA): `SingleChildScrollView(padding: 16)` →
  `availableWidth = viewportWidth − 32`;
* non-compact-ветка: `Padding(all: 20)` →
  `availableWidth = viewportWidth − 40`.

`LayoutBuilder` получает ширину **после** этих отступов; повторного
вычитания padding или gap в алгоритме нет. Проверка суммы:
`3 × 88 + 2 × 12 = 288` (SLACK 0,00); `2 × 138 + 12 = 288`.

### 3.2. Classic complete — фактическая геометрия

| Viewport / масштаб | Лист | Ячейка | Подпись | Ширина | +4 | Запас | Колонок | Строк |
|---|---:|---:|---|---:|---:|---:|---:|---:|
| 320×720 @100 % | 280,00 | 85,33 | Уверенно | 62,92 | 66,92 | 22,41 | 3 | 1 |
| | | | Сложные | 61,40 | 65,40 | 23,93 | | 1 |
| | | | Время | 41,83 | 45,83 | 43,51 | | 1 |
| 320×720 @130 % | 288,00 | 88,00 | Уверенно | 80,60 | 84,60 | 7,40 | 3 | 1 |
| | | | Сложные | 78,77 | 82,77 | 9,23 | | 1 |
| | | | Время | 53,63 | 57,63 | 34,37 | | 1 |
| 320×720 @150 % | 288,00 | 138,00 | Уверенно | 92,38 | 96,38 | 45,62 | 2 | 1 |
| | | | Сложные | 90,35 | 94,35 | 47,65 | | 1 |
| | | | Время | 61,49 | 65,49 | 76,51 | | 1 |
| 360×800 @150 % | 328,00 | 101,33 | Уверенно | 92,38 | 96,38 | 8,95 | 3 | 1 |
| | | | Сложные | 90,35 | 94,35 | 10,98 | | 1 |
| | | | Время | 61,49 | 65,49 | 39,84 | | 1 |
| 390×844 @150 % | 358,00 | 111,33 | Уверенно | 92,38 | 96,38 | 18,95 | 3 | 1 |
| | | | Сложные | 90,35 | 94,35 | 20,98 | | 1 |
| | | | Время | 61,49 | 65,49 | 49,84 | | 1 |

### 3.3. Classic Time Up — фактическая геометрия

| Viewport / масштаб | Лист | Ячейка | Подпись | Ширина | +4 | Запас | Колонок | Строк |
|---|---:|---:|---|---:|---:|---:|---:|---:|
| 320×720 @100 % | 280,00 | 85,33 | Пройдено | 65,01 | 69,01 | 20,32 | 3 | 1 |
| | | | Уверенно | 62,92 | 66,92 | 22,41 | | 1 |
| | | | Время | 41,83 | 45,83 | 43,51 | | 1 |
| 320×720 @130 % | 288,00 | 88,00 | **Пройдено** | **83,32** | **87,32** | **4,68** | **3** | **1** |
| | | | Уверенно | 80,60 | 84,60 | 7,40 | | 1 |
| | | | Время | 53,63 | 57,63 | 34,37 | | 1 |
| 320×720 @150 % | 288,00 | 138,00 | Пройдено | 95,52 | 99,52 | 42,48 | 2 | 1 |
| | | | Уверенно | 92,38 | 96,38 | 45,62 | | 1 |
| | | | Время | 61,49 | 65,49 | 76,51 | | 1 |
| 360×800 @150 % | 328,00 | 101,33 | Пройдено | 95,52 | 99,52 | 5,81 | 3 | 1 |
| | | | Уверенно | 92,38 | 96,38 | 8,95 | | 1 |
| | | | Время | 61,49 | 65,49 | 39,84 | | 1 |
| 390×844 @150 % | 358,00 | 111,33 | Пройдено | 95,52 | 99,52 | 15,81 | 3 | 1 |
| | | | Уверенно | 92,38 | 96,38 | 18,95 | | 1 |
| | | | Время | 61,49 | 65,49 | 49,84 | | 1 |

«Строк» — фактическое число строк `RenderParagraph` подписи (не hint и не
значения). Hint («Не знаю и трудно», «Знаю и легко») может переноситься по
словам — это разрешено и не является дефектом; ellipsis/maxLines у подписей,
значений и hint отсутствуют.

Для Time Up без оценок (2 метрики: «Пройдено», «Время») на 320×130 и
320×150 обе ячейки — 138 px, обе подписи в одну строку; проверено
widget-тестом.

### 3.4. Сводка

| Сценарий | 100 % | 130 % | 150 % |
|---|---|---|---|
| 320×720, Classic complete | 3 кол. | 3 кол. | 2 кол. |
| 320×720, Classic Time Up | 3 кол. | **3 кол.** | 2 кол. |
| 360×800, Classic complete/Time Up | — | — | 3 кол. |
| 390×844, Classic complete/Time Up | — | — | 3 кол. |

---

## 4. Проверка формулы

Для каждого кандидата `n`:

```
availableWidth = viewportWidth − 2 × sheetPadding
cell(n)        = (availableWidth − gap × (n − 1)) / n
required       = longestWordWidth + safety
columns        = max { n ∈ [1..N] : cell(n) >= required }
                 (если таких n нет — 1)
```

Фактические величины:

* `gap = 12` (`AppSpacing.sm`), `safety = 4`;
* при `columns = 3`, `availableWidth = 288`: `cell = (288 − 24) / 3 = 88,00`;
* при `columns = 2`: `cell = (288 − 12) / 2 = 138,00`;
* при `availableWidth = 280` (non-compact 320@100): `cell = 85,33`;
* сумма ширин и зазоров равна доступной ширине (проверено: SLACK 0,00).

Граница решения для Time Up на 320×130:

* `83,32 + 4 = 87,32 ≤ 88` — три колонки;
* при safety 4,69: `83,32 + 4,69 = 88,01 > 88` — две колонки
  (unit-тест `Time Up: запас 4,69 px — уже две колонки`);
* при `availableWidth = 285,9` (3 колонки → 87,3 px) Time Up уже получает
  2 колонки, а Classic complete — ещё 3; это доказывает, что «Пройдено»
  действительно входит в расчёт, а не игнорируется.

Измерение и рендер используют один и тот же `TextStyle`/`TextScaler`:
widget-тест сравнивает ширину `TextPainter` по стилю из `RenderParagraph`
с фактической шириной `RenderParagraph` (совпадение < 0,01 px). Жёстко
прописанных размеров вместо стиля виджета в production-коде нет.

---

## 5. Причина «противоречия» и решение

В задании REDESIGN-29 потенциальное противоречие сформулировано так:

> «доступная ширина ячейки при 320×130 — 84,6 px»;
> `83,32 + 4 = 87,32 > 84,6`.

Фактически:

1. **84,6 px — не ширина ячейки.** Это `80,60 + 4` — требуемая ширина
   подписи «Уверенно» в Classic complete. В отчёте REDESIGN-23 фраза
   «ячейка 88 px ≥ 84,6 px» означала именно это, но без пояснения
   читалась как «ячейка 84,6 px».
2. **Фактическая ширина ячейки — 88,0 px** (лист 288 px, 3 колонки, gap 12).
3. «Пройдено» действительно входит в ту же сетку — но в **Time Up**, а не в
   Classic complete. Её требуемая ширина на 130 % — `83,32 + 4 = 87,32 px`,
   что **меньше 88,0 px**; фактический запас 4,68 px.
4. Поэтому три колонки на 320×130 математически допустимы. Если бы
   использовалась ширина ячейки 84,6 px, три колонки действительно были бы
   недопустимы, но production-код использует 88 px.
5. Измерения отчёта (все 12 значений) совпадают с текущим production-кодом;
   совпадают и выводы матрицы (3/3/2 на 320, 3 на 360/390@150).

**Ошибка была только в объяснении отчёта** (односторонняя ссылка на
«Уверенно» и отсутствие «Пройдено»/фактической ширины 88 px), а не в
алгоритме, не в измерениях и не в отображении. Соответствующий фрагмент
REDESIGN-23 исправлен; история этапа не переписана.

---

## 6. Критерии AUD-18-05

| № | Критерий | Результат |
|---|---|---|
| 1 | Все реальные метрики включены в расчёт | ✅ Complete (3) и Time Up (3; 2 без оценок); Practice/Feed без сетки |
| 2 | Ширина измеряется тем же стилем, что и рендер | ✅ `SessionCompletionTheme.metricLabel` + `MediaQuery.textScalerOf`; TextPainter = RenderParagraph |
| 3 | Число колонок математически допустимо | ✅ таблицы §3; safety 4 px соблюдён |
| 4 | Однословные подписи — в одну строку | ✅ 30/30 позиций, строк = 1 |
| 5 | Нет разрыва слов по буквам | ✅ все подписи одной строкой |
| 6 | Нет обрезания текста | ✅ нет maxLines/ellipsis; значения и hint присутствуют |
| 7 | Нет скрытия метрик | ✅ состав и порядок сохранены; «Пройдено» только в Time Up |
| 8 | Значения/порядок/семантика не изменены | ✅ production-код не менялся; тесты проверяют значения и порядок |
| 9 | Работают все варианты завершения | ✅ Classic complete/time up (с оценками и без), Practice, Feed End, Feed Time Up |
| 10 | При 150 % читаемость сохраняется | ✅ 320×150 — 2 колонки; 360/390×150 — 3; подписи одной строкой |

---

## 7. Изменённые файлы

**Production:** нет.

**Тесты:**

* `test/unit/ui/session_completion_layout_test.dart` — +5 тестов:
  Time Up 320×130 (3 колонки, запас 4,68), граница 4,69 (2 колонки),
  участие «Пройдено» в выборе (285,9 px), Time Up 320×150 (2 колонки),
  Time Up 360×150 (3 колонки).
* `test/widget/review/session_completion_layout_test.dart` — +3 теста и
  расширение существующих: Time Up на 320×130 (фактическая ширина 83,32,
  ячейка 88, запас 4,68), матрица 5 сочетаний с «Пройдено», Time Up без
  оценок (2 метрики); общий helper `expectMetricGeometry` проверяет
  ширину ячейки по формуле, ширину `RenderParagraph`, safety gap,
  число строк и порядок метрик — в матрице Classic complete (18) и Time Up (5).

**Документы:**

* `Redesign/audit/fixes/wave1/AUD-18-03-05/README.md` — исправлено
  объяснение 320×130 и добавлен состав наборов; добавлена ссылка на этот
  отчёт.
* `Redesign/audit/final/integration/AUD_18_05_VERIFICATION.md` — этот отчёт.
* `Redesign/audit/final/ISSUES_REGISTER.md`, `REGRESSIONS.md`,
  `journal/STATE.md`, `Redesign/journal/STATE.md` — статус верификации.

**Evidence/harness:**

* `tool/audit29/verify_grid_test.dart` — измерение геометрии (10 сценариев);
* `tool/audit29/renders_test.dart` — 3 реальных PNG;
* `Redesign/audit/final/integration/audit29/` — PNG, логи, baseline git.

---

## 8. Проверки

| Команда | Результат |
|---|---|
| `fvm flutter test test/unit/ui/session_completion_layout_test.dart` | **25/25 passed** |
| `fvm flutter test test/widget/review/session_completion_layout_test.dart` | **17/17 passed** |
| `fvm flutter test test/widget/review/` | **294/294 passed** |
| `fvm flutter analyze --no-pub` | **No issues found!** (92,3 с) |
| `fvm dart format --set-exit-if-changed` (изменённые Dart-файлы) | **0 changed**, exit 0 |
| `fvm flutter test tool/audit29/verify_grid_test.dart --tags golden` | **1/1 passed**, геометрия в логе |
| `fvm flutter test tool/audit29/renders_test.dart --update-goldens --tags golden` | **1/1 passed**, 3 PNG |
| `fvm flutter test tool/audit29/renders_test.dart --tags golden` (без update) | **1/1 passed**, PNG воспроизводятся |

Логи — `Redesign/audit/final/integration/audit29/evidence/`:
`unit-completion-layout.log`, `widget-completion-layout.log`,
`widget-review-folder.log`, `analyze.log`, `format.log`,
`geometry-probe.log`, `renders-golden-check.log`.

Полный `flutter test` не запускался: production-код не менялся; обязательный
для задачи набор `test/widget/review/` и новые тесты зелёные.

---

## 9. Рендеры

Существующие рендеры REDESIGN-23 проверены визуально:

* `Redesign/audit/fixes/wave1/AUD-18-03-05/screenshots/after/classic_320x720_150.png` —
  Classic complete, 2 колонки, подписи одной строкой;
* `.../timeup_390x844_150.png` — Time Up, «Пройдено» в сетке, 3 колонки.

Новые рендеры текущего production-кода (320×720):

* `Redesign/audit/final/integration/audit29/classic_320x720_130.png` —
  complete, 3 колонки, ячейка 88 px;
* `.../timeup_320x720_130.png` — Time Up, «Пройдено» 83,32 px в ячейке
  88 px, три колонки; визуально подпись не обрезана и не переносится;
* `.../timeup_320x720_150.png` — Time Up, 2 колонки.

Пиксельное сравнение «до/после» не требуется: production-код не менялся.

---

## 10. Непроверенные сценарии и ограничения

* Реальные устройства, iOS home indicator, Android nonlinear `TextScaler`,
  нативные клавиатуры не проверялись; использованы `FakeViewPadding` и
  линейный `TextScaler` в widget-тестах.
* Тёмная тема, высокий контраст, OpenDyslexic: стиль метрики берётся из
  `SessionCompletionTheme.metricLabel`, измерение использует тот же стиль;
  отдельные рендеры этих состояний не снимались.
* Локаль только `ru` и направление LTR; RTL не проверялся.
* Окна ниже ~476 px по высоте остаются на прежней прокрутке всей страницы
  (AUD-18-03); сетка метрик при этом не меняется.
* Легенда `CompletionRatingStrip` по-прежнему `maxLines: 1`/`softWrap: false`
  и может обрезать длинные подписи на узком экране — это отдельный P3
  («Затрудняюсь»), в REDESIGN-29 не исправлялся.
* Очень узкая ширина, при которой даже одна колонка меньше самого длинного
  слова (вне матрицы 320–390), алгоритм вернёт 1 колонку; перенос по буквам
  там неизбежен без уменьшения кегля/ellipsis, которые запрещены.
* `AUD-18-04` (KPI главной) не затрагивался.

---

## 11. Git

| Момент | Значение |
|---|---|
| Ветка | `main` |
| HEAD до | `c00a46bfd1d04c0acf02c38fde4c18b153545098` |
| HEAD после | `c00a46bfd1d04c0acf02c38fde4c18b153545098` |
| Коммиты/push | нет |
| Baseline status | `Redesign/audit/final/integration/audit29/git-status-before.txt`: **422 записи** (74 `M` + 348 `??`) до task-артефактов; текущий status — 423 (добавлен `?? tool/audit29/`) |
| После | те же tracked-изменения; новые артефакты — `tool/audit29/`, `Redesign/audit/final/integration/audit29/`; production-файлы не менялись |

Все незакоммиченные изменения предыдущих REDESIGN-этапов сохранены.
`git reset`/`clean`/`stash`/checkout/commit/push не выполнялись.
