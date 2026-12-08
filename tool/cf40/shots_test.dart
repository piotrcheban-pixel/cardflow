// CF-40: реальные Flutter-рендеры «до/после» для адресации изображений.
//
//   $env:CF40_OUT='before'; fvm flutter test tool/cf40/shots_test.dart `
//       --no-pub --update-goldens --tags golden
//   $env:CF40_OUT='after';  fvm flutter test tool/cf40/shots_test.dart `
//       --no-pub --update-goldens --tags golden
//
// PNG: `Redesign/audit/final/cf40/<CF40_OUT>/<scenario>/<label>.png`;
// payload: `.../<scenario>/payload.txt` — какие изображения ушли в импорт по
// карточкам. Только аудит: не входит в CI, не меняет `lib/`, `test/`.
@Tags(<String>['golden'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/generation/document_gateway.dart'
    show PickedDocument;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/test_fonts.dart';

/// Корень golden-файлов (путь относительно папки теста).
const String _root = '../../Redesign/audit/final/cf40';

/// Корень для `dart:io` (CWD процесса — корень проекта).
const String _ioRoot = 'Redesign/audit/final/cf40';

String get _phase {
  final String? value = Platform.environment['CF40_OUT'];
  return value == null || value.isEmpty ? 'after' : value;
}

Future<void> _shoot(WidgetTester tester, String scenario, String label) async {
  while (tester.takeException() != null) {}
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$_phase/$scenario/$label.png'),
  );
}

void _dumpCards(String scenario, List<GeneratedCard> cards) {
  final StringBuffer buffer = StringBuffer();
  buffer.writeln('phase: $_phase');
  buffer.writeln('cards: ${cards.length}');
  for (var index = 0; index < cards.length; index++) {
    final GeneratedCard card = cards[index];
    String images(List<GeneratedCardImage> items) {
      if (items.isEmpty) return '[]';
      return '[${items.map((GeneratedCardImage image) => '${image.query} (${image.bytes.length} B)').join(', ')}]';
    }

    buffer.writeln(
      'card $index front="${card.front}" back="${card.back}" '
      'question=${images(card.questionImages)} '
      'answer=${images(card.answerImages)}',
    );
  }
  final File file = File('$_ioRoot/$_phase/$scenario/payload.txt')
    ..createSync(recursive: true);
  file.writeAsStringSync(buffer.toString());
}

void main() {
  final Uint8List pngA = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR42mO4IyeHFTEM'
    'LQkAid1GAQVcagkAAAAASUVORK5CYII=',
  );
  final Uint8List pngB = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR42mOQW2CDFTEM'
    'LQkAZLA+gYHwP7sAAAAASUVORK5CYII=',
  );
  final Uint8List pngC = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR42mPQcLuDFTEM'
    'LQkAD6hSgY6KC58AAAAASUVORK5CYII=',
  );
  final Uint8List pngNew = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR42mP4sE8EK2IY'
    'WhIALFxwgVYzXVIAAAAASUVORK5CYII=',
  );

  late FakeGenerationCardStore store;
  late FakeDocumentGateway gateway;

  setUpAll(loadTestFonts);

  setUp(() {
    store = FakeGenerationCardStore();
    gateway = FakeDocumentGateway();
  });

  GeneratedCardImage image(String query, Uint8List bytes) {
    return makeCardImage(
      query: query,
      bytes: bytes,
      mediaType: AttachmentMediaType.png,
      sourceUrl: 'https://example.test/$query.png',
    );
  }

  GeneratedCard card(
    String suffix, {
    List<GeneratedCardImage> questionImages = const <GeneratedCardImage>[],
    List<GeneratedCardImage> answerImages = const <GeneratedCardImage>[],
  }) {
    return makeGeneratedCard(
      front: 'Вопрос $suffix',
      back: 'Ответ $suffix',
      hint: 'Подсказка $suffix',
      tags: <String>['тема', suffix],
      sourceExcerpt: 'Цитата $suffix',
      questionImages: questionImages,
      answerImages: answerImages,
    );
  }

  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Колода CF-40',
    );
  }

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-cf40-shots',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 42,
      estimatedTokens: 100,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  List<Override> overrides() {
    return <Override>[
      documentGatewayProvider.overrideWithValue(gateway),
      generationCardStoreProvider.overrideWithValue(store),
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    ];
  }

  Finder listScrollable() {
    return find
        .descendant(
          of: find.byKey(const ValueKey<String>('generation-preview-list')),
          matching: find.byType(Scrollable),
        )
        .first;
  }

  /// Даёт движку декодировать `Image.memory` в реальном event loop.
  ///
  /// В fake-async зоне golden-теста кадр картинки не приходит, и на снимке
  /// остаётся skeleton вместо цвета. `cacheWidth` (`ResizeImage`) делает
  /// `precacheImage(MemoryImage)` бесполезным — ждём реального декодирования.
  Future<void> settleImages(WidgetTester tester) async {
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  Future<void> pumpPreview(
    WidgetTester tester,
    List<GeneratedCard> cards,
  ) async {
    tester.view.physicalSize = const Size(1000, 1700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
    await settleImages(tester);
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 240, scrollable: listScrollable());
    await tester.pumpAndSettle();
  }

  Future<void> scrollToTop(WidgetTester tester) async {
    final ScrollableState scrollable = tester.state<ScrollableState>(
      listScrollable(),
    );
    scrollable.position.jumpTo(0);
    await tester.pumpAndSettle();
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    // SnackBar «Картинка заменена/добавлена» не должен попадать в кадр.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  Future<List<GeneratedCard>> importAll(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    return store.importedCards.last;
  }

  List<GeneratedCard> threeCards({required bool answerSide}) {
    return <GeneratedCard>[
      card(
        'A',
        questionImages: <GeneratedCardImage>[image('IMAGE_A', pngA)],
        answerImages: answerSide
            ? <GeneratedCardImage>[image('ANSWER_A', pngA)]
            : const <GeneratedCardImage>[],
      ),
      card(
        'B',
        questionImages: <GeneratedCardImage>[image('IMAGE_B', pngB)],
        answerImages: answerSide
            ? <GeneratedCardImage>[image('ANSWER_B', pngB)]
            : const <GeneratedCardImage>[],
      ),
      card(
        'C',
        questionImages: <GeneratedCardImage>[image('IMAGE_C', pngC)],
        answerImages: answerSide
            ? <GeneratedCardImage>[image('ANSWER_C', pngC)]
            : const <GeneratedCardImage>[],
      ),
    ];
  }

  testWidgets('replace question image of card 1', (WidgetTester tester) async {
    await pumpPreview(tester, threeCards(answerSide: false));
    gateway.picked = <PickedDocument>[
      PickedDocument(
        path: 'C:/tmp/cf40/IMAGE_B_NEW.png',
        name: 'IMAGE_B_NEW.png',
        sizeBytes: pngNew.length,
      ),
    ];
    gateway.bytesByPath['C:/tmp/cf40/IMAGE_B_NEW.png'] = pngNew;

    final Finder action = find.byKey(
      const ValueKey<String>('generation-preview-replace-question-1-0'),
    );
    await scrollTo(tester, action);
    await tapAndSettle(tester, action);
    await scrollToTop(tester);
    await settleImages(tester);
    await _shoot(tester, 'replace_question_card1', 'after_action');
    _dumpCards('replace_question_card1', await importAll(tester));
  });

  testWidgets('delete question image of card 1', (WidgetTester tester) async {
    await pumpPreview(tester, threeCards(answerSide: false));
    final Finder action = find.byKey(
      const ValueKey<String>('generation-preview-remove-question-1-0'),
    );
    await scrollTo(tester, action);
    await tapAndSettle(tester, action);
    await scrollToTop(tester);
    await settleImages(tester);
    await _shoot(tester, 'delete_question_card1', 'after_action');
    _dumpCards('delete_question_card1', await importAll(tester));
  });

  testWidgets('replace answer image of card 1', (WidgetTester tester) async {
    await pumpPreview(tester, threeCards(answerSide: true));
    gateway.picked = <PickedDocument>[
      PickedDocument(
        path: 'C:/tmp/cf40/ANSWER_B_NEW.png',
        name: 'ANSWER_B_NEW.png',
        sizeBytes: pngNew.length,
      ),
    ];
    gateway.bytesByPath['C:/tmp/cf40/ANSWER_B_NEW.png'] = pngNew;

    final Finder action = find.byKey(
      const ValueKey<String>('generation-preview-replace-answer-1-0'),
    );
    await scrollTo(tester, action);
    await tapAndSettle(tester, action);
    await scrollToTop(tester);
    await settleImages(tester);
    await _shoot(tester, 'replace_answer_card1', 'after_action');
    _dumpCards('replace_answer_card1', await importAll(tester));
  });
}
