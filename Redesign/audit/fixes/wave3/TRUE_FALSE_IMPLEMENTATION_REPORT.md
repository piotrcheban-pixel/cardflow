# TRUE_FALSE_IMPLEMENTATION_REPORT — CF-17 · True/False

**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(`main`), без новых коммитов и push.
**Статус:** True/False — **fixed**; визуальная приёмка подготовлена.
CF-17 после этапа — **fixed 4/4** (Test, Typing, Match, True/False).
**Отчёт по предыдущему этапу:** `MATCH_IMPLEMENTATION_REPORT.md`.
**План:** `WAVE3_IMPLEMENTATION_PLAN.md` §6.4; аудит: `STUDY_MODES_AUDIT.md`
§8 (VF-01…VF-08).

---

## 1. Контрольная точка

- Baseline после Match подтверждён полным прогоном:
  **4014 passed + 1 skipped**, exit 0
  (`evidence/true-false-baseline-test.log`).
- `git status`/`diff` проверены до начала; незакоммиченные изменения
  Practice/Test/Typing/Match и предыдущих редизайнов сохранены.
- Не использовались `reset`, `clean`, `checkout` с потерей изменений и
  `stash`; коммиты не создавались.
- На момент старта True/False production-код не был изменён; существовали
  только незакоммиченные изменения предыдущих этапов.

---

## 2. RED → GREEN

### RED

Новый контракт: `test/widget/study/true_false_mode_redesign_test.dart`,
34 теста. Первый RED — **5 passed / 29 failed**
(`evidence/true-false-red.log`); после уточнения двух helper-ов (проверка
`Semantics.selected` через semantics tree и ширины `CardText` внутри панели)
контракт воспроизведён на старом экране: **7 passed / 27 failed**, exit 1
(`evidence/true-false-red-final.log`). Падения — assertion-level, по
ожидаемым контрактам:

- нет `ClassicStudyAppBar`/`StudyScene` — старая шапка `ReviewSessionAppBar`,
  `StudyWorkspace` и центрирование;
- вопрос начинается существенно ниже шапки — прежняя пустота;
- нет счётчика позиции в шапке (`1 / 6`), остаётся старый `StudyProgressBar`;
- кнопки всегда в `Row`; на 360 × 130/150 % подпись «Неверно» ломается;
- выбранная кнопка исчезает после ответа — нет состояния выбора/результата;
- нет `StudyFeedbackPanel`, нет `liveRegion`;
- `trueFalseWrong` = «Ошибка», а не «Неверно»;
- нет новых ключей поверхностей кнопок (`tf-true-face`/`tf-false-face`);
- кнопки не сохраняют выбранное состояние и visually не различают
  neutral/correct/wrong.

RED-лог также содержит 5 прошедших тестов: сохранённые scoring/mode,
due-карточка → практика, завершение и пустое состояние — это защита
существующей механики до изменений.

### GREEN

- Новый True/False-контракт — **34/34 passed**
  (`evidence/true-false-green.log`).
- Существующие True/False/Study-тесты —
  **44/44 passed** (`evidence/true-false-existing-study.log`):
  `match_and_true_false_test`, `study_mode_latex_test`,
  `study_results_score_test`, `study_modes_test`.
- Полный прогон — см. §5.

---

## 3. Что изменено

### 3.1. Экран

`lib/ui/study/true_false_screen.dart`:

- `ClassicStudyAppBar` с заголовком, позицией `N / M`, сегментами,
  undo/why/close; на итогах/пустом состоянии шапка скрыта, тело в
  `SafeArea`.
- `StudyScene` с тёплым canvas, верхней привязкой и нижним доком
  (`StudyActionDock`), «Далее» — в доке.
- `StudyQuestionCard(studyFrame: true)` с `CardContentView` и
  `AppTypography.studyTaskQuestion`; прежние ключи вопроса сохранены.
- Утверждение — отдельная панель на `ClassicStudyTheme.canvas` с divider и
  `AppRadii.input`, `CardText` (LaTeX/cloze), ключ `tf-statement`.
- Кнопки «Верно/Неверно» — собственный `_TrueFalseChoice`:
  - `Semantics(button, selected, label)` + `ExcludeSemantics`;
  - измерение реальной доступной ширины (`LayoutBuilder` + `TextPainter`)
    и системный масштаб: при ≥ 130 % или нехватке ширины — `Column`
    (full width), иначе `Row` (равные `Expanded`);
  - иконка слева, подпись одной строкой, высота ≥ 56, без ellipsis;
  - neutral — поверхность + цветная иконка; correct — зелёная заливка;
    wrong — красная; выбранная/верная — рамка 2 px и `selected` в семантике;
  - после ответа кнопки остаются видимыми и disabled, поэтому выбранный
    ответ и правильный вариант читаются вместе с обратной связью.
- Обратная связь — `StudyFeedbackPanel(tone, title, child)`;
  `liveRegion`; заголовок «Верно!»/«Неверно»; пояснение —
  `CardText` с `tf-explanation`; ключ `tf-feedback` сохранён на заголовке.
- Свайп сохранён (только до ответа), подсказка скрывается после ответа.
- Повторная отправка запрещена (`_userSaysTrue` guard + disabled controls);
  scoring/mode/FSRS/практика/undo/завершение не изменены.

### 3.2. Локализация

`lib/l10n/app_ru.arb`: `trueFalseWrong` «Ошибка» → **«Неверно»**.
`fvm flutter gen-l10n` обновил `app_localizations.dart` и
`app_localizations_ru.dart`. Внутренняя логика и остальные `tf-*`-ключи не
менялись.

### 3.3. Тесты

- Новый `test/widget/study/true_false_mode_redesign_test.dart` — 34 теста:
  Study-каркас/шапка, отсутствие пустоты, row/column, нейтральное/выбранное/
  правильное/неправильное состояние, «Неверно», liveRegion, повторная
  отправка, следующий вопрос, завершение, scoring/FSRS/практика, undo и
  матрица 11 размеров/масштабов.
- `test/widget/study/match_and_true_false_test.dart` — точечно:
  D20 теперь проверяет счётчик в общей шапке (`1 / 6` + семантика
  «Карточка 1 из 6»), вердикт «Неверно» ищется внутри панели (кнопки после
  ответа остаются видимыми). Проверки не ослаблены.

### 3.4. Аудит-инструменты

- `tool/audit17/shots_wave3_test.dart` — новые состояния True/False:
  `question`, `selected_correct`, `selected_wrong`, `feedback_correct`,
  `feedback_wrong`, `next_question`, `completion`; правильность ответа
  вычисляется тем же seed-ом, что и production-экран.
- `tool/audit17/contact_sheet.py` — листы True/False и обновлённые общие
  листы; `tool/audit17/manifest.py` — манифест.

---

## 4. Файлы этапа

**Production:**

- `lib/ui/study/true_false_screen.dart`
- `lib/l10n/app_ru.arb`
- `lib/l10n/app_localizations.dart` (сгенерировано)
- `lib/l10n/app_localizations_ru.dart` (сгенерировано)

**Тесты:**

- `test/widget/study/true_false_mode_redesign_test.dart` (новый)
- `test/widget/study/match_and_true_false_test.dart` (точечные правки)

**Аудит/документы:**

- `tool/audit17/shots_wave3_test.dart`
- `tool/audit17/contact_sheet.py`
- `Redesign/audit/fixes/wave3/screenshots/true_false/**`
- `Redesign/audit/fixes/wave3/screenshots/manifest.tsv`
- `Redesign/audit/fixes/wave3/evidence/true_false-manifest.tsv`
- `Redesign/audit/fixes/wave3/evidence/true_false-matrix.tsv`
- `Redesign/audit/fixes/wave3/evidence/true-false-*` (логи/парити)
- `Redesign/audit/fixes/wave3/contact_sheet_true_false_*.png`
- этот отчёт, `WAVE3_IMPLEMENTATION_PLAN.md`, `README.md`, `journal/STATE.md`

`pubspec.yaml`, глобальная тема, `PracticeSessionEngine`, FSRS, Test/Typing/
Match (кроме аддитивных общих компонентов предыдущих этапов) не менялись.

---

## 5. Проверки

| Проверка | Результат |
|---|---|
| Новые True/False-тесты | **34/34 passed** |
| Существующие True/False/Study | **44/44 passed** |
| Полный `fvm flutter test --no-pub --exclude-tags golden,live` | **4048 passed + 1 skipped**, exit 0 (`evidence/true-false-full-test.log`) |
| Baseline после Match | 4014 passed + 1 skipped |
| `fvm flutter analyze --no-pub` | **No issues found!** (`evidence/true-false-analyze.txt`) |
| Формат изменённых Dart-файлов | `dart format --set-exit-if-changed` — 0 changed (`evidence/true-false-format-check.txt`) |
| Classic pixel-parity | ниже шапки **0** изменённых пикселей; общий diff 1202 px только в зоне шапки CF-02; SHA-256 рендеров совпал с этапом Match (`evidence/true-false-classic-parity.txt`) |
| Скриншот-прогон | 40/40 audit-групп, True/False — 63 новых PNG без `SHOOT EXCEPTION` (`evidence/true-false-shots.log`) |

Разница полного прогона с baseline: **+34** — ровно новые True/False-тесты;
регрессий нет.

---

## 6. Визуальная проверка

Реальные Flutter-рендеры (golden-аудит, не макеты):

- `Redesign/audit/fixes/wave3/screenshots/true_false/question/` — исходный
  вопрос и нейтральные кнопки (9 размеров/масштабов);
- `.../selected_correct/` — выбранный правильный ответ + панель;
- `.../selected_wrong/` — выбранный неправильный + зелёный правильный;
- `.../feedback_correct/` — правильный ответ, панель в видимой зоне;
- `.../feedback_wrong/` — «Неверно» + правильный ответ, панель в видимой зоне;
- `.../next_question/` — переход `2 / 6`, пустая обратная связь;
- `.../completion/` — итог и CTA;
- `.../empty/` — пустое состояние.

Матрица: 360 × 800 при 100/130/150 %, 390 × 844 при 100/130/150 %,
430 × 932 при 100/130/150 %, 800 × 600, 1280 × 800. Проверено:
`overflow = 0`, обе кнопки hit-testable, док не перекрывает сцену,
обратная связь доступна прокруткой и не уходит под док. Машиночитаемая
матрица — `evidence/true_false-matrix.tsv`.

Контактные листы:

- `contact_sheet_true_false_states.png` — состояния и адаптив;
- `contact_sheet_true_false_scale.png` — 100/130/150 %;
- `contact_sheet_true_false_before_after.png` — до/после (включая
  исходную пустоту, «Ошибку» и разрыв «Неверно» на 150 %);
- общие `contact_sheet.png`, `contact_sheet_scale.png`,
  `contact_sheet_desktop.png` обновлены.

Манифест: `screenshots/manifest.tsv` (305 рендеров), фильтр
`evidence/true_false-manifest.tsv` (85 True/False PNG, включая прежние
before-состояния `selection`/`feedback`).

---

## 7. Известные ограничения

1. **`StudyResultsView` не переделывался** (отдельный этап, RS-01/RS-02).
   Поэтому заголовок итогов у True/False по-прежнему общий
   «Тест завершён»; счёт, точность, ошибки и CTA корректны. Это
   presentation-долг общего экрана, а не логики режима.
2. Пустое состояние использует общий `ReviewEmptyView`; его редизайн
   относится к общему Study-этапу, не к CF-17.
3. В режиме нет отдельных клавиатурных сокращений (их не было в исходном
   True/False); сохранены кнопки, Tab/Enter-активация платформы и свайп.
4. Проверка dyslexia mode визуально не выделена отдельным PNG-набором;
   шрифты подкладываются в widget-тесты (`loadTestFonts`), системный
   `TextScaler` не клампится, Manrope/Inter и OpenDyslexic не менялись.
5. Golden-аудит не входит в CI (тег `golden`); визуальная приёмка — по
   PNG/контактным листам.

---

## 8. Статус CF-17

| Режим | Статус |
|---|---|
| Test | fixed (принят) |
| Typing | fixed (принят) |
| Match | fixed (принят) |
| True/False | **fixed**, визуальная приёмка подготовлена |

**CF-17 — fixed 4/4.** Следующий шаг по плану — CF-19/CF-20, затем CF-22 и
GO/NO-GO CF-07. `StudyResultsView` — отдельный этап, без отдельной команды
не начинать.
