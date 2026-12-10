import 'package:tezo/domain/cards/card_media.dart';
import 'package:tezo/domain/cards/card_media_repository.dart';
import 'package:tezo/domain/cards/card_repository.dart';
import 'package:tezo/domain/decks/deck_repository.dart';
import 'package:tezo/domain/generation/api_key_store.dart';
import 'package:tezo/domain/generation/generation_settings_store.dart';
import 'package:tezo/domain/generation/provider_accounts_store.dart';
import 'package:tezo/domain/review/daily_usage_repository.dart';
import 'package:tezo/domain/review/practice_repository.dart';
import 'package:tezo/domain/study/match_best_store.dart';
import 'package:tezo/domain/review/review_repository.dart';
import 'package:tezo/data/cards/card_image_refresher.dart';
import 'package:tezo/domain/scheduling/scheduler.dart';
import 'package:tezo/domain/session/leech_repository.dart';
import 'package:tezo/domain/session/session_preset_repository.dart';
import 'package:tezo/domain/session/session_seed.dart';
import 'package:tezo/domain/settings/app_settings_store.dart';
import 'package:tezo/domain/statistics/statistics_repository.dart';
import 'package:tezo/domain/transfer/deck_transfer_service.dart';
import 'package:tezo/domain/transfer/file_gateway.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/card_form_screen.dart';
import 'package:tezo/ui/components/escape_to_back.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/m3e/m3e.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/review/practice_session_screen.dart';
import 'package:tezo/ui/study/match_screen.dart';
import 'package:tezo/ui/study/multiple_choice_screen.dart';
import 'package:tezo/ui/study/true_false_screen.dart';
import 'package:tezo/ui/study/typing_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/session/session_constructor_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'decks_fakes.dart';
import 'generation_fakes.dart';
import 'review_fakes.dart';
import 'session_fakes.dart';
import 'settings_fakes.dart';

/// Тестовый harness приложения TEZO (итерация 1).
///
/// Повторяет продовую обвязку: `MaterialApp` (`material_ui`, ADR-001) +
/// `M3ETheme` в `builder` (M3EMaterialApp не принимает `routerConfig`, ADR-007),
/// локаль только `ru`, делегаты локализации — из `material_ui`.

/// `builder` с M3E-темой, спроецированной из Material-темы приложения —
/// ровно как в `lib/ui/app.dart` (ADR-019 §2): иначе M3E перекрывает шрифт,
/// типографику и dynamic color, и widget-тесты проверяют не продовый вид.
///
/// Сюда же входит [EscapeToBack] — глобальный `Esc` = «назад» (находка N3):
/// тесты навигации проверяют ту же обвязку, что и приложение.
Widget m3eThemeBuilder(BuildContext context, Widget? child) {
  return M3ETheme(
    data: M3EThemeData.fromMaterial(Theme.of(context)),
    child: child!,
  );
}

/// Продовая обвязка `builder` с глобальным обработчиком `Esc` и M3E-темой.
Widget appBuilderWith(
  BuildContext context,
  Widget? child,
  GlobalKey<NavigatorState> navigatorKey,
) {
  return EscapeToBack(
    navigatorKey: navigatorKey,
    child: M3ETheme(
      data: M3EThemeData.fromMaterial(Theme.of(context)),
      child: child!,
    ),
  );
}

/// Делегаты локализации для `material_ui` MaterialApp (не framework-версия).
final List<LocalizationsDelegate<dynamic>> ruLocalizationDelegates =
    <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ];

/// Собирает приложение с GoRouter и фейковым data-слоем.
Widget appWithRouter({
  required List<Override> overrides,
  required List<GoRoute> routes,
  String initialLocation = '/',
}) {
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final GoRouter router = GoRouter(
    initialLocation: initialLocation,
    routes: routes,
    navigatorKey: navigatorKey,
  );
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: ruLocalizationDelegates,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      builder: (BuildContext context, Widget? child) =>
          appBuilderWith(context, child, navigatorKey),
      routerConfig: router,
    ),
  );
}

/// Собирает приложение с **продовым** маршрутизатором [createAppRouter] —
/// так тесты навигации проверяют те же маршруты и оболочку, что и приложение.
Widget appWithAppRouter({
  required List<Override> overrides,
  String initialLocation = AppRoutes.decksPath,
}) {
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  final GoRouter router = createAppRouter(
    initialLocation: initialLocation,
    navigatorKey: navigatorKey,
  );
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: ruLocalizationDelegates,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      builder: (BuildContext context, Widget? child) =>
          appBuilderWith(context, child, navigatorKey),
      routerConfig: router,
    ),
  );
}

/// Собирает приложение без роутера (один экран — `home`).
Widget appWithHome({required List<Override> overrides, required Widget home}) {
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: ruLocalizationDelegates,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      navigatorKey: navigatorKey,
      builder: (BuildContext context, Widget? child) =>
          appBuilderWith(context, child, navigatorKey),
      home: home,
    ),
  );
}

/// Маршруты приложения итерации 2: «Колоды», «Колода», сессия, форма карточки.
List<GoRoute> decksRoutes() {
  return <GoRoute>[
    GoRoute(
      path: '/',
      builder: (BuildContext context, GoRouterState state) =>
          const DecksScreen(),
    ),
    GoRoute(
      path: '/decks/:id',
      builder: (BuildContext context, GoRouterState state) =>
          DeckScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/decks/:id/study',
      builder: (BuildContext context, GoRouterState state) =>
          ReviewSessionScreen(
            deckId: state.pathParameters['id']!,
            ignoreDailyLimits: _ignoresDailyLimits(state),
          ),
    ),
    GoRoute(
      path: '/decks/:id/feed',
      builder: (BuildContext context, GoRouterState state) =>
          FeedSessionScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/decks/:id/practice',
      builder: (BuildContext context, GoRouterState state) =>
          PracticeSessionScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/decks/:id/test',
      builder: (BuildContext context, GoRouterState state) =>
          MultipleChoiceScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/decks/:id/typing',
      builder: (BuildContext context, GoRouterState state) =>
          TypingScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/decks/:id/match',
      builder: (BuildContext context, GoRouterState state) =>
          MatchScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/decks/:id/true-false',
      builder: (BuildContext context, GoRouterState state) =>
          TrueFalseScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/constructor',
      builder: (BuildContext context, GoRouterState state) =>
          SessionConstructorScreen(
            preselectedDeckId: state.uri.queryParameters['deck'],
          ),
    ),
    GoRoute(
      path: '/session/classic',
      builder: (BuildContext context, GoRouterState state) =>
          ReviewSessionScreen(plan: sessionPlanFromExtra(state.extra)),
    ),
    GoRoute(
      path: '/session/feed',
      builder: (BuildContext context, GoRouterState state) =>
          FeedSessionScreen(plan: sessionPlanFromExtra(state.extra)),
    ),
    GoRoute(
      path: '/decks/:id/cards/new',
      builder: (BuildContext context, GoRouterState state) =>
          CardFormScreen(deckId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/decks/:id/cards/:cardId/edit',
      builder: (BuildContext context, GoRouterState state) => CardFormScreen(
        deckId: state.pathParameters['id']!,
        cardId: state.pathParameters['cardId'],
      ),
    ),
  ];
}

/// Подменяет data-слой фейками (без БД, плагинов и сети).
///
/// [generationSettingsStore] и [apiKeyStore] по умолчанию — in-memory фейки
/// (`FakeGenerationSettingsStore` / `FakeApiKeyStore`, ADR-013): экран настроек
/// генерации не должен трогать drift и `flutter_secure_storage` в тестах.
List<Override> decksOverrides({
  required DeckRepository deckRepository,
  CardRepository? cardRepository,
  ReviewRepository? reviewRepository,
  PracticeRepository? practiceRepository,
  Scheduler? scheduler,
  DeckTransferService? transferService,
  FileGateway? fileGateway,
  GenerationSettingsStore? generationSettingsStore,
  ProviderAccountsStore? providerAccountsStore,
  ApiKeyStore? apiKeyStore,
  CardMediaRepository? cardMediaRepository,
  CardImageGateway? imageGateway,
  SessionPresetRepository? sessionPresetRepository,
  LeechRepository? leechRepository,
  AppSettingsStore? appSettingsStore,
  StatisticsRepository? statisticsRepository,
  FakeExternalLinkLauncher? externalLinkLauncher,
  DailyUsageRepository? dailyUsageRepository,
  CardImageRefresher? cardImageRefresher,
  MatchBestStore? matchBestStore,
  SessionSeedSource? sessionSeedSource,
}) {
  return <Override>[
    deckRepositoryProvider.overrideWithValue(deckRepository),
    cardRepositoryProvider.overrideWithValue(
      cardRepository ?? FakeCardRepository(),
    ),
    reviewRepositoryProvider.overrideWithValue(
      reviewRepository ?? FakeReviewRepository(),
    ),
    practiceRepositoryProvider.overrideWithValue(
      practiceRepository ?? FakePracticeRepository(),
    ),
    schedulerProvider.overrideWithValue(scheduler ?? FsrsScheduler()),
    deckTransferServiceProvider.overrideWithValue(
      transferService ?? FakeDeckTransferService(),
    ),
    fileGatewayProvider.overrideWithValue(fileGateway ?? FakeFileGateway()),
    generationSettingsStoreProvider.overrideWithValue(
      generationSettingsStore ?? FakeGenerationSettingsStore(),
    ),
    providerAccountsStoreProvider.overrideWithValue(
      providerAccountsStore ?? FakeProviderAccountsStore(),
    ),
    apiKeyStoreProvider.overrideWithValue(apiKeyStore ?? FakeApiKeyStore()),
    cardMediaRepositoryProvider.overrideWithValue(
      cardMediaRepository ?? FakeCardMediaRepository(),
    ),
    imageGatewayProvider.overrideWithValue(
      imageGateway ?? FakeCardImageGateway(),
    ),
    sessionPresetRepositoryProvider.overrideWithValue(
      sessionPresetRepository ?? FakeSessionPresetRepository(),
    ),
    leechRepositoryProvider.overrideWithValue(
      leechRepository ?? FakeLeechRepository(),
    ),
    appSettingsStoreProvider.overrideWithValue(
      appSettingsStore ?? FakeAppSettingsStore(),
    ),
    statisticsRepositoryProvider.overrideWithValue(
      statisticsRepository ?? FakeStatisticsRepository(),
    ),
    externalLinkLauncherProvider.overrideWithValue(
      externalLinkLauncher ?? FakeExternalLinkLauncher(),
    ),
    dailyUsageRepositoryProvider.overrideWithValue(
      dailyUsageRepository ?? FakeDailyUsageRepository(),
    ),
    if (cardImageRefresher != null)
      cardImageRefresherProvider.overrideWithValue(cardImageRefresher),
    matchBestStoreProvider.overrideWithValue(
      matchBestStore ?? FakeMatchBestStore(),
    ),
    // P5 (ADR-088): по умолчанию тесты работают в базовом порядке ADR-008
    // (`null` — «не перемешивать»), иначе сотни проверок порядка стали бы
    // случайными. Тест перемешивания подменяет источник явно:
    // `FixedSessionSeedSource(<int?>[7, 8])`.
    sessionSeedSourceProvider.overrideWithValue(
      sessionSeedSource ?? FixedSessionSeedSource(<int?>[null]),
    ),
  ];
}

/// Достаёт `AppLocalizations` из смонтированного дерева (для `find.text`).
AppLocalizations l10nOf(WidgetTester tester) {
  return AppLocalizations.of(tester.element(find.byType(Scaffold).first));
}

/// Весь видимый текст под [root] (включая `Text.rich`).
///
/// Нужен там, где текст карточки рендерит `CardText`/`InlineLatexText` (7.17):
/// у такого дерева нет одного `Text.data`, а формулы приходят `Math`-виджетами.
String plainTextUnder(WidgetTester tester, Finder root) {
  final StringBuffer buffer = StringBuffer();
  final Finder matching = find.descendant(
    of: root,
    matching: find.byType(Text),
    matchRoot: true,
  );
  for (final Element element in matching.evaluate()) {
    final Text text = element.widget as Text;
    buffer.write(text.data ?? text.textSpan?.toPlainText() ?? '');
  }
  return buffer.toString();
}

/// Маршрут просит игнорировать дневные лимиты (`?limits=ignore`, ADR-028).
bool _ignoresDailyLimits(GoRouterState state) =>
    state.uri.queryParameters[AppRoutes.dailyLimitsQuery] ==
    AppRoutes.ignoreDailyLimitsValue;
