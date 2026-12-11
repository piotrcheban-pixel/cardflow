# S2-R2 + S2-DOD4-R8 — независимое ревью

**Роль:** Reviewer · **Дата:** 2026-12-10 19:2x MSK · **HEAD:** `fbbae9c0` (общее дерево, коммитов нет)
**Вердикт:** `approve-with-minor`.
**Режим:** только чтение; `flutter test`/`flutter analyze` не запускал (live-стенд). Изменён ровно
один файл — этот отчёт. Проверка — по коду, артефактам стенда `orchestration/orch3/bench/`,
live-артефактам `orchestration/orch3/quality/**`, сохранённым логам и `git diff`/`git status`.

---

## 1. Итог одной строкой

Оба среза **по существу корректны и контракты держат**: GH-02/Σ planned и `crossUnitLeak == 0`
обеспечены неизменными квотами/циклом и **одним** предикатом цитаты; пак из одного юнита и откат
`unitPacking: null` реально дают прежний путь; схема A8.4 и системный промпт среза не затронуты;
тариф/цены DeepSeek в ¥ сходятся с `baseline/pricing_notes.md` арифметически, `null` не превращается
в ¥0, латиницы-бренда в ARB нет, таймера/мёртвой кнопки нет. Найдены **только minor**: двойной счёт
`httpCalls` в новом генераторе, необязательное ограничение материала пака на `resume`, неточности в
доказательной части отчётов (в т.ч. `provenance`-тесты не входят в заявленные 73 GREEN) и отсутствие
сохранённых логов DoD-4; смысловая неточность ярлыка «Цена прогона» (только стадия карточек).

---

## 2. Срез A (R2): что подтверждено фактами

| Особый пункт | Факт | Чем проверено |
|---|---|---|
| **GH-02** Σ planned / `accepted ≤ planned` на юнит | `quota_planner`/`QuotaLedger`/`RoundLoop` не менялись срезом; маршрутизация лишь раскладывает payload по `UnitReply`, слот-лимит цикла (`acceptedHere >= requested`, `remaining <= 0`) на месте | `quota_planner.dart:221-267`, `round_loop.dart:1084-1089`; offline S0 49→50, S2 44→49; live fixture5 planned 50 / accepted 50 |
| `crossUnitLeak == 0` **по построению** | `routePackReply` назначает карточку только в юнит, чей текст содержит цитату, **той же функцией** `excerptMatchesUnit`, что и `SourceProvenanceStage` (рефакторинг `_matches` чистый, `git diff` — только вынос) | `unit_pack.dart:270-313`, `provenance_stage.dart:63-100`; свойство-тест `unit_pack_routing_test.dart:206-273`; все bench-прогоны `cross_unit_leak=0`; live `quality/s2_r1r2b/*` leak=0 |
| Пак из 1 юнита = байт-в-байт | нет паков 2+ → `_delegate` в прежний `UnitCardsGenerator`; пак из одного внутри смешанного запроса → `generateSingleUnit` → тот же приватный `_generateUnit` | `packed_unit_cards_generator.dart:157-163,198-219,237-244`; `unit_cards_generator.dart:177-187`; `generation_p_path_pack_test.dart:120-151` (сравнение `userContents` packed vs plain) |
| Откат `unitPacking: null` | `_generatorFor` при `null` возвращает старый генератор; параметр nullable с прод-дефолтом `const UnitPackLimits()` | `generation_p_path.dart:222,1400-1425`; `generation_p_path_pack_test.dart:129-138` |
| `<units>` только в хвосте | блок рендерится внутри `<task>` сразу после `<cards>`, до `<coverage>`; пустой список/1 юнит — пустая строка | `generation_prompt.dart:96-124,161-182`; `generation_prompt_units_test.dart:47-113` (байтовый эталон + `generationUserContentPrefix` одинаков) |
| `fewFacts` не помечает «сытые» юниты | правило ровно §5.4: `packSaidFewFacts && payloads < Σrequested && routed[unit].isEmpty`; перекос при **полной** выдаче пака fewFacts не ставит | `packed_unit_cards_generator.dart:287-311`; `packed_unit_cards_generator_test.dart:125-229` |
| `packUnsafe` реален | после ≥2 паков и доли `unrouted` > 0.35 остаток идёт по одному юниту, warning в journal; строка `упаковка юнитов: …` пишется в `GenerationAuditLog` | `packed_unit_cards_generator.dart:329-334`, `generation_p_path.dart:1576-1591`; тест `:283-325`; стенд парсит ту же строку (`bench.dart:252-270`) |
| Schema A8.4 / системный промпт / парсер срезом не менялись | `card_json_schema.dart`, `card_response_schema.dart` — `git status` чист; ответ остаётся плоским `{"cards",…}`, маршрутизация на стороне приложения | `git status`; `generated_card_json`/schema не в diff |
| S1-эталон | 5 calls, `tokens_in 99993`, `tokens_out 20688`, ¥0.182745 — **равны до знака** при `CB_PACK=0/1` | `bench/summary.csv` строки `S1-…-r2s1b/r2s1p`; `.dsh-orch3-s2-R2-injection.log:41-42` |
| A/B S2 | 125 → 51 вызовов, ¥0.728485 → ¥0.243518, accepted 44 → 49, leak 0, packs=8, pack_unsafe=false | `bench/S2-…-r2s2b2/r2s2p3.json`, `summary.csv`; `.dsh-orch3-s2-R2-injection.log:121-122` |
| GH-04 / images | юнит с `documentImages` или вложением своего файла — всегда пак из одного; в пак уходят только unit-ы без каталога | `unit_pack.dart:148-155,178-191`; `unit_pack_test.dart:119-164` |

**RED→GREEN:** `.dsh-orch3-s2-R2-red.log` содержит **assertion-level** падения (`Expected: <2> /
Actual: <3>`, `Expected: length of <1> / Actual length 8`), `.dsh-orch3-s2-R2-green.log` — 73 passed,
`.dsh-orch3-s2-R2-analyze.log` — `No issues found!`. Тест ослаблений не видно: удалённых ассертов в
`git diff` нет; два существующих кейса лишь явно переводятся на `unitPacking: null` с прежними
ассертами (комментарий в коде это фиксирует).

---

## 3. Срез B (DoD-4 / R8): что подтверждено фактами

| Особый пункт | Факт | Чем проверено |
|---|---|---|
| Тариф Beijing 09–12/14–18, выходные | `tariffAt` переводит момент в Beijing (`toUtc()+8h`), полуинтервалы `[09:00,12:00)`/`[14:00,18:00)`, `weekday` — из Beijing-стенки; выходные off-peak | `deepseek_pricing.dart:173-186,211-215`; `deepseek_pricing_test.dart:18-60` (08:59/09:00/11:59/12:00/13:59/14:00/17:59/18:00, сб/вс/пт) |
| Цена hit/miss/out | `(hit·hitPrice + miss·missPrice + completion·outPrice)/1e6`; split из `cacheHit/MissTokens`, недостающая половина — из `promptTokens` только при неотрицательном результате; reasoning в `completion` — без двойного счёта | `deepseek_pricing.dart:285-353`; арифметика тестов сверена (0.002608 / 0.005216 / 0.001953 и т.д.), цены = `pricing_notes.md` (0.02/1.00/4.00; peak ×2; v4-pro 0.15/4.50/13.50) |
| Нет выдуманных ¥ при неизвестном usage | цена `null` при неизвестном split/output/пустом списке; `costCny` пишется только при подтверждённом прайсе аккаунта/модели (`deepseek-flash`/`deepseek-v4-pro`); legacy-имена и чужие провайдеры — `null`, при этом счётчики токенов остаются фактами | `deepseek_pricing.dart:130-147,321-352`; `generation_p_path.dart:1969-1982,2012-2015`; `generation_report_cost_test.dart`; `deepseek_pricing_test.dart:180-293` |
| Строка в preview | только `showTechnical && report.costCny != null`: `¥` 4 знака, cache-hit %, время (`0:03`/`1:02:03`); в release/пользовательском виде строки нет | `generation_preview_screen.dart:1902-1914,1969-1984`; `generation_preview_report_test.dart` (11 тестов, `technical:true/false`) |
| Баннер пика + `clockProvider` + ARB | статless-виджет, в пик — плашка с локальным `HH:mm`, в off-peak/выходные — `SizedBox.shrink()` (ключа нет); `clockProvider` — единственный источник «сейчас» в UI; включён только для DeepSeek-аккаунта, только до старта (`_generating` рано возвращает прогресс) | `generation_peak_tariff_hint.dart:23-91`; `generation_screen.dart:1413-1458`; `app_providers.dart:189-195`; `generation_peak_tariff_hint_test.dart` (5 кейсов на фейковых часах) |
| Латиница-бренд в ARB | пользовательские строки без латиницы: `generationPeakTariffHint` подставляет `ProviderAccount.label` (данные, как и `providerAccountLabel` в остальном UI, SPEC 3.1), `generationReportCost` — «¥… кэш промпта…»; guard `ru_strings_test` (`@`-метаданные пропускаются) остаётся применимым | `app_ru.arb:1158-1169,1575-1593`; `app_localizations_ru.dart:946-948,1225-1230`; ARB — валидный JSON |
| Нет мёртвой кнопки/вечного таймера | виджет без кнопок и таймеров; пересчёт на rebuild (ограничение задокументировано) | `generation_peak_tariff_hint.dart:9-11`; тест off-peak/выходной → `findsNothing` |
| Секреты | новых логов/строк с ключами срез не добавил; цена — только из `usage` | diff DoD-4 |

---

## 4. Замечания (все minor)

### 4.1 `httpCalls` упакованного генератора двойным счётом (R2)

`PackedUnitCardsGenerator` для пака из одного юнита внутри смешанного запроса добавляет
`generator.httpCalls` **дважды**: в `_absorb` и ещё раз через возвращённый `calls` → в
`generate()` (`_httpCalls += calls`). Пример: 1 пак из 2 юнитов + 1 одиночный юнит = 2 HTTP-вызова,
геттер покажет 3. На приёмку/отчёт не влияет (`GenerationReport.requests` берётся из
`RoundReply.httpCalls`, а он считается верно; `_GenerationStats` это поле вообще не читает), но
публичный doc-контракт «Сколько HTTP-вызовов сделано» нарушен, тестами не покрыт.
**Файл:** `lib/api/generation/packed_unit_cards_generator.dart:187,222-234,237-244`.

### 4.2 Пак-потолок материала не действует на `resume` (R2)

`planUnitPacks` ограничивает пак через `unit.tokenEstimate`, но resume-путь собирает `Unit` с
`tokenEstimate: 0` (снимок это поле не хранит). В результате после «Продолжить» лимит
`kPackMaxMaterialTokens = 6000` фактически отключён: пак может собрать 8 юнитов суммой много больше.
Приёмку это не ломает (контекст DeepSeek 1M), но обещанный предохранитель на resume не работает.
**Файл:** `lib/api/generation/generation_p_path.dart:1142`, `lib/domain/generation/plan/unit_pack.dart:164`.

### 4.3 Доказательная часть R2: `provenance`-тесты не входят в заявленный GREEN

Отчёт (`S2-R2-impl.md:26,38`) перечисляет в 73 зелёных «provenance +6», но в
`.dsh-orch3-s2-R2-green.log` строки `provenance_stage_test.dart` нет вообще (файл в прогон не попал).
Логов прогона `provenance_stage_test` / `shuffle` / `wiring` нет ни в одном сохранённом логе R2;
заявление «выборочно прогнаны 13 P-path файлов — зелёные» (`:83`) сохранёнными логами не
подтверждено (есть логи `p_path`, `intent`, `critic`, `plan_production_resume`,
`source_anchor_*`, `injection` — не `shuffle`/`wiring`/`timing`/`provenance`). Кроме того
`unit_pack_routing_test` содержит **8** тестов, а отчёт говорит 9 (`:26`), и GREEN-лог
подтверждает ровно 8 строк этого файла.
Сами новые тесты присутствуют и выглядят проверочными (`provenance_stage_test.dart` +6 в группе «д»),
т.е. это дефект отчётности, а не кода.

### 4.4 DoD-4: нет ни одного лога; логи R2 устарели относительно правок DoD-4

`S2-DOD4-R8.md` перечисляет команды и числа, но файлов `.dsh-*` для DoD-4/R8 нет; `analyze`/тесты
нигде не зафиксированы. При этом DoD-4 правил `cards_part_generator.dart` (18:49) и
`generation_p_path.dart` (18:52), а последний GREEN R2 — 17:08–17:09 → **финальное дерево
после DoD-4 ни одним сохранённым прогоном не проверено**. Косвенно дерево живо: live `s2_v143`
(19:11) и `s2_r1r2b` (18:16–18:20) реально прогнали P-путь. До merge стоит приложить
`analyze` + целевые тесты в текущем дереве.

### 4.5 «Цена прогона» показывает только запросы карточек (DoD-4)

`report.tokensByStage` в P-пути несёт только `usage` генератора карточек; критические (P6) и
классификатор изображений (P8.1) в отчёт не попадают. По offline S2 pack: cards ¥0.1263 из ¥0.2435
(≈52 % счёта — критик). Отчёт DoD-4 честно фиксирует это как ограничение (`§5 п.3`), но **UI-ярлык**
«Цена прогона: ¥…» читается как полный счёт и занижает его примерно вдвое. Либо агрегировать critic/
image usage, либо назвать строку «Цена запросов карточек».
**Файл:** `lib/api/generation/generation_p_path.dart:1969-1982`, `lib/ui/generation/generation_preview_screen.dart:1904-1912`.

### 4.6 D-005 изменён только в отчёте, без записи решения (DoD-4)

В `lib/domain/generation/` появились цены (`kDeepSeekFlashPriceTable`, `kDeepSeekV4ProPriceTable`).
`ORCH3_DECISIONS.md` D-005 по-прежнему «цен в коде нет», нового ADR нет; в `tool/orch3/cost_bench/pricing.dart:3`
остался устаревший комментарий «В lib цен нет вообще (A2.0)». Реализация DoD-4 требует цен, но
решение о смене D-005 зафиксировано лишь в отчёте исполнителя — стоит перенести в
ORCH3_DECISIONS/ADR (иначе следующий ревьюер или стенд будет считать это нарушением).

### 4.7 Мелкие несогласованности R2-стенда и API

- `CB_PACK_MATERIAL=0` задокументирован как «без бюджетного ограничения материала»
  (`tool/orch3/cost_bench/bench.dart:220`), но фактически передаёт `maxMaterialTokens: 0`
  (`:227-234`) → `unit_pack.dart:164` отключает **всякую** упаковку (0 + x ≤ 0 ложно).
  Стенд, запущенный с «без лимита», незаметно померит `CB_PACK=0`-поведение.
- `UnitPack.isSingle` использует глобальный `kPackMinUnits`, а не `UnitPackLimits.minUnits`
  (`unit_pack.dart:91` vs `:65`); генератор при этом уважает `limits.minUnits`
  (`packed_unit_cards_generator.dart:158,248`). Сейчас геттер используется только юнит-тестом,
  но публичный API расходится с конфигурацией.
- В live/bench-артефактах поле `prompt` захардкожено `'gen-ru-v13'` (`bench.dart:503`), хотя
  прод уже `gen-ru-v14` (`system_prompt.dart:26`) — артефакты R2 подписаны старой версией.

---

## 5. Ремень безопасности: что ещё проверял и не нашёл

- Скрытых подмен дефолтов среза нет: `unitQuotas` по умолчанию `const []`, `GenerationReport`-поля
  nullable, `clockProvider` новый; правки констант `max_tokens`/промпта — чужие срезы (R3-2/R1),
  R2 их не трогал.
- Забытых call-sites нет: `_generatorFor` вызывается во всех трёх путях (материалы/ prompt-only/
  resume); `unitQuotas` пробрасывается `CardsPartGenerator → GenerationRequest → CardGenerationService
  → generation_prompt`; `_reportOf` получил `account` во всех вызовах; prompt-only и `generatorFactory`
  упаковку не включают.
- Секретов/тел запросов в новых логах нет; `_auditPacking` содержит только счётчики паков.
- Мёртвых кодов в новых файлах не нашёл: `UnitPackLimits.minUnits` используется генератором,
  `PackRoutingResult.routedCards` — тестами/агрегацией; единственный «недокрученный» — `isSingle` (4.7).
- Откат не «половинчатый»: при `unitPacking: null` в проде не остаётся второй параллельной ветки
  (старый генератор — тот же класс, упаковка просто не выбирается).

---

## 6. Доказательства (артефакты, не утверждения)

1. `.dsh-orch3-s2-R2-red.log` — assertion-level RED; `.dsh-orch3-s2-R2-green.log` — `All tests passed!`
   (73); `.dsh-orch3-s2-R2-analyze.log` — `No issues found!`; `.dsh-orch3-s2-R2-prompt-regression.log` —
   132 passed (байты промпта/схема).
2. `.dsh-orch3-s2-R2-injection.log:121-122` — `s2base calls=125 cost=0.728485 accepted=44/50`;
   `s2pack calls=51 cost=0.243518 accepted=49/50`; `:41-42` — S1 5/5 вызовов, ¥0.182745 в обоих режимах.
3. `orchestration/orch3/bench/summary.csv` + `S0-…-r2s0b2/r2s0p2`, `S2-…-r2s2b2/r2s2p3.json`:
   cards 38→8 (S0), 83→10 (S2); critic 32→33/42→41; `pack {packs:8, multi_unit_calls:8, unrouted:0,
   order_violations:0, over_quota_dropped:0, pack_unsafe:false}`; `cross_unit_leak=0`.
4. Live-контроль после R1+R2: `orchestration/orch3/quality/s2_r1r2b/{bio,lab_all,fixture5}/summary.json`
   — leak=0, accepted 30/30, 30/30, 50/50 (12 вызовов, 30 юнитов), `units[*].accepted ≤ planned`.
   `.dsh-orch3-live-v143-S1.log` (19:11) — текущее дерево компилируется и прогоняет P-путь.
5. DoD-4: `deepseek_pricing_test.dart` (22), `generation_report_cost_test.dart` (5),
   `generation_p_path_timing_test.dart` (2), `generation_preview_report_test.dart` (11),
   `generation_peak_tariff_hint_test.dart` (5) — присутствуют и содержательны; ARB валиден,
   сгенерированные `AppLocalizations` содержат оба метода; тариф/цены сверены с
   `baseline/pricing_notes.md` и арифметикой (0.002608/0.005216/0.001953).
6. Журналы DoD-4/R8 отсутствуют (см. 4.4) — это единственная непроверяемая часть; код проверен
   статически.

---

## 7. Условия merge (по совокупности)

1. Исправить двойной счёт `httpCalls` (4.1) и, желательно, оценивать `tokenEstimate` на resume (4.2).
2. Приложить `fvm flutter analyze --no-pub` и целевые тесты **в текущем дереве** (после правок DoD-4)
   сохранённым логом; добить логом `provenance_stage_test` (+ routing 8, не 9) и поправить
   перечисление GREEN в `S2-R2-impl.md` (4.3–4.4).
3. Либо переименовать строку в «Цена запросов карточек», либо включить critic/image usage (4.5);
   записать смену D-005 в ORCH3_DECISIONS/ADR и убрать устаревший комментарий стенда (4.6, 4.7).
4. Блокеров и дефектов кода, ломающих контракты (GH-02, provenance, A8.4, схема, секреты,
   тариф), **не найдено**. S1 байт-в-байт, откат строкой, паки/маршрутизация и тарифы
   соответствуют плану.
