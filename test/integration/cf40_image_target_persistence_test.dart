// CF-40 (P2): сохранение результата Replace/Delete изображения в предпросмотре.
//
// Тест проходит production-цепочку до реального persistence:
// предпросмотр → действие с изображением → `GenerationCardStore` (реальный
// `DriftGenerationCardStore` + `MediaStore` на файловой системе) → повторное
// чтение через `DriftCardRepository`/`DriftCardMediaRepository`.
//
// Контракт: меняется только целевая карточка; соседние карточки сохраняют текст,
// поля и байты изображений; у удалённой карточки нет ссылок на файлы.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;
import 'package:path/path.dart' as p;

import 'package:tezo/data/cards/drift_card_media_repository.dart';
import 'package:tezo/data/cards/drift_card_repository.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/db/database_opener.dart';
import 'package:tezo/data/transfer/media_store.dart';
import 'package:tezo/domain/cards/card.dart' as domain;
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

import '../helpers/generation_fakes.dart';
import '../helpers/pump_app.dart';

void main() {
  // Те же три PNG, что в widget-тесте CF-40: A/B/C отличимы по байтам.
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

  late AppDatabase database;
  late Directory mediaRoot;
  late MediaStore mediaStore;
  late FakeDocumentGateway gateway;

  /// Дополнительный каталог файловой БД теста перезапуска (удаляется после
  /// `database.close()`, иначе Windows держит файл открытым).
  Directory? extraBase;

  setUp(() {
    extraBase = null;
    database = AppDatabase.inMemory();
    mediaRoot = Directory.systemTemp.createTempSync('cardflow_cf40_media_');
    mediaStore = MediaStore(mediaRoot);
    gateway = FakeDocumentGateway();
  });

  tearDown(() async {
    await database.close();
    if (mediaRoot.existsSync()) mediaRoot.deleteSync(recursive: true);
    final Directory? base = extraBase;
    if (base != null && base.existsSync()) {
      try {
        base.deleteSync(recursive: true);
      } on FileSystemException {
        // Файловый дескриптор SQLite освобождается ОС асинхронно; каталог —
        // во временном каталоге теста, повторная попытка не влияет на данные.
        await Future<void>.delayed(const Duration(milliseconds: 200));
        if (base.existsSync()) base.deleteSync(recursive: true);
      }
    }
  });

  GeneratedCardImage image(String query, Uint8List bytes) {
    return makeCardImage(
      query: query,
      bytes: bytes,
      mediaType: AttachmentMediaType.png,
      sourceUrl: 'https://example.test/$query.png',
    );
  }

  List<GeneratedCard> abcCards() {
    return <GeneratedCard>[
      makeGeneratedCard(
        front: 'Вопрос A',
        back: 'Ответ A',
        hint: 'Подсказка A',
        tags: const <String>['тема', 'A'],
        sourceExcerpt: 'Цитата A',
        questionImages: <GeneratedCardImage>[image('IMAGE_A', pngA)],
      ),
      makeGeneratedCard(
        front: 'Вопрос B',
        back: 'Ответ B',
        hint: 'Подсказка B',
        tags: const <String>['тема', 'B'],
        sourceExcerpt: 'Цитата B',
        questionImages: <GeneratedCardImage>[image('IMAGE_B', pngB)],
        answerImages: <GeneratedCardImage>[image('ANSWER_B', pngB)],
      ),
      makeGeneratedCard(
        front: 'Вопрос C',
        back: 'Ответ C',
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
      deckName: 'Колода CF-40',
    );
  }

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-cf40-persist',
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
    // `generationCardStoreProvider` — production-проводка: реальные drift и
    // MediaStore (не подменяются).
    return <Override>[
      appDatabaseProvider.overrideWithValue(database),
      mediaStoreProvider.overrideWithValue(mediaStore),
      documentGatewayProvider.overrideWithValue(gateway),
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
    ];
  }

  Future<void> pumpPreview(
    WidgetTester tester,
    List<GeneratedCard> cards,
  ) async {
    tester.view.physicalSize = const Size(800, 900);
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
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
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

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  /// Импортирует все карточки в реальную БД.
  ///
  /// `DriftGenerationCardStore` пишет через фоновый drift-исполнитель и
  /// `MediaStore`; `runAsync` даёт реальному event loop завершить запись, а
  /// опрос БД делает ожидание детерминированным (без «магической» паузы).
  Future<void> importAll(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    final FilledButton button = tester.widget<FilledButton>(
      find.byKey(const ValueKey<String>('generation-preview-import-all')),
    );
    expect(button.onPressed, isNotNull, reason: 'импорт доступен');
    await tester.runAsync(() async {
      // Вызов обработчика (а не `tester.tap`) запускает `_import` в реальной
      // зоне `runAsync`: запись drift/MediaStore завершается настоящим event
      // loop, а fake-async зона widget-теста не блокирует транзакцию.
      button.onPressed!();
      for (var attempt = 0; attempt < 200; attempt++) {
        final List<DeckRow> decks = await database.select(database.decks).get();
        if (decks.isNotEmpty) {
          final List<domain.Card> rows = await DriftCardRepository(database)
              .cardsByDeck(decks.single.id);
          if (rows.length == 3) return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      throw StateError('Импорт в реальную БД не завершился за 4 секунды');
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<Map<String, domain.Card>> reloadCards() async {
    final DeckRow deck = (await database.select(database.decks).get()).single;
    final List<domain.Card> cards = await DriftCardRepository(database)
        .cardsByDeck(deck.id);
    return <String, domain.Card>{
      for (final domain.Card card in cards) card.front: card,
    };
  }

  Future<Map<String, Uint8List>> readMedia(domain.Card card) {
    return DriftCardMediaRepository(
      database,
      mediaStore,
    ).readMedia(card.mediaIds);
  }

  void expectCommonFields(domain.Card card, String suffix) {
    expect(card.back, 'Ответ $suffix');
    expect(card.hint, 'Подсказка $suffix');
    expect(card.tags, <String>['тема', suffix]);
    expect(card.sourceExcerpt, 'Цитата $suffix');
    expect(card.cardType, domain.CardType.basic);
  }

  testWidgets(
    'CF-40 persistence: удаление картинки карточки B сохраняется в БД',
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
      await importAll(tester);

      // Чтение БД и файлов — реальный ввод-вывод: в widget-тесте он идёт в
      // `runAsync`, иначе fake-async зона не даёт futures завершиться.
      await tester.runAsync(() async {
        final Map<String, domain.Card> cards = await reloadCards();
        expect(
          cards.keys,
          containsAll(<String>['Вопрос A', 'Вопрос B', 'Вопрос C']),
        );
        for (final String suffix in <String>['A', 'B', 'C']) {
          expectCommonFields(cards['Вопрос $suffix']!, suffix);
        }

        // Повторное чтение (как после перезапуска/переоткрытия экрана колоды).
        final Map<String, Uint8List> media = <String, Uint8List>{};
        for (final domain.Card card in cards.values) {
          media.addAll(await readMedia(card));
        }

        expect(cards['Вопрос A']!.questionMediaIds, hasLength(1));
        expect(cards['Вопрос B']!.questionMediaIds, isEmpty);
        expect(
          cards['Вопрос B']!.answerMediaIds,
          hasLength(1),
          reason: 'другая сторона той же карточки не тронута',
        );
        expect(cards['Вопрос C']!.questionMediaIds, hasLength(1));
        expect(media[cards['Вопрос A']!.questionMediaIds.single], pngA);
        expect(media[cards['Вопрос B']!.answerMediaIds.single], pngB);
        expect(media[cards['Вопрос C']!.questionMediaIds.single], pngC);
        expect(media, hasLength(3), reason: 'файлов ровно три — без сирот B');

        // Медиа-строки в БД соответствуют файлам, ссылок на удалённое нет.
        expect(await database.select(database.media).get(), hasLength(3));
        expect(await mediaStore.listMedia(), hasLength(3));
      });
    },
  );

  testWidgets(
    'CF-40 persistence: замена картинки карточки B сохраняется в БД',
    (WidgetTester tester) async {
      await pumpPreview(tester, abcCards());
      gateway.picked = <PickedDocument>[
        PickedDocument(
          path: 'C:/tmp/cf40/IMAGE_B_NEW.png',
          name: 'IMAGE_B_NEW.png',
          sizeBytes: pngNew.length,
        ),
      ];
      gateway.bytesByPath['C:/tmp/cf40/IMAGE_B_NEW.png'] = pngNew;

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
      await importAll(tester);

      await tester.runAsync(() async {
        final Map<String, domain.Card> cards = await reloadCards();
        for (final String suffix in <String>['A', 'B', 'C']) {
          expectCommonFields(cards['Вопрос $suffix']!, suffix);
        }

        final Map<String, Uint8List> mediaA = await readMedia(
          cards['Вопрос A']!,
        );
        final Map<String, Uint8List> mediaB = await readMedia(
          cards['Вопрос B']!,
        );
        final Map<String, Uint8List> mediaC = await readMedia(
          cards['Вопрос C']!,
        );

        // A и C побайтно те же, ссылки не изменились.
        expect(mediaA.values.single, pngA);
        expect(mediaC.values.single, pngC);
        expect(cards['Вопрос A']!.questionMediaIds, hasLength(1));
        expect(cards['Вопрос C']!.questionMediaIds, hasLength(1));

        // B: новое изображение вопроса, ответ не тронут.
        expect(cards['Вопрос B']!.questionMediaIds, hasLength(1));
        expect(mediaB[cards['Вопрос B']!.questionMediaIds.single], pngNew);
        expect(cards['Вопрос B']!.answerMediaIds, hasLength(1));
        expect(mediaB[cards['Вопрос B']!.answerMediaIds.single], pngB);

        expect(await database.select(database.media).get(), hasLength(4));
        expect(await mediaStore.listMedia(), hasLength(4));
      });
    },
  );

  testWidgets('CF-40 persistence: результат переживает перезапуск приложения', (
    WidgetTester tester,
  ) async {
    final Directory base = Directory.systemTemp.createTempSync(
      'cardflow_cf40_restart_',
    );
    extraBase = base;
    // Файловая БД приложения открывается как в production
    // (`<base>/cardflow/cardflow.sqlite`); MediaStore — тот же каталог.
    await tester.runAsync(() async {
      await database.close();
      database = await openAppDatabase(baseDirectory: base);
      mediaStore = MediaStore(Directory(p.join(base.path, 'cardflow')));
    });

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
    await importAll(tester);

    // «Перезапуск»: экран размонтирован, соединение закрыто, БД и файлы
    // открываются заново — как при следующем старте приложения.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await database.close();
      database = await openAppDatabase(baseDirectory: base);
      mediaStore = MediaStore(Directory(p.join(base.path, 'cardflow')));

      final Map<String, domain.Card> cards = await reloadCards();
      expect(
        cards.keys,
        containsAll(<String>['Вопрос A', 'Вопрос B', 'Вопрос C']),
      );
      expect(cards['Вопрос A']!.questionMediaIds, hasLength(1));
      expect(cards['Вопрос B']!.questionMediaIds, isEmpty);
      expect(cards['Вопрос B']!.answerMediaIds, hasLength(1));

      final Map<String, Uint8List> media = <String, Uint8List>{};
      for (final domain.Card card in cards.values) {
        media.addAll(await readMedia(card));
      }
      expect(
        media[cards['Вопрос A']!.questionMediaIds.single],
        pngA,
        reason: 'изображение A не потеряно и не подменено после перезапуска',
      );
      expect(media[cards['Вопрос B']!.answerMediaIds.single], pngB);
      expect(
        media[cards['Вопрос C']!.questionMediaIds.single],
        pngC,
        reason: 'изображение C не потеряно и не подменено после перезапуска',
      );
    });
  });
}
