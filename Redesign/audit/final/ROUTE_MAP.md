# ROUTE_MAP — маршруты, входы, выходы и возвраты

Источник: `lib/ui/router/app_router.dart` (GoRouter, `createAppRouter`).
Маршруты — фактические, не проектные.

## 1. Таблица маршрутов

| Путь | `name` | Файл-экран | Параметры / extra | Вход | Выход |
|---|---|---|---|---|---|
| `/` | `decks` | `decks_screen.dart` | — | старт приложения, ветка оболочки | системный back = выход из приложения |
| `/statistics` | `statistics` | `statistics_screen.dart` | — | sidebar/Drawer/rail | ветка оболочки |
| `/settings` | `settings` | `settings_screen.dart` | — | sidebar/Drawer/rail | ветка оболочки |
| `/decks/:deckId` | `deck` | `deck_screen.dart` | `deckId` | карточка колоды, списки | `deck-back`, системный back |
| `/decks/:deckId/study` | `study` | `review_session_screen.dart` | `deckId`, `?limits=ignore` | «Учить», лист режимов, экран колоды | `review-close` → `confirmReviewExit`; back |
| `/decks/:deckId/feed` | `feed` | `feed_session_screen.dart` | `deckId` | лист режимов | назад → `confirmReviewExit(kind: feed)`; свайп назад; completion |
| `/decks/:deckId/practice` | `practice` | `practice_session_screen.dart` | `deckId` | лист режимов | назад → `confirmReviewExit(kind: practice)` |
| `/decks/:deckId/test` | `test` | `study/multiple_choice_screen.dart` | `deckId` | лист режимов | X → выход; `PopScope` |
| `/decks/:deckId/typing` | `typing` | `study/typing_screen.dart` | `deckId` | лист режимов | X → выход |
| `/decks/:deckId/match` | `match` | `study/match_screen.dart` | `deckId` | лист режимов | X → выход |
| `/decks/:deckId/true-false` | `trueFalse` | `study/true_false_screen.dart` | `deckId` | лист режимов | X → выход |
| `/constructor` | `constructor` | `session_constructor_screen.dart` | `?deck=`, `?tag=` | sidebar, лист режимов | назад; старт → `/session/*` с `extra` |
| `/session/classic` | `sessionClassic` | `review_session_screen.dart` | `extra: SessionPlan` | конструктор | completion → `context.pop()` |
| `/session/feed` | `sessionFeed` | `feed_session_screen.dart` | `extra: SessionPlan` | конструктор | completion → `context.pop()` |
| `/decks/:deckId/cards/new` | `cardNew` | `card_form_screen.dart` | `deckId` | экран колоды, пусто | назад; discard-диалог; сохранить → back |
| `/decks/:deckId/cards/:cardId/edit` | `cardEdit` | `card_form_screen.dart` | `deckId`, `cardId` | карточка колоды | назад; discard; удалить |
| `/archive` | `archive` | `archive_screen.dart` | — | sidebar/Drawer/rail; верхний уровень | назад; восстановить/удалить |
| `/generate` | `generation` | `generation_screen.dart` | — | sidebar, пусто, «Новая колода»→ИИ | назад/`generation-exit-*`; предпросмотр — push |
| `/decks/:deckId/generate` | `deckGeneration` | `generation_screen.dart` | `deckId` | экран колоды | назад/подтверждение |
| `/settings/generation` | `generationSettings` | `generation_settings_screen.dart` | — | настройки, баннер провайдера | назад |
| `/diagnostics` | `diagnostics` | `generation_diagnostics_screen.dart` | — | sidebar, генерация, предпросмотр | назад |
| *неизвестный путь* | — | **нет** `errorBuilder` | — | deep link/URL | дефолтная страница GoRouter (EN) — `CF-04` |

Схема оболочки: `StatefulShellRoute.indexedStack` с тремя ветками
(`/`, `/statistics`, `/settings`); остальные маршруты — поверх оболочки
(верхний уровень), поэтому боковая панель в них не показывается.

## 2. Параметры и инварианты

- `?limits=ignore` — единственный query-параметр, снимает дневной лимит
  (`AppRoutes.ignoreDailyLimitsValue`); передаётся только при подтверждении
  «Продолжить без лимита». К ленте и тренировке не применяется.
- `SessionPlan` передаётся **только** через `GoRouterState.extra`. Если extra
  потерян (например, восстановление стека), `sessionPlanFromExtra` вернёт
  `null`:
  - Classic с `null` планом показывает пустое состояние;
  - Feed с `null` планом показывает `feed-plan-missing` (safe-degradation).
  Это корректная защита, но сам маршрут без `extra` остаётся валидным по URL.
- `constructor?deck=` / `?tag=` — предвыбор; после старта план уходит в
  `/session/classic|feed`.
- Всего маршрутов — **19**; веток оболочки — **3**; отдельных completion-маршрутов
  нет (view внутри сессий).

## 3. Возвраты и выходы (сводка)

| Ситуация | Фактическое поведение | Оценка |
|---|---|---|
| Выход из Classic/Feed/Practice | подтверждение `confirmReviewExit` | корректно |
| Выход из Study-режимов (Тест/Ввод/Пары/Верно-Неверно) | X + `PopScope`; подтверждение на незавершённой сессии | корректно (проверено тестами `exit_paths_test`) |
| Выход из генерации с введёнными данными | диалог «Остановить и выйти?» (`generation-exit-stop/stay`) | корректно |
| Выход из формы карточки с изменениями | discard-диалог (`card-form-discard`) | корректно |
| Кнопка «Назад» в AppBar формы карточки | есть при реальном стеке (в рендере с `initialLocation` её нет — артефакт harness, не дефект) | корректно |
| Completion → CTA | `context.pop()`: колода/конструктор/колода | корректно |
| Неизвестный маршрут | английская «Page Not Found» + `GoException` | **дефект** `CF-04` |
| Системный back на `/` | выход из приложения | ожидаемо |
| Свайп назад в Feed | разрешён (PageView + системный жест), сессия не теряет данные | корректно |

## 4. Замечания по навигации

1. **Боковая панель только в 3 ветках оболочки.** В `/archive`, `/generate`,
   `/diagnostics`, `/constructor` навигация доступна только через «назад».
   На десктопе это означает: открыв «ИИ-генерацию» из sidebar, пользователь
   теряет sidebar и должен вернуться, чтобы перейти в «Статистику». Это
   осознанная схема (верхний уровень, ADR-058), но на 1280 px она выглядит как
   «выпал из приложения» — см. `CF-34`.
2. **Icon-only rail 640–1024 px** (между Drawer и sidebar) не имеет подписей;
   пункты различаются только иконками, подсказки — по hover, которого на
   планшете нет (`CF-17`).
3. **Глубокие ссылки не объявлены** (нет `app_links`/`uni_links` в pubspec),
   поэтому 404 достижим только вручную/через URL-окружение; при этом
   обработчик ошибки всё равно обязан быть локализованным.
4. **Маршрут `/decks/:deckId/study` допускает `deckId` несуществующей колоды** —
   экран уйдёт в error/empty по данным, но не в 404. Это допустимо.
5. **`/session/classic` без `extra`** — не ошибка маршрутизации, а валидное
   пустое состояние; тесты это фиксируют.
