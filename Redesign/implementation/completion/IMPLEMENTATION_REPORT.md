# REDESIGN-13 — реализация завершения review-сессии

**Дата:** 2026-12-04  
**Статус:** реализовано, проверки пройдены.  
**Основа:** [DESIGN_REVIEW.md](../../screens/completion/DESIGN_REVIEW.md) ·
[COMPLETION_IMPLEMENTATION_PLAN.md](../../screens/completion/COMPLETION_IMPLEMENTATION_PLAN.md)  
**Сценарий:** **C · Motivational Finish**; решения Q1–Q9.

---

## 1. Итог

Один `SessionCompletionView` используется во всех пяти review-сценариях:

| Сценарий | Где вызывается | Что показывается |
|---|---|---|
| Classic Complete | `review_session_screen.dart` | число оценённых, «Уверенно», «Сложные», время, разбивка 4 оценок, note о трудных карточках |
| Classic Time Up | `review_session_screen.dart` | число оценённых, remaining `total - rated`, «Пройдено N %», «Уверенно», время, разбивка |
| Practice Complete | `practice_session_screen.dart` | только число пройденных и note «Тренировка не меняет расписание повторений» |
| Feed End | последняя страница существующего `PageView` ленты | «Конец ленты», «N карточек в ленте», note, CTA |
| Feed Time Up | `feed_session_screen.dart` | «Время сессии истекло» и «Остановились на карточке N из M»; без процентов/времени/разбивки |

Пустые review-состояния переведены на `ReviewCompletionEmptyView`; общий
`ReviewEmptyView` не изменён и остаётся у Study-режимов.

---

## 2. Архитектура и данные

Новые файлы:

```text
lib/ui/review/completion/
  session_completion_data.dart
  session_completion_theme.dart
  session_completion_view.dart
  completion_seal.dart
  completion_rating_strip.dart
  review_completion_empty_view.dart
```

UI-модель — `sealed class SessionCompletionData` с самостоятельными типами:

- `ClassicCompletion`;
- `ClassicTimeUpCompletion`;
- `PracticeCompletion`;
- `FeedEndCompletion`;
- `FeedTimeUpCompletion`.

Сценарии не смешивают необязательные поля. В частности:

- `PracticeCompletion` не имеет ratingCounts/elapsed/percent;
- `FeedTimeUpCompletion` хранит `currentPosition`, а не число просмотров;
- `planProgressPercent` есть только у `ClassicTimeUpCompletion`; это производное
  `rated / total × 100`, clamp 0–100, `null` при `total == 0`, без записи в БД;
- `SessionCompletionOrigin` — только `deck | constructor`; CTA:
  `К колоде` / `К конструктору`; тренировка всегда `К колоде`.

Контраст/палитра C реализованы локальным фасадом над `AppColors.deck*`; глобальная
тема не переписана. Все подписи — из ARB, включая ICU-плюрализацию количества.

### Снимок времени

`_sessionElapsed` фиксируется в момент `isCompleted` или `_timeExpired` и
передаётся в модель. В `build` нет `DateTime.now()` для длительности. Это
покрыто отдельным widget-тестом с rebuild после задержки.

---

## 3. Проводка экранов

### Classic

- В терминальных состояниях `ClassicStudyAppBar` не строится; нет конкурирующих
  close/undo/help и счётчика `rated + 1`.
- Empty и completion используют новые review-only view.
- `_repeatSession` и `onAgain` удалены; «Ещё раз» отсутствует.
- `context.pop()` сохранён.

### Practice

- В completion/time-up нет app bar и старых кнопок.
- Убрана отдельная `_PracticeCompletedView`.
- Нет процентов, времени, разбивки и «retention».

### Feed

- `PageView` остаётся той же высоты; header и rail теперь overlay, поэтому их
  скрытие на completion не меняет размер viewport.
- Completion — последняя страница `PageView`; свайп вниз возвращает к последней
  карточке, header/rail появляются снова.
- Feed Time Up — полноэкранный терминальный CTA без header/rail.
- `_confirmExit` на completion сразу выполняет существующий `_leave()`.
- CTA завершения использует `context.pop()`; origin берётся из `plan != null`.

### Empty

- «Всё повторено» и «Дневной лимит» используют `ReviewCompletionEmptyView`.
- У дневного лимита сохранены все три действия и callbacks:
  «Продолжить без лимита», «Тренировать», «Назад».
- Иначе — одно действие «Назад».
- `ReviewEmptyView`, `AppEmptyState` и `confirmReviewExit` не менялись.

---

## 4. ARB

Добавлен единый набор `sessionCompletion*` (title/result/unit, confident,
difficult, time, progress, percent, remaining, feedPosition, notes, CTA,
feedEmpty). Используется ICU-плюрализация.

Удалены подтверждённо неиспользуемые после миграции:

- `reviewSummaryTitle`;
- `reviewSummaryDuration`;
- `reviewSummaryAccuracy`;
- `reviewAgainAction`;
- `reviewToDeckAction`;
- `feedEndTitle`;
- `feedEndMessage`.

`reviewDone` оставлен: он используется Study-режимами. Старые
`reviewCompleted*`, `reviewTimeUpMessage`, `practiceCompletedMessage` не входят
в текущий cleanup-скоуп и оставлены без массовой чистки.

---

## 5. Тесты

Добавлены:

- `test/unit/review/session_completion_data_test.dart` — разбивка, проценты,
  clamp, remaining, total = 0, Feed position, формат времени;
- `test/widget/review/session_completion_view_test.dart` — все 5 сценариев,
  CTA/origin, отсутствие запрещённых метрик, адаптивность 360/390/430 и
  130/150 %, empty daily limit + 150 %, empty all done.

Обновлены:

- `review_session_screen_test.dart` — новый completion, time-up, snapshot времени;
- `practice_session_screen_test.dart` — только count/note;
- `feed_session_screen_test.dart` — feed end внутри PageView, скрытие header,
  свайп назад, feed time-up position N/M и отсутствие «Просмотрено»;
- `exit_paths_test.dart` — CTA `completion-cta` и новый title.

## 6. Гейты

Актуальные результаты этой сессии:

```text
fvm flutter test --no-pub --exclude-tags golden,live
  +3803 ~1: All tests passed!

fvm flutter analyze --no-pub
  No issues found!

fvm dart format --set-exit-if-changed lib test tool
  Formatted 904 files (0 changed)

fvm flutter build windows --no-pub
  Built build/windows/x64/runner/Release/cardflow.exe
```

Golden/audit harness (вне CI):

```text
fvm flutter test --no-pub --update-goldens --tags golden \
  tool/screenshots/completion_implementation_test.dart
  +10: All tests passed.
```

---

## 7. Скриншоты

Все PNG — production-widget/маршруты Flutter, DPR 2. Кадры `01`–`05` сняты с
реальных маршрутов/планов; `06` — production empty view; `07`–`17` — production
view с демонстрационными числами (явно помечены в отчёте, не данные БД).

| Файл | Сценарий / режим |
|---|---|
| [`01_classic_complete_390x844.png`](screenshots/01_classic_complete_390x844.png) | Classic Complete, реальный маршрут 390×844 |
| [`02_classic_timeup_390x844.png`](screenshots/02_classic_timeup_390x844.png) | Classic Time Up, реальный план 390×844 |
| [`03_practice_complete_390x844.png`](screenshots/03_practice_complete_390x844.png) | Practice Complete, реальный маршрут |
| [`04_feed_end_390x844.png`](screenshots/04_feed_end_390x844.png) | Feed End, реальный `PageView` |
| [`05_feed_timeup_390x844.png`](screenshots/05_feed_timeup_390x844.png) | Feed Time Up, реальный план |
| [`06_empty_daily_limit_390x844.png`](screenshots/06_empty_daily_limit_390x844.png) | Empty daily limit |
| [`07_classic_360x800_100.png`](screenshots/07_classic_360x800_100.png) | 360×800, 100 % |
| [`08_classic_430x932_100.png`](screenshots/08_classic_430x932_100.png) | 430×932, 100 % |
| [`09_classic_390x844_130.png`](screenshots/09_classic_390x844_130.png) | 390×844, 130 % |
| [`10_classic_390x844_150.png`](screenshots/10_classic_390x844_150.png) | 390×844, 150 % |
| [`11_classic_360x800_150.png`](screenshots/11_classic_360x800_150.png) | 360×800, 150 % |
| [`12_classic_430x932_150.png`](screenshots/12_classic_430x932_150.png) | 430×932, 150 % |
| [`13_feed_end_360x800_150.png`](screenshots/13_feed_end_360x800_150.png) | Feed End, 360×800, 150 %; CTA и отсутствие вложенного scroll |
| [`14_practice_360x800_150.png`](screenshots/14_practice_360x800_150.png) | Practice, 360×800, 150 % |
| [`15_classic_timeup_390x844_150.png`](screenshots/15_classic_timeup_390x844_150.png) | Classic Time Up, 390×844, 150 % |
| [`16_feed_timeup_390x844_150.png`](screenshots/16_feed_timeup_390x844_150.png) | Feed Time Up, 390×844, 150 % |
| [`17_empty_daily_limit_360x800_150.png`](screenshots/17_empty_daily_limit_360x800_150.png) | Empty daily limit, 360×800, 150 % |

Контактный лист: [`screenshots/contact_sheet.png`](screenshots/contact_sheet.png).

---

## 8. Границы и что не менялось

Не менялись:

- `lib/domain/**`, `lib/data/**`, `lib/api/**`;
- FSRS, `review_logs`, `cards.due`/`fsrs_json`, дневные лимиты;
- схема drift/миграции/импорт/экспорт;
- маршруты GoRouter;
- `PracticeSessionEngine`, `FeedSessionEngine`;
- `StudyResultsView` и Study-режимы;
- `ReviewEmptyView`, `AppEmptyState`, `confirmReviewExit`;
- глобальные `lightPrimary`/`lightSurface`.

Известные ограничения демонстрационных кадров: `01`–`05` используют реальные
сессии с малым числом карточек, поэтому число и время малы (например `0:00` на
быстром тесте); это не фиктивная статистика, а фактическое значение сессии.
На 130–150 % метрики остаются в три колонки, а легенда четырёх оценок
перестраивается в 2 × 2; длинный empty-контент прокручивается, если не
помещается.
