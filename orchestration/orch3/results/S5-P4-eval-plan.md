# S5-P4 · Eval-сценарии S6–S12: инвентаризация и план

**Роль:** Auditor (read-only). **Дата:** 2026-12-11. **Режим:** только чтение; запись —
только этот файл. **Live-вызовов:** 0. **Git-мутаций:** 0. **`lib/` `test/` `tool/`:** не менялись.

**Вход:** директива P4 «S6–S12 eval» (текст задачи). **Файла брифа `S4 §2` в дереве нет**:
содержимое §2 восстанавливается только из G-5 (`orchestration/orch3/S4-RECALL.md:50` — «§2 S6–S12 как
eval-сценарии отсутствуют») и строки табло `orchestration/orch3/ORCH3_TASK_BOARD.md:95`
(`S4-S6..12 … todo`). Поэтому S6–S12 ниже определены **по тексту директивы** и сверены с существующим
кодом/фикстурами; где соответствия нет — написано «отсутствует».

---

## 0. Три разные нумерации «S» в дереве (проверять перед любой ссылкой)

| Пространство | Где | Что означает |
|---|---|---|
| **Eval S0–S12** (эта директива) | брифа в дереве нет; след — `S4-RECALL.md:50`, `ORCH3_TASK_BOARD.md:95` | сценарии оценки **качества** с gold-планом и судьями |
| **Bench-id** `lab3, lab_all, bio, fixture5, S0work5` | `test/live/generation_bench_live_test.dart:91-126` | физические прогоны P-пути; A6-ярлыки `S0→S0work5, S1→bio, S2→lab_all` (`orchestration/orch4/a6_judge.py:34-55`) |
| **«Швы» S1–S12 стенда A2.0** | `orchestration/orch3/results/A2.0.md:19-25` | инъекционные точки раннера, к eval отношения не имеют |
| **TASK 04/05 Test A–E** | `test/live/support/live_scenarios.dart:36-124,137-190` | план цены/запросов, **не** live-стенд (см. §1.2) |
| **17 юнит-сценариев UICE** | `test/intent/intent_router_test.dart` (тесты 1–17), `SESSION4_FINAL_REPORT.md:101-121` | приёмочные проверки *кода*, не eval (G-5: «17 юнит-сценариев ≠ A6-eval») |

Вывод: eval-сценариев S6–S12 в дереве **нет**; есть кирпичи (§1–§6) и «приёмочная матрица» из 17 строк
(`orchestration/orch4/SESSION4_FINAL_REPORT.md:103-121`), которая по содержанию почти совпадает с S6–S12.

---

## 1. Как устроены существующие сценарии (S0–S5 как они есть)

### 1.1 Рабочий live-стенд — `test/live/generation_bench_live_test.dart` (единственный, кто пишет артефакты)

* Описание сценария: `class BenchScenario {id, file, requested, wishes}` — `:75-87`; каталог материалов
  `kBenchMaterials = 'orchestration/genopt/materials'` — `:89`.
* Пять сценариев `kBenchScenarios` — `:91-126`:
  * `lab3` — `owner_lab_journal.txt`, 40 карт., «Только лабораторная работа №3» — `:93-98`;
  * `lab_all` — тот же журнал, 30 карт., без пожеланий (роутер не нужен) — `:100-104`;
  * `bio` — `photosynthesis.txt`, 25 карт., «Ключевые механизмы, стадии и понятия» — `:106-111`;
  * `fixture5` — `test/fixtures/documents/lab_works_extract.txt`, 30 карт., «Только Работа №5» — `:113-118`;
  * `S0work5` — `orchestration/orch4/materials/S0_work5.txt`, 50 карт., без пожеланий — `:121-125`.
* Env-переключатели: `TEZO_BENCH_LABEL` `:376`, `DEEPSEEK_MODEL` `:377`, `TEZO_BENCH_SCENARIOS` `:378-382`,
  `TEZO_BENCH_IMAGES` `:383`, `TEZO_BENCH_TWO_PHASE`/`_REPAIR_TARGETS` `:385-387`, `TEZO_BENCH_SKELETON`
  `:390-395` (взаимоисключение — `:391-395`), `TEZO_BENCH_PROMPT` `:398-401`,
  `TEZO_BENCH_BASE_HYBRID`/`_BASE_ALREADY` `:402-403`, `TEZO_BENCH_N` `:405`, `TEZO_BENCH_WISHES` `:407-409`,
  `TEZO_BENCH_PATCH` `:410-413`.
* Запрос в раннер: `GenerationRunRequest(documents, account, deckName, wishes, requestedCards)` — `:543-550`.
  **Полей режима/формата карточки в запросе нет** — режим может попасть только текстом пожеланий/`<rules>`.
* Что пишется: `raw/NNN_<stage>.json` (тело запроса + ответ) `:304-317`, `calls.jsonl` `:668-670`,
  `summary.json` `:671-673`, `cards.json` `:674-680`, дубль в `orchestration/orch3/quality/<label>/<scenario>/`
  `:682-694`, сквозной журнал `orchestration/orch3/live_cost.jsonl` (append) `:728-729`, `audit.log` `:730`.
* Ключевые поля сводки: `requested` `:610`, `accepted` `:611`, `failure` `:613`, `tariff` `:615`,
  `llm_calls` `:619` (= `transport.calls.length` `:562,619`), `cost_cny` `:628`, `rounds` `:632`,
  `critic_rejected` `:633`, `rejected_cards` `:639`, `trivia_dropped` `:640`, `duplicates_removed` `:641`,
  `answer_in_front_dropped` `:642`, `cross_unit_leak` `:643`, `shortfall` `:644-646`, `stages` `:660`.
* **Стенд падает на любом ожидаемом отказе:** `expect(failure, isNull)` — `:741` (важно для S9/S10, §4).
* Учёт вызовов — `RecordingTransport` `:189-221` (классификация стадий по system-промпту `:198-221`,
  патч тела `:229-251`); он же даёт единственный честный счётчик «0 LLM».
* Запуск: `orchestration/orch3/tools/run_live.ps1:17-39` (ключ только дочернему процессу; env-параметры
  Label/Scenarios/N/Images/Wishes/Patch — `:20-27`).
* Бюджетного гейта у стенда нет: `TEZO_LIVE_MAX_REQUESTS`/`_MAX_COST_USD` описаны в
  `test/live/support/live_test_config.dart:10-13,38-44`, но bench их не проверяет (импортирует только
  skip-gate `:72`, `:371-375`). Контроль расхода — ручной, по `live_cost.jsonl`.

### 1.2 `test/live/support/live_scenarios.dart` — это **не** сценарии прогона

`LiveScenarioPlan{id,title,kind,requestedCards,inputTokensPerRequest,…}` `:36-124`; список `kLiveScenarioPlans`
`:137-190` — Test A–E (`prompt_only_short` `:138-147`, `prompt_only_many_40` `:148-158`, `small_document`
`:159-168`, `big_document_30` `:169-178`, `pdf_with_image` `:179-189`); цена — `costFor` `:99-107`.
**Нет полей `file`, `wishes`, `materials`**; `kind` — это `enum LiveScenario` из
`test/live/support/live_test_config.dart:104-127`. Импортируется только офлайн-тестами
`test/unit/live/live_infrastructure_test.dart:25` и `test/unit/live/live_task05_readiness_test.dart:12`;
live-стенд (§1.1) его не использует. Рекомендация S5 «использовать существующий механизм
`test/live/live_scenarios.dart`» (`orchestration/orch3/ORCH3_FINAL_REPORT_S5.md:141-142`) **не сработает
как есть**: файл — таблица цены, а не каталог материалов/пожеланий.

### 1.3 `test/live/support/live_fixtures.dart` — материалы Test A–E, Q/A-фикстуры нет

Тема/пожелания `:19-41`, 3-секционный документ `:44-62`, DOCX-вариант `:68-80`, 8-секционный документ
`:87-96`, PNG/PDF вложения `:99-119`. **Блока «вопросы → ответы в конце» здесь отсутствует** (есть только
учебные абзацы, `_documentFromSections` `:121-147`).

### 1.4 Материалы

| Файл | Размер | Что это | Ссылка |
|---|---:|---|---|
| `orchestration/genopt/materials/owner_lab_journal.txt` | 95 239 Б | журнал работ №1–№5 | `:116` (`ЛАБОРАТОРНАЯ РАБОТА №1`) |
| `orchestration/genopt/materials/photosynthesis.txt` | 62 482 Б | статья, markdown-заголовки | `:7` (`## Классификация`) … `:170` |
| `orchestration/orch4/materials/S0_work5.txt` | 24 421 Б | работа №5 (scoped, строки 620–856 методички) | `:202` (`Вопросы к работе`) |
| `orchestration/orch4/materials/uice_qa_formulas.txt` | 242 Б | **«Вопросы → Ответы в конце», 3 пары** | `:1-9` |
| `orchestration/orch4/materials/uice_table.txt` | 339 Б | таблица сравнений | `:1-5` |
| `orchestration/orch4/materials/uice_code.txt` | 64 Б | блок кода | `:1-6` |
| `orchestration/runtime/qa_methodichka.txt` | 422 Б | **Q/A, 2 пары, работа №5** (offline-стенд) | `:1-9` |
| `test/fixtures/documents/lab_works_extract.txt` | 82 903 Б | методичка, 5 блоков «Вопросы к работе», **блока ответов нет** | `:63,209,401,591,821` |

### 1.5 Второй живой стенд — `test/live/uice_live_smoke_test.dart` (5 сценариев, без артефактов)

`kMaterials = 'orchestration/orch4/materials'` `:40`; раннер — тот же `PPathGenerationRunner` `:96-103`
(значит preflight UICE активен, §2.2). Сценарии: Q/A+«только формулы, без цифр» `:134-166` (пожелание
`:149`), код дословно `:168-197` (`:183`), таблица `:199-225` (`:214`), ровно 5 карточек `:227-254` (`:242`),
cloze `:256-285` (`:271`). Проверки: `tokensUsed == 0` `:152,186,217`, подстрока в материале
`:155-156,189`, `{{` во front `:276-279`. **На диск ничего не пишет** (нет jsonl/cards.json) — только
`print` `:158-162`.

### 1.6 Офлайн-стенды (без сети, ¥0)

* `tool/orch3/cost_bench/scenario.dart:26-48` — офлайн-сценарии `S0,S1,S2,S5` (S5 = `orchestration/runtime/qa_methodichka.txt`,
  2 карт.) + реестр `unsupported`-флагов `:57-113`; транспорт — `scripted_transport.dart`, прайс — `pricing.dart`.
* `test/integration/uice_preflight_test.dart` — 10 тестов прод-гейта (`:68-172`).
* `test/intent/intent_router_test.dart` — 17 юнит-сценариев (тесты 1–17; описание матрицы —
  `SESSION4_FINAL_REPORT.md:103-121`).
* `test/generation/generation_orchestrator_test.dart` — 16-й (сегментный) сценарий `:439-487`.
* `integration_test/fake_provider_generation_test.dart` — extraction на устройстве против scripted-сервера:
  `report.requests == 0`, `caller.calls == 0`, `extraction.pairs == 2` — `:105-148`;
  описание стенда — `orchestration/runtime/README.md:23-29`.

---

## 2. Пожелания и режимы в live-прогоне: что реально доезжает до модели

### 2.1 Env-рычаги (только текст/тело, не поля запроса)

* `TEZO_BENCH_WISHES` **полностью заменяет** пожелание сценария (`wishesOverride ?? scenario.wishes` —
  `test/live/generation_bench_live_test.dart:407-409,548`). Пустая строка — «без пожеланий» (факт передачи
  проверяется через `containsKey` `:407`; ср. замечание о баге сессии 2 — `orchestration/orch3/tools/run_live.ps1:24-26`).
* `TEZO_BENCH_PATCH` — JSON `{стадия|'*': {ключ: значение}}`, **сливается в тело HTTP-запроса**
  (`:410-413`, применение — `RecordingTransport.postJson :229-251`), то есть меняет `thinking`,
  `max_tokens`, `response_format`, но **не** пожелания/режим карточки. Реальные применения в журналах:
  `{"*":{"thinking":{"type":"disabled"}}}` (`orchestration/genopt/runs/s2_r3_thinking_off/fixture5/summary.json`),
  `{"generation":{"thinking":{"type":"enabled"},"max_tokens":20000}}`
  (`orchestration/genopt/runs/s2_think_on_s1b/bio/summary.json`).
* `TEZO_BENCH_N` — заказ карточек (`:405,537`); `TEZO_BENCH_LABEL` — каталог артефактов (`:376,421`).

### 2.2 UICE preflight — единственный мост «пожелание → режим»

* Включён **по умолчанию**: `PPathGenerationRunner({... this.uicePreflight = const UicePreflight()})` —
  `lib/api/generation/generation_runner.dart:78-83`; вызов — `:103`. Bench и UICE-smoke строят именно
  `PPathGenerationRunner` (`test/live/generation_bench_live_test.dart:495-533`,
  `test/live/uice_live_smoke_test.dart:96-103`), поэтому preflight работает в обоих стендах.
* Роутер — **локальные правила без LLM** (`IntentRouter{classifier: null}` — `lib/api/generation/uice_preflight.dart:76,83`;
  `routeWithLlm` без классификатора возвращает локальный результат — `lib/core/intent/intent_router.dart:132-141`).
* Решение: `bypass` без пожеланий/текста `uice_preflight.dart:101-103`; при `confidence < 0.75` — bypass
  (`:111-115`, порог `intent_router.dart:22`); валидатор `:116-127`; вне-домен `:128-141`; direct extraction
  `:142-191`; иначе — `<rules>` + маска `:192-203`.
* В P-путь уезжает `request.copyWith(filterMask, rulesBlock, priorParsedIntent)` —
  `generation_runner.dart:142-151`; поля — `lib/domain/generation/generation_run.dart:71-78`.
* **`<rules>` реально попадают в промпт:** `generation_prompt.dart:104-110` (`<rules>…</rules>` между
  `<wishes>` и `<task>`), проводка — `cards_part_generator.dart:117,185`,
  `unit_cards_generator.dart:80,227,275`.
* **`filterMask` в проде инертен:** он уходит только в `TargetedCoverageRepairSettings` (по умолчанию
  `enabled = false` — `lib/domain/generation/acceptance/targeted_coverage_repair.dart:33-45`; вызов
  `generation_p_path.dart:715-717`; выход — `round_loop.dart:1251-1253`) и в `skeletonMask` (W4, в проде
  выключен — `generation_p_path.dart:1528`).
* **`priorParsedIntent` не читает никто:** поле объявлено `generation_run.dart:78`, заполняется
  `generation_runner.dart:146`, а в `lib/api/generation/generation_p_path.dart` (2489 строк) чтений нет
  (grep по `priorParsedIntent` — только эти три места). Значит `mode`, `segmentedPlan`, `extractionPattern`
  из UICE **не влияют** на P-путь — только текст `<rules>` и (потенциально) маска.

### 2.3 S6 «только формулы и определения» — можно ли снять существующим стендом

**Да, без нового кода.** Достаточно пожелания: роутер даёт `allowed={formulas}` и `{definitionsOnly}` —
`intent_router.dart:341-351` (`только (по )?формул`) и `:361-367` (`только определени`), confidence 0.97
(`:636-637`). Правила промпта: «РАЗРЕШЕНО ТОЛЬКО: формулы, определения» + `[UICE OVERRIDE]` —
`prompt_rule_precedence_builder.dart:60-71`; маска исключает все прочие типы — `user_hard_constraints.dart:337-358`.

Команда (существующий сценарий `bio`, пожелание переопределено):

```powershell
orchestration/orch3/tools/run_live.ps1 -Label s6_formulas_defs -Scenarios bio -N 10 `
  -Wishes 'Только формулы и определения' -Images 0 -Tag s6
```

Проверка применения: `<rules>` в `orchestration/genopt/runs/s6_formulas_defs/bio/raw/00?_generation.json`
(тело сохраняется `generation_bench_live_test.dart:304-317`); в `summary.json` — `llm_calls`, `accepted`,
`rejected_cards` `:619,611,639`.

Ограничения (честно): (1) маска инертна (§2.2) — качество держится только текстом правил; (2) на
Q/A-материале тот же запрос уходит в direct extraction (0 LLM) — проверено офлайн
`test/integration/uice_preflight_test.dart:106-117`; (3) основной материал `photosynthesis.txt` имеет
глоссарную разметку (`document_structure_analyzer.dart:353-364,715-730`), но это не меняет ветку: режим
остаётся `standardQA` (`intent_router.dart:470-477`).

### 2.4 S7 «cloze» — можно ли снять существующим стендом

**Да.** Пожелание «Сделай карточки в виде Cloze, а не вопрос-ответ»: `intent.format=cloze`,
`mode=clozeOnly` — `intent_router.dart:319-322`; правило «ФОРМАТ КАРТОЧКИ: cloze (пропуск в дословной
цитате)» — `prompt_rule_precedence_builder.dart:98-104`. Такой живой прогон уже существует:
`test/live/uice_live_smoke_test.dart:256-285` (материал `photosynthesis.txt`, 5 карточек, проверка `{{` в
front `:276-279`).

Команда через bench:

```powershell
orchestration/orch3/tools/run_live.ps1 -Label s7_cloze -Scenarios bio -N 10 `
  -Wishes 'Сделай карточки в виде Cloze, а не вопрос-ответ' -Images 0 -Tag s7
```

Ограничение: требование формата **не проверяется приёмкой** — `forcedCardFormat` встречается только в
построителе промпта (`prompt_rule_precedence_builder.dart:98-104`; grep по `forcedCardFormat` — иных
потребителей нет). Детерминированные проверки cloze есть, но срабатывают лишь если модель сама вернула
`card_type=cloze`: `clozeMissing`/`clozeMeaningless` — `lib/api/generation/validation/card_validator.dart:440-456`,
`lib/domain/generation/card_reason_code.dart:28-29,67-69`; у `basic` с `{{…}}` проверки нет
(`answer_in_front.dart:49-55` cloze не проверяет). → метрика формата = новый чекер (§7).

### 2.5 S11 «объясни как 5-летнему» — можно ли снять существующим стендом

**Да.** Пожелание «Объясни как 5-летнему» (или «простыми словами»): `style=eli5`, `mode=eli5` —
`intent_router.dart:264-274`; правила: `[HARD CONSTRAINT] СТИЛЬ: объясняй как пятилетнему…`
`prompt_rule_precedence_builder.dart:171-177`, `[PEDAGOGICAL STYLE] Стиль: eli5…` `:237-244`, `Режим: eli5`
`:265-267`.

```powershell
orchestration/orch3/tools/run_live.ps1 -Label s11_eli5 -Scenarios bio -N 10 `
  -Wishes 'Объясни как 5-летнему' -Images 0 -Tag s11
```

Ограничение: `pedagogicalStyle` тоже живёт только в тексте промпта (grep —
`user_hard_constraints.dart:249,281`, `intent_router.dart:808`, `prompt_rule_precedence_builder.dart:238-239`);
рубрики «ELI5» в A6-v2 нет (§7).

**Итог §2:** S6/S7/S11 снимаются существующим стендом (`-Wishes` + `-N` + `-Label`), **но** это даёт
только карточки и счётчики; гейт качества требует новых рубрик/золота (§6–§7).

---

## 3. S8 (extraction): фикстура, 0 LLM, verbatim

### 3.1 Фикстура «вопросы → ответы в конце» — **есть**

* `orchestration/orch4/materials/uice_qa_formulas.txt:1-9` — «# Вопросы» (3 пункта) → «Ответы:» (3 пункта),
  3 пары. Используется живым тестом `test/live/uice_live_smoke_test.dart:139`.
* `orchestration/runtime/qa_methodichka.txt:1-9` — 2 пары, работа №5; используется офлайн-стендом
  `tool/orch3/cost_bench/scenario.dart:43-47`.
* Inline-константы: `test/integration/uice_preflight_test.dart:14-24` (`_qaDocument`),
  `test/unit/domain/generation/extraction/qa_extractor_test.dart:100-117`.
* `test/live/support/live_fixtures.dart` — **отсутствует** (только Test A–E, §1.3).
* `test/fixtures/documents/lab_works_extract.txt` — блоки вопросов есть, **блока ответов нет** (`:63,209,401,591,821`),
  то есть годится только как негативная фикстура (`extractionNotFound`).

### 3.2 Какая ветка extraction сработает (их две, результаты различаются)

1. **UICE preflight** (первым, `generation_runner.dart:103`): `isDirectExtraction` → `GenerationOrchestrator`
   → `PairingPipeline` (`uice_preflight.dart:142-191`; `lib/core/document/pairing_pipeline.dart:79-100`).
   Пары без номера в тексте: номер срезается (`_numberedBlocks :303-318`), переводы строк/пробелы
   нормализуются (`:312-316`), порог 0.8 (`:20`) — низкоуверенные пары уходят в
   `UiceCompleted.needsHumanReview` (`generation_orchestrator.dart:433-437`), **но preflight их выбрасывает**
   (`uice_preflight.dart:164-180` берёт только `completed.cards`).
2. **GH-03 в P-пути** (если preflight сделал bypass): `detectExtractionIntent` → `_runExtraction`
   (`generation_p_path.dart:429-440,821-932`), `qa_extractor` сохраняет **смещения** (`qa_extractor.dart:17-56`,
   `charStart/charEnd`), вопросы/ответы — точные подстроки, номера сохраняются; отчёт — `ExtractionReport`
   `generation_p_path.dart:898-903`.

Практика: для `uice_qa_formulas.txt` + «Только формулы, без цифр» срабатывает ветка 1 (офлайн:
`uice_preflight_test.dart:106-117`, `back == 'E = mc^2.'` — номер срезан). Для пожелания
«Извлеки вопросы … без изменений» — тоже ветка 1 (`explicitExtraction` включает `извлеки`/`дословн` —
`intent_router.dart:459-477`; `extractionPattern.verbatimOnly = true` — `extraction_pattern.dart:71-75`).

### 3.3 Как проверить 0 LLM-вызовов (счётчики, которые **есть**)

| Доказательство | Где | Что именно |
|---|---|---|
| `transport.calls.length` | `test/live/generation_bench_live_test.dart:562,619` → `summary.json.llm_calls`, `calls.jsonl` | при 0 — пустой `calls.jsonl` и `llm_calls: 0` |
| `report.requests`/`caller.calls` | `integration_test/fake_provider_generation_test.dart:146-147` | `requests == 0` и `calls == 0` на устройстве |
| `_NoCallCaller.calls` | `test/integration/generation_extraction_p_path_test.dart:72,90` | `expect(caller.calls, 0)` |
| `result.tokensUsed` | `test/live/uice_live_smoke_test.dart:152,186,217` | **синтетический** ноль из `genration_runner.dart:120-132` — не доказательство отсутствия HTTP |
| `outcome.llmCalls` | `test/integration/uice_end_to_end_test.dart:74,161-165` | офлайн-порт |

Чего **нет**: `summary.json` не содержит ни `report.extraction`, ни счётчика UICE-решений
(поля сводки — `generation_bench_live_test.dart:603-667`; `report.requests` не пишется). У UICE-smoke нет
записывающего транспорта — только `tokensUsed`.

### 3.4 «Verbatim посимвольно» — что именно можно утверждать

* GH-03-ветка: смещения проверяются как равенство подстрок — `test/unit/domain/generation/extraction/qa_extractor_test.dart:132-145`
  (`text.substring(pair.questionStart, pair.questionEnd) == pair.question`), байт-точность LaTeX — `:152-170`;
  карточки собираются **без** валидатора/нормализации — `lib/domain/generation/extraction/extraction_cards.dart:1-6,17-37`.
* UICE-ветка: `answerRaw`/`questionRaw` — из `_numberedBlocks`, где пробелы схлопнуты (`pairing_pipeline.dart:312-316`);
  для однострочных пар равенство посимвольно, для многострочных — уже нет. Проверяемый инвариант:
  `document.text.contains(card.back)` и `contains(card.front)` (так и проверяет живой тест
  `test/live/uice_live_smoke_test.dart:155-156`).
* Артефакты для внешней проверки: `cards.json` (`front/back/excerpt` — `generation_bench_live_test.dart:355-366`),
  материал известен → чекер сравнивает с фикстурой посимвольно (§8.2).

**Вывод по S8:** фикстура есть; прогон — существующим стендом `uice_live_smoke_test` (0 артефактов) **или**
bench-сценарием (артефакты есть, но записи для Q/A-материала в `kBenchScenarios` нет). Для eval нужен
отдельный сценарий bench + чекер (не «новый раннер»).

---

## 4. S9 (противоречие) и S10 (вне-домен): offline-тесты есть, live-подтверждения «0 LLM» нет

### 4.1 Offline — есть

* `test/integration/uice_preflight_test.dart:86-96` — «Карточки без слов» → `contradictoryFormat`, без direct
  cards; `:98-104` — «Переведи документ» → `outOfDomainIntent`; `:141-147` — «глава 99» → `outOfScopeRange`;
  `:160-172` — `copyWith` несёт mask/rules.
* `test/integration/uice_end_to_end_test.dart:161-165` — `UiceRejected`, `llmCalls == 0`, `critic.calls == 0`,
  в аудите строка `llm_calls=0`; `:174-175,188,204`.
* Механика отказа: `lib/core/intent/ambiguity_conflict_validator.dart:126-138` (`wordlessRequested`),
  `:111-123` (вне-домен); коды — `:12-34` (`contradictoryFormat`, `outOfDomainIntent`, `outOfScopeRange`,
  `negativeOrZeroCount`, `selfContradictoryConstraints`, `zeroCountFullCoverageConflict`).
* Маппинг кода в UI-строку: `lib/ui/generation/generation_error_message.dart:77+`; ARB-строки —
  `lib/l10n/app_localizations.dart:1693-1740`.

### 4.2 `intent_audit.jsonl` — **отсутствует**

Поиск по всему дереву (`*.dart/*.py/*.md/*.json/*.jsonl`, без `.dart_tool/build/coverage`) не находит ни
файла, ни строки `intent_audit`. Аудит UICE живёт только в памяти: `IntentParseResult.auditTrail`
(`lib/core/intent/intent_parse_result.dart:52-53,105-118`), `UicePreflightDecision.audit`
(`uice_preflight.dart:62-63`), и **выбрасывается**: `PPathGenerationRunner.run` не логирует `decision.audit`
(`generation_runner.dart:103-151`), `GenerationAuditLog` в bench получает только строки P-пути
(`test/live/generation_bench_live_test.dart:464-468,730`). Строка `uice.direct: … llm_calls=0`
(`uice_preflight.dart:186`) нигде не сохраняется.

### 4.3 Как подтвердить live «0 LLM» сегодня

* Через bench: `-Wishes 'Карточки без слов'` (S9) / `-Wishes 'Переведи документ'` (S10) →
  `RecordingTransport` не получит ни одного вызова → `calls.jsonl` пуст, `summary.json.llm_calls = 0`,
  `failure = GenerationException(intentAmbiguous|intentOutOfDomain)`
  (`generation_runner.dart:106-114`, `:107-113`). **Но тест будет красным**: `expect(failure, isNull)` —
  `generation_bench_live_test.dart:741`. Артефакты при этом пишутся (до `expect` — `:671-694`), то есть
  evidence есть, а гейта нет.
* Через офлайн: preflight-тесты (§4.1) + устройство (`integration_test/fake_provider_generation_test.dart:146-147`).
* Правильный фикс (новый код, P4): флаг `TEZO_BENCH_EXPECT_FAILURE=1` + запись блока `uice`
  (`reasonCode`, `audit`, `llm_calls: 0`) в `summary.json` — это и есть недостающий «intent_audit.jsonl».

---

## 5. S12 (мульти-сегмент): тип есть, проводки в прод нет, документа с «Глава 1/2» нет

* Тип: `SegmentedGenerationPlan`/`SegmentGenerationAssignment` — `lib/core/intent/generation_mode.dart:56-145`
  (`modeFor` `:117-126`, `deterministicSegments` `:128-132`).
* Роутер строит план по «сначала … потом/затем …» — `lib/core/intent/intent_router.dart:586-618`
  (`_segmentedPlan` `:710-735`); тест роутера — `test/intent/intent_router_test.dart:210-225`
  (план ≥2 назначений, `modeFor(2) == clozeOnly`, набор `{clozeOnly, standardQA}`).
* Применение плана существует **только** в UICE-оркестраторе: `generation_orchestrator.dart:645-705`
  (по сегменту — отдельный `generationPort.generate` со своим `<rules>`); тест — 
  `test/generation/generation_orchestrator_test.dart:439-487` (2 сегмента → 2 вызова, режимы
  `{clozeOnly, standardQA}`).
* **В проде не работает:** `PPathGenerationRunner` не передаёт план в P-путь, а P-путь не читает
  `priorParsedIntent` (§2.2). Единственный живой прогон «сегментного» желания даст один общий режим
  (первый, `intent_router.dart:616`), а `segmentedPlan` потеряется.
* Документа с «Глава 1 / Глава 2» **нет**: материалы §1.4 таких заголовков не содержат; в тестах есть
  inline-константы — `test/integration/uice_preflight_test.dart:26-35`, `test/intent/intent_router_test.dart:15-24`
  (`_threeChapters`), `test/document/structure_and_pairing_test.dart:76-78`; реальный материал с
  сегментами — `photosynthesis.txt:7-170` (22 markdown-заголовка, но режимы по ним не задать).

**Вывод по S12:** eval возможен либо (а) офлайн — через `GenerationOrchestrator` с scripted-портом
(`test/generation/uice_fakes.dart:8-45`), либо (б) живым — только после кода: mapping сегментов UICE →
`SelectedUnits`/генерация (долг **W5.2**, `ORCH3_TASK_BOARD.md:97`, D-033.2).

---

## 6. Gold-план и судьи: как построены для S0–S2 и что нужно для S6–S12

### 6.1 Как построен gold

* Исходник — «замороженные» концепты `orchestration/orch3/quality/gold_concepts/{S0,S1,S2}.json`
  (поля `id, concept, criteria, source_hint, material.sha256`, `requested_cards` —
  `quality/gold_concepts/S1.json:1-20`).
* Сборщик `orchestration/orch5/build_gold_plan.py`: материалы/скоуп/офсеты — `:27-44`; для каждого
  концепта выбираются дословные предложения из окон `source_hint` по лексическому пересечению
  (`:143-231`), ручные `ANCHOR_OVERRIDES` `:102-133`, sha256 канонического JSON `:232-235`;
  `MANIFEST.json` (пути, sha256, число концептов, sha256 материала) — `:252-255`.
  Факт: S0=20, S1=20, S2=19 концептов — `orchestration/orch3/quality/gold_plan/MANIFEST.json:7,13,19`.
* Каталог `lib/orchestration` — **отсутствует** (проверено `Test-Path`); всё в `orchestration/`.

### 6.2 Судьи

* `orchestration/orch4/a6_judge.py`: модель `deepseek-chat` `:28`, сценарии S0/S1/S2 → bench-id
  `:31-50`, слепые паки с seed и запечатанным `mapping.json` `:299-341`, вызовы с сохранением `usage`
  `:346-383`, печать `mapping sealed` `:398-413`; протокол — `orchestration/orch5/A6-PROTOCOL-V2.md:25-31`.
* Вердикт v2: `losses = baseline≥2/3 ∧ candidate 0/3`, `PASS ⇔ |losses| ≤ N_A/A ∧ win ≥ 0.60 ∧ guards` —
  `A6-PROTOCOL-V2.md:89-111`; реализация — `orchestration/orch3/s5_aggregate.py:126-147`,
  `N_AA = {"S0":1,"S1":4,"S2":3}` — `:17`.
* «2 Judge + арбитр» — это **рекомендация** P4 (`orchestration/orch3/ORCH3_FINAL_REPORT_S5.md:141`), а не
  текущий протокол: действующий протокол требует **3** судей на сценарий (`A6-PROTOCOL-V2.md:29-31`) и
  вердикт «2 из 3» (`:49`). Снижение до 2+арбитр допустимо по κ (0.898–0.917, `:40-49`), но это новое
  правило, которое нельзя выдавать за действующее.

### 6.3 Что нужно для S6/S7/S11/S12

1. `quality/gold_concepts/S6|S7|S11|S12.json` — по схеме §6.1 (id, concept, criteria, source_hint, material).
2. Расширить `MATERIALS` в `build_gold_plan.py:27-44` (иначе `MANIFEST.json` останется S0–S2) и
   перегенерировать план/манифест.
3. Рубрики судей под сценарий (для S6 — «нет чисел, есть формула/определение», для S7 — «формат cloze
   соблюдён», для S11 — «ELI5», для S12 — «режим сегмента соблюдён») — сейчас рубрика одна на все сценарии
   (`a6_judge.py:52-59` — system-промпт одинаков).
4. `N_A/A` для новых сценариев — **отсутствует** (есть только S0/S1/S2, `s5_aggregate.py:17`).
   Без A/A-пар `PASS` по v2 неопределим (правило `A6-PROTOCOL-V2.md:110-111`).
5. Для S8 gold не нужен: ожидание детерминировано фикстурой (§3.1, §7.2).

### 6.4 Ориентировочная цена (по usage, а не биллингу)

* Судья: **¥0.6593 / 9 = ¥0.0733** за вызов (`orchestration/orch4/live_cost_judges.json:2-7`:
  `prompt 138 816 / completion 56 728 / cache-hit 48 128`) и **¥0.5377 / 9 = ¥0.0597**
  (`orchestration/orch3/ORCH3_STATE.md:22-23`, `ORCH5_DECISIONS.md:82`). Сценарий (3 судьи) ≈ **¥0.18–0.22**;
  2 судьи + арбитр ≈ там же.
* Генерация (off-peak, изм.): S0work5/50 карт. = **¥0.2296 / 35 вызовов**; bio/25 = **¥0.1639 / 7**;
  lab_all/30 = **¥0.2427 / 72** — `orchestration/orch3/s5-baseline.json:21-23`. ¥/карточка:
  0.00459 / 0.00656 / 0.00809.
* Тариф: пик = ×2 (`ORCH3_STATE.md:5`; прайс — `tool/orch3/cost_bench/pricing.dart:33-43`).
  Пик по Пекину 09–12 и 14–18 (`pricing.dart:51-58`) ⇒ **по МСК пик 04:00–07:00 и 09:00–13:00**;
  off-peak — 07:00–09:00 и с 13:00 МСК (совпадает с `s5-baseline.json:18`).
* Бюджет: накоплено ≈¥7.65, стоп-линия ¥11, остаток **¥3.3522** (`s5-baseline.json:11-16`).

---

## 7. Метрики A6-v2 для новых сценариев: что применимо, чего нет

### 7.1 Что есть в A6-v2 (словарь метрик)

* Оценки карточки судьёй: `correctness, atomicity, educational, duplicate, trivia, answer_in_front`
  (рубрика — `a6_judge.py:52-59`; агрегация — `s5_aggregate.py:97-113`; `quality/ab/aggregate.py:56-76`).
* Покрытие: `cov_{role,g} = 1`, если ≥2 судьи сослались на карточку с `correctness≥3, atomicity≥3,
  duplicate=0, trivia=0` (`s5_aggregate.py:66-88`); вердикт — `:126-147`; guards G2–G7, G9 — `:129-137`;
  G8 (unanchored) — диагностика (`aggregate.py:162-176`).
* Геометрия: `win = (G·w_concepts + N_C·w_cards)/(G+N_C)` — `:116-124`.

### 7.2 Применимость по сценариям

| Сценарий | Метрика A6-v2 | Статус | Источник/чего не хватает |
|---|---|---|---|
| **S6** формулы+определения | покрытие gold-концептов + guards G2/G4 + **детерминированный** «нет цифр / есть формула-определение» | рубрики нет | gold-концептов S6 нет; проверка «нет цифр» — новый чекер по `cards.json`; маска инертна (§2.2) |
| **S7** cloze | доля карточек `type=cloze` с `{{c1::…}}` + `clozeMissing/clozeMeaningless` в отчёте | частично | `card_validator.dart:440-456`; `summary.rejected_cards` `:639`; в A6-v2 измерения формата нет |
| **S8** extraction | **точность пар**: совпадение `front/back` с фикстурой посимвольно; `unpaired*`; `needsHumanReview` | детерминированно | `qa_extractor_test.dart:132-145`, `pairing_pipeline.dart:305-318`, `extraction_report` (`generation_p_path.dart:898-903`); судьи не нужны |
| **S9/S10** | `reasonCode` (ровно ожидаемый), `llm_calls == 0`, 0 карточек | да | `ambiguity_conflict_validator.dart:12-34,126-138`; проверки — `uice_preflight_test.dart:86-104`; live-подтверждение — §4.3 |
| **S11** ELI5 | **рубрика ELI5** (простые фразы, бытовые аналогии, термины расшифрованы, факты не искажены) | **отсутствует** | только текст промпта (`prompt_rule_precedence_builder.dart:171-177,237-244`) |
| **S12** мульти-сегмент | соответствие режима каждому сегменту (`segmentedPlan.modeFor(i)` vs фактический тип/формат карточек) | **отсутствует** | тип — `generation_mode.dart:96-145`; в проде план не применяется (§5) |

**Главное:** A6-v2 — метрика *покрытия учебных концептов*; она пригодна для S6/S11 (с новым gold и
рубриками), но **непригодна** для S7/S8/S12, где предмет оценки — формат/дословность/сегмент. Для них
нужны детерминированные чекеры (¥0) и, при желании, отдельная рубрика судьи; «losses/win» на них не
определены, а `N_A/A` отсутствует (§6.3).

---

## 8. План P4-eval

### 8.1 Что снимается **существующим** стендом (без правок кода/тестов)

| Шаг | Команда (проверенная по env-схеме §1.1) | Артефакт | ¥ off-peak |
|---|---|---|---:|
| S6 | `run_live.ps1 -Label s6_formulas_defs -Scenarios bio -N 10 -Wishes 'Только формулы и определения' -Images 0 -Tag s6` | `genopt/runs/s6_formulas_defs/bio/{summary,cards}.json`, `raw/…` | ≈0.06 |
| S7 | `… -Label s7_cloze … -Wishes 'Сделай карточки в виде Cloze, а не вопрос-ответ' …` | те же | ≈0.06 |
| S11 | `… -Label s11_eli5 … -Wishes 'Объясни как 5-летнему' …` | те же | ≈0.06 |
| S8 | `fvm flutter test --no-pub test/live/uice_live_smoke_test.dart --plain-name 'uice-live 1'` (тест 1, пожелание `:149`; без фильтра выполнятся и платные тесты 4–5) | **нет артефактов**; `tokensUsed==0` | 0.00 |
| S9/S10 | `… -Wishes 'Карточки без слов'` / `'Переведи документ'` | `summary.json.failure` + пустой `calls.jsonl`, но **красный тест** (`:741`) | 0.00 |

Профиль «что проверять после прогона»: `<rules>` в `raw/00?_generation.json` (`:304-317`), `llm_calls` /
`accepted` / `rejected_cards` / `shortfall` в `summary.json` (`:619,611,639,644`), формат карточек — в
`cards.json` (`type/front/back` — `:355-366`).

### 8.2 Что нужно дописать (фикстуры/тест-код) — S8/S12 и негативные прогоны

| # | Файл | Что добавить | Зачем |
|---|---|---|---|
| 1 | `test/live/generation_bench_live_test.dart:91-126` | сценарии `S8_extraction` (`orchestration/orch4/materials/uice_qa_formulas.txt`, `requested: 3`), `S12_chapters`; флаги `TEZO_BENCH_EXPECT_FAILURE` (для S9/S10) и `TEZO_BENCH_EXPECT_DIRECT` (для S8) | артефакты S8/S9/S10 без «красного по дизайну» теста |
| 2 | там же, блок сводки `:603-667` | писать `uice: {bypass, reasonCode, rules_present, filter_mask, audit}` и `extraction: {pairs, unpaired, review}` | это и есть отсутствующий `intent_audit.jsonl` (§4.2) + данные для S8 |
| 3 | `orchestration/orch4/materials/S12_chapters.txt` (новый) | «# Глава 1» формулы + «# Глава 2» определения | только так `_segmentedPlan` даст 2 разных режима (`intent_router.dart:710-735`) |
| 4 | `orchestration/orch3/quality/gold_concepts/{S6,S7,S11,S12}.json` + `build_gold_plan.py:27-44` + `MANIFEST.json` | gold по схеме §6.1 (для S7/S8/S12 — скорее «ожидание формата/пар», не концепты) | без gold A6-v2 неприменим |
| 5 | `orchestration/orch5/eval_checks.py` (новый, ¥0) | S8: `front/back` == ожидаемые строки фикстуры; S7: доля `type==cloze`; S9/S10: `reasonCode` + `llm_calls==0`; S6: нет цифр в `back` | детерминированные гейты без судей |
| 6 | `orchestration/orch4/a6_judge.py:31-50,52-59` | сценарии S6/S7/S11/S12 + рубрики (ELI5, формат, сегмент) | иначе судьи меряют не то |
| 7 | `lib/**` — **только если S12 нужен в проде**: `segmentedPlan` → генерация (W5.2/D-033.2, `ORCH3_TASK_BOARD.md:97`) | иначе S12 живёт лишь офлайн через `GenerationOrchestrator` (`generation_orchestrator.dart:645-705`) | проводки нет (§5) |

**Не нужно** расширять `test/live/support/live_scenarios.dart` — это таблица цены, не сценарии (§1.2).

### 8.3 Live-вызовы и оценка ¥

База: 4 прогона (S6/S7/S11/S12) по N=10 на `bio` ≈ 4–6 вызовов каждый; цена — по измеренным
¥/карточка (0.00656, §6.4) и по малым прогонам журнала (4 вызова ≈ ¥0.03:
`live_cost.jsonl`, label `s5_w4_smoke`; пересчёт при чтении: 1449 строк, сумма ¥6.9711).

| Пакет | Прогоны/вызовы | ¥ off-peak | ¥ peak (×2) |
|---|---|---:|---:|
| Smoke S6 (проверка `<rules>` + роутер) | 1 прогон | 0.05–0.07 | 0.10–0.14 |
| S6+S7+S11 (по 1 прогону, N=10) | 3 прогона, ≈15 LLM | 0.16–0.21 | 0.32–0.42 |
| S12 (после кода, 2 сегмента, N=10) | 1 прогон, ≈4–6 LLM | 0.07–0.10 | 0.14–0.20 |
| A/A-пары (2 baseline-прогона на сценарий) | 8 прогонов | 0.48–0.56 | 0.96–1.12 |
| Судьи A6-v2 (3×4 сценария; ¥0.0597–0.0733/вызов) | 12 вызовов | 0.72–0.88 | 1.44–1.76 |
| S8/S9/S10 | 0 LLM | **0.00** | **0.00** |
| **Итого (строгий вариант)** | ≈27 LLM-вызовов генерации + 12 судей | **≈1.5–1.8** | **≈3.0–3.6** |
| **Итого (эконом.: N_A/A заимствовать у S1=4 для bio-материала, без A/A-пар)** | ≈15 + 12 | **≈0.95–1.2** | **≈1.9–2.4** |

Запас до стоп-линии ¥11 — **¥3.35** (`s5-baseline.json:16`): строгий вариант проходит только при
off-peak и одном сценарии за раз; пик — не проходит. Ближайшее off-peak-окно: **после 13:00 МСК**
(пик по МСК 04:00–07:00 и 09:00–13:00 — `pricing.dart:51-58`).

### 8.4 Порядок работ и гейты

| Гейт | Содержание | Стоимость | Условие перехода |
|---|---|---|---|
| **G0 · offline** | новые чекеры S6/S7/S8/S9/S10 + офлайн-прогон S12 через `GenerationOrchestrator` с scripted-портом; `fvm flutter analyze --no-pub`, целевые тесты | ¥0 | 0 issues, зелёные целевые; S8-пары совпадают посимвольно |
| **G1 · smoke S6** | 1 живой прогон N=5: `<rules>` в теле, `llm_calls>0`, роутер не даёт `wishesScopeNotFound` | ≈0.03–0.05 | `<rules>` найден, `accepted>0` |
| **G2 · S6/S7/S11** | 3 прогона N=10 + чекеры формата | ≈0.16–0.21 | форматы/ограничения воспроизводимы (≥ порога, порог задать в G0) |
| **G3 · A/A новых** | 2 baseline-прогона на сценарий (или документированное заимствование `N_A/A=4` у S1) | ≈0.48–0.56 | `N_A/A` зафиксирован в `eval_checks.py`/gold |
| **G4 · судьи + A6-v2** | 12 вызовов + агрегатор (`s5_aggregate.py` по новым ярлыкам) | ≈0.72–0.88 | вердикт по правилу `losses ≤ N_A/A ∧ win ≥ 0.60 ∧ guards` — или явный «неприменимо» для S7/S8/S12 с детерминированным вердиктом |
| **G5 · S12 (если в проде)** | W5.2-код + live-прогон 2 сегментов | ≈0.07–0.10 + код | segmentedPlan доезжает до генерации |
| **G6 · документы** | отчёт P4 + запись в `ORCH3_STATE.md`/`TASK_BOARD.md`, `live_cost.jsonl` сверен | ¥0 | отчёт с file:line и числами |

Запреты соблюдены: `lib/`, `test/`, `tool/` не менялись; live-вызовов нет; git-мутаций нет.

---

## 9. Сводка «есть / отсутствует»

| Нужно для eval | Статус | Доказательство |
|---|---|---|
| Живой стенд с артефактами | **есть** | `test/live/generation_bench_live_test.dart:91-126,668-730` |
| Переопределение пожеланий/заказа | **есть** | `test/live/generation_bench_live_test.dart:405,407-409` |
| Переопределение режима/формата | **нет** (только текст `<rules>` из UICE) | `test/live/generation_bench_live_test.dart:543-550`; `uice_preflight.dart:192-203` |
| Q/A-фикстура «ответы в конце» | **есть** | `orchestration/orch4/materials/uice_qa_formulas.txt:1-9`; `orchestration/runtime/qa_methodichka.txt:1-9` |
| Счётчик «0 LLM» | **есть** (`RecordingTransport`), но не в UICE-smoke | `test/live/generation_bench_live_test.dart:562,619`; `uice_live_smoke_test.dart:152` (синтетика) |
| `intent_audit.jsonl` | **отсутствует** | поиск по дереву — 0 совпадений; аудит в памяти `intent_parse_result.dart:52-53` |
| Offline-тесты S9/S10 | **есть** | `uice_preflight_test.dart:86-104`; `uice_end_to_end_test.dart:161-175` |
| Документ с «Глава 1/2» | **отсутствует** (только inline в тестах) | `uice_preflight_test.dart:26-35` |
| Проводка `segmentedPlan` в прод | **отсутствует** | `generation_mode.dart:96-145`; `generation_runner.dart:146` vs grep по `p_path` |
| Gold для S6–S12 | **отсутствует** (только S0–S2) | `quality/gold_plan/MANIFEST.json:1-23`; `S4-RECALL.md:50` |
| `N_A/A` для новых сценариев | **отсутствует** | `s5_aggregate.py:17` |
| Рубрики ELI5/формата/сегментов | **отсутствуют** | `a6_judge.py:52-59` (одна рубрика) |
