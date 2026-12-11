# S5-P1c-I · Implementer — проводка W4 в live-стенд (часть 3/3)

**Роль:** Implementer. Правки: `test/live/generation_bench_live_test.dart` (+ при необходимости
`test/live/live_run_report.dart`). **Лог:** `.dsh-orch3-s5-P1c-green.log`.
**Цель:** дать возможность измерить W4 живьём одним флагом, не меняя прод-дефолт.

## Задача
1. **Env-флаг.** Рядом с two-phase-блоком (`:378-380`) добавить:
   ```dart
   final bool skeleton = env['TEZO_BENCH_SKELETON'] == '1';
   if (skeleton && twoPhase) {
     throw StateError('TEZO_BENCH_SKELETON и TEZO_BENCH_TWO_PHASE взаимоисключающие');
   }
   ```
2. **Раннер.** В конструктор `GenerationPPathRunner` (`:480-511`) добавить:
   ```dart
   conceptSkeleton: skeleton ? const ConceptSkeletonSettings() : null,
   transport: skeleton ? transport : null,
   apiKeyStore: skeleton ? keys : null,
   ```
   (`transport` — тот же `RecordingTransport`, чтобы стоимость шла в `live_cost.jsonl`; `keys` — тот же
   `ApiKeyStore`.) `targetedCoverageRepair` оставить как есть (только при `twoPhase`).
3. **Разметка стадии.** В `RecordingTransport.stageOf` (`:194-214`) добавить до проверок генерации:
   ```dart
   if (system == conceptSkeletonSystemPrompt) return 'skeleton';
   ```
   с импортом `package:tezo/api/prompts/concept_skeleton_prompt.dart`.
4. **Сводка.** В `summary` (`:576-634`) добавить `'skeleton_calls': <число вызовов стадии skeleton>` и
   `'skeleton_stage_cost_cny'` (сумма по строкам с `stage == 'skeleton'`), если сводка уже считает
   `byStage`/`costByStage` — переиспользуй существующее поле, не строй новый учёт.
5. **Ничего больше**: `wait`/тайминги/карточки не менять; прод-дефолт (`app_providers.dart`) не трогать.

## Проверки
```powershell
$env:Path="C:\Users\piotr\fvm;"+$env:Path
fvm dart format test/live/generation_bench_live_test.dart
fvm flutter analyze --no-pub test/live/generation_bench_live_test.dart
```
`analyze` — 0 issues. **Live-прогон НЕ запускай** (это делает оркестратор, стоит денег).

## Запреты
Не трогать `lib/**` (кроме 0 строк), `tool/**`, прод-проводку, другие live-тесты. Никаких коммитов.
Ключи не печатать.

## Формат ответа
`{status, files, diff_lines, evidence[{command,exit_code,excerpt}], notes}`
