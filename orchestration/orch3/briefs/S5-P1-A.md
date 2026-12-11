# S5-P1-A · Auditor (read-only) — карта W4 «план → наливка»

**Роль:** Auditor, **только чтение**. Никаких правок в `lib/`, `test/`, `tool/`. Отчёт — файл.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm).
**Выход:** `orchestration/orch3/results/S5-W4-integration-points.md` — карта с **`file:line`** на каждый пункт.

## Что такое W4 (контракт из `orchestration/orch5/W3-DECISION.md` §6)
1. Один **reasoning-вызов на юнит** → JSON-скелет концептов `{"concepts":[{"id","text","kind"}]}`,
   600–1000 выходных токенов, **без карточек**.
2. Генерация карточек с **reasoning off** строго по скелету: квота ≥ 1 карточка на концепт, дедуп по
   скелету, `FilterMask` не даёт выйти за широту.
3. Цель: вернуть широту, которую теряет дешёвая база (S0-11 «виды потерь», S0-14 «реверс двумя
   фазами» терялись именно на reasoning-off базе).

## Что найти и описать (с точными file:line)
1. **Где генерируется текст карточек по юниту**: `lib/api/generation/generation_p_path.dart`,
   `lib/api/generation/cards_part_generator.dart`, `lib/api/generation/unit_cards_generator.dart`,
   `lib/api/generation/card_generation_service.dart`, `lib/domain/generation/acceptance/round_loop.dart`.
   Для каждого — что за стадия, кто формирует `GenerationRequest`, где ставится `reasoning`.
2. **Где формируется промпт**: `lib/api/generation/generation_prompt.dart` — переменный хвост
   (`<task>`, `<part>`, `<focus>`, `<cards>`, `<context_only>`, `<already_created>`, `<rules>`).
   Куда безопасно добавить блок `<plan>`/`<skeleton>` (после `</wishes>`, чтобы стабильный префикс
   `<materials>` не ломался), и где уже вставляется `<rules>` из UICE.
3. **Где считается квота/план**: `quota_planner.dart`, `card_allocator.dart`, `output_batch_planner.dart`,
   `generation_plan.dart`; инварианты GH-02 (`Σквот == N`, `accepted ≤ planned`, честный недобор).
4. **Где находится приёмка и дедуп**: `acceptance/round_loop.dart`, `acceptance/coverage_state.dart`,
   `dedup`, `critic`; как передаются уже принятые карточки (`front`).
5. **Как двухфазный шов уже встроен** (`generation_p_path.dart:1443-1472`,
   `round_loop.dart:625,1252`, `targeted_coverage_repair.dart`): что можно переиспользовать для W4,
   что нельзя (repair должен остаться `enabled=false`).
6. **Как UICE-преflight и `FilterMask` доходят до запроса** (`generation_runner.dart:103`,
   `uice_preflight.dart`, `generation_run.dart` — `filterMask`/`rulesBlock`).
7. **Где живёт live-стенд** (`test/live/generation_bench_live_test.dart`) и какие env-флаги уже есть
   (`TEZO_BENCH_TWO_PHASE`, `TEZO_BENCH_PATCH`): какой минимальный флаг нужен для W4 и где именно его
   читать (строка).
8. **Какие существующие тесты упадут/потребуют правки** при добавлении стадии скелета (перечисли
   файлы и почему) — важно для allowlist П6.

## Запреты
* Ничего не менять в дереве, кроме своего отчёта в `orchestration/orch3/results/`.
* Не запускать live-вызовы, не трогать `live_cost.jsonl`.
* Утверждения — только с `file:line`; если чего-то нет — писать «отсутствует», а не догадку.

## Формат ответа (схема)
`{status, report_path, findings: [{item, file_line, summary}], risks: [...], notes}`
