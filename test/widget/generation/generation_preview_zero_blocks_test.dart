// CF-20 (REDESIGN-17 · Wave 3): предпросмотр без нулевых блоков.
//
// Дефект: у prompt-only карточки всегда видны «Без источника»,
// «Изображения вопроса (0) / Нет изображений вопроса» и то же для ответа —
// технические подписи удлиняют карточку и шумят.
//
// Контракт (presentation-only): пустые секции изображений не рисуются, вместо
// них — компактное действие «Добавить к вопросу/ответу»; «Без источника»
// показывается только когда у прогона были материалы; реальные источник,
// изображения и их количество сохраняются; настоящие ошибки (загрузка
// изображения, пометки качества) не маскируются под «нет данных».
library;

import 'dart:convert';
import 'dart:typed_data';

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
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

void main() {
  // Реальные Inter/Manrope: компактность карточки проверяется по метрике
  // текста приложения, а не по квадратному тестовому шрифту.
  setUpAll(loadTestFonts);

  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  late FakeDocumentGateway gateway;

  ParsedDocument document() {
    const String text =
        'Трёхфазная цепь — совокупность трёх однофазных цепей, в которых '
        'действуют три синусоидальные ЭДС.';
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'Лекция.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
  }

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

  Future<void> scrollToTile(WidgetTester tester, int index) async {
    final Finder tile = find.byKey(
      ValueKey<String>('generation-preview-card-$index'),
    );
    await tester.scrollUntilVisible(
      tile,
      240,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('generation-preview-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  GeneratedCard promptOnlyCard({
    String front = 'Что такое трёхфазная цепь?',
    String back = 'Совокупность трёх однофазных цепей.',
    List<GeneratedCardImage> questionImages = const <GeneratedCardImage>[],
    List<GeneratedCardImage> answerImages = const <GeneratedCardImage>[],
    List<CardIssueCode> issues = const <CardIssueCode>[],
  }) {
    return GeneratedCard(
      front: front,
      back: back,
      cardType: CardType.basic,
      issues: issues,
      questionImages: questionImages,
      answerImages: answerImages,
    );
  }

  GeneratedCard sourcedCard({
    List<GeneratedCardImage> questionImages = const <GeneratedCardImage>[],
    List<GeneratedCardImage> answerImages = const <GeneratedCardImage>[],
  }) {
    return GeneratedCard(
      front: 'Что такое трёхфазная цепь?',
      back: 'Совокупность трёх однофазных цепей.',
      cardType: CardType.basic,
      quoteRef: 'Трёхфазная цепь — совокупность трёх однофазных цепей',
      sourceFile: 'Лекция.txt',
      sourceExcerpt: 'Трёхфазная цепь — совокупность трёх однофазных цепей',
      sourceAnchorText: 'Трёхфазная цепь — совокупность трёх однофазных цепей',
      questionImages: questionImages,
      answerImages: answerImages,
    );
  }

  Finder inCard(int index, Finder matching) => find.descendant(
    of: find.byKey(ValueKey<String>('generation-preview-card-$index')),
    matching: matching,
  );

  Finder addButton(int index, {required bool question}) => find.byKey(
    ValueKey<String>(
      'generation-preview-${question ? 'question' : 'answer'}-add-$index',
    ),
  );

  Finder imagesSection(int index, {required bool question}) => find.byKey(
    ValueKey<String>(
      'generation-preview-${question ? 'question' : 'answer'}-images-$index',
    ),
  );

  testWidgets('prompt-only: нет «Без источника» и пустых секций изображений', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, cards: <GeneratedCard>[promptOnlyCard()]);
    final AppLocalizations strings = l10nOf(tester);

    // «Без источника» — не ошибка у прогона без материалов.
    expect(
      find.byKey(const ValueKey<String>('generation-mark-no-source')),
      findsNothing,
    );
    expect(find.text(strings.generationMarkNoSource), findsNothing);

    // Ни заголовков «(0)», ни строк «Нет изображений…».
    for (final bool question in <bool>[true, false]) {
      final String title = question
          ? strings.cardFormQuestionImages
          : strings.cardFormAnswerImages;
      expect(find.text(titleWithCount(title, 0)), findsNothing);
      expect(imagesSection(0, question: question), findsNothing);
      expect(
        find.byKey(
          ValueKey<String>(
            'generation-preview-${question ? 'question' : 'answer'}-empty-0',
          ),
        ),
        findsNothing,
      );
    }
    expect(find.text(strings.cardFormEmptyQuestionImages), findsNothing);
    expect(find.text(strings.cardFormEmptyAnswerImages), findsNothing);

    // Компенсация: компактные действия добавления картинки.
    expect(addButton(0, question: true), findsOneWidget);
    expect(addButton(0, question: false), findsOneWidget);
    expect(find.text(strings.cardFormAddQuestionImage), findsOneWidget);
    expect(find.text(strings.cardFormAddAnswerImage), findsOneWidget);

    // Карточка стала компактнее: между пометками и полями карточки остаётся
    // только одна строка компактных действий, а не два пустых блока
    // («заголовок (0)» + «Нет изображений…» на каждую сторону).
    final Rect marks = tester.getRect(
      find.byKey(const ValueKey<String>('generation-preview-marks-0')),
    );
    final Rect front = tester.getRect(
      find.byKey(const ValueKey<String>('generation-preview-front-0')),
    );
    expect(
      front.top - marks.bottom,
      lessThanOrEqualTo(60),
      reason: 'между пометками и полями всё ещё два пустых блока изображений',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('источник есть, изображений нет: источник виден, секций нет', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[sourcedCard()],
      withMaterials: true,
    );
    final AppLocalizations strings = l10nOf(tester);

    // Реальная ссылка на источник не удалена.
    expect(
      find.byKey(const ValueKey<String>('generation-preview-why-0')),
      findsOneWidget,
    );
    // У карточки есть цитата — «Без источника» не показывается.
    expect(
      find.byKey(const ValueKey<String>('generation-mark-no-source')),
      findsNothing,
    );
    expect(find.text(strings.generationMarkNoSource), findsNothing);
    // Пустых секций изображений нет — но действие добавления есть.
    expect(imagesSection(0, question: true), findsNothing);
    expect(imagesSection(0, question: false), findsNothing);
    expect(addButton(0, question: true), findsOneWidget);
    expect(addButton(0, question: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('изображения есть: заголовок с числом, картинка и действия', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[
        promptOnlyCard(
          questionImages: <GeneratedCardImage>[
            makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
          ],
        ),
      ],
    );
    final AppLocalizations strings = l10nOf(tester);

    // Реальное изображение и его количество не спрятаны.
    expect(imagesSection(0, question: true), findsOneWidget);
    expect(
      find.text(titleWithCount(strings.cardFormQuestionImages, 1)),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-0-0'),
      ),
      findsOneWidget,
    );
    // Нет ни пустого блока, ни лишнего «добавить» у стороны с картинкой.
    expect(
      find.byKey(const ValueKey<String>('generation-preview-question-empty-0')),
      findsNothing,
    );
    expect(addButton(0, question: true), findsNothing);
    // Пустая сторона получает компактное действие вместо пустого блока.
    expect(imagesSection(0, question: false), findsNothing);
    expect(addButton(0, question: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('источник и изображения: показаны оба, лишнего нет', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[
        sourcedCard(
          questionImages: <GeneratedCardImage>[
            makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
          ],
          answerImages: <GeneratedCardImage>[
            makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
          ],
        ),
      ],
    );
    final AppLocalizations strings = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-preview-why-0')),
      findsOneWidget,
    );
    expect(
      find.text(titleWithCount(strings.cardFormQuestionImages, 1)),
      findsOneWidget,
    );
    expect(
      find.text(titleWithCount(strings.cardFormAnswerImages, 1)),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-answer-image-0-0')),
      findsOneWidget,
    );
    // Обе стороны с картинками — дополнительных «добавить» нет.
    expect(addButton(0, question: true), findsNothing);
    expect(addButton(0, question: false), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('generation-mark-no-source')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('смешанный предпросмотр: у каждой карточки своё', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      withMaterials: true,
      cards: <GeneratedCard>[
        promptOnlyCard(front: 'Без источника'),
        promptOnlyCard(
          front: 'С картинкой',
          back: 'Ответ с картинкой',
          questionImages: <GeneratedCardImage>[
            makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
          ],
        ),
        sourcedCard(),
      ],
    );
    final AppLocalizations strings = l10nOf(tester);

    // Карточка 0: у прогона есть материалы, но цитаты нет — пометка честно
    // видна; пустых секций изображений при этом нет.
    await scrollToTile(tester, 0);
    expect(
      inCard(
        0,
        find.byKey(const ValueKey<String>('generation-mark-no-source')),
      ),
      findsOneWidget,
    );
    expect(imagesSection(0, question: true), findsNothing);

    // Карточка 1: изображение и число видны, пустой секции ответа нет.
    await scrollToTile(tester, 1);
    expect(
      inCard(
        1,
        find.byKey(
          const ValueKey<String>('generation-preview-question-image-1-0'),
        ),
      ),
      findsOneWidget,
    );
    expect(
      inCard(1, find.text(titleWithCount(strings.cardFormQuestionImages, 1))),
      findsOneWidget,
    );
    expect(
      inCard(1, find.text(strings.cardFormEmptyAnswerImages)),
      findsNothing,
    );

    // Карточка 2: источник и цитата видны, изображений нет.
    await scrollToTile(tester, 2);
    expect(
      inCard(2, find.byKey(const ValueKey<String>('generation-preview-why-2'))),
      findsOneWidget,
    );
    expect(
      inCard(
        2,
        find.byKey(const ValueKey<String>('generation-mark-no-source')),
      ),
      findsNothing,
    );
    expect(
      inCard(2, find.text(strings.cardFormEmptyQuestionImages)),
      findsNothing,
    );
    while (tester.takeException() != null) {}
  });

  testWidgets('ошибка загрузки изображения не маскируется под «нет картинки»', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[
        promptOnlyCard(
          questionImages: <GeneratedCardImage>[
            makeCardImage(
              mediaType: AttachmentMediaType.png,
              bytes: const <int>[1, 2, 3, 4, 5],
            ),
          ],
        ),
      ],
    );
    await tester.pump();
    final AppLocalizations strings = l10nOf(tester);

    // Явная ошибка загрузки с повтором.
    expect(find.byKey(kCardImageErrorKey), findsOneWidget);
    expect(find.byKey(kCardImageRetryKey), findsOneWidget);
    // И это не «нет изображений»: заголовок с числом на месте.
    expect(
      find.text(titleWithCount(strings.cardFormQuestionImages, 1)),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-question-empty-0')),
      findsNothing,
    );
    expect(find.text(strings.cardFormEmptyQuestionImages), findsNothing);
    while (tester.takeException() != null) {}
  });

  testWidgets('реальные пометки качества и «нет картинки» не скрываются', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      cards: <GeneratedCard>[
        promptOnlyCard(issues: <CardIssueCode>[CardIssueCode.imageNotFound]),
      ],
    );
    final AppLocalizations strings = l10nOf(tester);

    // Настоящая пометка о ненайденной картинке остаётся видимой.
    expect(
      find.byKey(const ValueKey<String>('generation-mark-warning')),
      findsOneWidget,
    );
    expect(find.text(strings.generationIssueImageNotFound), findsWidgets);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-image-warning')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('добавление изображения из пустого блока работает', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, cards: <GeneratedCard>[promptOnlyCard()]);

    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: 'C:/tmp/photo.png',
        name: 'photo.png',
        sizeBytes: 68,
      ),
    ];
    gateway.bytesByPath['C:/tmp/photo.png'] = png;

    await tester.tap(addButton(0, question: true));
    await tester.pumpAndSettle();
    final AppLocalizations strings = l10nOf(tester);

    // Картинка появилась у вопроса: секция, число, кнопки удаления/замены.
    expect(imagesSection(0, question: true), findsOneWidget);
    expect(
      find.text(titleWithCount(strings.cardFormQuestionImages, 1)),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
      findsOneWidget,
    );
    expect(addButton(0, question: true), findsNothing);
    // Пустая сторона ответа по-прежнему предлагает добавить.
    expect(addButton(0, question: false), findsOneWidget);
    while (tester.takeException() != null) {}
  });
}
