// Визуальная проверка исправлений (ADR-097): Лента — длинный/короткий вопрос,
// изображение, LaTeX; предпросмотр генерации — изображения и формулы.
// Только аудит, не входит в CI.
//
//   fvm flutter test tool/probe_phase0/visual_fix_test.dart --no-pub \
//       --update-goldens
library;

import 'dart:convert';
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
import 'package:tezo/ui/generation/preview_image_bytes.dart';
import 'package:tezo/ui/review/feed/feed_card_view.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../audit14/support.dart';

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
  for (var y = 250; y < 550; y++) {
    for (var x = 300; x < 900; x++) {
      image.setPixelRgb(x, y, 245, 225, 40);
    }
  }
  return img.encodeJpg(image, quality: 88);
}

final Uint8List _png1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
  '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);

const String _lorem =
    'Объясните, почему при последовательном соединении проводников сила тока '
    'одинакова на всех участках цепи и как это следует из закона сохранения '
    'заряда и установившегося движения носителей заряда. ';

String _longText(int repeats) => List<String>.filled(repeats, _lorem).join();

domain.Card _card(
  String front,
  String back, {
  List<String> mediaIds = const <String>[],
}) {
  return domain.Card(
    id: 'card-1',
    deckId: 'deck-1',
    front: front,
    back: back,
    cardType: domain.CardType.basic,
    state: domain.CardState.newCard,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    questionMediaIds: mediaIds,
  );
}

void main() {
  setUpAll(() async {
    await loadAuditFonts();
  });

  Future<void> pumpFeed(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
    required String front,
    String back = 'Ответ',
    bool withMedia = false,
    bool revealed = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final Uint8List jpeg = _photoJpeg();
    final domain.Card card = _card(
      front,
      back,
      mediaIds: withMedia ? const <String>['m1'] : const <String>[],
    );
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Builder(
          builder: (BuildContext context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: FeedCardView(
                  front: front,
                  back: back,
                  card: card,
                  mediaBytes: withMedia
                      ? <String, Uint8List>{'m1': jpeg}
                      : const <String, Uint8List>{},
                  revealed: revealed,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Декодирование `Image.memory` — настоящая асинхронная работа: без
    // `runAsync` кадр не приходит и на снимке остаётся скелетон.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  for (final double width in <double>[320, 360, 390, 430]) {
    testWidgets('лента: длинный вопрос ${width.toInt()}', (
      WidgetTester tester,
    ) async {
      await pumpFeed(tester, size: Size(width, 844), front: _longText(10));
      await shot(tester, 'feed_long_${width.toInt()}');
    });
  }

  testWidgets('лента: длинный вопрос 390 при 150 %', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      size: const Size(390, 844),
      textScale: 1.5,
      front: _longText(10),
    );
    await shot(tester, 'feed_long_390_150');
  });

  testWidgets('лента: длинный вопрос 390 при 200 %', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      size: const Size(390, 844),
      textScale: 2,
      front: _longText(10),
    );
    await shot(tester, 'feed_long_390_200');
  });

  testWidgets('лента: короткий вопрос 390', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      size: const Size(390, 844),
      front: 'Что такое электрический ток?',
      back: 'Направленное движение заряженных частиц.',
    );
    await shot(tester, 'feed_short_390');
  });

  testWidgets('лента: длинный вопрос с формулами 390', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      size: const Size(390, 844),
      front:
          r'Найдите силу тока: $I = U/R$ при $U = 6$ В и $R = 3$ Ом. '
          r'Объясните, как изменится результат, если сопротивление '
          r'увеличится вдвое, и почему $\frac{U}{R}$ не зависит от времени. '
          r'Дополните ответ: $P = I^2 R$, где $P$ — мощность.',
    );
    await shot(tester, 'feed_long_latex_390');
  });

  testWidgets('лента: длинный вопрос с изображением 390', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      size: const Size(390, 844),
      front: _longText(4),
      withMedia: true,
    );
    await shot(tester, 'feed_long_media_390');
  });

  testWidgets('лента: планшет 768 × 1024', (WidgetTester tester) async {
    await pumpFeed(tester, size: const Size(768, 1024), front: _longText(6));
    await shot(tester, 'feed_long_tablet');
  });

  testWidgets('лента: desktop 1280 × 800', (WidgetTester tester) async {
    await pumpFeed(tester, size: const Size(1280, 800), front: _longText(6));
    await shot(tester, 'feed_long_desktop');
  });

  // --- Предпросмотр генерации ------------------------------------------------

  Future<void> pumpPreview(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GeneratedCard withImage = GeneratedCard(
      front: 'Что изображено на фотографии?',
      back: 'Тестовая градиентная иллюстрация.',
      cardType: domain.CardType.basic,
      questionImages: <GeneratedCardImage>[
        GeneratedCardImage(
          bytes: _photoJpeg(),
          mediaType: AttachmentMediaType.jpeg,
          query: 'test photo',
          provider: 'wikimedia',
          sourceUrl: 'https://example.org/a.jpg',
        ),
      ],
    );
    final GeneratedCard imageFromPath = GeneratedCard(
      front: 'Картинка из staging-файла',
      back: 'Черновик хранит путь, а не байты.',
      cardType: domain.CardType.basic,
      questionImages: <GeneratedCardImage>[
        GeneratedCardImage(
          bytes: Uint8List(0),
          mediaType: AttachmentMediaType.png,
          query: 'staged photo',
          localPath: 'image-staging/run/photo.png',
        ),
      ],
    );
    final GeneratedCard math = GeneratedCard(
      front:
          r'Найдите значение: $E=mc^2$, $\frac{a}{b}$ и '
          r'$$\int_0^1 x^2\,dx = \frac{1}{3}$$',
      back:
          r'Ответ: $\text{площадь} = \pi r^2$, '
          r'$U_{\text{ф}} = \sqrt{3} U_{\text{л}}$ и $\text{Да}$',
      cardType: domain.CardType.basic,
    );
    final GeneratedCard broken = GeneratedCard(
      front: r'Сломанная формула: $\frac{a}{$',
      back: 'Без формулы',
      cardType: domain.CardType.basic,
    );
    final FakeGenerationRunner runner = FakeGenerationRunner();
    final FakeGenerationCardStore store = FakeGenerationCardStore();
    final Map<String, Uint8List> files = <String, Uint8List>{
      'image-staging/run/photo.png': _png1x1,
    };
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[
          generationRunnerProvider.overrideWithValue(runner),
          generationCardStoreProvider.overrideWithValue(store),
          deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
          previewImageBytesProvider.overrideWithValue(
            PreviewImageBytes((String path) async => files[path]),
          ),
        ],
        home: GenerationPreviewScreen(
          request: GenerationRunRequest(
            documents: const <ParsedDocument>[],
            account: testProviderAccount(),
            deckName: 'Визуальная проверка',
          ),
          result: GenerationRunResult(
            jobId: 'job-visual',
            status: GenerationJobStatus.done,
            cards: <GeneratedCard>[withImage, imageFromPath, math, broken],
            failures: const <GenerationChunkFailure>[],
            tokensUsed: 1200,
            estimatedTokens: 1000,
            duplicatesRemoved: 0,
            chunkCount: 1,
            cancelled: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  for (final (double width, double height, String name)
      in <(double, double, String)>[
        (390, 3000, 'preview_390'),
        (320, 1500, 'preview_320'),
        (1280, 1000, 'preview_desktop'),
      ]) {
    testWidgets('предпросмотр генерации $name', (WidgetTester tester) async {
      await pumpPreview(tester, Size(width, height));
      await shot(tester, name);
    });
  }
}
