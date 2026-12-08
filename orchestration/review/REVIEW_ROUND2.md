# GH-01…GH-04 — независимое ревью исправлений (round 2)

**Режим:** только чтение исходников, тестов и документации; тесты/analyze/сборки **не запускались**
(единственная запись — этот файл). Все утверждения ниже — по коду и тестам, не по пересказу task board.
**Дата:** 2026-12-08.
**Вердикт:** **ACCEPT WITH FIXES** — заявленные блокеры round 1 (P7-checkpoint на перераспределении,
спойлер/перекрытие ленты, scope пожеланий в extraction, prompt-only/скан без байтов) действительно
исправлены. Осталось 5 majors и пачка minor: часть исправлений не держится в **router-resolved** пути,
resume и на безномерных неравных списках; отчёт по-прежнему подменяет причину `noProgress`.

---

## 1. Findings (остаточное)

| # | Зона | Находка | Тяжесть |
|---|---|---|---|
| R1 | GH-02 | `noProgress` (две пустые волны без отказов и без `fewFacts`) в отчёте и сводке выдаётся за `exhaustedMaterial` → «в материале меньше фактов», хотя requestable-юниты остались. Плюс глобальный флаг `duplicates`/`truncated` перекрывает честный `exhaustedMaterial` другого юнита | **major** |
| R2 | GH-04 | «Unit-scoped» каталог по `sectionIndex`/char-диапазону не работает в router-resolved пути: юниты несут смещения **исходного** документа, а `unitDocumentImages` получает документ, **пересобранный** из выбранных юнитов. Фильтр не срабатывает → каждый юнит файла получает объединение изображений выбранных юнитов (для DOCX/ODT с `page = null` — через fallback `all`) | **major** |
| R3 | GH-04 | Resume: каталог строится только из `request.documentImages`; `request.documents[*].images` игнорируются, а юниты восстановлены со смещениями `0..len`. Для DOCX новые карточки после «Продолжить» вообще без изображений документа; при непустых `documentImages` (скан) каталог может подтянуть изображения **других работ** исходного файла | **major** |
| R4 | GH-03 | Безномерные списки: `_paragraphItems` присваивает пунктам номера, поэтому `_match` никогда не доходит до ветки «по порядку только при равном числе» и склеивает **неравные** списки по префиксу. Контракт `qa_extractor.dart:7-9` и ADR-084:114 («только при равном числе») не выполняется | **major** |
| R5 | GH-03 | Намерение extraction ложно срабатывает: глагол `собери` + «вопрос» + «ответ» ловит «Собери 20 карточек по вопросам и ответам» (обычная генерация молча уходит в extraction; prompt-only — в `extractionNotFound`). Отрицание разобрано только для ответов и в фиксированном порядке; «вопросы не трогай» и «не нужны ответы» не ловятся | **major** |
| r1 | GH-02 | `outOfScope` модели не попадает в отчёт вовсе: `_shortfallOf` спец-обрабатывает только `duplicates`; `ShortfallKind` для outOfScope нет | minor |
| r2 | GH-02 | Нет теста (и это прямое п. B1 прошлого ревью) на `onCheckpoint`/`saveRoundCheckpoint` с реальным `DriftGenerationPlanStore` при fewFacts-исчерпании; инвариант `acceptedByUnit ≤ quotaTarget` проверен только рассуждением по коду | minor (test gap) |
| r3 | GH-02 | Мёртвые механизмы: `QuotaLedger.exhaust` принимает неиспользуемый `excludeUnitIds`; `_exhaustUnits` считает shares, которые всегда пусты (`exhaust` не двигает остаток); `redistributionRequests/redistributedCards` всегда 0; `maxExpandedRetriesPerUnitPerEpisode`/`maxRedistributionsPerWave`/`maxGeneratorCallsPerWave` нигде не применяются (прошлый m1) | minor |
| r4 | GH-02 | `_acceptCard` не проверяет, что `recordAccepted` реально списал остаток (сейчас спасают гарды вызывающих мест); защитный ассерт отсутствует | note |
| r5 | GH-04 | Дублирование изображений в предпросмотре закрыто только на уровне экрана: `GenerationPlanBuilder.inventoryOf` по-прежнему складывает `parsed.images` + `documentImages` без дедупликации; тест на `request.documentImages` экрана отсутствует (прошлый M5) | minor |
| r6 | GH-04 | «Кросс-документность» — лексическая эвристика (2 слова), а комментарий `unit_document_images.dart:22-26` по-прежнему говорит «без угадывания»; `byFile` ключуется не уникальным `fileName` | minor |
| r7 | GH-04 | `KNOWN_LIMITATIONS.md:622` (L282) всё ещё утверждает, что P-путь не передаёт `documentImages` в `UnitCardsGenerator`, — это неверно (прошлый m8) | minor |
| r8 | GH-03 | Resume не проверяет extraction intent (`generation_p_path.dart:950-1008`), в отличие от run/без текста (`:324`, `:790`) — прошлый m1 не закрыт | minor |
| r9 | GH-03 | `extractedUnitId` учитывает работу, но не блок: два блока «Вопросы» одной работы с одинаковой нумерацией дают одинаковый `unitId` (`extraction_cards.dart:41-42`) | minor |
| r10 | GH-01 | Цель «Читать целиком» в коде действительно 44 (`feed_card_view.dart:823-832`), но **ни один тест не измеряет** `getSize ≥ 44` (рекомендация 1 прошлого ревью); риск тихой регрессии | minor (test gap) |
| r11 | GH-01 | `navRailRightFor` резервирует 48, а фактическая ширина `IconButton` масштабируется `AppAdaptive` до ~57 (`app_theme.dart:210-217`, `app_tokens.dart:43-51,76,805`); формульный тест идёт в test-окружении с factor 1 (`feed_geometry_test.dart:37-53`). На больших DPI зоны нажатия nav и прогресс-рейки пересекаются на ~1 px (визуально нет) | minor |
| r12 | GH-01 | Телефон: `cardRightFor = 48`, а зоне рейки нужно 52 → невидимая зона рейки перекрывает карточку на 4 px (`feed_theme.dart:61-62,84-91`; `feed_geometry_test.dart:55-66` проверяет только ≥44). Жестов у рейки нет, поэтому косметика; прошлый m5 не закрыт | minor |
| r13 | GH-01 | `_faceHeader` по-прежнему кладёт индекс 62 px в строку 44 px (`feed_theme.dart:342-349`, `feed_card_view.dart:458-473`) — прошлый m11 | note |

---

## 2. GH-02: что действительно исправлено

Проверено по коду (без запуска):

- **Переноса остатка нет.** `QuotaLedger.exhaust` только обнуляет `activeTargetByUnit`, `remainingByUnit`
  не трогает (`quota_ledger.dart:138-158`); тест `quota_ledger_test.dart:94-132`,
  `round_loop_exact_quantity_test.dart:195-226` (A=20/B=30 → принято 38, долг 12, `redistributedCards == 0`).
- **`acceptedByUnit ≤ quotaTarget` держится по построению** на run: приём ограничен `requested`/`remaining`
  (`round_loop.dart:1024-1029`), `recordAccepted` клампит (`quota_ledger.dart:124-136`), передача остатка
  удалена. Checkpoint/resume: `remaining = quotaTarget − quotaDone` (`round_loop.dart:612-617`),
  `_validateResume` требует `quotaDone == числу карточек` и `quotaDone ≤ quotaTarget` (`:672-687`),
  store запрещает `accepted > target` (`drift_generation_plan_store.dart:533-541`). Target в БД не
  переписывается ни в одном пути (`generationPlanUnits).write` — только `quotaDone/status/attempt/...`,
  `:552-574`).
- **`exhaustedMaterial` — только при отсутствии requestable** (`round_loop.dart:484-488,529-534`);
  `fewFacts`-серия не сбрасывается карточками (`:1315-1326`).
- **Дубли/outOfScope не освобождают квоту на уровне юнита:** `fewFacts = … result.shortfall == fewFacts`
  в обоих генераторах (`unit_cards_generator.dart:226-233`, `prompt_only_cards_generator.dart:114-122`);
  `_updateStreaks` смотрит только булев `fewFacts` (`round_loop.dart:1310-1329`).
- **Первая пустая волна повторяется один раз:** `stalledWaves` (`round_loop.dart:536-550`),
  тест `round_loop_exact_quantity_test.dart:255-278` (2 запроса, `noProgress`, `exhaustedUnits` пуст).
- **`roundsExhausted` важнее `materialCapacity`:** явные причины проверяются до оценки ёмкости
  (`generation_result_summary.dart:143-154`); тесты `generation_result_summary_test.dart:332-373`
  (roundsExhausted/truncated + capacity 40 → `incomplete`), `generation_p_path_test.dart:188-225`.
- Документация: `ADR-084:34-58`, шапка `round_loop.dart:1-8` приведены к «честному долгу».

### R1. Отчёт/сводка всё ещё подменяют причину

1. `noProgress` достижим **только** когда requestable-юниты есть: проверки `round_loop.dart:485-488`
   и `:531-534` останавливают раньше с `exhaustedMaterial`. Значит `noProgress` доказывает лишь
   «два одинаковых запроса дали 0 принятых», а не исчерпание материала.
2. `generation_p_path.dart:1896-1899` при пустом `rejectedByReason` отдаёт
   `ReplenishStopReason.exhaustedMaterial`; `:1919-1925` — `ShortfallKind.exhaustedMaterial`.
3. `GenerationResultSummary._materialLimited` видит `exhaustedMaterial` в `verdict.reasons`
   (`generation_result_summary.dart:131-138`) → исход `fewFacts` (`:78-79`) → ARB
   `generationResultSummaryFewFacts` «в материале меньше фактов, чем нужно» (`app_ru.arb:2226`).
4. Сценарий уже воспроизводится тестом, но не проверяется: `generation_p_path_wiring_test.dart:100-112`
   (1 карточка, затем две пустые валидные выдачи → отчёт `exhaustedMaterial`), ассертов на причину нет.
   `round_loop_exact_quantity_test.dart:255-278` проверяет только доменный `stopReason`.
5. Вторая половина той же болезни — глобальные флаги: `duplicatesReported` берётся по всему прогону
   (`generation_p_path.dart:1799-1801`, `:1929-1933`), поэтому `duplicates` одного юнита переименует
   честный `exhaustedMaterial` другого; `truncatedChunks` (`:1926-1929`) — так же. Привязки к
   «виновному» юниту нет; тест на смешанный случай отсутствует.
6. `outOfScope` вообще не маппится: `:1929-1933` знает только duplicates; `ShortfallKind` для outOfScope
   нет (`generation_ledger.dart:38-66`), хотя счётчик пишется (`round_loop.dart:963-967`).

ADR-084:55 фиксирует `noProgress → validationRejects/exhaustedMaterial`, то есть спека это **разрешает**;
но тогда заявление «причина недобора — по фактической остановке» (`generation_p_path.dart:1791-1793`)
и требование GH-02 «не подменять причину» не выполнены. Это решение нужно либо изменить (новый
`ShortfallKind.noProgress`/`emptyReply`), либо честно записать в ограничения.

### r2/r3. Тест-дыры и мёртвые предохранители

- `round_loop_progress_test.dart:69-143` пишет checkpoint только при `accepted ≤ target`;
  `drift_generation_plan_store_test.dart:1013-1063` — тоже. Сценария «fewFacts-исчерпание + реальный
  store + `loadSnapshot/resume` не бросает» нет (прямая рекомендация прошлого B1).
- `quota_ledger.dart:147-158`: параметр `excludeUnitIds` не читается; `round_loop.dart:1334-1363`:
  shares всегда пуст → `redistributionRequests/redistributedCards` (`:830-877, :1398-1399`) навсегда 0;
  константы `:308-318` не применяются (прошлый m1 не закрыт). Возврат `_processReply`
  (`:976-1091`) нигде не используется.

---

## 3. GH-04: что исправлено и что нет

**Исправлено (проверено по коду и тестам):**

- **Prompt-only/скан получает каталог при приёме:** `_runWithoutTextMaterial` передаёт
  `promptOnlyCatalog` в `_cardFromPayload` (`generation_p_path.dart:848-865`), id разрешаются в байты
  (`_withDocumentImages`, `:1668-1690`); тест `generation_document_images_test.dart:145-176`.
- **Orphan JPG/PNG попадают в каталог каждого юнита:** `generation_p_path.dart:460-493`;
  тест `generation_document_images_test.dart:229-268`.
- **Порядок id совпадает:** каталог у модели и при приёме — один и тот же список; `withCatalogIds`
  идемпотентна по индексу (`generation_images.dart:25-31`), двойное применение в `_cardFromPayload`
  (`:1636`) не меняет id ни в run (`unitCatalogs` из того же `unitImages`), ни в prompt-only
  (`:848`), ни в resume (`:1065-1070`).
- **Экран больше не дублирует doc.images:** `documentImages: _scanDocumentImages` в run/preview/resume
  (`generation_screen.dart:443-445,794,1030`), а `_scanDocumentImages` — только регионы сканов
  (`:323-325`). Предпросмотр строит inventory из `parsed.images` + сканов, без двойного счёта.

**R2. Unit-scoped каталог не держится в router-resolved пути.** Цепочка:

1. `_selectUnits` при `status=resolved` и `selected < all` отдаёт `documentsFromUnits(...)`
   (`generation_p_path.dart:1571-1578`), который **пересобирает** текст и секции со смещениями
   нового буфера (`unit_documents.dart:56-104`).
2. `GenerationPlanBuilder` при переданных `units` их не пересобирает (`generation_plan_builder.dart:193-194,254`),
   поэтому `plan.units` — юниты с `charStart/charEnd` **исходного** документа (`unit_builder.dart:92-99`).
3. `unitDocumentImages(units: units.units, …, documents: material.documents)`
   (`generation_p_path.dart:447-459`) сравнивает новые `section.start/end` со **старыми** offset'ами
   (`unit_document_images.dart:105-129`) → совпадения нет; для DOCX/ODT `pageFrom/pageTo == null`
   (страниц нет) → fallback `filtered.isEmpty ? all` (`:91-102`) отдаёт **все** изображения файла,
   т.е. всех выбранных юнитов. Для PDF/PPTX спасает страничный фильтр, но и он опирается на
   `pageFrom == pageTo == work.page` (`unit_builder.dart:92-93`).
4. Следствие: юнит получает рисунок соседнего юнита (или объединение до 12) — ровно остаток B2
   round 1 («карточка юнита X может получить рисунок юнита Y»). Чужих **работ** каталог уже не
   содержит (documentsFromUnits заранее отфильтровал изображения по выбранным юнитам, `unit_documents.dart:77-93`) —
   поэтому это major, а не blocker.
5. Тесты не ловят: `unit_document_images_test.dart:142-184` строит юниты и документ в одной системе
   координат; `generation_document_images_test.dart` идёт без пожеланий → роутер не вызывается,
   документы исходные (выравнивание есть). Теста router-resolved + несколько юнитов + изображения нет.

**R3. Resume.** `_resumeFromSnapshot` строит `resumeUnitImages` только при непустых
`request.documentImages` (`generation_p_path.dart:1051-1070`), а юниты восстанавливает с
`charStart: 0, charEnd: saved.text.length` (`:1031-1044`); `request.documents` (а экран их передаёт —
`generation_screen.dart:1028-1030`) не используются. Следствия:

- DOCX/PPTX resume: `documentImages` у экрана пуст (он передаёт только сканы) → каталог пуст →
  **новые** карточки после «Продолжить» без изображений документа. Это противоречит ADR-084:125-126
  («новые карточки resume получают изображения из текущего запроса») и комментарию
  `generation_p_path.dart:1051-1053`.
- Смешанный resume (скан + DOCX): `_ownImagesOf` берёт `document.images` **полного** исходного
  документа (`unit_document_images.dart:81-84`), а пересобранные offset'ы не совпадают → в каталог
  юнита работы 5 могут попасть изображения первых работ файла (страницы/секции совпадут по
  `0..len`). Это уже утечка вне scope, хотя и на узком пути.
- Тест resume с documentImages отсутствует (`generation_document_images_test.dart` — только run).

**r5/r6/r7.** `generation_plan_builder.dart:106-121` по-прежнему конкатенирует `parsed.images` и
`documentImages` без дедупликации (`generation_plan_entry.dart:124-128`); экран больше не подаёт
doc.images, но API-контракт и тест не защищают от возврата (прошлый M5). `KNOWN_LIMITATIONS.md:622`
(L282) — фактически ложное ограничение.

---

## 4. GH-03: исправления и остаток

**Исправлено:** scope по работе (`extractionWorkScope` + фильтр пар, `generation_p_path.dart:689-728`;
тесты `generation_extraction_p_path_test.dart:140-183`), намерение без обязательной «дословности»
(+`выпиши/скопируй`, `extraction_intent.dart:25-44,87-100`; тесты `qa_extractor_test.dart:44-53`),
отрицание ответов для базовых формулировок (`:46-53,95`; тест `:55-60`), безномерные абзацы
(`_paragraphItems`, `qa_extractor.dart:306-320,393-420`; тест `:143-159`), id пары с номером работы
(`extraction_cards.dart:41-42`).

**R4.** `_itemsOf` при отсутствии номеров создаёт `_Item` с номерами 1..N (`:407-414`), поэтому
`_match` всегда идёт в числовую ветку (`:444-451`); ветка «равное число пунктов» (`:452-462`)
недостижима. Для неравных списков пары берутся по префиксу: например, «Ответы» +
вводная строка отдельным абзацем сдвигают все ответы на 1 — ответы склеиваются с **чужими**
вопросами. Шапка файла (`:7-9`) и ADR-084:114 обещают «только при равном числе» — код этого не делает.
Тест только для равного числа (`qa_extractor_test.dart:143-159`).

**R5.** `_extractVerbs` содержит `собери` (`extraction_intent.dart:40`), поэтому
`detectExtractionIntent('Собери 20 карточек по вопросам и ответам')` → не null: обычная генерация
молча уходит в extraction, а при пустом `documents` — в `extractionNotFound`
(`generation_p_path.dart:788-794`). Негативный тест использует «Сделай…» (`qa_extractor_test.dart:22-34`),
случай «Собери…карточки» не покрыт. Отрицание разобрано только по ответам и фиксированными фразами:
«не нужны ответы» (обратный порядок), «ответы не требуются», «вопросы не трогай» не ловятся
(`extraction_intent.dart:46-53,95-96`); прошлый M2 закрыт частично.

**r8/r9.** Resume не проверяет intent (`generation_p_path.dart:950-1008`); `extractedUnitId` не
учитывает блок вопросов — два блока одной работы с одинаковой нумерацией дают одинаковый id
(`extraction_cards.dart:41-42`), `unitId` перестаёт быть уникальным (прошлый m2 закрыт лишь для
разных работ).

---

## 5. GH-01: проверка заявленного

- **Цель «Читать целиком» ≥44.** `SizedBox(height: FeedTheme.minTouchTarget)` вокруг `TextButton.icon`,
  `minimumSize: Size(0, 44)`, без `visualDensity.compact`/`tapTargetSize.shrinkWrap`
  (`feed_card_view.dart:823-832`); тема — `VisualDensity.standard` (`app_theme.dart:90`), локальный
  стиль перекрывает тему. По коду цель 44 по высоте и заведомо >44 по ширине (иконка+подпись).
  **Но теста размера нет** — `feed_read_full_test.dart` только `find/tap` (`:60-61,97-113`),
  рекомендация 1 прошлого ревью не выполнена (r10).
- **Nav rail не пересекает прогресс-рейку на ≥1200.** `navRailRightFor` = `gutter − 44 − 48 − 16`,
  `railRightFor` = `gutter − 52` (`feed_theme.dart:72-91`); тест формул `feed_geometry_test.dart:37-53`
  (1200/1280/1536 — зазор 8; 1000/1024/1100 — nav null). Экран использует ровно эти функции
  (`feed_session_screen.dart:453-481`). Оговорка r11: фактическая ширина `_FeedNavRail` не задана
  (`:512-558`) и равна min-size `IconButton`, который масштабируется `AppAdaptive` до ~57 px
  (`app_theme.dart:210-217`; `app_tokens.dart:43-51,76,805`), а резерв — 48; на больших DPI зоны
  нажатия пересекаются на ~1 px (визуальные точки рейки — 6–10 px по центру 44 px, `feed_progress_rail.dart:54-56,112-139`).
  Формульный тест этого не видит (в тестах factor = 1, `app_tokens.dart:61,72`).
- **Parity-тест обновлён под читаемость.** Телефонный инвариант усилен 0.85→1.1 относительно
  `ClassicStudyCard` (`card_image_parity_test.dart:113-137`), длинный вопрос проверяет
  «фото видно + тексту ≥3 строк + нет пересечения» (`:140-169`), десктоп — отдельный тест (`:171-…`);
  ослаблений старых ассертов нет (diff содержит усиление).
- Остаточные мелочи: телефонная зона рейки перекрывает карточку на 4 px (r12), индекс 62 px в строке
  44 px (r13), комментарий `feed_theme.dart:60,88` «44 px рейки + зазор 4/8 px» не соответствует
  фактическим 1 px зазора на широких окнах и −4 px на телефоне.

---

## 6. Тесты: качество и пробелы

**Хорошо.** Новые тесты поведенческие и на старом коде падали бы: exact 50→50 с волнами
(`round_loop_exact_quantity_test.dart:119-139`), `requestNextFor ≥ remaining` (`:141-160`),
fewFacts-повтор/исчерпание с честным долгом (`:195-226`), «первая пустая волна повторяется»
(`:255-278`), дубли не исчерпывают (`:280-312`), per-unit квоты без превышения target
(`round_loop_test.dart:366-407`), `roundsExhausted` вместо `exhaustedMaterial`
(`generation_p_path_test.dart:188-225`), prompt-only/скан-байты, порядок id, orphan-картинка
(`generation_document_images_test.dart`), work-scope extraction (`generation_extraction_p_path_test.dart`),
rect-инвариант «Свой чужой» в extraction (`qa_extractor_test.dart:193-206`), phone parity ≥1.1
(`card_image_parity_test.dart:113-137`). Старые тесты не ослаблены; изменённые ожидания
(`round_loop_test.dart:366-407,445-481`, `:514-543`) соответствуют новой семантике честного долга.

**Не покрыто (существенно).**

1. P7-store + fewFacts-исчерпание: `acceptedByUnit ≤ quotaTarget` на реальном
   `saveRoundCheckpoint`/`saveRound` не проверяется (B1-рекомендация round 1).
2. Отчёт/сводка для `noProgress` без отказов (R1) — проверяется только доменный `stopReason`.
3. Тест «дубли не дают exhaustedMaterial» (`round_loop_exact_quantity_test.dart:280-312`) отдаёт
   по 3 карточки за волну и проверяет только `stopReason == maxRounds`; сценарий «0 карточек +
   duplicates» и отчётный маппинг не покрыты.
4. `outOfScope` — только парсинг (`card_schema_test.dart:271-278`), ни домена, ни отчёта.
5. Router-resolved путь + документ с изображениями и несколько юнитов (R2); resume с изображениями (R3).
6. Безномерные списки с **разным** числом пунктов (R4); «Собери карточки по вопросам и ответам» (R5);
   resume и extraction intent.
7. End-to-end truncated/salvaged из part → UnitReply → RoundResult → RunResult; prompt-only
   часть-цикл с частичным ответом (прошлые m6/m7). `salvagedCards` проверяется только на уровне
   сервиса (`generation_truncation_task04_test.dart`) и в виджете.
8. Размер цели «Читать целиком» ≥44 и реальные прямоугольники nav/рейки (`getRect`, не формулы) — r10/r11.

---

## 7. Ложные/устаревшие утверждения (file:line)

- `generation_p_path.dart:1791-1793` — «причина недобора по фактической остановке»: для `noProgress`
  без отказов и для глобальных duplicates/truncated это не так (R1).
- `ADR-084:125-126` — «новые карточки resume получают изображения из текущего запроса»: для DOCX
  resume не получают (R3); `generation_p_path.dart:1051-1053` повторяет то же.
- `qa_extractor.dart:7-9` и `ADR-084:114` — «без номеров — по порядку только при равном числе»:
  код сопоставляет префикс при любом числе (R4).
- `unit_document_images.dart:22-26` — «без угадывания»: кросс-документная связь — 2 общих слова.
- `KNOWN_LIMITATIONS.md:622` (L282) — P-путь якобы не передаёт `documentImages` в
  `UnitCardsGenerator`; передаёт (`generation_p_path.dart:1272-1274`, `unit_cards_generator.dart:197-198`).
- `docs/analysis/generation-baseline.md:347` — `maxRounds = 2` (устарело, прошлый m3).
- `round_result.dart:15-18` — «причина недобора — отказы/исчерпание»: `noProgress` бывает от
  транзиентного пустого ответа без отказов.
- `feed_theme.dart:60,88` — «44 px рейки + зазор 4/8 px»: фактически зазор 1 px на ≥600 и перекрытие
  невидимой зоны на телефоне.
- `ADR-084:55` — сам фиксирует подмену `noProgress → exhaustedMaterial`; конфликт с заявлением
  «exhaustedMaterial ставится при отсутствии requestable» нужно решить явно.

---

## 8. Ограничения ревью

- Тесты, `flutter analyze`, сборки **не запускались**; выводы о поведении Material/виджетов — по коду
  и формулам (FVM SDK не перепроверялся в этой сессии). Состояние инварианта `acceptedByUnit ≤ quotaTarget`
  доказано рассуждением по всем трём путям (run/checkpoint/resume), но не подтверждено исполнением.
- Git-история в дереве смешана (большой незакоммиченный слой), поэтому «до/после» отдельной строки
  не восстанавливалось; сравнение — с кодом, который реально лежит в рабочем дереве.

---

## 9. Рекомендация (по приоритету)

1. **R1:** ввести `ShortfallKind.noProgress`/`emptyReply` (или `RoundStopReason`-специфичный маппинг)
   и заменить глобальные `duplicatesReported`/`truncatedChunks` на атрибуцию по юниту; добавить тест
   «две пустые валидные выдачи → incomplete, а не fewFacts» на уровне `GenerationResultSummary`.
2. **R2:** либо передавать в `unitDocumentImages` **исходные** `request.documents` для юнитов с
   исходными смещениями, либо пересобирать юниты из `material.documents`; добавить тест
   «router-resolved DOCX, 2 юнита, 2 изображения» на раздельность каталогов.
3. **R3:** строить resume-каталог и из `request.documents[*].images`, и из `request.documentImages`,
   совместив с восстановленными юнитами (пересчитать смещения или scoping по sectionIndex);
   тест resume с изображениями.
4. **R4:** не присваивать номера абзацам (либо флаг `syntheticNumber`) и включать порядковую ветку
   только при равном числе; тест на неравные безномерные списки.
5. **R5:** убрать `собери` из глаголов либо добавить анти-маркер «карточк(и)»; расширить отрицания
   и порядок слов, добавить тест «Собери 20 карточек по вопросам и ответам» → обычная генерация.
6. **r2/r10:** добавить интеграционный тест P7 + fewFacts и widget-тест `getSize ≥ 44` для
   «Читать целиком»; **r7/r5:** обновить L282 и добавить guard на дублирование `documentImages`.
