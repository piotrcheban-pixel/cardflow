# GH-03 + GH-04 — независимое ревью

**Режим:** только чтение исходников; сборки, `flutter test`, `flutter analyze`, `dart format`, git-команды не запускались (правила ревью).
**Дата:** 2026-12-07.
**Вердикт:** **REJECT** — 4 blocker, 8 major, 12 minor/notes.

Ревью проверяет **реализацию**, а не отчёт автора: трассировка `documentImages` от экрана до байтов карточки, привязка изображения к юниту/карточке, порядок id, поведение extraction intent/парсера/ошибки. Ссылки — `file:line`.

---

## 1. Итог

| # | Находка | Тяжесть | Ключевые точки |
|---|---|---|---|
| B1 | Prompt-only/скан: каталог `<images>` модели уходит, но принятая карточка строится **без** каталога (`_cardFromPayload` без `documentImages`) → валидный `imgN` отбрасывается как `imageIdUnknown`, байты не прикрепляются; P8 может подставить внешнее фото | **blocker** | `generation_p_path.dart:762-772, 787-792, 1161-1169, 1534-1594`; `prompt_only_cards_generator.dart:25-32, 74-84`; `card_content_validator.dart:368-387` |
| B2 | Каталог изображений не привязан к юниту: для DOCX/PPTX/ODT `Unit.pageFrom/pageTo == null`, `sectionIndex`/диапазон символов не используются → **все** изображения файла попадают в каталог каждого юнита; для PDF пустой фильтр по странице откатывается на «все изображения файла»; каталог берётся из неограниченного `request.documentImages`, а не из выбранного `material.documents` | **blocker** | `unit_document_images.dart:70-89`; `unit_builder.dart:92-93`; `docx_parser.dart:70`; `odt_parser.dart:70`; `pptx_parser.dart:58`; `generation_p_path.dart:436-449`; `unit_documents.dart:77-93` |
| B3 | Смешанный запуск (есть текстовый документ) отбрасывает отдельные JPG/PNG и страницы скана: `_runMaterials` + фильтр вложений по `unit.fileName`; для файла-картинки нет юнита с таким именем. Остаток GH04-03/B3 аудита: «текст из А, картинки из Б» для отдельного файла не работает; опции `imageSource*` в запросе нет | **blocker** | `generation_p_path.dart:280-289, 472-480`; `unit_cards_generator.dart:187-190`; `generation_screen.dart:580-588, 667-703`; `generation_run.dart:22-64` |
| B4 | Extraction обходит ограничение пожеланий: `_runExtraction` извлекает из **всех** документов, `QaPair.workNumber` не фильтрует; «только работа 5» даёт пары всех работ, `wishesScopeNotFound` не возникает. Обычная ветка применяет роутер/`WishesScope`-fallback (`generation_p_path.dart:1379-1520`), extraction — нет | **blocker** | `generation_p_path.dart:621-709, 1379-1520`; `qa_extractor.dart:27-52`; `generation_plan_entry.dart:44-48, 89-114` |
| M1 | Extraction intent пропускает естественные формулировки без слова «дословно» (а также глагол `скопируй`): «Извлеки вопросы и ответы», «Выпиши вопросы и ответы» тихо уходят в LLM-генерацию | **major** | `extraction_intent.dart:41-67`; `generation_p_path.dart:323-331` |
| M2 | False-positive intent: подстрочные `вопрос`/`ответ` без отрицаний. «Выпиши вопросы дословно, ответы не нужны» включает extraction и либо добавляет ответы, либо падает `extractionNotFound` вместо обычной генерации | **major** | `extraction_intent.dart:53-55, 58-67` |
| M3 | Ветка «без номеров — по порядку» недостижима: `_itemsOf` создаёт пункты только из regex с числом; неразмеченный блок не даёт ни одного item/block. Тест «без номеров» использует `1)` (нумерованный). Плюс `_worksCompatible` считает `null` совместимым: «Вопросы» может склеиться с «Ответы к работе 2» (чужой ответ) | **major** | `qa_extractor.dart:151-155, 306-315, 352-382, 396-432`; `qa_extractor_test.dart:119-133, 151-164` |
| M4 | Кросс-документные изображения добавляются **безусловно** по пересечению ≥ 2 значимых слов подписи/контекста с текстом юнита, без опции пользователя и без связи по разделу/работе; применяются даже когда у юнита есть свои картинки. Аудит GH-04 (M3/T5) требовал опциональный источник; «без угадывания» в комментарии — неверно | **major** | `unit_document_images.dart:11-16, 20-25, 54-67, 91-130`; `generation_run.dart:22-64` |
| M5 | Предпросмотр плана **дважды** считает изображения: экран кладёт `document.images` и в `ParsedDocument`, и в `request.documentImages`; `buildRunPlan` передаёт оба в builder, `inventoryOf` складывает `parsed.images` + `extraByFile` без дедупликации. Оценка токенов/«Подробнее» расходятся с реальным прогоном; возможен ложный `invalid` плана | **major** | `generation_screen.dart:307-311, 323-325, 440-450, 610-616`; `generation_plan_entry.dart:60-133`; `generation_plan_builder.dart:100-151` |
| M6 | Resume теряет document images для **новых** карточек: `_resumeFromSnapshot` не передаёт `unitDocumentImages`/`documentImages` в генератор и в `_cardFromPayload`; ограничение L290 говорит только о восстановленных карточках | **major** | `generation_p_path.dart:938-1018, 1054-1061`; `journal/KNOWN_LIMITATIONS.md:630` |
| M7 | Тестовое покрытие GH-04 не проверяет контракт: один юнит/одно изображение, нет answer-стороны, нескольких id/порядка, изоляции юнитов, кросс-документа, prompt-only/скана, resume, импорта в БД, дедупликации предпросмотра. Название «Vision» в интеграционном тесте не соответствует проверке (`CardGenerationService` обойдён фейком) | **major** | `generation_document_images_test.dart:23-27, 65-105, 107-167`; `unit_document_images_test.dart:80-99` |
| M8 | Тестовое покрытие GH-03: нет отрицаний intent, нет extraction+scope, нет неразмеченных ответов, нет UI-теста `extractionNotFound`; «обычные пожелания» проверяются через `throwsA(anything)` | **major** | `generation_extraction_p_path_test.dart:140-166`; `qa_extractor_test.dart:14-43`; `generation_error_message_test.dart:14-28` |
| m1 | Resume обходит detection extraction: «Продолжить» с пожеланием-извлечением продолжает старую LLM-генерацию | minor | `generation_p_path.dart:877-938`; `generation_screen.dart:1027-1040` |
| m2 | `extractedUnitId` использует только `number`, без `workNumber`: пары разных работ с номером `1` получают одинаковый `unitId` | minor | `extraction_cards.dart:17-41` |
| m3 | В `generation_jobs` extraction пишет `generating: gen-ru-v13`, хотя модель не вызывалась; `_saveJobMetricsBestEffort` не вызывается; extraction не резюмируется, но в KNOWN_LIMITATIONS это не зафиксировано | minor | `generation_p_path.dart:263-270, 621-709, 1360-1371` |
| m4 | Сообщение `extractionNotFound` говорит «в файлах» и при запросе без файлов; точное отображение строки не закреплено тестом; ветка `GenerationFailureReason.extractionNotFound` в UI-маппинге не достигается (код нигде не ставит `failureReason`) | minor | `app_ru.arb:1248-1251`; `generation_error_message.dart:68-69`; `generation_failure_message.dart:43-44` |
| m5 | Extraction не выставляет `frontTooLong`/`backTooLong` (A8.4) — длинные дословные тексты проходят без пометки; audit GH-03 §6.2 предполагал пометку, а не обрезку | minor | `extraction_cards.dart:1-6, 17-37`; `generated_card.dart:12-83` |
| m6 | Предпросмотр **до запуска** не знает про extraction и показывает обычный «План на N»; ветка аудита §6.5 не реализована | minor | `generation_screen.dart:419-457, 784-792`; `generation_preview_screen.dart:1824-1829` |
| m7 | В `GenerationRunResult.sentDocumentImageIds`/`imageResolveFailures` ничего не попадает: `CardsPartResult` не несёт `sentIds`, P-путь их не аккумулирует | minor | `card_generation_service.dart:304-316`; `cards_part_generator.dart:37-66, 117-142`; `generation_run.dart:281, 358, 459` |
| m8 | `KNOWN_LIMITATIONS` L282 устарел: утверждает, что P-путь не передаёт `documentImages` в `UnitCardsGenerator`; теперь передаёт. L290 не описывает потерю изображений у новых карточек resume. Документации GH-03/GH-04 (ADR/docs) нет | minor | `journal/KNOWN_LIMITATIONS.md:622, 630`; `generation_p_path.dart:477, 1177` |
| m9 | `prompt_only_cards_generator.dart` и `cards_part_generator.dart` не имеют прямых тестов; `UnitCardsGenerator` с `documentImagesByUnit` не тестируется | minor (test gap) | `test/unit/api/generation/unit_cards_generator_concurrency_test.dart:33` — единственное использование |
| m10 | Каталог и «Vision»-части в P-пути не сверяются: нет теста, что `withCatalogIds` в сервисе даёт те же id, что `_withDocumentImages` в раннере (при нескольких изображениях) | minor (test gap) | `generation_images.dart:26-31`; `generation_p_path.dart:453-458, 1540` |
| m11 | `ExtractionReport.toJson` и `ExtractionIntent.wishes` не используются (мёртвый код), extraction не проходит P8 (карточки без картинок — возможно, допустимо, но не зафиксировано) | minor | `extraction_report.dart:30-37`; `extraction_intent.dart:11-20`; `generation_p_path.dart:621-709` |
| m12 | Комментарии/документация расходятся с кодом: `_nearbyWork` «для Ответов не используется», хотя используется для любого блока без номера; `_headerPattern` может принять строку «Вопросы рассматриваются…» за заголовок | minor | `qa_extractor.dart:136-149, 230-304` |

---

## 2. Что действительно реализовано и проверено по коду

- **Ingestion изображений DOCX/PPTX/ODT/PDF-текста** на экране: `_AttachedFile.documentImages = outcome.document.images` (`generation_screen.dart:610-616`), сканы — `scan.documentImages()` (`:667-703`); запрос получает `_scanDocumentImages` (`:794-805`). Это закрывает C1 аудита для материального пути.
- **Канал изображений в генератор**: `RoundGenerationScope.unitDocumentImages` (`generation_p_path.dart:129-140, 160-164`), `UnitCardsGenerator.documentImagesByUnit` (`unit_cards_generator.dart:61, 81, 191-198`), `CardsPartGenerator.documentImages` → `GenerationRequest.documentImages` (`cards_part_generator.dart:68-79, 117-128`); сервис строит `<images>` и image-части (`card_generation_service.dart:189-205, 443-550`).
- **Разрешение id в байты для материального пути**: `_cardFromPayload` получает каталог `unitCatalogs[unitId]`, передаёт `imageIds` в `CardContentValidator` и вызывает `_withDocumentImages` (`generation_p_path.dart:505-511, 1538-1594`). `_withDocumentImages` раскладывает id по сторонам (`questionImageIds`/`answerImageIds`), неизвестные id просто пропускает (`:1583-1593`); байты берутся из `DocumentImage` (`_documentImageOf`, `:1597-1611`). Для одного изображения это подтверждено `generation_document_images_test.dart:65-105`.
- **Порядок id**: `withCatalogIds` присваивает `img1…imgN` по порядку списка (`generation_images.dart:26-31`); раннер строит `unitCatalogs` тем же порядком, что уходит в сервис (`generation_p_path.dart:446-458, 1177`), повторный `withCatalogIds` в `_cardFromPayload` идемпотентен. Для нескольких изображений это **не закреплено тестом** (m10), но по коду порядок детерминирован.
- **Extraction: детерминированность и дословность.** В `_runMaterials` extraction проверяется до роутера (`generation_p_path.dart:323-331`); модель не вызывается, карточки строятся из подстрок документа (`qa_extractor.dart:396-445`; `extraction_cards.dart:17-37`), LaTeX и длинные ответы не нормализуются/не режутся (тесты `extraction_cards_test.dart:11-55`); пары сортируются по `questionStart` (`qa_extractor.dart:206-208`); при нуле пар — `extractionNotFound` (`generation_p_path.dart:633-635, 659-661`).
- **Ошибка extractionNotFound доходит до UI по коду**: `GenerationErrorCode.extractionNotFound` (`generation_error.dart:107-110`) → `generationErrorCodeMessage` (`generation_error_message.dart:68-69`) → экран `generation_screen.dart:959-978`; ARB-строка есть (`app_ru.arb:1248-1251`), `generationReportExtraction` выводится в предпросмотре (`generation_preview_screen.dart:1824-1829`). Нет теста, который реально нажимает этот путь (M8).
- **Нет заглушек/фейковых «зелёных»**: новых TODO/`ignore:`/`Unimplemented` в GH-03/04-файлах нет; новые тесты на старом коде падали бы (функций не было). Ограничения — ниже.

---

## 3. GH-04: blocker-находки

### B1. Prompt-only/скан теряет байты и получает ложный `imageIdUnknown`

**Цепочка:**

1. В `_runWithoutTextMaterial` генератор получает `documentImages: request.documentImages` (`generation_p_path.dart:762-772`; `_generatorFor` — `:1161-1169`; `PromptOnlyCardsGenerator` передаёт их в `CardsPartGenerator`, `prompt_only_cards_generator.dart:25-32, 74-84`). Значит модель **видит** каталог `<images>` и может вернуть `imgN`.
2. При приёме карточки `onAccepted` вызывает `_cardFromPayload(card, unit: null, unitId: unitId)` **без** `documentImages` (`generation_p_path.dart:787-792`).
3. У `_cardFromPayload` параметр `documentImages` по умолчанию пустой (`:1534-1538`); `catalogIds` пуст (`:1540-1551`); `CardContentValidator._knownIds` трактует любой id как неизвестный: `imageIdUnknown` + id отбрасывается (`card_content_validator.dart:368-387`).
4. `_withDocumentImages` (`generation_p_path.dart:1572-1594`) не вызывается — байты не прикрепляются.
5. P8 видит `hasImages == false` и может искать внешнее изображение (`image_stage.dart:88-99`), т.е. возвращается GH04-06: вместо области скана — стоковое фото.

**Почему blocker:** DoD GH-04 явно «DOCX/PDF схема → каталог → `image_id` → байты в карточке». Для PDF-скана (а он идёт этой веткой, потому что `request.documents` пуст — `generation_screen.dart:307-325`, `generation_p_path.dart:280-289`) и для prompt-only с `documentImages` контракт не выполняется, причём потеря маскируется ложной пометкой «изображение не найдено».

**Тесты не ловят:** `generation_p_path_wiring_test.dart:140-156` передаёт для скана только `images` (без `documentImages`); `generation_document_images_test.dart:65-167` проверяет материальный путь. Ни одного теста с `PromptOnlyCardsGenerator`/`_runWithoutTextMaterial` + `documentImages` нет.

### B2. Каталог изображений не привязан к юниту; ограничение выбора документов не сужает изображения

**2.1. Для форматов без страниц «свои» = «все изображения файла».**
`_ownImagesOf` фильтрует только по `image.page` (`unit_document_images.dart:70-89`); `sectionIndex`/`charStart..charEnd` не используются (в файле нет `sectionIndex`). `UnitBuilder` ставит `pageFrom = pageTo = work.page` (`unit_builder.dart:92-93`), а секции DOCX/ODT/PPTX создаются без страницы (`docx_parser.dart:70`; `odt_parser.dart:70`; `pptx_parser.dart:58`), поэтому `pageFrom/pageTo == null` и в каталог **каждого** юнита файла попадают все его изображения (до `kMaxDocumentImagesPerUnit = 12`). У PPTX при этом `DocumentImage.page` = номер слайда (`pptx_parser.dart:114-122`), но `Unit.pageFrom` всё равно `null` — фильтр не срабатывает.

**2.2. Для PDF fallback «все изображения файла».**
Если страница юнита не имеет своих изображений, `filtered.isEmpty ? all` возвращает весь список файла (`unit_document_images.dart:85-88`). Текстовая страница 60-страничного PDF получает первые 12 картинок документа (включая чужие работы) — это не «правильная карточка».

**2.3. Ограничение выбора обходится.**
`documentImageCatalog = request.documentImages` (если непуст) — **все** изображения всех файлов, а не изображения выбранных `material.documents` (`generation_p_path.dart:436-449`). При `IntentResolver.status=resolved` материал — `documentsFromUnits` (`:1475-1482`), у которого изображения привязаны к выбранным юнитам по `sectionIndex`/диапазону (`unit_documents.dart:77-93`), но в генератор уходит неограниченный `request.documentImages`. Поэтому «только работа 5» для DOCX/PPTX сохраняет в каталоге картинки всех работ. `unit_document_images_test.dart` проверяет только один синтетический Unit и не использует `sectionIndex`; тест с `pageFrom=3, pageTo=4` (`:80-99`) конструирует состояние, которое `UnitBuilder` не создаёт (`pageFrom == pageTo`, `unit_builder.dart:92-93`), а fallback `filtered.isEmpty ? all` не покрыт.

**Следствие:** карточка юнита X может выбрать (и получить) рисунок юнита Y или другой работы. Каталог ниже 12 изображений выглядит валидным, поэтому ошибка не диагностируется. Это прямо противоречит цели «байты в правильную карточку» и аудиту GH-04 (T1, M1).

### B3. Смешанный запуск отбрасывает отдельные картинки и страницы скана (остаток GH04-03/B3)

- Ветка без текста включается только при `request.documents.isEmpty` (`generation_p_path.dart:280-289`).
- Если есть хотя бы один текстовый документ, генератор получает `attachments: request.images` (`:472-480`), но `UnitCardsGenerator` фильтрует их по `attachment.fileName == unit.fileName` (`unit_cards_generator.dart:187-190`).
- Отдельный JPG/PNG (`generation_screen.dart:568-590`) и страницы скана (`:667-703`) не создают `ParsedDocument`/`Unit`, поэтому ни один юнит не совпадает по имени — вложения не уходят ни в один запрос. `documentImages` скана могут попасть в каталог только эвристикой `_crossDocumentImagesOf` (B2/M4), сами страницы — нет.
- Опции «брать иллюстрации из файла B» нет: `GenerationRunRequest` не имеет `imageSource*` (`generation_run.dart:22-64`), UI её не показывает.

Это ровно блокер **GH04-03** из аудита (B3: «отдельный JPG/PNG выбрасывается в материальном пути»); GH-04 его не закрыл. Пользователь, приложивший текст и картинку-файл, получает карточки без картинки (или с чужой из P8), без ошибки.

---

## 4. GH-04: major/minor

### M4. Кросс-документные изображения — безусловная лексическая эвристика

`_crossDocumentImagesOf` добавляет к юниту изображения **других** файлов при пересечении ≥ `kMinCrossDocumentImageOverlap = 2` значимых слов подписи/контекста с текстом юнита (`unit_document_images.dart:11-16, 91-130`; слова — `[a-zа-яё0-9]{4,}` без короткого stop-list, `:132-186`). Свойства:

- нет пользовательской опции источника (аудит GH-04 M3/T5 требовал `imageSourceFileIds`/`imageSourceUnitIds`); изображения другого документа попадают в карточку без спроса;
- нет связи по разделу/работе/странице — только два общих слова; в двух разных лабораторных по электрике общие «напряжение», «двигатель» и т.п. дадут кросс-картинку;
- добавляются даже если у юнита уже есть свои изображения (порядок: свои, затем до 4 чужих, `:54-67`) — чужой файл может вытеснить полезные свои при лимите 12;
- комментарий «без угадывания» (`:22-25`) неверен: это именно эвристика.

Практический риск — «утечка» изображений чужого документа без смысловой разметки. Плюс `byFile` строится по `image.fileName`, а `fileName` не уникален (два файла с одинаковым именем/один файл дважды), поэтому границы документов размываются.

### M5. Предпросмотр плана дважды считает изображения (GH04-10)

Экран кладёт изображения и в `ParsedDocument.images`, и в `request.documentImages`: `..documentImages = outcome.document.images` (`generation_screen.dart:610-616`) и `_scanDocumentImages` (`:323-325`), затем `_currentPlanPreview` строит `GenerationRunRequest` с **обоими** (`:440-450`). `buildRunPlan` передаёт `documentImages` в builder (`generation_plan_entry.dart:124-129`), а `inventoryOf` складывает `parsed.images` + `extraByFile` без дедупликации (`generation_plan_builder.dart:100-121`). Итог: токены изображений, каталог и предупреждения «Подробнее» удваиваются; при близком к лимиту плане `planPreview.validity.isInvalid` (`generation_screen.dart:784-792`) может заблокировать запуск, хотя production-план (`build` без `documentImages`, `generation_p_path.dart:355-361`) валиден. Аудит GH-04 (GH04-10) предупреждал об этом; защиты/теста нет.

### M6. Resume: новые карточки без document images

`_resumeFromSnapshot` собирает `RoundGenerationScope` без `unitDocumentImages`/`documentImages` (`generation_p_path.dart:1008-1018`) и `_cardFromPayload` без каталога (`:1057-1061`). `request.documentImages` в resume игнорируется. Поэтому **новые** карточки незавершённого материального прогона после «Продолжить» не получают ни каталога `<images>`, ни байтов; комментарий `:1055-1056` и L290 описывают только восстановленные карточки. Теста на resume с изображениями нет.

### m7/m10. Провенанс и тесты порядка id

`GenerationResult.sentDocumentImageIds` строится сервисом (`card_generation_service.dart:304-316`), но `CardsPartResult` его не сохраняет (`cards_part_generator.dart:37-66`), поэтому `GenerationRunResult.sentDocumentImageIds`/`imageResolveFailures` остаются пустыми (`generation_run.dart:281, 358, 459`). Нельзя отличить «изображений не было» от «не отправлены/потеряны» (GH04-08). Порядок id между сервисом и разрешением по коду совпадает, но теста с несколькими изображениями нет: интеграционный фейк обходит `CardGenerationService`, а `caller.requests.first.documentImages` проверяется только по длине (`generation_document_images_test.dart:85-90`).

### m8. Документация

- `journal/KNOWN_LIMITATIONS.md:622` (L282) утверждает, что P-путь не передаёт `documentImages` в `UnitCardsGenerator`; в коде передаёт (`generation_p_path.dart:477, 1177`) — ограничение устарело и вводит в заблуждение.
- L290 (`:630`) не упоминает потерю изображений у **новых** карточек resume (M6).
- GH-03/04 не отражены в `journal/STATE.md`, ADR/docs; `docs/generation-pipeline.md` по-прежнему описывает старый путь (аудит GH-03-12). Для «ограничения задокументированы честно» этого недостаточно.

---

## 5. GH-03: blocker и majors

### B4. Extraction обходит strict wishes scope

`_runExtraction` фильтрует документы только по непустому тексту (`generation_p_path.dart:629-632`) и извлекает пары из **всех** документов (`:644-658`). Ни `parseWishesScope`, ни `scopeDocumentsForRun`, ни `wishesScopeNotFound` в этой ветке нет; `QaPair.workNumber` (`qa_extractor.dart:27-52`) нигде не используется для фильтрации. Для «извлеки дословно вопросы и ответы только по работе 5»:

- в обычной ветке ограничение проходит через роутер/`_legacyScope` (`generation_p_path.dart:1379-1520`), а предпросмотр — через `buildRunPlan`/`scopeDocumentsForRun` (`generation_plan_entry.dart:44-114`);
- в extraction вернутся пары всех работ; если работы 5 нет — ошибки не будет.

Это регрессия контракта ADR-060/061 («нельзя полагаться на текст пожеланий; ограничение — детерминированно»), а не только UX-недочёт. Тестов extraction+scope нет.

### M1. Extraction intent: false negatives → тихая генерация

`detectExtractionIntent` требует **одновременно** глагол, маркер дословности, «вопрос» и «ответ» (`extraction_intent.dart:58-67`); список глаголов не содержит `скопируй/копируй` (`:22-39`). Следствия:

- «Извлеки вопросы и ответы» (без «дословно») → `null` → обычная LLM-генерация (`generation_p_path.dart:323-331`).
- «Выпиши вопросы и ответы из методички» → `null`.
- «Скопируй вопросы и ответы дословно» → `null` (глагола нет в списке), хотя маркер дословности и Q&A есть.

Аудит GH-03 §6.1 задавал условие **OR** («извлеки/выпиши… **или** дословно…»); реализация строже и в этих случаях повторяет исходную жалобу «вместо извлечения — другие вопросы», но уже без какого-либо сигнала. Тесты закрепляют только позитивный сценарий с «без изменений» и негативы без «ответов» (`qa_extractor_test.dart:14-43`).

### M2. Extraction intent: false positives → чужие ответы или ложная ошибка

`_questionMarkers = ['вопрос']`, `_answerMarkers = ['ответ','решен']` проверяются через `lower.contains` (`extraction_intent.dart:53-65`); отрицания не разбираются. «Выпиши вопросы дословно, **ответы не нужны**» содержит все четыре маркера (`выпиши`, `дословно`, `вопрос`, `ответ` в «ответы») → extraction:

- если в документе есть блок ответов — вернутся ответы, которые пользователь просил не давать;
- если блока ответов нет — `extractionNotFound` вместо обычной генерации вопросов.

Аналогично «Выдели дословно ответы, вопросы не трогай». Тестов на отрицание нет; это прямой обход пользовательского запроса.

### M3. «Без номеров — по порядку» не реализовано; риск чужой работы

- `_itemPattern` требует число (`qa_extractor.dart:151-155`), `_itemsOf` создаёт `_Item` только из совпадений (`:306-315`); неразмеченный блок не даёт пунктов, `_blocksOf` его пропускает (`:280`). `_match`'s ветка «если нумерации нет — по порядку» (`:414-424`) **недостижима** для реальных item'ов, потому что у любого item есть `number`. Комментарий `:5-9` и тест «без номеров при равном числе» (`qa_extractor_test.dart:119-133`) описывают несуществующий путь: в тесте используются `1)`/`2)`, т.е. нумерация.
- `_worksCompatible` возвращает `true`, если номер работы известен только у одной стороны (`qa_extractor.dart:377-382`). Значит «Вопросы» без номера (и без номера работы рядом в 15 строках, `_nearbyWork` `:297-304`) склеятся с «Ответы к работе 2» по номерам пунктов. Ответ существует, но он **чужой** — фактически выдуманное сопоставление, которое тест `qa_extractor_test.dart:151-164` не покрывает (там номера есть у обеих сторон).

### m1. Resume обходит extraction intent

`GenerationPPathRunner.resume` (`generation_p_path.dart:877-938`) не вызывает `detectExtractionIntent`; UI `_resumeGeneration` передаёт текущие пожелания (`generation_screen.dart:1027-1040`). Если есть сохранённый материальный прогон и пользователь вводит extraction-пожелание, «Продолжить» продолжит старую LLM-генерацию, а не extraction. Узкий, но реальный путь «извлечение тихо ушло в генерацию».

### m2–m6. Прочие расхождения extraction

- `extractedUnitId(sourceFile, pair.number)` не включает `workNumber` (`extraction_cards.dart:40-41`): две пары разных работ с одинаковым номером получают одинаковый `unitId`; `GeneratedCard.unitId` — не уникальный идентификатор.
- `runStore.openRun` пишет `promptVersions: _promptVersions()` с `generating: gen-ru-v13` (`generation_p_path.dart:263-270, 1360-1371`) даже когда extraction не вызывает модель; `_saveJobMetricsBestEffort` в extraction не вызывается (`:621-709`).
- `generationErrorExtractionNotFound` сообщает «в файлах» (`app_ru.arb:1248-1251`), а ветка срабатывает и для prompt-only без файлов (`generation_p_path.dart:723-727`); UI-теста на точную строку нет (общий цикл `generation_error_message_test.dart:14-28` проверяет только непустоту).
- `GenerationFailureReason.extractionNotFound` (`generation_failure_reason.dart:74-75`) не выставляется ни одним `throw`; его ветка в `generation_failure_message.dart:43-44` недостижима.
- Extraction не добавляет `frontTooLong`/`backTooLong` (`extraction_cards.dart:1-6`), хотя A8.4 имеет такие коды; длинные тексты проходят без пометки, но и без обрезки — тест фиксирует только отсутствие обрезки.
- `ExtractionReport.toJson` (`extraction_report.dart:30-37`) и `ExtractionIntent.wishes` не используются; `extraction` в `GenerationReport` (`generation_report.dart:187, 400-401`) не попадает в персистентные метрики/диагностику.
- Предпросмотр до запуска не знает про extraction (M6 в таблице выше) и показывает обычный план.

---

## 6. Качество тестов

**Что хорошо.** Новые тесты не являются фиктивными: на старом коде они падали бы (функций/полей не было), проверяют поведение, а не реализацию:

- `qa_extractor_test.dart:46-97` сверяет `text.substring(start,end)` с `question`/`answer` — реальная проверка дословности и смещений; `:99-117` — LaTeX без нормализации; `:135-149` — лишние ответы; `:151-164` — разные работы; `:166-177` — нет блока ответов; `:179-192` — дубли номеров.
- `extraction_cards_test.dart:11-35` — LaTeX/порядок/`sourceExcerpt`; `:37-54` — длинный ответ не обрезан.
- `generation_extraction_p_path_test.dart:69-107` — ноль вызовов модели, точный порядок и `front`/`back`, `report.extraction`; `:109-138` — `extractionNotFound`; `:140-166` — обычные пожелания не перехвачены (хотя проверка слабая, см. ниже).
- `generation_document_images_test.dart:65-105` — сквозной материальный путь и байты в `questionImages`; `:107-143` — неизвестный id не превращается в картинку; `:145-167` — fallback каталога из документа. На старом коде 1-й и 3-й тесты падали бы.
- `unit_document_images_test.dart:60-78` — свои изображения и порядок; `:101-122` — позитивный/негативный кросс-док; `:124-136` — лимит.

**Чего тесты не проверяют (и это скрывает B1–B3, M4–M6):**

1. **Нет теста prompt-only/скана с `documentImages`**: `generation_p_path_wiring_test.dart:140-156` для скана передаёт только `images`; `PromptOnlyCardsGenerator` не имеет ни одного теста. B1 не был бы обнаружен CI.
2. **Нет изоляции юнитов**: один документ/один юнит (`generation_document_images_test.dart`); нет теста, что юнит A не получает изображения B, что было бы красно на текущем `_ownImagesOf`/`_crossDocumentImagesOf` для DOCX/PPTX (B2) и что каждый юнит получает только свои `unitImages` (mm).
3. **Нет проверки id-порядка**: фейк `_ImageCaller` обходит `CardGenerationService`, поэтому `withCatalogIds` не исполняется; тест смотрит только длину `caller.requests.first.documentImages` (`:85-90`). Не проверено и совпадение id между сервисом и `_withDocumentImages` (m10).
4. **Нет answer-стороны**: `question_image_ids` есть, `answer_image_ids` — нет; `_withDocumentImages` для ответа не проверен.
5. **Нет кросс-документного теста** через P-путь/`UnitCardsGenerator`: проверена только чистая функция; нет проверки лимита 4, отсутствия опции, «не добавлять, если свои есть».
6. **Нет resume/импорта**: resume с `documentImages` отсутствует; `DriftGenerationCardStore`/`media` для document-изображений не проверены.
7. **`unit_document_images_test.dart:80-99`** конструирует Unit с `pageFrom=3, pageTo=4` — `UnitBuilder` так не делает (`pageFrom == pageTo`), тест не воспроизводит production-состояние; fallback `filtered.isEmpty ? all` не покрыт.
8. **GH-03 scope/отрицания/неразмеченные**: нет тестов на «только работа 5» + extraction, на «ответы не нужны», на неразмеченный блок; нет теста, что extraction не добавляет `frontTooLong`. Тест `generation_extraction_p_path_test.dart:140-166` использует `throwsA(anything)` — пройдёт при любой ошибке, а проверка `caller.calls > 0` не доказывает отсутствие extraction-отчёта.
9. **UI `extractionNotFound`**: `generation_error_message_test.dart:14-28` проверяет только непустоту для всех кодов; нет теста экрана/сообщения, что `extractionNotFound` действительно виден пользователю.
10. **Нет теста на потерю `sentDocumentImageIds`/`imageResolveFailures`** (m7) и на дедупликацию предпросмотра (M5).

**Итог по тестам:** среднее качество: новые тесты поведенческие и RED-способные, но покрывают только «счастливый» материальный путь с одним документом/одним изображением и простой extraction. Основные риски GH-04 (правило «какой юнит — какая карточка», prompt-only/скан, смешанный запуск, resume, порядок id) и GH-03 (scope, отрицания, неразмеченные блоки) не закреплены. Это не «фиктивные» тесты, но контракт ими не доказан.

---

## 7. Evidence checked (файл:строка, реально прочитано)

- `lib/domain/generation/plan/unit_document_images.dart:9-16, 18-25, 26-68, 54-67, 70-89, 91-130, 132-186`
- `lib/domain/generation/plan/unit_builder.dart:26-106` (особенно 92-93)
- `lib/domain/generation/plan/unit_documents.dart:1-104` (особенно 77-93)
- `lib/domain/generation/document_image.dart:102-238`
- `lib/domain/text/document_structure.dart:250-309`
- `lib/api/parsers/docx_parser.dart:70`, `odt_parser.dart:70`, `pptx_parser.dart:58, 108-125`, `pdf_parser.dart:219`
- `lib/api/generation/generation_p_path.dart:120-168, 200-331, 436-458, 472-511, 540-614, 621-709, 711-869, 877-1061, 1157-1180, 1358-1371, 1486-1520, 1534-1611, 1741-1783, 1847-1880`
- `lib/api/generation/unit_cards_generator.dart:48-105, 112-199`
- `lib/api/generation/prompt_only_cards_generator.dart:22-84`
- `lib/api/generation/cards_part_generator.dart:21-151`
- `lib/api/generation/generation_images.dart:15-107`
- `lib/api/generation/card_generation_service.dart:150-322, 433-550`
- `lib/api/generation/card_content_validator.dart:260-355, 368-399`
- `lib/api/generation/generation_plan_builder.dart:95-205, 355-402`
- `lib/api/generation/generation_plan_entry.dart:27-134`
- `lib/domain/generation/generation_request.dart:13-98`
- `lib/domain/generation/generation_run.dart:22-101, 240-308, 474-481`
- `lib/domain/generation/generation_report.dart:150-208, 380-401, 474-518`
- `lib/domain/generation/generated_card.dart:90-120, 206-235, 299-318`
- `lib/domain/generation/generated_card_json.dart:30-130`
- `lib/domain/generation/source_anchor_text.dart:25-74`
- `lib/domain/generation/images/image_stage.dart:60-199`
- `lib/domain/generation/extraction/extraction_intent.dart:1-68`
- `lib/domain/generation/extraction/qa_extractor.dart:1-445`
- `lib/domain/generation/extraction/extraction_cards.dart:1-41`
- `lib/domain/generation/extraction/extraction_report.dart:1-37`
- `lib/domain/generation/generation_error.dart:75-118`
- `lib/domain/generation/generation_failure_reason.dart:60-110`
- `lib/ui/generation/generation_screen.dart:60-108, 290-325, 414-457, 540-711, 760-811, 825-1041`
- `lib/ui/generation/generation_error_message.dart:17-93`
- `lib/ui/generation/generation_failure_message.dart:8-46`
- `lib/ui/generation/generation_preview_screen.dart:1800-1839`
- `lib/l10n/app_ru.arb:1248-1251, 1560-1562`
- `lib/ui/state/app_providers.dart:500-549`
- `journal/KNOWN_LIMITATIONS.md:622, 630`
- `test/integration/generation_document_images_test.dart:23-219`
- `test/unit/domain/generation/plan/unit_document_images_test.dart:60-149`
- `test/unit/domain/generation/extraction/qa_extractor_test.dart:14-194`
- `test/unit/domain/generation/extraction/extraction_cards_test.dart:8-55`
- `test/integration/generation_extraction_p_path_test.dart:25-192`
- `test/integration/generation_p_path_wiring_test.dart:114-156`
- `test/unit/api/generation/image_catalog_test.dart:27-77`
- `test/unit/api/generation/card_generation_service_test.dart:1080-1140`
- `test/unit/api/generation/pdf_document_images_vision_test.dart:80-199`
- `test/unit/api/generation/generation_plan_builder_test.dart:145-219`
- `test/widget/generation/generation_plan_details_test.dart:234-275`
- `test/unit/ui/generation_error_message_test.dart:14-28`
- `test/integration/generation_plan_production_resume_test.dart:83-105` (scope/resume seam)
- `orchestration/audit/GH-03_AUDIT.md:102-173`; `orchestration/audit/GH-04_AUDIT.md:96-163`; `orchestration/ORCHESTRATOR_TASK_BOARD.md:11-12`

**Ограничение ревью:** тесты/analyze/format не запускались (запрет), поэтому утверждения о падении/зелёности — статический вывод из кода и тестов; фактическое исполнение не подтверждено.

---

## 8. Что исправить (в порядке приоритета)

1. **B1:** передать `documentImages` в `_cardFromPayload` для `_runWithoutTextMaterial` (`generation_p_path.dart:787-792`) — ровно как в материальном пути (`:505-511`), и закрепить тестом prompt-only/скан с `imgN` → `questionImages`/`answerImages`, без `imageIdUnknown`.
2. **B2:** строить каталог по **юниту**: `sectionIndex` + пересечение `charStart..charEnd` (`unit_documents.dart:77-93` — эталон), либо использовать `documentsFromUnits`/ограниченный `material.documents`; убрать fallback «все изображения файла»; для страниц PDF отфильтровывать по диапазону страниц юнита, а не по одной странице заголовка.
3. **B3:** в материальном запуске доставлять отдельные JPG/PNG и страницы сканов либо осознанной опцией `imageSource*` (с UI и диагностикой), либо как orphan-изображения к запросу; не фильтровать вложения по имени юнита для файлов без юнита.
4. **B4:** при extraction применять `scopeDocumentsForRun`/`WishesScope` до извлечения и `wishesScopeNotFound`, либо фильтровать пары по `QaPair.workNumber`; добавить тест «только работа 5».
5. **M1/M2:** расширить intent до контракта (OR глагол/дословность; `скопируй`; обработка отрицаний «не нужны», «без ответов») и добавить положительные/отрицательные тесты; не запускать extraction при сомнении — лучше явный вопрос/обычная генерация.
6. **M3:** реализовать разметку без номеров или удалить мёртвую ветку и исправить комментарий/тест; не сопоставлять работы при `workNumber == null` (или явно помечать `unpaired`).
7. **M4:** сделать кросс-документный источник опцией (или связывать по `sectionIndex`/номеру работы и порогу выше 2 общих слов), не добавлять чужие изображения юниту с собственными; задокументировать.
8. **M5:** не класть `ParsedDocument.images` одновременно в `documents` и `documentImages`; дедуплицировать `inventoryOf`; тест «counts до и после совпадают».
9. **M6:** в resume передавать `unitDocumentImages` из `request.documents`/снимка (или запретить resume для изображений с честной ошибкой); обновить L290.
10. **m1–m12:** добавить `extractionNotFound`-UI-тест, тест id-порядка, answer-стороны, `sentDocumentImageIds`, `frontTooLong`/`backTooLong`, `extractedUnitId` с workNumber, обновить KNOWN_LIMITATIONS/STATE/docs и убрать мёртвые `toJson`/`failureReason`-ветку.

---

## 9. Рекомендация

**REJECT.** GH-04 в текущем виде закрывает «картинка доходит до модели» для **одного** материального документа и одного изображения, но не выполняет контракт «байты в правильной карточке»: у юнитов без страниц каталог общий на файл (B2), prompt-only/скан теряет байты (B1), смешанный запуск выбрасывает отдельные картинки/сканы (B3), кросс-документные изображения добавляются без опции (M4). GH-03 детерминирован и дословен на простом сценарии, но обходит strict wishes scope (B4), имеет ложные срабатывания/пропуски intent (M1/M2) и не реализует заявленный порядок без номеров (M3). Нужна доработка и RED-тесты на перечисленные сценарии; после этого — повторное ревью. `documentsFromUnits` (`unit_documents.dart:77-93`) уже содержит правильный приём привязки изображения к юниту, который в GH-04 не использован.
