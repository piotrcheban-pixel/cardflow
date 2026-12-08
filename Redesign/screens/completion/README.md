# Completion screen — REDESIGN-11/12/13

Проектирование и реализация экрана завершения обучения CardFlow в характере
**Achievement without Noise** (Friendly Premium). Концепция C и Q1–Q9
реализованы; итог — в
[`Redesign/implementation/completion/IMPLEMENTATION_REPORT.md`](../../implementation/completion/IMPLEMENTATION_REPORT.md).

## Документы

- [`DESIGN_REVIEW.md`](DESIGN_REVIEW.md) — аудит фактических сценариев,
  доступные показатели, три концепции, восемь состояний, сравнение по десяти
  критериям, выбор **C · Motivational Finish**, итоговая спецификация, риски.
- [`COMPLETION_IMPLEMENTATION_PLAN.md`](COMPLETION_IMPLEMENTATION_PLAN.md) —
  план Flutter-реализации: компоненты, данные, проводка по режимам, ARB, тесты,
  файлы, риски.
- [`stitch/generate.py`](stitch/generate.py) — точные HTML-исходники 390 × 844
  и адаптивных вариантов (не приложение).
- [`stitch/make_contact_sheet.py`](stitch/make_contact_sheet.py) — контактные
  листы.

## Главные выводы

1. Единого экрана завершения нет: классика, тренировка и лента реализованы
   раздельно; у них разные наборы данных, действия и даже визуальные системы.
2. Лента печатает «Просмотрено карточек: N», где N — **всего карточек**, а не
   просмотренные. В time-up используется позиция текущей страницы.
3. В классике time-up шапка показывает `8 / 20` при семи оценённых; остаток не
   выводится. «Ещё раз» перечитывает колоду и может вести в пустой экран.
4. Тренировка не хранит разбивку оценок и время; показывать их нельзя.
5. При системном кегле 150 % текущие четыре ячейки оценок обрезают подписи
   («Затру…», «Лег…»).
6. Выбрана **C · Motivational Finish**: мятная сцена завершения, печать,
   крупный результат и один белый лист сводки. C набрала **9,35/10**; B — 9,25;
   A — 9,05.

## Stitch

Проект: [CardFlow — Redesign-01](https://stitch.google.com/projects/5894572234049879537)  
ID: `projects/5894572234049879537`  
Дизайн-система: `assets/9044246302736534310` (Friendly Premium).

| Концепция | Stitch screen | Локальный канонический PNG |
|---|---|---|
| A · Calm Achievement | `projects/5894572234049879537/screens/8a42b2b0128c4065a9d0a3b5ddf9e4c0` | `stitch/A_calm_achievement_390x844.png` |
| B · Progress Summary | `projects/5894572234049879537/screens/a80a7fe6bbe6496eb72acb06b0a8211f` | `stitch/B_progress_summary_390x844.png` |
| C · Motivational Finish | `projects/5894572234049879537/screens/678625d95886475d889c34f783d86357` | `stitch/C_motivational_finish_390x844.png` |

Дополнительные Stitch-экраны состояний (low/time-up) и их ID — в
[`stitch/screens.json`](stitch/screens.json). Локальные `states/` — канонические
источники для всех 24 состояний; primary-экраны Stitch заменены точными
исходниками.

## Артефакты

| Путь | Что внутри |
|---|---|
| `current/` | 14 реальных Flutter-рендеров **до** реализации: классика (12/8/16/2 карточки), time-up, 360/390/430, 130/150 %, лента (конец и time-up), тренировка, пустая сессия, диалог выхода; плюс `contact_sheet.png`. Числа в `*_demo` — демонстрационные |
| `../../implementation/completion/` | Реализация C: отчёт, 17 production-скриншотов и контактный лист |
| `stitch/states/` | 24 точных макета 390 × 844 @2x (3 концепции × 8 состояний) |
| `stitch/adaptive/` | 18 рендеров адаптивности: 360, 390, 430, 130 %, 150 %, 360 + 150 % |
| `stitch/html/` | HTML-исходники всех состояний и адаптивных вариантов |
| `stitch/contact_sheet.png` | все 24 состояния с подписями |
| `stitch/comparison.png` | текущий экран vs A vs B vs C |
| `stitch/adaptive_sheet.png` | матрица адаптивности трёх концепций |
| `stitch/screens.json` | карта Stitch ID и файлов |
| `stitch/generate.py` | генератор точных макетов и PNG |
| `stitch/make_contact_sheet.py` | контактные листы |

Все числовые значения в макетах — **демонстрационные**; на контактных листах
стоит пометка «Демонстрационные данные · REDESIGN-11». Это не данные
приложения и не статистика из БД.

## Воспроизведение

```bash
# текущее приложение (audit-only, golden, не входит в CI)
fvm flutter test tool/screenshots/completion_audit_test.dart --no-pub --update-goldens

# точные 390 × 844 и адаптивные рендеры (Chrome headless)
python Redesign/screens/completion/stitch/generate.py
python Redesign/screens/completion/stitch/make_contact_sheet.py
```

## Статус

- Аудит кода и данных: выполнен по фактическим файлам, не по старым отчётам.
- Три концепции × 8 состояний: 24 PNG + HTML.
- Адаптивность: 360 × 800, 390 × 844, 430 × 932, 130 %, 150 %,
  360 × 800 / 150 %.
- Сравнение по 10 критериям: C = 9,35, B = 9,25, A = 9,05.
- Выбрана C · Motivational Finish; решения **Q1–Q9 утверждены** (REDESIGN-12).
- `COMPLETION_IMPLEMENTATION_PLAN.md` приведён к единому контракту; Flutter-код
  не менялся, реализация не начата.
