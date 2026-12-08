// REDESIGN-16 WAVE 2: реальные Flutter-рендеры «после» для CF-04…CF-21.
//
//   $env:WAVE2_OUT='after'; fvm flutter test tool/audit16/shots_wave2_test.dart \
//       --no-pub --update-goldens --tags golden
//
// PNG: Redesign/audit/fixes/wave2/<CF>/after/*.png. Только аудит.
@Tags(<String>['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/document_gateway.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';

import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/review/feed_card_view.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/statistics/statistics_screen.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/settings_fakes.dart';
import '../audit14/support.dart';

const String _root = '../../Redesign/audit/fixes/wave2';

String get _phase {
  final String? value = Platform.environment['WAVE2_OUT'];
  return value == null || value.isEmpty ? 'after' : value;
}

Future<void> _shoot(WidgetTester tester, String cf, String name) async {
  Object? error = tester.takeException();
  while (error != null) {
    debugPrint('SHOOT EXCEPTION [$cf/$name]: $error');
    error = tester.takeException();
  }
  final Directory dir = Directory('$_root/$cf/$_phase');
  dir.createSync(recursive: true);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$cf/$_phase/$name.png'),
  );
}

Future<T> inlineIsolate<T>(Future<T> Function() task) => task();

void main() {
  setUpAll(() async {
    await loadAuditFonts();
  });

  List<Override> deckOverrides({
    List<DeckSummary>? summaries,
    Map<String, String> keys = const <String, String>{'deepseek': 'sk-audit'},
    ProviderAccounts? accounts,
    FakeDocumentGateway? gateway,
  }) {
    return <Override>[
      ...decksOverrides(
        deckRepository: FakeDeckRepository(
          summaries: summaries ?? auditSummaries(),
        ),
        cardRepository: FakeCardRepository(cards: auditCards()),
        providerAccountsStore: FakeProviderAccountsStore(
          accounts ??
              ProviderAccounts.empty.withAccount(
                testProviderAccount(modelId: 'deepseek-chat'),
              ),
        ),
        apiKeyStore: FakeApiKeyStore(keys),
        appSettingsStore: FakeAppSettingsStore(settings: generationSettings()),
      ),
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
      documentGatewayProvider.overrideWithValue(
        gateway ?? FakeDocumentGateway(),
      ),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: inlineIsolate),
      ),
      effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
    ];
  }

  // --- CF-04: неизвестный маршрут -----------------------------------------

  testWidgets('CF-04: 404, 390×844', (WidgetTester tester) async {
    setView(tester, logicalSize: const Size(390, 844));
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: deckOverrides(),
        initialLocation: '/unknown-route-audit',
      ),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-04', 'unknown_route_390x844');
  });

  testWidgets('CF-04: 404, 360×800, 150 %', (WidgetTester tester) async {
    setView(tester, logicalSize: const Size(360, 800), textScale: 1.5);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: deckOverrides(),
        initialLocation: '/decks/deck-1/unknown-route',
      ),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-04', 'unknown_route_360x800_text150');
  });

  // --- CF-05: навигация настроек ------------------------------------------

  Future<void> pumpSettings(
    WidgetTester tester,
    Size size,
    double textScale,
  ) async {
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: deckOverrides(),
        initialLocation: '/settings',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('CF-05: настройки 390/100 и 360/150 + меню', (
    WidgetTester tester,
  ) async {
    await pumpSettings(tester, const Size(390, 844), 1);
    await _shoot(tester, 'CF-05', 'settings_390x844_text100');
    await tester.tap(find.byKey(const ValueKey<String>('settings-nav-menu')));
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-05', 'settings_390x844_text100_menu');

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpSettings(tester, const Size(360, 800), 1.5);
    await _shoot(tester, 'CF-05', 'settings_360x800_text150');
    await tester.tap(find.byKey(const ValueKey<String>('settings-nav-menu')));
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-05', 'settings_360x800_text150_menu');
  });

  // --- CF-06: блок прогресса на экране колоды -----------------------------

  Future<void> pumpDeck(
    WidgetTester tester,
    Size size,
    double textScale,
  ) async {
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: deckOverrides(),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('CF-06: прогресс 390/150 и 360/150', (WidgetTester tester) async {
    await pumpDeck(tester, const Size(390, 844), 1.5);
    await _shoot(tester, 'CF-06', 'deck_390x844_text150');

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpDeck(tester, const Size(360, 800), 1.5);
    await _shoot(tester, 'CF-06', 'deck_360x800_text150');
  });

  // --- CF-08: заголовок генерации с прикреплённым файлом ------------------

  Future<void> pumpGeneration(
    WidgetTester tester,
    Size size,
    double textScale,
  ) async {
    final FakeDocumentGateway gateway = FakeDocumentGateway();
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithHome(
        overrides: deckOverrides(gateway: gateway),
        home: const GenerationScreen(),
      ),
    );
    await tester.pumpAndSettle();
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 30,
      ),
    ];
    gateway.bytesByPath['/tmp/лекция.txt'] = Uint8List.fromList(
      utf8.encode('Материал лекции по биологии клетки.'),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('CF-08: генерация с файлом, 390/100 и 360/150', (
    WidgetTester tester,
  ) async {
    await pumpGeneration(tester, const Size(390, 844), 1);
    await _shoot(tester, 'CF-08', 'generation_390x844_document');

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpGeneration(tester, const Size(360, 800), 1.5);
    await _shoot(tester, 'CF-08', 'generation_360x800_text150_document');
  });

  // --- CF-09 / CF-10: предпросмотр карточек -------------------------------

  final Uint8List portrait = File(
    'journal/iteration-7.14/images/biology/02.png',
  ).readAsBytesSync();

  GenerationRunResult previewResult(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 2140,
      estimatedTokens: 1800,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  GenerationRunRequest previewRequest() => GenerationRunRequest(
    documents: const <ParsedDocument>[],
    account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
    deckName: 'Новая колода',
  );

  Future<void> pumpPreview(
    WidgetTester tester,
    Size size,
    double textScale,
    List<GeneratedCard> cards,
  ) async {
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithHome(
        overrides: deckOverrides(),
        home: GenerationPreviewScreen(
          request: previewRequest(),
          result: previewResult(cards),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollPreview(WidgetTester tester, Finder finder) async {
    final Finder list = find.byKey(
      const ValueKey<String>('generation-preview-list'),
    );
    for (int attempt = 0; attempt < 14; attempt++) {
      if (finder.evaluate().isNotEmpty) {
        final Rect rect = tester.getRect(finder);
        if (rect.top >= 56 && rect.bottom <= 800) break;
      }
      await tester.drag(list, const Offset(0, -220));
      await tester.pumpAndSettle();
    }
  }

  List<GeneratedCard> previewCards() => <GeneratedCard>[
    makeGeneratedCard(
      front: 'Что такое фотосинтез?',
      back: 'Процесс синтеза органических веществ из неорганических на свету.',
    ),
    makeGeneratedCard(
      front: 'Где происходит световая фаза фотосинтеза?',
      back: 'В тилакоидах хлоропластов.',
    ),
  ];

  testWidgets('CF-09/CF-10: предпросмотр 390/100', (WidgetTester tester) async {
    await pumpPreview(tester, const Size(390, 844), 1, previewCards());
    await _shoot(tester, 'CF-10', 'preview_390x844_text100_header');
    await scrollPreview(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-card-0')),
    );
    await _shoot(tester, 'CF-09', 'preview_390x844_text100_type');
  });

  testWidgets('CF-10: изображение и баннер, 360/150', (
    WidgetTester tester,
  ) async {
    final GeneratedCard withImage = makeGeneratedCard(
      front: 'Что обозначено цифрой 10 на схеме?',
      back: 'Ядро клетки.',
      questionImages: <GeneratedCardImage>[
        makeCardImage(mediaType: AttachmentMediaType.png, bytes: portrait),
      ],
    );
    await pumpPreview(tester, const Size(360, 800), 1.5, <GeneratedCard>[
      withImage,
    ]);
    await scrollPreview(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
    );
    await _shoot(tester, 'CF-10', 'preview_360x800_text150_image');

    await scrollPreview(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-auto-images')),
    );
    await _shoot(tester, 'CF-10', 'preview_360x800_text150_auto_images');
  });

  // --- CF-11 / CF-12: статистика ------------------------------------------

  StatisticsSnapshot statisticsSnapshot() {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final List<ReviewSample> reviews = <ReviewSample>[
      for (int index = 0; index < 120; index++)
        ReviewSample(
          cardId: 'card-$index',
          rating: index % 7 == 0 ? 1 : 3,
          reviewedAt: today.subtract(Duration(days: index * 3)),
          scheduledDays: 10,
        ),
      for (int index = 0; index < 5; index++)
        ReviewSample(
          cardId: 'card-streak-$index',
          rating: 3,
          reviewedAt: today.subtract(Duration(days: index)),
          scheduledDays: 10,
        ),
    ];
    return StatisticsCalculator.build(
      reviews: reviews,
      tagsByCard: <String, List<String>>{
        for (int index = 0; index < 120; index++)
          'card-$index': <String>[index.isEven ? 'биология' : 'химия'],
      },
      dueDates: <DateTime>[
        today.add(const Duration(days: 1)),
        today.add(const Duration(days: 3)),
      ],
      now: today.add(const Duration(hours: 12)),
    );
  }

  Future<void> pumpStatistics(
    WidgetTester tester,
    Size size,
    double textScale,
  ) async {
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithHome(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          statisticsRepository: FakeStatisticsRepository(
            snapshot: statisticsSnapshot(),
          ),
        ),
        home: const StatisticsScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('CF-11: KPI 390/150 и 360/150', (WidgetTester tester) async {
    await pumpStatistics(tester, const Size(390, 844), 1.5);
    await _shoot(tester, 'CF-11', 'statistics_390x844_text150');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpStatistics(tester, const Size(360, 800), 1.5);
    await _shoot(tester, 'CF-11', 'statistics_360x800_text150');
  });

  testWidgets('CF-12: heatmap 390/100', (WidgetTester tester) async {
    await pumpStatistics(tester, const Size(390, 844), 1);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey<String>('statistics-heatmap')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-12', 'statistics_heatmap_390x844');
  });

  // --- CF-13: архив -------------------------------------------------------

  Future<void> pumpArchive(
    WidgetTester tester,
    Size size,
    double textScale,
  ) async {
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: <Override>[
          ...decksOverrides(
            deckRepository: FakeDeckRepository(
              summaries: auditArchivedSummaries(),
            ),
          ),
        ],
        initialLocation: '/archive',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('CF-13: архив 390/100 и 150', (WidgetTester tester) async {
    await pumpArchive(tester, const Size(390, 844), 1);
    await _shoot(tester, 'CF-13', 'archive_390x844_text100');
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpArchive(tester, const Size(390, 844), 1.5);
    await _shoot(tester, 'CF-13', 'archive_390x844_text150');
  });

  // --- CF-14: Feed «Читать целиком» ---------------------------------------

  Widget feedHost(domain.Card card, {required String text}) {
    return appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 390,
            height: 780,
            child: FeedCardView(
              front: card.front,
              back: text,
              card: card,
              mediaBytes: const <String, Uint8List>{},
              mediaMetadata: const <String, MediaMetadata>{},
              revealed: true,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('CF-14: короткий и длинный ответ без переполнения', (
    WidgetTester tester,
  ) async {
    setView(tester, logicalSize: const Size(390, 844));
    final domain.Card fits = auditCardWith(
      id: '1',
      front: 'Что такое трёхфазная цепь?',
      back:
          'Трёхфазная цепь — это совокупность трёх однофазных '
          'электрических цепей, в которых действуют три синусоидальные ЭДС '
          'одинаковой частоты и амплитуды, сдвинутые по фазе на 120 '
          'градусов. Такая система создаёт вращающееся магнитное поле.',
    );
    await tester.pumpWidget(feedHost(fits, text: fits.back));
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-14', 'feed_answer_fits_390x844');

    await tester.pumpWidget(const SizedBox.shrink());
    final String longText = List<String>.filled(
      30,
      'Очень длинный ответ, который не помещается на экран карточки.',
    ).join(' ');
    final domain.Card overflow = auditCardWith(
      id: '2',
      front: 'Длинный ответ',
      back: longText,
    );
    await tester.pumpWidget(feedHost(overflow, text: longText));
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-14', 'feed_answer_overflow_390x844');
  });

  // --- CF-15: лист режимов ------------------------------------------------

  testWidgets('CF-15: лист режимов 390/100', (WidgetTester tester) async {
    await pumpDeck(tester, const Size(390, 844), 1);
    await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-15', 'deck_modes_390x844');
  });

  // --- CF-18: итоги Study, CTA закреплено ---------------------------------

  testWidgets('CF-18: итоги 800×600 и 360/150', (WidgetTester tester) async {
    final List<domain.Card> mistakes = <domain.Card>[
      for (int index = 1; index <= 20; index++)
        auditCardWith(
          id: '$index',
          front: 'Понятие $index',
          back: 'Определение $index',
        ),
    ];
    setView(tester, logicalSize: const Size(800, 600));
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: StudyResultsView(
            accuracy: 25,
            correct: 2,
            total: 8,
            mistakes: mistakes,
            onRepeatMistakes: () {},
            onDone: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-18', 'study_results_800x600');

    await tester.pumpWidget(const SizedBox.shrink());
    setView(tester, logicalSize: const Size(360, 800), textScale: 1.5);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: StudyResultsView(
            accuracy: 25,
            correct: 2,
            total: 8,
            mistakes: mistakes,
            onRepeatMistakes: () {},
            onDone: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-18', 'study_results_360x800_text150');
  });

  // --- CF-21: генерация у закреплённой панели -----------------------------

  testWidgets('CF-21: генерация прокручена к параметрам, 390/800', (
    WidgetTester tester,
  ) async {
    await pumpGeneration(tester, const Size(390, 800), 1);
    for (int attempt = 0; attempt < 4; attempt++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
    }
    await _shoot(tester, 'CF-21', 'generation_390x800_bottom');
  });
}
