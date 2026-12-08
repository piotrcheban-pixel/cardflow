# Classic study screen — REDESIGN-07/08

Дизайн-этап — REDESIGN-07, реализация — REDESIGN-08 (B+ / Focused Balance,
только классика). Главные документы:

- [`DESIGN_REVIEW.md`](DESIGN_REVIEW.md) — аудит, три концепции, сравнение, выбор B+.
- [`CLASSIC_STUDY_IMPLEMENTATION_PLAN.md`](../../implementation/CLASSIC_STUDY_IMPLEMENTATION_PLAN.md) — план реализации.
- [`IMPLEMENTATION_REPORT.md`](../../implementation/classic-study/IMPLEMENTATION_REPORT.md) — что сделано, проверки, ограничения.

## Stitch

Проект: [CardFlow — Redesign-01: Главная «Мои колоды» (Friendly Premium)](https://stitch.google.com/projects/5894572234049879537)  
ID: `projects/5894572234049879537`  
Дизайн-система: `assets/9044246302736534310` (Friendly Premium).

15 экранов: A Focus, B Balanced, C Immersive × 5 состояний (вопрос, ответ,
изображение, длинный текст, оценки). Полные ID — в `DESIGN_REVIEW.md` §4.

## Локальные рендеры

- `before/` — реальные рендеры до реализации (audit-only harness).
- `after/` — реальные рендеры после реализации.
- `stitch/` — 15 точных PNG 390 × 844 @2x + `contact_sheet.png`.
- `stitch/html/` — HTML-исходники макетов.
- `compare/current_vs_B.png` — историческое сравнение до редизайна и выбранной B+.
- `compare/before_after_390.png`, `before_after_150.png`,
  `before_after_image.png` — итоговые сравнения.
- `stitch/generate.py` — генератор макетов (не приложение).

## Воспроизведение

```bash
# текущее приложение (audit-only, golden, не CI)
fvm flutter test tool/screenshots/classic_audit_test.dart --no-pub --update-goldens

# HTML → PNG (Chrome headless, 390×844 @2x)
python Redesign/screens/classic/stitch/generate.py
# затем Chrome headless для каждого html/*.html:
#   --headless=new --force-device-scale-factor=2 --window-size=390,844
#   --screenshot=... file:///.../html/<name>.html
```

## Статус

- 21/21 audit-кейс зелёные (before и after).
- 15/15 концепций имеют PNG.
- REDESIGN-08: B+ реализован только для классики; отчёт —
  `Redesign/implementation/classic-study/IMPLEMENTATION_REPORT.md`.
