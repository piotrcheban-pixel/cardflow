# S2-R2 · Реализация упаковки юнитов (MVP этап 1)

**Статус:** MVP этап 1 реализован и зелёный на целевом наборе тестов; `flutter analyze` — 0 issues.
**Ветка:** `main @ fbbae9c0` (без коммитов, общее дерево).
**Цель S2 live ≤ 20 вызовов этой задачей не достигается и не заявляется:** этап 1 упаковывает **карточки** (83 → 10 на S2 offline), но критик по-прежнему идёт порцией на юнит (41 из 51 вызова). Упаковка критика — этап 2 (`S2-R3`, `S2-R2-plan.md` §6.4), вне MVP. Offline-факт этапа 1: S2 **125 → 51** вызов, S0 **70 → 41**, S1 **5 → 5** (байт-в-байт).

---

## 1. Что изменено

| # | Файл | Что именно | Строк (суть) |
|---|---|---|---|
| 1 | `lib/domain/generation/acceptance/provenance_stage.dart` | Приватный `_matches` вынесен в **публичный** `excerptMatchesUnit(excerpt, unitText)`; `evaluate` вызывает его же. Поведение стадии не менялось (табличный тест эквивалентности). | +34/−8 |
| 2 | `lib/domain/generation/plan/unit_pack.dart` **новый** | `UnitPackLimits` (`kPackMaxCards=8`, `kPackMaxUnits=8`, `kPackMaxMaterialTokens=6000`, `kPackMinUnits=2`), `UnitPack`, `planUnitPacks(...)` по §5.1, `routePackReply(...)` по §5.3 (монотонный курсор, `unrouted`/`orderViolations`/`overQuotaDropped`), `PackRoutingResult`. Чистый домен: без Flutter/сети. | 321 |
| 3 | `lib/domain/generation/generation_request.dart` | `GenerationUnitQuota(unitId, cards)` + поле `GenerationRequest.unitQuotas` (по умолчанию `const []`). | +28 |
| 4 | `lib/api/generation/generation_prompt.dart` | Параметр `unitQuotas` в `buildGenerationUserContent`/`…FromUnits`, рендер блока `<units>` в хвосте `<task>` **сразу после `<cards>`**, только при ≥ 2 юнитах. Пустой список / 1 юнит → **байт-в-байт** прежний промпт. | +40 |
| 5 | `lib/api/generation/cards_part_generator.dart` | Необязательный `unitQuotas` у `CardsPartGenerator.generate` → в `GenerationRequest`; старые вызовы не меняются. | +8 (остальной diff файла — R3-2) |
| 6 | `lib/api/generation/card_generation_service.dart` | Проброс `unitQuotas: request.unitQuotas` в сборщик user-content. | +1 |
| 7 | `lib/api/generation/unit_cards_generator.dart` | Публичный `generateSingleUnit(UnitCardRequest)` — одиночный путь пака байт-в-байт прежний, счётчики те же. | +17 |
| 8 | `lib/api/generation/packed_unit_cards_generator.dart` **новый** | `PackedUnitCardsGenerator implements GenerationRoundGenerator`: воркер-пул паков (`concurrency`, прод 3), пак из 1 юнита (и запрос без паков) делегирует старому `UnitCardsGenerator`, отказ при `repairItems`; материалы/outline — `SelectedUnits(pack)`, `<coverage>` пака с метками юнитов и бюджетом `2×1200`; `<units>` через `GenerationUnitQuota`; сборка `UnitReply` на каждый юнит, `fewFacts` по §5.4 (`packSaidFewFacts && packUnderDelivered && routed.isEmpty`), `shortfallReason=null` (GH-02), `truncatedChunks`/`salvagedCards` ровно один раз на пак (первый юнит); геттеры `usage/httpCalls/returnedCards/returnedByUnit/packs/unroutedCards/orderViolations/overQuotaDropped/packUnsafe`; предохранитель `unrouted/packCards > 0.35` на первых 2 паках → остаток по одному юниту. | 364 |
| 9 | `lib/api/generation/generation_p_path.dart` | `GenerationPPathRunner.unitPacking: UnitPackLimits?` — **прод-дефолт `const UnitPackLimits()`** (включено), `null` — откат; `_generatorFor` выбирает `PackedUnitCardsGenerator` (prompt-only и `generatorFactory` — без изменений); ветка в `_GenerationStats.of` (паки/маршрутизация); строка журнала `_auditPacking` (`packs/unrouted/orderViolations/overQuotaDropped/packUnsafe`, warning при `packUnsafe`). | ~120 (остальной diff — R3/R1) |
| 10 | `tool/orch3/cost_bench/scripted_transport.dart` | Запись вызова: `unit_ids` (все `## [id]`) + `pack_size`; ответ на `<units>` — блоками по квотам, факты из текста **своего** юнита, курсор на юнит; для паков снимаются переносы (иначе цитата строки с висящим дефисом не находится провенансом — реальная модель так не цитирует). Одиночный путь не изменён (S1 байт-в-байт). | ~130 |
| 11 | `tool/orch3/cost_bench/bench.dart` | `CB_PACK` (0/1, дефолт — прод: включено), `CB_PACK_UNITS`, `CB_PACK_CARDS`, `CB_PACK_MATERIAL`; проброс `unitPacking` в раннер; `summary.pack` (limits/packs/unrouted/order_violations/over_quota_dropped/pack_unsafe/multi_unit_calls); `cards_calls_per_unit` по `unit_ids`, а не по первому юниту; pack-поля в `summary.csv`. | ~110 |
| 12 | `test/orch3/cost_bench_smoke_test.dart` | Проброс `CB_PACK*` через `--dart-define` в `BenchConfig` (стенд-точка входа). | +30 |
| 13 | `test/helpers/generation_fakes.dart` | `FakePayloadCardCaller` + `payloadCallResult` — фейк по образцу production `CardGenerationService` (сырые payload-ы в `payloadSink`). | +77 |
| 14 | Тесты (новые) | `unit_pack_test` (13), `unit_pack_routing_test` (9), `generation_prompt_units_test` (5), `packed_unit_cards_generator_test` (7), `generation_p_path_pack_test` (2), расширение `provenance_stage_test` (+6). | 6 файлов |
| 15 | `test/integration/generation_p_path_test.dart`, `…intent_test.dart` | Два кейса с фейком, который не моделирует `<units>` (одна цитата первого юнита на запрос), явно идут с `unitPacking: null`; их ассерты **не менялись**. Упаковка покрыта `generation_p_path_pack_test` на модели-совместимом транспорте. | +9/−2 |

### Осознанное отклонение от плана §5.1 п.3

`UnitKind` **не** разделяет пак: блок `<units>` адресует квоты по id, текст юнита уходит в общий `<materials>` как есть, стратегии различает только `expanded`. Причина: в S2 виды юнитов чередуются, и жёсткое правило «одинаковый kind» давало 10 паков на 8 вызовов вместо ~7 паков; после снятия — 8 паков и падение cards-вызовов 83 → 10. `expanded == false` внутри пака (и `expanded`-группы не смешиваются) сохранено и покрыто тестом. Решение зафиксировано в doc-комментарии `planUnitPacks`.

---

## 2. RED → GREEN → analyze

- **RED:** `.dsh-orch3-s2-R2-red.log` — 31 тест, 21 падение **assertion-level** (не компиляция): «Expected: `<2>` / Actual: `<3>`» (интеграция), «Expected: length of `<1>` / Actual length 8» (генератор), `<units>` отсутствовал, квоты не рендерились. Скелет API (вызовы существуют, поведение старое) был специально заведён первым, чтобы RED был именно проверочным. Две итерации RED: первая выявила дефекты фикстур теста (near-dup вопросы, одинаковые тексты юнитов, `max_tokens` при выключенном reasoning), они исправлены до реализации.
- **GREEN:** `.dsh-orch3-s2-R2-green.log` — 73 теста: новые (unit_pack 13, routing 9, prompt 5, generator 7, integration pack 2, provenance +6) + регрессия `unit_cards_generator_concurrency`, `round_loop_exact_quantity`, `unsupported_registry`, `generation_p_path_test`, `generation_p_path_intent_test`. **All tests passed!**
- **Bench-регрессия R-INJ:** `.dsh-orch3-s2-R2-injection.log` — 5/5 passed, включая S1-эталон и новый A/B-кейс «S2/50: упаковка снижает cards-вызовы и цену» (assertion-level: `calls ≤ 55`, `cards ≤ 13`, `cost < base`, `cross_unit_leak == 0`).
- **analyze:** `.dsh-orch3-s2-R2-analyze.log` — `No issues found!`.
- **`cost_bench_smoke` (TEZO_BENCH=1):** `.dsh-orch3-s2-R2-bench-smoke.log` — все **функциональные** проверки пройдены (jsonl/цена/стадии/cards_calls/`unit_ids`), падает **только** на `_expectLibUnchanged`: `orchestration/orch3/baseline/hashes_start.csv` устарел ещё до этой задачи (в нём нет законных R3-1/R3-2/R1-правок: `cards_part_generator.dart`, `generation_p_path.dart`, `system_prompt.dart`, …). Это **не регрессия R2** и лечится только re-baseline по D-011 (решение оркестратора). Для честного A/B рядом есть `generation_p_path_injection_test` без этого гарда.

---

## 3. Офлайн-замеры (до/после), `hit=0`, тариф off-peak

Стенд: `test/orch3/cost_bench_smoke_test.dart` + `runCostBench` (артефакты в `orchestration/orch3/bench/`). «До» — `CB_PACK=0` (старый генератор), «после» — прод-дефолт (`const UnitPackLimits()`).

| Сценарий | calls до → после | cards до → после | critic | ¥ до → после | accepted до → после | leak |
|---|---|---|---|---|---|---|
| **S1/50** (1 юнит) | **5 → 5** | 3 → 3 | 2 | **0,182745 → 0,182745** | 50 → 50 | 0 |
| **S0/50** (37 юнитов; без пожеланий, см. §5) | **70 → 41** | 38 → 8 | 32 → 33 | **0,388416 → 0,221068** | 49 → 50 | 0 |
| **S2/50** (50 юнитов) | **125 → 51** | 83 → 10 | 42 → 41 | **0,728485 → 0,243518** | 44 → 49 | 0 |

Артефакты: `S1-offline-c50-s11-r2s1b-…json` / `…-r2s1p-…json`, `S0-offline-c50-s11-r2s0b2-…json` / `…-r2s0p2-…json`, `S2-offline-c50-s11-r2s2b2-…json` / `…-r2s2p3-…json`; полный лог — `.dsh-orch3-s2-R2-bench.log`.

Пак-счётчики «после»: S0 — `packs=8, multi_unit_calls=8, unrouted=0, order_violations=0, over_quota_dropped=0, pack_unsafe=false`; S2 — `packs=8, multi_unit_calls=8, unrouted=0, order_violations=0, over_quota_dropped=0, pack_unsafe=false`. S1 — паков нет.

**S1/50 — байт-в-байт:** число вызовов и цена совпали до знака (¥0,182745, tokens_in 99993, tokens_out 20688, accepted 50). Это же зафиксировано тестами: байтовый тест промпта и интеграционный S1-контроль (побайтовое сравнение user-content при `unitPacking` on/off).

**Почему S2 всё ещё 51, а не ≤ 20:** 41 из 51 — критик (`critic` идёт на каждый юнит с карточками, `critic_stage.evaluateBatch`). Упаковка критика — отдельный этап `S2-R3` (§6.4 плана), без неё цель ≤ 20 недостижима. Offline-DoD этапа 1 (§9.3) выполнен: S2 calls ≤ 55, ¥ ≤ 0,45, accepted ≥ 43, leak 0; S1 байт-в-байт.

---

## 4. Инварианты

| Инвариант | Как удержан | Проверка |
|---|---|---|
| **GH-02** `Σ planned == N`, `accepted ≤ planned` на юнит | `quota_planner`/`QuotaLedger`/`round_loop` **не трогались**; маршрутизация лишь раскладывает payload-ы, слот-лимиты цикла (`acceptedHere >= requested`, `remaining <= 0`) остаются | `round_loop_exact_quantity_test` зелёный; S0/S2 accepted не ниже базы |
| `crossUnitLeak == 0` | Маршрутизатор использует **тот же** `excerptMatchesUnit`, что и `SourceProvenanceStage`; карточка без совпадений уходит «текущему» и отклоняется провенансом, а не принимается чужим юнитом | все прогоны `cross_unit_leak=0`; свойство-тест routing (40 случайных карточек: назначение всегда либо своё, либо `unrouted`) |
| `accepted ≤ requested` на юнит | `UnitReply` собирается только из карточек своего юнита; `overQuotaDropped` наблюдаем, лишние отсекает цикл | `unit_pack_routing_test` ([A,A,A,B,B] → 2), `packed_unit_cards_generator_test` |
| `fewFacts` не выключает юнит преждевременно | §5.4: только `packSaidFewFacts && packUnderDelivered && routed.isEmpty`; `duplicates/outOfScope` квоту не освобождают | 3 теста генератора |
| `<images>`/GH-04 не смешиваются | юниты с `documentImages`/вложением своего файла — всегда одиночный пак | `unit_pack_test` (2 кейса) |
| Схема A8.4, парсер, системный промпт v14 | не трогались; `<units>` живёт только в user-сообщении (`<task>`), `generationUserContentPrefix` одинаков | байтовый тест пустого случая; `prompt_prefix_stability_test`, `prompt_test`, `generation_payload_bytes_test` — 132 теста зелёные |
| Откат | `unitPacking: null` — старый генератор; отдельный кейс S1-контроля | `generation_p_path_pack_test` |

---

## 5. Риски и известные ограничения

1. **Модель может игнорировать `<units>`** (в системном промпте v14 такого блока нет, правка промпта запрещена). Предохранитель: `unrouted/packCards > 0.35` на первых двух паках → остаток прогона по одному юниту (`packUnsafe=true` в журнале/сводке). На live не проверялось: `DEEPSEEK_API_KEY` отсутствует (B-1).
2. **S0/50 с пожеланиями «Только Работа №5» offline сейчас падает `wishesScopeNotFound`** — воспроизведено и **при `CB_PACK=0`** (старый генератор), т.е. дефект предшествующий R2. Замер S0 сделан на том же материале без пожеланий (`CB_WISHES=`); база при этом воспроизвела ровно 70 вызовов COST_BASELINE, поэтому A/B по упаковке корректен. Чинить scope — отдельная задача.
3. **Фейки, не моделирующие `<units>`.** Два существующих кейса (`generation_p_path_test`: «нехватка фактов…», `generation_p_path_intent_test`: «материал целиком») явно идут с `unitPacking: null` — их ассерты не менялись; упаковка проверяется `generation_p_path_pack_test` на транспорте, который отвечает блоками по квотам. Полный `flutter test` не запускался (запрет задания); выборочно прогнаны 13 P-path файлов — после этих двух правок зелёные. Остаточный риск: другие фейки с «одной цитатой первого юнита» могут требовать такой же явной аблации — список файлов с такими фейками: `generation_p_path_{critic,shuffle,wiring}_test.dart` (прогнаны, зелёные), `source_anchor_callers.dart`.
4. **`accepted` в бенче несопоставим «в лоб»:** базовый одиночный путь цитирует строки PDF-текста с висящими переносами (`excerpt_drop=64` на S2-базе), паковый путь снимает переносы в стенде (`excerpt_drop=0`). Это артефакт **скриптованного транспорта**, а не прода; на calls/¥ не влияет. Реальный эффект упаковки на качество измерит гейт A6 (live).
5. **`_GenerationStats`/bench coupling:** сводка `pack` парсит строку журнала `_auditPacking` регуляркой — стендовый шов, а не прод-контракт; формат закреплён юнит-тестом генератора и тестом стенда (не входит в прод API). Полный вариант — поля в `GenerationReport` (§6.4).
6. **`app_theme.dart`:** `fvm dart format lib` переформатировал уже изменённый другим агентом файл (ADR-095, семантика не моя и не менялась). Правок UI в R2 нет.
7. **Пере-заказ в доборе** (существующее поведение): allocation просит больше остатка, `UnitCardsGenerator` добивает часть последовательными частями; в пак-режиме это не менялось — single-путь байт-в-байт.
8. **Пере-отправка `truncatedChunks` на первый юнит** — отчётность, приёмку не меняет; точную принадлежность обрыва восстановить нельзя (§5.4 плана).

---

## 6. Верификация (команды)

```powershell
fvm dart format lib test tool/orch3/cost_bench   # применён
fvm flutter analyze --no-pub                     # No issues found!
fvm flutter test --no-pub <целевой набор>        # 73 passed
fvm flutter test --no-pub test/integration/generation_p_path_injection_test.dart --dart-define=TEZO_BENCH=1  # 5 passed
fvm flutter test --no-pub test/orch3/cost_bench_smoke_test.dart --dart-define=TEZO_BENCH=1 \
  --dart-define=CB_SCENARIO=S1 --dart-define=CB_CARDS=50 --dart-define=CB_TAG=r2smoke
  # функционально passed; падает только pre-existing `_expectLibUnchanged` (hashes_start.csv)
```

Логи: `.dsh-orch3-s2-R2-{red,green,analyze,bench}.log`, дополнительные: `-injection.log`, `-bench-smoke.log`, `-regression-sample{,2}.log`, `-prompt-regression.log`.

---

## 7. Вердикт

MVP этап 1 можно ревьюить: прод-дефолт — упаковка карточек, откат одной строкой, инварианты GH-02/provenance/schema/prompt держатся, S1 байт-в-байт, S0/S2 calls и ¥ падают (70→41, 125→51). Для цели «S2/50 live ≤ 20» обязателен этап 2 — упаковка критика (S2-R3). Перед merge требуется re-baseline `hashes_start.csv` (D-011) и прогон полного `flutter test` оркестратором; live A/B и гейт A6 — после появления ключа.
