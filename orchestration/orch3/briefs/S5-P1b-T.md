# S5-P1b-T · Test-author (RED) — проводка W4 в генератор (часть 2/3)

**Роль:** Test-author, только `test/**`. **Лог:** `.dsh-orch3-s5-P1b-red.log`.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm).
**Зависимость:** P1a уже в дереве (`ConceptSkeleton`, `ConceptSkeletonCaller`, `skeletonBlock`).

## Что проверяем (контракт проводки)
1. **Один скелет-вызов на юнит за прогон**, даже если у юнита несколько частей/волн:
   `UnitCardsGenerator` получает `ConceptSkeletonCaller? skeletonCaller` + `ConceptSkeletonSettings?`
   и кэширует результат по `unitId`.
2. **Наливка идёт с reasoning off**: каждый `GenerationRequest`, ушедший в `PayloadCardCaller`
   на стадии наливки (после скелета), имеет `reasoningOverride == ReasoningMode.disabled`.
   Скелет-вызов идёт один раз с reasoning providerDefault (проверяется в P1a).
3. **Скелет доходит до промпта**: `GenerationRequest.skeletonBlock` (или `skeleton`) попадает в
   `CardsPartGenerator` → `buildGenerationUserContent(skeletonBlock:)`; `<skeleton>` есть в
   user-content каждой наливочной части.
4. **`FilterMask` применён к концептам до промпта**: концепты запрещённых `ConceptType`
   не попадают в `<skeleton>` (маска `FilterMask.empty` — все остаются).
5. **Инварианты GH-02 не нарушены**: `Σквот == planned`, `accepted ≤ planned`, пустой скелет
   (fail-open) не отменяет генерацию и не меняет число наливочных запросов относительно прогона
   без скелета (по каждому юниту — то же число частей).
6. **Продакшн-путь без настроек байт-в-байт прежний**: `GenerationPPathRunner` без
   `ConceptSkeletonSettings` не делает скелет-вызовов, и user-content не содержит `<skeleton>`.
7. **prompt-only/сканы**: синтетический юнит `kPromptOnlyUnitId` и scan-юнит скелет не строят.
8. **Общие имена (зафиксированы):** `ConceptSkeletonSettings({int maxConcepts = 24})` в
   `lib/domain/generation/plan/concept_skeleton.dart`; у `UnitCardsGenerator` — optional
   `ConceptSkeletonCaller? skeletonCaller`, `ConceptSkeletonSettings? skeletonSettings`,
   `Map<String, ConceptSkeleton>? skeletonCache`, `FilterMask skeletonMask`; у
   `GenerationPPathRunner` — optional `ConceptSkeletonSettings? conceptSkeleton`.
   Счётчики отчёта (skeletonCalls/concepts) в этой части **не проверяются** — они уходят в P1c.


## Файлы тестов
1. `test/generation/concept_skeleton_w4_test.dart` — пункты 1–5 на фейковых портах
   (образцы: `test/unit/api/generation/unit_cards_generator_hybrid_test.dart`,
   `test/generation/two_phase_generator_test.dart`, `test/generation/targeted_coverage_repair_test.dart`).
   Фейковый `ConceptSkeletonCaller` считает вызовы и отдаёт 3 концепта.
2. `test/integration/concept_skeleton_p_path_test.dart` — пункты 6–7 сквозь `GenerationPPathRunner`
   с фейковыми портами (образец `test/integration/generation_p_path_injection_test.dart`,
   `generation_p_path_wiring_test.dart`): число скелет-вызовов == числу юнитов; число наливочных
   запросов равно прогону без настроек; без `ConceptSkeletonSettings` — 0 скелет-вызовов и нет
   `<skeleton>`; prompt-only — 0.
3. `test/guards/skeleton_prefix_stability_test.dart` — префикс стабилен: внутри частей одного юнита
   различается только `<cards>`, между волнами — только `<coverage>`; `<skeleton>` присутствует
   во всех и одинаков (L1-кэш не ломается).

## Требования
* Новые поля/параметры (`ConceptSkeletonSettings`, `skeletonCaller`, `skeletonBlock`/`skeleton`,
  поля отчёта) могут ещё не существовать → **compile-level RED** допустим; перечисли отсутствующие
  символы в `notes` из `fvm flutter analyze`.
* Не править существующие тесты; не использовать skip/ignore; `lib/**` не трогать.
* `fvm dart format` + `fvm flutter analyze --no-pub` по новым файлам; результат — в evidence.

## Формат ответа (схема)
`{status, files, evidence[{command,exit_code,excerpt}], notes}`
