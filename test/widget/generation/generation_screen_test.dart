import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'package:cardflow/api/parsers/document_parser.dart';
import 'package:cardflow/api/parsers/file_parsing_service.dart';
import 'package:cardflow/api/parsers/pdf_scan_pages.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/decks/deck_summary.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_chunker.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/document_gateway.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_protocol.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:cardflow/domain/text/parser_exception.dart';
import 'package:cardflow/ui/cards/content/card_image_view.dart';
import 'package:cardflow/ui/generation/generation_screen.dart';
import 'package:cardflow/api/models/model_capability_service.dart';
import 'package:cardflow/domain/generation/model_capability_cache.dart';
import 'package:cardflow/domain/generation/model_limits.dart';
import 'package:cardflow/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/generation_plan_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/settings_fakes.dart';

Future<T> inlineIsolate<T>(Future<T> Function() task) => task();

/// Cache-заглушка с записью discovery (без drift): предпросмотр обязан
/// читать лимиты из того же кэша, что и конвейер (ADR-039).
class _MemoryCapabilityCache implements ModelCapabilityCache {
  _MemoryCapabilityCache(this.record);

  final ModelCapabilityRecord? record;

  @override
  Future<void> invalidateAccount(String accountId) async {}

  @override
  Future<ModelCapabilityRecord?> read({
    required String accountId,
    required ProviderProtocol protocol,
    required String baseUrl,
    required String model,
  }) async => accountId == record?.accountId ? record : null;

  @override
  Future<List<ModelCapabilityRecord>> readAll() async => record == null
      ? const <ModelCapabilityRecord>[]
      : <ModelCapabilityRecord>[record!];

  @override
  Future<void> write(ModelCapabilityRecord value) async {}
}

void main() {
  late FakeDocumentGateway gateway;
  late FakeGenerationRunner runner;
  late FakeApiKeyStore keyStore;
  late FakeProviderAccountsStore accountsStore;
  late FakeDeckRepository deckRepository;

  setUp(() {
    gateway = FakeDocumentGateway();
    runner = FakeGenerationRunner();
    keyStore = FakeApiKeyStore(<String, String>{'deepseek': 'sk-deepseek'});
    // Базовый аккаунт тестов — legacy-модель без Vision: сценарии с
    // изображениями проверяют отказ, а Vision-успех задаётся явно (OpenAI).
    // Отдельный тест проверяет актуальную модель по умолчанию (flash).
    accountsStore = FakeProviderAccountsStore(
      ProviderAccounts.empty.withAccount(
        testProviderAccount(modelId: 'deepseek-chat'),
      ),
    );
    deckRepository = FakeDeckRepository();
  });

  List<Override> overrides({FileParsingService? parsingService}) {
    return <Override>[
      documentGatewayProvider.overrideWithValue(gateway),
      fileParsingServiceProvider.overrideWithValue(
        parsingService ?? FileParsingService(isolateRunner: inlineIsolate),
      ),
      generationRunnerProvider.overrideWithValue(runner),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
      apiKeyStoreProvider.overrideWithValue(keyStore),
      providerAccountsStoreProvider.overrideWithValue(accountsStore),
      deckRepositoryProvider.overrideWithValue(deckRepository),
      appSettingsStoreProvider.overrideWithValue(
        // Экран проверяется на legacy-пути: с среза 14 флаг v3 включён по
        // умолчанию, старый путь доступен выключением флага (TASK п. 9).
        FakeAppSettingsStore(settings: legacyGenerationSettings()),
      ),
      // Синхронный снимок настроек: иначе первый `read` видит `defaults` до
      // загрузки стора и включает v3 вопреки тесту.
      effectiveAppSettingsProvider.overrideWithValue(
        legacyGenerationSettings(),
      ),
    ];
  }

  GenerationRunResult resultWith(
    List<GeneratedCard> cards, {
    bool journalUnavailable = false,
  }) {
    return GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 42,
      estimatedTokens: 100,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
      journalUnavailable: journalUnavailable,
    );
  }

  Future<void> pumpScreen(
    WidgetTester tester, {
    String? deckId,
    FileParsingService? parsingService,
    List<Override> extraOverrides = const <Override>[],
  }) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[
          ...overrides(parsingService: parsingService),
          ...extraOverrides,
        ],
        home: GenerationScreen(deckId: deckId),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> attachTextFile(WidgetTester tester) async {
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 30,
      ),
    ];
    // Ёмкость раздела должна позволять шесть карточек (вес/плотность ADR-040).
    final String lecture = List<String>.filled(
      400,
      'Фотосинтез — это процесс преобразования световой энергии.',
    ).join(' ');
    gateway.bytesByPath['/tmp/лекция.txt'] = Uint8List.fromList(
      utf8.encode(lecture),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
  }

  Future<void> attachImageFile(WidgetTester tester) async {
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/схема.png',
        name: 'схема.png',
        sizeBytes: 16,
      ),
    ];
    gateway.bytesByPath['/tmp/схема.png'] = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0,
      0,
    ]);
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('основной провайдер из настроек предвыбирается, модель — его', (
    tester,
  ) async {
    accountsStore.accounts = ProviderAccounts.empty
        .withAccount(testProviderAccount(presetId: 'deepseek'))
        .withAccount(testProviderAccount(presetId: 'groq'))
        .withActive('groq');
    keyStore.keys['groq'] = 'sk-groq';
    await pumpScreen(tester);

    final Finder chip = find.byKey(
      const ValueKey<String>('generation-provider-groq'),
    );
    await tester.scrollUntilVisible(
      chip,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<ChoiceChip>(chip).selected, isTrue);

    final Finder modelField = find.byKey(
      const ValueKey<String>('generation-model-groq'),
    );
    await tester.scrollUntilVisible(
      modelField,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester.widget<DropdownButtonFormField<String>>(modelField).initialValue,
      'llama-3.3-70b-versatile',
    );
  });

  testWidgets('рендер: заголовок, зона прикрепления, пожелания, кнопка', (
    tester,
  ) async {
    await pumpScreen(tester);
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationPageTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationAttachHint), findsOneWidget);
    expect(find.text(l10n.generationWishesLabel), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-start')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationFilesEmpty), findsOneWidget);
  });

  testWidgets('пикер: файл разобран, статус и оценка токенов', (tester) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    final l10n = l10nOf(tester);
    expect(gateway.pickCalls, 1);
    expect(gateway.readCalls, 1);
    expect(
      find.byKey(const ValueKey<String>('generation-file-tile-0')),
      findsOneWidget,
    );
    expect(find.text('лекция.txt'), findsOneWidget);
    expect(find.text(l10n.generationFileParsed), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-estimate')),
      findsOneWidget,
    );
    expect(find.textContaining('Примерно'), findsOneWidget);
    final start = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('generation-start')),
    );
    expect(start.onPressed, isNotNull);
  });

  // Итерация 7.14: колода видна сразу, картинки догружаются, UI обновляется.
  testWidgets('живые карточки и картинки во время генерации', (tester) async {
    final Uint8List png = Uint8List.fromList(
      img.encodePng(img.Image(width: 40, height: 30)),
    );
    final GeneratedCard card = GeneratedCard(
      front: 'Какой тип моста состоит из треугольных ячеек?',
      back: 'Ферменный мост.',
      cardType: CardType.basic,
      questionImages: <GeneratedCardImage>[
        makeCardImage(bytes: png.toList(), mediaType: AttachmentMediaType.png),
      ],
    );
    runner.pending = Completer<GenerationRunResult>();
    runner.result = resultWith(<GeneratedCard>[card]);
    await pumpScreen(tester);
    await attachTextFile(tester);

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pump();

    final l10n = l10nOf(tester);
    runner.lastProgress!(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        chunkIndex: 1,
        chunkCount: 1,
        cards: <GeneratedCard>[card],
        imagesPending: true,
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('generation-live-cards')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationLiveCardsTitle(1)), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-live-pending')),
      findsOneWidget,
      reason: 'показываем, что картинки ещё догружаются',
    );
    expect(
      find.byKey(const ValueKey<String>('card-image-attempt-0')),
      findsOneWidget,
    );

    runner.pending!.complete(runner.result!);
    await tester.pumpAndSettle();
  });

  testWidgets('живой счётчик: принято из цели и сколько осталось', (
    tester,
  ) async {
    runner.pending = Completer<GenerationRunResult>();
    runner.result = resultWith(const <GeneratedCard>[]);
    await pumpScreen(tester);
    await attachTextFile(tester);

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pump();

    final l10n = l10nOf(tester);
    runner.lastProgress!(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        chunkIndex: 1,
        chunkCount: 1,
        requestedCards: 5,
        cards: <GeneratedCard>[
          GeneratedCard(
            front: 'Вопрос',
            back: 'Ответ',
            cardType: CardType.basic,
          ),
        ],
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('generation-progress-count')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationProgressCardsCount(1, 5)), findsOneWidget);
    expect(find.text(l10n.generationProgressCardsRemaining(4)), findsOneWidget);

    runner.pending!.complete(runner.result!);
    await tester.pumpAndSettle();
  });

  testWidgets('живая карточка не показывает изображение ответа (7.19)', (
    tester,
  ) async {
    final Uint8List png = Uint8List.fromList(
      img.encodePng(img.Image(width: 800, height: 600)),
    );
    final GeneratedCard card = GeneratedCard(
      front: 'Какой формулой рассчитывают воздухопроницаемость?',
      back: 'G = A·ΔP^0.67 / R',
      cardType: CardType.basic,
      answerImages: <GeneratedCardImage>[
        makeCardImage(bytes: png.toList(), mediaType: AttachmentMediaType.png),
      ],
    );
    runner.pending = Completer<GenerationRunResult>();
    runner.result = resultWith(<GeneratedCard>[card]);
    await pumpScreen(tester);
    await attachTextFile(tester);

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pump();
    runner.lastProgress!(
      GenerationProgress(
        phase: GenerationProgressPhase.receiving,
        chunkIndex: 1,
        chunkCount: 1,
        cards: <GeneratedCard>[card],
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const ValueKey<String>('generation-live-cards')),
      findsOneWidget,
    );
    expect(
      find.byType(CardImageView),
      findsNothing,
      reason: 'изображение ответа не показывается на лицевой стороне',
    );
    runner.pending!.complete(runner.result!);
    await tester.pumpAndSettle();
  });

  testWidgets('файл можно убрать', (tester) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    // Кнопка удаления ниже первого экрана (шапка страницы + секции).
    final Finder removeButton = find.byKey(
      const ValueKey<String>('generation-file-remove-0'),
    );
    await tester.ensureVisible(removeButton);
    await tester.pumpAndSettle();
    await tester.tap(removeButton);
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationFilesEmpty), findsOneWidget);
  });

  testWidgets('ошибка файла показывается строкой ARB и не блокирует экран', (
    tester,
  ) async {
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/старый.doc',
        name: 'старый.doc',
        sizeBytes: 10,
      ),
    ];
    await pumpScreen(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    // TASK 04, часть 3: для .doc показывается конкретный следующий шаг —
    // «Сохраните файл как .docx», а не общее «формат не поддерживается».
    expect(find.text(l10n.parserErrorDocNotSupported), findsOneWidget);
  });

  testWidgets('старт без файлов и без темы — кнопка неактивна, подсказка ARB', (
    tester,
  ) async {
    await pumpScreen(tester);
    final l10n = l10nOf(tester);
    final FilledButton button = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('generation-start')),
    );
    expect(
      button.onPressed,
      isNull,
      reason: 'нечего генерировать (fix-gen Д1)',
    );
    expect(
      find.byKey(const ValueKey<String>('generation-start-hint')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationTopicRequired), findsOneWidget);
    expect(runner.runCalls, 0);
  });

  // Итерация 7.10, ADR-024: тема без файлов — валидный вход генерации.
  testWidgets('старт только с темой (без файлов) — prompt-only запрос', (
    tester,
  ) async {
    await pumpScreen(tester);
    runner.result = resultWith(<GeneratedCard>[
      const GeneratedCard(
        front: 'Что такое фотосинтез?',
        back: 'Процесс синтеза органики на свету.',
        cardType: CardType.basic,
      ),
    ]);
    final Finder wishes = find.byKey(
      const ValueKey<String>('generation-wishes'),
    );
    await tester.scrollUntilVisible(
      wishes,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(wishes, 'Фотосинтез');
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('generation-estimate')),
      findsOneWidget,
      reason: 'для prompt-only тоже показываем оценку токенов',
    );

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(runner.runCalls, 1);
    expect(runner.lastRequest!.documents, isEmpty);
    expect(runner.lastRequest!.images, isEmpty);
    expect(runner.lastRequest!.wishes, 'Фотосинтез');
    // fix-gen Д1: имя колоды по умолчанию берётся из темы пожелания.
    expect(runner.lastRequest!.deckName, 'Фотосинтез');
    expect(find.text(l10n.generationPreviewTitle), findsOneWidget);
  });

  // ADR-059: журнал не записан (нет прав на папку данных) — карточки есть,
  // но пользователь обязан узнать, что сохранение в колоду упрётся в запись.
  testWidgets('журнал недоступен — предупреждение, карточки доходят', (
    tester,
  ) async {
    await pumpScreen(tester);
    runner.result = resultWith(<GeneratedCard>[
      const GeneratedCard(
        front: 'Вопрос',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ], journalUnavailable: true);
    final Finder wishes = find.byKey(
      const ValueKey<String>('generation-wishes'),
    );
    await tester.scrollUntilVisible(
      wishes,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(wishes, 'Фотосинтез');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(runner.runCalls, 1);
    expect(find.text(l10n.generationPreviewTitle), findsOneWidget);
    expect(find.text(l10n.generationJournalUnavailable), findsOneWidget);
  });

  testWidgets('старт: запрос с документами и именем колоды из файла', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.result = resultWith(<GeneratedCard>[
      const GeneratedCard(
        front: 'Вопрос',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ]);
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    expect(runner.runCalls, 1);
    expect(runner.lastRequest, isNotNull);
    expect(runner.lastRequest!.documents, hasLength(1));
    expect(runner.lastRequest!.documents.single.fileName, 'лекция.txt');
    expect(runner.lastRequest!.deckName, 'лекция');
    expect(runner.lastRequest!.targetDeckId, isNull);
    expect(runner.lastRequest!.account.id, 'deepseek');
    expect(runner.lastRequest!.account.baseUrl, 'https://api.deepseek.com');
    expect(runner.lastRequest!.account.modelId, 'deepseek-chat');
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationPreviewTitle), findsOneWidget);
  });

  testWidgets('нет ключа: баннер и переход в настройки', (tester) async {
    keyStore = FakeApiKeyStore();
    await pumpScreen(tester);
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationKeyMissing), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-key-banner')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-open-settings')),
      findsOneWidget,
    );
  });

  testWidgets('провайдеры не настроены: баннер «Сервер не настроен»', (
    tester,
  ) async {
    accountsStore = FakeProviderAccountsStore();
    await pumpScreen(tester);
    final l10n = l10nOf(tester);
    expect(
      find.byKey(const ValueKey<String>('generation-provider-banner')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationErrorProviderNotConfigured),
      findsOneWidget,
    );

    await attachTextFile(tester);
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    expect(runner.runCalls, 0);
    expect(find.text(l10n.generationErrorProviderNotConfigured), findsWidgets);
  });

  testWidgets('прогресс и отмена: текст фрагмента и отмена токена', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.pending = Completer<GenerationRunResult>();
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pump();

    runner.lastProgress!(
      const GenerationProgress(
        phase: GenerationProgressPhase.sending,
        chunkIndex: 1,
        chunkCount: 3,
      ),
    );
    await tester.pump();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationProgressSending(1, 3)), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-cancel')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey<String>('generation-cancel')));
    await tester.pump();
    expect(runner.lastCancellation, isNotNull);
    expect(runner.lastCancellation!.isCancelled, isTrue);

    runner.pending!.complete(
      const GenerationRunResult(
        jobId: 'job-1',
        status: GenerationJobStatus.cancelled,
        cards: <GeneratedCard>[],
        failures: <GenerationChunkFailure>[],
        tokensUsed: 0,
        estimatedTokens: 10,
        duplicatesRemoved: 0,
        chunkCount: 0,
        cancelled: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.generationCancelled), findsOneWidget);
  });

  testWidgets('ошибка генерации — строка ARB без сырых деталей', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.error = const GenerationException(
      GenerationErrorCode.invalidApiKey,
      details: 'raw-provider-detail',
    );
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationErrorInvalidApiKey), findsOneWidget);
    expect(find.textContaining('raw-provider-detail'), findsNothing);
  });

  testWidgets('сбой локального хранилища — причина вместо общей строки', (
    tester,
  ) async {
    // Итерация «Диагностика и фикс пайплайна генерации»: SQLITE_READONLY и
    // сырые исключения drift больше не маскируются строкой «Не удалось
    // получить карточки».
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.error = const GenerationException(
      GenerationErrorCode.storageUnavailable,
      details: 'save generation_jobs: SqliteException(8)',
    );
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationErrorStorageUnavailable), findsOneWidget);
    expect(find.text(l10n.generationErrorGeneric), findsNothing);
    expect(find.textContaining('SqliteException'), findsNothing);
  });

  testWidgets('сырое исключение хранилища в catch-all — та же причина', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.error = Exception(
      'SqliteException(8): attempt to write a readonly database',
    );
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationErrorStorageUnavailable), findsOneWidget);
    expect(find.text(l10n.generationErrorGeneric), findsNothing);
    expect(find.textContaining('readonly database'), findsNothing);
  });

  testWidgets('прочее непредвиденное исключение — общая строка ARB', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.error = StateError('внутренний сбой проводки');
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationErrorGeneric), findsOneWidget);
    expect(find.textContaining('внутренний сбой'), findsNothing);
  });

  testWidgets('целевая колода: имя показывается, поле имени скрыто', (
    tester,
  ) async {
    deckRepository = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-1', name: 'Моя колода', totalCards: 5),
      ],
    );
    await pumpScreen(tester, deckId: 'deck-1');
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationTargetDeck('Моя колода')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-deck-name')),
      findsNothing,
    );
  });

  testWidgets('все фрагменты упали: предпросмотр с ошибками и повтором', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.result = GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.error,
      cards: const <GeneratedCard>[],
      failures: <GenerationChunkFailure>[
        GenerationChunkFailure(
          chunkIndex: 1,
          code: GenerationErrorCode.network,
          materialsText: 'материал',
          limit: 20,
        ),
      ],
      tokensUsed: 0,
      estimatedTokens: 10,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationPreviewTitle), findsOneWidget);
    expect(find.text(l10n.generationFailuresTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-retry-failed')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationErrorEmptyResponse), findsNothing);
  });

  testWidgets('все карточки — дубли: сообщение о дублях, не пустой ответ', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.result = const GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: <GeneratedCard>[],
      failures: <GenerationChunkFailure>[],
      tokensUsed: 10,
      estimatedTokens: 10,
      duplicatesRemoved: 2,
      chunkCount: 1,
      cancelled: false,
    );
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationDuplicatesRemoved(2)), findsOneWidget);
    expect(find.text(l10n.generationErrorEmptyResponse), findsNothing);
    expect(find.text(l10n.generationPreviewTitle), findsNothing);
  });

  testWidgets(
    'модель вернула валидный пустой массив: понятное сообщение о материалах',
    (tester) async {
      await pumpScreen(tester);
      await attachTextFile(tester);
      // status=done + ноль карточек: модель ответила по схеме пустым списком
      // (пустой бланк/скан в материалах), это не пустой ответ провайдера.
      runner.result = resultWith(const <GeneratedCard>[]);
      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();

      final l10n = l10nOf(tester);
      expect(find.text(l10n.generationNoCardsFound), findsOneWidget);
      expect(find.text(l10n.generationErrorEmptyResponse), findsNothing);
      expect(find.text(l10n.generationPreviewTitle), findsNothing);
    },
  );

  testWidgets('пока файл парсится, кнопка генерации недоступна', (
    tester,
  ) async {
    gateway.readCompleter = Completer<Uint8List>();
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 30,
      ),
    ];
    await pumpScreen(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pump();

    FilledButton start = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('generation-start')),
    );
    expect(start.onPressed, isNull);

    gateway.readCompleter!.complete(
      Uint8List.fromList(utf8.encode('Материал лекции')),
    );
    await tester.pumpAndSettle();
    start = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('generation-start')),
    );
    expect(start.onPressed, isNotNull);
  });

  testWidgets('ошибка чтения ключей: сообщение ARB и повтор', (tester) async {
    keyStore.readError = StateError('secure storage down');
    await pumpScreen(tester);
    final l10n = l10nOf(tester);
    expect(find.text(l10n.settingsLoadError), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-config-retry')),
      findsOneWidget,
    );

    keyStore.readError = null;
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-config-retry')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
      findsOneWidget,
    );
  });

  testWidgets('системный Back во время генерации: подтверждение и отмена', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.pending = Completer<GenerationRunResult>();
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pump();

    // Находка N1: выход во время работы не молчит — сначала подтверждение.
    // Идёт индикатор прогресса (бесконечная анимация) — pump, не pumpAndSettle.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.text(l10nOf(tester).generationExitRunningTitle),
      findsOneWidget,
    );
    expect(
      runner.lastCancellation,
      anyOf(isNull, predicate((dynamic c) => !c.isCancelled)),
      reason: 'до подтверждения генерация продолжается',
    );

    // Безопасное действие — продолжить генерацию.
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-exit-stay')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(GenerationScreen), findsOneWidget);

    // Повторный выход + «Остановить и выйти» отменяет запрос.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-exit-stop')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(runner.lastCancellation, isNotNull);
    expect(runner.lastCancellation!.isCancelled, isTrue);

    runner.pending!.complete(
      const GenerationRunResult(
        jobId: 'job-1',
        status: GenerationJobStatus.cancelled,
        cards: <GeneratedCard>[],
        failures: <GenerationChunkFailure>[],
        tokensUsed: 0,
        estimatedTokens: 10,
        duplicatesRemoved: 0,
        chunkCount: 0,
        cancelled: true,
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets(
    'картинка: статус «Изображение», подтверждённо без Vision — ошибка',
    (tester) async {
      // 7.18.3 §4: блокирует только **подтверждённое** отсутствие поддержки.
      accountsStore.accounts = ProviderAccounts.empty.withAccount(
        testProviderAccount(modelId: 'deepseek-chat')
            .copyWith(supportsVision: false, visionConfigured: true),
      );
      await pumpScreen(tester);
      await attachImageFile(tester);
      final l10n = l10nOf(tester);
      expect(find.text(l10n.generationFileImage), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();
      expect(runner.runCalls, 0);
      expect(find.text(l10n.generationErrorVisionUnsupported), findsOneWidget);
    },
  );

  testWidgets('неизвестный Vision: запуск не блокируется, есть предупреждение', (
    tester,
  ) async {
    // Legacy-модель каталога без подтверждённой даты: «нет изображений» —
    // допущение приложения, а не подтверждённый факт. Запуск разрешён,
    // изображение уходит, в плане — предупреждение о неизвестной совместимости.
    await pumpScreen(tester);
    await attachImageFile(tester);
    final l10n = l10nOf(tester);
    runner.result = resultWith(<GeneratedCard>[
      const GeneratedCard(
        front: 'Вопрос',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ]);

    expect(
      find.text(l10n.generationPlanVisionUnconfirmed),
      findsOneWidget,
      reason: 'неизвестность показывается предупреждением, а не запретом',
    );
    expect(
      find.text(l10n.generationErrorVisionUnsupported),
      findsNothing,
      reason: 'нельзя утверждать, что модель не поддерживает изображения',
    );

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    expect(runner.runCalls, 1);
    expect(runner.lastRequest!.images, hasLength(1));
    expect(
      runner.lastRequest!.account.supportsVision,
      isTrue,
      reason: 'попытка отправки разрешена при неизвестной поддержке',
    );
  });

  testWidgets('картинка + модель Vision: уходит в GenerationRunRequest', (
    tester,
  ) async {
    accountsStore.accounts = ProviderAccounts.empty.withAccount(
      testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
    );
    keyStore.keys['openai'] = 'sk-openai';
    await pumpScreen(tester);
    await attachImageFile(tester);
    runner.result = resultWith(<GeneratedCard>[
      const GeneratedCard(
        front: 'Вопрос',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ]);

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    expect(runner.runCalls, 1);
    expect(runner.lastRequest!.images, hasLength(1));
    expect(runner.lastRequest!.images.single.fileName, 'схема.png');
    expect(runner.lastRequest!.documents, isEmpty);
    expect(runner.lastRequest!.deckName, 'схема');
  });

  testWidgets('PDF-скан: статус файла показывает выбранные страницы', (
    tester,
  ) async {
    // ADR-062: скан — не «весь файл», а несколько выбранных страниц. Пользователь
    // должен видеть, что именно уйдёт модели, иначе «3 карточки из 300 страниц»
    // выглядят как поломка.
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/учебник.pdf',
        name: 'учебник.pdf',
        sizeBytes: 8,
      ),
    ];
    gateway.bytesByPath['/tmp/учебник.pdf'] = Uint8List.fromList(<int>[
      0x25,
      0x50,
      0x44,
      0x46,
      0x2D,
      0x31,
      0x2E,
      0x37,
    ]);
    await pumpScreen(
      tester,
      parsingService: FileParsingService(
        parsers: <DocumentParser>[const _ScannedPdfParser()],
        isolateRunner: inlineIsolate,
        pdfScanPages: _FakePdfScanRenderer(
          pageCount: 2,
          totalPages: 5,
          pageNumbers: <int>[2, 4],
        ),
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();

    final l10n = l10nOf(tester);
    expect(
      find.text(l10n.generationFilePdfPagesSelected('2, 4', 5)),
      findsOneWidget,
    );
    expect(find.text(l10n.generationFilePdfPages), findsNothing);
  });

  testWidgets('PDF-скан: статус, без Vision — понятная ошибка', (tester) async {
    // Подтверждённое отсутствие Vision (пользовательская настройка) — запуск
    // блокируется; неизвестность обрабатывается отдельным тестом.
    accountsStore.accounts = ProviderAccounts.empty.withAccount(
      testProviderAccount(modelId: 'deepseek-chat')
          .copyWith(supportsVision: false, visionConfigured: true),
    );
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/скан.pdf',
        name: 'скан.pdf',
        sizeBytes: 8,
      ),
    ];
    gateway.bytesByPath['/tmp/скан.pdf'] = Uint8List.fromList(<int>[
      0x25,
      0x50,
      0x44,
      0x46,
      0x2D,
      0x31,
      0x2E,
      0x37,
    ]);
    await pumpScreen(
      tester,
      parsingService: FileParsingService(
        parsers: <DocumentParser>[const _ScannedPdfParser()],
        isolateRunner: inlineIsolate,
        pdfScanPages: _FakePdfScanRenderer(error: StateError('PDFium')),
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationFileScannedPdf), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();
    expect(runner.runCalls, 0);
    expect(
      find.text(l10n.generationErrorFileWithoutTextAndVision),
      findsOneWidget,
    );
  });

  group('PDF-скан → PNG-страницы (итерация 7.9)', () {
    Future<void> attachScan(
      WidgetTester tester, {
      String name = 'скан.pdf',
      int pageCount = 3,
    }) async {
      gateway.picked = <PickedDocument>[
        PickedDocument(path: '/tmp/$name', name: name, sizeBytes: 8),
      ];
      gateway.bytesByPath['/tmp/$name'] = Uint8List.fromList(<int>[
        0x25,
        0x50,
        0x44,
        0x46,
        0x2D,
        0x31,
        0x2E,
        0x37,
      ]);
      await pumpScreen(
        tester,
        parsingService: FileParsingService(
          parsers: <DocumentParser>[const _ShortTextPdfParser()],
          isolateRunner: inlineIsolate,
          pdfScanPages: _FakePdfScanRenderer(pageCount: pageCount),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('generation-attach-zone')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('Vision: страницы уходят одним запросом как PNG', (
      tester,
    ) async {
      accountsStore.accounts = ProviderAccounts.empty.withAccount(
        testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      );
      keyStore.keys['openai'] = 'sk-openai';
      await attachScan(tester);
      final l10n = l10nOf(tester);
      expect(find.text(l10n.generationFilePdfPages), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();

      expect(runner.runCalls, 1);
      final attachments = runner.lastRequest!.images;
      expect(attachments, hasLength(3));
      expect(attachments.map((attachment) => attachment.pageNumber), <int>[
        1,
        2,
        3,
      ]);
      expect(
        attachments.map((attachment) => attachment.groupKey).toSet(),
        <String>{'/tmp/скан.pdf'},
        reason: 'Страницы одного PDF — один фрагмент запроса',
      );
      for (final attachment in attachments) {
        expect(attachment.mediaType, AttachmentMediaType.png);
        expect(
          hasValidAttachmentSignature(
            AttachmentMediaType.png,
            attachment.bytes,
          ),
          isTrue,
        );
        expect(attachment.isPdfPage, isTrue);
        expect(attachment.fileName, 'скан.pdf');
      }
      expect(runner.lastRequest!.documents, isEmpty);
    });

    testWidgets('без Vision — понятная ошибка и запрос не отправлен', (
      tester,
    ) async {
      accountsStore.accounts = ProviderAccounts.empty.withAccount(
        testProviderAccount(modelId: 'deepseek-chat')
            .copyWith(supportsVision: false, visionConfigured: true),
      );
      keyStore.keys['deepseek'] = 'sk-deepseek';
      await attachScan(tester);
      final l10n = l10nOf(tester);

      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();

      expect(runner.runCalls, 0);
      expect(
        find.text(l10n.generationErrorPdfScanVisionRequired),
        findsOneWidget,
      );
    });

    testWidgets('рендер не удался — fallback на PDF и понятная ошибка', (
      tester,
    ) async {
      accountsStore.accounts = ProviderAccounts.empty.withAccount(
        testProviderAccount(modelId: 'deepseek-chat')
            .copyWith(supportsVision: false, visionConfigured: true),
      );
      gateway.picked = <PickedDocument>[
        const PickedDocument(
          path: '/tmp/битый.pdf',
          name: 'битый.pdf',
          sizeBytes: 8,
        ),
      ];
      gateway.bytesByPath['/tmp/битый.pdf'] = Uint8List.fromList(<int>[
        0x25,
        0x50,
        0x44,
        0x46,
        0x2D,
        0x31,
        0x2E,
        0x37,
      ]);
      await pumpScreen(
        tester,
        parsingService: FileParsingService(
          parsers: <DocumentParser>[const _ShortTextPdfParser()],
          isolateRunner: inlineIsolate,
          pdfScanPages: _FakePdfScanRenderer(error: StateError('PDFium')),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('generation-attach-zone')),
      );
      await tester.pumpAndSettle();
      final l10n = l10nOf(tester);

      expect(find.text(l10n.generationFileScannedPdf), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();
      expect(runner.runCalls, 0);
      expect(
        find.text(l10n.generationErrorFileWithoutTextAndVision),
        findsOneWidget,
      );
    });
  });

  // TASK 03, L132: числовое поле количества карточек и предпросмотр плана.
  testWidgets('числовое поле карточек передаёт requestedCards в запрос', (
    tester,
  ) async {
    runner.result = resultWith(<GeneratedCard>[
      const GeneratedCard(
        front: 'Вопрос',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ]);
    await pumpScreen(tester);
    await attachTextFile(tester);
    final Finder countField = find.byKey(
      const ValueKey<String>('generation-cards-count'),
    );
    await tester.scrollUntilVisible(
      countField,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(countField, '37');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    expect(runner.runCalls, 1);
    expect(runner.lastRequest!.requestedCards, 37);
  });

  testWidgets('числовое поле: ноль — ошибка валидации, запуска нет', (
    tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    final Finder countField = find.byKey(
      const ValueKey<String>('generation-cards-count'),
    );
    await tester.scrollUntilVisible(
      countField,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(countField, '0');
    await tester.pump();
    final l10n = l10nOf(tester);
    expect(find.text(l10n.generationCardsCountInvalid), findsOneWidget);
    expect(runner.runCalls, 0);
  });

  testWidgets(
    'предпросмотр плана показывает заказ и ёмкость материала (7.20)',
    (tester) async {
      await pumpScreen(tester);
      await attachTextFile(tester);
      final Finder countField = find.byKey(
        const ValueKey<String>('generation-cards-count'),
      );
      await tester.scrollUntilVisible(
        countField,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(countField, '1000');
      await tester.pump();
      final Finder preview = find.byKey(
        const ValueKey<String>('generation-plan-preview'),
      );
      await tester.scrollUntilVisible(
        preview,
        -300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(preview, findsOneWidget);
      // 7.20: заказ не подменяется вместимостью одного ответа — «в плане» ровно
      // запрошенное число, а ёмкость материала сообщается отдельно.
      expect(find.textContaining('запрошено — 1000'), findsOneWidget);
      expect(find.textContaining('в плане — 1000'), findsOneWidget);
      expect(find.textContaining('Запрошено: 1000 карточек'), findsOneWidget);
      expect(
        find.textContaining('Материала хватает примерно на'),
        findsOneWidget,
      );
      expect(find.textContaining('бюджета модели не хватает'), findsNothing);
      expect(
        find.textContaining('Запрошено 1000 карточек, план может выдать'),
        findsNothing,
      );
    },
  );

  testWidgets('предпросмотр и «Подробнее» используют лимиты из кэша discovery', (
    WidgetTester tester,
  ) async {
    final ProviderAccount account = testProviderAccount(
      modelId: 'deepseek-chat',
    );
    final ModelCapabilityRecord record = ModelCapabilityRecord(
      accountId: account.id,
      protocol: account.protocol,
      baseUrl: account.baseUrl,
      model: account.modelId,
      fetchedAt: DateTime.utc(2026, 11, 20),
      checkedAt: '2026-11-20',
      sourceRef: 'https://api.deepseek.com/models',
      limits: ModelLimits(
        // Лимит вывода из discovery: 1000 токенов. С каталожным значением
        // (8192) шесть карточек помещаются в один запрос, с кэшевым — в три.
        maxOutputTokens: Sourced<int>(
          1000,
          source: CapabilitySource.providerApi,
          sourceRef: 'https://api.deepseek.com/models',
        ),
      ),
    );
    final ModelCapabilityService service = ModelCapabilityService(
      dio: Dio(),
      readApiKey: (String id) async => null,
      cache: _MemoryCapabilityCache(record),
    );
    await pumpScreen(
      tester,
      extraOverrides: <Override>[
        modelCapabilityServiceProvider.overrideWithValue(service),
      ],
    );
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 30,
      ),
    ];
    // Ёмкость раздела должна позволять шесть карточек (вес/плотность ADR-040).
    final String lecture = List<String>.filled(
      400,
      'Фотосинтез — это процесс преобразования световой энергии.',
    ).join(' ');
    gateway.bytesByPath['/tmp/лекция.txt'] = Uint8List.fromList(
      utf8.encode(lecture),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('generation-cards-count')),
      '6',
    );
    await tester.pumpAndSettle();

    final Finder preview = find.byKey(
      const ValueKey<String>('generation-plan-preview'),
    );
    await tester.scrollUntilVisible(
      preview,
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    final String previewText = tester.widget<Text>(preview).data!;
    expect(previewText, contains('партий — 3'));

    final Finder details = find.byKey(
      const ValueKey<String>('generation-plan-details'),
    );
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('plan-detail-model')))
          .data,
      'deepseek-chat',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('plan-detail-batches')),
          )
          .data,
      '3',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('plan-detail-strategy')),
          )
          .data,
      // Кэшевый лимит вывода 1000 меньше минимальной партии: план честно
      // переходит во fragmented, хотя материал и уместился бы целиком.
      'документ делится на части',
    );
  });

  testWidgets('смена модели: «Подробнее» берёт лимиты выбранной модели', (
    WidgetTester tester,
  ) async {
    final ModelCapabilityService service = ModelCapabilityService(
      dio: Dio(),
      readApiKey: (String id) async => null,
      cache: _MemoryCapabilityCache(null),
    );
    await pumpScreen(
      tester,
      extraOverrides: <Override>[
        modelCapabilityServiceProvider.overrideWithValue(service),
      ],
    );
    final Finder modelField = find.byKey(
      const ValueKey<String>('generation-model-deepseek'),
    );
    await tester.ensureVisible(modelField);
    await tester.pumpAndSettle();
    await tester.tap(modelField, warnIfMissed: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('DeepSeek Flash').last);
    await tester.pumpAndSettle();

    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: '/tmp/лекция.txt',
        name: 'лекция.txt',
        sizeBytes: 30,
      ),
    ];
    final Finder attach = find.byKey(
      const ValueKey<String>('generation-attach-zone'),
    );
    await tester.ensureVisible(attach);
    await tester.pumpAndSettle();
    await tester.tap(attach);
    await tester.pumpAndSettle();
    final Finder details = find.byKey(
      const ValueKey<String>('generation-plan-details'),
    );
    await tester.ensureVisible(details);
    await tester.pumpAndSettle();
    await tester.tap(details);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // До исправления блок читал лимиты старого аккаунта (deepseek-chat, 128k)
    // и показывал «неизвестно»; выбранная модель — Flash с окном 1M.
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('plan-detail-model')))
          .data,
      'deepseek-flash',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('plan-detail-context')),
          )
          .data,
      contains('1 000 000'),
    );
  });

  testWidgets('явно заданный пользователем Vision не перекрывается каталогом', (
    WidgetTester tester,
  ) async {
    // §3.10/ADR-039: у `supportsImageInput` есть источник, и источник
    // «пользователь» приоритетнее каталога. Каталог для `deepseek-chat`
    // (legacy-имя) говорит «без Vision», пользователь включил его вручную.
    accountsStore.accounts = ProviderAccounts.empty.withAccount(
      testProviderAccount(modelId: 'deepseek-chat')
          .copyWith(supportsVision: true, visionConfigured: true),
    );
    keyStore.keys['deepseek'] = 'sk-deepseek';
    await pumpScreen(tester);
    await attachImageFile(tester);
    runner.result = resultWith(<GeneratedCard>[
      const GeneratedCard(
        front: 'Вопрос',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ]);

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    expect(
      runner.runCalls,
      1,
      reason: 'пользовательская настройка Vision должна разрешить отправку',
    );
    expect(runner.lastRequest!.account.supportsVision, isTrue);
    expect(runner.lastRequest!.account.visionConfigured, isTrue);
  });

  // TASK 04, часть 4: «запрошено 50, получено 32» больше не выглядит как
  // полный успех. Диалог показывает числа и причину, и только по «Продолжить»
  // открывается предпросмотр.
  group('честный недобор карточек', () {
    GenerationRunResult shortfallResult({
      int requested = 5,
      int created = 3,
      int truncatedChunks = 1,
      int salvaged = 2,
    }) {
      return GenerationRunResult(
        jobId: 'job-shortfall',
        status: GenerationJobStatus.partial,
        cards: <GeneratedCard>[
          for (var index = 0; index < created; index++)
            GeneratedCard(
              front: 'Вопрос $index',
              back: 'Ответ $index',
              cardType: CardType.basic,
            ),
        ],
        failures: const <GenerationChunkFailure>[],
        tokensUsed: 42,
        estimatedTokens: 100,
        duplicatesRemoved: 0,
        chunkCount: 1,
        cancelled: false,
        plan: testPlanFromChunks(<GenerationChunk>[
          GenerationChunk(
            index: 1,
            materialsText: 'материал',
            sourceFiles: const <String>['лекция.txt'],
            limit: requested,
          ),
        ], requestedCards: requested),
        truncatedChunks: truncatedChunks,
        salvagedCards: salvaged,
      );
    }

    testWidgets('обрыв по лимиту: диалог «Продолжить?» с числами', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester);
      await attachTextFile(tester);
      runner.result = shortfallResult();
      final l10n = l10nOf(tester);

      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('generation-shortfall-message')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.generationShortfallContext(5, 3)),
        findsOneWidget,
        reason: 'причина — обрыв ответа по лимиту контекста',
      );
      expect(find.text(l10n.generationShortfallTitle), findsOneWidget);
      expect(
        find.text(l10n.generationPreviewTitle),
        findsNothing,
        reason: 'без подтверждения предпросмотр не открывается',
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('generation-shortfall-continue')),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.generationPreviewTitle), findsOneWidget);
    });

    testWidgets('отмена: остаёмся на экране генерации, предпросмотра нет', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester);
      await attachTextFile(tester);
      runner.result = shortfallResult();
      final l10n = l10nOf(tester);

      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('generation-shortfall-cancel')),
      );
      await tester.pumpAndSettle();

      expect(find.text(l10n.generationPreviewTitle), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('generation-start')),
        findsOneWidget,
        reason: 'экран генерации остаётся доступным',
      );
    });

    testWidgets('полный заказ: диалога недобора нет', (
      WidgetTester tester,
    ) async {
      await pumpScreen(tester);
      await attachTextFile(tester);
      runner.result = shortfallResult(created: 5, truncatedChunks: 0);
      final l10n = l10nOf(tester);

      await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('generation-shortfall-message')),
        findsNothing,
      );
      expect(find.text(l10n.generationPreviewTitle), findsOneWidget);
    });
  });

  testWidgets('ambiguous: диалог уточнения, предпросмотр не открыт', (
    WidgetTester tester,
  ) async {
    await pumpScreen(tester);
    await attachTextFile(tester);
    runner.error = const AmbiguousWishesException();
    final l10n = l10nOf(tester);

    await tester.tap(find.byKey(const ValueKey<String>('generation-start')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('generation-wishes-ambiguous-message')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationErrorWishesAmbiguous), findsOneWidget);
    expect(
      find.text(l10n.generationPreviewTitle),
      findsNothing,
      reason: 'весь документ молча не генерируется',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-wishes-ambiguous-refine')),
    );
    await tester.pumpAndSettle();
    final TextField wishes = tester.widget<TextField>(
      find.byKey(const ValueKey<String>('generation-wishes')),
    );
    expect(
      wishes.focusNode?.hasFocus,
      isTrue,
      reason: 'диалог возвращает фокус в поле пожеланий',
    );
  });

  testWidgets('кнопка диагностики открывает журнал генерации', (
    WidgetTester tester,
  ) async {
    await pumpScreen(tester);
    final l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-diagnostics')),
    );
    await tester.pumpAndSettle();

    expect(find.text(l10n.generationDiagnosticsTitle), findsOneWidget);
  });
}

/// Парсер PDF, который всегда сообщает «скан» (проводка UI, итерация 7.8).
class _ScannedPdfParser implements DocumentParser {
  const _ScannedPdfParser();

  @override
  DocumentFormat get format => DocumentFormat.pdf;

  @override
  Future<ParsedDocument> parse(
    Uint8List bytes, {
    required String fileName,
  }) async {
    throw const ParserException(
      ParserErrorCode.scannedPdf,
      details: 'тестовый скан',
    );
  }
}

/// PDF, из которого извлёкся почти пустой текст (< 50 символов).
class _ShortTextPdfParser implements DocumentParser {
  const _ShortTextPdfParser();

  @override
  DocumentFormat get format => DocumentFormat.pdf;

  @override
  Future<ParsedDocument> parse(
    Uint8List bytes, {
    required String fileName,
  }) async {
    const String text = '1';
    return ParsedDocument(
      format: DocumentFormat.pdf,
      fileName: fileName,
      text: text,
      sections: const <ParsedSection>[ParsedSection(start: 0, end: 1)],
    );
  }
}

/// Фейковый разбор PDF-скана для widget-тестов экрана генерации (ADR-037).
class _FakePdfScanRenderer extends PdfScanPageExtractor {
  _FakePdfScanRenderer({
    this.pageCount = 3,
    this.error,
    this.totalPages = 0,
    this.pageNumbers = const <int>[],
  });

  final int pageCount;
  final Object? error;

  /// Сколько всего страниц в PDF: статус файла показывает выбор (ADR-062).
  final int totalPages;

  /// Какие страницы выбраны (1-based); пусто — берутся первые [pageCount].
  final List<int> pageNumbers;

  static final Uint8List _png = Uint8List.fromList(<int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0,
    0,
    0,
  ]);

  @override
  Future<PdfScanDocument> extract(
    Uint8List bytes, {
    required String fileName,
    int? maxPages,
    int? maxCandidates,
    String? cacheDirectory,
  }) async {
    if (error != null) throw error!;
    final List<int> numbers = pageNumbers.isEmpty
        ? <int>[for (var index = 0; index < pageCount; index++) index + 1]
        : pageNumbers;
    return PdfScanDocument(
      fileName: fileName,
      totalPages: totalPages,
      pages: <PdfScanPage>[
        for (final int number in numbers)
          PdfScanPage(pageNumber: number, bytes: _png, width: 2, height: 2),
      ],
    );
  }
}
