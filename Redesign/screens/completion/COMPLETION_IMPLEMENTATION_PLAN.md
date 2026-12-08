# План Flutter-реализации экрана завершения сессии

**REDESIGN-11 / REDESIGN-12 / REDESIGN-13** · основа: **C · Motivational Finish**  
**Статус:** решения Q1–Q9 утверждены; план реализован. Итог, файлы, проверки и
скриншоты — в
[`Redesign/implementation/completion/IMPLEMENTATION_REPORT.md`](../../implementation/completion/IMPLEMENTATION_REPORT.md).

---

## 1. Цель и границы

Сделать один спокойный экран завершения для всех фактических сценариев review:

- классика — все карточки оценены;
- классика — истёк лимит минут;
- тренировка — все карточки пройдены;
- лента — достигнут конец;
- лента — истёк лимит минут;
- пустое состояние review (всё повторено / дневной лимит).

Что **не** меняется:

- FSRS, `Scheduler`, `review_logs`, `cards.due/fsrs_json`, дневные лимиты;
- схема drift, миграции, импорт/экспорт;
- маршруты и `context.pop()`-контракты;
- очередь, `SessionPlan`, конструктор;
- общий `confirmReviewExit`;
- общий `ReviewEmptyView`, используемый проверочными режимами;
- `StudyResultsView` и другие экраны;
- глобальные `lightPrimary`/`lightSurface`.

Что **добавляется** в UI: только представление уже доступных данных и явные
подписи режимов. Новых источников статистики, БД или вычислений FSRS нет.

---

## 2. Архитектура представления

Новый каталог:

```text
lib/ui/review/completion/
  session_completion_data.dart       // неизменяемая UI-модель сценария
  session_completion_theme.dart      // фасад над AppColors.deck* и AppRadii
  session_completion_view.dart       // сцена C, responsive, одно действие
  completion_seal.dart               // печать завершения (check / timer)
  completion_rating_strip.dart       // полоса + легенда 4/2×2
  review_completion_empty_view.dart  // пусто только для review-экранов
```

Почему новый каталог, а не расширение `ReviewCompletedView` в
`review_chrome.dart`:

1. Три режима должны использовать один контракт, но разные наборы данных.
2. `review_chrome.dart` уже содержит общий каркас и общий `ReviewEmptyView`;
   дальнейшее разрастание файла смешает ответственность и повысит риск для
   проверочных режимов.
3. Компоненты completion не должны зависеть от `SessionCard`, `ReviewToolbar`
   или `FeedCardShell`.

Визуальные токены:

- `AppColors.deckCanvas/deckSurface/deckPrimary/deckMintSurface/deckMintText/
  deckMintFill/deckTrack/deckCardDivider/deckTextPrimary/deckTextSecondary`;
- `AppTypography.deckDisplayFamily` (Manrope/OpenDyslexic) и
  `deckTextFamily` (Inter/OpenDyslexic);
- `AppRadii.panel/input`, `AppSpacing`, `AppSizes.minTouchTarget`;
- никаких новых сырых цветов в виджетах. Если нужен новый нюанс (например,
  `again`-сегмент `#E8B4AE`), он живёт в одном theme-файле completion и
  проверяется контраст-тестом.

Тема не переписывает глобальную тему. Это тот же подход, что в
`ClassicStudyTheme`/`FeedTheme`: локальный фасад над утверждёнными токенами.

---

## 3. Модель данных

### 3.1. Тип сценария

```dart
enum SessionCompletionKind {
  classic,
  practice,
  feedEnd,
  feedTimeUp,
  timedOut,
  emptyAllDone,
  emptyDailyLimit,
}
```

### 3.2. Значения

`SessionCompletionData` — immutable value object (без Flutter, без freezed,
как соседние UI-модели):

| Поле | Тип | Наличие |
|---|---|---|
| `kind` | `SessionCompletionKind` | всегда |
| `deckLabel` | `String?` | для шапки/строки источника |
| `origin` | `SessionCompletionOrigin` (`deck`, `constructor`) | для текста CTA |
| `ratedCount` | `int?` | classic/practice; не feed |
| `totalCount` | `int?` | classic/practice/feed/time-up |
| `remainingCount` | `int?` | только timedOut |
| `currentPosition` | `int?` | только feedTimeUp |
| `ratingCounts` | `Map<Rating,int>?` | только classic, только при наличии |
| `elapsed` | `Duration?` | только classic (включая time-up) |
| `planProgressPercent` | `int?` (производное) | только timedOut; `null` для всех остальных, включая feedTimeUp |
| `showDifficultyNote` | `bool` | classic, если Again+Hard > 0 |

Правила-инварианты (проверяются в unit-тестах):

- `feedEnd`/`feedTimeUp` → `ratingCounts == null`, `elapsed == null`;
- `practice` → `ratingCounts == null`, `elapsed == null`;
- `timedOut` → `remainingCount != null`, `totalCount != null`, `planProgressPercent != null`;
- `feedTimeUp` → `currentPosition` — **позиция**, не «просмотрено»;
- `feedTimeUp` → `planProgressPercent == null` (процент в этом сценарии не
  показывается);
- `origin` — только `deck` или `constructor`; `standalone` отсутствует;
- `ratedCount` никогда не подменяется `totalCount`;
- пустые сценарии → нет чисел/разбивки.

### 3.3. Производные значения

- `confidencePercent` = `(good + easy) / rated * 100` (округление как сейчас,
  только если `rated > 0`).
- `difficultCount` = `again + hard`.
- `hasRatingStrip` = `ratingCounts != null && sum > 0`.
- `remainingCount` для time-up = `total - rated`, передаётся явно.
- `planProgressPercent` = `(rated / total * 100).round().clamp(0, 100)` только
  при `total > 0`; иначе `null`. Это производное поле, не новый источник данных;
  в БД не пишется. Показывается только в Classic Time Up как «Пройдено N %»;
  для Feed Time Up всегда `null`.
- Длительность форматируется одной функцией `formatSessionDuration` с тестами:
  в UI — короткий формат `4:12`, в семантике — полный «4 минуты 12 секунд».
  Старый свободный выбор между форматами не сохраняется.

Названия не должны вводить в заблуждение:

- `confidencePercent`, не `accuracy`/`successRate`;
- `difficultCount`, не `errors`;
- feed — `cardsInFeed`, не `viewedCount`.

---

## 4. Общий виджет

```dart
SessionCompletionView(
  data: SessionCompletionData,
  onPrimary: VoidCallback,
)
```

Структура:

```
SafeArea
  Column
    Expanded (hero)
      top deck label
      CompletionSeal
      title (Manrope, textScaler, textAlign center)
      result number (Manrope, tabular)
      result label (ICU)
      mode subtitle
    CompletionSummarySheet (white, radius 24, overlap -32)
      metrics (3 columns: Уверенно / Сложные / Время) — только доступные;
      для timedOut: Пройдено / Уверенно / Время
      CompletionRatingStrip (полоса + легенда) — только classic
      note (одна–две строки)
      primary CTA (48, full width; текст по origin)
```

- Hero — `Expanded`, минимум 240 px; при нехватке высоты — scroll-fallback.
  На 390 × 844 hero занимает примерно 56–64 %.
- Sheet — `Flexible`/`Wrap` с естественной высотой; CTA всегда внутри листа,
  в нижней части; `context.pop()` и origin-текст не меняются.
- `planProgressPercent` показывается только в Classic Time Up; для Feed Time Up
  поле равно `null`.
- В 130–150 %:
  - легенда 2 × 2;
  - подписи не используют `ellipsis`; естественный перенос;
  - seal 74–84, отступы уменьшаются, шрифт **не** клампится;
  - если контент выше экрана — `SingleChildScrollView`, CTA остаётся доступным
    после прокрутки; для экстремального масштаба кнопка перемещается в нижний
    `SafeArea`-блок (решение фиксируется тестом).
- Reduced motion: без новых постоянных анимаций; допустимо короткое появление
  листа (существующие `AppDurations`/`AppMotion.reduce`).
- Haptics завершения остаются там, где уже есть: classic/practice —
  `mediumImpact`; feed — без изменений.

### 4.1. Обязательные ключи для тестов

`session-completion`, `completion-seal`, `completion-result`,
`completion-confidence`, `completion-difficult`, `completion-time`,
`completion-rating-strip`, `completion-note`, `completion-cta`.

---

## 5. Подключение по режимам

### 5.1. Классика: успешное завершение

`review_session_screen.dart`:

- при `state.isCompleted` вместо `ReviewCompletedView` строить
  `SessionCompletionView` с:
  - `kind: classic`;
  - `ratedCount: state.ratedCount`;
  - `totalCount: state.total`;
  - `ratingCounts: _ratingCounts`;
  - `elapsed: _sessionElapsed` (зафиксировать в момент завершения);
  - `origin`: `widget.plan == null ? deck : constructor`.
- **убрать app bar** в терминальном состоянии; completion view сам содержит
  deck label и не показывает крестик. `PopScope` остаётся.
- `onPrimary` → `_leave()` (`context.pop()`); CTA по `origin`: `deck` →
  «К колоде», `constructor` → «К конструктору».
- `onAgain` не передаётся; «Ещё раз» отсутствует. Проверка ссылок выполнена:
  `_repeatSession` имеет единственный вызов в `review_session_screen.dart`, а
  `onAgain` — только в старом `ReviewCompletedView`; после его удаления мёртвый
  метод `_repeatSession` удаляется.
- `_ratingHistory` остаётся локальным; ничего не пишется в новые таблицы.
- Зафиксировать elapsed:
  - поле `Duration? _sessionElapsed`;
  - заполнить при переходе в `isCompleted`/`_timeExpired`;
  - при повторном rebuild не пересчитывать от `DateTime.now()`.

### 5.2. Классика: time-up

- `ReviewTimeUpView` заменить на `SessionCompletionView(kind: timedOut)`.
- Передавать `totalCount: state.total`,
  `remainingCount: state.total - state.ratedCount`,
  `planProgressPercent: (rated / total * 100).round().clamp(0, 100)`.
- Заголовок: «Время сессии истекло»; результат: «N карточек повторено»;
  подпись: «Осталось K из M карточек» (ICU). В листе три метрики:
  «Пройдено N %», «Уверенно», «Время».
- Убрать counter `state.ratedCount + 1` из терминальной шапки; app bar в
  терминальном состоянии не строится. Это устраняет `8 / 20` при семи оценках.
- `onPrimary` → `_leave()`; CTA по `origin`: `deck` → «К колоде»,
  `constructor` → «К конструктору».
- Если 0 оценено: показывать `0`, «Ни одной карточки», `Пройдено 0 %`; без
  разбивки и без ложной «успешности»; CTA по `origin`.

### 5.3. Тренировка

`practice_session_screen.dart`:

- при `state.isCompleted` вместо `_PracticeCompletedView` —
  `SessionCompletionView(kind: practice)`:
  - `ratedCount: state.ratedCount`;
  - `totalCount: state.total`;
  - без `ratingCounts`, без `elapsed`, без `planProgressPercent` (движок их не
    хранит);
  - note «Тренировка не меняет расписание повторений»;
  - CTA «К колоде» — единственный вариант, потому что practice всегда
    открывается из колоды; `context.pop()` сохраняется.
- В терминальном состоянии не строить `ReviewSessionAppBar`: нет крестика,
  undo, help. Back через `PopScope` остаётся.
- Не добавлять локальную историю оценок, проценты или длительность в practice
  completion. Разбивка/время в practice не входят в этот срез и потребуют
  отдельной задачи с изменением движка и тестов.
- `recordPractice` и режим `practice` не меняются.

### 5.4. Лента: конец

`feed_session_screen.dart`:

- сохранить `PageView` и маршруты `/decks/:deckId/feed`, `/session/feed`;
- при `_endReached`:
  - последняя страница **существующего** `PageView` рендерит полноэкранный
    `SessionCompletionView(kind: feedEnd)` **вне** `FeedCardShell` и `page()`;
  - `FeedHeader` и `FeedProgressRail` скрываются на этой странице; при свайпе
    назад к последней карточке они возвращаются;
  - `PageView` сохраняет возможность свайпнуть вниз к последней карточке —
    контракт навигации не меняется;
  - данные: `totalCount: state.total`, без `ratingCounts`/`elapsed`/
    `planProgressPercent`; заголовок «Конец ленты», подпись «N карточек в
    ленте», note «Просмотр не меняет расписание повторений»;
  - **не** писать «Просмотрено» (Q3);
  - `_endReached` отключает диалог выхода: это терминальное состояние;
  - CTA по `origin`: `deck` → «К колоде», `constructor` → «К конструктору»;
    оба ведут `context.pop()`.
- Header close не должен оставаться в терминальном состоянии. Скрытие
  header/rail — обязательная часть Q2, а не fallback; тест фиксирует один CTA.
- При свайпе назад к последней карточке `FeedHeader` снова показывает
  фактическую позицию; на completion он не рендерится и counter не
  показывается.

Отдельный маршрут completion запрещён: он меняет навигационный контракт и
ломает свайп назад.

### 5.5. Лента: time-up

- Заменить inline `FeedStateLayout` на `SessionCompletionView(kind:
  feedTimeUp)`.
- Данные:
  - `totalCount: state.total`;
  - `currentPosition: state.index + 1` (1-based);
  - `planProgressPercent: null` — процент в Feed Time Up не показывается;
  - без `_endReached`; без «просмотрено».
- Заголовок «Время сессии истекло»; подпись
  «Остановились на карточке N из M»; CTA по `origin`: `deck` → «К колоде»,
  `constructor` → «К конструктору»; `context.pop()`.
- Убрать `— / —` из шапки: в терминальном состоянии шапка не показывается.
- **Не** использовать `state.index + 1` как количество просмотренных; это
  позиция.
- Отдельный остаток `total - currentPosition` в этом срезе не показывается;
  позиция остаётся позицией, а не «просмотрено».

### 5.6. Пустые состояния review

Не трогать общий `ReviewEmptyView` (он используется `Тест`, `Ввод`, `Пары`,
`Верно/Неверно`). Создать `ReviewCompletionEmptyView`:

- **нет карточек / всё повторено** — мятная печать, заголовок, пояснение,
  «Назад»;
- **дневной лимит** — те же тексты и действия, что сейчас:
  - «Продолжить без лимита» (filled) → `_continueWithoutLimits`;
  - «Тренировать» (outlined) → `_startPractice`;
  - «Назад» (text) → `_leave`.
- Лента: «В колоде пока нет карточек» + «Назад».
- Тренировка: «Нет карточек для тренировки» + «Назад».
- Никаких чисел, разбивки и времени на пустом экране.

### 5.7. Досрочный выход

- `confirmReviewExit` не менять в этом срезе.
- В терминальных состояниях не вызывать диалог: `_confirmExit` должен
  возвращаться к `_leave()`.
- В feed учитывать `_endReached` и `_timeExpired`; сейчас в конце ленты диалог
  открывается, это исправляется.
- Крестик/undo/help не показываются в терминальных состояниях.
- Тексты режимов не меняются.

---

## 6. Тексты (ARB)

Существующие строки переиспользуются только там, где они сохраняют смысл:
`reviewCompletedTitle`, `reviewTimeUpTitle`, `practiceCompletedTitle`,
`reviewEmptyTitle`, `reviewEmptyMessage`, `reviewDailyLimit*`, `reviewExit*`,
`reviewBack`, `ratingAgain/Hard/Good/Easy`.

Новые строки (единый набор; ICU-плюрализация):

| Ключ | Значение |
|---|---|
| `sessionCompletionTitle` | «Сессия завершена» |
| `sessionCompletionResult` | «{count} карточка/карточки/карточек повторено» |
| `sessionCompletionPracticeResult` | «{count} карточка/карточки/карточек пройдено» |
| `sessionCompletionFeedTitle` | «Конец ленты» |
| `sessionCompletionFeedResult` | «{count} карточка/карточки/карточек в ленте» |
| `sessionCompletionConfident` | «Уверенно» |
| `sessionCompletionConfidentHint` | «Знаю и легко» |
| `sessionCompletionDifficult` | «Сложные» |
| `sessionCompletionDifficultHint` | «Не знаю и трудно» |
| `sessionCompletionTime` | «Время» |
| `sessionCompletionProgress` | «Пройдено» |
| `sessionCompletionRemaining` | «Осталось {remaining} из {total} карточек» |
| `sessionCompletionFeedPosition` | «Остановились на карточке {current} из {total}» |
| `sessionCompletionDifficultyNote` | «Карточки с трудностями вернутся раньше.» |
| `sessionCompletionPracticeNote` | «Тренировка не меняет расписание повторений.» |
| `sessionCompletionFeedNote` | «Просмотр не меняет расписание повторений.» |
| `sessionCompletionToDeck` | «К колоде» |
| `sessionCompletionToConstructor` | «К конструктору» |
| `sessionCompletionFeedEmpty` | «В колоде пока нет карточек» |

Правила ARB:

- `feedEndTitle` («Лента пройдена») и `feedEndMessage` в новом UI **не
  используются**; удалять только после глобального поиска ссылок.
- `review-summary-*` и `sessionCompletionNoRatings` в новый набор не входят;
  удалять только после глобального поиска ссылок во всех локализациях и
  исходниках. Массовую чистку ARB не проводить.
- `reviewAgainAction`/`reviewToDeckAction` также не используются новым
  completion; удаление — только после отдельного поиска.
- Новые строки не содержат сырых `{}`-шаблонов вне ICU.
- `fvm flutter gen-l10n` после правок; guard `ru_strings_test` остаётся зелёным.
- Для `sessionCompletionProgress` число форматируется отдельно (целое 0–100);
  отдельного источника данных нет.

---

## 7. Файлы

### Новые

| Файл | Ответственность |
|---|---|
| `lib/ui/review/completion/session_completion_data.dart` | данные и инварианты |
| `lib/ui/review/completion/session_completion_theme.dart` | токены completion |
| `lib/ui/review/completion/session_completion_view.dart` | сцена C |
| `lib/ui/review/completion/completion_seal.dart` | check/timer seal |
| `lib/ui/review/completion/completion_rating_strip.dart` | полоса/легенда |
| `lib/ui/review/completion/review_completion_empty_view.dart` | review-only empty |
| `test/widget/review/session_completion_view_test.dart` | все состояния и адаптив |
| `test/widget/review/session_completion_data_test.dart` | инварианты, проценты, `planProgressPercent`, отсутствие feedTimeUp-процента |
| `test/widget/review/session_completion_navigation_test.dart` | `pop`/constructor/empty; origin CTA |

### Изменяемые

| Файл | Что |
|---|---|
| `lib/ui/review/review_session_screen.dart` | terminal branch, elapsed snapshot, total/remaining, no appbar, CTA origin, убрать `onAgain`; `_repeatSession` удалить после проверки ссылок |
| `lib/ui/review/practice_session_screen.dart` | shared completion, no terminal appbar, CTA «К колоде», только count |
| `lib/ui/review/feed_session_screen.dart` | full-screen completion в существующем PageView, скрыть header/rail на конце, no exit dialog, origin CTA |
| `lib/ui/review/review_chrome.dart` | удалить старые `ReviewCompletedView`/`ReviewTimeUpView`/`SessionSummary` только после миграции; `ReviewEmptyView` не трогать |
| `lib/ui/review/feed/feed_chrome.dart` | удалить `FeedEndCard`, `FeedTimeUpCard` после миграции |
| `lib/l10n/app_ru.arb` | новые строки, убрать мёртвые после проверки |
| `test/widget/review/review_session_screen_test.dart` | новые тексты/ключи, time-up total |
| `test/widget/review/practice_session_screen_test.dart` | новый terminal UI |
| `test/widget/review/feed_session_screen_test.dart` | конец/time-up, header/onDone |
| `test/widget/navigation/exit_paths_test.dart` | CTA и pop |
| `test/integration/review_session_flow_test.dart` | сквозной поток |

### Не изменять

`lib/domain/**`, `lib/data/**`, `lib/api/**`, `lib/ui/router/app_router.dart`,
`lib/domain/scheduling/**`, `lib/domain/review/**`, `pubspec.yaml`, схему БД,
импорт/экспорт, генерацию, Study-режимы, `AppTheme`/глобальные токены,
`confirmReviewExit`, `ReviewEmptyView`.

---

## 8. Пошаговая реализация (TDD)

### Шаг 1. Модель и форматтер

1. Red: unit-тесты `SessionCompletionData`:
   - classic counts/percent/difficult;
   - zero rated → `confidencePercent == null`;
   - feed/practice no counts/time;
   - time-up remaining = total - rated;
   - `planProgressPercent` = clamp(rated/total×100, 0, 100);
   - `total == 0` → `planProgressPercent == null`;
   - feedTimeUp currentPosition ≠ viewed;
   - feedTimeUp `planProgressPercent == null`;
   - origin только `deck`/`constructor`.
2. Green: immutable data + `formatSessionDuration` + derived
   `planProgressPercent`.
3. Verify: `fvm flutter test ...session_completion_data_test`.

### Шаг 2. Компоненты C

1. Red: widget-тест `SessionCompletionView`:
   - classic с разбивкой (все три метрики, 4 пункта легенды);
   - сценарий без разбивки (practice);
   - time-up (remaining, «Пройдено N %», 3 метрики, нет overflow);
   - feed (нет процентов/времени, подпись «в ленте»);
   - empty;
   - CTA `К колоде` / `К конструктору` по origin;
   - 360/390/430, 130/150; никаких ellipsis на подписях легенды; 44/48
     touch target.
2. Green: seal, view, sheet, strip.
3. Refactor: ключи и семантика; никаких литералов — только ARB.
4. Verify: analyze/format + golden audit harness.

### Шаг 3. Классика

1. Red: обновить `review_session_screen_test`:
   - завершение показывает результат, «Уверенно», «Сложные», время;
   - старые `review-summary-accuracy`/`review-summary-duration` заменены
     ключами completion; старого контракта нет;
   - time-up: `total = 20`, `rated = 7`, «Осталось 13 из 20»,
     «Пройдено 35 %», counter отсутствует;
   - app bar не содержит close/undo/counter в терминальном состоянии;
   - `onPrimary` → `context.pop()`; CTA «К колоде» для deck и «К конструктору»
     для constructor;
   - «Ещё раз» отсутствует, `onAgain` не передан; `_repeatSession` удалён
     после проверки ссылок.
2. Green: wiring; `_sessionElapsed` snapshot.
3. Verify: `exit_paths_test`, интеграционный `review_session_flow_test`.

### Шаг 4. Тренировка

1. Red: `practice_session_screen_test`:
   - общий completion, «N карточек пройдено», note;
   - нет `%`, времени, разбивки;
   - терминальный app bar без close/undo/help;
   - «К колоде» → `context.pop()`.
2. Green: wiring; история/elapsed в practice не добавляются.
3. Verify: practice + navigation tests.

### Шаг 5. Лента

1. Red:
   - `feed_session_screen_test`: конец — `SessionCompletionView` последняя
     страница существующего `PageView`, `FeedHeader`/rail скрыты, нет
     `feed-end` card, CTA по origin, свайп вниз возвращает к последней
     карточке и шапку;
   - «Конец ленты», «N карточек в ленте», нет «Просмотрено»;
   - time-up: «Остановились на N из M», нет «Просмотрено», нет `— / —`,
     `planProgressPercent == null`;
   - в конце нет диалога выхода; `feed-end-done` заменён на `completion-cta`;
   - `feedEndTitle`/`feedEndMessage` не используются.
2. Green: full-screen completion page в `PageView`; hide chrome; no exit dialog;
   no separate route.
3. Verify: feed tests + integration feed flow (если есть).

### Шаг 6. Пустые состояния

1. Red:
   - classic no cards/all done — один CTA «Назад»;
   - daily limit — ровно три действия и их callbacks:
     «Продолжить без лимита», «Тренировать», «Назад»;
   - practice/feed empty;
   - Study-режимы (`Тест`, `Ввод`, `Пары`, `Верно/Неверно`) не изменились:
     используют старый `ReviewEmptyView`; `AppEmptyState`/`confirmReviewExit`
     не изменяются.
2. Green: `ReviewCompletionEmptyView` только в review-экранах.
3. Verify: study empty tests + guard architecture.

### Шаг 7. Общие гейты

```bash
fvm dart format lib test
fvm flutter analyze --no-pub
fvm flutter test --no-pub --exclude-tags golden,live
```

Дополнительно — audit-only:

```bash
fvm flutter test tool/screenshots/completion_audit_test.dart --no-pub --update-goldens
# новые before/after — в Redesign/implementation/completion/
```

Обязательные guard-тесты: `architecture_test`, `ru_strings_test`,
`no_webview_test`, `no_secrets_test`, contrast.

### 8.1. Трассировка Q1–Q9: решение → план → тест

| # | Решение | Раздел плана | Будущий тест |
|---|---|---|---|
| **Q1** | «Ещё раз» отсутствует; `onAgain` не передаётся; `_repeatSession` удаляется после проверки ссылок | §5.1, §6, §7 | `session_completion_view_test` — нет `completion-again`; `review_session_screen_test` — нет «Ещё раз»; навигация не меняется |
| **Q2** | Full-screen C — последняя страница существующего `PageView`; header/rail скрыты; свайп назад и маршрут сохранены | §5.4, §8 шаг 5 | `feed_session_screen_test`: completion внутри `PageView`, нет header/rail, свайп вниз возвращает карточку и шапку; маршрут тот же |
| **Q3** | «Конец ленты», «N карточек в ленте»; никакого «Просмотрено» | §5.4, §5.5, §6 | `feed_session_screen_test`: `find.textContaining('Просмотрено')` → 0; старые `feedEndTitle`/`feedEndMessage` не используются |
| **Q4** | Feed Time Up: «Остановились на карточке N из M», `currentPosition = index + 1`; не просмотры | §3, §5.5 | `feed_session_screen_test`: позиция, нет `— / —`, нет `Просмотрено`, нет planProgress |
| **Q5** | `context.pop()`; CTA deck → «К колоде», constructor → «К конструктору», practice → «К колоде» | §3, §5.1–§5.5, §6 | `session_completion_navigation_test`: метки CTA и `pop` для classic/feed/time-up/practice; `exit_paths_test` |
| **Q6** | `ReviewCompletionEmptyView` только review; общие `ReviewEmptyView`/`AppEmptyState`/`confirmReviewExit` не меняются; daily limit — 3 действия | §5.6, §5.7, §7 | empty test: 3 callbacks; Study-режимы по-прежнему используют `ReviewEmptyView`; shared-widget diff отсутствует |
| **Q7** | Practice — только `ratedCount` + note; без истории/времени/процентов | §3, §5.3 | `practice_session_screen_test`: count/note, нет `%`/времени/разбивки |
| **Q8** | `Duration` фиксируется в `isCompleted`/`_timeExpired`, не считается в `build` | §3, §5.1, §5.2 | `review_session_screen_test`: значение стабильно после rebuild; data-тест snapshot |
| **Q9** | `StudyResultsView` и Study-режимы не меняются | §7 | existing Study results tests green; guard отсутствия импортов completion в Study |
| **T1** | `planProgressPercent`: `rated/total×100`, clamp 0–100, total>0; только Classic Time Up; в Feed Time Up `null`; не пишется в БД | §3, §5.2, §6 | data-test: формула, 0, 100, total=0→null, feedTimeUp→null; view-test: «Пройдено N %» |
| **T2** | `origin` только `deck`/`constructor`; `standalone` удалён | §3 | data/navigation test: других значений нет |

---

## 9. Тестовая матрица

| Сценарий | 360 | 390 | 430 | 130 % | 150 % | Проверка |
|---|---:|---:|---:|---:|---:|---|
| Classic 12, 58 % | да | да | да | да | да | значения, 3 метрики, 4 пункта, CTA |
| Classic 2 | да | да | — | да | да | нет пустых колонок, перенос |
| Classic 120 | да | да | — | да | да | 3-значное число, 2 × 2 |
| Low 25 % | — | да | — | — | да | нет красной тревоги, нейтральная подача |
| High 94 % | — | да | — | — | да | нет конфетти/наград |
| Classic time-up 7/20 | да | да | — | да | да | «Пройдено 35 %», remaining, нет `8 / 20` |
| Practice N | да | да | да | да | да | нет разбивки/времени |
| Feed end 9 | да | да | — | да | да | «Конец ленты», «в ленте», no viewed, no close |
| Feed time-up | — | да | — | — | да | позиция, no viewed, no `— / —` |
| Empty all done | да | да | — | да | да | «Назад» |
| Empty daily limit | — | да | — | да | да | 3 действия, порядок, callbacks |
| Dark theme smoke | — | да | — | — | — | контраст, отсутствие сырых цветов |
| Reduced motion | — | да | — | — | — | отсутствие постоянных анимаций |

Скриншот-матрица реализации: 390 × 844 (эталон), 360 × 800, 430 × 932,
130/150 %, все пять completion-сценариев и empty; DPR 2. Golden — под тегом
`golden`, только audit, не CI.

---

## 10. Критерии приёмки

1. Все review-сценарии используют один `SessionCompletionView` (с разными
   данными); в ленте он встроен как последняя страница существующего `PageView`.
2. Классика: результат, «Уверенно», «Сложные», время и разбивка совпадают с
   локальной историей; undo перед завершением учтён.
3. Time-up: `remaining = total - rated`, `planProgressPercent` 0–100;
   counter `+1` отсутствует; 0 оценённых обрабатывается.
4. Practice: только число и note; никаких `%`/времени/разбивки.
5. Feed end: «Конец ленты», total подписан «карточек в ленте»; слова
   «просмотрено» нет; свайп назад к карточкам сохранён; header/rail на
   completion скрыты.
6. Feed time-up: позиция, а не просмотры; `planProgressPercent == null`; total
   показан; нет `— / —`.
7. В терминальных состояниях один CTA; нет конкурирующих close/undo/help;
   диалог выхода не появляется.
8. CTA ведёт тем же `pop()`, что и раньше: deck → «К колоде»,
   constructor → «К конструктору», practice → «К колоде».
9. 360/390/430, 130/150 % — нет overflow; подписи не обрезаны; 2 × 2-легенда.
10. FSRS/review_logs/БД/маршруты не изменены; `ReviewEmptyView`,
    `AppEmptyState`, `confirmReviewExit`, `StudyResultsView` не изменены;
    полный test suite зелёный; analyze 0; format 0.

---

## 11. Риски и меры

| Риск | Мера |
|---|---|
| Удаление «Ещё раз» воспринимается как потеря функции | Q1 утверждён; честный повтор — отдельная задача; не возвращать кнопку без нового контракта |
| Лента: потеря свайпа назад при выносе completion | Оставить `PageView`; completion — последняя full-screen страница; скрывать только header/rail, не менять структуру навигации |
| Feed total как «просмотрено» | Запрет на строку, тест `find.textContaining('Просмотрено')` → 0 |
| Time-up feed считает позицию просмотрами | Явное поле `currentPosition`; текст «Остановились…» |
| Классика `+1` в счётчике | Терминальный app bar не строится; тест на отсутствие counter |
| Высокий 150 % не влезает | 2 × 2, переносы, scroll fallback; golden 360/150 |
| Общие `ReviewEmptyView`/exit dialog | Не менять; новые review-only компоненты; тесты Study-режимов |
| Токены Friendly Premium не применились | Использовать `AppColors.deck*`/`AppTypography.deck*`; контраст-тест |
| Elapsed «плывёт» | snapshot в terminal transition |
| Данные тренировки отсутствуют | Не добавлять мнимые метрики; только count |
| Дублирование completion-кода | Один view; адаптивная ветка по размеру/данным, не копия |
| `planProgressPercent` начнут использовать вне Classic Time Up | Инвариант `feedTimeUp → null`, data- и widget-тесты |
| Тёмная тема | Производные токены; smoke-тест, не отдельный макет |

---

## 12. Старт реализации

1. **C и Q1–Q9 утверждены** (REDESIGN-12); документы приведены к единому
   контракту.
2. Ветка `redesign/completion` (или текущая рабочая — по правилам проекта).
3. Шаги 1–6 отдельными зелёными коммитами.
4. Скриншоты реализации — `Redesign/implementation/completion/` (before/after),
   ADR (например, ADR-079) с границами и данными.
5. Обновить `journal/STATE.md`, `Redesign/journal/STATE.md`,
   `docs/decisions/`, при необходимости `KNOWN_LIMITATIONS` (feed visited count,
   practice breakdown).
6. Полные гейты, визуальная приёмка, только затем push.

**До начала реализации Flutter-код и тесты не меняются.**

---

## 13. Реализация (REDESIGN-13)

**Статус:** выполнено 2026-12-04.

- Добавлены `session_completion_data.dart`, `session_completion_theme.dart`,
  `session_completion_view.dart`, `completion_seal.dart`,
  `completion_rating_strip.dart`, `review_completion_empty_view.dart`.
- Classic Complete/Time Up, Practice, Feed End (последняя страница `PageView`)
  и Feed Time Up используют один view. Feed header/rail скрыты, свайп назад
  сохранён; `context.pop()` и origin CTA не менялись.
- `planProgressPercent` — только Classic Time Up, clamp 0–100, `null` при
  `total == 0`; Feed Time Up его не имеет.
- Snapshot `Duration` фиксируется при `isCompleted`/`_timeExpired`; в `build`
  длительность не вычисляется.
- Удалены `ReviewCompletedView`, `ReviewTimeUpView`, `_PracticeCompletedView`,
  `FeedEndCard`, `FeedTimeUpCard`, `FeedEmptyView`, `_repeatSession`, `onAgain`;
  общий `ReviewEmptyView` и Study-режимы не тронуты.
- ARB: добавлен `sessionCompletion*`; удалены только подтверждённо
  неиспользуемые `reviewSummary*`, `reviewAgainAction`, `reviewToDeckAction`,
  `feedEndTitle`, `feedEndMessage`. `reviewDone` оставлен для Study.
- Проверки: `flutter test --exclude-tags golden,live` — `+3803 ~1` (All tests
  passed); `flutter analyze --no-pub` — 0 issues; format check — 0 changed;
  Windows Release build — успешно.

Фактическая ширина метрик на 130–150 % — три колонки; в 2 × 2 перестраивается
легенда четырёх оценок. Пустой review-экран и compact-ветки используют scroll
только там, где контент не помещается; Feed End не получает вложенный scroll,
чтобы не отнимать вертикальный жест у `PageView`.

Скриншоты реализации — `Redesign/implementation/completion/screenshots/`;
контактный лист и отчёт — в каталоге реализации.
