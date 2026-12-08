import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/document_gateway.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/ui/cards/content/card_image_view.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../helpers/decks_fakes.dart';
import '../helpers/generation_fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/settings_fakes.dart';
import '../unit/api/parsers/fixtures/document_fixtures.dart';

/// GH-03 на уровне реального экрана: прикрепить методичку, попросить
/// «извлеки вопросы и ответы», получить предпросмотр с дословными парами.
///
/// Проводка — production P-путь (`GenerationPPathRunner`), база — in-memory;
/// модель обязана НЕ вызываться: extraction детерминирован.
Future<T> inlineIsolate<T>(Future<T> Function() task) => task();

void main() {
  testWidgets('экран генерации: extraction даёт дословные пары без модели', (
    WidgetTester tester,
  ) async {
    final AppDatabase db = AppDatabase.inMemory();
    addTearDown(db.close);
    final FakeDocumentGateway gateway = FakeDocumentGateway();
    final _NeverCalledCaller caller = _NeverCalledCaller();
    final GenerationPPathRunner path = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(db),
      clock: const _FixedClock(),
    );
    final GenerationRunner runner = PPathGenerationRunner(
      path: path,
      planStore: DriftGenerationPlanStore(db),
      jobIdFactory: () => 'ui-extraction',
    );
    final ProviderAccount account = testProviderAccount(
      presetId: 'deepseek',
      modelId: 'deepseek-chat',
    );
    final String text = <String>[
      'Лабораторная работа № 5. Электрические машины',
      '',
      'Вопросы к работе 5',
      '1. Что такое асинхронный двигатель?',
      '',
      'Ответы к работе 5',
      '1. Асинхронный двигатель — машина переменного тока.',
    ].join('\n');
    gateway.picked = <PickedDocument>[
      PickedDocument(
        path: '/tmp/lab5.txt',
        name: 'lab5.txt',
        sizeBytes: utf8.encode(text).length,
      ),
    ];
    gateway.bytesByPath['/tmp/lab5.txt'] = Uint8List.fromList(
      utf8.encode(text),
    );

    final List<Override> overrides = <Override>[
      appDatabaseProvider.overrideWithValue(db),
      generationRunnerProvider.overrideWithValue(runner),
      documentGatewayProvider.overrideWithValue(gateway),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: inlineIsolate),
      ),
      apiKeyStoreProvider.overrideWithValue(
        FakeApiKeyStore(<String, String>{account.id: 'sk-test'}),
      ),
      providerAccountsStoreProvider.overrideWithValue(
        FakeProviderAccountsStore(
          ProviderAccounts(accounts: <ProviderAccount>[account]),
        ),
      ),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
      appSettingsStoreProvider.overrideWithValue(
        FakeAppSettingsStore(settings: generationSettings()),
      ),
      effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
    ];

    await tester.pumpWidget(
      appWithHome(
        overrides: overrides,
        home: const GenerationScreen(deckId: null),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();

    final Finder wishes = find.byKey(
      const ValueKey<String>('generation-wishes'),
    );
    await tester.scrollUntilVisible(
      wishes,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(wishes, 'Извлеки вопросы и ответы дословно');
    await tester.pump();

    final Finder start = find.byKey(const ValueKey<String>('generation-start'));
    await tester.scrollUntilVisible(
      start,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(caller.calls, 0, reason: 'extraction не должен обращаться к модели');
    expect(find.byType(GenerationPreviewScreen), findsOneWidget);
    expect(
      find.textContaining('Что такое асинхронный двигатель?'),
      findsWidgets,
      reason: 'вопрос должен быть дословным',
    );
    expect(
      find.textContaining('Асинхронный двигатель — машина переменного тока.'),
      findsWidgets,
      reason: 'ответ должен быть дословным',
    );
  });

  testWidgets('экран генерации: изображение DOCX → предпросмотр с картинкой', (
    WidgetTester tester,
  ) async {
    final AppDatabase db = AppDatabase.inMemory();
    addTearDown(db.close);
    final FakeDocumentGateway gateway = FakeDocumentGateway();
    final _ImageCaller caller = _ImageCaller();
    final GenerationPPathRunner path = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(db),
      clock: const _FixedClock(),
    );
    final GenerationRunner runner = PPathGenerationRunner(
      path: path,
      planStore: DriftGenerationPlanStore(db),
      jobIdFactory: () => 'ui-image',
    );
    final ProviderAccount account = testProviderAccount(
      presetId: 'deepseek',
      modelId: 'deepseek-chat',
    );
    final Uint8List docx = buildDocxWithImage(
      paragraphs: <String>[
        'Электродвигатель преобразует электрическую энергию в механическую '
            'работу за счёт вращающегося магнитного поля статора.',
      ],
      imageBytes: pngFixture(width: 420, height: 320),
      caption: 'Схема электродвигателя',
    );
    gateway.picked = <PickedDocument>[
      PickedDocument(
        path: '/tmp/lab5.docx',
        name: 'lab5.docx',
        sizeBytes: docx.length,
      ),
    ];
    gateway.bytesByPath['/tmp/lab5.docx'] = docx;

    final List<Override> overrides = <Override>[
      appDatabaseProvider.overrideWithValue(db),
      generationRunnerProvider.overrideWithValue(runner),
      documentGatewayProvider.overrideWithValue(gateway),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: inlineIsolate),
      ),
      apiKeyStoreProvider.overrideWithValue(
        FakeApiKeyStore(<String, String>{account.id: 'sk-test'}),
      ),
      providerAccountsStoreProvider.overrideWithValue(
        FakeProviderAccountsStore(
          ProviderAccounts(accounts: <ProviderAccount>[account]),
        ),
      ),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
      appSettingsStoreProvider.overrideWithValue(
        FakeAppSettingsStore(settings: generationSettings()),
      ),
      effectiveAppSettingsProvider.overrideWithValue(generationSettings()),
    ];

    await tester.pumpWidget(
      appWithHome(
        overrides: overrides,
        home: const GenerationScreen(deckId: null),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-attach-zone')),
    );
    await tester.pumpAndSettle();
    final Finder start = find.byKey(const ValueKey<String>('generation-start'));
    await tester.scrollUntilVisible(
      start,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(start);
    await tester.pumpAndSettle();

    expect(caller.calls, 1);
    expect(find.byType(GenerationPreviewScreen), findsOneWidget);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(
      find.byType(CardImageView),
      findsWidgets,
      reason: 'картинка должна отрисоваться в карточке предпросмотра',
    );
    final GenerationPreviewScreen preview = tester
        .widget<GenerationPreviewScreen>(find.byType(GenerationPreviewScreen));
    expect(
      preview.result.cards.single.questionImages,
      isNotEmpty,
      reason: 'image_id должен разрешиться в байты для предпросмотра',
    );
    expect(preview.result.cards.single.questionImages.single.bytes, isNotEmpty);
  });
}

class _ImageCaller implements PayloadCardCaller {
  int calls = 0;

  @override
  String get promptVersion => 'test';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    calls++;
    const String excerpt =
        'Электродвигатель преобразует электрическую энергию в механическую '
        'работу за счёт вращающегося магнитного поля статора.';
    payloadSink?.call(<Map<String, Object?>>[
      <String, Object?>{
        'front': 'Какое устройство показано на рисунке?',
        'back': 'Электродвигатель, преобразующий энергию поля статора.',
        'card_type': 'basic',
        'source_excerpt': excerpt,
        'question_image_ids': <String>['img1'],
      },
    ], null);
    return const GenerationResult(
      provider: GenerationProvider.openai,
      model: 'deepseek-chat',
      promptVersion: 'test',
      cards: <GeneratedCard>[
        GeneratedCard(
          front: 'Какое устройство показано на рисунке?',
          back: 'Электродвигатель, преобразующий энергию поля статора.',
          cardType: CardType.basic,
        ),
      ],
      usage: TokenUsage(),
    );
  }
}

class _NeverCalledCaller implements PayloadCardCaller {
  int calls = 0;

  @override
  String get promptVersion => 'test';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    calls++;
    throw StateError('модель не должна вызываться при extraction');
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 8, 3);
}
