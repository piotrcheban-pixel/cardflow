# GH-03 · Exact Question-Answer Extraction — независимый аудит

**Объект:** TEZO (Flutter/Dart, FVM, `flutter 3.47.9`), production-путь генерации — P-путь (ADR-070/ADR-075).
**Метод:** только чтение кода; сборки, тесты, git-команды не запускались. Каждое утверждение — ссылка `file:line`.
**Легенда:** ✅ проверено по коду · ⚠️ гипотеза (поведение зависит от формата/модели, помечено явно).

---

## 1. Вердикт

Система **не поддерживает** намерение «извлечь уже существующие вопросы и соответствующие им ответы дословно». Поддерживается ровно одно намерение: «сгенерируй карточки из материала». Поэтому жалоба владельца воспроизводима по коду тремя независимыми механизмами:

1. **Роутер пожеланий не имеет оси «что делать»** — только «из каких юнитов брать». Пожелание про формат/дословность по правилу 1 промпта роутера классифицируется как `status="all"` (ограничения нет) → в генерацию уходит **весь документ** (`intent_router_prompt.dart:36-38`, `generation_p_path.dart:1246-1252`).
2. **Промпт `gen-ru-v13` прямо запрещает дословную формулировку вопроса** для разделов контрольных вопросов и требует «самостоятельный вопрос, понятный без контекста методички»; запрет закреплён тестом (`system_prompt.dart:574-576`, `test/unit/api/generation/prompt_test.dart:497-510`).
3. **Материал запроса — только текст одного юнита** (`unit_cards_generator.dart:170-184`): если вопросы и ответы попали в разные юниты (DOCX/ODT со стилями заголовков, `document_structure.dart:355-366`), модель физически не видит ответы; структурного сопоставления «вопрос № N → ответ № N» в приложении нет вообще (нет ни вида юнита `answers` в `unit.dart:21-42`, ни распознавания заголовков «Ответы» в `unit_builder.dart:145-187`).

Дополнительные усилители того же исхода: число карточек берётся из заказа/числа юнитов и массы, а не из числа пар (`generation_p_path.dart:304-309`, `quota_planner.dart:183-207`); приёмка подтверждает только `source_excerpt`, но не дословность `front`/`back` (`provenance_stage.dart:49-75`); принятые карточки перемешиваются (`card_order.dart:16-24`, `generation_p_path.dart:494-497`), а контентный валидатор переписывает LaTeX в `front`/`back` (`card_content_validator.dart:188-193`).

**Вывод:** минимальная и полноценная починка — новый **детерминированный режим Extraction**, который включается до LLM-роутера, извлекает пары «номер вопроса → номер ответа» из текста документа, строит карточки дословно, а LLM оставляет только сопоставление (индексы) и/или диагностику. Промпт `gen-ru-v13` при этом менять не обязательно.

---

## 2. Трассировка сценария владельца («вопросы в начале, ответы в конце, дословно»)

| Шаг | Файл:строка | Что происходит |
|---|---|---|
| 1. Пожелание уходит в LLM-роутер | `generation_p_path.dart:1198-1229` | Роутер получает пожелание и **оглавление** юнитов (не текст). |
| 2. Роутер выбирает юниты | `intent_router_prompt.dart:36-45` | «Извлеки … дословно» не названо ни работой, ни разделом, ни темой → правило 1 = `status="all"`. |
| 3. `all` = весь документ | `generation_p_path.dart:1246-1252` | В план идут все юниты; ограничения нет. |
| 4. Количество карточек | `generation_p_path.dart:304-309` | `requestedCards` из поля/пожелания, иначе `max(1, число юнитов)` — **не число вопросов**. |
| 5. Квоты по массе | `quota_planner.dart:183-207`, `unit.dart:230-243` | Блок вопросов (масса `max(1, chars/1000)`) и блок ответов (обычная `theory`) получают по 1–2 карточки. |
| 6. Материал запроса | `unit_cards_generator.dart:170-184` | На каждый юнит — **свой** запрос; `<materials>` = только текст этого юнита (`selected_units.dart:42-66`). Вопросы и ответы не встречаются в одном промпте. |
| 7. Пожелание в промпте | `cards_part_generator.dart:109-120` | Пожелание идёт как `<wishes>` — мягкий текст; системные правила `gen-ru-v13` сильнее. |
| 8. Модель формулирует заново | `system_prompt.dart:574-576` | Правило 12: «не копируй формулировку вопроса дословно; front — самостоятельный вопрос». |
| 9. Приёмка | `generation_p_path.dart:403-407` | `SchemaCardStage` → `StructuralCardStage` → `AnswerInFrontStage` → `SourceProvenanceStage` → критик. Дословность `front`/`back` не проверяется. |
| 10. Порядок | `generation_p_path.dart:494-497` | Принятые карточки перемешиваются (`shuffleCards`). |

**Что именно «уходит модели» для начала и конца документа (по коду):**

```
<materials>
Файл: <имя>                 ← selected_units.dart:48-52
## [unit:…] <заголовок>      ← selected_units.dart:56-63
<текст ОДНОГО юнита>
</materials>
<images>…</images>
<outline>…</outline>        ← selected_units.dart:69-80 (только выбранные юниты)
<wishes>…дословно…</wishes> ← cards_part_generator.dart:109-120
<task><part>…<focus>…<cards>N</cards><coverage>…</coverage></task>
```

Структурного анализа «вопросы → ответы», сопоставления по номерам, сохранения формулировок и парного provenance в этом конвейере нет ни на одном шаге.

---

## 3. Проверенные факты (evidence)

| ID | Severity | Утверждение | Evidence (`file:line`) | Влияние |
|---|---|---|---|---|
| GH03-01 | **blocker** | У намерения нет поддержки на уровне роутера: всего три статуса — выбор юнитов, а не режим работы. Пожелание про «дословно/извлеки» трактуется как «ограничения нет». | `lib/api/prompts/intent_router_prompt.dart:36-38`, `:78-87`; `lib/api/generation/http_intent_resolver.dart:304-321`; `lib/api/generation/generation_p_path.dart:1246-1252` | Приложение генерирует карточки по всему документу вместо извлечения; пользователь получает «другие вопросы». |
| GH03-02 | **blocker** | Production-промпт `gen-ru-v13` **запрещает** дословную формулировку вопроса для контрольных вопросов и требует самостоятельный front; запрет закреплён тестом. | `lib/api/prompts/system_prompt.dart:574-576`; `lib/api/prompts/system_prompt.dart:26`; `lib/api/generation/card_generation_service.dart:53-54`; `test/unit/api/generation/prompt_test.dart:497-510` | Даже если модель увидит и вопрос, и ответ, она обязана переписать вопрос — прямое противоречие просьбе «дословно». |
| GH03-03 | **blocker** | Материал запроса — текст ровно одного юнита; парный блок «ответы» в отдельном юните в промпт не попадает. Заголовок «Ответы» не распознаётся ни как раздел-граница, ни как вид юнита. | `lib/api/generation/unit_cards_generator.dart:170-184`; `lib/domain/generation/plan/selected_units.dart:42-66`; `lib/domain/generation/plan/unit_builder.dart:42-48`, `:145-187`; `lib/domain/generation/plan/unit.dart:21-42`; `lib/domain/text/document_structure.dart:355-366` | Для DOCX/ODT (стили заголовков → отдельные `ParsedSection`) модель видит вопросы **без** ответов: ответ приходится выдумывать. Для PDF/TXT ответы часто попадают в тот же юнит, но п. GH03-02 всё равно переписывает вопрос. |
| GH03-04 | **major** | Число карточек не выводится из числа пар: заказ берётся из поля/пожелания/числа юнитов, квоты — по массе. Просьба «извлеки все вопросы» превращается в «сделай ≈ число юнитов карточек». | `lib/api/generation/generation_p_path.dart:304-309`; `lib/domain/generation/generation_card_limit.dart:29-58`; `lib/domain/generation/plan/quota_planner.dart:183-207`; `lib/domain/generation/plan/unit.dart:230-243` | Даже при «правильном» поведении модели будет извлечена лишь малая часть вопросов. |
| GH03-05 | **major** | Приёмка подтверждает только цитату `source_excerpt` в своём юните; дословность `front`/`back` и обоснованность `back` материалом не проверяются. | `lib/domain/generation/acceptance/provenance_stage.dart:49-75` (`:63-65` — найдено в своём юните → accepted); `lib/api/generation/card_content_validator.dart:225-237` (`excerptMismatch` — только пометка) | Сгенерированный (выдуманный) ответ проходит приёмку, если цитата взята из вопроса. |
| GH03-06 | **major** | Контентный валидатор меняет текст карточки: `\(…\)` → `$…$`, восстановление `\frac`, поэтому байт-точного «дословно» в текущем пути нет. | `lib/api/generation/card_content_validator.dart:186-193`; `lib/api/generation/latex_escape_repair.dart:267-281`; `lib/api/generation/generation_p_path.dart:1353-1372` | Формулы в извлечённых вопросах/ответах будут выглядеть иначе, чем в методичке. |
| GH03-07 | **major** | Порядок карточек теряется: все принятые карточки перемешиваются перед предпросмотром. | `lib/domain/generation/card_order.dart:16-24`; `lib/api/generation/generation_p_path.dart:494-497` | «Извлеки вопросы из начала» не даёт порядка методички; сверять с документом неудобно. |
| GH03-08 | minor | Жёсткие лимиты A8.4 (`front` ≤ 500, `back` ≤ 2000) отбрасывают карточку в `StructuralCardStage` — длинный дословный вопрос/ответ будет потерян. | `lib/api/generation/card_content_validator.dart:86-90`, `:196-199`; `lib/api/generation/acceptance/card_validator_stages.dart:59-68` | Часть вопросов/ответов из реальных методичек (задачи, длинные определения) выпадет. |
| GH03-09 | minor | `AnswerInFrontStage` отклоняет карточку при ≥60 % ключевых термов ответа во вопросе — для дословных пар с совпадающей терминологией это ложные отказы. | `lib/domain/generation/answer_in_front.dart:27`, `:50-58`; `lib/api/generation/acceptance/card_validator_stages.dart:85-90` | Дословная пара «Что такое X?» → «X — это …» может быть выброшена. |
| GH03-10 | minor | Правила «служебных» вопросов отбрасывают часть законных контрольных вопросов методички («Какова цель работы?», «Сколько разделов…»), если включается гейт/критик. В P-пути trivia срабатывает только как подтверждение `drop` критика. | `lib/domain/generation/card_trivia.dart:122-130`, `:166-176` (`:173` — «какова цель (данной\|этой) работы»); `lib/domain/generation/acceptance/critic_stage.dart:541-546`; `lib/api/generation/validation/card_validator_gate.dart:59` | В режиме извлечения фильтр не должен молча удалять вопросы, которые пользователь явно просил перенести. |
| GH03-11 | info | Схема A8.4 не умеет выражать «извлечено дословно» и парную provenance: есть только `source_excerpt`, `source_file`, `section_id`; вид карточки — `basic`/`basic_reversed`/`cloze`/`occlusion`. | `lib/api/generation/card_json_schema.dart:44-117`; `lib/domain/generation/generated_card.dart:90-119` | Режим Extraction не может отличить себя от генерации ни в черновике, ни в отчёте без аддитивного поля. |
| GH03-12 | info | Документация устарела: `docs/generation-pipeline.md` описывает прежний путь и ссылается на отсутствующие файлы. | `docs/generation-pipeline.md:23-33`, `:66`, `:80`; файлов `lib/domain/generation/prompt_only_planner.dart` и `lib/api/generation/generation_pipeline.dart` нет (glob), текущее описание — `lib/api/generation/generation_p_path.dart:1-36` | Нельзя опираться на документ как на спецификацию режима; нужен новый раздел по Extraction. |
| GH03-13 | info | Противоречие контракта: промпт разрешает `source_excerpt: null`, приёмка P5 отклоняет карточку без цитаты жёстким кодом. | `lib/api/prompts/system_prompt.dart:102`; `lib/domain/generation/acceptance/provenance_stage.dart:52-57`; `lib/domain/generation/card_reason_code.dart:142-153` | При extraction-карточках `source_excerpt` обязана заполняться приложением, иначе они будут отклонены. |

---

## 4. Где именно текущий пайплайн заменяет формулировки

| Точка | Механизм | Evidence |
|---|---|---|
| **Промпт `gen-ru-v13`, Правило 12** | Прямой запрет копировать формулировку вопроса; требование «самостоятельный вопрос» → пересказ. | `lib/api/prompts/system_prompt.dart:574-576` |
| **Промпт `gen-ru-v13`, Правило 10** | `<cards>` — цель: модель обязана «добрать» N разных фактов, «две карточки об одном факте — повтор» → переработка вместо переноса. | `lib/api/prompts/system_prompt.dart:559-568` |
| **Роутер `intent-router-v1`** | Извлечение неотличимо от «стиля/формата» → `status=all` → весь документ. | `lib/api/prompts/intent_router_prompt.dart:36-38` |
| **Разбиение на юниты** | Вопросы и ответы — разные запросы; вида `answers` нет, «Ответы» не режет раздел. | `unit_builder.dart:145-187`, `unit.dart:21-42`, `unit_cards_generator.dart:170-184` |
| **Схема A8.4** | Нет полей дословности/парности; `section_id` заполняет приложение, `source_unit_id` не читается из payload. | `card_json_schema.dart:44-117`; `pipeline.dart:12-27` |
| **Приёмка** | Проверяется цитата, а не равенство `front`/`back` тексту источника; порядок теряется шафлом. | `provenance_stage.dart:63-65`; `card_order.dart:16-24` |

---

## 5. Design gaps (чего не хватает архитектурно)

1. **Нет оси «режим работы»** в намерении: `IntentResolutionStatus` = `resolved/all/ambiguous` только про выбор юнитов (`intent_resolver.dart:20-29`). Извлечение и генерация неразличимы.
2. **Нет структурной модели «контрольные вопросы → ответы»**: нет вида `UnitKind.answers`, нет сегментации нумерованных пунктов, нет сопоставления по номеру/порядку.
3. **Нет сквозного инварианта дословности**: `front`/`back` нигде не сверяются с текстом источника; `source_excerpt` — единственная проверяемая строка, и она может быть вопросом при выдуманном ответе.
4. **Нет парного provenance**: карточка привязана к одному юниту (`AcceptanceCard.sourceUnitId`, `pipeline.dart:22-27`), а у пары два источника (вопрос и ответ).
5. **Количество карточек не выводится из материала-списка**: `requestedCardCount` + квоты по массе против «одна карточка на существующий вопрос».
6. **Нет режима «не перемешивать»**: `shuffleCards` безусловен в обоих прогонах (`generation_p_path.dart:494`, `:649`).
7. **Нет аддитивного признака «извлечено»** в `GenerationReport`/`GenerationRunResult` — UI не может показать пользователю, что произошло.
8. **Нет честного отказа**: при нераспознанном/невыполнимом извлечении система молча уходит в генерацию (сейчас это буквально единственное поведение).

---

## 6. Предлагаемый режим Extraction (минимальный, совместимый с P-путём)

### 6.1 Контракт режима

- **Включается детерминированно** по пожеланию, **до** LLM-роутера: «извлеки/выпиши/достань/перенеси/скопируй» **или** «дословно/как есть/без изменений», **и** слова «вопрос(ы)» **и** «ответ(ы)».
- **Текст карточек берётся только из документа**: приложение режет блоки вопросов и ответов на пункты и строит `front`/`back` как подстроки источника (схлопнуты только пробелы/переносы).
- **LLM не пишет текст** — максимум возвращает индексы сопоставления (и только когда нумерация не сходится).
- **Дословность проверяется детерминированно** до принятия: `normalizeText(front)` ⊆ текст своего юнита, `normalizeText(back)` ⊆ текст блока ответов.
- **Порядок документа сохраняется**, шафл не применяется.
- **Честный отказ**: если пар не нашлось — `GenerationErrorCode.extractionNotFound` + ARB-сообщение, а не генерация «других» карточек.
- **Совместимость с P-путём**: тот же `GenerationRunResult`/`GenerationReport`/`card_drafts`/предпросмотр/импорт; никаких изменений схемы БД.

### 6.2 Новые файлы (домен, чистые, без Flutter)

| Файл | Содержимое |
|---|---|
| `lib/domain/generation/extraction/extraction_intent.dart` | `ExtractionIntent? detectExtractionIntent(String? wishes)` — регулярное правило из 6.1; `null` при сомнении. |
| `lib/domain/generation/extraction/qa_extractor.dart` | `QaExtraction extractQaPairs(ParsedDocument, {required List<Unit> units})`; типы `QaBlockRole{questions,answers}`, `QaItem{number,text,charStart,charEnd,page,sectionTitle}`, `QaPair{question,answer}`, `QaExtraction{pairs,unpairedQuestions,unpairedAnswers,questionsBlock,answersBlock}`. |
| `lib/domain/generation/extraction/extraction_cards.dart` | `ExtractionCardsResult buildExtractionCards({required QaExtraction, required Map<String,Unit> unitsById, int? limit})` → `List<GeneratedCard>` + отброшенные с причинами. |
| `lib/domain/generation/extraction/extraction_verbatim_stage.dart` | `ExtractionVerbatimStage implements CardAcceptanceStage` — проверка 6.1 и парной provenance. |

**Правила извлечения (минимальные и явные):**

- Блоки ищутся по `ParsedSection.title`/`headingPath`/строкам: `вопрос|задани|контрольные вопросы|вопросы к работе|самопроверк` → `questions`; `ответ` → `answers`. Границы работы (`Лабораторная работа № N`) — учитываются через `headingPath`, чтобы не склеить вопросы работы 5 с ответами работы 3.
- Пункт: `^\s*(?:вопрос|ответ)?\s*№?\s*(\d{1,3})\s*[.):\-–—]\s*(.+)$`; продолжение — строки до следующего пункта; склейка через пробел; `charStart/charEnd` сохраняются.
- Сопоставление: по уникальному номеру; если нумерации нет — **только** при равенстве количества пунктов и отсутствии признаков сдвига; иначе пункт остаётся несопоставленным (ответ никогда не выдумывается).
- Карточка: `cardType = basic`, `front = question.text`, `back = answer.text`, `sourceExcerpt = question.text`, `sourceFile = fileName`, `unitId` = юнит, в чей диапазон `[charStart,charEnd)` попадает вопрос; якорь «Почему?» — `withVerifiedSourceAnchor(card, questionUnit)` (`source_anchor_text.dart:64-74`).
- Лимиты A8.4: текст **не режется**; при превышении ставится пометка `frontTooLong`/`backTooLong` (политика «дословность важнее лимита», видно в предпросмотре).

### 6.3 LLM только для сопоставления (опционально, один запрос)

- Порт `QaMatcher` (домен) + `HttpQaMatcher` (api) + промпт `qa-match-v1` (`lib/api/prompts/qa_match_prompt.dart`).
- Вход: пронумерованные списки **номеров и коротких начал** пунктов; выход — строгая схема `{"pairs":[{"question":1,"answer":4}],"unmatchedQuestions":[3]}`.
- Валидация детерминированная: индексы в диапазоне, биекция (каждый индекс один раз), покрытие всех вопросов; любое нарушение → ответ модели игнорируется, остаются только пары по номерам. **Текст из ответа модели не читается никогда.**
- Вызывается только если остались несопоставленные пункты (`unpairedQuestions > 0`) и нумерация не сходится; лестница совместимости — общая (ADR-021), дедлайн 20 с, ошибка — не падение, а `unpaired`.

### 6.4 Проводка в P-путь (одна точка)

```dart
// lib/api/generation/generation_p_path.dart, в начале _runMaterials (~:291),
// ДО _selectUnits (не тратим запрос роутера и не получаем ambiguous):
final ExtractionIntent? extraction = detectExtractionIntent(request.wishes);
if (extraction != null) {
  return _runExtraction(request, runId: runId, intent: extraction,
      onProgress: onProgress, cancellation: cancellation, startedAt: startedAt);
}
```

`_runExtraction` повторяет компактный каркас `_runWithoutTextMaterial` (`generation_p_path.dart:551-696`):

1. `UnitBuilder().build(request.documents)` → юниты; `extractQaPairs` по каждому документу; при 0 пар — `GenerationException(extractionNotFound)`.
2. `buildExtractionCards` (без `CardContentValidator` — иначе LaTeX переписывается, GH03-06) → payload'ы `AcceptanceCard(sourceUnitId: questionsUnitId)`.
3. `GenerationQuotas` строится вручную: по одной квоте на юнит вопросов, `target = число пар этого юнита` (образец — `generation_p_path.dart:580-584`); `requested = Σ target` (а не `requestedCardCount`).
4. `ExtractionCardsGenerator implements GenerationRoundGenerator` (`lib/api/generation/extraction_cards_generator.dart`) — отдаёт готовые карточки, **сети не касается**.
5. `CardAcceptancePipeline([ExtractionVerbatimStage(...), provenance])` — без `SchemaCardStage`/`StructuralCardStage`/`AnswerInFrontStage`/критика (их правила конфликтуют с дословностью: GH03-08, GH03-09, GH03-10).
6. `onAccepted`: `GeneratedCard` из payload + `withVerifiedSourceAnchor`, запись через существующий `GenerationRunCardSink` (`generation_p_path.dart:417-421`) → `card_drafts` → предпросмотр/импорт без изменений.
7. **Без `shuffleCards`**; `ImageStage` (P8) можно оставить как есть — она не трогает текст.
8. `GenerationReport` с `requested = produced = pairs`; P7-план не открывается (`planOpened = false`) — извлечение детерминировано и дёшево, возобновление не нужно (зафиксировать как ограничение).

### 6.5 Аддитивные правки (минимум)

| Файл | Правка |
|---|---|
| `lib/domain/generation/card_reason_code.dart` | `extractionNotVerbatim('extraction_not_verbatim')` + ветка в `isRejecting` (`:125-134`). |
| `lib/domain/generation/generation_error.dart` | `extractionNotFound` (рядом с `wishesScopeNotFound`, `:96`). |
| `lib/ui/generation/generation_error_message.dart` | ветка → `l10n.generationErrorExtractionNotFound`. |
| `lib/l10n/app_ru.arb` (+генерация) | «Не нашлись вопросы и ответы для дословного извлечения. Уточните пожелание или уберите слово «дословно».»; строка предпросмотра «Извлечено дословно: N пар». |
| `lib/domain/generation/generation_report.dart` | необязательное поле `ExtractionReport? extraction` (по умолчанию `null` — старые прогоны не меняются). |
| `lib/ui/generation/generation_preview_screen.dart:583-587` | строка отчёта рядом с `generation-preview-trivia`. |
| `lib/ui/generation/generation_screen.dart:440` + `generation_plan_entry.dart:60` | в предпросмотре плана ветка: «Извлечение: N пар дословно, без запроса к модели» вместо «План на N». |

Промпт `gen-ru-v13`, схема A8.4 и промпты роутера/критика **не меняются** — режим их обходит, поэтому тест `prompt_test.dart:497-510` остаётся зелёным.

---

## 7. Тесты (TDD, реальный сценарий «вопросы в начале, ответы в конце»)

Фикстуры — программные (AGENTS: бинарные файлы в репозиторий не коммитятся), текст методички собирается в коде.

1. `test/unit/domain/generation/extraction/extraction_intent_test.dart`
   - «извлеки вопросы из начала методички и соответствующие ответы из конца, дословно» → `ExtractionIntent` есть;
   - «сделай 20 карточек по теме трансформаторы» → `null`;
   - «извлеки суть разделов» (нет «вопрос»/«ответ») → `null`.
2. `test/unit/domain/generation/extraction/qa_extractor_test.dart` — документ: 3 вопроса в начале, теория в середине, «Ответы» в конце.
   - 3 пары; `front`/`back` **равны** подстрокам `document.text` (с точностью до схлопнутых пробелов);
   - `charStart/charEnd` попадают в правильные `ParsedSection`;
   - пары в порядке документа (1→2→3).
3. `test/unit/domain/generation/extraction/qa_extractor_edge_test.dart`
   - ответы без номеров при равном количестве → сопоставление по порядку; разное количество → 0 пар, `unpairedQuestions > 0`, ответы не выдуманы;
   - «Ответы к работе 1» и «Вопросы к работе 5» → 0 пар (нет кросс-склейки работ);
   - ответы в том же юните, что и вопросы (PDF-случай) → пары всё равно извлекаются.
4. `test/unit/domain/generation/extraction/extraction_cards_test.dart`
   - `\(x\)` в вопросе остаётся `\(x\)` (доказывает обход `normalizeLatexDelimiters`, GH03-06);
   - `back` длиннее 2000 символов сохраняется целиком с пометкой `backTooLong`;
   - `sourceExcerpt == front`, `unitId` = юнит вопросов, якорь «Почему?» = вопрос.
5. `test/integration/generation_extraction_p_path_test.dart` — проводка P-пути с фейковым `PayloadCardCaller`, который **падает при вызове**:
   - ноль HTTP-вызовов, `intentResolverFor` не вызывался (доказывает: LLM не участвует в тексте);
   - карточки дословно равны пунктам фикстуры; порядок сохранён (нет шафла);
   - `report.extraction.pairs == 3`.
6. `test/integration/generation_extraction_negative_test.dart`
   - пожелание-извлечение без блока ответов → `GenerationErrorCode.extractionNotFound`, ноль карточек, **ни одной** сгенерированной карточки (регрессия на жалобу);
   - «сделай карточки» (без извлечения) → штатная генерация (режим не включился).
7. `test/unit/domain/generation/extraction/extraction_verbatim_stage_test.dart`
   - изменённый вручную `front` (перефразирован) → `CardVerdict.rejected(extractionNotVerbatim)`;
   - `back` из чужого блока → отклонён.
8. `test/unit/domain/generation/acceptance/qa_match_validation_test.dart` (если вводим LLM-матчер): индексы вне диапазона/повтор/непокрытый вопрос → ответ модели игнорируется, пары по номерам сохраняются.
9. `test/integration/generation_extraction_drafts_test.dart`: черновик P7 сохраняет `front`/`back` байт-точно (`generated_card_json.dart:36-37`, `:100-101`) и предпросмотр показывает строку «Извлечено дословно: N пар».

---

## 8. Порядок внедрения (каждый шаг — зелёный)

1. **red/green:** `extraction_intent.dart` + тесты 1 (чистая функция, без интеграции).
2. **red/green:** `qa_extractor.dart` + тесты 2–3 (включая негативные: разное количество, кросс-работы).
3. **red/green:** `extraction_cards.dart` + `extraction_verbatim_stage.dart` + тест 4, 7, 8.
4. **red/green:** код `extractionNotVerbatim`/`extractionNotFound` + ARB-строки + тест сообщения.
5. **red/green:** `ExtractionCardsGenerator` и `_runExtraction` в `generation_p_path.dart` + тесты 5–6, 9.
6. **docs:** новый раздел «Режим Extraction» в `docs/generation-pipeline.md` (и явно пометить устаревшие абзацы `:23-33`, `:80`) + ADR.

---

## 9. Что не проверено (гипотезы и ограничения аудита)

- ⚠️ **Фактическая разметка конкретной методички владельца** не проверялась (файла нет в задаче): попадёт ли текст ответов в отдельный юнит, зависит от стилей DOCX/PDF. Код даёт два прослеживаемых варианта (раздел-заголовок → отдельный юнит; подзаголовок вроде «ОТВЕТЫ» → тот же юнит, `document_structure.dart:62-67`), и оба заканчиваются пересказом из-за GH03-02.
- ⚠️ **Поведение модели** на противоречивых инструкциях (`<wishes>` vs Правило 12) не воспроизводилось: LLM-вызовы в этой сессии не выполнялись. Аудит опирается на формулировки промпта и приёмку, а не на прогон.
- ⚠️ **Ложные срабатывания** `AnswerInFrontStage` (GH03-09) на реальных дословных парах не измерялись; порог 0,6 задан кодом, нужен замер на фикстуре.
- ⚠️ Объём/формат будущих ARB-строк и место строки в предпросмотре — предложение, не сверено с дизайн-системой (ADR-045/046).
- Сборки, `flutter test`, `dart format`, `flutter analyze` не запускались (запрет задания), поэтому «зелёность» предложенных тестов не подтверждена исполнением.

**Уверенность аудита: высокая** — все ключевые утверждения опираются на прочитанный production-код и его точки вызова; ограничения перечислены выше.
