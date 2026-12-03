// P7.3 UI (ADR-076): экран «Генерация карточек» показывает сохранённый прогон
// и даёт «Продолжить (N из M)»/«Начать заново». Решения принимаются раннером,
// поэтому widget-тест проверяет баннер и вызовы контракта.
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cardflow/api/parsers/file_parsing_service.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/ui/generation/generation_screen.dart';
import 'package:cardflow/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/settings_fakes.dart';

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

void main() {
  late FakeGenerationRunner runner;
  late FakeApiKeyStore keyStore;
  late FakeProviderAccountsStore accountsStore;
  late FakeDeckRepository deckRepository;

  setUp(() {
    runner = FakeGenerationRunner();
    runner.resumeInfo = const GenerationResumeInfo(
      jobId: 'job-resume',
      acceptedCards: 5,
      plannedCards: 10,
      suggestedDeckName: 'лекция',
    );
    runner.result = const GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: <Never>[],
      failures: <GenerationChunkFailure>[],
      tokensUsed: 0,
      estimatedTokens: 0,
      duplicatesRemoved: 0,
      chunkCount: 0,
      cancelled: false,
    );
    keyStore = FakeApiKeyStore(<String, String>{'deepseek': 'sk-deepseek'});
    accountsStore = FakeProviderAccountsStore(
      ProviderAccounts.empty.withAccount(
        testProviderAccount(modelId: 'deepseek-chat'),
      ),
    );
    deckRepository = FakeDeckRepository();
  });

  List<Override> overrides() => <Override>[
    documentGatewayProvider.overrideWithValue(FakeDocumentGateway()),
    fileParsingServiceProvider.overrideWithValue(
      FileParsingService(isolateRunner: _inlineIsolate),
    ),
    generationRunnerProvider.overrideWithValue(runner),
    generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    apiKeyStoreProvider.overrideWithValue(keyStore),
    providerAccountsStoreProvider.overrideWithValue(accountsStore),
    deckRepositoryProvider.overrideWithValue(deckRepository),
    appSettingsStoreProvider.overrideWithValue(
      FakeAppSettingsStore(settings: generationSettings()),
    ),
    effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
  ];

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      appWithHome(overrides: overrides(), home: const GenerationScreen()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('баннер «Продолжить» виден при незавершённом прогоне', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-resume-banner')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Продолжить (5 из 10)'),
      findsOneWidget,
      reason: 'баннер показывает N из M из GenerationResumeInfo',
    );
    expect(
      find.byKey(const ValueKey<String>('generation-resume-restart')),
      findsOneWidget,
    );
    expect(runner.resumableCalls, 1);
  });

  testWidgets('«Продолжить» вызывает resume сохранённого job', (tester) async {
    await pumpScreen(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-resume-continue')),
    );
    await tester.pumpAndSettle();

    expect(runner.resumeCalls, 1);
    expect(runner.resumedJobId, 'job-resume');
    expect(
      runner.lastRequest?.deckName,
      'лекция',
      reason: 'resume подставляет имя колоды из файла снимка',
    );
  });

  testWidgets('«Начать заново» отменяет сохранённый прогон', (tester) async {
    await pumpScreen(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-resume-restart')),
    );
    await tester.pumpAndSettle();

    expect(runner.cancelCalls, 1);
    expect(runner.cancelledJobId, 'job-resume');
    expect(
      find.byKey(const ValueKey<String>('generation-resume-banner')),
      findsNothing,
      reason: 'после отмены продолжать нечего',
    );
  });
}
