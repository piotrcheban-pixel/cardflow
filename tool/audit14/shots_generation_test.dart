// REDESIGN-14 audit: generation screen, import of materials, preview.
//
//   fvm flutter test tool/audit14/shots_generation_test.dart --no-pub \
//       --update-goldens --tags golden
//
// Пишет PNG в Redesign/audit/final/screenshots/. Только аудит.
@Tags(<String>['golden'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/generation/document_gateway.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/settings_fakes.dart';
import 'support.dart';

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

GenerationRunResult _result(List<GeneratedCard> cards) => GenerationRunResult(
  jobId: 'job-1',
  status: GenerationJobStatus.done,
  cards: cards,
  failures: const <GenerationChunkFailure>[],
  tokensUsed: 2140,
  estimatedTokens: 1800,
  duplicatesRemoved: 0,
  chunkCount: 1,
  cancelled: false,
  journalUnavailable: false,
);

const List<GeneratedCard> _cards = <GeneratedCard>[
  GeneratedCard(
    front: 'Что такое фотосинтез?',
    back: 'Процесс синтеза органических веществ из неорганических на свету.',
    cardType: CardType.basic,
    tags: <String>['биология'],
  ),
  GeneratedCard(
    front: 'Где происходит световая фаза фотосинтеза?',
    back: 'В тилакоидах хлоропластов.',
    cardType: CardType.basic,
    tags: <String>['биология'],
  ),
  GeneratedCard(
    front: 'Кто открыл фотосинтез?',
    back: 'Ян Ингенхауз в 1779 году.',
    cardType: CardType.basic,
    tags: <String>['история'],
  ),
];

void main() {
  setUpAll(() async {
    await loadAuditFonts();
  });

  late FakeDocumentGateway gateway;
  late FakeGenerationRunner runner;
  late FakeApiKeyStore keyStore;
  late FakeProviderAccountsStore accountsStore;

  setUp(() {
    gateway = FakeDocumentGateway();
    runner = FakeGenerationRunner();
    keyStore = FakeApiKeyStore(<String, String>{'deepseek': 'sk-audit'});
    accountsStore = FakeProviderAccountsStore(
      ProviderAccounts.empty.withAccount(testProviderAccount()),
    );
  });

  List<Override> overrides({bool configured = true}) {
    return <Override>[
      ...decksOverrides(
        deckRepository: FakeDeckRepository(summaries: auditSummaries()),
        cardRepository: FakeCardRepository(),
        apiKeyStore: configured ? keyStore : FakeApiKeyStore(),
        providerAccountsStore: configured
            ? accountsStore
            : FakeProviderAccountsStore(),
        appSettingsStore: FakeAppSettingsStore(),
      ),
      documentGatewayProvider.overrideWithValue(gateway),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: _inlineIsolate),
      ),
      generationRunnerProvider.overrideWithValue(runner),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    ];
  }

  Future<void> pumpGeneration(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
    bool configured = true,
  }) async {
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: overrides(configured: configured),
        initialLocation: '/generate',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> attachLecture(WidgetTester tester) async {
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 30,
      ),
    ];
    final String lecture = List<String>.filled(
      400,
      'Фотосинтез — это процесс преобразования световой энергии в химическую.',
    ).join(' ');
    gateway.bytesByPath['/tmp/лекция.txt'] = Uint8List.fromList(
      utf8.encode(lecture),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enterWishes(WidgetTester tester, String text) async {
    final Finder wishes = find.byKey(
      const ValueKey<String>('generation-wishes'),
    );
    await tester.scrollUntilVisible(
      wishes,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(wishes, text);
    await tester.pump();
  }

  testWidgets('generation initial 390', (WidgetTester tester) async {
    await pumpGeneration(tester, size: const Size(390, 844));
    await shoot(tester, 'generation', 'generation_390x844_initial');
  });

  testWidgets('generation initial 1280', (WidgetTester tester) async {
    await pumpGeneration(tester, size: const Size(1280, 800));
    await shoot(tester, 'generation', 'generation_1280x800_initial');
  });

  testWidgets('generation not configured 390', (WidgetTester tester) async {
    await pumpGeneration(tester, size: const Size(390, 844), configured: false);
    await shoot(tester, 'generation', 'generation_390x844_not_configured');
  });

  testWidgets('generation with document 390', (WidgetTester tester) async {
    await pumpGeneration(tester, size: const Size(390, 844));
    await attachLecture(tester);
    await shoot(tester, 'generation', 'generation_390x844_document');
  });

  testWidgets('generation progress 390', (WidgetTester tester) async {
    runner.pending = Completer<GenerationRunResult>();
    runner.result = _result(_cards);
    await pumpGeneration(tester, size: const Size(390, 844));
    await attachLecture(tester);
    await enterWishes(tester, 'Только фотосинтез');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await shoot(tester, 'generation', 'generation_390x844_progress');
    runner.pending!.complete(runner.result!);
    await tester.pumpAndSettle();
  });

  testWidgets('generation error 390', (WidgetTester tester) async {
    runner.error = GenerationException(GenerationErrorCode.network);
    await pumpGeneration(tester, size: const Size(390, 844));
    await attachLecture(tester);
    await enterWishes(tester, 'Только фотосинтез');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    await shoot(tester, 'generation', 'generation_390x844_error');
  });

  testWidgets('generation preview 390', (WidgetTester tester) async {
    runner.result = _result(_cards);
    await pumpGeneration(tester, size: const Size(390, 844));
    await attachLecture(tester);
    await enterWishes(tester, 'Только фотосинтез');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    await shoot(tester, 'generation', 'generation_preview_390x844');
  });

  testWidgets('generation preview 1280', (WidgetTester tester) async {
    runner.result = _result(_cards);
    await pumpGeneration(tester, size: const Size(1280, 800));
    await attachLecture(tester);
    await enterWishes(tester, 'Только фотосинтез');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    await shoot(tester, 'generation', 'generation_preview_1280x800');
  });

  testWidgets('generation preview 360 text150', (WidgetTester tester) async {
    runner.result = _result(_cards);
    await pumpGeneration(tester, size: const Size(360, 800), textScale: 1.5);
    await attachLecture(tester);
    await enterWishes(tester, 'Только фотосинтез');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    while (tester.takeException() != null) {}
    await shoot(tester, 'generation', 'generation_preview_360x800_text150');
  });

  testWidgets('generation preview 360 text130', (WidgetTester tester) async {
    runner.result = _result(_cards);
    await pumpGeneration(tester, size: const Size(360, 800), textScale: 1.3);
    await attachLecture(tester);
    await enterWishes(tester, 'Только фотосинтез');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    while (tester.takeException() != null) {}
    await shoot(tester, 'generation', 'generation_preview_360x800_text130');
  });

  testWidgets('generation preview 800x600', (WidgetTester tester) async {
    runner.result = _result(_cards);
    await pumpGeneration(tester, size: const Size(800, 600));
    await attachLecture(tester);
    await enterWishes(tester, 'Только фотосинтез');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    while (tester.takeException() != null) {}
    await shoot(tester, 'generation', 'generation_preview_800x600');
  });
}
