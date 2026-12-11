// PHASE 0 probe: факты о рендере изображений и LaTeX в предпросмотре
// генерации и о длинном тексте в Ленте. Только аудит, не входит в CI.
//
//   fvm flutter test tool/probe_phase0/probe_test.dart --no-pub \
//       --update-goldens
//
// Пишет PNG рядом с собой (tool/probe_phase0/goldens/).
library;

import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/review/feed/feed_card_view.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';

Uint8List _photoJpeg({int width = 1200, int height = 800}) {
  final img.Image image = img.Image(width: width, height: height);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      image.setPixelRgb(
        x,
        y,
        20 + (x * 200 ~/ width),
        60 + (y * 180 ~/ height),
        200 - (x * 150 ~/ width),
      );
    }
  }
  for (var y = 300; y < 500; y++) {
    for (var x = 400; x < 800; x++) {
      image.setPixelRgb(x, y, 250, 240, 30);
    }
  }
  return img.encodeJpg(image, quality: 88);
}

String _longQuestion() {
  const String sentence =
      'Объясните, почему при последовательном соединении проводников сила тока '
      'одинакова на всех участках цепи и как это следует из закона сохранения '
      'заряда, если рассматривать установившееся движение носителей заряда. ';
  return sentence * 8;
}

void main() {
  late FakeGenerationRunner runner;
  late FakeGenerationCardStore store;

  setUp(() {
    runner = FakeGenerationRunner();
    store = FakeGenerationCardStore();
  });

  List<Override> overrides() => <Override>[
    generationRunnerProvider.overrideWithValue(runner),
    generationCardStoreProvider.overrideWithValue(store),
    deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
  ];

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-probe',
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

  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Проба',
    );
  }

  testWidgets('PREVIEW: изображение + LaTeX', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(430, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Uint8List jpeg = _photoJpeg();
    final GeneratedCard photo = makeGeneratedCard(
      front: 'Что изображено на фотографии?',
      back: 'Градиентная тестовая картинка.',
      questionImages: <GeneratedCardImage>[
        GeneratedCardImage(
          bytes: jpeg,
          mediaType: AttachmentMediaType.jpeg,
          query: 'test',
          provider: 'probe',
          sourceUrl: 'https://example.org/test.jpg',
        ),
      ],
    );
    final GeneratedCard math = const GeneratedCard(
      front: r'Найдите значение: $E=mc^2$ и $\frac{a}{b}$',
      back: r'$$\int_0^1 x^2\,dx = \frac{1}{3}$$ и \(\alpha+\beta\)',
      cardType: domain.CardType.basic,
    );
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: GenerationPreviewScreen(
          request: request(),
          result: resultWith(<GeneratedCard>[photo, math]),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Декодирование `Image.memory` — настоящая асинхронная работа: в тестовом
    // окружении её нужно прокачать через `runAsync`, иначе кадр не приходит и
    // остаётся скелетон (это и скрывало регрессию от прежних тестов).
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/preview_probe.png'),
    );
  });

  testWidgets('FEED: длинный вопрос 390x844', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final domain.Card card = domain.Card(
      id: 'c1',
      deckId: 'd1',
      front: _longQuestion(),
      back: 'Ответ',
      cardType: domain.CardType.basic,
      state: domain.CardState.newCard,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: FeedCardView(
              front: card.front,
              back: card.back,
              card: card,
              revealed: false,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/feed_long_probe.png'),
    );
  });
}
