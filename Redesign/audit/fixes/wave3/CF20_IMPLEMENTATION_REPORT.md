# CF20_IMPLEMENTATION_REPORT — CF-20 · предпросмотр без нулевых блоков

**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(`main`), без новых коммитов и push.
**Статус:** CF-20 — **fixed**; presentation-only, пайплайн генерации не
менялся. Визуальная приёмка подготовлена (реальные Flutter-рендеры «до/после»).
**План:** `WAVE3_IMPLEMENTATION_PLAN.md` §8 / §11 (этап 9), Q8;
регистр: `ISSUES_REGISTER.md` (CF-20). Предыдущий этап — CF-19
(`CF19_IMPLEMENTATION_REPORT.md`).

---

## 1. Контрольная точка

- После CF-19: HEAD тот же, полный прогон **4074 passed + 1 skipped**,
  analyze 0, Classic parity 0 изменённых пикселей.
- Снимок «до»: `evidence/cf19-cf20/before/cf20/**` (20 PNG) — на каждой
  карточке «Без источника», «Изображения вопроса (0) / Нет изображений
  вопроса», «Изображения ответа (0) / Нет изображений ответа».
- `reset`/`clean`/`checkout` с потерей изменений/`stash` не использовались,
  коммиты не создавались.

---

## 2. RED → GREEN

### RED

Новый контракт: `test/widget/generation/generation_preview_zero_blocks_test.dart`
— 8 тестов. На старом коде: **5 failed / 3 passed**
(`evidence/cf19-cf20/red-cf19-cf20.log`; вместе с CF-19 — 20 failed / 6
passed). Падения — assertion-level:

- у prompt-only карточки найден `generation-mark-no-source` (Found 1, ожидалось
  0);
- найдены `generation-preview-question-images-0` и `-answer-images-0`
  (секции с «(0)» и «Нет изображений…»);
- нет компактных действий `generation-preview-question-add-0` /
  `-answer-add-0`, поэтому «добавление из пустого блока» не работает.

3 зелёных до изменений — защита: карточка с источником + картинками
показывает оба, ошибка загрузки изображения (`card-image-error`) не
маскируется, реальная пометка `imageNotFound` не скрывается.

### GREEN

- Новый контракт — **8/8 passed** (`evidence/cf19-cf20/green-cf20.log`).
- Старые generation/preview-тесты — **136/136 passed**
  (`green-cf20-old-generation.log`, `test/widget/generation` целиком).
- Полный прогон — см. §5.

---

## 3. Что изменено

### 3.1. `lib/ui/generation/generation_preview_screen.dart`

- `_PreviewSide`: если `images.isEmpty` — **не рисуются** ни заголовок
  «… (0)», ни строка «Нет изображений…»; вместо них компактная текстовая
  кнопка `generation-preview-question-add-*` / `-answer-add-*` (высота 44,
  без горизонтальных полей, чтобы две подписи укладывались в одну строку).
  Секция с изображениями сохранила ключ `generation-preview-$prefix-images-$cardIndex`
  и заголовок с числом; действия «Удалить/Заменить» и `CardImageView`
  (включая состояние ошибки `card-image-error` + повтор) не менялись.
- `_PreviewCardTile`: если пусты **обе** стороны — одна строка из двух
  действий (`Wrap`, при нехватке ширины переносится); если пуста одна —
  действие у соответствующей стороны; если обе стороны с картинками —
  прежний вид без лишних действий. Появился параметр `showNoSourceMark`.
- `previewMarks(l10n, card, {showNoSource = true})`: «Без источника»
  показывается только при `showNoSource`. Экран передаёт
  `showNoSourceMark: _hasMaterials`, где
  `_hasMaterials = request.documents.isNotEmpty || request.images.isNotEmpty ||
  request.documentImages.isNotEmpty`. Это ровно Q8: у prompt-only прогона
  источника нет по построению, и пометка читалась как ошибка; при наличии
  материалов пометка остаётся честной (модель не дала цитату).
- Новый приватный `_AddImageButton` — одна реализация компактного действия.

### 3.2. Что НЕ менялось

Модель карточки (`GeneratedCard`), `_EditableCard.toCard`, импорт
(`importGeneratedCards`), выбор карточек, удаление/замена изображений,
`GenerationRunner`/P-путь, обработка источников (`sourceAnchorText`,
`quoteRef`), сохранение изображений, `CardImageView`, ARB-строки для текстов
(использованы существующие `cardFormAddQuestionImage`/`...AnswerImage`),
сообщения об ошибках генерации/импорта и предупреждения о стадии изображений.

### 3.3. Тесты

`test/widget/generation/generation_preview_zero_blocks_test.dart` (новый, 8):
1. prompt-only карточка: нет «Без источника», нет секций «(0)»/«Нет
   изображений…», есть компактные действия, карточка компактнее (зазор
   «пометки → поля» ≤ 60 px);
2. источник без изображений: кнопка «Почему?» на месте, «Без источника» нет,
   пустых секций нет;
3. изображения есть: заголовок «(1)», картинка, «Удалить/Заменить», нет
   пустой секции стороны с картинкой, у пустой стороны — действие;
4. источник + изображения: показаны оба;
5. смешанный предпросмотр: у каждой карточки своё (реальный прогон с
   материалами → «Без источника» честно видна там, где цитаты нет);
6. ошибка загрузки изображения: `card-image-error` + повтор, а не «нет
   изображений»;
7. реальная пометка `imageNotFound` и строка предупреждения сохранены;
8. добавление изображения из пустого блока работает end-to-end
   (`FakeDocumentGateway` → секция, число, удаление/замена).

---

## 4. Файлы этапа

**Production:** `lib/ui/generation/generation_preview_screen.dart`.

**Тесты:** `test/widget/generation/generation_preview_zero_blocks_test.dart`
(новый).

**Аудит/документы:** `tool/audit17/shots_cf19_cf20_test.dart` (CF-20-сцены),
`tool/audit17/contact_sheet.py`,
`Redesign/audit/fixes/wave3/screenshots/cf20/**` (20 PNG),
`Redesign/audit/fixes/wave3/evidence/cf19-cf20/**`,
`contact_sheet_cf20_states.png`, `contact_sheet_cf20_before_after.png`,
этот отчёт, `ISSUES_REGISTER.md`, `FIX_PRIORITY_PLAN.md`, `README.md`,
`WAVE3_IMPLEMENTATION_PLAN.md`, `journal/STATE.md`.

ARB/gen-l10n в этом этапе не менялись (использованы существующие строки).

---

## 5. Проверки

| Проверка | Результат |
|---|---|
| Новые CF-20-тесты | **8/8 passed** |
| Старые generation/preview | **136/136 passed** |
| Разные типы карточек | prompt-only, источник, изображения, источник+изображения, смешанный — зелёные; ошибка загрузки и пометки не скрыты |
| Полный `fvm flutter test --no-pub --exclude-tags golden,live` | **4074 passed + 1 skipped**, exit 0 (`evidence/cf19-cf20/full-test.log`) |
| `fvm flutter analyze --no-pub` | **No issues found!** (`evidence/cf19-cf20/analyze.txt`) |
| Формат изменённых Dart-файлов | `dart format --set-exit-if-changed` — 0 changed (`evidence/cf19-cf20/format-check.txt`) |
| Classic pixel-parity | SHA-256 рендеров совпал → **0** изменённых пикселей (`evidence/cf19-cf20/classic-parity.txt`) |
| Регрессии Practice/Test/Typing/Match/True/False | **404/404 passed** (`evidence/cf19-cf20/regressions-practice-study.log`) |
| Скриншоты | 20 PNG «после» + 20 «до», контактные листы; новых `SHOOT EXCEPTION` нет |

---

## 6. Визуальная проверка (реальные Flutter-рендеры)

Ключевой замер (390×844, реальные Inter/Manrope, dpr 2): prompt-only карточка
**321 → 283 px** (−38 px, −11,8 %); вторая карточка поднялась с 543 до 505 px,
то есть в видимой зоне оказывается больше содержимого следующей карточки.
На 360×800 при 150 % до исправления вторая карточка начиналась ниже панели
импорта, после — видна её шапка.

- `screenshots/cf20/prompt_only/` (390/360×100/150 %/800) — ни «Без
  источника», ни «(0)», ни «Нет изображений…»; одна строка «Добавить к
  вопросу · Добавить к ответу».
- `screenshots/cf20/with_source/` — цитата/«Почему?» на месте, пустых секций
  нет.
- `screenshots/cf20/with_images/` — заголовок «Изображения вопроса (1)»,
  «Изображение 1 / Удалить / Заменить», у пустой стороны — компактное
  действие.
- `screenshots/cf20/mixed/` — карточка без цитаты (при наличии материалов)
  честно помечена «Без источника», остальные — по своим данным.
- `screenshots/cf20/image_error/` — красное «Не удалось показать
  изображение» + повтор, а не «нет изображений».
- «До»: `evidence/cf19-cf20/before/cf20/**`.
- Контактные листы: `contact_sheet_cf20_states.png`,
  `contact_sheet_cf20_before_after.png` (4 пары «до/после»).

---

## 7. Известные ограничения

1. **Компактность**: снятие двух пустых блоков освободило ~38 px на
   карточку. Плановая оценка «≥ 80 px» относилась к варианту без
   компенсирующего действия; строка «Добавить к вопросу/ответу» занимает
   44 px (цель ≥ 44 обязательна), поэтому фактический выигрыш ~38 px.
   Требование CF-20 («не показывать пустые секции; показывать действия
   добавления») выполнено полностью.
2. **Предсуществующее переполнение**: `SHOOT EXCEPTION
   [cf20/image_error/360x800_150]: RenderFlex overflowed by 20 px (bottom)` —
   встречается и в прогоне «до» (тот же лог), то есть прежний дефект
   состояния ошибки `CardImageView` в слоте 140 px при 150 %, не внесён
   CF-20. `CardImageView` общий для Classic/Feed/Practice — правка расширила
   бы scope; зафиксировано ограничением.
3. Действие «добавить к ответу» у карточки, где нет ни одной картинки,
   показывается второй строкой того же компактного ряда; на 130–150 %
   ряд переносится (как и остальные горизонтальные блоки).
4. `showNoSourceMark` передаётся с экрана; отдельного флага «прогон без
   материалов» в модели нет — вычисляется из `GenerationRunRequest`
   (`documents`/`images`/`documentImages`), поэтому переиспользуемо для
   всех путей (prompt-only, сканы, документы).
5. Golden-аудит не входит в CI (тег `golden`); приёмка — по PNG/контактным
   листам.

---

## 8. Статус

**CF-20 — fixed.** Пустые технические блоки предпросмотра убраны, реальные
источник/изображения/количество и настоящие ошибки сохранены; импорт,
выбор и действия («удалить/заменить/добавить») работают; пайплайн генерации
и данные не менялись. STOP GATE по CF-19 + CF-20 выполнен; CF-22/CF-07/
StudyResultsView без отдельной команды не начинались.
