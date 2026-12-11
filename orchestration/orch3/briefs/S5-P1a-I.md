# S5-P1a-I · Implementer (GREEN) — ядро скелета концептов (W4, часть 1/3)

**Роль:** Implementer. Правки только в `lib/**`, `docs/prompts/**`; тесты не ослаблять.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm).
**Вход:** бриф `orchestration/orch3/briefs/S5-P1a-T.md` + RED-тесты
`test/unit/api/generation/concept_skeleton_prompt_test.dart`,
`test/unit/api/generation/concept_skeleton_caller_test.dart`.
**Лог:** `.dsh-orch3-s5-P1a-green.log`.

## Задача: реализовать ровно контракт из P1a-T (§«Контракт»), ≤ 6 файлов
1. `lib/domain/generation/plan/concept_skeleton.dart` — `SkeletonConcept`, `ConceptSkeleton`
   (`isEmpty`, `promptBlock`), `ConceptSkeletonCaller`.
   * `promptBlock` — строки `- <id> | <kind> | <text>` через `\n`, `null` при пустом;
   * `kind` — существующий `TargetKind` (`lib/domain/generation/coverage/coverage_element.dart`),
     wire-имя бери из его имени (проверь, как он сериализуется в этом файле; не выдумывай новое).
2. `lib/api/prompts/concept_skeleton_prompt.dart` — `conceptSkeletonPromptVersion = 'concept-skeleton-v1'`,
   статический `conceptSkeletonSystemPrompt` (без подстановки материала — кэш-дружелюбный префикс),
   `conceptSkeletonResponseSchema` (strict-схема из брифа).
3. `docs/prompts/concept-skeleton-v1.txt` — побайтовая копия промпта (UTF-8, `\n`, без BOM).
4. `lib/api/generation/http_concept_skeleton_caller.dart` — по образцу
   `lib/api/generation/http_card_critic.dart:39-160`:
   * один запрос на юнит: `temperature: 0`, `ReasoningMode.providerDefault`, strict-схема,
     `maxOutputTokens` 3000 (допустимо 2048–4096), `response_format` через существующий
     `provider_schema`/адаптер (как критик), `apiKeyStore.read(account.id)`;
   * разбор JSON: `{"concepts":[...]}`; отбрасывай неизвестный `kind`, пустой `text` и `text` > 120;
   * **fail-open**: любой битый/пустой/truncated ответ → `ConceptSkeleton(unitId: ..., concepts: [])`,
     без исключения; отмена (`CancelToken`) не глотается;
   * audit: `audit?.add(stage: 'skeleton', message: '...')` один раз на вызов, без секретов.
5. `lib/api/generation/generation_prompt.dart` — новый optional-параметр `String? skeletonBlock`
   (после `rulesBlock`, `:54`), вставка блока **после `</rules>`/`</wishes>`, до `\n<task>`** (`:96-104`).
   При `null`/пустой — **байты не меняются**. Никаких других изменений порядка блоков.

## Обязательные проверки (все в evidence)
```powershell
$env:Path="C:\Users\piotr\fvm;"+$env:Path
fvm dart format lib/domain/generation/plan/concept_skeleton.dart lib/api/prompts/concept_skeleton_prompt.dart lib/api/generation/http_concept_skeleton_caller.dart lib/api/generation/generation_prompt.dart
fvm flutter analyze --no-pub
fvm flutter test --no-pub test/unit/api/generation/concept_skeleton_prompt_test.dart test/unit/api/generation/concept_skeleton_caller_test.dart
fvm flutter test --no-pub test/unit/api/generation/generation_prompt_units_test.dart test/guards/prompt_prefix_stability_test.dart
```
Все четыре — зелёные, `analyze` 0. Лог — `.dsh-orch3-s5-P1a-green.log`.

## Запреты
* Не трогать: `generation_p_path.dart`, `unit_cards_generator.dart`, `cards_part_generator.dart`,
  `card_generation_service.dart`, `targeted_coverage_repair.dart`, `decks_screen.dart`, `app_tokens.dart`,
  `test/**`, `tool/**`, `test/live/**`.
* Не менять существующие публичные сигнатуры, кроме добавления optional-параметра `skeletonBlock`.
* Никаких новых зависимостей, никаких коммитов/git-операций, ключи не печатать.
* Если какие-то существующие тесты промпта падают из-за вставки — **не правь их**: остановись,
  status=blocked, покажи падение (это будет значить, что вставка нарушила стабильный префикс).

## Формат ответа (схема)
`{status, files, diff_lines, evidence[{command,exit_code,excerpt}], notes, blockers}`
