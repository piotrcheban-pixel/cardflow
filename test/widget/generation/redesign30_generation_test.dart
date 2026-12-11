// REDESIGN-30 · P3-03/P3-04/P3-05: экран генерации и предпросмотр.
//
// P3-03 (AUD-18-07): H1 экрана генерации обрезался ellipsis на 320–360 px при
//   150 %. Контракт: заголовок переносится по словам и не теряет смысл.
// P3-04 (AUD-18-08): при добавлении первой картинки показывалось «Картинка
//   заменена». Контракт: сообщение соответствует фактической операции.
// P3-05 (AUD-18-10): «Без источника» вычислялась по `quoteRef`, который
//   production-нормализатор не заполняет, — пометка стояла на каждой карточке
//   материального прогона. Контракт: пометка — только у карточки без
//   проверенной по материалу цитаты (`sourceExcerpt`).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/generation/document_gateway.dart'
    show PickedDocument;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

void main() {
  setUpAll(loadTestFonts);

  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  late FakeDocumentGateway gateway;

  ParsedDocument document() {
    const String text =
        'Трёхфазная цепь — совокупность трёх однофазных электрических цепей, '
        'в которых действуют три синусоидальные ЭДС одинаковой частоты.';
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'Лекция.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
  }

  const String excerpt =
      'Трёхфазная цепь — совокупность трёх однофазных электрических цепей';

  GenerationRunRequest request({bool withMaterials = false}) {
    return GenerationRunRequest(
      documents: withMaterials
          ? <ParsedDocument>[document()]
          : const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-1',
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
    gateway = FakeDocumentGateway();
    return <Override>[
      ...decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: FakeCardRepository(),
        providerAccountsStore: FakeProviderAccountsStore(
          ProviderAccounts.empty.withAccount(testProviderAccount()),
        ),
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
      ),
      documentGatewayProvider.overrideWithValue(gateway),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: _inlineIsolate),
      ),
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    ];
  }

  Future<void> pumpPreview(
    WidgetTester tester, {
    required List<GeneratedCard> cards,
    bool withMaterials = false,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: GenerationPreviewScreen(
          request: request(withMaterials: withMaterials),
          result: resultWith(cards),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Карточка в форме production-нормализатора `CardContentValidator`:
  /// проверенная цитата в `sourceExcerpt`, `quoteRef` не заполняется (в
  /// канонической схеме v13 такого поля нет).
  GeneratedCard productionCard({
    String front = 'Что такое трёхфазная цепь?',
    String back = 'Совокупность трёх однофазных электрических цепей.',
    String? sourceExcerpt,
    String? quoteRef,
    List<GeneratedCardImage> questionImages = const <GeneratedCardImage>[],
  }) {
    return GeneratedCard(
      front: front,
      back: back,
      cardType: CardType.basic,
      sourceExcerpt: sourceExcerpt,
      sourceFile: sourceExcerpt == null ? null : 'Лекция.txt',
      quoteRef: quoteRef,
      questionImages: questionImages,
    );
  }

  Finder inCard(int index, Finder matching) => find.descendant(
    of: find.byKey(ValueKey<String>('generation-preview-card-$index')),
    matching: matching,
  );

  /// Доводит ленивый список предпросмотра до карточки [index].
  ///
  /// Карточка предпросмотра — форма с многострочными полями и блоком «Как будет
  /// в карточке»; на телефоне вторая карточка уже не попадает в первый экран,
  /// а `ListView` строит элементы лениво. Позиция ставится программно: жест по
  /// центру вьюпорта платформа отдаёт полю ввода, а не списку.
  Future<void> scrollToCard(WidgetTester tester, int index) async {
    final Finder tile = find.byKey(
      ValueKey<String>('generation-preview-card-$index'),
    );
    if (tile.evaluate().isNotEmpty) return;
    final Finder scrollable = find
        .descendant(
          of: find.byKey(const ValueKey<String>('generation-preview-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    if (scrollable.evaluate().isEmpty) return;
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    var guard = 0;
    while (tile.evaluate().isEmpty && guard < 60) {
      final double target = (state.position.pixels + 240).clamp(
        state.position.minScrollExtent,
        state.position.maxScrollExtent,
      );
      if (target == state.position.pixels) break;
      state.position.jumpTo(target);
      await tester.pumpAndSettle();
      guard++;
    }
  }

  // --- P3-03 --------------------------------------------------------------

  testWidgets('P3-03: H1 экрана генерации не обрезается на 320/360 при 150 %', (
    WidgetTester tester,
  ) async {
    for (final (Size size, double scale) in <(Size, double)>[
      (const Size(320, 720), 1.5),
      (const Size(360, 800), 1.5),
      (const Size(900, 700), 1.3),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        appWithHome(overrides: overrides(), home: const GenerationScreen()),
      );
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);
      final Finder title = find.text(l10n.generationPageTitle);
      expect(
        title,
        findsOneWidget,
        reason:
            '${size.width.toInt()}×${size.height.toInt()}'
            '@${(scale * 100).round()} %: H1 не найден',
      );
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        title,
      );
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason:
            '${size.width.toInt()}×${size.height.toInt()}'
            '@${(scale * 100).round()} %: H1 обрезан',
      );
      final TextSpan span = paragraph.text as TextSpan;
      final String text = span.text ?? '';
      final List<TextBox> boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      );
      expect(boxes, isNotEmpty);
      // Ни один отрисованный фрагмент не выходит за область заголовка.
      for (final TextBox box in boxes) {
        expect(
          box.right,
          lessThanOrEqualTo(paragraph.size.width + 0.5),
          reason: 'H1 нарисован шире своей области',
        );
      }
      // Заголовок не перекрывает подзаголовок.
      final Rect titleRect = tester.getRect(title);
      final Rect subtitleRect = tester.getRect(
        find.text(l10n.generationSubtitle),
      );
      expect(titleRect.bottom, lessThanOrEqualTo(subtitleRect.top + 0.5));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('P3-03: на широком экране H1 остаётся одной строкой', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(overrides: overrides(), home: const GenerationScreen()),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);
    final Rect rect = tester.getRect(find.text(l10n.generationPageTitle));
    expect(
      rect.height,
      lessThan(60),
      reason: 'H1 переносится на 1280 без нужды',
    );
  });

  // --- P3-04 --------------------------------------------------------------

  testWidgets('P3-04: добавление картинки сообщает «добавлена»', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      withMaterials: true,
      cards: <GeneratedCard>[productionCard(sourceExcerpt: excerpt)],
    );
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: 'C:/tmp/photo.png',
        name: 'photo.png',
        sizeBytes: 68,
      ),
    ];
    gateway.bytesByPath['C:/tmp/photo.png'] = png;
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-question-add-0')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(l10n.generationPreviewImageAdded), findsOneWidget);
    expect(find.text(l10n.generationPreviewImageReplaced), findsNothing);
    // Сама картинка добавлена, а не потерялась.
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('P3-04: замена существующей картинки сообщает «заменена»', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      withMaterials: true,
      cards: <GeneratedCard>[
        productionCard(
          sourceExcerpt: excerpt,
          questionImages: <GeneratedCardImage>[
            makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
          ],
        ),
      ],
    );
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: 'C:/tmp/photo2.png',
        name: 'photo2.png',
        sizeBytes: 68,
      ),
    ];
    gateway.bytesByPath['C:/tmp/photo2.png'] = png;
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-0-0'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(l10n.generationPreviewImageReplaced), findsOneWidget);
    expect(find.text(l10n.generationPreviewImageAdded), findsNothing);
  });

  testWidgets('P3-04: ошибка чтения файла остаётся ошибкой, а не сообщением', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      withMaterials: true,
      cards: <GeneratedCard>[productionCard(sourceExcerpt: excerpt)],
    );
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: 'C:/tmp/photo.txt',
        name: 'photo.txt',
        sizeBytes: 10,
      ),
    ];
    gateway.bytesByPath['C:/tmp/photo.txt'] = Uint8List.fromList(<int>[1, 2]);
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-question-add-0')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(l10n.generationPreviewImageReplaceError), findsOneWidget);
    expect(find.text(l10n.generationPreviewImageAdded), findsNothing);
    expect(find.text(l10n.generationPreviewImageReplaced), findsNothing);
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
      findsNothing,
      reason: 'невалидный файл не должен добавлять картинку',
    );
  });

  // --- P3-05 --------------------------------------------------------------

  testWidgets('P3-05: проверенная цитата — пометки «Без источника» нет', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      withMaterials: true,
      cards: <GeneratedCard>[
        // production-форма: quote_ref отсутствует, цитата проверена.
        productionCard(sourceExcerpt: excerpt),
        // цитата не подтверждена — источника действительно нет.
        productionCard(front: 'Что такое линейное напряжение?'),
      ],
    );
    expect(
      inCard(
        0,
        find.byKey(const ValueKey<String>('generation-mark-no-source')),
      ),
      findsNothing,
      reason: 'у карточки с проверенной цитатой пометки быть не должно',
    );
    await scrollToCard(tester, 1);
    expect(
      inCard(
        1,
        find.byKey(const ValueKey<String>('generation-mark-no-source')),
      ),
      findsOneWidget,
      reason: 'карточка без подтверждённой цитаты должна быть помечена',
    );
  });

  testWidgets('P3-05: prompt-only прогон пометки не получает (CF-20)', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, cards: <GeneratedCard>[productionCard()]);
    expect(
      find.byKey(const ValueKey<String>('generation-mark-no-source')),
      findsNothing,
    );
  });

  testWidgets('P3-05: quote_ref без проверенной цитаты — пометка есть', (
    WidgetTester tester,
  ) async {
    // Обратная сторона: прежнее условие (quoteRef) больше не решает —
    // источником считается только подтверждённая цитата материала.
    await pumpPreview(
      tester,
      withMaterials: true,
      cards: <GeneratedCard>[
        productionCard(quoteRef: 'цитата, которой нет в материале'),
      ],
    );
    expect(
      inCard(
        0,
        find.byKey(const ValueKey<String>('generation-mark-no-source')),
      ),
      findsOneWidget,
    );
  });
}
