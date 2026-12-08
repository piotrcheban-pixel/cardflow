# GH-04 · Multimodal & Cross-Document — независимый аудит

**Объект:** TEZO (Flutter/Dart, FVM, `flutter 3.47.9`), production-путь генерации — P-путь (ADR-070/ADR-075).
**Метод:** только чтение кода; сборки, тесты, git-команды не запускались. Каждое утверждение — ссылка `file:line`.
**Легенда:** ✅ проверено по коду · ⚠️ гипотеза (не проверялось исполнением) · 📄 документ расходится с кодом.

---

## 1. Вердикт

1. **Извлечение работает.** DOCX/PPTX/ODT/PDF-парсеры извлекают изображения в `ParsedDocument.images` с подписью, контекстом, страницей, `sectionIndex` (`docx_parser.dart:62,79-94`; `pptx_parser.dart:53-70`; `odt_parser.dart:73-95`; `pdf_parser.dart:219-238,280-359`; сканы — `pdf_scan_pages.dart:110-162`; фильтры мусора — `document_images.dart:206-238`).
2. **До модели они не доходят.** В материальном P-пути `GenerationPPathRunner` не передаёт `documentImages` ни в план, ни в генератор: у `RoundGenerationScope` и `UnitCardsGenerator` такого канала просто нет (`generation_p_path.dart:111-139,314-320,408-416`; `unit_cards_generator.dart:54-63,124-129`). Следствие: `CardsPartGenerator.documentImages` всегда пуст (`unit_cards_generator.dart:190`), сервис собирает пустой каталог (`card_generation_service.dart:189-205`) и промпт уходит с `<images></images>` (`generation_prompt.dart:69-76`). **Жалоба (1) воспроизводима по коду.**
3. **Кросс-документный сценарий заблокирован дважды.** Контракт роутера — только `selectedUnitIds` (`intent_resolver.dart:80-81`); вдобавок в материальном пути отдельный JPG/PNG-файл **выбрасывается** фильтром вложений по имени юнита (`unit_cards_generator.dart:181-184`), поэтому «картинки из файла Б» не работают даже вне документов. **Жалоба (2) воспроизводима по коду.**
4. **Дополнительно (латентно):** даже если каталог появится, приёмка карточки отбросит все `image_id` как `imageIdUnknown`, потому что `_cardFromPayload` вызывает валидатор без `imageIds` (`generation_p_path.dart:1358-1361`; `card_content_validator.dart:369-383`), а разрешения `image_id → байты` перед импортом нет вообще — импорт пишет только `GeneratedCardImage.bytes` (`drift_generation_card_store.dart:114-153`).

**Вывод:** починка не требует переписывания — нужны 4 минимальные вставки в существующую проводку (ingestion → каталог юнита → проверка/разрешение id → provenance) и одна опция источника изображений для кросс-документного сценария.

---

## 2. Трассировка изображений документа: где живут и где теряются

| # | Этап | Файл:строка | Что происходит с изображением |
|---|---|---|---|
| 1 | Парсер документа | `docx_parser.dart:62,79-94`; `pptx_parser.dart:53-70`; `odt_parser.dart:73-95`; `pdf_parser.dart:219-238,280-359` | `DocumentImage` (байты PNG/JPEG, подпись, контекст, страница, `sectionIndex`) → `ParsedDocumentBuilder.addImage` |
| 2 | Сборка `ParsedDocument` | `parsed_document_builder.dart:73-88,127-153`; `parsed_document.dart:77-78` | изображение привязывается к итоговому разделу; документ его хранит |
| 3 | Экран: DOCX/PPTX/ODT/PDF с текстом | `generation_screen.dart:602-614` | в `_AttachedFile` пишется только `document`; `documentImages` **не заполняется** |
| 4 | Экран: скан PDF | `generation_screen.dart:658-701` (особенно `:680`, `:693`) | **только здесь** `file.documentImages = scan.documentImages()` |
| 5 | Экран → запрос | `generation_screen.dart:322-325,794,1030` | `request.documentImages = _scanDocumentImages` ⇒ для DOCX/PPTX/ODT/PDF-текста **пусто** |
| 6 | Предпросмотр плана | `generation_plan_entry.dart:124-133`; `generation_plan_builder.dart:106-121` | `request.documents` уже несут `images`, поэтому **план считает изображения** и показывает их в «Подробнее» (`generation_plan_details.dart:151-161`) |
| 7 | Прогон: сборка плана | `generation_p_path.dart:314-320` | `build(...)` вызывается **без** `documentImages` и **без** `attachments` |
| 8 | Прогон: план используется частично | `generation_p_path.dart:322-339` | из плана берутся только `units` и `quotas`; `plan.images`/`imageParts`/`catalogOnly` отбрасываются |
| 9 | Прогон: генератор | `generation_p_path.dart:408-416,979-999`; `unit_cards_generator.dart:54-63,124-129,181-192` | в генератор уходят только `request.images`; канала `documentImages` нет, `parts.documentImages` = `const []` |
| 10 | Запрос к сервису | `cards_part_generator.dart:62-71,109-120` | `documentImages: documentImages` — пустой список |
| 11 | Сборка промпта | `generation_prompt.dart:69-76`; `card_generation_service.dart:189-205` | `<images>` всегда пишется, но **пустой**; image-частей нет (`:512-544`) |
| 12 | Ответ модели | `card_content_validator.dart:279-355,369-383`; `generation_p_path.dart:1358-1361` | id проверяются против пустого каталога и отбрасываются (`imageIdUnknown`) — даже если бы модель их вернула |
| 13 | P8 «изображения» | `image_stage.dart:88-98,295-300` | `hasImages == false` ⇒ внешний поиск подставляет **чужое** фото вместо схемы из файла |
| 14 | Импорт | `generated_card_json.dart:51-52`; `drift_generation_card_store.dart:114-153` | в черновик пишутся только строки id; в `media` — только байты `questionImages`/`answerImages`; разрешения id→байты нет |

**Ключевой факт:** изображения «есть» только в предпросмотре плана и в памяти `ParsedDocument`; в запрос они не попадают ни одним из двух механизмов (каталог `<images>` / image-части).

---

## 3. Почему каталог `<images>` не наполняется для изображений документа

| ID | Причина (независимая) | Evidence | Следствие |
|---|---|---|---|
| C1 | Экран не поднимает `ParsedDocument.images` в `request.documentImages`; переносит только области сканов | `generation_screen.dart:99,322-325,680` | для DOCX/PPTX/ODT/PDF-текста `request.documentImages` пуст |
| C2 | Материальный прогон строит план без `documentImages`/`attachments` — план и запрос расходятся | `generation_p_path.dart:314-320` | план/предпросмотр обещают изображения, запрос их не содержит |
| C3 | У генератора раундов нет канала изображений документа | `generation_p_path.dart:111-139`; `unit_cards_generator.dart:54-63` | даже при непустом `request.documentImages` передать их некуда |
| C4 | `CardsPartGenerator.documentImages` копируется из генератора, который его никогда не получает | `unit_cards_generator.dart:124-129,190`; `cards_part_generator.dart:62-71,116` | в сервис всегда приходит `const []` |
| C5 | Каталог в промпте строится **только** из `request.documentImages` | `card_generation_service.dart:189-205`; `generation_images.dart:26-61` | `<images></images>`, image-частей нет |
| C6 | Приёмка карточки не передаёт набор id каталога | `generation_p_path.dart:1358-1361` vs `card_content_validator.dart:101-106,123,380-383` | любой `image_id`/`question_image_ids` ⇒ `imageIdUnknown` + отброс |
| C7 | Разрешения `image_id`/`*_image_ids` → байты нет; импорт пишет только байты | `generated_card_json.dart:51-52`; `drift_generation_card_store.dart:114-153` | id умирают в черновике; карточка без иллюстрации |

📄 Против документов: `docs/generation-pipeline.md:21-43` описывает поток `documentImageParts` и `sentDocumentImageIds`, а `docs/adaptive-generation-architecture.md:95` — `chunker.chunkAll(... documentImages)`. В коде `GenerationRequest.documentImageParts` **не выставляется ни одним** вызовом в `lib/` (grep: только `card_generation_service.dart` читает его), `GenerationChunker` в production-путём не исполняется.

---

## 4. Vision и привязка изображения к стороне (ADR-042)

**Что действительно работает (проверено):**

| Механизм | Evidence | Статус |
|---|---|---|
| Каталог + image-части с подписью каталога | `card_generation_service.dart:189-205,512-544`; `generation_images.dart:37-61` | ✅ работает, **если** `documentImages` дошли до `GenerationRequest` |
| Дедуп по SHA-256, лимиты 8 частей / 24 МБ | `generation_images.dart:16-23,78-101`; `card_generation_service.dart:515-532` | ✅ |
| Схема v9: `question_image_ids`/`answer_image_ids`/`image.side` | `card_json_schema.dart:75-79,104-105`; `system_prompt.dart:370-401` | ✅ описание/валидация |
| Сторона: id вне каталога → `imageIdUnknown`; дубль на обеих сторонах → вопрос | `card_content_validator.dart:279-355,330-338,369-383` | ✅ логика есть |
| Хранение сторон `media_json` v2 + UI карточки | ADR-042 §1/§3; `drift_generation_card_store.dart:114-153` | ✅ |

**Где обрыв:** цепочка «модель вернула id → сторона карточки» не питается ни одним источником:
1. модель не видит каталога ⇒ id не возвращает (C1–C5);
2. если вернёт — `_cardFromPayload` отбросит их (C6);
3. если не отбросит — байты по id никто не резолвит (C7), значит стороны карточки останутся пустыми;
4. P8 при пустых сторонах ищет внешнее фото (`image_stage.dart:88-98`) и ставит его на **вопрос** (`:295-300`), т.е. пользователь получает случайную стоковую картинку вместо своей схемы.

Итог: **Vision-ветка реализована и протестирована на уровне сервиса** (`test/unit/api/generation/pdf_document_images_vision_test.dart:93-124`), но в production-проводке недостижима. ADR-042 как контракт данных выполнен; не выполнен его входной поток.

---

## 5. Кросс-документный сценарий: чем именно заблокирован

| Блокер | Evidence | Что означает |
|---|---|---|
| B1. Роутер выбирает только текстовые юниты; поля «источник картинок» нет | `intent_resolver.dart:31-88` (`selectedUnitIds` `:80-81`); `generation_p_path.dart:1245-1301` | «текст из А, картинки из Б» невыразимо в контракте выбора |
| B2. Промпт роутера и его схема не имеют оси изображений | `docs/decisions/ADR-072-llm-intent-router-and-production-critic.md:67-70` (граница зафиксирована) | нужно расширение схемы/промпта или обход роутера |
| B3. **Отдельный JPG/PNG-файл выбрасывается в материальном пути** | `generation_screen.dart:568-590` (файл → `GenerationAttachment` c `fileName` картинки); `generation_p_path.dart:408-416` (`attachments: request.images`); `unit_cards_generator.dart:181-184` (фильтр `attachment.fileName == unit.fileName`) | если есть хотя бы один текстовый документ, приложенная картинка-файл не попадает ни в один запрос (ветка `_runWithoutTextMaterial` при этом не включается — `generation_p_path.dart:251-259`) |
| B4. Изображения привязаны к своему документу в плане | `generation_plan_builder.dart:106-121,362-401,420-423`; `unit_documents.dart:77-93` | каталог юнита — только изображения его файла; для «заимствования» нужен явный пул |
| B5. `request.documentImages` семантически «не привязанные к тексту» | `generation_run.dart:44-47` | контракт не предполагает выбор источника по юниту |
| B6. UI не имеет выбора «иллюстрации из файла X» | `generation_screen.dart:144,307-325,791-802` | пользователь не может выразить сценарий |

`journal/KNOWN_LIMITATIONS.md:282` (L282) подтверждается кодом и **дополняется** блокером B3: даже «просто картинка отдельным файлом» в материальном пути не работает.

---

## 6. Проверенные факты (evidence)

| ID | Severity | Утверждение | Evidence (`file:line`) | Влияние |
|---|---|---|---|---|
| GH04-01 | **blocker** | В материальном P-пути изображения документа не передаются модели: план строится без `documentImages`, у генератора раундов нет такого канала | `generation_p_path.dart:314-320,408-416,979-999`; `unit_cards_generator.dart:54-63,124-129` | `<images>` пуст, image-частей нет — жалоба (1); схемы/графики/формулы-картинки игнорируются |
| GH04-02 | **blocker** | Экран не переносит `ParsedDocument.images` в `GenerationRunRequest.documentImages`; заполняются только области скана | `generation_screen.dart:99,322-325,602-614,680,693,794,1030`; `parsed_document.dart:77-78` | DOCX/PPTX/ODT/PDF-текст: изображения остаются только в памяти и в предпросмотре плана |
| GH04-03 | **blocker** | Кросс-документный сценарий невозможен: контракт роутера — только `selectedUnitIds`, а отдельный файл-картинка отбрасывается фильтром по имени юнита | `intent_resolver.dart:80-81`; `unit_cards_generator.dart:181-184`; `generation_p_path.dart:251-259` | жалоба (2); «визуальные материалы из Б, текст из А» невыразимо |
| GH04-04 | **major** | Приёмка карточки валидирует `*_image_ids` против пустого набора — любой id станет `imageIdUnknown` и будет отброшен | `generation_p_path.dart:1358-1361`; `card_content_validator.dart:101-106,123,369-383` | починка каталога без этой правки даст «Изображение не найдено в файлах» на всех карточках с id |
| GH04-05 | **major** | Разрешения `image_id`/`question_image_ids` в байты перед импортом нет; импорт пишет только `GeneratedCardImage.bytes` | `generated_card_json.dart:51-52`; `drift_generation_card_store.dart:114-153`; ADR-051 §3–4 (`docs/decisions/ADR-051-generation-run-persistence-schema-v2.md:29,78`) | даже при возврате id карточка останется без иллюстрации; обещание ADR-051 «разрешаются при импорте» не выполнено |
| GH04-06 | **major** | P8 подставляет найденное извне изображение, когда документ уже содержит подходящую иллюстрацию (она не разрешена в байты) | `image_stage.dart:88-98,295-300` | вместо схемы из методички — случайное стоковое фото; ухудшение качества и доверия |
| GH04-07 | **major** | Предпросмотр плана показывает изображения как «передано модели», прогон их не отправляет | `generation_plan_builder.dart:106-121`; `generation_plan_details.dart:151-161`; `plan_warning_message.dart:19-26`; `generation_p_path.dart:322-339` | UI обещает то, чего нет; диагностика «плана» не соответствует запросу |
| GH04-08 | minor | Провенанс изображений документа не заполняется: `GenerationRunResult.sentDocumentImageIds` не передаётся, в отчёте нет счётчиков изображений документа | `generation_run.dart:281,448-451`; `generation_p_path.dart:1512-1533`; `generation_report.dart:185,512` (только `imageStage`) | нельзя отличить «изображений нет» от «не отправлены» (L134), регрессии незаметны |
| GH04-09 | minor | Разные схемы id: план — `img:<файл>#<n>`, запрос/модель — `img1…imgN` | `content_unit.dart:32,147`; `generation_plan_builder.dart:371`; `generation_images.dart:26-31`; `card_generation_service.dart:189` | нет таблицы соответствия «id плана ↔ id ответа»; провенанс и отчёты не сходятся |
| GH04-10 | minor | Наивная передача `parsed.images` вторым каналом задублирует изображения в плане (`parsed.images` + `extraByFile`) | `generation_plan_builder.dart:106-121` | завышенные токены/байты, дубли строк каталога — ловушка для починки |
| GH04-11 | info | 📄 Документация расходится с кодом: описаны `documentImageParts`, `sentDocumentImageIds`, `chunker` — не подключены | `docs/generation-pipeline.md:21-43`; `docs/adaptive-generation-architecture.md:95`; `generation_request.dart:53-60` (поле без единого писателя) | планирование по документации даёт ложную картину «изображения уже ходят» |
| GH04-12 | info | Сканы: страницы-вложения доходят (prompt-only/скан-ветка), но области скана (`croppedRegion`) не доходят даже там | `generation_p_path.dart:551-601` (`attachments: request.images`, без `documentImages`) | каталог областей скана не используется; потери нет только для полных страниц |

---

## 7. Минимальная архитектура (без переписывания)

Целевая схема: **`DocumentImage` остаётся доменной сущностью; меняются только 4 точки проводки.** Все существующие механизмы (`withCatalogIds`, `buildImageCatalog`, `selectVisionDocumentImages`, `_withDocumentImages`, `card_content_validator`, `media_json` v2) используются как есть.

### M1. Мультимодальный ingestion в P-путь (закрывает GH04-01, GH04-02, GH04-12)

1. **Выбор изображений на юнит** — новый чистый helper (домен, без Flutter), например `lib/domain/generation/plan/unit_document_images.dart`:
   - вход: `Unit`, `List<ParsedDocument>` (исходные документы прогона), флаг источника;
   - логика: изображение относится к юниту того же `fileName`, если его `sectionIndex` валиден и раздел **пересекается** с `unit.charStart..charEnd` (тот же приём уже реализован в `unit_documents.dart:77-93`) — это корректно и при `documentsFromUnits`-перебазировании, и без роутера;
   - выход: `Map<String, List<DocumentImage>>` (`unitId → images`), построенный **один раз** в `_runMaterials`.
2. В `GenerationPPathRunner._runMaterials`: добавить `documentImages` в `RoundGenerationScope` (`generation_p_path.dart:111-139`) и передавать карту в `_generatorFor` (`:979-999`).
3. В `UnitCardsGenerator`: поле `documentImagesByUnit` + `Set<String> catalogIds` на юнит; в `_generateUnit` — `CardsPartGenerator(documentImages: <изображения юнита>)` (`unit_cards_generator.dart:185-192`). Существующий фильтр вложений по `fileName` (`:181-184`) оставить как есть.
4. Предпросмотр оставить как есть (`buildRunPlan` уже получает изображения из `documents`), но **исправить расхождение** `generation_p_path.dart:314-320`: передавать в `build(...)` те же `documents`, что идут в прогон (после роутера — уже передаются), и не дублировать изображения через `documentImages` (см. GH04-10): либо не наполнять `request.documentImages` изображениями из `ParsedDocument.images` на экране (M1 читает их из `documents`), либо в `inventoryOf` убрать `...parsed.images` при `extraByFile`-дубле.

> Минимальная альтернатива M1: заполнить `_AttachedFile.documentImages` изображениями `document.images` на экране (`generation_screen.dart:602-614`) и протащить `request.documentImages` до генератора. Дешевле по диффу, но требует правки `inventoryOf` от дублей (GH04-10) и всё равно оставляет «все изображения файла всем юнитам».

### M2. Каталог изображений выбранных документов и стабильные id (закрывает GH04-09)

- id назначать **на юнит-запрос** тем же `withCatalogIds` (`generation_images.dart:26-31`), но фиксировать список один раз до вызова модели и переиспользовать для:
  a) промпта/частей — ничего не меняется (`card_generation_service.dart:189-205` присвоит те же `img1…imgN`, если порядок стабилен),
  b) проверки ответа — передать `imageIds` в `validateResponseWithRejects` из `_cardFromPayload` (`generation_p_path.dart:1358-1361`).
- Чтобы исключить расхождение порядка, предпочтительно присваивать id в `UnitCardsGenerator` и передавать готовый список (`documentImages` уже с `id`) в `CardsPartGenerator`; сервис `withCatalogIds` идемпотентно перезапишет их в том же порядке — достаточно теста на совпадение.

### M3. Кросс-документное связывание (закрывает GH04-03)

Минимум без изменения схемы роутера — **опция источника изображений на экране генерации** (одно поле в state + пикер файла):
- UI: «Иллюстрации брать из: <файл> / из своих разделов» → `GenerationRunRequest.imageSourceFileIds: List<String>`;
- M1-helper: если список задан и юнит не имеет собственных изображений, брать изображения выбранных файлов (или объединять, по продуктовому решению);
- provenance уже виден модели и пользователю: строка каталога содержит имя файла (`generation_images.dart:48-53`), а `DocumentImage.fileName` — источник;
- ⚠️ Ограничение: смешивание увеличивает число частей/байт — держать существующие лимиты (`generation_images.dart:16-23`) и карту `unitId→images` (не «все во все юниты»).
- Средний срок (как предусмотрено ADR-072): `imageSourceUnitIds` в схеме роутера + промпт, затем тот же M1-helper использует выбранные изображения.

### M4. Разрешение id → байты и стороны (закрывает GH04-04, GH04-05, GH04-06)

- Держать в раннере `Map<String, DocumentImage>` для каталога текущего юнита (`imgN → DocumentImage`).
- В `_cardFromPayload` после валидации: по `questionImageIds`/`answerImageIds` собрать `GeneratedCardImage(bytes:, mediaType:, attribution: sourceLabel)` **в те же стороны** (`generated_card.dart` поля `questionImages`/`answerImages`; сторона уже разобрана валидатором — `card_content_validator.dart:279-355`).
- Тогда `ImageStage` увидит `hasImages == true` и не будет искать внешнюю картинку для стороны, где уже есть иллюстрация из файла (`image_stage.dart:88-98`); импорт запишет файлы штатно (`drift_generation_card_store.dart:114-153`), `media_json` v2 — уже готов (`ADR-042`).
- Для `resume`/P7 (L290): сохранить соответствие id→локальный путь нельзя без схемы БД; минимально — при восстановлении карточки без байтов не подставлять чужую картинку (сейчас P8 отработает по восстановленным карточкам как по «без изображения» — оставить как известное ограничение, зафиксировать в отчёте).

### M5. Provenance (закрывает GH04-08)

- `UnitCardsGenerator`/`CardsPartGenerator` аккумулируют `GenerationResult.sentDocumentImageIds`/`skippedDocumentImageIds` (`generation_result.dart:56,96,99`) → в `GenerationRunResult.sentDocumentImageIds` (поле есть, но не заполняется — `generation_run.dart:281,448-451`).
- В `GenerationReport` добавить два счётчика (аддитивно, без миграции БД): `documentImagesSent`, `documentImagesUsedInCards`; строку в предпросмотр («Изображений из файлов: передано N, использовано в карточках M») — рядом с существующей сводкой `generationPreviewImageSummary` (`lib/l10n/app_ru.arb:2399`).

### Чего делать НЕ надо

- Не возвращать удалённый legacy-путь (`generation_pipeline.dart` удалён — ADR-075): проблема в проводке, а не в отсутствии второго пути.
- Не отправлять все изображения документа в каждый запрос «чтобы модель увидела»: 8 частей/24 МБ (`generation_images.dart:16-23`) и токены каталога входят в `D` (`docs/generation-planning.md:60-61`) — большие методички дадут `payloadTooLarge`.
- Не полагаться на текст `<wishes>`/промпт для выбора источника картинок: детерминированный слой обязателен (тот же урок, что ADR-060/061 для `<wishes>`).

---

## 8. Тесты (минимальный набор, TDD)

| ID | Тест | Что проверяет |
|---|---|---|
| T1 | `test/unit/domain/generation/plan/unit_document_images_test.dart` | изображение попадает в юнит своего файла по пересечению диапазонов; изображение другого файла **не** попадает; изображение без валидного `sectionIndex` не теряется молча (orphan → правило) |
| T2 | `test/integration/generation_p_path_document_images_test.dart` (по образцу `generation_p_path_test.dart:36-90`) | DOCX-фикстура с изображениями → `FakeCaller` получает `GenerationRequest.documentImages` непустым; `<images>` содержит `img1 | <файл>`; image-части на Vision-модели; при модели без Vision — каталог есть, частей нет (`imagesCatalogOnly`) |
| T3 | там же (кейс карточки) | модель вернула `answer_image_ids: ["img1"]` → карточка в результате имеет 1 `answerImages` с байтами, `imageIdUnknown` отсутствует, `questionImages` пуст (ADR-042: сторона) |
| T4 | `test/unit/api/generation/unit_cards_generator_document_images_test.dart` | каждый юнит получает только свои изображения (изоляция, как у вложений `:181-184`); дубли байтов между юнитами не мешают (дедуп внутри запроса) |
| T5 | `test/integration/generation_p_path_mixed_material_test.dart` | текст из A + JPG-файл B (или `imageSourceFileIds=[B]`) → запрос содержит изображение B с подписью; без опции — не содержит (фиксирует текущее поведение B3) |
| T6 | `test/unit/data/generation/drift_run_import_test.dart` (расширение) | карточка с `answerImages` из документа → строка `media` + `media_json` v2 `{"answer":[…]}`; файл байт-в-байт равен исходному PNG |
| T7 | `test/unit/api/generation/image_catalog_test.dart` (расширение) | стабильность `img1…imgN` между каталогом промпта, `imageIds` валидатора и `sentDocumentImageIds`; id плана (`img:…`) отдельно от id модели — задокументированное соответствие |
| T8 | `test/unit/api/generation/generation_plan_builder_test.dart` / `generation_plan_images_test.dart` (расширение) | защита от GH04-10: изображения не дублируются, если пришли и в `documents`, и в `documentImages`; `plan.imagesSentToModel` совпадает с числом частей, реально переданных в `GenerationRequest` |
| T9 | `test/guards/…` | регресс-гейт: ни один производственный вызов `GenerationPlanBuilder.build` в `generation_p_path.dart` не может «потерять» изображения — тест на совпадение «план → запрос» (простая проверка по числу строк каталога) |

Обязательные контрольные точки для приёмки GH-04:
- `imageIdUnknown` в предпросмотре — только при реально выдуманном id (тест T3);
- карточка без изображения в файле — по-прежнему без картинки (никаких подстановок; ADR-041), поэтому P8 для таких карточек должен продолжать искать по смыслу.

---

## 9. Гипотезы (не проверялось исполнением)

| # | Гипотеза | Почему |
|---|---|---|
| H1 | ⚠️ Модель, увидев каталог, действительно вернёт `question_image_ids`/`answer_image_ids` по подписи — проверялось только на фикстурах с рукописным ответом (`pdf_document_images_vision_test.dart:93-124`) | нет живого прогона (L52: Vision-ключей нет) |
| H2 | ⚠️ Достаточно ли идентификатора `imgN` без image-частей, чтобы модель уверенно сопоставила картинку (при лимите 8 частей остальные — только в каталоге) | `generation_images.dart:63-68`; живой замер не проводился |
| H3 | ⚠️ Объединение изображений двух документов не вызовет `payloadTooLarge` на типичной методичке (оценка 8 частей / 24 МБ — допущение, L133) | нет замера байтов |
| H4 | ⚠️ Порядок изображений после `selectVisionDocumentImages`/`withCatalogIds` стабилен при повторном вызове (нужно для T7); по коду сортировка детерминирована (`generation_images.dart:85-106`), но не закреплена тестом на «совпадение id между планом и запросом» | не исполнялось |
| H5 | ⚠️ `ParsedDocument.images` у DOCX не пуст на реальных файлах владельца после фильтров `< 4 КБ / < 64 px / SHA` (`document_images.dart:206-238`) | фикстуры тестов программные; реальные файлы не читались |

---

## 10. Ограничения аудита и уверенность

- Сборки/тесты/живые вызовы не запускались (правило задачи); всё выше — статический анализ production-проводки, где обрывы структурные (поля/параметры отсутствуют), а не вероятностные.
- Документацию (`docs/*`, ADR) использовал только как источник ожиданий; расхождения отмечены 📄.
- `audit_confidence = high` для выявленных обрывов проводки (GH04-01…GH04-07: отсутствие параметров/вызовов доказуемо по коду), `medium` для поведенческих гипотез H1–H5.
