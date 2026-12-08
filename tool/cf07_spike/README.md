# CF-07 — технический spike русских переносов (Flutter 3.47.9)

**Статус:** исследование завершено, решение — **NO-GO** для варианта «U+00AD +
собственный painter» в текущей версии Flutter. Отчёт:
`Redesign/audit/final/CF07_TECHNICAL_SPIKE.md`.

**Границы:** только `tool/cf07_spike/` и `Redesign/audit/final/cf07/`.
`lib/`, `test/`, `pubspec.yaml` не изменялись; runtime-зависимости не
добавлялись; коммитов нет.

## Запуск

```powershell
# Данные и проверки (без PNG, быстро)
fvm flutter test tool/cf07_spike/probe_soft_hyphen_test.dart --no-pub
fvm flutter test tool/cf07_spike/probe_soft_hyphen_metrics_test.dart --no-pub
fvm flutter test tool/cf07_spike/probe_painter_test.dart --no-pub
fvm flutter test tool/cf07_spike/matrix_invariants_test.dart --no-pub
fvm flutter test tool/cf07_spike/quality_test.dart --no-pub
fvm flutter test tool/cf07_spike/perf_test.dart --no-pub

# Реальные Flutter-рендеры (golden PNG)
fvm flutter test tool/cf07_spike/render_test.dart --no-pub `
    --update-goldens --tags golden
fvm flutter test tool/cf07_spike/render_clip_probe_test.dart --no-pub `
    --update-goldens --tags golden

# Контактные листы и вырезки (Python + Pillow)
python tool/cf07_spike/contact_sheets.py
python tool/cf07_spike/word_matrix.py
python tool/cf07_spike/crops.py
```

Golden-файлы и данные пишутся в `Redesign/audit/final/cf07/`.

## Файлы

| Файл | Назначение |
|---|---|
| `spike_support.dart` | Шрифты, view, golden, замеры строк `TextPainter` |
| `spike_content.dart` | 13 типов содержимого матрицы + реальные LaTeX/cloze-карточки |
| `soft_hyphenator_prototype.dart` | Прототип правил слогоделения (НИ В КОЕМ СЛУЧАЕ не production) |
| `hyphenating_text_prototype.dart` | `HyphenatingText`, `HyphenatingSpanText`, `HyphenatingTextReserved`, painter |
| `liang_reference.dart` | Liang-эталон по TeX-паттернам (только для оценки качества) |
| `probe_*_test.dart` | Поведение U+00AD, метрики, painter, семантика, hit testing, resize |
| `matrix_invariants_test.dart` | Полная матрица 5 × 3 × 3 × 13, инварианты |
| `quality_test.dart` | Качество правил против TeX-паттернов |
| `perf_test.dart` | Замеры подготовки текста и layout |
| `render_test.dart`, `render_clip_probe_test.dart` | Golden-рендеры |
| `contact_sheets.py`, `word_matrix.py`, `crops.py` | Контактные листы и пиксельные вырезки |

## Эталон качества (не коммитится)

`quality_test.dart` сравнивает правила с TeX-паттернами `hyph-ru.tex`
(LPPL 1.2+, A. I. Lebedev, 1999–2003; 68 421 байт). Файл **не коммитится** по
лицензионным причинам; тест без него помечает сверку как пропущенную.

Скачать во временный каталог:

```powershell
$dir = Join-Path $env:TEMP 'cf07_spike'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Invoke-WebRequest `
  -Uri 'https://raw.githubusercontent.com/hyphenation/tex-hyphen/master/hyph-utf8/tex/generic/hyph-utf8/patterns/tex/hyph-ru.tex' `
  -OutFile (Join-Path $dir 'hyph-ru.tex') -UseBasicParsing
```

Примечание: паттерны TeX — типографский эталон, а не единственная школьная
норма; отчёт различает «опасные» (недопустимые) и «альтернативные» переносы.
