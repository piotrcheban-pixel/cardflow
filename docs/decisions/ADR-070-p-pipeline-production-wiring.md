# ADR-070 — P-пайплайн в production: путь материала, флаги, границы

**Статус:** принято (2026-12-02, финальная интеграция P0–P9).
**Контекст:** P1–P9 (единицы, квоты, покрытие, цикл раундов, приёмка,
изображения, сводка) были реализованы и покрыты офлайн-тестами, но
production-путь материалов оставался старым: v3-фасад делал
`Understanding → Allocation → Batches → Replenish` (LLM-«понимание» документа
и старую раскладку), а P-классы жили отдельно (L264/L268/L269). Владелец
потребовал включить P-пайплайн по умолчанию и провести живой прогон.

## Решение

1. **Материал с текстом идёт P-путём.** `GenerationV3PathRunner` при
   `request.documents.isNotEmpty` вызывает `GenerationPPathRunner`:
   `scopeDocumentsForRun` → `GenerationPlanBuilder` (P1 `SelectedUnits`, P2
   `QuotaPlan`) → `CoverageState.fromUnits(plan.units)` (P3, единственный
   источник `<coverage>`) → `GenerationRoundLoop` (P4) →
   `buildStandardAcceptancePipeline` + `SourceProvenanceStage` (P5) →
   `ImageStage` (P8) → черновики прогона и `importRunCards`.
2. **Материал запроса — только юнит.** `UnitCardsGenerator` собирает
   сообщение из `SelectedUnits([unit])`; сборщик, принимающий документ целиком,
   в этом пути не вызывается. Поэтому текст другой работы физически не может
   попасть в запрос; `crossUnitLeak` приёмки — 0 (живой прогон).
3. **Один LLM-вызов на юнит.** Провайдер вызывается существующим
   production-сервисом `CardGenerationService` (промпт `gen-ru-v13`, канон
   A8.4, лестница ADR-021). Новый порт `PayloadCardCaller` отдаёт **сырые**
   карточки (`payloadSink`) до контентной нормализации: проверка происхождения
   видит цитату модели, а не уже обнулённую `GeneratedCard`.
4. **Принятое пишется по ходу.** `GenerationRoundLoop` получил
   `RoundAcceptedSink` (async): принятая карточка отдаётся до следующей волны и
   пишется в `card_drafts` (P4 → persistence). Импорт — существующий,
   одна транзакция.
5. **Квота юнита может быть больше одного ответа.** Генератор режет заказ
   юнита на части по `kRoundMaxCardsPerRequest` (15) и склеивает `UnitReply`;
   при обрыве ответа по лимиту вывода (`truncated`) — один повтор с
   `kRoundRetryOutputTokens` (32 768). Причина: рассуждающая модель тратит
   `max_tokens` до первого символа ответа.
6. **Дефолт — P-пайплайн.** `AppSettings.generationPathMode` по умолчанию
   `v3`; `auto` при неопределённом пороге N* тоже даёт `v3`. Legacy остаётся
   **ручным** переключением (fallback на случай отката).
7. **Prompt-only и сканы без текста остаются на прежнем v3-фасаде.** Там нет
   смысловых единиц P1 (тема — одна единица; скан — vision-части), поэтому
   Allocation-путь не удалён: он обслуживает эти два режима.
8. **Новые классы проводки** — `lib/api/generation/generation_p_path.dart`
   (`GenerationPPathRunner`), `lib/api/generation/unit_cards_generator.dart`
   (`UnitCardsGenerator`), `lib/api/generation/payload_card_caller.dart` (порт).

## Живой прогон (2026-12-02)

`test/fixtures/documents/lab_works_extract.txt`, «Только Работа №5», 50
карточек, `deepseek-flash` (полный отчёт — `journal/p9/live-run.md`):
**50 из 50** принято, `crossUnitLeak = 0`, 26/50 с картинкой (concrete 8,
abstract 29, none 13), 14 запросов, 137 200 вх. / 46 208 вых. токенов,
**$0,0966** при лимите $1,00; GC сохранил все 26 файлов, сирота ушла в
`media-quarantine/`.

## Найденные и исправленные дефекты

- Классификатор P8 после первого батча падал на `index` (второй батч несёт
  ключи 20..39, парсер ждал 0..N−1) — теперь `index` разрешается по ключу
  входной карточки (regression-тест).
- `maxOutputTokens` классификатора 4096 не хватало для батча 20 карточек —
  16 384 (production и живой тест).
- Ответ модели обрывался на квоте 13+ карточек при `max_tokens` из оценки
  320/карточку — оценка 700 + резерв 2048, повтор 32 768.
- «Работа №5» не находилась в методичке без строк «Лабораторная работа №N»
  — см. ADR-071.

## Границы (честно, не заглушками)

- ~~**P6-критик** не подключён: production-адаптера `CardCritic` нет; раунд
  починки в `UnitCardsGenerator` бросает `UnsupportedError`, а не молча
  объявляет материал исчерпанным (L268).~~ **Закрыто ADR-072 (2026-12-02):**
  `HttpCardCritic` + `CriticStage` в production, drop-only без repair; сбой
  критика — fail-open.
- **P7-снимок плана и «Продолжить»** в production-P-путь не подключены:
  `GenerationPPathRunner` пишет черновики и стадию прогона, но
  `DriftGenerationPlanStore`/`resume` не задействованы (L269).
- **Отмена** внутри P-цикла между HTTP-запросами не проверяется (как и у
  прежнего v3-пути); отмена до/после прогона работает через задание.
- Старый материалный путь v3-фасада больше не достижим из production, но
  оставлен как проверенный fallback для prompt-only/сканов; его удаление —
  отдельным срезом после замены этих режимов.
