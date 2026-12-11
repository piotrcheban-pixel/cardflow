# S5-P0-R · Reviewer — контракт UICE (независимая проверка)

**Роль:** Reviewer. Ничего не правишь: только читаешь diff, запускаешь read-only проверки, выносишь вердикт.
**Репозиторий:** `C:\Users\piotr\OneDrive\Desktop\CardFlow` (Flutter, fvm).
**Вход:** `orchestration/orch3/briefs/S5-P0-I.md` (что требовалось), тесты P0
(`test/intent/s5_contract_alignment_test.dart`, `test/document/s5_pairing_threshold_test.dart`,
`test/ui/generation/intent_reason_message_test.dart`).

## Что проверить (по пунктам, с evidence)
1. **Diff**: `git diff -- lib` — посмотри каждый файл. Оцени: соответствует ли брифу, нет ли лишнего,
   не изменены ли `lib/ui/decks/decks_screen.dart`, `lib/ui/theme/app_tokens.dart`,
   `lib/domain/generation/acceptance/targeted_coverage_repair.dart` (должны быть нетронуты).
2. **`suggestedFixes`**: поле есть, `details` нет; непустые осмысленные подсказки у всех 6 причин
   (не общая заглушка); `toJson`/`toString` консистентны; `uice_preflight.dart` и
   `generation_orchestrator.dart` передают подсказки.
3. **`negativeOrZeroCount`**: срабатывает при 0 и отрицательном `exactCardCount` на непустом документе;
   приоритет `zeroCountFullCoverageConflict` при «0 + полное покрытие» сохранён; на пустом документе
   правило не срабатывает (проверь тестом/чтением).
4. **Порог 0.8**: константа и дефолт `PairingPipeline`; логика `< threshold → needsHumanReview` не
   изменена; doc-комментарий содержит обоснование (не только «по брифу»).
5. **l10n**: 6 ARB-ключей, тексты по-русски, без машинных имён кодов, `gen-l10n` прогнан
   (`app_localizations*.dart` изменены согласованно); `validationReasonMessage` — `switch` без `default`,
   все коды покрыты (проверь отсутствие неиспользуемых веток).
6. **Тесты не ослаблены**: `git diff -- test` пуст (новые файлы untracked — ок); нет `skip`, `// ignore:`,
   удалённых `expect`.
7. **Регрессии**: сам запусти
   `$env:Path="C:\Users\piotr\fvm;"+$env:Path; fvm flutter analyze --no-pub`,
   `fvm flutter test --no-pub test/intent test/document test/ui/generation test/guards/ru_strings_test.dart test/guards/architecture_test.dart`
   и приведи итоговые строки. Запрещено менять дерево; разрешены только read-only команды.
8. **Границы**: нет коммитов/git-мутаций (проверь `git log --oneline -1` = `3b2c219d`), нет изменений
   в `test/live/**`, `tool/**`, `orchestration/**` (кроме твоего отчёта).

## Вердикт
`approve` только если пункты 1–8 без замечаний уровня blocker/major. Иначе `request_changes` со списком
`{severity: blocker|major|minor, file:line, what, why}`. Minor не блокируют approve, но перечисляются.

## Формат ответа (схема)
`{verdict: "approve"|"request_changes", issues: [{severity, file_line, what, why}], evidence: [{command,exit_code,excerpt}], notes}`
