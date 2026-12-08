# Wave 3 — реальные Flutter-рендеры

Все PNG получены `tool/audit17/shots_wave3_test.dart` (audit-golden, не CI)
на HEAD `c00a46b` 2026-12-04, DPR 2 для окон < 1000 px (телефоны и 800 × 600), DPR 1 для 1280 × 800;
шрифты Inter/Manrope/MaterialIcons/KaTeX подложены явно. Это **не**
Stitch/HTML-макеты.

> **Состояние набора.** `practice/` обновлена после CF-16, `test/` — после
> CF-17 (этап Test: `StudyScene`/`StudyActionDock`/`StudyFeedbackPanel`),
> `typing/` — после CF-17 (этап Typing: Study-каркас, поле «Ваш ответ»,
> сравнение «Ваш ответ»/«Правильный ответ», `readOnly`).
> `match/`, `true_false/` показывают состояние **до** CF-17 и будут
> обновлены на своих этапах. «До» Practice сохранено в
> `../evidence/before/practice/`; «до» Study — в `../evidence/before/study/`.
> Пары «до/после»: Test — `../contact_sheet_test_before_after.png`,
> Typing — `../contact_sheet_typing_before_after.png`.

## Структура

```
practice/{question,answer,progress,completion,long_words,image,formula,
          formula_answer,empty,error}/<size>_<scale>.png
test/{question,feedback_wrong,feedback_correct,next_question,results,empty}/...
typing/{field,typed,check,wrong,comparison,gave_up,next_question,empty}/...
match/{initial,matched,mismatch,empty}/...
true_false/{selection,feedback,empty}/...
typography/soft_hyphen_{100,150}.png   ← проба CF-07 (без сетки состояний)
manifest.tsv                            ← mode/state/case/bytes/file
```

Имя файла: `<ширина>x<высота>_<масштаб>.png`, например
`360x800_150.png` = 360 × 800, системный кегль 150 %.

## Матрица

| Состояние | Основная матрица (9) | Дополнительно |
|---|---|---|
| practice question/answer/progress/completion | 360/390/430 × 100, 360/390 × 130/150, 800×600, 1280×800 | — |
| practice long_words | то же (9) | — |
| practice image/formula/formula_answer/empty/error | 360×150, 390×100, 800×600, 1280×800 | — |
| test question/feedback_wrong/feedback_correct/next_question/results | основная (9) | — |
| test empty | 360×150, 390×100, 800×600, 1280×800 | — |
| typing field/typed/check/wrong/next_question | основная (9) | — |
| typing comparison/gave_up/empty | 360×150, 390×100, 800×600, 1280×800 | — |
| match initial | основная (9) | — |
| match matched/mismatch/empty | 360×150, 390×100, 800×600, 1280×800 | — |
| true_false selection/feedback | основная (9) | — |
| true_false empty | 360×150, 390×100, 800×600, 1280×800 | — |
| typography probe | 100 %, 150 % | отдельный лист |

Основная матрица: 360×800 100/130/150, 390×844 100/130/150, 430×932 100,
800×600 100, 1280×800 100 (все размеры и все три масштаба задания).
Всего — 216 рендеров (`manifest.tsv`), из них Typing — 57.

## Контактные листы

- `../contact_sheet.png` — 21 ключевое состояние 390 × 844 / 100 % (Practice,
  Test целиком, Typing целиком, Match, VF);
- `../contact_sheet_scale.png` — 100/130/150 % (360 × 800), включая
  «Ввод · сравнение»;
- `../contact_sheet_desktop.png` — 800 × 600 / 1280 × 800, включая
  «Ввод · сравнение»;
- `../contact_sheet_typography.png` — CF-07 в Practice (360);
- `../contact_sheet_hyphen_probe.png` — plain/soft/zwsp/hard, 100/150 %;
- `../contact_sheet_test_before_after.png` — Test «до/после» CF-17
  (вопрос, неверный ответ, 150 %, 800 × 600, итоги);
- `../contact_sheet_typing_states.png` — Typing: 12 состояний/размеров
  (вопрос+поле, ввод, верно, почти, неверно, сдался, следующий вопрос,
  360×150, 800×600, 1280×800, пусто);
- `../contact_sheet_typing_before_after.png` — Typing «до/после» CF-17
  (вопрос и поле, верный ответ, неверный ответ/diff, 360 × 150 %, 800 × 600).

## Ограничение

Изображения в golden-рендерах показывают placeholder/«Изображение
недоступно»: `Image.memory` декодируется асинхронно, audit-harness не
выполняет реальный `runAsync`. Это ограничение harness, а не вывод о
вёрстке; слот изображения проверяется widget-тестами (`CardImageBudget`,
`card_image_parity_test`) и на устройстве. См. `PRACTICE_AUDIT.md` PA-10.
