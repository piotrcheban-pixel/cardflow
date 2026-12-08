# COMPONENT_REUSE_MAP — Practice и Study-режимы

**Задача:** REDESIGN-17 · Wave 3. Карта переиспользования существующих
компонентов и список новых. Ни один пункт здесь ещё не реализован.
**HEAD:** `c00a46b`. **Границы:** Classic B+, Feed C+, Completion C, FSRS и
движки не переписываются.

---

## 1. Инвентарь существующих компонентов

| Компонент | Файл | Кто использует сейчас | Решение Wave 3 |
|---|---|---|---|
| `ClassicStudyCard` | `lib/ui/review/classic/classic_study_card.dart` | Classic | **Переиспользовать без изменений** в Practice |
| `ClassicControlDock` | `classic/classic_control_dock.dart` | Classic | **Переиспользовать** в Practice; аддитивно `revealKey` (default `review-reveal`) |
| `ClassicStudyAppBar` | `classic/classic_study_app_bar.dart` | Classic | **Переиспользовать** в Practice/Test/Typing/VF; аддитивно `infoMessage`/`infoTooltip`/`onInfo` (Classic не передаёт — вид не меняется) |
| `ClassicProgressIndicator` | `classic/classic_progress_indicator.dart` | Classic app bar | **Переиспользовать** внутри app bar; отдельно не дублировать |
| `ClassicStudyTheme` | `classic/classic_study_theme.dart` | Classic | **Переиспользовать** как палитру/геометрию; новую палитру не создавать |
| `ReviewSessionAppBar` | `review_chrome.dart` | Practice, Test, Typing, VF, Match, Feed? | **Не использовать** после миграции; оставить как legacy до отдельной чистки |
| `SessionProgressStrip` | `review_chrome.dart` | Practice | **Не использовать** в Practice после миграции; legacy |
| `ReviewCardView` / `SessionCard` | `review/review_card_view.dart`, `session_card.dart` | Practice (после миграции — никто?) | **Не использовать** в Practice; не удалять (правило FIX_PLAN) |
| `ReviewToolbar` / `RatingButton` | `review_toolbar.dart` | Practice, Classic dock | `RatingButton` — **переиспользовать** через `ClassicControlDock`; `ReviewToolbar` — legacy |
| `StudyQuestionCard` | `study/study_session_chrome.dart` | Test, Typing, VF | **Переработать на месте** (Classic-поверхность, Manrope, 13/18) и переиспользовать; не дублировать |
| `StudyWorkspace` | `study_session_chrome.dart` | Typing, VF | **Заменить** на `StudyScene`; после миграции удалить |
| `StudyProgressBar` | `study_session_chrome.dart` | Test, Typing, VF | **Заменить** на прогресс в шапке; логику `currentIndex` перенести |
| `StudyFooterAction` | `study_session_chrome.dart` | Test, VF | **Заменить** на `StudyActionDock`; удалить после миграции |
| `StudyResultsView` | `study_session_chrome.dart` | Test, Typing, VF | **Переработать представление**, API/поведение сохранить (`studyResultsScore`, CF-18) |
| `ReviewLoadingView` | `review_chrome.dart` | все | Переиспользовать (скелетон на canvas) |
| `ReviewLoadErrorView` | `review_chrome.dart` | все | Переиспользовать |
| `ReviewEmptyView` | `review_chrome.dart` | Test/Typing/VF/Match | Переиспользовать (не менять; P3 CF-23 вне волны) |
| `ReviewCompletionEmptyView` | `completion/review_completion_empty_view.dart` | Practice/Classic/Feed | Переиспользовать |
| `SessionCompletionView` | `completion/session_completion_view.dart` | Practice/Classic/Feed | Переиспользовать без изменений |
| `SessionCompletionTheme` | `completion/session_completion_theme.dart` | Completion | Переиспользовать для `StudyResultsView` (Manrope/ink/primary/mint) |
| `AppPanel` | `components/app_surfaces.dart` | StudyQuestionCard, результаты | Переиспользовать |
| `AppProgressBar` | `app_surfaces.dart` | Classic >12, StudyProgressBar | Переиспользовать внутри `ClassicProgressIndicator` |
| `AppActionBar` | `components/app_action_bar.dart` | StudyResults (CF-18) | Переиспользовать; не менять |
| `AppStatusChip` | `app_surfaces.dart` | предпросмотр, режимы | Для служебных плашек «Пар» — **не использовать** (это статус, не метрика); оставить `_MatchStat` на токенах |
| `AppEmptyState`/`AppErrorState` | `app_surfaces.dart` | состояния | Переиспользовать через `Review*View` |
| `AppTypography.study*` | `theme/app_typography.dart` | Classic | Переиспользовать; добавить только `studyTaskQuestion`/`studyTaskBody` |
| `AppColors.feedback*` | `theme/app_tokens.dart` | Test/Typing/VF | Переиспользовать в `StudyFeedbackPanel` |
| `AppShadows.card`, `AppRadii`, `AppSpacing`, `AppSizes` | `theme/app_tokens.dart` | все | Переиспользовать |
| `AppMotion`, `AppDurations` | `ui/motion.dart`, `app_tokens.dart` | все | Переиспользовать (320 мс, reduced motion) |
| `CardContentView`/`CardText`/`ClozeText`/`LatexText` | `ui/cards/content/` | все | Переиспользовать без изменений; guard-тесты не ослаблять |

### 1.1. Уже существующая дублирующаяся «палитра-фасад»

`ClassicStudyTheme`, `FeedTheme`, `SessionCompletionTheme` — три
семантических фасада над одними и теми же `AppColors.deck*`. Это
**не** новые палитры (значения совпадают), но дублирование слоя. Wave 3
**не создаёт четвёртый фасад** и не переписывает три существующих
(границы: Classic/Feed/Completion не трогаем). Новый код использует
`ClassicStudyTheme` + `SessionCompletionTheme`; консолидация — отдельный
ADR в Wave 4 (гигиена).

---

## 2. Новые компоненты (все — только после утверждения плана)

| Компонент | Файл (предлагаемый) | Назначение | Что переиспользует |
|---|---|---|---|
| `StudyScene` | `lib/ui/review/study_frame/study_scene.dart` | тёплый canvas, ширина колонки, верхняя привязка, прокрутка, нижний слот | `ClassicStudyTheme`, `AppSizes`, `AppSpacing` |
| `StudyActionDock` | `study_frame/study_action_dock.dart` | 1–2 действия, прижатые внизу, адаптив 130/150 % | `FilledButton`/`OutlinedButton`, `AppTypography.studyRatingLabel`, `AppRadii.input` |
| `StudyFeedbackPanel` | `study_frame/study_feedback_panel.dart` | тон (correct/wrong/almost), заголовок, содержимое | `AppColors.feedback*`, `AppRadii.input`, `AppTypography` |
| `StudyFrameMetrics` | `study_frame/study_frame_metrics.dart` | геометрия Study (ширина, отступы, высоты, пороги) | `ClassicStudyTheme` (значения сцены), `AppSizes` |
| `HyphenatingText` (CF-07) | `lib/ui/cards/content/hyphenating_text.dart` | soft hyphen + дефис на переносе | `LatexMarkup` (сегменты), `AppTypography` |
| `SoftHyphenator` (CF-07) | `lib/domain/text/soft_hyphenation.dart` | слоговые точки, кэш | чистый Dart |

**Не создавать:**
- вторую карточку вопроса/ответа (использовать `ClassicStudyCard` или
  существующий `StudyQuestionCard`);
- четвёртую палитру/`FeedTheme`-клон;
- «универсальный Study-экран» с одинаковыми кнопками;
- копии `RatingButton`, `AppProgressBar`, `AppActionBar`;
- новые наборы радиусов/отступов (использовать `AppSpacing`/`AppRadii`).

---

## 3. Изменяемые компоненты (аддитивно, default = прежнее)

| Файл | Изменение | Почему безопасно |
|---|---|---|
| `classic/classic_study_app_bar.dart` | `infoMessage`, `infoTooltip`, `onInfo` (иконка `review-info`), `showFsrsBadge`? — нет, FSRS в Classic не показывается; Study больше не показывает | Classic не передаёт info → пиксельно тот же вид; тест `classic_study_app_bar_test` + новый тест info |
| `classic/classic_control_dock.dart` | `revealKey` (по умолчанию `review-reveal`) | Classic не передаёт → прежний ключ |
| `study/study_session_chrome.dart` | рестайл `StudyQuestionCard`, `StudyResultsView`; удаление `StudyWorkspace`/`StudyProgressBar`/`StudyFooterAction` после миграции | API `StudyResultsView` сохраняется; тесты результатов обновляются только по представлению |
| `ui/theme/app_typography.dart` | `studyTaskQuestion` 27/37 Manrope 700, `studyTaskBody` 17/26 Inter 400 | новые токены, существующие не меняются |
| `ui/review/practice_session_screen.dart` | переход на Classic-сцену/док/шапку | движок/порты/завершение не меняются |
| `ui/study/{multiple_choice,typing,match,true_false}_screen.dart` | каркас, док, обратная связь; механика сохраняется | ключи/контроллер/проверки не меняются |
| `ui/shell/app_sidebar.dart`, `app_shell.dart` | CF-19: раскрываемый rail/подписи | оболочка, не главная; тесты навигации |
| `ui/generation/generation_preview_screen.dart` | CF-20: скрыть нулевые блоки изображений | presentation-only; генерация не меняется |
| `lib/l10n/app_ru.arb` | CF-20: `generationPreviewAddImage`? (проверить существующие `cardFormAddQuestionImage`/`...AnswerImage` — новых строк не нужно); CF-19: подписи уже есть; CF-17: изменить `trueFalseWrong` при утверждении «Неверно» | только ARB, локализация ru |

---

## 4. Карта переиспользования по экранам

```
Practice
  StudySessionBar (ClassicStudyAppBar + info)
    ClassicProgressIndicator
  ClassicStudyScene (извлечь) / ClassicStudyCard + ClassicControlDock
    RatingButton ×4
  SessionCompletionView / ReviewCompletionEmptyView / ReviewLoadErrorView / ReviewLoadingView
  AppTypography.study* + ClassicStudyTheme

Test / Typing / VF
  StudySessionBar (ClassicStudyAppBar + info? only if needed)
    ClassicProgressIndicator
  StudyScene
    StudyQuestionCard (restyle)
      CardContentView / CardText / LatexText / ClozeText
    mode content (options / input / statement)
    StudyFeedbackPanel
  StudyActionDock
  StudyResultsView (restyle) + AppActionBar
  ReviewEmptyView / ReviewLoadErrorView / ReviewLoadingView

Match
  StudySessionBar (title, close; без счётчика/прогресса)
  StudyScene(scrollable: false)
    _MatchStat (restyle) + GridView
  Match completion panel (restyle)
  ReviewEmptyView / ReviewLoadErrorView / ReviewLoadingView
```

---

## 5. Контракты, которые нельзя потерять

| Ключ/контракт | Где используется | Требование |
|---|---|---|
| `practice-card`, `practice-reveal` | `practice_session_screen_test` | сохранить (revealKey/обёртка) |
| `review-rating-{again,hard,good,easy}`, `review-interval-*` | Practice/Classic тесты | оценки — те же `RatingButton`; интервалов нет |
| `review-close`, `review-undo`, `review-why`, `review-info` | Practice тесты | шапка сохраняет ключи |
| `study-option-$index`, `study-option-tap-$index` | Study тесты | Test — сохранить |
| `test-next`, `test-feedback`, `test-feedback-result`, `test-choose-one` | Study тесты | сохранить |
| `typing-input`, `typing-check`, `typing-show-answer`, `typing-next`, `typing-i-was-right`, `typing-expected`, `typing-diff`, `typing-feedback` | Study тесты | сохранить; diff — новый вид, ключ тот же |
| `tf-statement`, `tf-true`, `tf-false`, `tf-next`, `tf-feedback`, `tf-explanation` | Study тесты | сохранить |
| `match-tile-$index`, `match-timer`, `match-progress`, `match-moves`, `match-best`, `match-completed`, `match-restart`, `match-done`, `match-best-result` | Study тесты | сохранить |
| `study-mistakes-list`, `study-mistake-$id`, `study-repeat-mistakes`, `study-results-done` | Study тесты | сохранить |
| `studyResultsScore(correct,total)` | CF-01 | не менять порядок/ARB |
| `AppActionBar` на итогах | CF-18 | не убирать |
| `CardText` для LaTeX/cloze | guard `study_mode_latex_test` | сырой `Text` не возвращать |

---

## 6. Порядок миграции (без большого взрыва)

1. **Shared frame** (StudyScene, ActionDock, FeedbackPanel, metrics) —
   новые файлы, ещё никем не используются; тесты компонентов.
2. **Practice** — первая миграция (register: сначала Practice, потом
   Study). Проверка: Practice-тесты, Classic-тесты, скриншоты.
3. **Test** — каркас + feedback; проверить `study_modes_test`.
4. **Typing** — каркас + док + diff; проверить `study_modes_test`,
   `study_mode_latex_test`.
5. **True/False** — каркас + кнопки; проверить.
6. **Match** — каркас/сетка/завершение; проверить.
7. **StudyResultsView** — последним, чтобы не смешивать с режимами.
8. **CF-19, CF-20** — независимо, после шага 1/2.
9. **CF-22** — только после отдельного разрешения (Classic).
10. **CF-07** — отдельный ADR/spike, не смешивать с вёрсткой.

После миграции всех 4 режимов: удалить неиспользуемые
`StudyWorkspace`/`StudyProgressBar`/`StudyFooterAction`; `ReviewSessionAppBar`
оставить до поиска использований (возможно, Feed/другие).

---

## 7. Границы изменений

**Можно менять:** представление Practice/Study, общие компоненты из §3
(аддитивно), `app_typography` (только новые токены), `app_sidebar`
(CF-19), `generation_preview_screen` (CF-20, presentational), ARB,
audit-harness.

**Нельзя менять:** `PracticeSessionEngine`, `StudySessionController`,
`AnswerMatcher`, `DistractorGenerator`, `MatchGame`, `TrueFalseQuestion`,
`study_fsrs_policy`, `ReviewSessionEngine`, `ReviewQueue`, FSRS,
`review_logs`, схему БД, маршруты, импорт/экспорт, генерацию данных,
Classic B+ (кроме аддитивных опций без изменения вида), Feed C+,
Completion C (кроме использования `StudyResultsView`), главную (кроме
рейки/оболочки CF-19).
