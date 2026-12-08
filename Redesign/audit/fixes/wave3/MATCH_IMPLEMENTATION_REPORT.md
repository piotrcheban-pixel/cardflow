# MATCH_IMPLEMENTATION_REPORT — CF-17 (Wave 3, этап Match)

**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(коммитов нет — незакоммиченные изменения предыдущих этапов Practice / Test /
Typing / Classic сохранены; `reset`/`clean`/`checkout` с потерей изменений и
`stash` не использовались).
**Статус:** режим **Match** («Подбор пар») переведён на общий Study-каркас.
Test, Typing, Practice, Classic — без регрессий. True/False **не начинался**.
`StudyResultsView` и `PracticeSessionEngine` не переделывались.

---

## 0. Контрольная точка

```text
git rev-parse HEAD                      c00a46bfd1d04c0acf02c38fde4c18b153545098
git status --porcelain                  363 строки (60 M + untracked) — сохранено
fvm flutter test --no-pub --exclude-tags golden,live
                                        3972 passed + 1 skipped, exit 0 (06:34)
  → Test / Typing / Practice / Classic / Study — зелёные (это же полный прогон)
```

Снимки: `evidence/match-stage/{git-head.txt,git-status-before.txt,
git-diff-stat-before.txt,baseline-full-test.log}`.

---

## 1. RED-фаза (до production-кода)

### 1.1. Новый контракт

| Файл | Тестов | Что фиксирует |
|---|---|---|
| `test/widget/study/match_mode_redesign_test.dart` | 32 | через **продовый маршрут** `/decks/deck-1/match`: `ClassicStudyAppBar` + `StudyScene` вместо `ReviewSessionAppBar`, отсутствие старой пустоты, сетка 2 колонки на 360/390/430 при 100/130/150 %, 4 колонки на 800×600, 4–6 на 1280×800, плитки ≤ 170 px и «Определение» не рвётся, выбор/снятие/совпадение/несовпадение, повторный выбор найденной пары, статистика (время/пары/ходы/лучшее), завершение и «Ещё раз», прокрутка и clamp после пары и после роста окна, отмена `_mismatchTimer`/тика при завершении, выходе и `dispose`, отсутствие срабатывания после уничтожения, время идёт с первого тапа и замирает на завершении (тестовые часы) |
| `test/unit/ui/match_grid_test.dart` | 10 | `MatchGridMetrics`: колонки для 320/350/390/768/880, границы 2…6, высота 128…170 на 100/130/150 %, aspect 1,15–1,35, ширина плитки 360 × 150 %, адаптивные отступы, самое длинное слово, кегль Inter/OpenDyslexic на 150 % |

Перед RED добавлены **только строки ARB** (`matchDurationSeconds`,
`matchDurationMinutes`, `matchTimeLabel`) — чтобы падения были
assertion-level, а не ошибкой компиляции.

### 1.2. Результаты RED (зафиксированы)

```text
fvm flutter test --no-pub test/widget/study/match_mode_redesign_test.dart
13 passed / 18 failed, exit 1
```

| Ожидание | Факт (до реализации) |
|---|---|
| `ClassicStudyAppBar` + `StudyScene` | `ReviewSessionAppBar`, сцены нет |
| содержимое прижато к шапке, ключ `match-stats` | ключа/привязки нет |
| 360/390/430 — 2 колонки | на 360 — **1 колонка** (и на 150 % тоже) |
| 800×600 — колонка 768, 4 колонки, плитка ≤170 | ширина `800`, плитка выше |
| 1280×800 — колонка 880 | ширина `1280` |
| выбранная плитка — mint (`match-tile-face-*`) | маркера состояния нет |
| несовпадение — error-тинт, снятие через 450 мс | управляемого состояния нет |
| завершение — панель Study + `match-completed-time` | старая шапка остаётся, панели нет |
| `GridView.controller != null`, clamp | контроллер `null` |
| `_mismatchTimer` отменяется в `dispose` | pending Timer на teardown |
| время замирает на завершении | ключа времени нет |

Логи: `evidence/match-stage/red-match.log`,
`red-match-failures.txt`, `red-note.txt`.

---

## 2. Что реализовано

### 2.1. Созданные файлы

| Файл | Назначение |
|---|---|
| `lib/ui/study/match_grid.dart` | `MatchGridMetrics`: колонки 2…6 (2 на телефоне, 4 на 800, 5 на 1280), ширина/высота плитки 128…170, адаптивные отступы (12 / 6 / 4), `fitFontSize` — кегль, при котором самое длинное слово помещается в строку без понижения `TextScaler` |
| `test/widget/study/match_mode_redesign_test.dart` | контракт режима (32 теста) |
| `test/unit/ui/match_grid_test.dart` | контракт геометрии (10 тестов) |
| `Redesign/audit/fixes/wave3/MATCH_IMPLEMENTATION_REPORT.md` | этот отчёт |

### 2.2. Изменённые файлы

| Файл | Изменение |
|---|---|
| `lib/ui/study/match_screen.dart` | `ClassicStudyAppBar` (заголовок + выход, без счётчика/прогресса/undo); `StudyScene(scrollable: false)`; `_MatchStats` на токенах (время, пары, ходы, лучшее; `Wrap` 1–2 ряда); `GridView` с `ScrollController` и `mainAxisExtent` 128–170, 2+ колонки; плитки: тёплая поверхность, mint-выбор, error-несовпадение, `CardText`, `Semantics(selected)`; post-frame clamp после найденной пары/изменения высоты; `_mismatchTimer` и `_ticker` хранятся и отменяются в `dispose`/`_restart`/завершении/выходе; `PopScope` + подтверждение выхода; завершение — панель `SessionCompletionTheme` (Manrope-время, mint-«лучшее») + `StudyActionDock` («Ещё раз»/«Готово»), шапка скрыта; опциональный `stopwatch` — тестовый шов часов (по умолчанию системный) |
| `lib/l10n/app_ru.arb` | +`matchDurationSeconds`, +`matchDurationMinutes` (значение времени без «Время:»), +`matchTimeLabel` («Время» для итога); `_formatValue` больше не собирает кириллические литералы |
| `lib/l10n/app_localizations.dart`, `app_localizations_ru.dart` | регенерация `fvm flutter gen-l10n` |
| `tool/audit17/shots_wave3_test.dart` | состояния Match: `selected_first`, `matched_many`, `completed`, `scrolled`; `_matchPairs`; лучший результат в фейке; regex ключей плиток |
| `tool/audit17/contact_sheet.py` | Match в мастер/масштаб/десктоп-листах; новые `contact_sheet_match_states.png`, `contact_sheet_match_before_after.png` |
| `tool/audit17/manifest.py` → `screenshots/manifest.tsv` | 242 рендера (было 216) |
| `Redesign/.../README.md`, `ISSUES_REGISTER.md`, `FIX_PRIORITY_PLAN.md`, `journal/STATE.md` | статус CF-17 / Wave 3 |

**Не менялись:** `MatchGame`, `MatchBestStore`, `StudySessionController`,
`AnswerMatcher`, `study_fsrs_policy`, FSRS, `review_logs`, БД, маршруты,
`StudyScene`/`StudyActionDock`/`StudyFeedbackPanel`/`StudyFrameMetrics`
(использованы как есть), `ClassicStudyAppBar`, палитра/тема,
`AppTypography` (новых токенов нет), зависимости, Practice/Typing/Test/VF.

### 2.3. Ключи и контракты

Сохранены: `match-tile-$index`, `match-timer`, `match-progress`,
`match-moves`, `match-best`, `match-completed`, `match-restart`, `match-done`,
`match-best-result`, а также общие `review-title`, `review-close`,
`study-scene`, `study-scene-scroll`.

Добавлены: `match-stats`, `match-tile-face-$index`, `match-grid`,
`match-completed-time`. Старые ключи не заменены и не переименованы.

### 2.4. Механика и scoring

`MatchGame.select` (правила пар, перемешивание по seed, ходы, `matched`,
`mismatch`, снятие выбора), `clearMismatch`, `MatchBestStore` и запись
лучшего времени не менялись. Партия не пишет FSRS — проверено
`reviews.ratings.isEmpty`.

---

## 3. GREEN — проверки

```text
# новые контракты
fvm flutter test --no-pub test/widget/study/match_mode_redesign_test.dart \
  test/unit/ui/match_grid_test.dart                              42 passed

# старые Match/Study контракты
fvm flutter test --no-pub test/widget/study/match_and_true_false_test.dart \
  test/unit/domain/study/match_game_test.dart \
  test/widget/study/study_modes_test.dart \
  test/widget/study/study_mode_latex_test.dart                   45 passed

# Practice/Classic/Feed/Completion + Study + CardText
fvm flutter test --no-pub test/widget/study test/unit/domain/study \
  test/widget/review test/unit/review test/widget/cards/card_text_test.dart
                                                                 435 passed

# полный прогон
fvm flutter test --no-pub --exclude-tags golden,live
  4014 passed + 1 skipped, exit 0 (07:04)
  (baseline 3972 + 1; +42 новых)

# analyze / format
fvm flutter analyze --no-pub                                      No issues found!
fvm dart format --set-exit-if-changed <7 изменённых Dart-файлов>  0 changed

# audit-рендеры: ни одного исключения при съёмке
grep "SHOOT EXCEPTION" shots-match.log                            нет совпадений
```

Логи: `evidence/match-stage/{green-match-all,green-legacy-match-study,
green-study-review,full-test-final,shots-match}.log`.

### 3.1. Classic pixel-parity (повторно)

`tool/audit17/classic_parity_test.dart` прогнан заново; сравнение с
`Redesign/audit/final/screenshots/classic/`:

```text
question: 1202 changed (0.0913 %), bbox=(605,46,744,69), below appbar: 0, max delta 0
answer:   1202 changed (0.0913 %), bbox=(605,46,744,69), below appbar: 0, max delta 0
```

Ниже шапки — 0 изменённых пикселей; Match не затронул Classic/сцену.
Evidence: `evidence/classic-parity.txt`, `evidence/classic-after/*.png`.

---

## 4. Скриншоты (реальные Flutter-рендеры)

Harness `tool/audit17/shots_wave3_test.dart` (`--update-goldens --tags
golden`), DPR 2 для окон < 1000 px, DPR 1 для 1280×800, шрифты подложены
явно. Это **не** макеты. `SHOOT EXCEPTION` — 0.

| Состояние | Матрица | PNG |
|---|---|---|
| до выбора | 9 (360/390/430 × 100/130/150, 800×600, 1280×800) | `screenshots/match/initial/` |
| выбрана первая плитка | 9 | `screenshots/match/selected_first/` |
| правильная пара найдена | 4 (360×150, 390, 800, 1280) | `screenshots/match/matched/` |
| несовпавшая пара | 4 | `screenshots/match/mismatch/` |
| 3 пары + обновлённая статистика | 4 | `screenshots/match/matched_many/` |
| завершение | 9 | `screenshots/match/completed/` |
| прокрутка | 4 | `screenshots/match/scrolled/` |
| пустая колода | 4 | `screenshots/match/empty/` |

Итого **47 PNG** Match (было 21); манифест — **242** рендера.
Контактные листы: `contact_sheet_match_states.png` (12 ячеек),
`contact_sheet_match_before_after.png` (7 пар «до/после»), плюс Match в
`contact_sheet.png`, `contact_sheet_scale.png`, `contact_sheet_desktop.png`.

### 4.1. Геометрия (подтверждена тестами и PNG)

- 360/100: колонка 320, 2 колонки, плитка 156 × 128;
- 360/130: 2 колонки, плитка 156 × 144, отступ 6;
- 360/150: 2 колонки, плитка 156 × 154, отступ 4; «Определение» **целиком**
  (раньше — «Определени/е»), `TextScaler` = 1,5 не клампится;
- 390/100: колонка 350, 2 колонки; 430/100: колонка 390, 2 колонки;
- 800×600: колонка 768, 4 колонки, плитка ≈186 × 145 — все 12 плиток видны;
- 1280×800: колонка 880, 5 колонок, плитка ≈170 × 133;
- статистика: 1 ряд на 800/1280, 2–3 компактных ряда на 360 × 150 %
  (было ~200 px и 3 ряда голых плашек 15 px);
- gap «шапка → контент» = 16 px (12 px при 130–150 %), сетка сразу под
  статистикой (8 px); пустоты 330–380 px больше нет;
- после найденной пары `offset ≤ maxScrollExtent` (post-frame clamp), после
  роста окна — тоже; верхний ряд не уезжает под шапку.

### 4.2. Таймеры (подтверждено)

- `_ticker` стартует на первом тапе, отменяется на завершении, в `_restart`,
  `dispose` и подтверждённом выходе; `Stopwatch.stop()` — в тех же точках.
- `_mismatchTimer` хранится, отменяется в `dispose`/`_restart`/завершении/
  выходе; callback защищён `mounted`.
- Тестовые часы (`MatchScreen.stopwatch`) доказывают: время идёт с первого
  тапа (1,2 с), на завершении `isRunning == false`, после завершения
  значение не меняется.
- `testWidgets` без teardown-падения «A Timer is still pending» — для
  mismatch-таймера, тика при `dispose`, выходе и завершении.

---

## 5. Известные ограничения

1. **360 × 150 % и OpenDyslexic.** Inter 600 на 21 px: «Определение» = 142,9
   px и помещается в 148 px (отступ 4). OpenDyslexic шире (184,8 px), поэтому
   для плиток включается `fitFontSize`: кегль понижается до 10,5 (эффективно
   15,75 px при масштабе 1,5), а `TextScaler` остаётся 1,5 и слово не рвётся.
   Это адаптация размера, а не кламп пользовательского масштаба; в обычном
   Inter кегль 14 не меняется.
2. **Прокрутка и `GridView`.** `StudyScene(scrollable: false)` — сетка сама
   владеет прокруткой; после удаления пары clamp делается post-frame, поэтому
   в кадре удаления возможен один переходный кадр.
3. **Завершение — своя панель**, не `StudyResultsView` (по плану RS-05:
   время/лучшее, а не точность). Панель стоит в верхней привязке сцены, как
   остальные Study-состояния; ниже — тёплый canvas.
4. **Лучшее время на audit-скриншотах завершения** равно времени партии:
   audit-фейк `saveIfBetter` обновляет рекорд немедленно. Реальная запись и
   неизменность механики проверены unit/widget-тестами.
5. **Loading** остаётся `ReviewLoadingView` (прежняя геометрия) — виден
   только во время загрузки.
6. **CF-07 не исправлен** (переносы длинных русских слов с дефисом) —
   отдельный ADR/spike; Match не добавляет soft hyphen.
7. **CF-22 (Classic top-anchor) и True/False не начинались** — отдельные
   этапы/гейт.
8. Скриншот-харнесс — audit-only (golden, не CI); `flutter build windows` в
   этом этапе не запускался (финал волны).

---

## 6. Статус CF-17

| Режим | Статус | Чем подтверждён |
|---|---|---|
| **Test** | **fixed** (этап принят) | 25 тестов, Study-каркас, PNG |
| **Typing** | **fixed** (этап принят владельцем) | 44 новых теста, Study-каркас + сравнение, 57 PNG |
| **Match** | **fixed** (этот этап; ждёт визуальной приёмки) | 42 новых теста, Study-каркас + сетка/статистика/таймеры, 47 PNG, матрица |
| True/False | pending | «Неверно» рвётся на 150 %, wording «Ошибка» |

**CF-17 в целом:** **partial — 3 из 4 режимов** (Test, Typing, Match).
Не закрывать до True/False. CF-19/CF-20/CF-22/CF-07 не начинались.

### Findings аудита по Match

| ID | Было | Стало |
|---|---|---|
| MA-01 | на 360 × 150 % одна колонка, 12 плиток ≈3060 px | 2 колонки при 100/130/150 %, плитка 156 × 128–154, высота ≤170 |
| MA-02 | 3–4 плашки 15 px, на 360/150 — 3 строки ≈200 px | компактные плашки 13 px с tabular-цифрами, 1 ряд на десктопе |
| MA-03 | серые `surfaceContainerLow`/`primaryContainer` | тёплый canvas, белая плитка, mint-выбор, error-несовпадение |
| MA-04 | после пары offset сохранялся, ряд уходил под шапку | `ScrollController` + post-frame clamp к `maxScrollExtent` |
| MA-05 | `'$minutes мин $seconds с'` в виджете | ARB `matchDurationSeconds`/`matchDurationMinutes`, `matchTimeLabel` |
| MA-06 | `Timer(450)` не сохранялся/не отменялся | `_mismatchTimer` отменяется в `dispose`/`_restart`/завершении/выходе |
| MA-07 | колонка без панели, шапка осталась | тёплая сцена + панель (Manrope-время, mint-«лучшее»), `StudyActionDock`, шапка скрыта |
| MA-08 | close скрыт в пустом состоянии | close в загрузке/ошибке/игре; на пустом — «Назад», как у остальных |

---

## 7. RED → GREEN одной строкой

```text
RED   match_mode_redesign: 13 passed / 18 failed (assertion-level)
GREEN match_mode_redesign + match_grid unit: 42 passed
      legacy Match/Study: 45, Study+Review+CardText: 435,
      full: 4014 + 1 skipped, analyze 0, format 0,
      Classic parity below appbar: 0 changed pixels,
      audit: 35/35 групп, 0 SHOOT EXCEPTION, 47 PNG Match, manifest 242
```

**STOP GATE:** True/False не начинать; CF-19/CF-20/CF-22/CF-07 не начинать
без отдельной команды владельца.
