# Generation Harness TEZO — целевая архитектура и статус (P0)

**Дата:** 2026-12-07 · **Решение:** ADR-084 · **Аудит:** `orchestration/audit/GH-0*_AUDIT.md`
**Единственный production-путь:** P-путь (`PPathGenerationRunner` →
`GenerationPPathRunner`), ADR-070/ADR-075. Схема БД и SPEC не менялись.

## 1. Поток

```
GenerationRunRequest (документы с текстом и images, вложения, пожелания, заказ)
  → detectExtractionIntent(wishes)
      ├─ да → `extractQuestionAnswerPairs` по документам → карточки-пары (ноль LLM) → черновики → предпросмотр
      └─ нет → IntentResolver (юниты) → UnitBuilder (заголовки/страницы/офсеты)
           → QuotaPlanner (Σtarget == N) → unitDocumentImages (свои + кросс по смыслу)
           → GenerationRoundLoop (волны: квоты, добор ≥ остатка, перераспределение,
                частичный fewFacts, repair P6 drop-only)
           → CardAcceptancePipeline (схема → структура → answerInFront → provenance
                с imageIds → critic)
           → _withDocumentImages (image_id → байты стороны)
           → ImageStage P8 (внешний поиск, только если картинки нет)
           → GenerationReport (requested/accepted, причины остановки, materialCapacity,
                truncated/salvaged) → предпросмотр/диалог недобора → импорт
```

## 2. Ответственности Generation Harness и статус

| # | Ответственность | Реализация | Статус |
|---|---|---|---|
| 1 | Понимание запроса | `IntentResolver` (ADR-072) + `detectExtractionIntent` (ADR-084) | ✅ генерация/извлечение различимы |
| 2 | Роли документов | `ParsedDocument` (текст + `images`), юниты по файлам; extraction читает блоки вопросов/ответов | ✅ |
| 3 | Текстовая и визуальная информация | парсеры DOCX/PPTX/ODT/PDF + `DocumentImage`; экран поднимает `documentImages` | ✅ |
| 4 | Структура и provenance | `Unit.headingPath/pageFrom/pageTo/charStart..end`, `source_excerpt`, `SourceProvenanceStage` | ✅ |
| 5 | Управление контекстом | бюджеты D.1, материал — только свой юнит (`SelectedUnits`), каталог изображений юнита | ✅ |
| 6 | Планирование генерации | `GenerationPlanBuilder` + `quota_planner` (Σtarget == N), output batching | ✅ |
| 7 | Exact extraction | `extractQuestionAnswerPairs` + `_runExtraction`, обход `CardContentValidator` | ✅ (детерминированно) |
| 8 | Question-answer matching | по номерам/порядку, смещения, запрет выдуманного ответа; `extractionNotFound` | ✅ |
| 9 | Multimodal generation | `CardsPartGenerator.documentImages` → `<images>` + Vision-части сервиса | ✅ при наличии Vision у модели |
| 10 | Cross-document linking | `unitDocumentImages`: свои картинки + другие файлы по пересечению значимых слов | ✅ лексически (ограничение L261-класса) |
| 11 | Управление количеством | долг-цикл, `requestNextFor ≥ remaining`, перераспределение, `maxRoundsFor` | ✅ |
| 12 | Валидация | P5-конвейер + `imageIds` каталога + машинные `ShortfallKind` | ✅ |
| 13 | Retry и repair | expanded-retry, добор, часть квоты; P6 drop-only (`repairEnabled: false`, L271) | ⚠️ repair не включён (осознанно) |
| 14 | Сохранение состояния | P7-снимок генерации (ADR-076); extraction не резюмируется | ⚠️ extraction без resume |
| 15 | Финальная проверка | `GenerationReport`, сводка, диалог «создано меньше», R-гейты отчёта | ✅ |

## 3. Инварианты

1. `Σ квот == plannedCards` до первого запроса (P2), `accepted ≤ planned`.
2. Добор волны `request ≥ remaining`; цикл останавливается только по `done`,
   `exhaustedMaterial`, `maxRounds` (масштабируемый предохранитель) или
   `noProgress` (две волны без принятых карточек).
3. `GenerationReport.requested` — заказ пользователя; при `planned < requested`
   прогон не может быть `ready`.
4. Extraction: `front`/`back` — подстроки документа, `source_excerpt == front`,
   порядок документа; ответ не выдумывается.
5. Изображение документа: `image_id` разрешается только против каталога юнита;
   без каталога — `imageIdUnknown`, карточка без иллюстрации.
6. Лента: лист читает одну сторону; панель текста и изображение — соседи в
   `Column`; высота фото считается от реального хрома панели.

## 4. Тестовые точки (карта доказательств)

| Контракт | Тест |
|---|---|
| 50 → ровно 50; добор ≥ остатка; noProgress | `test/unit/domain/generation/acceptance/round_loop_exact_quantity_test.dart` |
| Честная причина `roundsExhausted`; `requestedCards` | `test/integration/generation_p_path_test.dart` (кейс run-p-3) |
| Лента: сторона листа, отсутствие перекрытия | `test/widget/review/feed_reader_side_test.dart`, `feed_media_geometry_test.dart`, `feed_geometry_test.dart` |
| Изображения документа → карточка | `test/integration/generation_document_images_test.dart` |
| Каталог по юниту и кросс-документность | `test/unit/domain/generation/plan/unit_document_images_test.dart` |
| Намерение/структура/дословность extraction | `test/unit/domain/generation/extraction/*`, `test/integration/generation_extraction_p_path_test.dart` |
| Extraction: честная ошибка | там же (`extractionNotFound`) |

## 5. Открытые ограничения

- Android runtime-проверка выполнена 2026-12-08: release APK на API 26–37 (12 уровней), Generation Harness — scripted-сервер на Android.
- Extraction: LLM-сопоставление не внедрялось (детерминированный режим);
  нестандартная нумерация/двухколоночная вёрстка может остаться несопоставленной.
- Extraction не персистится (P7) и не добавляет изображения к парам.
- Кросс-документная связь лексическая; семантика (эмбеддинги/модель) не
  добавлялась осознанно — модель не должна быть арбитром собственного охвата.
- P6 repair не включён (L271); восстанавливаемые карточки `fix` отбрасываются.
