import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/settings_fakes.dart';

/// S2-R8: до старта генерации в пиковое окно DeepSeek видна подсказка
/// «цена ×2, дешевле с HH:mm»; в off-peak подсказки нет. Часы — фейковые
/// (`clockProvider`), поэтому тест не зависит от реального времени и пояса
/// машины (ожидаемое время считается из UTC через `toLocal()`).
void main() {
  Future<void> pumpGeneration(
    WidgetTester tester, {
    required Clock clock,
    String presetId = 'deepseek',
  }) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final ProviderAccount account = testProviderAccount(presetId: presetId);
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[
          documentGatewayProvider.overrideWithValue(FakeDocumentGateway()),
          generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
          generationCardStoreProvider.overrideWithValue(
            FakeGenerationCardStore(),
          ),
          apiKeyStoreProvider.overrideWithValue(
            FakeApiKeyStore(<String, String>{
              'deepseek': 'sk-deepseek',
              'openai': 'sk-openai',
            }),
          ),
          providerAccountsStoreProvider.overrideWithValue(
            FakeProviderAccountsStore(
              ProviderAccounts.empty.withAccount(account),
            ),
          ),
          deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
          appSettingsStoreProvider.overrideWithValue(
            FakeAppSettingsStore(settings: generationSettings()),
          ),
          effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
          clockProvider.overrideWithValue(clock),
        ],
        home: const GenerationScreen(),
      ),
    );
    await tester.pumpAndSettle();
    // Запуск возможен только когда есть тема/материал — вводим тему.
    await tester.enterText(
      find.byKey(const ValueKey<String>('generation-wishes')),
      'Работа 5',
    );
    await tester.pumpAndSettle();
  }

  testWidgets('пик: подсказка о цене ×2 и времени начала off-peak', (
    tester,
  ) async {
    // Понедельник 2026-12-14, 10:30 Beijing = 02:30 UTC; пик кончается в
    // 12:00 Beijing = 04:00 UTC.
    await pumpGeneration(
      tester,
      clock: _FixedClock(DateTime.utc(2026, 12, 14, 2, 30)),
    );
    final l10n = l10nOf(tester);
    final DateTime offPeak = DateTime.utc(2026, 12, 14, 4).toLocal();
    final String time =
        '${offPeak.hour.toString().padLeft(2, '0')}:'
        '${offPeak.minute.toString().padLeft(2, '0')}';

    expect(
      find.byKey(const ValueKey<String>('generation-peak-tariff')),
      findsOneWidget,
      reason: 'в пик подсказка видна до запуска',
    );
    expect(
      find.text(l10n.generationPeakTariffHint('DeepSeek', time)),
      findsOneWidget,
      reason: 'имя провайдера — из аккаунта, время — локальное HH:mm',
    );
  });

  testWidgets('второе пиковое окно: время считается от 18:00 Beijing', (
    tester,
  ) async {
    // Понедельник, 14:30 Beijing = 06:30 UTC; пик кончается в 18:00 Beijing.
    await pumpGeneration(
      tester,
      clock: _FixedClock(DateTime.utc(2026, 12, 14, 6, 30)),
    );
    final l10n = l10nOf(tester);
    final DateTime offPeak = DateTime.utc(2026, 12, 14, 10).toLocal();
    final String time =
        '${offPeak.hour.toString().padLeft(2, '0')}:'
        '${offPeak.minute.toString().padLeft(2, '0')}';

    expect(
      find.text(l10n.generationPeakTariffHint('DeepSeek', time)),
      findsOneWidget,
    );
  });

  testWidgets('off-peak: подсказки нет', (tester) async {
    // Понедельник, 13:00 Beijing = 05:00 UTC — между окнами.
    await pumpGeneration(
      tester,
      clock: _FixedClock(DateTime.utc(2026, 12, 14, 5)),
    );

    expect(
      find.byKey(const ValueKey<String>('generation-peak-tariff')),
      findsNothing,
      reason: 'в дешёвый тариф плашка — шум',
    );
  });

  testWidgets('выходной: подсказки нет даже в часы пика', (tester) async {
    // Суббота, 10:00 Beijing.
    await pumpGeneration(
      tester,
      clock: _FixedClock(DateTime.utc(2026, 12, 19, 2)),
    );

    expect(
      find.byKey(const ValueKey<String>('generation-peak-tariff')),
      findsNothing,
      reason: 'выходные — off-peak круглосуточно',
    );
  });

  testWidgets('чужой провайдер: подсказки о тарифе DeepSeek нет', (
    tester,
  ) async {
    await pumpGeneration(
      tester,
      clock: _FixedClock(DateTime.utc(2026, 12, 14, 2, 30)),
      presetId: 'openai',
    );

    expect(
      find.byKey(const ValueKey<String>('generation-peak-tariff')),
      findsNothing,
      reason: 'расписание и цены DeepSeek к OpenAI не применяются',
    );
  });
}

/// Часы с фиксированным моментом (S2-R8): никакого `DateTime.now()` в UI.
class _FixedClock implements Clock {
  const _FixedClock(this.instant);

  final DateTime instant;

  @override
  DateTime now() => instant;
}
