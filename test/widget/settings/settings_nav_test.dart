import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/settings/settings_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-05 (REDESIGN-16, Wave 2): навигация по разделам настроек на телефоне.
///
/// Контракт:
/// * на узком экране и при 130–150 % — компактное меню: виден активный раздел,
///   одно нажатие открывает все пять разделов с полными названиями;
/// * подписи не сокращаются и не уменьшаются;
/// * активный раздел обновляется при прокрутке страницы;
/// * на широком экране — прежний ряд чипов.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithHome(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          providerAccountsStore: FakeProviderAccountsStore(
            ProviderAccounts.empty,
          ),
        ),
        home: const SettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder menuButton() =>
      find.byKey(const ValueKey<String>('settings-nav-menu'));
  Finder menuItem(AppLocalizations l10n, String label) =>
      find.byKey(ValueKey<String>('settings-nav-menu-$label'));

  testWidgets('390 px: меню открывает все разделы с полными названиями', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    final AppLocalizations l10n = l10nOf(tester);

    // Ряд чипов заменён одной очевидной кнопкой, а не обрезком ряда.
    expect(menuButton(), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('settings-nav-scroll')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('settings-nav-next')),
      findsNothing,
    );

    await tester.tap(menuButton());
    await tester.pumpAndSettle();
    for (final String label in <String>[
      l10n.settingsNavLearning,
      l10n.settingsNavAppearance,
      l10n.settingsNavAccessibility,
      l10n.settingsNavAi,
      l10n.settingsNavAbout,
    ]) {
      expect(menuItem(l10n, label), findsOneWidget);
      final Text text = tester.widget<Text>(
        find.descendant(of: menuItem(l10n, label), matching: find.byType(Text)),
      );
      expect(text.data, label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('390 px: выбор раздела и активная подпись в кнопке', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(menuButton());
    await tester.pumpAndSettle();
    await tester.tap(menuItem(l10n, l10n.settingsNavAbout));
    await tester.pumpAndSettle();

    final Finder activeLabel = find.descendant(
      of: menuButton(),
      matching: find.text(l10n.settingsNavAbout),
    );
    expect(activeLabel, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('390 px: активный раздел следует за прокруткой страницы', (
    WidgetTester tester,
  ) async {
    await pump(tester);
    final AppLocalizations l10n = l10nOf(tester);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -4000));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: menuButton(),
        matching: find.text(l10n.settingsNavAbout),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('360×800, 150 %: меню и полные подписи без переполнения', (
    WidgetTester tester,
  ) async {
    await pump(tester, size: const Size(360, 800), textScale: 1.5);
    final AppLocalizations l10n = l10nOf(tester);

    expect(menuButton(), findsOneWidget);
    await tester.tap(menuButton());
    await tester.pumpAndSettle();
    for (final String label in <String>[
      l10n.settingsNavLearning,
      l10n.settingsNavAppearance,
      l10n.settingsNavAccessibility,
      l10n.settingsNavAi,
      l10n.settingsNavAbout,
    ]) {
      expect(menuItem(l10n, label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('1280 px: широкий экран — ряд чипов без меню', (
    WidgetTester tester,
  ) async {
    await pump(tester, size: const Size(1280, 800));
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('settings-nav-scroll')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey<String>('settings-nav-${l10n.settingsNavLearning}')),
      findsOneWidget,
    );
    expect(menuButton(), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
