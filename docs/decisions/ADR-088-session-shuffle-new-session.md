# ADR-088. Новый порядок карточек на каждую новую сессию

**Дата:** 2026-12-08 · **Статус:** принято · **Итерация:** Release Candidate (P5)

## Контекст

Владелец: «при каждом новом запуске сессии карточки должны идти в новом
порядке; продолжение уже начатой сессии порядок не меняет». Проверка кода
показала, что вид порядка различался по режимам:

| Режим | Где формируется | Было |
|---|---|---|
| Classic («Учить») | `ReviewQueue.build` | детерминированный: `due` ASC, затем `createdAt` ASC (ADR-008) |
| Classic через конструктор | `SessionBuilder._classicQueue` | перемешивание **только** при `config.shuffle`, по умолчанию `false` |
| Лента | `ShuffleBag` по `SessionPlan.feedSeed` | случайный seed на движок — уже новый порядок |
| Тест / Ввод / Верно-Неверно | `buildStudyQueue` | детерминированный |
| Верно/Неверно (альтернатива) | `buildTrueFalseQuestions(seed: deckId.hashCode)` | одна и та же пара каждый запуск |
| Пары | `MatchGame.build(seed: _seed)`, `_seed = 0` | одна и та же раскладка каждый запуск |
| Тренировка | `PracticeQueue.build` | детерминированный `createdAt` ASC |

## Решение

1. **Единый алгоритм** — `shuffleForSession` (Fisher–Yates, `Random(seed)`) в
   `lib/domain/session/session_seed.dart`. Им же пользуется `SessionBuilder`:
   порядок не зависит от того, какой сборщик создал сессию.
2. **Seed приходит снаружи** через `SessionSeedSource`: в production —
   `RandomSessionSeedSource` (новый seed на каждую новую сессию), в тестах —
   `FixedSessionSeedSource`. Экран читает `nextSeed()` **один раз** в
   `initState` и передаёт его движку конструктором: повторная загрузка,
   ошибка, `refresh()` и продолжение сессии сохраняют порядок.
3. **Перемешивание — после фильтрации.** `ReviewQueue.build`,
   `buildStudyQueue`, `PracticeQueue.build` перемешивают **итоговую** очередь,
   то есть после `suspended`/`buried`/FSRS-eligibility и после дневных лимитов.
   Ни одно правило доступа не меняется; `writesFsrs` решается по карточке, а
   не по её позиции (ADR-079/ADR-032).
4. **`null` = не перемешивать.** Диагностические вызовы (проверка «очередь не
   пуста» в экране колоды, счётчики) и тесты базового порядка передают `null`.
   Это не лазейка: production-экраны всегда передают seed.
5. **Конструктор сессии** — перемешивание включено по умолчанию
   (`_shuffle = true`), тумблер остаётся: пользователь вправе просить базовый
   порядок ADR-008.
6. **`prebuilt`-план** (`/session/classic` из конструктора, глобальная
   очередь) сохраняет порядок плана: движок не перемешивает его повторно.
   Глобальная очередь перемешивается при сборке плана
   (`GlobalReviewPlanner.build(shuffleSeed:)`).

## Последствия

- `ReviewQueue.build`, `buildStudyQueue`, `PracticeQueue.build` получили
  необязательный `shuffleSeed`; сигнатуры обратно совместимы.
- `ReviewSessionEngine`, `StudySessionController`, `PracticeSessionEngine`
  получили `seed`; экраны берут его из `sessionSeedSourceProvider`.
- `MatchScreen`: seed партии случайный при открытии, «Заново» инкрементирует.
- Тестовый harness подменяет источник на `FixedSessionSeedSource(<int?>[null])`,
  поэтому сотни прежних проверок порядка остаются детерминированными; тест
  перемешивания подменяет источник явно.
- Тесты: `test/unit/domain/session/session_shuffle_test.dart`,
  `test/unit/ui/review_session_engine_test.dart` (группа «порядок новой
  сессии»).
