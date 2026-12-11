# S5-P1b-I · Implementer (GREEN) — проводка W4 в генератор (часть 2/3)

**Роль:** Implementer. Правки в `lib/**`; тесты не ослаблять. **Лог:** `.dsh-orch3-s5-P1b-green.log`.
**Спецификация — RED-тесты (читай их первыми, они фиксируют имена):**
`test/generation/concept_skeleton_w4_test.dart`, `test/integration/concept_skeleton_p_path_test.dart`,
`test/guards/skeleton_prefix_stability_test.dart` (уже зелёный — не ломать).

## Задача (6 файлов, ≤ ~350 строк)
1. `lib/domain/generation/plan/concept_skeleton.dart` — добавь
   `final class ConceptSkeletonSettings { const ConceptSkeletonSettings({this.maxConcepts = 24}); final int maxConcepts; }`.
2. `lib/domain/generation/generation_request.dart` — поле `final String? skeletonBlock;` (рядом с
   `rulesBlock`), в конструкторе/copyWith по образцу `rulesBlock`.
3. `lib/api/generation/cards_part_generator.dart` — `generate(...)` получает optional
   `String? skeletonBlock` и кладёт его в `GenerationRequest`.
4. `lib/api/generation/unit_cards_generator.dart`:
   * ctor: `ConceptSkeletonCaller? skeletonCaller`, `ConceptSkeletonSettings? skeletonSettings`,
     `Map<String, ConceptSkeleton>? skeletonCache`, `FilterMask skeletonMask = FilterMask.empty`;
   * в `_generateUnit` **до** `while (remaining > 0)` (`:297`): если `skeletonCaller != null &&
     skeletonSettings != null` — один раз на `unitId` вызвать `buildSkeleton(unitId:, material: materials)`
     (кэш: `skeletonCache ??= {}`, пустой скелет тоже кэшируется), отфильтровать концепты
     `skeletonMask` (по `ConceptType`), взять не более `settings.maxConcepts`, собрать
     `ConceptSkeleton(unitId:, concepts: ...)`; `skeletonBlock = filtered.isEmpty ? null : filtered.promptBlock`;
   * наливочные части: `if (skeletonActive) reasoningOverride = ReasoningMode.disabled`
     **после** ветки `targetedRepair` (repair-приоритет не ломать), иначе прежняя логика;
   * в `unitParts.generate(...)` передавай `skeletonBlock: skeletonBlock`.
5. `lib/api/generation/card_generation_service.dart` — прокинуть `skeletonBlock: request.skeletonBlock`
   в сборщик промпта (там, где передаётся `rulesBlock`).
6. `lib/api/generation/generation_p_path.dart`:
   * ctor: `this.conceptSkeleton`, `this.skeletonCaller` (шов инъекции для тестов);
   * в `_generatorFor` (`:1460`): передать `skeletonCaller` (или создать
     `HttpConceptSkeletonCaller(transport: ..., apiKeyStore: ..., account: scope.account, audit: ...)`
     если `conceptSkeleton != null`, а инъекции нет), `skeletonSettings: conceptSkeleton`,
     `skeletonMask: scope.filterMask` (если поле есть; иначе — `filterMask` раннера), общий
     `skeletonCache` (поле раннера);
   * упаковка: `packing != null && !twoPhase && conceptSkeleton == null` (W4 без упаковки);
   * `_promptVersions` — добавить `'skeleton': conceptSkeletonPromptVersion` только при включённом W4.

## Проверки (все в evidence)
```powershell
$env:Path="C:\Users\piotr\fvm;"+$env:Path
fvm dart format <6 файлов>
fvm flutter analyze --no-pub
fvm flutter test --no-pub test/generation/concept_skeleton_w4_test.dart test/integration/concept_skeleton_p_path_test.dart test/guards/skeleton_prefix_stability_test.dart
fvm flutter test --no-pub test/unit/api/generation/unit_cards_generator_hybrid_test.dart test/unit/api/generation/unit_cards_generator_concurrency_test.dart test/integration/generation_p_path_injection_test.dart test/integration/generation_p_path_wiring_test.dart
```
Оба прогона тестов — зелёные; `analyze` 0. Если существующий тест падает из-за байтов/счётчиков —
**не правь его**: status=blocked с падением (значит, продакшн-путь изменился).

## Запреты
Не трогать: `targeted_coverage_repair.dart` (repair остаётся `enabled=false`), `decks_screen.dart`,
`app_tokens.dart`, `test/**`, `test/live/**`, `tool/**`. Никаких коммитов/git-мутаций. Ключи не печатать.

## Формат ответа
`{status, files, diff_lines, evidence[{command,exit_code,excerpt}], notes, blockers}`
