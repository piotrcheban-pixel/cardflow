// CF-39: реальные Flutter-рендеры «Почему?» (только аудит, вне CI).
//
//   fvm flutter test tool/cf39/shots_test.dart --no-pub `
//       --update-goldens --tags golden
//
// PNG: `Redesign/audit/final/cf39/renders/<label>.png`.
// Код `lib/`, `test/` и `pubspec.yaml` не меняет.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/test_fonts.dart';

const String _goldenRoot = '../../Redesign/audit/final/cf39/renders';

/// Иконки Material: без них в golden-рендере вместо иконок квадраты.
Future<void> _loadMaterialIcons() async {
  final List<String> candidates = <String>[
    '${Platform.environment['FLUTTER_ROOT'] ?? ''}'
        '/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
        'materialicons-regular.otf',
  ];
  for (final String path in candidates) {
    final File file = File(path);
    if (!file.existsSync()) continue;
    final Uint8List bytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader('MaterialIcons')
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
    return;
  }
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await _loadMaterialIcons();
  });

  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-cf39-shots',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 100,
      estimatedTokens: 100,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  List<Override> overrides() {
    return <Override>[
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    ];
  }

  GeneratedCard card({
    required String front,
    String back = 'Ответ из материала.',
    String? excerpt,
    String? anchor,
    String? section,
  }) {
    return GeneratedCard(
      front: front,
      back: back,
      cardType: CardType.basic,
      sourceExcerpt: excerpt,
      sourceAnchorText: anchor,
      sourceAnchorSection: section,
    );
  }

  Future<void> pumpPreview(
    WidgetTester tester, {
    required List<GeneratedCard> cards,
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: GenerationPreviewScreen(
          request: request(),
          result: resultWith(cards),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    while (tester.takeException() != null) {}
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_goldenRoot/$name.png'),
    );
  }

  Future<void> openWhy(WidgetTester tester, int index) async {
    await tester.tap(
      find.byKey(ValueKey<String>('generation-preview-why-$index')),
    );
    await tester.pumpAndSettle();
  }

  const String firstFragment =
      'Трёхфазная цепь — совокупность трёх однофазных цепей, в которых '
      'действуют три синусоидальные ЭДС одинаковой частоты и амплитуды.';
  const String secondFragment =
      'Линейное напряжение — напряжение между двумя линейными проводами '
      'трёхфазной сети; оно больше фазного в корень из трёх раз.';
  final String longFragment = <String>[
    'Длинный фрагмент источника целиком:',
    for (var index = 0; index < 9; index++)
      'положение ${index + 1} объясняет материал и не обрезается в листе;',
  ].join(' ');

  testWidgets('CF-39: действие «Почему?» у карточки с якорем', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[
        card(
          front: 'Что такое трёхфазная цепь?',
          excerpt: firstFragment,
          anchor: firstFragment,
          section: 'Лабораторная работа № 5',
        ),
      ],
    );
    await shoot(tester, 'why_button_390x844');
  });

  testWidgets('CF-39: лист «Почему?» показывает фрагмент и раздел', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[
        card(
          front: 'Что такое трёхфазная цепь?',
          excerpt: firstFragment,
          anchor: firstFragment,
          section: 'Лабораторная работа № 5',
        ),
      ],
    );
    await openWhy(tester, 0);
    await shoot(tester, 'why_sheet_390x844');
  });

  testWidgets('CF-39: длинный фрагмент в листе (320×720 @150 %)', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      size: const Size(320, 720),
      scale: 1.5,
      cards: <GeneratedCard>[
        card(
          front: 'Что объясняет длинный фрагмент?',
          excerpt: longFragment,
          anchor: longFragment,
          section: 'Глава 2 · Теория',
        ),
      ],
    );
    await openWhy(tester, 0);
    await shoot(tester, 'why_sheet_long_320x720_150');
    // Прокрутка листа: длинный фрагмент читается до конца, а не обрезается.
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'why_sheet_long_scrolled_320x720_150');
  });

  testWidgets('CF-39: две карточки одного документа — разные якоря', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      size: const Size(1200, 800),
      cards: <GeneratedCard>[
        card(
          front: 'Что такое трёхфазная цепь?',
          excerpt: firstFragment,
          anchor: firstFragment,
          section: 'Глава 1',
        ),
        card(
          front: 'Что такое линейное напряжение?',
          excerpt: secondFragment,
          anchor: secondFragment,
          section: 'Глава 2',
        ),
      ],
    );
    await shoot(tester, 'why_two_cards_1200x800');
  });

  testWidgets('CF-39: у карточки без источника действия нет', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[card(front: 'Вопрос без источника?')],
    );
    await shoot(tester, 'why_absent_no_source_390x844');
  });
}
