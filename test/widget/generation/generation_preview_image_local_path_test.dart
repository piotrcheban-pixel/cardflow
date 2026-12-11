import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/generation/preview_image_bytes.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

/// Изображения в предпросмотре генерации: байты из памяти **и** из файла.
///
/// Дефект: черновик/восстановленная карточка хранит путь
/// (`GeneratedCardImage.localPath`), а не байты, и предпросмотр показывал
/// ошибку загрузки у всех таких иллюстраций. Тесты ниже фиксируют разрешение
/// пути, loading/error/retry и независимость ошибки одной картинки.
void main() {
  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  late FakeGenerationRunner runner;
  late FakeGenerationCardStore store;

  setUp(() {
    runner = FakeGenerationRunner();
    store = FakeGenerationCardStore();
  });

  GeneratedCardImage image({
    Uint8List? bytes,
    String? localPath,
    String query = 'chloroplast diagram',
  }) {
    return GeneratedCardImage(
      bytes: bytes ?? Uint8List(0),
      mediaType: AttachmentMediaType.png,
      query: query,
      provider: 'wikimedia',
      sourceUrl: 'https://example.org/a.png',
      localPath: localPath,
    );
  }

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 10,
      estimatedTokens: 10,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  GenerationRunRequest request() => GenerationRunRequest(
    documents: const <ParsedDocument>[],
    account: testProviderAccount(),
    deckName: 'Новая колода',
  );

  Future<void> pumpPreview(
    WidgetTester tester,
    List<GeneratedCard> cards, {
    PreviewImageBytes? bytesProvider,
    Size size = const Size(900, 2000),
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[
          generationRunnerProvider.overrideWithValue(runner),
          generationCardStoreProvider.overrideWithValue(store),
          deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
          if (bytesProvider != null)
            previewImageBytesProvider.overrideWithValue(bytesProvider),
        ],
        home: GenerationPreviewScreen(
          request: request(),
          result: resultWith(cards),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // Крутящийся индикатор загрузки анимируется постоянно: `pumpAndSettle`
      // на нём не завершается, поэтому для pending-состояния — обычный `pump`.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  GeneratedCard cardWith(GeneratedCardImage image) => GeneratedCard(
    front: 'Что на схеме?',
    back: 'Хлоропласт',
    cardType: CardType.basic,
    questionImages: <GeneratedCardImage>[image],
  );

  Finder previewImage(int cardIndex, int imageIndex) => find.byKey(
    ValueKey<String>(
      'generation-preview-question-image-$cardIndex-$imageIndex',
    ),
  );

  testWidgets('байты в памяти рендерятся через общий CardImageView', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[cardWith(image(bytes: png))]);
    expect(
      find.descendant(of: previewImage(0, 0), matching: find.byType(Image)),
      findsOneWidget,
    );
    expect(find.byKey(kCardImageErrorKey), findsNothing);
  });

  testWidgets('байтов нет, путь есть — читаем файл и показываем картинку', (
    WidgetTester tester,
  ) async {
    var reads = 0;
    final PreviewImageBytes bytesProvider = PreviewImageBytes((
      String path,
    ) async {
      reads++;
      expect(path, 'image-staging/run-1/pic.png');
      return png;
    });
    await pumpPreview(tester, <GeneratedCard>[
      cardWith(image(localPath: 'image-staging/run-1/pic.png')),
    ], bytesProvider: bytesProvider);
    expect(reads, 1, reason: 'файл прочитан один раз');
    expect(
      find.descendant(of: previewImage(0, 0), matching: find.byType(Image)),
      findsOneWidget,
      reason: 'изображение из черновика обязано отображаться',
    );
    expect(find.byKey(kCardImageErrorKey), findsNothing);
  });

  testWidgets('файла нет — нейтральная ошибка и повтор перечитывает файл', (
    WidgetTester tester,
  ) async {
    var attempt = 0;
    final PreviewImageBytes bytesProvider = PreviewImageBytes((
      String path,
    ) async {
      attempt++;
      return attempt == 1 ? null : png;
    });
    await pumpPreview(tester, <GeneratedCard>[
      cardWith(image(localPath: 'image-staging/run-1/missing.png')),
    ], bytesProvider: bytesProvider);
    expect(
      find.byKey(kCardImageErrorKey),
      findsOneWidget,
      reason: 'нет файла — явное состояние ошибки, а не пустая рамка',
    );
    await tester.tap(find.byKey(kCardImageRetryKey));
    await tester.pumpAndSettle();
    expect(attempt, 2);
    expect(
      find.descendant(of: previewImage(0, 0), matching: find.byType(Image)),
      findsOneWidget,
      reason: 'повтор после появления файла показывает картинку',
    );
  });

  testWidgets('загрузка из файла показывает аккуратный loading state', (
    WidgetTester tester,
  ) async {
    final Completer<Uint8List?> pending = Completer<Uint8List?>();
    final PreviewImageBytes bytesProvider = PreviewImageBytes(
      (String path) => pending.future,
    );
    await pumpPreview(
      tester,
      <GeneratedCard>[
        cardWith(image(localPath: 'image-staging/run-1/slow.png')),
      ],
      bytesProvider: bytesProvider,
      settle: false,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-image-loading')),
      findsOneWidget,
    );
    pending.complete(png);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: previewImage(0, 0), matching: find.byType(Image)),
      findsOneWidget,
    );
  });

  testWidgets('ни байтов, ни пути — подмены нет, явная ошибка', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[cardWith(image())]);
    expect(find.byKey(kCardImageErrorKey), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('ошибка одной картинки не ломает вторую', (
    WidgetTester tester,
  ) async {
    final PreviewImageBytes bytesProvider = PreviewImageBytes((
      String path,
    ) async {
      return path.endsWith('missing.png') ? null : png;
    });
    await pumpPreview(tester, <GeneratedCard>[
      cardWith(image(localPath: 'image-staging/run-1/missing.png')),
      cardWith(image(localPath: 'image-staging/run-1/exists.png')),
    ], bytesProvider: bytesProvider);
    expect(
      find.byKey(kCardImageErrorKey),
      findsOneWidget,
      reason: 'упавшая картинка одна',
    );
    expect(
      find.descendant(of: previewImage(1, 0), matching: find.byType(Image)),
      findsOneWidget,
      reason: 'вторая карточка показывает свою картинку',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('изображение ответа тоже разрешается из файла', (
    WidgetTester tester,
  ) async {
    final PreviewImageBytes bytesProvider = PreviewImageBytes(
      (String path) async => png,
    );
    final GeneratedCard card = GeneratedCard(
      front: 'Вопрос',
      back: 'Ответ',
      cardType: CardType.basic,
      answerImages: <GeneratedCardImage>[
        image(localPath: 'image-staging/run-1/answer.png'),
      ],
    );
    await pumpPreview(tester, <GeneratedCard>[
      card,
    ], bytesProvider: bytesProvider);
    expect(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('generation-preview-answer-image-0-0'),
        ),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
  });

  test('кэш читает каждый путь один раз', () async {
    var reads = 0;
    final PreviewImageBytes bytesProvider = PreviewImageBytes((
      String path,
    ) async {
      reads++;
      return png;
    });
    final Uint8List? first = await bytesProvider.load('a.png');
    final Uint8List? second = await bytesProvider.load('a.png');
    expect(first, isNotNull);
    expect(second, same(first));
    expect(reads, 1, reason: 'повторное открытие предпросмотра не читает файл');
    bytesProvider.evict('a.png');
    await bytesProvider.load('a.png');
    expect(reads, 2, reason: 'после сброса кэша чтение повторяется');
  });
}
