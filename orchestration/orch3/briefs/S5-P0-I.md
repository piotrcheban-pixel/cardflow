# S5-P0-I · Implementer (GREEN) — контракт UICE

**Роль:** Implementer. Пишешь production-код `lib/**` и ARB; **тесты не ослабляешь**.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm).
**Вход:** бриф `orchestration/orch3/briefs/S5-P0-T.md` + RED-тесты из предыдущего шага.
**Лог:** `.dsh-orch3-s5-P0-green.log`.

## Задача: четыре точечных правки (≤ ~120 строк, ≤ 6 файлов)

1. **`suggestedFixes` вместо `details`** в `lib/core/intent/ambiguity_conflict_validator.dart`:
   * `final List<String> suggestedFixes` (непустой у всех `ValidationAmbiguous`; 1–3 короткие подсказки
     на причину, например: «Выберите: ровно N карточек ИЛИ полное покрытие»);
   * обнови все 6 конструкторов в валидаторе, `lib/api/generation/uice_preflight.dart:131`,
     `lib/core/generation/generation_orchestrator.dart:374` (передавай осмысленные подсказки);
   * `toString()` — без `details`; **не добавляй** обратно поле `details`.
2. **6-й reasonCode `negativeOrZeroCount`**:
   * добавь в `enum ValidationReasonCode` (порядок — после `zeroCountFullCoverageConflict`);
   * правило в `validate()`: `exactCardCount != null && exactCardCount <= 0` при непустом тексте документа
     → `ValidationAmbiguous(negativeOrZeroCount)` с `userMessage` и `suggestedFixes`;
   * **приоритет:** если одновременно требуется полное покрытие — остаётся
     `zeroCountFullCoverageConflict` (не ломай существующий тест).
3. **Порог pairing 0.8**: `lib/core/document/pairing_pipeline.dart:21` →
   `const double kPairingConfidenceThreshold = 0.8;` + doc-комментарий: «порог брифа; 0.75 пропускал пары
   с частичным совпадением нумерации (шум)». Логику сравнения не меняй (`< threshold` → human review).
4. **Маппинг reasonCode → ARB** (для P4): в `lib/ui/generation/generation_error_message.dart` добавь
   `String validationReasonMessage(AppLocalizations l10n, ValidationReasonCode code)` — `switch` по всем
   6 кодам; импорт `package:tezo/core/intent/ambiguity_conflict_validator.dart` (UI-слой может зависеть
   от core, не наоборот). В `lib/l10n/app_ru.arb` добавь 6 ключей
   `generationIntentReason<Code>` (`...ContradictoryFormat`, `...ZeroCountFullCoverageConflict`,
   `...OutOfScopeRange`, `...OutOfDomainIntent`, `...SelfContradictoryConstraints`,
   `...NegativeOrZeroCount`) с русскими текстами и `description`. После правки ARB — `fvm flutter gen-l10n`.

## Проверки GREEN (обязательно, вывод — в evidence)
```powershell
$env:Path="C:\Users\piotr\fvm;"+$env:Path
fvm flutter gen-l10n
fvm flutter analyze --no-pub
fvm flutter test --no-pub test/intent/s5_contract_alignment_test.dart test/document/s5_pairing_threshold_test.dart test/ui/generation/intent_reason_message_test.dart
fvm flutter test --no-pub test/intent test/document test/ui/generation
```
Все три целевых файла — зелёные; `analyze` — 0 issues. Полный прогон всего набора делать не нужно
(это П6 отдельно), но `test/intent`, `test/document`, `test/ui/generation` — обязательно.

## Запреты
* Не менять `decks_screen.dart`, `app_tokens.dart`, `targeted_coverage_repair.dart`.
* Не трогать другие поля `ValidationAmbiguous` (`reasonCode`, `userMessage`) и публичные имена классов.
* Не добавлять зависимостей; не отключать анализатор; не править тесты (кроме случая, когда тест
  требует именно старого имени — тогда зафиксируй это отдельным пунктом в результате).
* Никаких коммитов, `git add .`, `reset`, `clean`, `stash`, `checkout --`.

## Формат ответа (схема)
`{status, files: [...], evidence: [{command, exit_code, excerpt}], diff_lines, notes, blockers}`
