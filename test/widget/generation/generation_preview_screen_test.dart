import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/cards/occlusion.dart';
import 'package:tezo/domain/generation/completion_verdict.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_card_store.dart';
import 'package:tezo/domain/generation/generation_chunker.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_failure_reason.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/generation_plan.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/generation_plan_fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  late FakeGenerationRunner runner;
  late FakeGenerationCardStore store;

  /// Прокручивает список предпросмотра к элементу [finder].
  ///
  /// Аудит 2.0 (P2-20): карточка предпросмотра стала выше (чекбокс «Выбрать»,
  /// бейдж типа, подписи действий у изображений) — часть содержимого ушла за
  /// сгиб, а `ListView` строит элементы лениво.
  ///
  /// Позиция списка ставится программно: карточка предпросмотра — форма с
  /// многострочными `TextField`, и жест, начатый на поле (в центре вьюпорта),
  /// платформа отдаёт полю, а не списку. Тест проверяет доступность содержимого,
  /// а не механику жеста, поэтому прокрутка не зависит от того, что оказалось
  /// в центре.
  Future<void> scrollTo(
    WidgetTester tester,
    Finder finder, {
    double delta = 240,
  }) async {
    final Finder scrollable = find
        .descendant(
          of: find.byKey(const ValueKey<String>('generation-preview-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    if (scrollable.evaluate().isEmpty) {
      await tester.pumpAndSettle();
      return;
    }
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    var guard = 0;
    while (finder.evaluate().isEmpty && guard < 60) {
      final double target = (state.position.pixels + delta).clamp(
        state.position.minScrollExtent,
        state.position.maxScrollExtent,
      );
      if (target == state.position.pixels) break;
      state.position.jumpTo(target);
      await tester.pumpAndSettle();
      guard++;
    }
    if (finder.evaluate().isEmpty) {
      // Ленивый список строит последние элементы на самом краю — доводим до
      // него и проверяем ещё раз.
      state.position.jumpTo(
        delta >= 0
            ? state.position.maxScrollExtent
            : state.position.minScrollExtent,
      );
      await tester.pumpAndSettle();
    }
    if (finder.evaluate().isNotEmpty) {
      await Scrollable.ensureVisible(tester.element(finder.first));
      await tester.pumpAndSettle();
    }
  }

  /// Текст в поле «Вопрос»/«Ответ» карточки [index].
  ///
  /// После появления блока «Как будет в карточке» текст карточки встречается
  /// в дереве дважды — в редакторе и в рендере стороны. Проверки значения
  /// адресуют именно поле ввода.
  Finder fieldValue(int index, String text, {bool answer = false}) {
    return find.descendant(
      of: find.byKey(
        ValueKey<String>(
          'generation-preview-${answer ? 'back' : 'front'}-$index',
        ),
      ),
      matching: find.text(text),
    );
  }

  GenerationChunk chunkOf(int index, String text) {
    return GenerationChunk(
      index: index,
      materialsText: text,
      sourceFiles: const <String>['a.txt'],
      limit: 5,
    );
  }

  setUp(() {
    runner = FakeGenerationRunner();
    store = FakeGenerationCardStore();
  });

  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  GenerationRunResult resultWith({
    List<GeneratedCard>? cards,
    List<GenerationChunkFailure>? failures,
    int duplicatesRemoved = 0,
    int tokensUsed = 42,
    GenerationPlan? plan,
  }) {
    return GenerationRunResult(
      jobId: 'job-1',
      status: failures == null || failures.isEmpty
          ? GenerationJobStatus.done
          : GenerationJobStatus.partial,
      cards:
          cards ??
          <GeneratedCard>[
            const GeneratedCard(
              front: 'Первый вопрос',
              back: 'Первый ответ',
              cardType: CardType.basic,
              tags: <String>['тег'],
            ),
            const GeneratedCard(
              front: 'Второй вопрос',
              back: 'Второй ответ',
              cardType: CardType.basic,
            ),
          ],
      failures: failures ?? const <GenerationChunkFailure>[],
      tokensUsed: tokensUsed,
      estimatedTokens: 100,
      duplicatesRemoved: duplicatesRemoved,
      chunkCount: 2,
      cancelled: false,
      plan: plan,
    );
  }

  List<Override> overrides() {
    return <Override>[
      generationRunnerProvider.overrideWithValue(runner),
      generationCardStoreProvider.overrideWithValue(store),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    ];
  }

  Future<void> pumpPreview(
    WidgetTester tester,
    GenerationRunResult result, {
    GenerationRunRequest? runRequest,
  }) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: GenerationPreviewScreen(
          request: runRequest ?? request(),
          result: result,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('в шапке предпросмотра есть кнопка диагностики', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, resultWith());
    expect(
      find.byKey(const ValueKey<String>('generation-preview-diagnostics')),
      findsOneWidget,
      reason: 'журнал доступен и после генерации, не только на форме',
    );
  });

  testWidgets('план: заказ больше достижимого — предупреждение видно', (
    tester,
  ) async {
    final GenerationPlan plan = testPlanFromChunks(<GenerationChunk>[
      const GenerationChunk(
        index: 1,
        materialsText: 'материал',
        sourceFiles: <String>['a.txt'],
        limit: 7,
      ),
    ], requestedCards: 20);
    await pumpPreview(tester, resultWith(plan: plan));
    final l10n = l10nOf(tester);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-plan-warning')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationPlanRequestedAboveAchievable(20, 7)),
      findsOneWidget,
    );
  });

  testWidgets('план: лимиты больше заказа — предупреждение видно', (
    tester,
  ) async {
    final GenerationPlan plan = testPlanFromChunks(<GenerationChunk>[
      const GenerationChunk(
        index: 1,
        materialsText: 'материал',
        sourceFiles: <String>['a.txt'],
        limit: 3,
      ),
    ], requestedCards: 1);
    await pumpPreview(tester, resultWith(plan: plan));
    final l10n = l10nOf(tester);
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-plan-above-requested'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationPlanAchievableAboveRequested(1, 3)),
      findsOneWidget,
    );
  });

  testWidgets('рендер: карточки, выбор, дубли и токены', (tester) async {
    await pumpPreview(tester, resultWith(duplicatesRemoved: 2, tokensUsed: 42));
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationPreviewTitle), findsOneWidget);
    expect(fieldValue(0, 'Первый вопрос'), findsOneWidget);
    // Сводка и счётчик выбора — в заголовке списка (пока он на экране).
    expect(find.text(l10n.generationPreviewSelected(2, 2)), findsOneWidget);
    expect(find.text(l10n.generationDuplicatesRemoved(2)), findsOneWidget);
    expect(find.text(l10n.generationTokensUsed(42)), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-import-selected')),
      findsOneWidget,
    );
    // Второй карточки может не быть в первом экране — прокручиваем список.
    await scrollTo(tester, fieldValue(1, 'Второй вопрос'));
    expect(fieldValue(1, 'Второй вопрос'), findsOneWidget);
  });

  testWidgets('снятие чекбокса: счётчик и импорт только выбранных', (
    tester,
  ) async {
    await pumpPreview(tester, resultWith());
    await scrollTo(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-checkbox-1')),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-checkbox-1')),
    );
    await tester.pump();
    final l10n = l10nOf(tester);
    // Счётчик выбора — в заголовке списка; после прокрутки возвращаемся к нему.
    await scrollTo(
      tester,
      find.text(l10n.generationPreviewSelected(1, 2)),
      delta: -240,
    );
    expect(find.text(l10n.generationPreviewSelected(1, 2)), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-selected')),
    );
    await tester.pumpAndSettle();

    expect(store.importedCards, hasLength(1));
    expect(store.importedCards.single, hasLength(1));
    expect(store.importedCards.single.single.front, 'Первый вопрос');
    expect(store.lastJobId, 'job-1');
    expect(store.lastDeckName, 'Новая колода');
    expect(store.lastDeckId, isNull);
  });

  testWidgets('инлайн-редактирование: правки уходят в импорт', (tester) async {
    await pumpPreview(tester, resultWith());
    await tester.enterText(
      find.byKey(const ValueKey<String>('generation-preview-front-0')),
      'Исправленный вопрос',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('generation-preview-back-0')),
      'Исправленный ответ',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();

    expect(store.importedCards, hasLength(1));
    final imported = store.importedCards.single;
    expect(imported, hasLength(2));
    expect(imported[0].front, 'Исправленный вопрос');
    expect(imported[0].back, 'Исправленный ответ');
  });

  testWidgets('импорт всех игнорирует снятые чекбоксы', (tester) async {
    await pumpPreview(tester, resultWith());
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-checkbox-0')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();
    expect(store.importedCards.single, hasLength(2));
  });

  testWidgets('пустой фронт у выбранной карточки — импорт не выполняется', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(
        cards: <GeneratedCard>[
          const GeneratedCard(
            front: '',
            back: 'Ответ',
            cardType: CardType.basic,
          ),
        ],
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationPreviewValidationError), findsOneWidget);
    expect(store.importedCards, isEmpty);
  });

  testWidgets('частичный успех: ошибки фрагментов и повтор', (tester) async {
    final failure = GenerationChunkFailure(
      chunkIndex: 2,
      code: GenerationErrorCode.network,
      materialsText: 'второй',
      limit: 10,
    );
    final first = resultWith(
      failures: <GenerationChunkFailure>[failure],
      cards: <GeneratedCard>[
        const GeneratedCard(
          front: 'Первый вопрос',
          back: 'Первый ответ',
          cardType: CardType.basic,
        ),
      ],
    );
    await pumpPreview(tester, first);
    final l10n = l10nOf(tester);

    expect(find.text(l10n.generationFailuresTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-failure-0')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-retry-failed')),
      findsOneWidget,
    );

    runner.retryResult = resultWith(
      cards: <GeneratedCard>[
        const GeneratedCard(
          front: 'Первый вопрос',
          back: 'Первый ответ',
          cardType: CardType.basic,
        ),
        const GeneratedCard(
          front: 'Третий вопрос',
          back: 'Третий ответ',
          cardType: CardType.basic,
        ),
      ],
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-retry-failed')),
    );
    await tester.pumpAndSettle();

    expect(runner.retryCalls, 1);
    expect(runner.lastPrevious, first);
    await scrollTo(tester, fieldValue(1, 'Третий вопрос'));
    expect(fieldValue(1, 'Третий вопрос'), findsOneWidget);
    expect(find.text(l10n.generationFailuresTitle), findsNothing);
  });

  testWidgets('пустой результат — сообщение ARB', (tester) async {
    await pumpPreview(tester, resultWith(cards: const <GeneratedCard>[]));
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationPreviewEmpty), findsOneWidget);
  });

  // Итерация 7.10, ADR-024: 400 Bad Request — в предпросмотре текст ошибки API,
  // а не общее «неожиданный ответ».
  testWidgets('400: причина API в строке ошибки фрагмента', (tester) async {
    final failure = GenerationChunkFailure(
      chunkIndex: 1,
      code: GenerationErrorCode.badRequest,
      materialsText: 'материалы',
      limit: 10,
      providerReason: 'invalid characters in content',
    );
    await pumpPreview(
      tester,
      resultWith(
        cards: <GeneratedCard>[
          const GeneratedCard(
            front: 'Вопрос',
            back: 'Ответ',
            cardType: CardType.basic,
          ),
        ],
        failures: <GenerationChunkFailure>[failure],
      ),
    );
    final l10n = l10nOf(tester);

    expect(find.text(l10n.generationFailuresTitle), findsOneWidget);
    expect(
      find.textContaining('invalid characters in content'),
      findsOneWidget,
      reason: 'для 400 показываем причину провайдера',
    );
    expect(find.text(l10n.generationErrorUnexpectedResponse), findsNothing);
  });

  testWidgets('occlusion: подпись формата, картинка и импорт полей (7.9)', (
    tester,
  ) async {
    final Uint8List png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final GeneratedCard card = makeGeneratedCard(
      front: 'Что на схеме?',
      back: 'Клетка растения',
      imageQuery: 'plant cell diagram',
      isOcclusion: true,
      occlusionJson: defaultOcclusionDocumentJson(),
      questionImages: <GeneratedCardImage>[
        makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
      ],
    );
    await pumpPreview(tester, resultWith(cards: <GeneratedCard>[card]));
    final l10n = l10nOf(tester);
    // Сводка над списком добавила высоту — карточка ушла за сгиб.
    await scrollTo(tester, find.text(l10n.cardTypeOcclusion));

    expect(find.text(l10n.cardTypeOcclusion), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();

    final GeneratedCard occlusionImported = store.importedCards.single.single;
    expect(occlusionImported.isOcclusion, isTrue);
    expect(occlusionImported.image, same(card.image));
    expect(occlusionImported.occlusionJson, defaultOcclusionDocumentJson());
  });

  testWidgets('basic-карточка с картинкой показывает иллюстрацию (7.11)', (
    tester,
  ) async {
    final Uint8List png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final GeneratedCard card = makeGeneratedCard(
      front: 'Какая органелла изображена?',
      back: 'Хлоропласт',
      imageQuery: 'chloroplast diagram',
      questionImages: <GeneratedCardImage>[
        makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
      ],
    );
    await pumpPreview(tester, resultWith(cards: <GeneratedCard>[card]));

    final Finder image = find.byKey(
      const ValueKey<String>('generation-preview-question-image-0-0'),
    );
    // Сводка над списком добавила высоту — карточка ушла за сгиб.
    await scrollTo(tester, image);

    expect(image, findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();

    final GeneratedCard imported = store.importedCards.single.single;
    expect(imported.image, same(card.image));
  });

  // ADR-028 (итерация 7.12): неудачный поиск картинки виден пользователю.
  testWidgets('поиск картинки не удался — предупреждение и пометка карточки', (
    tester,
  ) async {
    // Сводка над списком добавила высоту: на высоком окне предупреждение и
    // чекбокс видны одновременно, без прокрутки туда-обратно.
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final GeneratedCard failed = makeGeneratedCard(
      front: 'Что такое спайность минерала?',
      back: 'Способность раскалываться.',
      imageQuery: 'mineral cleavage',
      issues: const <CardIssueCode>[CardIssueCode.imageNotFound],
    );
    final GeneratedCard found = makeGeneratedCard(
      front: 'Что на фото?',
      back: 'Кремль',
      questionImages: <GeneratedCardImage>[makeCardImage()],
    );
    await pumpPreview(
      tester,
      resultWith(cards: <GeneratedCard>[failed, found]),
    );
    final l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-preview-image-warning')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationImageSearchFailed(1)), findsOneWidget);

    // Снятая галочка убирает карточку из импорта — предупреждение тоже уходит.
    // Делаем это до прокрутки: сводка над списком сдвинула содержимое, и
    // возврат к чекбоксу из глубины списка хрупок.
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-checkbox-0')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('generation-preview-image-warning')),
      findsNothing,
    );

    await scrollTo(tester, find.text(l10n.generationIssueImageNotFound));
    expect(find.text(l10n.generationIssueImageNotFound), findsOneWidget);
    final Finder downloaded = find.byKey(
      const ValueKey<String>('generation-preview-question-image-1-0'),
    );
    await scrollTo(tester, downloaded);
    expect(
      downloaded,
      findsOneWidget,
      reason: 'скачанная картинка всё равно видна',
    );
  });

  testWidgets('без проблем с картинками предупреждения нет', (tester) async {
    final GeneratedCard found = makeGeneratedCard(
      front: 'Что на фото?',
      back: 'Кремль',
      questionImages: <GeneratedCardImage>[makeCardImage()],
    );
    await pumpPreview(tester, resultWith(cards: <GeneratedCard>[found]));

    expect(
      find.byKey(const ValueKey<String>('generation-preview-image-warning')),
      findsNothing,
    );
  });

  // TASK 03, раздел 8: частичный успех и ограничения плана видны постоянно.
  testWidgets('частичный успех — постоянный баннер, а не только SnackBar', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(
        failures: const <GenerationChunkFailure>[
          GenerationChunkFailure(
            chunkIndex: 2,
            code: GenerationErrorCode.network,
            materialsText: 'материал',
            limit: 3,
            reason: GenerationFailureReason.network,
            retryable: true,
          ),
        ],
      ),
    );
    final l10n = l10nOf(tester);
    expect(
      find.byKey(const ValueKey<String>('generation-result-summary')),
      findsOneWidget,
      reason: 'сводка — одна строка над списком карточек',
    );
    expect(
      find.text(l10n.generationResultSummaryAuto(2)),
      findsOneWidget,
      reason: 'заказ не задан числом — честное число созданных карточек',
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-partial')),
      findsNothing,
      reason: 'старый баннер частичного успеха заменён сводкой',
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-partial-retry')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-retry-failed')),
      findsOneWidget,
      reason: 'неудавшиеся фрагменты есть — повтор доступен',
    );
    expect(find.text(l10n.generationResultRetryFailed), findsOneWidget);
  });

  testWidgets('ограничение пожеланий видно в предпросмотре числом', (
    tester,
  ) async {
    const String first = 'Работа №4. Трансформатор.';
    const String second = 'Работа №5. Асинхронный двигатель.';
    final String text = '$first\n\n$second';
    final ParsedDocument journal = ParsedDocument(
      format: DocumentFormat.pdf,
      fileName: 'журнал.pdf',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: first.length),
        ParsedSection(start: first.length + 2, end: text.length),
      ],
    );
    await pumpPreview(
      tester,
      resultWith(),
      runRequest: GenerationRunRequest(
        documents: <ParsedDocument>[journal],
        account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
        deckName: 'Электротехника',
        wishes: 'Только по работе №5',
        requestedCards: 2,
      ),
    );

    expect(
      find.byKey(const ValueKey<String>('generation-preview-scope')),
      findsOneWidget,
    );
    expect(
      find.textContaining('Учтено пожелание'),
      findsOneWidget,
      reason: 'пользователь видит, что материал сужен его пожеланием',
    );
    expect(find.textContaining('разделов 1 из 2'), findsOneWidget);
  });

  testWidgets('служебные карточки видны в предпросмотре числом', (
    tester,
  ) async {
    final GenerationRunResult result = GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: <GeneratedCard>[
        const GeneratedCard(
          front: 'Почему при пуске скольжение равно единице?',
          back: 'Ротор неподвижен.',
          cardType: CardType.basic,
        ),
      ],
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 42,
      estimatedTokens: 100,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
      triviaDropped: 2,
    );
    await pumpPreview(tester, result);

    // Пользователь видит, что модель ответила служебными карточками, и знает,
    // что фильтр их убрал, а не «карточки потерялись».
    expect(
      find.byKey(const ValueKey<String>('generation-preview-trivia')),
      findsOneWidget,
    );
    expect(find.textContaining('Исключено служебных карточек'), findsOneWidget);
    expect(find.textContaining('2'), findsWidgets);
  });

  testWidgets('44 из 50: причина недобора без технического лога фрагментов', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      GenerationRunResult(
        jobId: 'job-1',
        status: GenerationJobStatus.partial,
        cards: <GeneratedCard>[
          for (var index = 0; index < 44; index++)
            GeneratedCard(
              front: 'Вопрос $index',
              back: 'Ответ $index',
              cardType: CardType.basic,
            ),
        ],
        failures: const <GenerationChunkFailure>[],
        tokensUsed: 100,
        estimatedTokens: 120,
        duplicatesRemoved: 0,
        chunkCount: 1,
        cancelled: false,
        verdict: const CompletionVerdict(
          outcome: CompletionOutcome.partial,
          requested: 50,
          accepted: 44,
          reasons: <ShortfallKind>[ShortfallKind.exhaustedMaterial],
        ),
      ),
    );

    final l10n = l10nOf(tester);
    expect(
      find.text(l10n.generationResultSummaryFewFacts(44, 50)),
      findsOneWidget,
    );
    expect(find.textContaining('обработано фрагментов'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-partial-retry')),
      findsNothing,
      reason: 'неудавшихся фрагментов нет — повторять нечего, обещать кнопку нельзя',
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-retry-failed')),
      findsNothing,
    );
  });

  testWidgets('fatal с карточками — постоянное сообщение об остановке', (
    tester,
  ) async {
    final GenerationRunResult result = GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.partial,
      cards: <GeneratedCard>[
        const GeneratedCard(
          front: 'Вопрос',
          back: 'Ответ',
          cardType: CardType.basic,
        ),
      ],
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 10,
      estimatedTokens: 20,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
      fatalErrorCode: GenerationErrorCode.invalidApiKey,
    );
    await pumpPreview(tester, result);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-fatal')),
      findsOneWidget,
    );
    expect(find.textContaining('Генерация остановлена'), findsOneWidget);
  });

  testWidgets('Retry-After показывается в причине фрагмента', (tester) async {
    await pumpPreview(
      tester,
      resultWith(
        failures: const <GenerationChunkFailure>[
          GenerationChunkFailure(
            chunkIndex: 1,
            code: GenerationErrorCode.rateLimited,
            materialsText: 'материал',
            limit: 3,
            reason: GenerationFailureReason.httpClientError,
            retryAfter: Duration(seconds: 30),
          ),
        ],
      ),
    );
    expect(find.textContaining('повторите через 30 с'), findsOneWidget);
  });

  testWidgets('статус изображений: передано/только каталог/без Vision', (
    tester,
  ) async {
    final GenerationPlan plan = testPlanFromChunks(
      <GenerationChunk>[chunkOf(1, 'материал')],
      images: const <PlannedImage>[
        PlannedImage(
          id: 'img:a#0',
          fileName: 'a.docx',
          status: ImageParticipationStatus.sentToModel,
        ),
        PlannedImage(
          id: 'img:a#1',
          fileName: 'a.docx',
          status: ImageParticipationStatus.catalogOnly,
        ),
        PlannedImage(
          id: 'img:a#2',
          fileName: 'a.docx',
          status: ImageParticipationStatus.unsupportedModel,
        ),
      ],
    );
    await pumpPreview(tester, resultWith(plan: plan));
    expect(
      find.byKey(const ValueKey<String>('generation-preview-image-summary')),
      findsOneWidget,
    );
    expect(find.textContaining('передано модели — 1'), findsOneWidget);
    expect(find.textContaining('только в каталоге — 1'), findsOneWidget);
    expect(
      find.textContaining('без поддержки изображений — 1'),
      findsOneWidget,
    );
  });

  // ADR-059: сбой локального хранилища при импорте показывает причину из
  // доменного кода («хранилище недоступно…»), а не общую строку.
  testWidgets('импорт: недоступное хранилище — сообщение storageUnavailable', (
    tester,
  ) async {
    store.importError = const GenerationException(
      GenerationErrorCode.storageUnavailable,
      failureReason: GenerationFailureReason.storage,
    );
    await pumpPreview(tester, resultWith());
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationErrorStorageUnavailable), findsOneWidget);
  });

  // ADR-059: потеря иллюстраций не отменяет импорт, но показывается числом.
  testWidgets('импорт: иллюстрации не сохранены — число в сообщении', (
    tester,
  ) async {
    store = FakeGenerationCardStore(
      importResult: const GenerationImportResult(
        deckId: 'new-deck',
        importedCards: 2,
        skippedDuplicates: 0,
        failedImages: 3,
      ),
    );
    await pumpPreview(tester, resultWith());
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(
      find.text(
        '${l10n.generationImported(2)} ${l10n.generationImportImagesFailed(3)}',
      ),
      findsOneWidget,
    );
  });
}
