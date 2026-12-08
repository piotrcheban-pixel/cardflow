# TYPING_IMPLEMENTATION_REPORT — CF-17 (Wave 3, этап Typing)

**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(коммитов нет — все незакоммиченные изменения Practice/Study предыдущих волн
сохранены; `reset`/`clean`/`stash` не использовались).
**Статус:** режим **Typing** («Ввод ответа») переведён на общий Study-каркас.
Match и True/False **не трогались**. Practice и Classic — без регрессий.
Итоги (`StudyResultsView`) — этап 7, не переделывались.

---

## 0. Контрольная точка (baseline до работы)

```text
git rev-parse HEAD                      c00a46bfd1d04c0acf02c38fde4c18b153545098
git status --porcelain                  54 M + untracked предыдущих этапов (сохранены)
fvm flutter test --no-pub --exclude-tags golden,live
                                        3928 passed + 1 skipped, exit 0 (05:37)
  → Test / Practice / Classic / Study — зелёные (это же полный прогон)
```

Логи: `evidence/typing-stage/baseline-full-test.log`, `baseline-note.txt`,
`git-head.txt`, `git-status-before.txt`.

---

## 1. RED-фаза (до production-кода)

### 1.1. Новые тесты

| Файл | Тестов | Что фиксирует |
|---|---|---|
| `test/widget/study/typing_mode_redesign_test.dart` | 39 | поведение Typing через продовый маршрут: `ClassicStudyAppBar`/`StudyScene` вместо `ReviewSessionAppBar`+`StudyProgressBar`+`StudyWorkspace`, отсутствие пустоты 330–380 px, поле сразу под вопросом с подписью «Ваш ответ», док с «Проверить»/«Показать ответ», одна панель результата, две подписанные строки «Ваш ответ»/«Правильный ответ», `readOnly` вместо `enabled: false`, запрет повторной отправки, exact/almost/wrong → Good/Hard/Again, «Показать ответ» = сдался, «Я был прав» (undo+Good), пустой ввод/пробелы, Enter и фокус, длинные ответы и спецсимволы, undo, завершение, due→тренировка, матрица 360/390/430 × 100/130/150 + 800×600 + 1280×800, `viewInsets` клавиатуры |
| `test/widget/study/typing_answer_comparison_test.dart` | 5 | компонент `TypingAnswerComparison`: diff только у пользователя (лишнее зачёркнуто), правильный ответ через `CardText` (LaTeX, без сырого `$`), сдача → «Ответ не введён», 360 × 150 % — подписи одной строкой, блок растёт |

Перед запуском RED добавлены **только строки** ARB (`typingYourAnswer`,
`typingAnswerNotGiven`) — чтобы красная фаза падала по утверждениям, а не по
компиляции.

### 1.2. Результаты RED (зафиксированы)

```text
fvm flutter test --no-pub \
  test/widget/study/typing_mode_redesign_test.dart \
  test/widget/study/typing_answer_comparison_test.dart
  6 passed, 35 failed (exit 1)
```

`typing_mode_redesign_test.dart`: **6 passed / 33 failed** — падения
assertion-level (фрагменты вывода):

| Ожидание | Факт (до реализации) |
|---|---|
| `ClassicStudyAppBar` — 1 | `Found 0 widgets with type "ClassicStudyAppBar"` |
| подпись поля «Ваш ответ» | `Expected: 'Ваш ответ'; Actual: 'Введите ответ'` |
| счётчик шапки `1 / 5` | `Found 0 widgets with text "1 / 5"` |
| `StudyFeedbackPanel` после проверки | `Found 0 widgets with type "StudyFeedbackPanel"` |
| ключ `typing-your-answer` | `Found 0 widgets with key [<'typing-your-answer'>]` |
| `typing-check` внутри дока | `Found 0 widgets with key [<'typing-check'>] descending from ...` |
| поле после проверки `readOnly` | `Expected: true; Actual: <false>` |
| колонка 800×600 = 768 | `Actual: <760.0>` (старый `max(720, …)`) |
| колонка 1280×800 = 880 | `Actual: <921.5999999999999>` |

Прошли (и это важнее падений — анти-регрессия сохранности): «пустой ввод и
пробелы не отправляются», «фокус до/после», «завершение», «scoring
exact/almost/wrong», «due → тренировка», «пустая очередь».

`typing_answer_comparison_test.dart`: **compile RED** — `lib/ui/study/
typing_answer_comparison.dart` ещё не существует (принятый формат RED для
нового компонента, как на этапе Test).

Логи: `evidence/typing-stage/red-typing.log`, `red-typing-json.jsonl`,
`red-typing-failures.txt`.

**Вывод RED:** Typing жил на чужом каркасе (центрирование → пустота ≈ 380 px,
старая шапка, прогресс-полоса в теле, inline-кнопки), сравнение было одной
строкой `определневерниео`, поле после проверки красилось в цвет подсказки,
на 150 % кнопки разной высоты.

---

## 2. Что реализовано

### 2.1. Созданные файлы

| Файл | Назначение |
|---|---|
| `lib/ui/study/typing_answer_comparison.dart` | `TypingAnswerComparison` — две подписанные строки «Ваш ответ» / «Правильный ответ»; `AnswerDiffView` перенесён сюда (публичный класс и его API сохранены, оба потребителя обновлены) |
| `test/widget/study/typing_mode_redesign_test.dart` | контракт режима (39 тестов) |
| `test/widget/study/typing_answer_comparison_test.dart` | контракт компонента (5 тестов) |

### 2.2. Изменённые файлы

| Файл | Изменение |
|---|---|
| `lib/ui/study/typing_screen.dart` | `ClassicStudyAppBar` (позиция/сегменты/undo/why/close, без FSRS-чипа) вместо `ReviewSessionAppBar`+`StudyProgressBar`; `StudyScene` + `StudyQuestionCard(studyFrame: true)` вместо `StudyWorkspace`; поле ввода с подписью «Ваш ответ» и `readOnly` после проверки; `StudyFeedbackPanel` (`correct/almost/wrong`) + `TypingAnswerComparison`; `StudyActionDock` (до проверки «Проверить»/«Показать ответ», после — «Далее»/«Я был прав»); `Focus` экрана + Enter после проверки; `viewInsets` за счёт `StudyScene`/`SafeArea` дока. **Механика не менялась:** `matchCardAnswer`, оценки (exact→Good, almost→Hard, wrong→Again), `_gaveUp`, `_iWasRight`, undo, FSRS/тренировка по due, haptics, выход, итоги |
| `lib/l10n/app_ru.arb` | +`typingYourAnswer` («Ваш ответ»), +`typingAnswerNotGiven` («Ответ не введён»); −`typingRightAnswer` (подпись и значение теперь отдельные строки, подпись — общий `studyCorrectAnswerLabel`, как в «Тесте») |
| `lib/l10n/app_localizations.dart`, `app_localizations_ru.dart` | регенерация `fvm flutter gen-l10n` (те же значения, что в ARB) |
| `test/widget/study/study_modes_test.dart` | две проверки правильного ответа переведены на подпись + значение (структура изменилась, поведение — нет; сравнение стало строже) |
| `test/widget/cards/card_text_test.dart` | импорт `AnswerDiffView` из нового файла (класс и три его теста не менялись) |
| `tool/audit17/shots_wave3_test.dart` | 7 состояний Typing (`field`, `typed`, `check`, `wrong`, `comparison`, `gave_up`, `next_question`) + `empty`; `wrong` — полная матрица |
| `tool/audit17/contact_sheet.py` | галерея состояний Typing и лист «до/после»; Typing-ячейки в мастер/масштаб/десктоп-листах |
| `Redesign/.../screenshots/**`, `manifest.tsv` | новые реальные рендеры и пересобранный манифест |

**Не менялись:** `StudySessionController`, `StudyMode`, `AnswerMatcher`
(`answer_matcher.dart`), `AnswerTypes`, FSRS, `review_logs`, БД, маршруты,
`StudyResultsView`, `PracticeSessionEngine`, `StudyScene`/
`StudyActionDock`/`StudyFeedbackPanel`/`StudyFrameMetrics` (использованы как
есть), палитра/тема, `AppTypography` (новых токенов нет), зависимости.

### 2.3. Ключи и контракты

Сохранены: `typing-question-<id>`, `typing-question-face`, `typing-input`,
`typing-check`, `typing-show-answer`, `typing-feedback`, `typing-diff`,
`typing-expected`, `typing-i-was-right`, `typing-next`, а также общие
`study-scene`, `study-scene-scroll`, `study-action-dock`, `review-title`,
`review-counter`, `review-close`, `review-undo`, `review-why`,
`study-results-done`, `study-repeat-mistakes`.

Добавлены (новые, не заменяют старые): `typing-your-answer`,
`typing-your-answer-label`, `typing-expected-label`,
`typing-feedback-panel`.

---

## 3. GREEN — проверки

```text
# новые контракты
fvm flutter test --no-pub test/widget/study/typing_mode_redesign_test.dart \
  test/widget/study/typing_answer_comparison_test.dart        44 passed

# Typing/Study целиком (было 92)
fvm flutter test --no-pub test/widget/study                 136 passed

# guard единого inline-рендера (AnswerDiffView + LaTeX)
fvm flutter test --no-pub test/widget/cards/card_text_test.dart  12 passed

# Practice + Classic + Feed + Completion (было 209 до этапа)
fvm flutter test --no-pub test/widget/review test/unit/review  209 passed

# полный прогон
fvm flutter test --no-pub --exclude-tags golden,live
  3972 passed + 1 skipped, exit 0 (06:14)
  (baseline 3928 + 1; +44 новых)

# analyze / format
fvm flutter analyze --no-pub                          No issues found!
fvm dart format --set-exit-if-changed <9 файлов>      0 changed

# audit-рендеры: ни одного исключения при съёмке
grep "SHOOT EXCEPTION" shots-typing.log               нет совпадений
```

Логи: `evidence/typing-stage/{green-study,green-review,full-test,analyze,
format-check,shots-typing}.log`.

---

## 4. Скриншоты (реальные Flutter-рендеры)

Harness: `tool/audit17/shots_wave3_test.dart` (`--update-goldens --tags
golden`), DPR 2 для окон < 1000 px, DPR 1 для 1280 × 800, шрифты
Inter/Manrope/MaterialIcons/KaTeX подложены явно. Это **не** макеты.

| Состояние | Матрица | PNG |
|---|---|---|
| вопрос + пустое поле «Ваш ответ» | основная (9) | `screenshots/typing/field/` |
| ответ введён (до проверки) | основная (9) | `screenshots/typing/typed/` |
| проверка правильного ответа | основная (9) | `screenshots/typing/check/` |
| проверка неправильного + сравнение | основная (9) | `screenshots/typing/wrong/` |
| «Почти!» + «Ваш ответ»/«Правильный ответ» | 360×150, 390×100, 800×600, 1280×800 | `screenshots/typing/comparison/` |
| «Показать ответ» = сдался | те же 4 | `screenshots/typing/gave_up/` |
| переход к следующему вопросу (2 / 6) | основная (9) | `screenshots/typing/next_question/` |
| пустая очередь | те же 4 | `screenshots/typing/empty/` |

Итого **57 PNG** Typing (было 26); манифест — 216 рендеров
(`screenshots/manifest.tsv`).

Контактные листы (все — реальные рендеры):

- `contact_sheet_typing_states.png` — 12 состояний/размеров Typing;
- `contact_sheet_typing_before_after.png` — «до/после» по 5 парам;
- `contact_sheet.png` (мастер, 21 ячейка), `contact_sheet_scale.png`
  (100/130/150 %), `contact_sheet_desktop.png` (800×600 / 1280×800),
  `contact_sheet_test_before_after.png` (Test, без изменений),
  `contact_sheet_typography.png`, `contact_sheet_hyphen_probe.png`.

**Геометрия (проверено тестами и PNG):**
- зазор «низ шапки → верх карточки вопроса» = 16 px (12 px при 130–150 %)
  вместо пустоты 330–380 px;
- поле ввода начинается через 16 px под карточкой вопроса; колонка = ширина
  сцены Classic: 320 на 360, 350 на 390, 768 на 800×600, 880 на 1280×800;
- док забирает высоту из колонки: `viewport.bottom ≤ dock.top` во всех
  11 случаях матрицы; поле и панель результата приводятся прокруткой в видимую
  зону над доком (`ensureVisible` + геометрия);
- на 360 × 150 % подписи «Ваш ответ»/«Правильный ответ» — по одной строке,
  действия дока в колонке, ничего не уходит под док;
- «до/после» на одном и том же содержимом: `определневерниео` → две строки.

---

## 5. Известные ограничения

1. **Повтор «Ваш ответ».** В состоянии «проверено» текст остаётся в поле
   (`readOnly` — исходный контракт) и повторяется строкой сравнения в панели.
   Причина: подсветка diff требует rich-text строки, которую `TextField` не
   рисует. Вариант «скрыть поле после проверки» отклонён — он ломает исходный
   контракт `readOnly`.
2. **Недостающие символы не помечены** в «Правильном ответе»: план допускал
   маркер `‸`/подчёркивание, но строка правильного ответа обязана показывать
   авторский ответ (регистр + `CardText`/LaTeX), поэтому она не собирается из
   нормализованного diff. Ориентир — сама строка ответа.
3. **Порядок дока.** В колонке (ширина < 420 px или кегль ≥ 130 %) главное
   действие стоит выше дополнительного — это контракт общего
   `StudyActionDock` (зафиксирован `study_action_dock_test`). Для Typing это
   значит «Далее» над «Я был прав» (раньше — наоборот, inline). Семантика и
   ключи сохранены.
4. **Автофокус — только при открытии экрана** (как было): после «Далее»/undo
   поле не фокусируется само, пользователь тапает поле. Enter/клавиатура
   работают.
5. **`StudyResultsView` не переделан** — этап 7 плана; шапка на итогах уже
   скрыта, панель/типографика итогов прежние.
6. **Loading** остаётся `ReviewLoadingView` (старая геометрия) — видно только
   во время загрузки.
7. **800×600 / 1280×800:** сравнение идёт одной широкой колонкой (как «Тест»),
   двухколоночной раскладки нет.
8. **CF-07 не исправлен** (переносы длинных русских слов) — отдельный ADR/spike.
9. Скриншот-харнесс — audit-only (golden, не CI); `flutter build windows` в
   этом этапе не запускался (финал волны).

---

## 6. Статус CF-17

| Режим | Статус | Чем подтверждён |
|---|---|---|
| **Test** | **fixed** (этап принят) | 25 тестов, Study-каркас, PNG |
| **Typing** | **fixed** (этот этап; ждёт приёмки владельца) | 44 новых теста, Study-каркас + сравнение, 57 PNG, матрица |
| Match | pending | 1 колонка на 360/150, scroll clamp, timer cancel, completion |
| True/False | pending | «Неверно» рвётся на 150 %, wording «Ошибка» |

**CF-17 в целом:** partial — 2 из 4 режимов. Не закрывать до Match/VF.

### Findings аудита по Typing

| ID | Было | Стало |
|---|---|---|
| TY-01 | пустота ≈ 380 px сверху, «панель в панели» | `StudyScene`, вопрос-панель (16/12 px от шапки), действия в доке |
| TY-02 | diff `определневерниео` в одну строку | две подписанные строки; diff — только на строке пользователя |
| TY-03 | поле после проверки в цвете placeholder | `readOnly` + обычный цвет текста, без подсказки, без курсора и фокуса |
| TY-04 | кнопки в `Row`, на 150 % разные высоты | `StudyActionDock`: колонка при 130 %/< 420 px, высота 52, подписи не рвутся |
| TY-05 | «Верно/Почти/Неверно» без «Ваш ответ» | `StudyFeedbackPanel` (3 тона, иконка, liveRegion) + «Ваш ответ»/«Правильный ответ» |
| TY-06 | «Я был прав»/«Далее» inline | док: secondary «Я был прав», primary «Далее»; семантика и ключи |
| TY-07 | LaTeX/клавиатура | `typing-expected` через `CardText`, autofocus + `onSubmitted` + Enter после проверки, `viewInsets` покрыт тестом |
| TY-08 | пусто/итоги на общем каркасе | пусто — `ReviewEmptyView`, итоги — `StudyResultsView`, шапка на итогах скрыта |

---

## 7. RED → GREEN одной строкой

```text
RED   typing_mode_redesign: 6 passed / 33 failed (assertion-level)
      typing_answer_comparison: compile RED (класса нет)
GREEN typing_mode_redesign + typing_answer_comparison: 44 passed
      Study 136, review 209, card_text 12, полный прогон 3972 + 1 skipped,
      analyze 0, format 0, audit-рендеры без исключений
```

**STOP GATE:** Match не начинать без отдельной команды владельца.
