# TEST_IMPLEMENTATION_REPORT — CF-17 (Wave 3, этап Test)

**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(коммитов нет — все незакоммиченные изменения Practice/предыдущих волн сохранены).
**Статус:** режим **Test** переведён на общий Study-каркас. Typing, Match и
True/False **не трогались** (их старый каркас оставлен до своих этапов).
Practice и Classic — без регрессий; Classic parity — байт-в-байт.

---

## 1. RED-фаза (до реализации)

### 1.1. Новые тесты

| Файл | Тестов | Что проверяет |
|---|---|---|
| `test/widget/study/test_mode_redesign_test.dart` | 25 | поведение Test через продовый маршрут: шапка `ClassicStudyAppBar`, отсутствие `ReviewSessionAppBar`/`StudyProgressBar`/`StudyFooterAction`, верхняя привязка вопроса (зазор ≤ 40 px вместо 330–380), одна колонка, обратная связь без дублей, повторная отправка, переход/завершение/scoring, матрица 360/390/430 × 100/130/150 + 800×600 + 1280×800, отсутствие FSRS-чипа, «Определение N» одной строкой на 360×150 |
| `test/widget/study/study_frame_test.dart` | 10 | `StudyFrameMetrics` (ширина/пороги/отступы), `StudyScene`: canvas, top-anchor, ширина 350/768/880, прокрутка, `scrollable:false`, слот дока не перекрывает сцену, 150 % |
| `test/widget/study/study_action_dock_test.dart` | 6 | 1–2 действия, высота ≥ 52, ряд при 430/100, колонка при 390/100 и 360/150, равенство высот, док не перекрывает сцену |
| `test/widget/study/study_feedback_panel_test.dart` | 5 | 3 тона и токены `AppColors.feedback*`, иконки, `liveRegion`, рост по высоте без обрезки на 360/150 |
| `test/helpers/test_fonts.dart` | — | загрузка реальных Inter/Manrope для проверки переносов (иначе тестовый шрифт даёт ложные обрывы) |

### 1.2. Результаты RED (зафиксированы)

```text
test_mode_redesign_test.dart:  5 passed, 20 failed   (assertion/finder-level)
  - ClassicStudyAppBar: найдено 0, ожидался 1
  - счётчик «2 / 4» отсутствует
  - текст «FSRS» найден в шапке 800×600
  - StudyQuestionCard.width = 900 вместо 880 на 1280
  - вариант ответа имеет maxLines = 3 (обрезается)
  - отсутствует ключ study-scene / test-feedback / study-action-dock

study_frame_test.dart, study_action_dock_test.dart,
study_feedback_panel_test.dart: expected compile RED
  - нет файлов lib/ui/review/study_frame/*
  - StudyScene/StudyFrameMetrics/StudyActionDock/StudyFeedbackPanel не найдены
```

Логи: `evidence/test-stage/red-test-mode.log`, `red-components.log`.

**Вывод RED:** Test использует чужой визуальный каркас, вопрос вертикально
центрирован (пустота ≈ 200–380 px), обратная связь дублируется в строках
вариантов, в шапке 800+ живёт технический чип FSRS, обычный вариант
«Определение N» обрезается на 150 %.

---

## 2. Что реализовано

### 2.1. Новые файлы

| Файл | Назначение |
|---|---|
| `lib/ui/review/study_frame/study_frame_metrics.dart` | единая геометрия: ширина колонки Classic (350 на телефоне, 768 на 800, 880 на 1280+), верхняя привязка 16/12, высота действия 52, пороги 130 %/420 px, отступы панели обратной связи |
| `lib/ui/review/study_frame/study_scene.dart` | тёплый canvas, SafeArea, верхняя привязка, прокрутка при нехватке, слот дока (сцена и док не перекрываются) |
| `lib/ui/review/study_frame/study_action_dock.dart` | 1–2 действия, прижаты внизу; при 130 %/ширине < 420 — колонка; равные высоты в ряду |
| `lib/ui/review/study_frame/study_feedback_panel.dart` | `correct/wrong/almost`, существующие `AppColors.feedback*`, `Semantics(liveRegion)` |

### 2.2. Изменённые файлы

| Файл | Изменение |
|---|---|
| `lib/ui/study/multiple_choice_screen.dart` | `ClassicStudyAppBar` (позиция/сегменты/undo/why/close, без FSRS-чипа); `StudyScene` + `StudyQuestionCard(studyFrame: true)`; одна `StudyFeedbackPanel` вместо баннера и подписей в строках; `StudyActionDock` с единственным «Далее»; ключи `study-option-*`, `study-option-tap-*`, `test-next`, `test-feedback`, `test-feedback-result`, `test-choose-one`, `mc-question-*` сохранены; механика/клавиши/FSRS/undo/итоги не менялись |
| `lib/ui/study/study_session_chrome.dart` | аддитивный `StudyQuestionCard.studyFrame` (default `false`): тёплая поверхность Classic, радиус 20, метка 13/18, Manrope-вопрос; Typing/VF при `false` остаются прежними |
| `lib/ui/theme/app_typography.dart` | новые токены `studyTaskQuestion` (Manrope 700 27/37), `studyTaskBody` (Inter 400 17/26); существующие токены не менялись |

**Не менялись:** `StudySessionController`, `StudyMode`, `DistractorGenerator`,
FSRS, `review_logs`, БД, маршруты, `StudyResultsView` (этап 7), ARB (Q5 для
VF — на этапе True/False), Practice и Classic.

---

## 3. GREEN — проверки

```text
# новые контракты
fvm flutter test --no-pub test/widget/study/{test_mode_redesign,
  study_frame,study_action_dock,study_feedback_panel}_test.dart
  46 passed

# все Study-тесты (включая Typing/VF/Match/итоги — без изменений)
fvm flutter test --no-pub test/widget/study
  92 passed

# Practice + Classic регрессия (подмножество)
fvm flutter test --no-pub test/widget/review/practice_redesign_test.dart \
  test/widget/review/practice_session_screen_test.dart \
  test/widget/review/classic_study_app_bar_test.dart \
  test/widget/review/classic_study_redesign_test.dart \
  test/widget/review/review_session_screen_test.dart
  70 passed

# весь review-слой (Practice/Classic/Feed/Completion)
fvm flutter test --no-pub test/widget/review test/unit/review
  209 passed

# полный прогон
fvm flutter test --no-pub --exclude-tags golden,live
  3928 passed + 1 skipped, exit 0 (06:18)
  (baseline Practice: 3882 + 1; +46 новых)

# analyze / format
fvm flutter analyze --no-pub                        No issues found!
fvm dart format --set-exit-if-changed <13 файлов>   0 changed

# Classic parity (Q2): те же рендеры, SHA-256 до/после
tool/audit17/classic_parity_test.dart                2 passed
classic_390x844_question.png                         1C3BC318…7A97C2 — без изменений
classic_390x844_answer.png                           9CE5B6E5…72E71 — без изменений
```

Логи: `evidence/test-stage/*.log`, `classic-{before,after}-hashes.txt`.

---

## 4. Скриншоты (реальные Flutter-рендеры)

Harness: `tool/audit17/shots_wave3_test.dart` (`--update-goldens --tags golden`,
DPR 2 для телефонов/800×600, DPR 1 для 1280×800, шрифты Inter/Manrope/
MaterialIcons/KaTeX подложены).

| Состояние | Матрица | PNG |
|---|---|---|
| вопрос | 360/390/430 × 100/130/150, 800×600, 1280×800 | `screenshots/test/question/` (9) |
| выбран неверный + обратная связь | основная (9) | `screenshots/test/feedback_wrong/` (9) |
| выбран верный + обратная связь | основная (9) | `screenshots/test/feedback_correct/` (9) |
| переход к следующему вопросу (2 / 8) | основная (9) | `screenshots/test/next_question/` (9) |
| итоги (шапка скрыта) | основная (9) | `screenshots/test/results/` (9) |
| пустая очередь | 360×150, 390×100, 800×600, 1280×800 | `screenshots/test/empty/` (4) |

Контактные листы: `contact_sheet.png` (16 ключевых состояний 390),
`contact_sheet_scale.png` (100/130/150 %), `contact_sheet_desktop.png`
(800×600 / 1280×800), **`contact_sheet_test_before_after.png`** — Test
«до/после» (вопрос, неверный ответ, 360/150, 800×600, итоги).
Манифест: `screenshots/manifest.tsv` (185 рендеров, пересобран
`tool/audit17/manifest.py`).

**Геометрия (проверено тестами и PNG):**
- зазор «низ шапки → верх карточки вопроса» = 16 px (12 px при 130–150 %)
  вместо пустоты 330–380 px;
- колонка = ширина сцены Classic: 350 на 390, 320 на 360, 768 на 800×600,
  880 на 1280×800;
- док забирает высоту из колонки: `viewport.bottom ≤ dock.top` во всех
  11 случаях матрицы; панель результата приводится прокруткой в видимую зону
  над доком (проверено `ensureVisible` + геометрией);
- на 360×150 % все четыре варианта «Определение N» — в одну строку, без
  `ellipsis`/`maxLines` (реальные Inter/Manrope, не тестовый шрифт).

---

## 5. Известные ограничения

1. **CF-07 не исправлен:** длинные русские слова (не «Определение N») на
   130–150 % по-прежнему могут рваться по символам; переносы — отдельный
   ADR/spike.
2. **`StudyResultsView` не переделан** — сознательно вне этапа (план, этап 7);
   шапка на итогах уже скрыта, но панель/типографика итогов прежние.
3. **Q5 для VF:** `trueFalseWrong` («Ошибка») меняется на «Неверно» на этапе
   True/False; Test уже использует «Неверно».
4. **Loading** Test остаётся `ReviewLoadingView` (старая геометрия) — разрыв
   виден только во время загрузки.
5. **800×600 после ответа:** панель результата ниже сгиба; прокручивается и
   не перекрывается доком, автоматического скролла к фидбеку нет (скриншот
   harness показывает её после прокрутки).
6. `StudyScene`/`StudyActionDock`/`StudyFeedbackPanel` сейчас использует
   только Test; Typing/VF продолжают жить на `StudyWorkspace`/
   `StudyProgressBar`/`StudyFooterAction` (не удалены).
7. `StudyQuestionCard.studyFrame` — opt-in; Typing/VF визуально не изменены
   (регрессионно проверено их тестами).
8. Сборка `build windows` в этом этапе не запускалась (финал волны).

---

## 6. Статус CF-17

| Режим | Статус | Чем подтверждён |
|---|---|---|
| **Test** | **fixed** (этап принят) | 25 новых тестов, Study-каркас, 49 PNG, матрица |
| Typing | pending | старый каркас, diff в одну строку, кнопки ломаются на 150 % |
| Match | pending | 1 колонка на 360/150, scroll clamp, timer cancel, completion |
| True/False | pending | «Неверно» рвётся на 150 %, wording «Ошибка» |

**CF-17 в целом:** partial — 1 из 4 режимов. Не закрывать до Typing/Match/VF.

---

## 7. Что осталось для следующих режимов

Общие компоненты готовы и покрыты тестами; на этапах режимов нужно:
- **Typing:** `StudyScene` + `StudyActionDock` («Проверить»/«Показать ответ»,
  затем «Далее»/«Я был прав»), `StudyFeedbackPanel(almost/correct/wrong)` +
  две подписанные строки «Ваш ответ»/«Правильный ответ», `readOnly` вместо
  `enabled: false`, клавиатура/`viewInsets`.
- **True/False:** `StudyScene`, кнопки в ряд/колонку по порогу 130 %/420,
  `StudyFeedbackPanel(tone, title: «Неверно», child: explanation)`, ARB
  `trueFalseWrong` → «Неверно», свайп сохранить.
- **Match:** `StudyScene(scrollable: false)`, ≥ 2 колонок на 360/150,
  компактные stats, `ScrollController` + clamp, отмена `_mismatchTimer`,
  локализованное время, completion-панель.
- **StudyResultsView (этап 7):** canvas/Manrope/панель ≤ 560, число 44–48,
  `AppActionBar` и контракты CF-01/CF-18 без изменений.

**STOP GATE:** Typing не начинать без отдельной команды владельца.
