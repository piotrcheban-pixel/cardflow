# REDESIGN-28 — возврат после глобального обучения

**Дата:** 2026-12-05 · **Ветка:** `main` · **HEAD:**
`c00a46bfd1d04c0acf02c38fde4c18b153545098` (не менялся)
**Статус:** реализовано, проверено, STOP GATE. Коммитов/push нет.

## 1. Причина

Экран завершения выводил источник сессии из косвенного признака — наличия
`SessionPlan`:

```dart
// было: lib/ui/review/review_session_screen.dart
origin: widget.plan == null
    ? SessionCompletionOrigin.deck
    : SessionCompletionOrigin.constructor,
```

`GlobalReviewPlanner` (REDESIGN-26) передавал глобальную очередь именно как
`SessionPlan` через `GoRouter.extra`, поэтому глобальная сессия неотличимо от
конструктора получала `constructor` → CTA «К конструктору». Сама навигация
(`context.pop()`) возвращала на главную корректно; неверной была только
подпись, потому что источник нигде не передавался.

Цепочка до исправления:

`Home → GlobalReviewPlanner.build() → SessionPlan(cards) →
/session/classic (extra) → ReviewSessionScreen(plan) →
SessionCompletionView(origin: constructor) → «К конструктору»`

## 2. Исправленный контракт

Источник стал доменным типом и обязательным полем плана:

```dart
// lib/domain/session/session_origin.dart (новый)
enum SessionOrigin { deck, constructor, globalReview }

// lib/domain/session/session_plan.dart
const SessionPlan({
  required this.cards,
  required this.origin,   // задаётся создателем плана
  this.timeBudget,
  this.mode = SessionMode.classic,
});
```

- `GlobalReviewPlanner.build()` → `origin: SessionOrigin.globalReview`;
- `SessionBuilder.plan()` (конструктор) → `origin: SessionOrigin.constructor`;
- маршрут одной колоды плана не создаёт → `widget.plan?.origin ?? deck`;
- `PracticeSessionScreen` остаётся `deck`.

`SessionCompletionView` выбирает CTA исчерпывающим `switch` по
`SessionOrigin`:

| origin | CTA | destination (стек) |
|---|---|---|
| `globalReview` | «К колодам» | главная библиотека колод |
| `deck` | «К колоде» | экран своей колоды |
| `constructor` | «К конструктору» | конструктор сессии |

Destination остаётся существующим `context.pop()`: экран завершения не
переписывал навигацию, а возврат ведёт на экран, который открыл сессию
(`DecksScreen` / `DeckScreen` / `SessionConstructorScreen`). Это проверено
реальными widget-тестами, а не выведено из названия маршрута.

`SessionCompletionOrigin` сохранён как type alias доменного `SessionOrigin`
для существующих completion-вызовов и служебных harness-ов; новых значений
в alias нет. `SessionPlan` не сериализуется и в БД не хранится — расширение
не затрагивает persisted-модели.

## 3. Изменённые файлы

### Production

- `lib/domain/session/session_origin.dart` — новый доменный enum источника.
- `lib/domain/session/session_plan.dart` — обязательный `origin`, docs,
  `toString`.
- `lib/domain/session/session_builder.dart` — план конструктора помечается
  `constructor`.
- `lib/ui/decks/global_review.dart` — глобальный план помечается
  `globalReview`; логика due-очереди и `ReviewQueue.build` не менялась.
- `lib/ui/review/completion/session_completion_data.dart` — общий тип
  `SessionOrigin`, alias `SessionCompletionOrigin`.
- `lib/ui/review/completion/session_completion_view.dart` — CTA по
  исчерпывающему `switch`; визуальная часть не менялась.
- `lib/ui/review/review_session_screen.dart` — `_origin` из плана/колоды для
  Classic Complete и Time Up.
- `lib/ui/review/feed_session_screen.dart` — тот же источник для Feed End и
  Feed Time Up.
- `lib/ui/review/practice_session_screen.dart` — явный `SessionOrigin.deck`.
- `lib/l10n/app_ru.arb` — `sessionCompletionToDecks`: «К колодам»
  (+ сгенерированные `app_localizations.dart`, `app_localizations_ru.dart`).

### Tests

- `test/widget/navigation/global_review_completion_test.dart` — новый
  regression-набор реальных цепочек (4 теста).
- `test/widget/review/session_completion_view_test.dart` — 2 теста CTA
  `globalReview` (Classic и Time Up).
- `test/unit/ui/global_review_test.dart` — origin плана `globalReview`.
- `test/unit/domain/session_builder_test.dart` — origin `constructor`.
- `test/unit/ui/app_router_test.dart`, `test/widget/review/
  review_session_screen_test.dart`, `test/widget/review/
  feed_session_screen_test.dart` — обязательный origin существующих
  конструкторских планов; ожидания старых CTA не менялись.
- `tool/redesign28/render_completion_test.dart` — новый harness реальных
  Flutter-рендеров.
- `tool/audit14/shots_sessions_test.dart`, `tool/audit18/{support,
  invariants_test}.dart`, `tool/screenshots/completion_*_test.dart` —
  механическое добавление `origin: constructor` в существующие служебные
  планы (обязательное поле; поведение harness-ов не менялось).

### Docs/artifacts

- `Redesign/audit/final/completion_r28/REDESIGN_28_IMPLEMENTATION.md` — отчёт.
- `Redesign/audit/final/completion_r28/flutter/*.png` — 18 рендеров.
- `Redesign/audit/final/completion_r28/contact_sheet_cta.png`.
- `Redesign/audit/final/completion_r28/git-status-r28.txt` — снимок статуса.
- `journal/STATE.md`, `Redesign/journal/STATE.md`,
  `Redesign/audit/final/ISSUES_REGISTER.md` — записи REDESIGN-28.

## 4. RED → GREEN

### RED

Новый тест реальной цепочки до реализации падал на утверждении:

```
Expected: exactly one matching candidate
  Actual: _TextWidgetFinder:<Found 0 widgets with text "К колодам": []>
```

Проверка `l10n.sessionCompletionToConstructor` перед ним проходила —
воспроизведён именно неверный CTA «К конструктору» после глобального запуска,
а не ошибка компиляции.

### GREEN

- `test/widget/navigation/global_review_completion_test.dart` — **4/4**.
- Related subset (planner, builder, router, completion view/layout/data,
  ReviewSessionScreen, Feed, Practice, exit paths, R26 contracts,
  constructor widget/integration) — **194/194**.
- Полный `fvm flutter test --no-pub` — **All tests passed! +4259 ~4** (exit 0,
  ~6:54). Из них 6 тестов добавлены REDESIGN-28; остальная разница к
  задокументированным 4242 R26 — ранее незакоммиченные изменения дерева
  (REDESIGN-27, круглые счётчики фильтров), не относящиеся к задаче.
- `fvm flutter analyze --no-pub` — **No issues found! (99.8 s)**.
- `fvm dart format --set-exit-if-changed` по 22 изменённым Dart-файлам —
  **0 changed**.

## 5. Проверенные сценарии

| Сценарий | Проверка | Результат |
|---|---|---|
| Глобальная очередь | `GlobalReviewPlanner` → план origin `globalReview` → CTA «К колодам» → `DecksScreen` | PASS |
| Глобальная: Time Up-компонент | `ClassicTimeUpCompletion(origin: globalReview)` → «К колодам» | PASS |
| Отдельная колода | реальный маршрут колоды → CTA «К колоде» → `DeckScreen` этой колоды | PASS |
| Конструктор | `SessionConstructorScreen` → `SessionBuilder.plan` origin `constructor` → CTA «К конструктору» → конструктор | PASS |
| Practice | origin `deck`, существующий CTA «К колоде» | PASS (без изменений) |
| Feed | deck/constructor CTA и origin без изменений | PASS |
| Повторный запуск | второй global-план снова `globalReview` | PASS |
| Отмена сессии | выход без completion, возврат на главную | PASS |
| Пустая очередь / лимит 0 | существующие тесты R26: сессия не открывается | PASS |
| Due-only и лимиты | `global_review_test`: новые/suspended исключены, лимит действует | PASS |
| FSRS / `review_logs` | не менялись; соответствующие наборы зелёные | PASS |

Статистика завершения, порядок карточек и источник данных не менялись:
правка касается только передачи `origin` и выбора текста CTA.

## 6. Реальные Flutter-рендеры

Каталог `Redesign/audit/final/completion_r28/flutter/`; 18 PNG:

- `completion_{globalReview,deck,constructor}_390x844_phone_{100,150}.png`
  — телефон, 100 % и 150 %;
- `completion_{globalReview,deck,constructor}_1280x800_desktop_{100,150}.png`
  — desktop, 100 % и 150 %;
- `chain_global_completion_390x844.png` и
  `chain_global_after_cta_390x844.png` — реальная цепочка Home → глобальная
  кнопка → completion «К колодам» → библиотека колод;
- `chain_deck_{completion,after_cta}_1280x800.png` — колода → «К колоде» →
  экран «Испанский»;
- `chain_constructor_{completion,after_cta}_1280x800.png` — конструктор →
  «К конструктору» → «Конструктор сессии».

Контактный лист: `contact_sheet_cta.png`. Визуально completion не менялся,
кроме правильного текста CTA; overflow нет на всех рендерах.

## 7. Ограничения

- Глобальная сессия не имеет бюджета минут (`GlobalReviewPlanner` не задаёт
  `timeBudget`), поэтому time-up для неё недостижим реальным путём; CTA для
  `ClassicTimeUpCompletion(globalReview)` покрыт компонентным тестом и
  рендером, чтобы правило не зависело от конкретного вида сессии.
- Back/system-back и повторное открытие completion проверены косвенно:
  `PopScope` завершённой сессии ведёт в тот же `_leave()` (существующее
  поведение), а повторный build completion использует тот же `_origin`.
  Отдельный тест на системную кнопку Back для глобальной сессии не
  добавлялся — поведение не менялось этой задачей.
