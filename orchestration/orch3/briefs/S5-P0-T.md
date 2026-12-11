# S5-P0-T · Test-author (RED) — контракт UICE

**Роль:** Test-author. **Пишешь только тесты** в `test/**`; production-код (`lib/**`) не трогаешь.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter через fvm).
**Запуск тестов:** `$env:Path="C:\Users\piotr\fvm;"+$env:Path; fvm flutter test --no-pub <file>`.
**Лог красной фазы:** сохрани весь вывод в `.dsh-orch3-s5-P0-red.log` (в корне репо).

## Контекст
Сессия 5, фаза P0. Нужно привести контракт UICE к брифу Сессии 4. Сейчас есть 3 расхождения:

1. `ValidationAmbiguous` несёт поле `details`, а бриф требует `suggestedFixes` (`List<String>`).
   Файл: `lib/core/intent/ambiguity_conflict_validator.dart:46-71`.
2. В `enum ValidationReasonCode` 5 кодов; бриф требует 6-й — `NEGATIVE_OR_ZERO_COUNT`
   (`exactCardCount ≤ 0` при непустом документе).
3. `kPairingConfidenceThreshold = 0.75` (`lib/core/document/pairing_pipeline.dart:21`), бриф требует `0.8`.

## Что написать (RED на текущем коде)

Создай **два** файла тестов (не правь существующие, чтобы не конфликтовать с allowlist):

### 1. `test/intent/s5_contract_alignment_test.dart`
* `suggestedFixes` присутствует и непуст. Так как поля ещё нет, обращайся через `dynamic`, чтобы тест
  компилировался и падал **поведенчески** с внятным сообщением:
  ```dart
  final dynamic ambiguous = validation;
  expect(ambiguous.suggestedFixes, isA<List<String>>(), reason: 'ValidationAmbiguous.suggestedFixes отсутствует (сейчас details)');
  expect((ambiguous.suggestedFixes as List<String>), isNotEmpty);
  ```
  Проверь хотя бы 3 разных `reasonCode` (например, `contradictoryFormat`, `outOfDomainIntent`,
  `outOfScopeRange`): подсказки непусты и различаются по смыслу (сравни `join('|')`).
* `NEGATIVE_OR_ZERO_COUNT`: собери `UserHardConstraints` с `exactCardCount: 0` и с `exactCardCount: -3`
  для непустого `DocumentStructureReport` → `validator.validate(...)` возвращает
  `ValidationAmbiguous` с `reasonCode.name == 'negativeOrZeroCount'`, непустым `userMessage` и
  непустым `suggestedFixes`. Ожидание на текущем коде: `ValidationOk` (или иной код) → RED.
* Документ и `DocumentStructureReport` строй через публичные конструкторы, которые уже используют
  существующие тесты (`test/intent/intent_router_test.dart`, `test/document/structure_and_pairing_test.dart`).

### 2. `test/document/s5_pairing_threshold_test.dart`
* `expect(kPairingConfidenceThreshold, 0.8)` — RED (сейчас 0.75).
* Собери документ в формате «вопросы → ответы в конце» с нумерацией и рассогласованием, дающим
  уверенность пары в диапазоне `[0.75, 0.80)`, и проверь, что такая пара получает
  `needsHumanReview == true`. Если подобрать текст под диапазон не удаётся за разумное время, вместо
  этого проверь чистую функцию порога: пара с `confidence = 0.78` (создай через публичный конструктор
  `QaBlockPair`, если он есть; иначе отметь в результате, что пункт недостижим без правки API) →
  `needsHumanReview == true`.

### 3. `test/ui/generation/intent_reason_message_test.dart`
Маппинг `ValidationReasonCode` → строка ARB должен появиться уже сейчас (чтобы P4 был механическим).
Функцию объявлять в `lib/ui/generation/generation_error_message.dart` рядом с `generationErrorCodeMessage`:
```dart
String validationReasonMessage(AppLocalizations l10n, ValidationReasonCode code)
```
Тест: для всех 6 кодов (`contradictoryFormat`, `zeroCountFullCoverageConflict`, `outOfScopeRange`,
`outOfDomainIntent`, `selfContradictoryConstraints`, `negativeOrZeroCount`) результат непуст и все 6 строк
различны. Загрузи `AppLocalizations` так же, как это делают существующие UI-тесты сообщений
(`test/ui/generation/**`, ищи `AppLocalizations.delegate`).
**Честно зафиксируй в результате:** этот файл на текущем коде даёт **compile-level RED** (символ
`validationReasonMessage` отсутствует) — это допустимое исключение для аддитивного API; в логе должно
быть видно имя отсутствующего символа.

## Требования к RED
* Тесты **компилируются** и падают на ассертах (не на компиляции). Допустимо падение через
  `NoSuchMethodError` при `dynamic`-доступе — в выводе должно быть видно `reason` с ожидаемым поведением.
* Никаких `// ignore:`, `skip`, ослаблений существующих тестов. Никаких правок `lib/**`.
* После прогона приведи в `RESULT_V1`: список файлов, точные команды, сколько тестов упало и первые
  строки каждого падения (expected/actual), путь к логу.

## Формат ответа (схема)
`{status: "done"|"partial"|"blocked", files: [...], evidence: [{command, exit_code, excerpt}], red_count, notes, blockers}`
