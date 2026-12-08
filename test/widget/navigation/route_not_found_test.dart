import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/router/route_not_found_screen.dart';
import 'package:tezo/ui/settings/settings_screen.dart';
import 'package:tezo/ui/statistics/statistics_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-04 (REDESIGN-16, Wave 2): неизвестный маршрут — русская страница
/// продукта без сырого `GoException`; действия ведут на главную, реальные
/// маршруты продолжают работать.
void main() {
  List<DeckSummary> decks() => <DeckSummary>[
    makeSummary(
      id: 'deck-1',
      name: 'Биология клетки',
      totalCards: 9,
      newCards: 2,
      dueCards: 3,
    ),
  ];

  Future<void> pumpAt(
    WidgetTester tester,
    String location, {
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: decks()),
        ),
        initialLocation: location,
      ),
    );
    await tester.pumpAndSettle();
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(Scaffold).first));

  testWidgets('неизвестный маршрут: русская страница без сырого исключения', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, '/unknown-route-audit');
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byType(RouteNotFoundScreen), findsOneWidget);
    expect(find.text(l10n.routeNotFoundTitle), findsOneWidget);
    expect(find.text(l10n.routeNotFoundMessage), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('route-not-found-home')),
      findsOneWidget,
    );

    // Ключевые дефекты CF-04: английский заголовок и сырое исключение.
    expect(find.text('Page Not Found'), findsNothing);
    expect(find.textContaining('GoException'), findsNothing);
    expect(find.textContaining('no routes for location'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('неизвестный вложенный маршрут — та же страница', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, '/decks/deck-1/unknown-route');
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byType(RouteNotFoundScreen), findsOneWidget);
    expect(find.text(l10n.routeNotFoundTitle), findsOneWidget);
    expect(find.textContaining('GoException'), findsNothing);
  });

  testWidgets('«На главную» возвращает к списку колод', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, '/unknown-route-audit');

    await tester.tap(
      find.byKey(const ValueKey<String>('route-not-found-home')),
    );
    await tester.pumpAndSettle();

    expect(find.byType(RouteNotFoundScreen), findsNothing);
    expect(find.byType(DecksScreen), findsOneWidget);
    expect(find.text('Биология клетки'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('действующие маршруты не задеты errorBuilder', (
    WidgetTester tester,
  ) async {
    await pumpAt(tester, '/settings');
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byType(RouteNotFoundScreen), findsNothing);

    await pumpAt(tester, '/statistics');
    expect(find.byType(StatisticsScreen), findsOneWidget);
    expect(find.byType(RouteNotFoundScreen), findsNothing);

    await pumpAt(tester, '/');
    expect(find.byType(DecksScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360×800 и 150 %: страница помещается без переполнения', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpAt(tester, '/unknown-route-audit', size: const Size(360, 800));

    expect(find.text(l10nOf(tester).routeNotFoundTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
