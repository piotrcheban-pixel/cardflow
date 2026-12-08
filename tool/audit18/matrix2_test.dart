// REDESIGN-18 final integration audit — матрица F (генерация) и вторичных
// экранов (настройки, статистика, архив, форма карточки).
//
//   fvm flutter test tool/audit18/matrix2_test.dart --no-pub --update-goldens \
//       --tags golden
//
// PNG — Redesign/audit/final/integration/screenshots/, результаты —
// evidence/matrix2.tsv. Только аудит.
@Tags(<String>['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/document_gateway.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../../test/helpers/settings_fakes.dart';
import 'support.dart';

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

late Uint8List _portrait;

StatisticsSnapshot _statisticsSnapshot() {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  return StatisticsCalculator.build(
    reviews: <ReviewSample>[
      for (int day = 0; day < 120; day++)
        for (int count = 0; count < 1 + day % 4; count++)
          ReviewSample(
            cardId: 'card-${day % 7}',
            rating: count % 5 == 0 ? 1 : 3,
            reviewedAt: today.subtract(Duration(days: day)),
            scheduledDays: 10,
          ),
    ],
    tagsByCard: <String, List<String>>{
      for (int i = 0; i < 7; i++)
        'card-$i': <String>[i.isEven ? 'электротехника' : 'теория'],
    },
    dueDates: <DateTime>[
      today,
      today.add(const Duration(days: 1, hours: 9)),
      today.add(const Duration(days: 2, hours: 18)),
      today.add(const Duration(days: 4, hours: 12)),
    ],
    now: today.add(const Duration(hours: 12)),
  );
}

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

List<GeneratedCard> _cardsWithSources() => <GeneratedCard>[
  const GeneratedCard(
    front: 'Что такое фотосинтез?',
    back: 'Синтез органических веществ из неорганических на свету.',
    cardType: CardType.basic,
    tags: <String>['биология'],
    sourceExcerpt: 'Фотосинтез — процесс преобразования световой энергии.',
    sourceFile: 'лекция.txt',
  ),
  GeneratedCard(
    front: 'Где происходит световая фаза?',
    back: 'В тилакоидах хлоропластов.',
    cardType: CardType.basic,
    tags: const <String>['биология'],
    questionImages: <GeneratedCardImage>[
      GeneratedCardImage(
        bytes: _portrait,
        mediaType: AttachmentMediaType.png,
        query: 'хлоропласт',
        sourceUrl: 'https://example.org/chloroplast',
      ),
    ],
  ),
  const GeneratedCard(
    front: 'Кто открыл фотосинтез?',
    back: 'Ян Ингенхауз в 1779 году.',
    cardType: CardType.cloze,
    tags: <String>['история'],
    sourceExcerpt:
        'Ингенхауз в 1779 году показал, что растения выделяют кислород.',
    sourceFile: 'лекция.txt',
  ),
];

List<GeneratedCard> _cardsWithoutSources() => <GeneratedCard>[
  const GeneratedCard(
    front: 'Что такое фотосинтез?',
    back: 'Синтез органических веществ из неорганических на свету.',
    cardType: CardType.basic,
    tags: <String>['биология'],
  ),
  const GeneratedCard(
    front:
        'Объясните, как связаны световая и темновая фазы фотосинтеза и почему '
        'процесс невозможен без мембран тилакоидов',
    back:
        'Световая фаза создаёт АТФ и НАДФ·H на мембранах тилакоидов, а темновая '
        'использует их в цикле Кальвина в строме; без мембран нет градиента.',
    cardType: CardType.basic,
    tags: <String>['биология'],
  ),
];

void main() {
  final AuditRecorder recorder = AuditRecorder('matrix2');

  setUpAll(() async {
    await loadAuditFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
  });

  tearDownAll(() => recorder.flush());

  late FakeDocumentGateway gateway;
  late FakeGenerationRunner runner;
  late FakeCardImageGateway imageGateway;

  setUp(() {
    gateway = FakeDocumentGateway();
    runner = FakeGenerationRunner();
    imageGateway = FakeCardImageGateway();
  });

  List<Override> generationOverrides({bool configured = true}) {
    return <Override>[
      ...decksOverrides(
        deckRepository: FakeDeckRepository(summaries: oneSummary()),
        cardRepository: FakeCardRepository(),
        reviewRepository: FakeReviewRepository(),
        practiceRepository: FakePracticeRepository(),
        apiKeyStore: configured
            ? FakeApiKeyStore(<String, String>{'deepseek': 'sk-audit'})
            : FakeApiKeyStore(),
        providerAccountsStore: configured
            ? FakeProviderAccountsStore(
                ProviderAccounts.empty.withAccount(testProviderAccount()),
              )
            : FakeProviderAccountsStore(),
        appSettingsStore: FakeAppSettingsStore(),
        imageGateway: imageGateway,
      ),
      documentGatewayProvider.overrideWithValue(gateway),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: _inlineIsolate),
      ),
      generationRunnerProvider.overrideWithValue(runner),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    ];
  }

  Future<void> pump(WidgetTester tester, AuditView view, Widget app) async {
    setView(tester, view);
    await tester.pumpWidget(app);
    await tester.pump();
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 20),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 4),
      );
    } on Object {
      await tester.pump(const Duration(milliseconds: 600));
    }
  }

  Future<void> attachLecture(WidgetTester tester) async {
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 40,
      ),
    ];
    gateway.bytesByPath['/tmp/лекция.txt'] = Uint8List.fromList(
      utf8.encode(
        List<String>.filled(
          400,
          'Фотосинтез — это процесс преобразования световой энергии в химическую.',
        ).join(' '),
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> startGeneration(WidgetTester tester) async {
    final Finder wishes = find.byKey(
      const ValueKey<String>('generation-wishes'),
    );
    if (wishes.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        wishes,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(wishes, 'Только фотосинтез');
      await tester.pump();
    }
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pump();
    try {
      await tester.pumpAndSettle(
        const Duration(milliseconds: 20),
        EnginePhase.sendSemanticsUpdate,
        const Duration(seconds: 6),
      );
    } on Object {
      await tester.pump(const Duration(milliseconds: 800));
    }
  }

  const List<AuditView> generationViews = <AuditView>[
    AuditView(Size(320, 720), scale: 1.5),
    AuditView(Size(360, 800), scale: 1.5),
    AuditView(Size(390, 844)),
    AuditView(Size(800, 600)),
    AuditView(Size(1280, 800)),
  ];

  // --- G1: экран генерации (до запуска) ---------------------------------
  for (final AuditView view in generationViews) {
    testWidgets('generation initial ${view.tag}', (WidgetTester tester) async {
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: generationOverrides(),
          initialLocation: '/generate',
        ),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'F_generation',
        id: 'generation_initial_${view.tag}',
        view: view,
      );
    });

    testWidgets('generation document ${view.tag}', (WidgetTester tester) async {
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: generationOverrides(),
          initialLocation: '/generate',
        ),
      );
      await attachLecture(tester);
      await shoot(
        tester,
        recorder: recorder,
        area: 'F_generation',
        id: 'generation_document_${view.tag}',
        view: view,
      );
    });
  }

  // --- G2: предпросмотр с источниками и изображением ---------------------
  for (final AuditView view in generationViews) {
    testWidgets('preview sources ${view.tag}', (WidgetTester tester) async {
      runner.result = _result(_cardsWithSources());
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: generationOverrides(),
          initialLocation: '/generate',
        ),
      );
      await attachLecture(tester);
      await startGeneration(tester);
      await shoot(
        tester,
        recorder: recorder,
        area: 'F_preview',
        id: 'preview_sources_${view.tag}',
        view: view,
      );
    });

    testWidgets('preview no sources ${view.tag}', (WidgetTester tester) async {
      runner.result = _result(_cardsWithoutSources());
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: generationOverrides(),
          initialLocation: '/generate',
        ),
      );
      await attachLecture(tester);
      await startGeneration(tester);
      await shoot(
        tester,
        recorder: recorder,
        area: 'F_preview',
        id: 'preview_nosources_${view.tag}',
        view: view,
      );
    });
  }

  // --- G3: ошибка генерации ---------------------------------------------
  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('generation error ${view.tag}', (WidgetTester tester) async {
      runner.error = GenerationException(GenerationErrorCode.network);
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: generationOverrides(),
          initialLocation: '/generate',
        ),
      );
      await attachLecture(tester);
      await startGeneration(tester);
      await shoot(
        tester,
        recorder: recorder,
        area: 'F_preview',
        id: 'generation_error_${view.tag}',
        view: view,
      );
    });
  }

  // --- G4: добавление изображения в предпросмотре -----------------------
  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
  ]) {
    testWidgets('preview add image ${view.tag}', (WidgetTester tester) async {
      runner.result = _result(_cardsWithoutSources());
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: generationOverrides(),
          initialLocation: '/generate',
        ),
      );
      await attachLecture(tester);
      await startGeneration(tester);
      // «Добавить к вопросу» читает файл через documentGateway.
      gateway.picked = <PickedDocument>[
        PickedDocument(
          path: '/tmp/photo.png',
          name: 'photo.png',
          sizeBytes: _portrait.length,
        ),
      ];
      gateway.bytesByPath['/tmp/photo.png'] = _portrait;
      final Finder add = find.byKey(
        const ValueKey<String>('generation-preview-question-add-0'),
      );
      if (add.evaluate().isNotEmpty) {
        await tester.ensureVisible(add.first);
        await tester.pump();
        await tester.tap(add.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'F_preview',
        id: 'preview_addimage_${view.tag}',
        view: view,
      );
    });
  }

  // --- G4b: карточка с цитатой-источником (production-форма) --------------
  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('preview quoted source ${view.tag}', (
      WidgetTester tester,
    ) async {
      runner.result = _result(<GeneratedCard>[
        const GeneratedCard(
          front: 'Что такое фотосинтез?',
          back: 'Синтез органических веществ из неорганических на свету.',
          cardType: CardType.basic,
          tags: <String>['биология'],
          sourceExcerpt:
              'Фотосинтез — процесс преобразования световой энергии.',
          sourceFile: 'лекция.txt',
          quoteRef: 'q-1',
          sourceAnchorText:
              'Фотосинтез — это процесс преобразования световой энергии в '
              'химическую энергию органических веществ.',
          sourceAnchorSection: 'Раздел 1. Фотосинтез',
        ),
        const GeneratedCard(
          front: 'Где происходит световая фаза?',
          back: 'В тилакоидах хлоропластов.',
          cardType: CardType.basic,
          tags: <String>['биология'],
          quoteRef: 'q-2',
          sourceAnchorText: 'Световая фаза протекает на мембранах тилакоидов.',
        ),
      ]);
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: generationOverrides(),
          initialLocation: '/generate',
        ),
      );
      await attachLecture(tester);
      await startGeneration(tester);
      await shoot(
        tester,
        recorder: recorder,
        area: 'F_preview',
        id: 'preview_quoted_${view.tag}',
        view: view,
      );
    });
  }

  // --- G5: экран генерации без ключа ------------------------------------
  testWidgets('generation not configured 390', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await pump(
      tester,
      view,
      appWithAppRouter(
        overrides: generationOverrides(configured: false),
        initialLocation: '/generate',
      ),
    );
    await shoot(
      tester,
      recorder: recorder,
      area: 'F_generation',
      id: 'generation_notconfigured_390x844',
      view: view,
    );
  });

  // --- G6: настройки / статистика / архив / форма карточки --------------
  for (final AuditView view in <AuditView>[
    const AuditView(Size(320, 720), scale: 1.5),
    const AuditView(Size(390, 844)),
    const AuditView(Size(800, 600)),
    const AuditView(Size(1280, 800)),
  ]) {
    testWidgets('settings ${view.tag}', (WidgetTester tester) async {
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: decksOverrides(
            deckRepository: FakeDeckRepository(summaries: oneSummary()),
            cardRepository: FakeCardRepository(),
          ),
          initialLocation: '/settings',
        ),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'G_shell',
        id: 'settings_${view.tag}',
        view: view,
      );
    });

    testWidgets('statistics ${view.tag}', (WidgetTester tester) async {
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: decksOverrides(
            deckRepository: FakeDeckRepository(summaries: oneSummary()),
            cardRepository: FakeCardRepository(),
            statisticsRepository: FakeStatisticsRepository(
              snapshot: _statisticsSnapshot(),
            ),
          ),
          initialLocation: '/statistics',
        ),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'G_shell',
        id: 'statistics_${view.tag}',
        view: view,
      );
    });

    testWidgets('card form ${view.tag}', (WidgetTester tester) async {
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: decksOverrides(
            deckRepository: FakeDeckRepository(summaries: oneSummary()),
            cardRepository: FakeCardRepository(),
          ),
          initialLocation: '/decks/deck-1/cards/new',
        ),
      );
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_deck',
        id: 'cardform_${view.tag}',
        view: view,
      );
    });

    testWidgets('archive actions ${view.tag}', (WidgetTester tester) async {
      await pump(
        tester,
        view,
        appWithAppRouter(
          overrides: decksOverrides(
            deckRepository: FakeDeckRepository(
              summaries: <DeckSummary>[
                makeSummary(
                  id: 'a1',
                  name: 'Курс физиологии (архив)',
                  totalCards: 72,
                  inProgressCards: 72,
                  dueCards: 4,
                  archivedAt: DateTime.utc(2026, 11, 30),
                ),
              ],
            ),
            cardRepository: FakeCardRepository(),
          ),
          initialLocation: '/archive',
        ),
      );
      final Finder restore = find.byKey(
        const ValueKey<String>('archive-deck-restore'),
      );
      if (restore.evaluate().isNotEmpty) {
        await tester.tap(restore.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      await shoot(
        tester,
        recorder: recorder,
        area: 'A_home',
        id: 'archive_actions_${view.tag}',
        view: view,
      );
    });
  }
}
