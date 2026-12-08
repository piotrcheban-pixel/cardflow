import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/ui/cards/card_form_screen.dart';
import 'package:tezo/ui/decks/archive_screen.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/generation/generation_diagnostics_screen.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/review/practice_session_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';
import 'package:tezo/ui/router/route_not_found_screen.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/study/multiple_choice_screen.dart';
import 'package:tezo/ui/study/true_false_screen.dart';
import 'package:tezo/ui/study/typing_screen.dart';
import 'package:tezo/ui/session/session_constructor_screen.dart';
import 'package:tezo/ui/settings/generation_settings_screen.dart';
import 'package:tezo/ui/settings/settings_screen.dart';
import 'package:tezo/ui/shell/app_shell.dart';
import 'package:tezo/ui/statistics/statistics_screen.dart';

/// Имена маршрутов приложения (для тестов и навигации).
abstract final class AppRoutes {
  /// Список колод (стартовый экран).
  static const String decks = 'decks';

  /// Экран конкретной колоды.
  static const String deck = 'deck';

  /// Классическая сессия повторения.
  static const String study = 'study';

  /// Сессия в режиме «Лента» (SPEC A7.3).
  static const String feed = 'feed';

  /// Тренировка без учёта FSRS (ADR-025).
  static const String practice = 'practice';

  /// Тест с вариантами ответа (7.15).
  static const String test = 'test';

  /// Ввод ответа (7.15).
  static const String typing = 'typing';

  /// Подбор пар (7.16).
  static const String match = 'match';

  /// Верно/Неверно (7.16).
  static const String trueFalse = 'trueFalse';

  /// Конструктор сессии (SPEC A6.7).
  static const String constructor = 'constructor';

  /// Классическая сессия по плану конструктора (SPEC A6.7, ADR-018).
  static const String sessionClassic = 'sessionClassic';

  /// Сессия-лента по плану конструктора (SPEC A6.7, ADR-018).
  static const String sessionFeed = 'sessionFeed';

  /// Создание карточки.
  static const String cardNew = 'cardNew';

  /// Редактирование карточки.
  static const String cardEdit = 'cardEdit';

  /// Настройки генерации (OpenAI-совместимый сервер, ADR-013).
  static const String generationSettings = 'generationSettings';

  /// Экран «Статистика» (SPEC A6.5).
  static const String statistics = 'statistics';

  /// Экран «Настройки» (SPEC A6.6).
  static const String settings = 'settings';

  /// Экран «Архив» архивированных колод (итерация «Экран Архива»).
  static const String archive = 'archive';

  /// Диагностика генерации (ADR-073).
  static const String diagnostics = 'diagnostics';

  /// Экран генерации карточек с созданием новой колоды (A6.8).
  static const String generation = 'generation';

  /// Экран генерации карточек в существующую колоду (A6.3).
  static const String deckGeneration = 'deckGeneration';

  /// Путь списка колод.
  static const String decksPath = '/';

  /// Query-параметр отключения дневных лимитов (ADR-028).
  static const String dailyLimitsQuery = 'limits';

  /// Значение [dailyLimitsQuery]: «продолжить без дневного лимита».
  static const String ignoreDailyLimitsValue = 'ignore';

  /// Путь экрана колоды по id.
  static String deckPath(String deckId) => '/decks/$deckId';

  /// Путь сессии по колоде.
  ///
  /// [ignoreDailyLimits] (`?limits=ignore`) — пользователь подтвердил
  /// «Продолжить без лимита» в предупреждении (ADR-028).
  static String studyPath(String deckId, {bool ignoreDailyLimits = false}) =>
      ignoreDailyLimits
      ? '/decks/$deckId/study?$dailyLimitsQuery=$ignoreDailyLimitsValue'
      : '/decks/$deckId/study';

  /// Путь ленты свободного просмотра по колоде (ADR-044).
  ///
  /// Дневные лимиты к ленте не применяются: просмотр не пишет в FSRS, поэтому
  /// параметра «продолжить без лимита» здесь нет.
  static String feedPath(String deckId) => '/decks/$deckId/feed';

  /// Путь тренировки по колоде (ADR-025).
  static String practicePath(String deckId) => '/decks/$deckId/practice';

  /// Путь режима «Тест» по колоде (7.15).
  static String testPath(String deckId) => '/decks/$deckId/test';

  /// Путь режима «Ввод ответа» по колоде (7.15).
  static String typingPath(String deckId) => '/decks/$deckId/typing';

  /// Путь «Подбора пар» по колоде (7.16).
  static String matchPath(String deckId) => '/decks/$deckId/match';

  /// Путь «Верно/Неверно» по колоде (7.16).
  static String trueFalsePath(String deckId) => '/decks/$deckId/true-false';

  /// Путь конструктора сессии (SPEC A6.7).
  static const String constructorPath = '/constructor';

  /// Путь конструктора с предвыбранной колодой (вход с экрана колоды).
  static String constructorDeckPath(String deckId) =>
      '$constructorPath?deck=$deckId';

  /// Путь классической сессии по плану конструктора.
  static const String sessionClassicPath = '/session/classic';

  /// Путь сессии-ленты по плану конструктора.
  static const String sessionFeedPath = '/session/feed';

  /// Путь создания карточки в колоде.
  static String cardNewPath(String deckId) => '/decks/$deckId/cards/new';

  /// Путь редактирования карточки.
  static String cardEditPath(String deckId, String cardId) =>
      '/decks/$deckId/cards/$cardId/edit';

  /// Путь экрана настроек генерации.
  static const String generationSettingsPath = '/settings/generation';

  /// Путь экрана «Статистика» (ветка оболочки).
  static const String statisticsPath = '/statistics';

  /// Путь экрана «Настройки» (ветка оболочки).
  static const String settingsPath = '/settings';

  /// Путь экрана «Архив» архивированных колод.
  static const String archivePath = '/archive';

  /// Путь экрана «Диагностика генерации» (ADR-073).
  static const String diagnosticsPath = '/diagnostics';

  /// Путь экрана генерации карточек (новая колода).
  static const String generationPath = '/generate';

  /// Путь экрана генерации карточек в существующую колоду.
  static String deckGenerationPath(String deckId) => '/decks/$deckId/generate';
}

/// План сессии из `GoRouterState.extra`; `null` — extra не передан.
SessionPlan? sessionPlanFromExtra(Object? extra) =>
    extra is SessionPlan ? extra : null;

/// Маршрут просит игнорировать дневные лимиты (`?limits=ignore`, ADR-028).
bool _ignoresDailyLimits(GoRouterState state) =>
    state.uri.queryParameters[AppRoutes.dailyLimitsQuery] ==
    AppRoutes.ignoreDailyLimitsValue;

/// Собирает маршрутизатор приложения (ADR: GoRouter).
///
/// Функция (а не глобальный синглтон) — чтобы widget-тесты создавали чистый
/// экземпляр без общего состояния между тестами.
///
/// [navigatorKey] — ключ навигатора для глобального обработчика `Esc`
/// (`EscapeToBack`, находка N3): он стоит выше навигатора в дереве.
GoRouter createAppRouter({
  String initialLocation = AppRoutes.decksPath,
  GlobalKey<NavigatorState>? navigatorKey,
}) {
  return GoRouter(
    initialLocation: initialLocation,
    navigatorKey: navigatorKey,
    // CF-04: неизвестный адрес — русская страница продукта, а не английская
    // «Page Not Found» с сырым `GoException` (правила «локаль только ru» и
    // «сырые исключения пользователю не показывать»).
    errorBuilder: (BuildContext context, GoRouterState state) =>
        const RouteNotFoundScreen(),
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (
          BuildContext context,
          GoRouterState state,
          StatefulNavigationShell navigationShell,
        ) => AppShell(navigationShell: navigationShell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.decksPath,
                name: AppRoutes.decks,
                builder: (context, state) => const DecksScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.statisticsPath,
                name: AppRoutes.statistics,
                builder: (context, state) => const StatisticsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.settingsPath,
                name: AppRoutes.settings,
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/decks/:deckId',
        name: AppRoutes.deck,
        builder: (context, state) =>
            DeckScreen(deckId: state.pathParameters['deckId']!),
      ),
      // Архив — раздел верхнего уровня (как генерация и конструктор): открывается
      // поверх оболочки из боковой панели и мобильного меню (ADR-058).
      GoRoute(
        path: AppRoutes.archivePath,
        name: AppRoutes.archive,
        builder: (context, state) => const ArchiveScreen(),
      ),
      // Диагностика генерации — раздел верхнего уровня: доступен из оболочки,
      // с экрана генерации и из предпросмотра, всегда (в том числе в release).
      GoRoute(
        path: AppRoutes.diagnosticsPath,
        name: AppRoutes.diagnostics,
        builder: (context, state) => const GenerationDiagnosticsScreen(),
      ),
      GoRoute(
        path: '/decks/:deckId/study',
        name: AppRoutes.study,
        builder: (context, state) => ReviewSessionScreen(
          deckId: state.pathParameters['deckId']!,
          ignoreDailyLimits: _ignoresDailyLimits(state),
        ),
      ),
      GoRoute(
        path: '/decks/:deckId/feed',
        name: AppRoutes.feed,
        builder: (context, state) =>
            FeedSessionScreen(deckId: state.pathParameters['deckId']!),
      ),
      GoRoute(
        path: '/decks/:deckId/practice',
        name: AppRoutes.practice,
        builder: (context, state) =>
            PracticeSessionScreen(deckId: state.pathParameters['deckId']!),
      ),
      GoRoute(
        path: '/decks/:deckId/test',
        name: AppRoutes.test,
        builder: (context, state) =>
            MultipleChoiceScreen(deckId: state.pathParameters['deckId']!),
      ),
      GoRoute(
        path: '/decks/:deckId/typing',
        name: AppRoutes.typing,
        builder: (context, state) =>
            TypingScreen(deckId: state.pathParameters['deckId']!),
      ),
      GoRoute(
        path: '/decks/:deckId/match',
        name: AppRoutes.match,
        builder: (context, state) =>
            MatchScreen(deckId: state.pathParameters['deckId']!),
      ),
      GoRoute(
        path: '/decks/:deckId/true-false',
        name: AppRoutes.trueFalse,
        builder: (context, state) =>
            TrueFalseScreen(deckId: state.pathParameters['deckId']!),
      ),
      GoRoute(
        path: AppRoutes.constructorPath,
        name: AppRoutes.constructor,
        builder: (context, state) => SessionConstructorScreen(
          preselectedDeckId: state.uri.queryParameters['deck'],
          preselectedTag: state.uri.queryParameters['tag'],
        ),
      ),
      GoRoute(
        path: AppRoutes.sessionClassicPath,
        name: AppRoutes.sessionClassic,
        builder: (context, state) =>
            ReviewSessionScreen(plan: sessionPlanFromExtra(state.extra)),
      ),
      GoRoute(
        path: AppRoutes.sessionFeedPath,
        name: AppRoutes.sessionFeed,
        builder: (context, state) =>
            FeedSessionScreen(plan: sessionPlanFromExtra(state.extra)),
      ),
      GoRoute(
        path: '/decks/:deckId/generate',
        name: AppRoutes.deckGeneration,
        builder: (context, state) =>
            GenerationScreen(deckId: state.pathParameters['deckId']),
      ),
      GoRoute(
        path: AppRoutes.generationPath,
        name: AppRoutes.generation,
        builder: (context, state) => const GenerationScreen(),
      ),
      GoRoute(
        path: '/decks/:deckId/cards/new',
        name: AppRoutes.cardNew,
        builder: (context, state) =>
            CardFormScreen(deckId: state.pathParameters['deckId']!),
      ),
      GoRoute(
        path: '/decks/:deckId/cards/:cardId/edit',
        name: AppRoutes.cardEdit,
        builder: (context, state) => CardFormScreen(
          deckId: state.pathParameters['deckId']!,
          cardId: state.pathParameters['cardId'],
        ),
      ),
      GoRoute(
        path: AppRoutes.generationSettingsPath,
        name: AppRoutes.generationSettings,
        builder: (context, state) => const GenerationSettingsScreen(),
      ),
    ],
  );
}
