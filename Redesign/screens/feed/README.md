# Feed Mode — REDESIGN-09

Полный UX/UI-редизайн режима «Лента» CardFlow. Этап проектирования: Flutter-код
(`lib/`, `test/`, `pubspec.yaml`) **не изменялся**. Реализация не начата и ждёт
отдельного утверждения.

## Документы

- [`DESIGN_REVIEW.md`](DESIGN_REVIEW.md) — аудит текущей ленты, три концепции,
  сравнение по 10 критериям, выбранная концепция C+ и механика жестов.
- [`FEED_IMPLEMENTATION_PLAN.md`](FEED_IMPLEMENTATION_PLAN.md)
  — план Flutter-реализации (архитектура, файлы, тесты, риски).
- [`stitch/generate.py`](stitch/generate.py) — исходники 24 макетов 390×844
  (HTML + PNG); [`stitch/contact_sheet.png`](stitch/contact_sheet.png) — обзор.

## Артефакты

| Папка/файл | Что внутри |
|---|---|
| `current/` | 26 реальных Flutter-рендеров текущей ленты: 360/390/430/1280, вопрос/ответ/фото/длинный текст/формула/переход/конец/загрузка/ошибка/130–150 %, середина переворота |
| `stitch/` | 24 точных макета 390×844 @2x (3 концепции × 8 состояний), HTML-исходники, contact sheet |
| `stitch/screens.json` | карта 24 экранов Stitch: состояние → screen id |
| `README.md` | этот файл |

## Stitch

Проект: [CardFlow — Redesign-01](https://stitch.google.com/projects/5894572234049879537)  
ID: `projects/5894572234049879537`  
Дизайн-система: `assets/9044246302736534310` (Friendly Premium).

24 экрана (8 состояний × A/B/C): полные ID и соответствие состояниям —
в [`DESIGN_REVIEW.md`](DESIGN_REVIEW.md) §5. Скриншоты в Stitch заменены на
точные локальные рендеры, чтобы сравнение шло на одном визуальном языке.

## Как воспроизвести

```bash
# текущая лента (audit-only, golden, не CI)
fvm flutter test tool/screenshots/feed_audit_test.dart --no-pub --update-goldens

# точные макеты 390×844 @2x (Chrome headless)
python Redesign/screens/feed/stitch/generate.py
python Redesign/screens/feed/stitch/make_contact_sheet.py
```

## Статус

- Аудит: 29 audit-кейсов, 26 PNG реальных рендеров.
- Концепции: 24/24 PNG + HTML.
- Stitch: 24 экрана (ID — в `DESIGN_REVIEW.md`).
- Выбрана **C+ / Visual Feed**; Flutter-код не менялся; ждём утверждения.
