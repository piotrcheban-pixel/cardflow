# CF-39 — Восстановление функции «Почему?» (source anchor)

**Дата:** 2026-12-06 · **Статус:** **fixed** · **Приоритет:** P3
**Ветка:** `main` · **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(до и после работы не менялся) · коммитов и push нет.

**Область.** Предпросмотр сгенерированных карточек (`generation_preview_screen.dart`),
сквозная передача проверенного фрагмента источника от P-пайплайна до листа
«Почему?». FSRS, `review_logs`, расписание, Study-маршруты, дизайн-система и
CF-40 не затрагивались. Схема БД и `pubspec` не менялись.

---

## 1. Корневая причина

Кнопка «Почему?» в предпросмотре показывалась только при
`card.original.sourceAnchorText != null`, а лист читал
`card.sourceAnchorText ?? ''`. Поле `GeneratedCard.sourceAnchorText` было
**представлением v3-пайплайна**: его заполнял `SourceAnchorResolver` по
`ContentModel` (Срез 9, ADR-050), а в production-путь это представление так и
не переехало.

После перехода на единственный P-путь (ADR-070/ADR-075) проверенная цитата
хранится в `sourceExcerpt`: её нормализует и сверяет с текстом своего юнита
`CardContentValidator` (SPEC A8.4), происхождение подтверждает
`SourceProvenanceStage` (цитата обязана быть из **своего** юнита). Но:

1. `GenerationPPathRunner._cardFromPayload` возвращал
   `outcome.cards.single.copyWith(unitId: unitId)` — без `sourceAnchorText`;
2. `_EditableCard.toCard()` в предпросмотре пересобирал карточку без
   `sourceAnchorText`/`sourceAnchorSection`;
3. JSON черновика (`generated_card_json.dart`) поле не пишет — по архитектуре
   это представление предпросмотра, а не свойство карточки колоды.

Итог: **ни один production-путь не заполнял `sourceAnchorText`**, поэтому
условие кнопки не выполнялось никогда. `SourceAnchorResolver` и
`ContentModel` остались кодом снятого с production v3-пайплайна; в `lib/`
нет production-вызова `SourceAnchorResolver`.

Точка потери данных — **маппинг payload → `GeneratedCard` на этапе P4**
(`_cardFromPayload`), а не промпт, не парсер и не БД. UI был лишь следствием.

---

## 2. Функциональный контракт «Почему?» (SPEC A6.4, A8.1, A8.4)

| Вопрос | Ответ по SPEC и действующей реализации |
|---|---|
| 1. Когда видно действие? | В сессии — при непустом `source_excerpt` (A6.4); в предпросмотре — при наличии проверенного фрагмента источника. CF-39 — про предпросмотр. |
| 2. Где? | Предпросмотр: строка действий карточки, иконка `format_quote` (`generation-preview-why-N`). Сессия: верхняя панель `ReviewChrome`/`ClassicStudyAppBar` (`review-why`). |
| 3. Что показывает? | Нижний лист «Почему эта карточка?» с фрагментом исходника; в предпросмотре — подпись раздела + текст фрагмента. |
| 4. Связь с исходником | Цитата должна **дословно** встречаться в материале (A8.1 правило 8; A8.4 — нормализация пробелов и обнуление неподтверждённой цитаты). Приёмка дополнительно проверяет, что цитата из своего юнита, а не из чужого. |
| 5. Что в `sourceAnchorText`? | Представление предпросмотра для проверенного фрагмента. В production заполняется из подтверждённой `source_excerpt` своего юнита; смысл поля сохранён, источник теперь реальный. |
| 6. Как определяется связь? | `unitId` присваивает приложение; цитата проверяется по тексту именно этого юнита. Раздел — реальный заголовок `Unit.headingPath` (последний), имя файла разделом не считается. |
| 7. Если фрагмента нет? | Якорь `null`, действия нет; пустой лист не открывается; в предпросмотре остаётся пометка «Без источника» (CF-20). |
| 8. После перезапуска? | Предпросмотр открывается только через P7-resume. Якорь восстанавливается детерминированно из сохранённой `source_excerpt` и текста юнита плана; в БД не дублируется. Импортированные карточки и сессии используют `cards.source_excerpt` как раньше. |

**Неопределённость SPEC и принятое решение.** В A6.4/A8.4 нет сущности
«блок `ContentModel`»: каноническая схема v13 знает только `source_excerpt` и
`source_file`, а `quote_ref` — поле снятой v3-схемы. Поэтому «фрагмент
источника» — это проверенная цитата A8.1/A8.4, а не произвольный соседний
абзац. Отчёт REDESIGN-30 (строки 239–247) фиксировал этот продуктовый выбор;
CF-39 его реализует: `sourceExcerpt` — источник истины, `sourceAnchorText` —
его представление предпросмотра (не второй источник данных).

---

## 3. Фактический pipeline до исправления

| Этап | TXT / DOCX / PDF (P-путь) | prompt-only / скан |
|---|---|---|
| Исходный материал | текст документа из парсера | текста нет (тема/вложение) |
| Выделение материала | `UnitBuilder` → `Unit.text` (свой раздел) | синтетическая квота `prompt-only` |
| Генерация | `UnitCardsGenerator` → payload с `source_excerpt` | payload без проверяемой цитаты |
| Приёмка P5 | `SourceProvenanceStage`: цитата из **своего** юнита | стадии происхождения нет |
| Маппинг P4 | `CardContentValidator` → `sourceExcerpt`; **`sourceAnchorText` не заполняется** | `sourceExcerpt = null` |
| Сохранение | `card_drafts.card_json` (без якоря — так задумано) | черновик без цитаты |
| Чтение | `loadSnapshot` → `sourceExcerpt` есть, якоря нет | якоря нет |
| Отображение | условие `sourceAnchorText != null` ложно → **кнопки нет** | кнопки нет (корректно) |

Точка потери: строка `return outcome.cards.single.copyWith(unitId: unitId)` в
`lib/api/generation/generation_p_path.dart` (до фикса). Дополнительно якорь
терялся бы в `_EditableCard.toCard()` при редактировании/импорте.

---

## 4. Исправленный pipeline

```
payload {source_excerpt, front, back}
  → SourceProvenanceStage: цитата из своего unit (P5)
  → CardContentValidator: пробелы схлопнуты, цитата дословно в unit.text,
    иначе source_excerpt = null + excerptMismatch (SPEC A8.4)
  → GenerationPPathRunner._cardFromPayload(unit: unitsById[unitId])
      → withVerifiedSourceAnchor(card, unit):
          anchor = verifiedSourceAnchorText(sourceExcerpt, unit.text)
          section = sourceAnchorSectionOf(unit)   // реальный headingPath
  → GeneratedCard.sourceAnchorText / sourceAnchorSection
  → предпросмотр: whySourceTextOf(card) != null → кнопка
      → лист показывает якорь (+ раздел)
```

**Resume после перезапуска (P7):**

```
generation_cards.card_json {source_excerpt, ...}  +  generation_plan_units.unit_text
  → decodeGeneratedCardJson (якоря нет — это представление предпросмотра)
  → _restoredCard(saved, unit: unitsById[saved.unitId])
      → withVerifiedSourceAnchor(...)  // тот же детерминированный вывод
  → предпросмотр показывает тот же фрагмент
```

Ключевые функции — `lib/domain/generation/source_anchor_text.dart`:
`verifiedSourceAnchorText`, `sourceAnchorSectionOf`, `withVerifiedSourceAnchor`.

---

## 5. Почему `sourceExcerpt` — допустимое основание `sourceAnchorText`

Доказательство соответствия полей (не «на глаз»):

1. **SPEC A8.1 правило 8:** `source_excerpt` — дословная цитата из материалов
   (1–3 предложения, 15–400 символов), которая «должна буквально встречаться в
   тексте».
2. **SPEC A8.4, локальный валидатор:** `source_excerpt` нормализуется
   (схлопывание пробелов) и проверяется на вхождение в исходный текст; при
   несовпадении **обнуляется** (карточка остаётся с пометкой `excerptMismatch`).
3. **`SourceProvenanceStage` (P5):** цитата проверяется по тексту **своего**
   `unitId`; цитата из чужого юнита отклоняется (`excerptFromOtherUnit`), чего
   нет в юните — `excerptNotInUnit`.
4. **`withVerifiedSourceAnchor`** ещё раз (защитно) проверяет дословное
   вхождение нормализованной цитаты в `unit.text`; если проверка не прошла —
   якоря нет.

Следствие: непустой `sourceExcerpt` после P-пути — проверенный дословный
фрагмент своего юнита. Поэтому он используется как якорь **минимальным
безопасным преобразованием** (нормализация пробелов, уже выполненная
валидатором), без выдуманных цитат, без полного текста документа, без имени
файла вместо фрагмента и без текста вопроса/ответа.

Данные **не дублируются в БД**: `sourceAnchorText` — вычисляемое представление
предпросмотра; сохраняется только `source_excerpt` (уже существующая колонка
`cards.source_excerpt`). При resume якорь выводится повторно.

---

## 6. Изменённые модели, мапперы и UI

**Production**

| Файл | Изменение |
|---|---|
| `lib/domain/generation/source_anchor_text.dart` (new) | Чистый домен: `verifiedSourceAnchorText`, `sourceAnchorSectionOf`, `withVerifiedSourceAnchor`. Дословность цитаты в тексте своего юнита; раздел только из реального заголовка. |
| `lib/api/generation/generation_p_path.dart` | `_cardFromPayload` принимает `Unit?` и заполняет якорь; три call-site (P4, prompt-only, resume); `_restoredCard` восстанавливает якорь из снимка P7. |
| `lib/domain/generation/generated_card.dart` | Только документация полей `sourceAnchorText`/`sourceAnchorSection` (production-смысл, представление предпросмотра). Код модели не менялся. |
| `lib/ui/generation/generation_preview_screen.dart` | `whySourceTextOf` (якорь → цитата для старых карточек), условие кнопки, текст листа, `_EditableCard.toCard` сохраняет поля. Дизайн листа не менялся. |

**Тесты**

- `test/unit/domain/generation/source_anchor_text_test.dart` (10) — дословность,
  пробелы, несовпадение, пустые значения, раздел/имя файла, две цитаты.
- `test/integration/source_anchor_pipeline_test.dart` (4) — TXT (реальная
  фикстура методички), DOCX (два фрагмента одного юнита), DOCX с двумя
  разделами, prompt-only.
- `test/integration/source_anchor_pdf_test.dart` (1) — реальный PDF через
  `PdfParser`/PDFium.
- `test/integration/source_anchor_resume_test.dart` (1) — обрыв, новый
  экземпляр раннера, resume: якорь и раздел восстановлены из снимка.
- `test/widget/generation/generation_why_source_test.dart` (7) — кнопка при
  цитате, приоритет якоря, отсутствие без источника, две карточки, длинный
  текст + прокрутка, Semantics/role=button, закрытие листа.
- `test/helpers/source_anchor_callers.dart` — фейк только HTTP-вызова модели;
  парсинг, план, приёмка, маппинг, БД — production-код.

**Аудит-артефакты**

- `tool/cf39/shots_test.dart` — golden-харнесс (только аудит, вне CI).
- `Redesign/audit/final/cf39/renders/` — 6 реальных PNG.
- `Redesign/audit/final/cf39/evidence/` — RED/GREEN/related/full/analyze/format
  логи, `git-status.txt`.

**Не менялись:** схема БД и миграции, `generated_card_json.dart`,
`pubspec.yaml`/`pubspec.lock`, FSRS, `review_logs`, расписание, очереди
обучения, маршруты Study, глобальная дизайн-система, CF-40.

---

## 7. Persistence

Изменения схемы БД **не потребовались** и не выполнялись. Якорь — не свойство
карточки колоды, а представление предпросмотра (так поле и было
спроектировано). Сохраняется проверенная цитата (`source_excerpt`) в
существующих местах:

- `card_drafts.card_json` — при принятии карточки (production);
- `cards.source_excerpt` — при импорте в колоду (для сессии «Почему?»).

После перезапуска и «Продолжить» P7 якорь восстанавливается из цитаты и текста
юнита плана (`generation_plan_units.unit_text`) — без миграции и без массового
обновления карточек. Тест `source_anchor_resume_test.dart` это подтверждает.

---

## 8. Поведение старых карточек

| Тип | Поведение |
|---|---|
| Импортированная карточка старой версии | «Почему?» в сессии работает от `cards.source_excerpt` (путь не менялся). |
| Старый черновик незавершённого прогона (JSON без якоря) | При resume `_restoredCard` восстанавливает якорь из сохранённой цитаты и текста юнита; кнопка появляется. |
| Карточка предпросмотра без якоря (legacy/синтетика) | `whySourceTextOf` берёт `sourceExcerpt` — ту же проверенную цитату; пустой лист не открывается. |
| Карточка с `sourceAnchorText` (v3-фикстуры/тесты) | Якорь приоритетнее цитаты; регрессия `generation_v3_preview_test` зелёная. |

Массового обновления карточек нет; существующие данные не теряются.

---

## 9. Карточки без источника

- **prompt-only** (только тема) и **сканы** (без текста): `sourceExcerpt` и
  `sourceAnchorText` — `null`, кнопки нет, лист не открывается. Пометка
  «Без источника» у prompt-only скрыта (CF-20), чтобы отсутствие источника не
  читалось как ошибка.
- **Цитата не подтверждена материалом:** `CardContentValidator` обнуляет
  `source_excerpt` и ставит `excerptMismatch`; якоря нет → кнопки нет.
- Тесты: `source_anchor_pipeline_test.dart` (prompt-only),
  `generation_why_source_test.dart` («без проверенного фрагмента действия
  нет»), рендер `why_absent_no_source_390x844.png`.

Ограничение: у сканов без текстового слоя достоверной текстовой привязки нет —
это честное состояние недоступности, а не имитация.

---

## 10. RED → GREEN

**RED (до изменения production-кода), сохранённые логи:**
`Redesign/audit/final/cf39/evidence/red-tests.log`, `red-widget.log`.

- TXT: `Expected: not null · Actual: <null>` —
  «sourceAnchorText не заполнен production-путём (было: null, ожидалось:
  проверенная цитата)».
- DOCX: `Expected: Set{два фрагмента} · Actual: Set[null]`.
- PDF: `Expected: not null · Actual: <null>` — «PDF-карточка без
  sourceAnchorText: „Почему?“ недоступна (SPEC A6.4)».
- Resume: `Expected: not null · Actual: <null>` — «после перезапуска
  sourceAnchorText не восстановлен».
- UI: `Found 0 widgets with key [<'generation-preview-why-0'>]` при карточке с
  проверенной цитатой (4 из 6 UI-проверок падали; prompt-only и «нет
  источника» проходили — это корректное поведение).

**GREEN:** 23/23 новых проверки — `green-tests*.log`,
`green-widget-final.log`. Первые 21 зелёные после минимальной реализации;
затем добавлены DOCX-два-раздела и Semantics (итого 23).

---

## 11. Реальные Flutter renders

`Redesign/audit/final/cf39/renders/` (харнесс — `tool/cf39/shots_test.dart`,
реальные Inter/Manrope + MaterialIcons):

| Файл | Что показывает |
|---|---|
| `why_button_390x844.png` | Кнопка «Почему?» (иконка цитаты) у карточки с якорем; пометки «Без источника» нет. |
| `why_sheet_390x844.png` | Лист «Почему эта карточка?»: «Раздел: Лабораторная работа № 5» + дословный фрагмент. |
| `why_sheet_long_320x720_150.png` | Длинный фрагмент на 320×720@150 %: текст переносится, лист прокручивается. |
| `why_sheet_long_scrolled_320x720_150.png` | Тот же лист после прокрутки — фрагмент читается до конца, не обрезан. |
| `why_two_cards_1200x800.png` | Две карточки одного документа — у каждой своя кнопка источника. |
| `why_absent_no_source_390x844.png` | Карточка без фрагмента: кнопки нет, лист не открывается. |

![Лист «Почему?»](cf39/renders/why_sheet_390x844.png)

---

## 12. Результаты тестов

| Проверка | Результат |
|---|---|
| Новые CF-39 (10 unit + 6 integration + 7 widget) | **23/23** |
| Связанные: `test/integration`, `test/widget/generation`, `test/unit/domain/generation`, `test/unit/api/generation`, карточки, `test/unit/data/{cards,generation}`, сессии/шапка | **2022 passed** (`related-tests.log`) |
| Полный `fvm flutter test --no-pub` | **4335 passed + 4 skipped, 0 failed** (8:22, `full-test.log`) |
| `fvm flutter analyze --no-pub` | **No issues found!** (`analyze-final.log`; 5,6 с) |
| `fvm dart format --set-exit-if-changed` (11 изменённых файлов) | **0 changed** (`format-check.log`) |
| Golden-харнесс (вне CI) | 5 сценариев, 6 PNG, `--update-goldens` — passed |

Полный прогон выполнялся после последней правки тестов/кода; `lib/` и `test/`
во время прогона не редактировались.

---

## 13. Ограничения и непроверенные сценарии

1. **Сканы и prompt-only** не имеют текстового фрагмента — «Почему?» для них
   недоступна по контракту. Это ограничение источника, не заглушка.
2. **Форматы PPTX/ODT/XLSX/RTF/MD** идут через тот же P-путь и ту же проверку
   цитаты, но отдельными интеграционными тестами CF-39 покрыты TXT/DOCX/PDF
   (DOCX — и многораздельный). Unit-тесты домена покрывают общее правило.
3. **Секция источника** — последний заголовок `headingPath` (одна подпись
   «Раздел: …»). Многоуровневый путь не печатается целиком — так устроен
   существующий лист; это не дефект CF-39.
4. **Клавиатурная активация** отдельным тестом не нажималась: проверены
   `tooltip`, роль `button` в Semantics и стандартный Material `IconButton`
   (Tab/Enter поддерживаются платформой). Отдельный focus-тест оставлен как
   возможное улучшение.
5. **Реальные устройства/тёмная тема/нативные клавиатуры** не рендерились;
   проверка — widget/golden-рендеры на заданных размерах.
6. **Старые v3-черновики** (если бы существовали) не писались production-путём;
   UI-фолбэк на `sourceExcerpt` рассчитан на проверенную цитату A8.4. Текущие
   production-черновики цитату проверяют.
7. **CF-40** (индекс картинки) не затрагивался; после `_replaceImage`/
   `_removeImage` карточка по-прежнему может быть не той — отдельная задача.

---

## 14. Git

- Ветка: `main`; HEAD до и после: `c00a46bfd1d04c0acf02c38fde4c18b153545098`
  (`c00a46b docs(journal): CI 9/9 success…`).
- Коммитов и push нет; `git reset/clean/stash` не выполнялись.
- Полный `git status --short` — `Redesign/audit/final/cf39/evidence/git-status.txt`
  (440 строк: накопленное дерево REDESIGN-04…30 + CF-39).
- Изменения CF-39 (production): `lib/domain/generation/source_anchor_text.dart`
  (new), `lib/api/generation/generation_p_path.dart`,
  `lib/domain/generation/generated_card.dart` (docs),
  `lib/ui/generation/generation_preview_screen.dart`.
- Тесты: `test/helpers/source_anchor_callers.dart`, `test/integration/
  source_anchor_{pipeline,pdf,resume}_test.dart`,
  `test/unit/domain/generation/source_anchor_text_test.dart`,
  `test/widget/generation/generation_why_source_test.dart`.
- Аудит: `tool/cf39/shots_test.dart`, `Redesign/audit/final/cf39/` (PNG,
  evidence), этот отчёт.
- Документация: `journal/STATE.md`, `Redesign/journal/STATE.md`,
  `Redesign/audit/final/ISSUES_REGISTER.md`,
  `Redesign/audit/final/integration/REGRESSIONS.md`.

---

**STOP GATE.** CF-39 закрыт: данные передаются от проверенного фрагмента
источника до листа «Почему?», UI работает, старые/безысточниковые карточки не
ломаются. CF-40 не начат; дизайн карточек и листа, бизнес-логика обучения,
FSRS, `review_logs` и маршруты Study не менялись. Коммит/push не выполнялись.
