# REDESIGN-17 · Wave 3 — Practice и Study-режимы

**Статус:** Wave 3 реализуется. **CF-16 (Practice) — fixed.**
**CF-17: Test, Typing, Match и True/False — fixed (4/4)** (этапы 2026-12-04;
Typing и Match приняты владельцем, True/False — визуальная приёмка подготовлена).
**CF-19 (навигационная рейка 640–1024) — fixed**, **CF-20 (предпросмотр без
нулевых блоков) — fixed**, **CF-22 (верхняя привязка короткого содержимого
Classic) — fixed** (этапы 2026-12-04; 18 новых тестов CF-22, всего с
CF-19/CF-20 — 44; полный прогон 4092 + 1 skipped). Далее по плану —
GO/NO-GO CF-07 (только по отдельной команде владельца). STOP GATE снят
владельцем; Q1–Q12 утверждены.
**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(`main`), рабочее дерево с прежними незакоммиченными редизайнами сохранено.
**Ветка/коммиты:** не создавались; push не выполнялся.

---

## 1. Что сделано

1. Изучены `AGENTS.md`, `SPEC.md`, `journal/STATE.md`,
   `Redesign/journal/STATE.md`, `ISSUES_REGISTER.md`,
   `FIX_PRIORITY_PLAN.md`, `SCORECARD.md`, отчёты Wave 1/2 и утверждённые
   дизайн-спецификации Classic B+, Feed C+, Completion C.
2. Проведён аудит Practice и четырёх Study-режимов по фактическому коду и
   **реальным Flutter-рендерам** (не HTML-макетам): 167 PNG на старте,
   после этапов Practice/Test/Typing/Match/True/False — **305 PNG**;
   матрица 360/390/430 × 100/130/150 %, 800 × 600, 1280 × 800.
3. Составлен план TDD-этапов, карта переиспользования компонентов,
   предложение ADR по русским переносам (CF-07), матрица адаптивности,
   риски и открытые вопросы.
4. На этапе аудита `lib/`, `test/`, `pubspec.yaml` **не изменялись**; после
   реализации изменения — только перечисленные в отчётах Study-этапов файлы
   (включая `true_false_screen.dart`, ARB/gen-l10n и тесты). Новые
   audit-пути — `Redesign/audit/fixes/wave3/` и `tool/audit17/`.
5. **Реализация (2026-12-04):** Practice → Test → Typing → Match →
   True/False переведены на общий Study-каркас; полный прогон после Match —
   **4014 passed + 1 skipped**, после True/False — см.
   `TRUE_FALSE_IMPLEMENTATION_REPORT.md`; analyze 0; Classic parity ниже
   шапки — 0 изменённых пикселей. Отчёты:
   `PRACTICE_IMPLEMENTATION_REPORT.md`,
   `TEST_IMPLEMENTATION_REPORT.md`, `TYPING_IMPLEMENTATION_REPORT.md`,
   `MATCH_IMPLEMENTATION_REPORT.md`, `TRUE_FALSE_IMPLEMENTATION_REPORT.md`.

---

## 2. Точный состав Wave 3 (сверено с регистром)

Все — **P2**, открыты; P3 (`CF-23…CF-38`) — Wave 4, не входят.

| ID | Экран | Сценарий | Что не так (кратко) | План |
|---|---|---|---|---|
| **CF-16** | Practice | вопрос → ответ → оценка → завершение | старый `SessionCard`, оценки внутри карточки, холодная палитра, прогресс «оценено», шапка без счётчика | `WAVE3_IMPLEMENTATION_PLAN.md` §5 |
| **CF-17** | Test/Typing/Match/VF | каждый режим до итогов | чужой каркас, огромная пустота сверху, три разные обратные связи, кнопки ломаются на 150 %, diff нечитаем, сетка «Пар» в 1 колонку на 150 %, итоги «чужой» экран | §6 |
| **CF-19** | Оболочка 640–1024 | 800×600 | 7 иконок без подписей, hover на планшете нет | §7 |
| **CF-20** | Предпросмотр | после генерации | нулевые блоки изображений и «Без источника» на каждой карточке | §8 |
| **CF-22** | Classic | короткий вопрос | сцена 500, текст по центру, ~200/300 px пустоты | §9 — **fixed** (вариант A, top-anchor текста; Q6) |
| **CF-07** | Feed/Practice/Study | 150 %, длинные слова | перенос по символам без дефиса | `TYPOGRAPHY_ADR_PROPOSAL.md` — spike/ADR |

`CF-21` — not reproduced (Wave 2), в Wave 3 не входит. `CF-01…CF-18`
(fixed) не переоткрываются.

---

## 3. Главные выводы аудита

- **Practice** — 6,1/10 в `SCORECARD`: функционально полный, но визуально
  «другой продукт»: `SessionCard` на всю высоту (≈ 690 px), серая рамка,
  оценки в нижней полосе карточки, синяя полоса «оценено», шапка без
  счётчика. Classic-сцена 500/640 + док решают это без смены движка.
- **Study-режимы** — 6,0/10: четыре экрана с разной геометрией; вопрос
  начинается на ≈ 42 % высоты, сверху 330–380 px пустоты; три разные
  реализации обратной связи; на 150 % «Показать ответ»/«Неверно»/сетка
  «Пар» ломаются; diff «Ввода» невозможно прочитать (`определневерниео`).
- **CF-07 воспроизведён шире, чем в регистре** (там указан Feed):
  Practice 130/150 % (100 % — для контраста), Study-варианты. Flutter 3.47.9 даёт break по
  soft hyphen, но **не рисует дефис**; `Hyphens` API появился позже
  (официальный breaking change 2026-11-08). Рекомендация — своё решение
  (soft hyphen + painter) после spike; зависимость не добавлять сейчас.
- **Completion C / empty / error** уже согласованы и не меняются;
  `StudyResultsView` — единственный «чужой» терминальный экран, его
  представление предлагается привести к `SessionCompletionTheme`.
- **Classic B+ / Feed C+ / Completion C** не перерисовываются. Для
  Practice/Study нужны только аддитивные `info`/`revealKey` в Classic-
  компонентах (default = прежний вид) и, по разрешению, извлечение
  `ClassicStudyScene` без изменения пикселей.
- **242 PNG** — реальные рендеры; harness: 35/35 групп, без исключений
  overflow и без `SHOOT EXCEPTION`. Ограничение: изображения в golden показывают placeholder
  (асинхронное декодирование), это отмечено в аудите (PA-10).

---

## 4. Артефакты

| Файл | Что |
|---|---|
| `README.md` | этот обзор |
| `PRACTICE_IMPLEMENTATION_REPORT.md` | этап Practice: CF-16, изменённые файлы, тесты, pixel-parity, ограничения |
| `TEST_IMPLEMENTATION_REPORT.md` | этап Test: Study-каркас, feedback, матрица, ограничения |
| `TYPING_IMPLEMENTATION_REPORT.md` | этап Typing: поле/док/сравнение, readOnly, 44 теста, 57 PNG |
| `MATCH_IMPLEMENTATION_REPORT.md` | этап Match: сетка ≥2 колонок, статистика, clamp, таймеры, завершение, 42 теста, 47 PNG |
| `TRUE_FALSE_IMPLEMENTATION_REPORT.md` | этап True/False: Study-каркас, row/column, «Неверно», 34 теста, 63 PNG |
| `CF19_IMPLEMENTATION_REPORT.md` | CF-19: раскрываемая рейка 640–1023, 18 тестов, 13 PNG «после» + 13 «до», contact sheets |
| `CF20_IMPLEMENTATION_REPORT.md` | CF-20: пустые блоки убраны, компактные действия, «Без источника» только при материалах, 8 тестов, 20 PNG + 20 «до», contact sheets |
| `CF22_IMPLEMENTATION_REPORT.md` | CF-22: верхняя привязка короткого содержимого Classic (32 px), критерий по фактической высоте, 18 тестов, 20 PNG + 20 «до», parity 8/8, contact sheets |
| `WAVE3_IMPLEMENTATION_PLAN.md` | точный план: 6 CF, архитектура, TDD-этапы, файлы, тесты, риски, Q1–Q12 |
| `PRACTICE_AUDIT.md` | аудит Practice: PA-01…PA-13, сравнение с Classic, целевые требования |
| `STUDY_MODES_AUDIT.md` | аудит Test/Typing/Match/VF + StudyResults: SH/ST/TY/MA/VF/RS |
| `TYPOGRAPHY_ADR_PROPOSAL.md` | CF-07: факты Flutter 3.47.9, варианты A–F, рекомендация D+E, черновик ADR-079 |
| `COMPONENT_REUSE_MAP.md` | инвентарь, новые/изменяемые/переиспользуемые компоненты, контракты ключей |
| `screenshots/` | **358 PNG**: `practice/`, `test/`, `typing/`, `match/`, `true_false/`, `cf19/` (13), `cf20/` (20), `cf22/` (20), `typography/`, `manifest.tsv` |
| `contact_sheet.png` | ключевые состояния 390 × 844 (25 ячеек) |
| `contact_sheet_scale.png` | 100/130/150 % на 360 × 800 |
| `contact_sheet_desktop.png` | 800 × 600 / 1280 × 800 |
| `contact_sheet_typing_states.png` / `..._typing_before_after.png` | Typing: 12 состояний / «до-после» |
| `contact_sheet_match_states.png` / `..._match_before_after.png` | Match: 12 состояний / 7 пар «до-после» |
| `contact_sheet_cf19_rail.png` / `contact_sheet_cf19_scale.png` | CF-19: свёрнутая/раскрытая/границы и 100/130/150 % |
| `contact_sheet_cf20_states.png` / `contact_sheet_cf20_before_after.png` | CF-20: 5 состояний и 4 пары «до/после» |
| `contact_sheet_cf22_before_after.png` / `contact_sheet_cf22_matrix.png` | CF-22: 11 пар «до/после» и матрица масштабов/ширин |
| `contact_sheet_typography.png` | CF-07 в Practice |
| `contact_sheet_hyphen_probe.png` | проба plain/soft/zwsp/hard на Flutter 3.47.9 |
| `tool/audit17/shots_wave3_test.dart` | audit-harness Practice/Study (golden, не CI, не `lib/`/`test/`) |
| `tool/audit17/shots_cf19_cf20_test.dart` | audit-harness оболочки и предпросмотра |
| `tool/screenshots/cf22_stage_test.dart` | audit-harness CF-22: геометрия и рендеры «до/после» (`CF22_PHASE`) |
| `tool/cf22_contact_sheet.py` / `tool/cf22_geometry_table.py` | CF-22: контактные листы, parity-таблица, сводка геометрии |
| `tool/audit17/soft_hyphen_probe_test.dart` | проба переносов |
| `tool/audit17/contact_sheet.py` | сборка контактных листов |

---

## 5. Как воспроизвести скриншоты

```powershell
# 1. Матрица Practice + Study (242 PNG)
fvm flutter test tool/audit17/shots_wave3_test.dart --no-pub `
  --update-goldens --tags golden

# 2. Проба переносов (2 PNG)
fvm flutter test tool/audit17/soft_hyphen_probe_test.dart --no-pub `
  --update-goldens --tags golden

# 3. Контактные листы (Python + Pillow)
C:\Users\piotr\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe `
  tool/audit17/contact_sheet.py
```

Матрица:
- Practice: вопрос, ответ, прогресс, завершение, длинные слова, изображение,
  формула, формула-ответ, пусто, ошибка; 9 кейсов у основных, 4 у
  дополнительных;
- Test: вопрос, неверный ответ, итоги, пусто;
- Typing: поле, точный ответ, неверный ответ, пусто;
- Match: начало, выбрана плитка, совпадение, несовпадение, 3 пары,
  завершение, прокрутка, пусто;
- VF: выбор, ответ, пусто;
- размеры 360 × 800 / 390 × 844 / 430 × 932 / 800 × 600 / 1280 × 800;
- масштабы 100 / 130 / 150 % (на 360 и 390).

---

## 6. Проверки текущей итерации

```text
fvm flutter test tool/audit17/shots_wave3_test.dart --update-goldens --tags golden
  Practice-subset: 10/10 групп; полный harness 25 групп — в финале волны
fvm flutter test --exclude-tags golden,live
  3882 passed + 1 skipped, exit 0 (Practice-этап, 05:58)
fvm flutter test test/widget/review
  202 passed
fvm flutter analyze --no-pub
  No issues found!
fvm dart format --set-exit-if-changed <изменённые файлы>
  0 changed (Practice-этап)
git status --porcelain -- Redesign/audit/fixes/wave3 tool/audit17
  ?? Redesign/audit/fixes/wave3/
  ?? tool/audit17/
```

`lib/`, `test/`, `pubspec.yaml` — изменены только файлы Practice-этапа
(см. `PRACTICE_IMPLEMENTATION_REPORT.md`); `pubspec.yaml` не менялся;
существующие незакоммиченные изменения предыдущих редизайнов сохранены.

---

## 7. Решения Q1–Q12 (утверждены владельцем 2026-12-04)

| # | Вопрос | Рекомендация |
|---|---|---|
| Q1 | аддитивные `info`/`revealKey` в Classic-компонентах | да |
| Q2 | извлечь `ClassicStudyScene` из Classic-экрана (pixel-identical) | да, с golden-диффом |
| Q3 | убрать FSRS-чип из Study-шапки | да |
| Q4 | рестайл `StudyResultsView` (только представление) | да |
| Q5 | «Ошибка» → «Неверно» (ARB) | да |
| Q6 | CF-22: top-anchor текста в Classic | да — реализовано (вариант A) |
| Q7 | CF-19: раскрываемая рейка (default collapsed) | да |
| Q8 | CF-20: скрыть «Без источника» у prompt-only | да |
| Q9 | CF-07: spike D (soft hyphen + painter) | да; fallback — Flutter upgrade |
| Q10 | трактовка границ: presentation-only | подтвердить |
| Q11 | точечные правки существующих тестов (ключи/структура) | да |
| Q12 | audit-harness `tool/audit17/` | подтвердить (уже создан) |

---

## 8. STOP GATE и текущий статус

- STOP GATE **снят** владельцем 2026-12-04; Q1–Q12 утверждены.
- **Этап 0 (RED), Practice (CF-16), все четыре Study-режима (CF-17),
  CF-19, CF-20 и CF-22 выполнены.** Базовый полный прогон после Match — 4014
  passed + 1 skipped; после True/False — в
  `TRUE_FALSE_IMPLEMENTATION_REPORT.md`; после CF-19/CF-20 — 4074; после
  CF-22 — **4092 + 1 skipped**; `analyze` — 0; Classic-parity ниже шапки — 0
  изменённых пикселей, для CF-22 — 8/8 неизменных сценариев байт-в-байт.
  Отчёты — `PRACTICE_IMPLEMENTATION_REPORT.md`,
  `TEST_IMPLEMENTATION_REPORT.md`, `TYPING_IMPLEMENTATION_REPORT.md`,
  `MATCH_IMPLEMENTATION_REPORT.md`, `TRUE_FALSE_IMPLEMENTATION_REPORT.md`,
  `CF19_IMPLEMENTATION_REPORT.md`, `CF20_IMPLEMENTATION_REPORT.md`,
  `CF22_IMPLEMENTATION_REPORT.md`.
- `pubspec.yaml` не менялся; Wave 4 / P3 не затрагивались; существующие
  незакоммиченные изменения предыдущих редизайнов сохранены.
- Следующие этапы — по утверждённому порядку: GO/NO-GO CF-07. Перед ним —
  RED-тесты, после — GREEN/analyze/
  визуальная проверка и отчёт.
