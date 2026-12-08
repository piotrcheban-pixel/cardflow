// REDESIGN-17 WAVE 3 · CF-19 (рейка) и CF-20 (предпросмотр): реальные
// Flutter-рендеры «до/после» для визуальной приёмки.
//
//   $env:WAVE3_OUT='screenshots'; fvm flutter test \
//       tool/audit17/shots_cf19_cf20_test.dart --no-pub --update-goldens \
//       --tags golden
//
// PNG: `Redesign/audit/fixes/wave3/<WAVE3_OUT>/cf19/...` и `.../cf20/...`.
// Только аудит: не входит в CI, не меняет `lib/`, `test/` и `pubspec.yaml`.
@Tags(<String>['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/settings_fakes.dart';
import '../audit14/support.dart';

const String _root = '../../Redesign/audit/fixes/wave3';

late Uint8List _png;

/// Размер и системный масштаб одного рендера.
class _Case {
  const _Case(this.label, this.size, this.scale);

  final String label;
  final Size size;
  final double scale;
}

/// Ширина оболочки: рейка (640–1023) и боковая панель (1024+).
const List<_Case> _shellCases = <_Case>[
  _Case('640x600_100', Size(640, 600), 1),
  _Case('800x600_100', Size(800, 600), 1),
  _Case('1000x700_100', Size(1000, 700), 1),
  _Case('1024x768_100', Size(1024, 768), 1),
  _Case('1280x800_100', Size(1280, 800), 1),
];

/// Масштабы рейки: подписи обязаны читаться на 130/150 %.
const List<_Case> _railScaleCases = <_Case>[
  _Case('800x600_100', Size(800, 600), 1),
  _Case('800x600_130', Size(800, 600), 1.3),
  _Case('800x600_150', Size(800, 600), 1.5),
  _Case('640x600_100', Size(640, 600), 1),
  _Case('1000x700_100', Size(1000, 700), 1),
  _Case('640x600_150', Size(640, 600), 1.5),
];

/// Предпросмотр: телефон, узкий телефон на 150 % и планшет.
const List<_Case> _previewCases = <_Case>[
  _Case('390x844_100', Size(390, 844), 1),
  _Case('360x800_100', Size(360, 800), 1),
  _Case('360x800_150', Size(360, 800), 1.5),
  _Case('800x600_100', Size(800, 600), 1),
];

String get _outDir {
  final String? value = Platform.environment['WAVE3_OUT'];
  return value == null || value.isEmpty ? 'screenshots' : value;
}

Future<void> _shoot(
  WidgetTester tester,
  String mode,
  String name,
  _Case item,
) async {
  Object? error = tester.takeException();
  while (error != null) {
    debugPrint('SHOOT EXCEPTION [$mode/$name/${item.label}]: $error');
    error = tester.takeException();
  }
  final Directory dir = Directory('$_root/$_outDir/$mode');
  dir.createSync(recursive: true);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$_outDir/$mode/$name/${item.label}.png'),
  );
}

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

// --- CF-19: оболочка -------------------------------------------------------

List<Override> _shellOverrides() => <Override>[
  ...decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'История России',
          totalCards: 120,
          inProgressCards: 80,
          dueCards: 25,
          newCards: 40,
        ),
        makeSummary(
          id: 'deck-2',
          name: 'Биология клетки',
          totalCards: 48,
          inProgressCards: 36,
          dueCards: 9,
          newCards: 12,
        ),
        makeSummary(
          id: 'deck-3',
          name: 'Электротехника',
          totalCards: 32,
          inProgressCards: 20,
          dueCards: 4,
          newCards: 8,
        ),
      ],
    ),
    statisticsRepository: FakeStatisticsRepository(),
  ),
];

Widget _shellApp() => appWithAppRouter(overrides: _shellOverrides());

// --- CF-20: предпросмотр ---------------------------------------------------

ParsedDocument _document() {
  const String text =
      'Трёхфазная цепь — совокупность трёх однофазных электрических цепей, '
      'в которых действуют три синусоидальные ЭДС одинаковой частоты и '
      'амплитуды, сдвинутые по фазе друг относительно друга на 120 градусов.';
  return ParsedDocument(
    format: DocumentFormat.txt,
    fileName: 'Лекция.txt',
    text: text,
    sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
  );
}

GenerationRunRequest _request({bool withMaterials = false}) {
  return GenerationRunRequest(
    documents: withMaterials
        ? <ParsedDocument>[_document()]
        : const <ParsedDocument>[],
    account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
    deckName: 'Новая колода',
  );
}

GenerationRunResult _result(List<GeneratedCard> cards) {
  return GenerationRunResult(
    jobId: 'job-1',
    status: GenerationJobStatus.done,
    cards: cards,
    failures: const <GenerationChunkFailure>[],
    tokensUsed: 1200,
    estimatedTokens: 1100,
    duplicatesRemoved: 0,
    chunkCount: 1,
    cancelled: false,
  );
}

GeneratedCard _promptOnlyCard({String front = 'Что такое трёхфазная цепь?'}) {
  return GeneratedCard(
    front: front,
    back: 'Совокупность трёх однофазных цепей с ЭДС, сдвинутыми на 120°.',
    cardType: CardType.basic,
  );
}

GeneratedCard _sourcedCard() {
  return GeneratedCard(
    front: 'Что называется линейным напряжением?',
    back: 'Напряжение между двумя линейными проводами трёхфазной цепи.',
    cardType: CardType.basic,
    quoteRef: 'Трёхфазная цепь — совокупность трёх однофазных цепей',
    sourceFile: 'Лекция.txt',
    sourceExcerpt: 'Трёхфазная цепь — совокупность трёх однофазных цепей',
    sourceAnchorText: 'Трёхфазная цепь — совокупность трёх однофазных цепей',
  );
}

GeneratedCard _imageCard() {
  return GeneratedCard(
    front: 'Как выглядит трёхфазный генератор?',
    back: 'Ротор и статор с тремя обмотками, сдвинутыми на 120°.',
    cardType: CardType.basic,
    questionImages: <GeneratedCardImage>[
      makeCardImage(mediaType: AttachmentMediaType.png, bytes: _png),
    ],
  );
}

Widget _previewApp({
  required List<GeneratedCard> cards,
  bool withMaterials = false,
}) {
  return appWithHome(
    overrides: <Override>[
      ...decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: FakeCardRepository(),
        providerAccountsStore: FakeProviderAccountsStore(
          ProviderAccounts.empty.withAccount(testProviderAccount()),
        ),
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
      ),
      documentGatewayProvider.overrideWithValue(FakeDocumentGateway()),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: _inlineIsolate),
      ),
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    ],
    home: GenerationPreviewScreen(
      request: _request(withMaterials: withMaterials),
      result: _result(cards),
    ),
  );
}

Future<void> _runPreview(
  WidgetTester tester,
  String name,
  List<GeneratedCard> cards, {
  bool withMaterials = false,
}) async {
  for (final _Case item in _previewCases) {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await tester.pumpWidget(
      _previewApp(cards: cards, withMaterials: withMaterials),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'cf20', name, item);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(() async {
    await loadAuditFonts();
    _png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
  });

  testWidgets('CF-19 shell collapsed', (WidgetTester tester) async {
    for (final _Case item in _shellCases) {
      setView(tester, logicalSize: item.size, textScale: item.scale);
      await tester.pumpWidget(_shellApp());
      await tester.pumpAndSettle();
      await _shoot(tester, 'cf19', 'rail_collapsed', item);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('CF-19 shell expanded', (WidgetTester tester) async {
    final Finder toggle = find.byKey(
      const ValueKey<String>('shell-rail-toggle'),
    );
    for (final _Case item in _railScaleCases) {
      setView(tester, logicalSize: item.size, textScale: item.scale);
      await tester.pumpWidget(_shellApp());
      await tester.pumpAndSettle();
      if (toggle.evaluate().isEmpty) {
        // «До» реализации кнопки раскрытия ещё нет — снимаем то же состояние.
        await _shoot(tester, 'cf19', 'rail_expanded', item);
        continue;
      }
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      await _shoot(tester, 'cf19', 'rail_expanded', item);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('CF-19 shell expanded on desktop widths', (
    WidgetTester tester,
  ) async {
    final Finder toggle = find.byKey(
      const ValueKey<String>('shell-rail-toggle'),
    );
    for (final _Case item in <_Case>[
      _Case('1024x768_100', Size(1024, 768), 1),
      _Case('1280x800_100', Size(1280, 800), 1),
    ]) {
      setView(tester, logicalSize: item.size, textScale: item.scale);
      await tester.pumpWidget(_shellApp());
      await tester.pumpAndSettle();
      if (toggle.evaluate().isNotEmpty) {
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      await _shoot(tester, 'cf19', 'sidebar_unchanged', item);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('CF-20 prompt only', (WidgetTester tester) async {
    await _runPreview(tester, 'prompt_only', <GeneratedCard>[
      _promptOnlyCard(),
      _promptOnlyCard(front: 'Что такое линейное напряжение?'),
      _promptOnlyCard(front: 'Что такое фазное напряжение?'),
    ]);
  });

  testWidgets('CF-20 with source', (WidgetTester tester) async {
    await _runPreview(tester, 'with_source', <GeneratedCard>[
      (_sourcedCard()),
    ], withMaterials: true);
  });

  testWidgets('CF-20 with images', (WidgetTester tester) async {
    await _runPreview(tester, 'with_images', <GeneratedCard>[(_imageCard())]);
  });

  testWidgets('CF-20 mixed', (WidgetTester tester) async {
    await _runPreview(tester, 'mixed', <GeneratedCard>[
      _promptOnlyCard(),
      _imageCard(),
      _sourcedCard(),
    ], withMaterials: true);
  });

  testWidgets('CF-20 image error', (WidgetTester tester) async {
    final GeneratedCard broken = GeneratedCard(
      front: 'Карточка с битой картинкой',
      back: 'Ответ.',
      cardType: CardType.basic,
      questionImages: <GeneratedCardImage>[
        makeCardImage(
          mediaType: AttachmentMediaType.png,
          bytes: const <int>[1, 2, 3, 4, 5],
        ),
      ],
    );
    await _runPreview(tester, 'image_error', <GeneratedCard>[broken]);
  });
}
