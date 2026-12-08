// CF-40 (P2): адресация операций замены и удаления изображений в предпросмотре.
//
// Дефект (найден в REDESIGN-30): `_PreviewSide` передаёт в обработчик индекс
// **изображения** (`onReplaceImage(question, imageIndex)`), а
// `GenerationPreviewScreen._replaceImage`/`_removeImage` трактуют этот аргумент
// как индекс **карточки** (`_cards[index]`). На карточке N>0 с картинкой 0
// действие молча правит карточку 0.
//
// Контракт CF-40: операция адресует карточку по стабильной идентичности
// (не по позиции в списке и не по индексу изображения); индекс изображения
// проверяется в пределах стороны карточки; устаревшая цель/позиция отменяет
// операцию, не изменяя данные; соседние карточки, их текст и поля сохраняются.
//
// Тесты воспроизводят production-цепочку: список → карточка N → изображение →
// действие → state → импорт (`GenerationCardStore`) — то есть реальную границу
// сохранения, а не внутренний helper.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/generation/document_gateway.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_failure_reason.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

/// Один вызов пикера, завершением которого управляет тест.
class _PickCall {
  _PickCall() : completer = Completer<List<PickedDocument>>();

  final Completer<List<PickedDocument>> completer;
}

/// Пикер/чтение файлов с управляемой асинхронностью.
///
/// `hold == false` — немедленный ответ (быстрый сценарий).
/// `hold == true` — каждый вызов ждёт собственный [Completer], чтобы
/// воспроизвести «две операции открыты, завершаются в обратном порядке» и
/// «пока пикер открыт, список карточек перестроился».
class _ScriptedDocumentGateway implements DocumentGateway {
  final Map<String, Uint8List> bytesByPath = <String, Uint8List>{};
  final List<List<PickedDocument>> queued = <List<PickedDocument>>[];
  final List<_PickCall> pendingCalls = <_PickCall>[];

  bool hold = false;
  Object? readError;

  int pickCalls = 0;
  int readCalls = 0;

  @override
  int get maxFileBytes => 25 * 1024 * 1024;

  @override
  Future<List<PickedDocument>> pickDocuments() {
    pickCalls++;
    if (!hold) {
      if (queued.isEmpty) {
        return Future<List<PickedDocument>>.value(<PickedDocument>[]);
      }
      return Future<List<PickedDocument>>.value(queued.removeAt(0));
    }
    final _PickCall call = _PickCall();
    pendingCalls.add(call);
    return call.completer.future;
  }

  @override
  Future<Uint8List> readDocument(PickedDocument document) async {
    readCalls++;
    if (readError != null) throw readError!;
    final Uint8List? bytes = bytesByPath[document.path];
    if (bytes != null) return bytes;
    return Uint8List.fromList(<int>[0, 0, 0]);
  }

  @override
  Future<void> releaseDocument(PickedDocument document) async {}
}

void main() {
  // Три разных PNG 8×8 (A — красный, B — зелёный, C — синий, NEW — жёлтый):
  // содержимое отличимо и в UI, и в payload импорта.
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

  late FakeGenerationRunner runner;
  late FakeGenerationCardStore store;
  late _ScriptedDocumentGateway gateway;

  setUp(() {
    runner = FakeGenerationRunner();
    store = FakeGenerationCardStore();
    gateway = _ScriptedDocumentGateway();
  });

  GeneratedCardImage image(String query, Uint8List bytes) {
    return makeCardImage(
      query: query,
      bytes: bytes,
      mediaType: AttachmentMediaType.png,
      sourceUrl: 'https://example.test/$query.png',
    );
  }

  GeneratedCard card({
    required String front,
    String? back,
    String? hint,
    List<String> tags = const <String>['тема'],
    String? sourceExcerpt,
    List<GeneratedCardImage> questionImages = const <GeneratedCardImage>[],
    List<GeneratedCardImage> answerImages = const <GeneratedCardImage>[],
  }) {
    return makeGeneratedCard(
      front: front,
      back: back ?? 'Ответ $front',
      hint: hint ?? 'Подсказка ${front.replaceFirst('Вопрос ', '')}',
      tags: tags,
      sourceExcerpt: sourceExcerpt,
      questionImages: questionImages,
      answerImages: answerImages,
    );
  }

  List<GeneratedCard> abcCards() {
    return <GeneratedCard>[
      card(
        front: 'Вопрос A',
        hint: 'Подсказка A',
        tags: const <String>['тема', 'A'],
        sourceExcerpt: 'Цитата A',
        questionImages: <GeneratedCardImage>[image('IMAGE_A', pngA)],
      ),
      card(
        front: 'Вопрос B',
        hint: 'Подсказка B',
        tags: const <String>['тема', 'B'],
        sourceExcerpt: 'Цитата B',
        questionImages: <GeneratedCardImage>[image('IMAGE_B', pngB)],
      ),
      card(
        front: 'Вопрос C',
        hint: 'Подсказка C',
        tags: const <String>['тема', 'C'],
        sourceExcerpt: 'Цитата C',
        questionImages: <GeneratedCardImage>[image('IMAGE_C', pngC)],
      ),
    ];
  }

  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  GenerationRunResult resultWith({
    required List<GeneratedCard> cards,
    List<GenerationChunkFailure> failures = const <GenerationChunkFailure>[],
  }) {
    return GenerationRunResult(
      jobId: 'job-cf40',
      status: failures.isEmpty
          ? GenerationJobStatus.done
          : GenerationJobStatus.partial,
      cards: cards,
      failures: failures,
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
      generationRunnerProvider.overrideWithValue(runner),
      generationCardStoreProvider.overrideWithValue(store),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    ];
  }

  Future<void> pumpPreview(
    WidgetTester tester,
    List<GeneratedCard> cards, {
    List<GenerationChunkFailure> failures = const <GenerationChunkFailure>[],
    Size size = const Size(800, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: GenerationPreviewScreen(
          request: request(),
          result: resultWith(cards: cards, failures: failures),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder listScrollable() {
    return find
        .descendant(
          of: find.byKey(const ValueKey<String>('generation-preview-list')),
          matching: find.byType(Scrollable),
        )
        .first;
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 240, scrollable: listScrollable());
    await tester.pumpAndSettle();
  }

  /// Нажимает действие и даёт асинхронной операции пикера завершиться.
  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  /// Импортирует все карточки и возвращает ровно тот payload, который
  /// production пишет в `GenerationCardStore` (граница сохранения).
  Future<List<GeneratedCard>> importAll(WidgetTester tester) async {
    // Сообщение о замене/добавлении — SnackBar с таймером: даём ему уйти,
    // чтобы он не перекрывал кнопку импорта.
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    await tester.pumpAndSettle();
    expect(store.importedCards, isNotEmpty, reason: 'импорт должен состояться');
    return store.importedCards.last;
  }

  void expectPayloadUntouched(
    List<GeneratedCard> payload, {
    required List<String> fronts,
    required List<String> keys,
  }) {
    expect(
      payload.map((GeneratedCard card) => card.front).toList(),
      fronts,
      reason: 'порядок и текст карточек не меняются',
    );
    for (var index = 0; index < payload.length; index++) {
      final GeneratedCard card = payload[index];
      expect(
        card.back,
        'Ответ ${fronts[index]}',
        reason: 'ответ карточки $index сохраняется',
      );
      expect(
        card.hint,
        'Подсказка ${fronts[index].replaceFirst('Вопрос ', '')}',
        reason: 'подсказка карточки $index сохраняется',
      );
      expect(card.tags, <String>[
        'тема',
        keys[index],
      ], reason: 'теги карточки $index сохраняются');
      expect(
        card.sourceExcerpt,
        'Цитата ${keys[index]}',
        reason: 'цитата источника карточки $index сохраняется',
      );
      expect(
        card.cardType,
        CardType.basic,
        reason: 'тип карточки $index сохраняется',
      );
    }
  }

  List<String> queriesOf(List<GeneratedCardImage> images) {
    return images
        .map((GeneratedCardImage image) => image.query)
        .toList(growable: false);
  }

  PickedDocument pickedImage(String name) {
    final String path = 'C:/tmp/cf40/$name';
    gateway.bytesByPath[path] = pngNew;
    return PickedDocument(path: path, name: name, sizeBytes: pngNew.length);
  }

  // --- RED A: замена на карточке N > 0 --------------------------------------

  testWidgets(
    'CF-40 RED A: замена изображения карточки 1 меняет только карточку 1',
    (WidgetTester tester) async {
      await pumpPreview(tester, abcCards());
      gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_B_NEW.png')]);

      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );
      await tapAndSettle(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );

      final AppLocalizations l10n = l10nOf(tester);
      expect(
        find.text(l10n.generationPreviewImageReplaced),
        findsOneWidget,
        reason: 'замена существующей картинки сообщает «заменена»',
      );

      final List<GeneratedCard> payload = await importAll(tester);
      expectPayloadUntouched(
        payload,
        fronts: <String>['Вопрос A', 'Вопрос B', 'Вопрос C'],
        keys: <String>['A', 'B', 'C'],
      );
      expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
      expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B_NEW.png']);
      expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
      expect(payload[0].answerImages, isEmpty);
      expect(payload[1].answerImages, isEmpty);
      expect(payload[2].answerImages, isEmpty);
    },
  );

  // --- RED B: удаление на карточке N > 0 ------------------------------------

  testWidgets(
    'CF-40 RED B: удаление изображения карточки 1 не трогает карточку 0',
    (WidgetTester tester) async {
      await pumpPreview(tester, abcCards());

      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-remove-question-1-0'),
        ),
      );
      await tapAndSettle(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-remove-question-1-0'),
        ),
      );

      final List<GeneratedCard> payload = await importAll(tester);
      expectPayloadUntouched(
        payload,
        fronts: <String>['Вопрос A', 'Вопрос B', 'Вопрос C'],
        keys: <String>['A', 'B', 'C'],
      );
      expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
      expect(payload[1].questionImages, isEmpty);
      expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
    },
  );

  // --- Матрица: карточка 0, средняя, последняя ------------------------------

  testWidgets('CF-40: замена у карточки 0 меняет только карточку 0', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, abcCards());
    gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_A_NEW.png')]);

    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-0-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-0-0'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A_NEW.png']);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
  });

  testWidgets('CF-40: замена у последней карточки меняет только её', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, abcCards());
    gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_C_NEW.png')]);

    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-2-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-2-0'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C_NEW.png']);
  });

  testWidgets('CF-40: удаление у карточки 0 не трогает соседей', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, abcCards());
    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-0-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-0-0'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(payload[0].questionImages, isEmpty);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
  });

  testWidgets('CF-40: удаление у последней карточки не трогает соседей', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, abcCards());
    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-2-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-2-0'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(payload[2].questionImages, isEmpty);
  });

  // --- Несколько изображений: индекс изображения ≠ индекс карточки ----------

  testWidgets('CF-40: второе изображение карточки 2 заменяется у карточки 2', (
    WidgetTester tester,
  ) async {
    final List<GeneratedCard> cards = abcCards();
    cards[2] = card(
      front: 'Вопрос C',
      hint: 'Подсказка C',
      tags: const <String>['тема', 'C'],
      sourceExcerpt: 'Цитата C',
      questionImages: <GeneratedCardImage>[
        image('IMAGE_C_1', pngC),
        image('IMAGE_C_2', pngA),
      ],
    );
    await pumpPreview(tester, cards);
    gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_C_2_NEW.png')]);

    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-2-1'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-2-1'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(queriesOf(payload[2].questionImages), <String>[
      'IMAGE_C_1',
      'IMAGE_C_2_NEW.png',
    ], reason: 'меняется ровно второе изображение целевой карточки');
  });

  testWidgets('CF-40: второе изображение карточки 2 удаляется у карточки 2', (
    WidgetTester tester,
  ) async {
    final List<GeneratedCard> cards = abcCards();
    cards[2] = card(
      front: 'Вопрос C',
      hint: 'Подсказка C',
      tags: const <String>['тема', 'C'],
      sourceExcerpt: 'Цитата C',
      questionImages: <GeneratedCardImage>[
        image('IMAGE_C_1', pngC),
        image('IMAGE_C_2', pngA),
      ],
    );
    await pumpPreview(tester, cards);
    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-2-1'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-2-1'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C_1']);
  });

  // --- Добавление (пустая сторона) -----------------------------------------

  testWidgets(
    'CF-40: добавление изображения к пустой стороне карточки 1 не трогает 0',
    (WidgetTester tester) async {
      await pumpPreview(tester, <GeneratedCard>[
        card(
          front: 'Вопрос A',
          tags: const <String>['тема', 'A'],
          sourceExcerpt: 'Цитата A',
        ),
        card(
          front: 'Вопрос B',
          tags: const <String>['тема', 'B'],
          sourceExcerpt: 'Цитата B',
        ),
        card(
          front: 'Вопрос C',
          tags: const <String>['тема', 'C'],
          sourceExcerpt: 'Цитата C',
        ),
      ]);
      gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_B_NEW.png')]);

      await scrollTo(
        tester,
        find.byKey(const ValueKey<String>('generation-preview-question-add-1')),
      );
      await tapAndSettle(
        tester,
        find.byKey(const ValueKey<String>('generation-preview-question-add-1')),
      );

      final AppLocalizations l10n = l10nOf(tester);
      expect(
        find.text(l10n.generationPreviewImageAdded),
        findsOneWidget,
        reason: 'добавление называется добавлением (P3-04)',
      );

      final List<GeneratedCard> payload = await importAll(tester);
      expect(payload[0].questionImages, isEmpty);
      expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B_NEW.png']);
      expect(payload[2].questionImages, isEmpty);
    },
  );

  // --- Независимость сторон вопроса и ответа --------------------------------

  testWidgets(
    'CF-40: замена ответного изображения карточки 1 не меняет вопрос',
    (WidgetTester tester) async {
      await pumpPreview(tester, <GeneratedCard>[
        card(
          front: 'Вопрос A',
          tags: const <String>['тема', 'A'],
          sourceExcerpt: 'Цитата A',
          answerImages: <GeneratedCardImage>[image('ANSWER_A', pngA)],
        ),
        card(
          front: 'Вопрос B',
          tags: const <String>['тема', 'B'],
          sourceExcerpt: 'Цитата B',
          answerImages: <GeneratedCardImage>[image('ANSWER_B', pngB)],
        ),
        card(
          front: 'Вопрос C',
          tags: const <String>['тема', 'C'],
          sourceExcerpt: 'Цитата C',
          answerImages: <GeneratedCardImage>[image('ANSWER_C', pngC)],
        ),
      ]);
      gateway.queued.add(<PickedDocument>[pickedImage('ANSWER_B_NEW.png')]);

      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-answer-1-0'),
        ),
      );
      await tapAndSettle(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-answer-1-0'),
        ),
      );

      final List<GeneratedCard> payload = await importAll(tester);
      expect(queriesOf(payload[0].answerImages), <String>['ANSWER_A']);
      expect(queriesOf(payload[1].answerImages), <String>['ANSWER_B_NEW.png']);
      expect(queriesOf(payload[2].answerImages), <String>['ANSWER_C']);
      for (final GeneratedCard card in payload) {
        expect(card.questionImages, isEmpty);
      }
    },
  );

  testWidgets(
    'CF-40: удаление ответного изображения карточки 1 не меняет вопрос',
    (WidgetTester tester) async {
      await pumpPreview(tester, <GeneratedCard>[
        card(
          front: 'Вопрос A',
          tags: const <String>['тема', 'A'],
          sourceExcerpt: 'Цитата A',
          answerImages: <GeneratedCardImage>[image('ANSWER_A', pngA)],
        ),
        card(
          front: 'Вопрос B',
          tags: const <String>['тема', 'B'],
          sourceExcerpt: 'Цитата B',
          answerImages: <GeneratedCardImage>[image('ANSWER_B', pngB)],
        ),
        card(
          front: 'Вопрос C',
          tags: const <String>['тема', 'C'],
          sourceExcerpt: 'Цитата C',
          answerImages: <GeneratedCardImage>[image('ANSWER_C', pngC)],
        ),
      ]);
      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-remove-answer-1-0'),
        ),
      );
      await tapAndSettle(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-remove-answer-1-0'),
        ),
      );

      final List<GeneratedCard> payload = await importAll(tester);
      expect(queriesOf(payload[0].answerImages), <String>['ANSWER_A']);
      expect(payload[1].answerImages, isEmpty);
      expect(queriesOf(payload[2].answerImages), <String>['ANSWER_C']);
      for (final GeneratedCard card in payload) {
        expect(card.questionImages, isEmpty);
      }
    },
  );

  // --- Отмена и ошибка ------------------------------------------------------

  testWidgets('CF-40: отмена выбора не меняет ни одну карточку', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, abcCards());
    // queued пуст → пикер вернул «отмену».
    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-1-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-1-0'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
  });

  testWidgets('CF-40: ошибка чтения файла не меняет ни одну карточку', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, abcCards());
    gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_B_NEW.png')]);
    gateway.readError = StateError('диск недоступен');

    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-1-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-1-0'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
    expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B']);
    expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
  });

  testWidgets(
    'CF-40: сбой сохранения не портит состояние, повторная попытка успешна',
    (WidgetTester tester) async {
      await pumpPreview(tester, abcCards());
      gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_B_NEW.png')]);

      // Сначала успешная замена в памяти.
      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );
      await tapAndSettle(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );
      expect(store.importedCards, isEmpty);

      // Сбой импорта (сохранения) не откатывает правку и не портит соседей.
      store.importError = StateError('нет места на диске');
      await tester.tap(
        find.byKey(const ValueKey<String>('generation-preview-import-all')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(store.importedCards, isEmpty, reason: 'упавший импорт не записал');

      // Повторная попытка после ошибки — та же целевая карточка.
      store.importError = null;
      final List<GeneratedCard> payload = await importAll(tester);
      expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
      expect(queriesOf(payload[1].questionImages), <String>['IMAGE_B_NEW.png']);
      expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
    },
  );

  testWidgets(
    'CF-40 async: две замены завершаются в обратном порядке — каждая в свою',
    (WidgetTester tester) async {
      await pumpPreview(tester, abcCards());
      gateway.hold = true;

      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );
      await tester.pump();
      expect(gateway.pendingCalls, hasLength(1));

      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-2-0'),
        ),
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-2-0'),
        ),
      );
      await tester.pump();
      expect(gateway.pendingCalls, hasLength(2));

      // Вторая операция завершается первой.
      gateway.bytesByPath['C:/tmp/cf40/CARD2.png'] = pngNew;
      gateway.pendingCalls[1].completer.complete(<PickedDocument>[
        PickedDocument(
          path: 'C:/tmp/cf40/CARD2.png',
          name: 'CARD2.png',
          sizeBytes: pngNew.length,
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      // Первая операция (карточка 1) — второй по времени.
      gateway.bytesByPath['C:/tmp/cf40/CARD1.png'] = pngNew;
      gateway.pendingCalls[0].completer.complete(<PickedDocument>[
        PickedDocument(
          path: 'C:/tmp/cf40/CARD1.png',
          name: 'CARD1.png',
          sizeBytes: pngNew.length,
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final List<GeneratedCard> payload = await importAll(tester);
      expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
      expect(queriesOf(payload[1].questionImages), <String>['CARD1.png']);
      expect(queriesOf(payload[2].questionImages), <String>['CARD2.png']);
    },
  );

  testWidgets(
    'CF-40 async: перестройка списка на карточках B/A/C — замена идёт в B',
    (WidgetTester tester) async {
      final List<GeneratedCard> cards = abcCards();
      final GenerationChunkFailure failure = GenerationChunkFailure(
        chunkIndex: 2,
        code: GenerationErrorCode.network,
        reason: GenerationFailureReason.network,
        materialsText: 'второй',
        limit: 10,
      );
      await pumpPreview(
        tester,
        cards,
        failures: <GenerationChunkFailure>[failure],
      );

      // Повтор «павших фрагментов» переставляет карточки: B теперь третья
      // в списке (индекс 2), а не вторая (индекс 1).
      runner.retryResult = resultWith(
        cards: <GeneratedCard>[cards[2], cards[0], cards[1]],
      );

      gateway.hold = true;
      await scrollTo(
        tester,
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );
      await tester.tap(
        find.byKey(
          const ValueKey<String>('generation-preview-replace-question-1-0'),
        ),
      );
      await tester.pump();
      expect(gateway.pendingCalls, hasLength(1));

      // Пока пикер открыт, список перестраивается (операция начата для B).
      await tester.tap(
        find.byKey(const ValueKey<String>('generation-preview-retry-failed')),
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(runner.retryCalls, 1);

      gateway.pendingCalls[0].completer.complete(<PickedDocument>[
        pickedImage('IMAGE_B_NEW.png'),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      final List<GeneratedCard> payload = await importAll(tester);
      // Полезная нагрузка сохраняет порядок результата повтора: C, A, B.
      expectPayloadUntouched(
        payload,
        fronts: <String>['Вопрос C', 'Вопрос A', 'Вопрос B'],
        keys: <String>['C', 'A', 'B'],
      );
      expect(queriesOf(payload[0].questionImages), <String>['IMAGE_C']);
      expect(queriesOf(payload[1].questionImages), <String>['IMAGE_A']);
      expect(
        queriesOf(payload[2].questionImages),
        <String>['IMAGE_B_NEW.png'],
        reason: 'замена применилась к карточке B, а не к текущему элементу [1]',
      );
    },
  );

  testWidgets('CF-40 async: устаревший индекс изображения отменяет замену', (
    WidgetTester tester,
  ) async {
    final List<GeneratedCard> cards = abcCards();
    cards[1] = card(
      front: 'Вопрос B',
      hint: 'Подсказка B',
      tags: const <String>['тема', 'B'],
      sourceExcerpt: 'Цитата B',
      questionImages: <GeneratedCardImage>[
        image('IMAGE_B_1', pngB),
        image('IMAGE_B_2', pngA),
      ],
    );
    await pumpPreview(tester, cards);
    gateway.hold = true;

    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-1-1'),
      ),
    );
    await tester.tap(
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-1-1'),
      ),
    );
    await tester.pump();
    expect(gateway.pendingCalls, hasLength(1));

    // Пока идёт выбор файла, пользователь удаляет это самое изображение.
    await tester.tap(
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-1-1'),
      ),
    );
    await tester.pumpAndSettle();

    // Пикер завершился, но позиции 1 больше нет — операция отменяется.
    gateway.pendingCalls[0].completer.complete(<PickedDocument>[
      pickedImage('IMAGE_B_2_NEW.png'),
    ]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload[0].questionImages), <String>['IMAGE_A']);
    expect(queriesOf(payload[1].questionImages), <String>[
      'IMAGE_B_1',
    ], reason: 'устаревшая позиция не дописывает картинку в конец');
    expect(queriesOf(payload[2].questionImages), <String>['IMAGE_C']);
  });

  // --- Списки разной длины --------------------------------------------------

  testWidgets('CF-40: список из одной карточки — замена и удаление работают', (
    WidgetTester tester,
  ) async {
    final GeneratedCard only = card(
      front: 'Вопрос A',
      hint: 'Подсказка A',
      tags: const <String>['тема', 'A'],
      sourceExcerpt: 'Цитата A',
      questionImages: <GeneratedCardImage>[image('IMAGE_A', pngA)],
    );
    await pumpPreview(tester, <GeneratedCard>[only]);
    gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_A_NEW.png')]);

    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-0-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-0-0'),
      ),
    );
    List<GeneratedCard> payload = await importAll(tester);
    expect(queriesOf(payload.single.questionImages), <String>[
      'IMAGE_A_NEW.png',
    ]);

    // Удаление в том же смонтированном экране: изображение уже одно новое.
    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-0-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-0-0'),
      ),
    );
    store.importedCards.clear();
    payload = await importAll(tester);
    expect(payload.single.questionImages, isEmpty);
  });

  testWidgets('CF-40: список из пяти карточек — операция у карточки 3', (
    WidgetTester tester,
  ) async {
    final List<GeneratedCard> cards = <GeneratedCard>[
      for (var index = 0; index < 5; index++)
        card(
          front: 'Вопрос $index',
          hint: 'Подсказка $index',
          tags: <String>['тема', '$index'],
          sourceExcerpt: 'Цитата $index',
          questionImages: <GeneratedCardImage>[image('IMAGE_$index', pngA)],
        ),
    ];
    await pumpPreview(tester, cards);
    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-3-0'),
      ),
    );
    await tapAndSettle(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-remove-question-3-0'),
      ),
    );

    final List<GeneratedCard> payload = await importAll(tester);
    for (var index = 0; index < 5; index++) {
      if (index == 3) {
        expect(payload[index].questionImages, isEmpty);
      } else {
        expect(queriesOf(payload[index].questionImages), <String>[
          'IMAGE_$index',
        ], reason: 'карточка $index не меняется');
      }
    }
  });

  testWidgets('CF-40: длинный список — операция у предпоследней карточки', (
    WidgetTester tester,
  ) async {
    final List<GeneratedCard> cards = <GeneratedCard>[
      for (var index = 0; index < 12; index++)
        card(
          front: 'Вопрос $index',
          hint: 'Подсказка $index',
          tags: <String>['тема', '$index'],
          sourceExcerpt: 'Цитата $index',
          questionImages: <GeneratedCardImage>[image('IMAGE_$index', pngA)],
        ),
    ];
    await pumpPreview(tester, cards, size: const Size(800, 900));
    final Finder target = find.byKey(
      const ValueKey<String>('generation-preview-replace-question-10-0'),
    );
    await scrollTo(tester, target);
    gateway.queued.add(<PickedDocument>[pickedImage('IMAGE_10_NEW.png')]);
    await tapAndSettle(tester, target);

    final List<GeneratedCard> payload = await importAll(tester);
    expect(payload, hasLength(12));
    for (var index = 0; index < 12; index++) {
      expect(queriesOf(payload[index].questionImages), <String>[
        index == 10 ? 'IMAGE_10_NEW.png' : 'IMAGE_$index',
      ], reason: 'карточка $index сохраняет своё изображение');
    }
  });
}
