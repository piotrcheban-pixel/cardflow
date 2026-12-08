import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/settings_fakes.dart';

/// CF-21 (REDESIGN-16, Wave 2): закреплённая панель «Сгенерировать» не
/// перекрывает контент формы. Проверка: при прокрутке в самый низ последний
/// элемент заканчивается выше панели, подсказка поля «Сколько карточек»
/// доступна.
void main() {
  Future<void> pumpGeneration(
    WidgetTester tester, {
    required Size size,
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
        overrides: <Override>[
          documentGatewayProvider.overrideWithValue(FakeDocumentGateway()),
          generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
          generationCardStoreProvider.overrideWithValue(
            FakeGenerationCardStore(),
          ),
          apiKeyStoreProvider.overrideWithValue(
            FakeApiKeyStore(<String, String>{'deepseek': 'sk-deepseek'}),
          ),
          providerAccountsStoreProvider.overrideWithValue(
            FakeProviderAccountsStore(
              ProviderAccounts.empty.withAccount(
                testProviderAccount(modelId: 'deepseek-chat'),
              ),
            ),
          ),
          deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
          appSettingsStoreProvider.overrideWithValue(
            FakeAppSettingsStore(settings: generationSettings()),
          ),
          effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
        ],
        home: const GenerationScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollToBottom(WidgetTester tester) async {
    for (int attempt = 0; attempt < 4; attempt++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -4000));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('390×800: контент не уходит под панель действия', (
    WidgetTester tester,
  ) async {
    await pumpGeneration(tester, size: const Size(390, 800));
    await scrollToBottom(tester);

    final Finder submit = find.byKey(
      const ValueKey<String>('generation-start'),
    );
    expect(submit, findsOneWidget);
    final double panelTop = tester.getRect(submit).top;

    final Finder lastContent = find.byKey(
      const ValueKey<String>('generation-model-change'),
    );
    expect(lastContent, findsOneWidget);
    expect(
      tester.getRect(lastContent).bottom,
      lessThanOrEqualTo(panelTop),
      reason: 'последний блок формы заканчивается выше панели',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('390×800, 150 %: подсказка поля «Сколько карточек» доступна', (
    WidgetTester tester,
  ) async {
    await pumpGeneration(tester, size: const Size(390, 800), textScale: 1.5);
    final Finder countField = find.byKey(
      const ValueKey<String>('generation-cards-count'),
    );
    await tester.scrollUntilVisible(
      countField,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final Finder submit = find.byKey(
      const ValueKey<String>('generation-start'),
    );
    expect(countField, findsOneWidget);
    expect(submit, findsOneWidget);
    // Поле (включая подсказку под ним) целиком выше панели.
    expect(
      tester.getRect(countField).bottom,
      lessThanOrEqualTo(tester.getRect(submit).top),
    );
    expect(tester.takeException(), isNull);
  });
}
