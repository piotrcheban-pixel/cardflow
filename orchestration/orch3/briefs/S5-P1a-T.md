# S5-P1a-T · Test-author (RED) — ядро скелета концептов (W4, часть 1/3)

**Роль:** Test-author. Пишешь **только тесты** в `test/**`. `lib/**` не трогаешь.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm).
**Лог:** `.dsh-orch3-s5-P1a-red.log`.
**Контекст:** W4 «план → наливка» (`orchestration/orch5/W3-DECISION.md` §6, карта
`orchestration/orch3/results/S5-W4-integration-points.md` §9.1–9.5). Стадия 1/3 — ядро:
домен-модель скелета, промпт-блок, порт и HTTP-вызыватель. Проводка в генератор — в P1b.

## Контракт (зафиксирован, менять нельзя)

### 1. `lib/domain/generation/plan/concept_skeleton.dart` (новый)
```dart
final class SkeletonConcept {
  const SkeletonConcept({required this.id, required this.text, required this.kind});
  final String id;      // 'c1'..'cN', уникален внутри юнита
  final String text;    // дословный якорь из материала, ≤ 120 символов
  final TargetKind kind; // package:tezo/domain/generation/coverage/coverage_element.dart
}

final class ConceptSkeleton {
  const ConceptSkeleton({required this.unitId, required this.concepts});
  final String unitId;
  final List<SkeletonConcept> concepts;
  bool get isEmpty;
  /// Готовые строки `- <id> | <kind> | <text>`; `null` при пустом скелете.
  String? get promptBlock;
}

abstract interface class ConceptSkeletonCaller {
  Future<ConceptSkeleton> buildSkeleton({
    required String unitId,
    required String material,
  });
}
```

### 2. `lib/api/prompts/concept_skeleton_prompt.dart` (новый) + `docs/prompts/concept-skeleton-v1.txt`
* `const String conceptSkeletonPromptVersion = 'concept-skeleton-v1';`
* `const String conceptSkeletonSystemPrompt` — статический (L1-кэш-дружелюбный) промпт: «выпиши
  образовательные концепты материала; верни ТОЛЬКО JSON `{"concepts":[{"id","text","kind"}]}`;
  `text` — дословная подстрока материала ≤ 120 символов; `kind` из перечня; 5–30 концептов;
  карточки НЕ генерируй».
* `const Map<String, Object?> conceptSkeletonResponseSchema` — strict JSON-схема (object, required
  `concepts`, `additionalProperties: false`, элементы `{id,text,kind}`, `kind` — enum видов
  `TargetKind` в wire-именах).
* `docs/prompts/concept-skeleton-v1.txt` — **побайтовая копия** `conceptSkeletonSystemPrompt`
  (паттерн `docs/prompts/gen-ru-v5.txt` + `test/unit/api/generation/prompt_test.dart:437`).

### 3. `lib/api/generation/http_concept_skeleton_caller.dart` (новый)
```dart
class HttpConceptSkeletonCaller implements ConceptSkeletonCaller {
  HttpConceptSkeletonCaller({
    required this.transport, required this.apiKeyStore, required this.account,
    this.adapters = generationAdapters,
    this.normalizer = const ProviderResponseNormalizer(),
    this.maxOutputTokens = 3000,
    this.audit, SchemaCompatProfile? compat,
  });
}
```
Поведение: один запрос через адаптер/транспорт (`temperature: 0`, reasoning
`ReasoningMode.providerDefault`, strict-схема, `maxOutputTokens` 2048–4096); ответ
`{"concepts":[...]}` → `ConceptSkeleton`; неизвестный `kind`/пустой `text`/`text > 120` —
концепт отбрасывается; пустой/битый/truncated ответ → `ConceptSkeleton(concepts: [])`
(**fail-open, без исключения**); запись в audit со стадией `'skeleton'`.

### 4. Вставка блока в промпт
`buildGenerationUserContent(..., String? skeletonBlock)` (`lib/api/generation/generation_prompt.dart:42-56`):
блок рендерится **после `</rules>`** (или после `</wishes>`, если правил нет) и **до `<task>`**:
```
<skeleton>
- c1 | definition | ...
</skeleton>
```
`null`/пустая строка → байты промпта **не меняются** (это отдельное зелёное требование).

## Тесты (2 файла)

### `test/unit/api/generation/concept_skeleton_prompt_test.dart`
1. `conceptSkeletonSystemPrompt` побайтово равен `docs/prompts/concept-skeleton-v1.txt` (читай `File`
   как `List<int>`, сравнивай байты; кодировка UTF-8, `\n`).
2. Схема: `conceptSkeletonResponseSchema['type'] == 'object'`,
   `additionalProperties == false`, `required` содержит `concepts`, у элемента `additionalProperties ==
   false`, `kind` — enum, покрывающий **все** значения `TargetKind` wire-именем.
3. `buildGenerationUserContent(..., rulesBlock: 'R', skeletonBlock: '<skeleton>\n- c1 | definition | X\n</skeleton>')`
   → `<skeleton>` стоит **после** `</rules>` и **до** `<task>` (индексы `indexOf`).
4. `buildGenerationUserContent(... , skeletonBlock: null)` байт-в-байт равен вызову **без** параметра
   `skeletonBlock` (сравни строки).
5. `ConceptSkeleton(unitId: 'u1', concepts: [])`: `isEmpty == true`, `promptBlock == null`;
   непустой скелет: `promptBlock` содержит `- c1 |` и не содержит `<task>`.

### `test/unit/api/generation/concept_skeleton_caller_test.dart`
Используй существующий образец фейкового транспорта/аккаунта — `test/unit/api/generation/http_card_critic_test.dart`
(если нет, найди ближайший `http_*_test.dart` с `GenerationTransport`-фейком; НЕ копируй сеть).
1. Успешный JSON: `{"concepts":[{"id":"c1","text":"виды потерь","kind":"classification"}, ...]}`
   → 2 концепта, `kind` смапплен в `TargetKind`, `id` сохранены, `promptBlock` содержит оба.
2. Тело запроса: `temperature == 0`, reasoning включён (`thinking` отсутствует или `enabled` для
   openai-compatible), `max_tokens`/`maxOutputTokens` в диапазоне 2048–4096, `response_format` задан,
   системный промпт содержит `conceptSkeletonPromptVersion`-текст (проверь маркер `\| c1` не нужен —
   достаточно маркера `"concepts"` в system или user).
3. Невалидный JSON (`'not json'`) → `ConceptSkeleton.isEmpty == true`, исключения нет.
4. `kind: "unknown_kind"` и `text: "  "` отбрасываются; `text` длиной 130 → отбрасывается.
5. Audit: после вызова в `GenerationAuditLog` есть запись стадии `skeleton`.

## Требования к RED
* Символы новые → **compile-level RED** для обоих файлов; это допустимое исключение (как в P0),
  в `notes` честно укажи имена отсутствующих символов из вывода `fvm flutter analyze`.
* Никаких `skip`/`ignore`, никаких правок `lib/**` и существующих тестов.
* Форматирование: `fvm dart format <файлы>` (идемпотентно), проверь `fvm flutter analyze --no-pub <файлы>`.

## Формат ответа (схема)
`{status, files, evidence[{command,exit_code,excerpt}], notes}`
