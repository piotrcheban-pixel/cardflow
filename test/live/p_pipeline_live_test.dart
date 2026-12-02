// Живой прогон P-пайплайна на реальной методичке (платный, сеть).
//
// Финальная интеграция 2026-12-02: 50 карточек «Только Работа №5» из
// `test/fixtures/documents/lab_works_extract.txt` через **production-проводку**
// `GenerationV3PathRunner` → P-пайплайн (P1/P2 план, P4 цикл, P5 приёмка,
// P8 изображения, черновики и импорт в колоду).
//
// Запуск (по умолчанию skip, обычный `flutter test` и CI остаются офлайновыми):
//   $env:DEEPSEEK_API_KEY = ...
//   $env:CARDFLOW_LIVE_TESTS = '1'
//   $env:CARDFLOW_LIVE_MAX_COST_USD = '1.00'
//   $env:CARDFLOW_LIVE_MAX_REQUESTS = '40'
//   fvm flutter test --no-pub test/live/p_pipeline_live_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/card_generation_service.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/generation/generation_v3_path.dart';
import 'package:cardflow/api/generation/http_image_strategy_classifier.dart';
import 'package:cardflow/api/generation/image_stage_verifier.dart';
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/http/retry_policy.dart';
import 'package:cardflow/api/images/image_providers.dart';
import 'package:cardflow/api/images/image_search_service.dart';
import 'package:cardflow/api/parsers/txt_parser.dart';
import 'package:cardflow/api/providers/generation_adapters.dart';
import 'package:cardflow/data/cards/drift_card_repository.dart';
import 'package:cardflow/data/cards/media_garbage_collector.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_card_store.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/data/generation/drift_knowledge_map_cache.dart';
import 'package:cardflow/data/generation/image_stage_store.dart';
import 'package:cardflow/data/transfer/media_store.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_report.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/images/image_stage.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_preset.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import 'support/live_pricing.dart';
import 'support/live_test_config.dart';

/// Маркеры других работ методички (№1–№4 и общие указания).
const List<String> kForeignMarkers = <String>[
  'трансформатор',
  'резонанс',
  'автотрансформатор',
  'катушк',
  'конденсатор',
  'реостат',
  'выпрямител',
  'ёмкостн',
  'емкостн',
  'порядок составления отчета',
  'оформлени',
];

void main() {
  final Map<String, String> env = Platform.environment;
  final String? apiKey = env['DEEPSEEK_API_KEY'];
  final String? skipReason = liveDetailedTestsSkipReason(
    apiKey: apiKey,
    keyVariable: 'DEEPSEEK_API_KEY',
    environment: env,
  );
  final String baseUrl = env['DEEPSEEK_BASE_URL'] ?? 'https://api.deepseek.com';
  final String model = env['DEEPSEEK_MODEL'] ?? 'deepseek-flash';
  final double maxCostUsd =
      double.tryParse(env['CARDFLOW_LIVE_MAX_COST_USD'] ?? '') ?? 1.0;
  final int maxRequests =
      int.tryParse(env['CARDFLOW_LIVE_MAX_REQUESTS'] ?? '') ?? 40;

  test(
    'P-пайплайн: 50 карточек «Только Работа №5» на реальной методичке',
    () async {
      final Directory temp = Directory.systemTemp.createTempSync(
        'cardflow-live-p9-',
      );
      addTearDown(() async {
        if (await temp.exists()) await temp.delete(recursive: true);
      });
      final AppDatabase database = AppDatabase.inMemory();
      addTearDown(database.close);
      final MediaStore mediaStore = MediaStore(temp);

      final Uint8List bytes = File(
        'test/fixtures/documents/lab_works_extract.txt',
      ).readAsBytesSync();
      final ParsedDocument document = await const TxtParser().parse(
        bytes,
        fileName: 'lab_works_extract.txt',
      );

      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 300),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final ProviderAccount account = ProviderAccount.fromPreset(
        providerPresetById('deepseek')!,
        id: 'deepseek',
      ).copyWith(baseUrl: baseUrl, modelId: model);
      final GenerationHttpClient httpClient = GenerationHttpClient(
        dio: dio,
        retryPolicy: RetryPolicy(),
        diagnostics: const GenerationDiagnostics(enabled: false),
      );
      final CardGenerationService service = CardGenerationService(
        adapters: generationAdapters,
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': apiKey!}),
        httpClient: httpClient,
        diagnostics: const GenerationDiagnostics(enabled: false),
      );
      final ImageSearchService finder = ImageSearchService(
        dio: dio,
        diagnostics: const GenerationDiagnostics(enabled: false),
        providers: buildImageProviders(dio: dio),
      );
      final ImageStage imageStage = ImageStage(
        classifier: HttpImageStrategyClassifier(
          transport: httpClient,
          apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': apiKey}),
          // Рассуждающая модель тратит часть вывода до первого символа ответа:
          // 4096 не хватало на 20 карточек (все батчи — classifierUnavailable).
          maxOutputTokens: 16384,
        ),
        finder: finder,
        verifier: const StrictImageVerifier(),
        store: DriftImageStageStore(mediaStore),
      );
      String? deckId;
      final DriftGenerationCardStore cardStore = DriftGenerationCardStore(
        database,
        mediaStore: mediaStore,
      );
      final GenerationV3PathRunner runner = GenerationV3PathRunner(
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': apiKey}),
        transport: httpClient,
        caller: service,
        runStore: DriftGenerationRunStore(database),
        knowledgeMapCache: DriftKnowledgeMapCache(database),
        imageStage: imageStage,
        importer: (String runId, String? targetDeckId, String deckName) async {
          final result = await cardStore.importRunCards(
            runId: runId,
            deckId: targetDeckId,
            deckName: deckName,
            now: DateTime.now(),
          );
          deckId = result.deckId;
          return result.importedCards;
        },
      );

      final DateTime started = DateTime.now();
      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: account,
          deckName: 'P9 — Работа №5 (live)',
          wishes: 'Только Работа №5',
          requestedCards: 50,
        ),
        runId: 'live-p9-run-1',
      );
      final Duration spent = DateTime.now().difference(started);
      expect(result.report, isNotNull, reason: 'отчёт прогона обязателен');
      final GenerationReport report = result.report!;

      final int inputTokens = report.tokensByStage.values
          .map((TokenUsage usage) => usage.promptTokens ?? 0)
          .fold<int>(0, (int sum, int value) => sum + value);
      final int outputTokens = report.tokensByStage.values
          .map((TokenUsage usage) => usage.completionTokens ?? 0)
          .fold<int>(0, (int sum, int value) => sum + value);
      final LivePrice? price = livePriceFor('deepseek', model);
      final double? costUsd = price?.costFor(
        inputTokens: inputTokens,
        outputTokens: outputTokens,
      );

      final List<GeneratedCard> cards = result.cards;
      final int withImages = cards
          .where((GeneratedCard card) => card.hasImages)
          .length;
      final ImageStageReport? images = report.imageStage;
      final List<Card> deckCards = deckId == null
          ? const <Card>[]
          : await DriftCardRepository(database).cardsByDeck(deckId!);

      // Строка отчёта для журнала — все числа, без текстов материалов.
      // ignore: avoid_print
      print(
        'LIVE-P9 status=${result.status.wireName} '
        'requested=${report.requested} accepted=${report.accepted} '
        'remaining=${report.remaining} rounds=${report.passes} '
        'requests=${report.requests} '
        'tokens_in=$inputTokens tokens_out=$outputTokens '
        'cost_usd=${costUsd?.toStringAsFixed(6) ?? 'unknown'} '
        'elapsed_s=${spent.inSeconds} '
        'crossUnitLeak=${result.crossUnitLeak} '
        'excerptNotInUnit=${result.excerptNotInUnitDropped} '
        'answerInFront=${result.answerInFrontDropped} '
        'invalid=${result.rejectedCards} '
        'images=$withImages/${cards.length} '
        'strategies(concrete/abstract/none)='
        '${images?.concrete ?? 0}/${images?.abstract ?? 0}/${images?.none ?? 0} '
        'imageReasons=${images?.reasons ?? const <ImageStageReason, int>{}} '
        'imported=${deckCards.length}',
      );
      for (final UnitCoverage unit in report.unitCoverage) {
        // ignore: avoid_print
        print(
          'LIVE-P9 unit ${unit.unitId} accepted=${unit.accepted} '
          'planned=${unit.planned} produced=${unit.produced}',
        );
      }
      for (final GeneratedCard card in cards.take(15)) {
        final String front = card.front.replaceAll('\n', ' ');
        // ignore: avoid_print
        print(
          'LIVE-P9 card img=${card.hasImages ? 'yes' : 'no'} '
          '${front.length > 100 ? front.substring(0, 100) : front}',
        );
      }

      // 1. Заказ и приём: 50 из 50 либо честный partial с числом.
      expect(report.requested, 50);
      expect(cards.length, greaterThanOrEqualTo(1));
      if (result.status == GenerationJobStatus.done) {
        expect(report.accepted, 50);
      } else {
        // ignore: avoid_print
        print(
          'LIVE-P9 partial: принято ${report.accepted} из 50, '
          'причины ${report.shortfallReasons}',
        );
      }

      // 2. Чужих работ нет: охват ограничен, цитата в своём юните.
      expect(result.crossUnitLeak, 0);
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[document],
        parseWishesScope('Только Работа №5'),
      );
      final Set<String> scopeUnitIds = <String>{
        for (final Unit unit in const UnitBuilder().build(scoped.documents))
          unit.id,
      };
      final String scopeText = scoped.documents
          .map((ParsedDocument doc) => doc.text.toLowerCase())
          .join('\n');
      final List<String> foreignMarkers = <String>[
        for (final String marker in kForeignMarkers)
          if (!scopeText.contains(marker)) marker,
      ];
      final List<String> markerHits = <String>[];
      for (final GeneratedCard card in cards) {
        final String text =
            '${card.front} ${card.back} '
                    '${card.tags.join(' ')}'
                .toLowerCase();
        for (final String marker in foreignMarkers) {
          if (text.contains(marker)) markerHits.add(marker);
        }
        expect(
          scopeUnitIds,
          contains(card.unitId),
          reason: 'источник карточки — выбранная работа №5',
        );
      }
      // ignore: avoid_print
      print(
        'LIVE-P9 foreignMarkerHits=${markerHits.toSet()}; '
        'scopeUnits=${scopeUnitIds.length}',
      );

      // 3. Изображения: сколько получили concrete/abstract — в отчёте.
      //    Жёсткой нижней границы нет: `none` — нормальный результат (P8.1),
      //    а внешние источники не в нашем контроле.

      // 4. Стоимость и объём запросов — в пределах бюджета владельца.
      expect(report.requests, lessThanOrEqualTo(maxRequests));
      if (costUsd != null) {
        expect(costUsd, lessThanOrEqualTo(maxCostUsd));
      }

      // 5. GC не удаляет байты: импортированные файлы остаются, сирота —
      // в карантин (ADR-069).
      final List<String> mediaBefore = await mediaStore.listMedia();
      await MediaGarbageCollector(
        database,
        mediaStore,
        now: () => DateTime(2026, 12, 2, 12),
      ).collect();
      final List<String> mediaAfter = await mediaStore.listMedia();
      expect(
        mediaAfter.length,
        mediaBefore.length,
        reason: 'GC не удаляет байты импортированных карточек',
      );
      await mediaStore.writeMedia(
        relativePath: 'media/gc-orphan-check.png',
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
      );
      await MediaGarbageCollector(
        database,
        mediaStore,
        now: () => DateTime(2026, 12, 2, 12),
      ).collect();
      expect(
        (await mediaStore.listMedia()).contains('media/gc-orphan-check.png'),
        isFalse,
        reason: 'сирота обязана уйти из media/',
      );
      final Directory quarantine = Directory(
        '${temp.path}${Platform.pathSeparator}media-quarantine',
      );
      final bool quarantined =
          quarantine.existsSync() &&
          quarantine
              .listSync(recursive: true)
              .whereType<File>()
              .any((File file) => file.path.contains('gc-orphan-check'));
      expect(
        quarantined,
        isTrue,
        reason: 'сирота переносится в media-quarantine/, а не удаляется',
      );
      // ignore: avoid_print
      print(
        'LIVE-P9 gc: media=${mediaBefore.length}, '
        'after=${mediaAfter.length}, orphan_quarantined=$quarantined',
      );
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 25)),
  );

  test(
    'legacy-базлайн «было»: та же методичка и заказ через прежний путь',
    () async {
      final AppDatabase database = AppDatabase.inMemory();
      addTearDown(database.close);
      final Uint8List bytes = File(
        'test/fixtures/documents/lab_works_extract.txt',
      ).readAsBytesSync();
      final ParsedDocument document = await const TxtParser().parse(
        bytes,
        fileName: 'lab_works_extract.txt',
      );
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 300),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final ProviderAccount account = ProviderAccount.fromPreset(
        providerPresetById('deepseek')!,
        id: 'deepseek',
      ).copyWith(baseUrl: baseUrl, modelId: model);
      final GenerationHttpClient httpClient = GenerationHttpClient(
        dio: dio,
        retryPolicy: RetryPolicy(),
        diagnostics: const GenerationDiagnostics(enabled: false),
      );
      final CardGenerationService service = CardGenerationService(
        adapters: generationAdapters,
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': apiKey!}),
        httpClient: httpClient,
        diagnostics: const GenerationDiagnostics(enabled: false),
      );
      final GenerationPipeline pipeline = GenerationPipeline(
        caller: service,
        jobRepository: FakeGenerationJobRepository(),
        cardStore: FakeGenerationCardStore(),
        imageFinder: ImageSearchService(
          dio: dio,
          diagnostics: const GenerationDiagnostics(enabled: false),
          providers: buildImageProviders(dio: dio),
        ),
        diagnostics: const GenerationDiagnostics(enabled: false),
        pipelineV3: false,
      );
      final DateTime started = DateTime.now();
      final GenerationRunResult result = await pipeline.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: account,
          deckName: 'P9 legacy (live)',
          wishes: 'Только Работа №5',
          requestedCards: 50,
        ),
      );
      final Duration spent = DateTime.now().difference(started);
      final GenerationReport? report = result.report;
      final int inputTokens =
          report?.tokensByStage.values
              .map((TokenUsage usage) => usage.promptTokens ?? 0)
              .fold<int>(0, (int sum, int value) => sum + value) ??
          result.tokensUsed;
      final int outputTokens =
          report?.tokensByStage.values
              .map((TokenUsage usage) => usage.completionTokens ?? 0)
              .fold<int>(0, (int sum, int value) => sum + value) ??
          0;
      final LivePrice? price = livePriceFor('deepseek', model);
      final double? costUsd = price?.costFor(
        inputTokens: inputTokens,
        outputTokens: outputTokens,
      );
      int withImages = 0;
      for (final GeneratedCard card in result.cards) {
        if (card.hasImages) withImages++;
      }
      // «Чужие» термины — те, которых нет в выбранной работе №5.
      final ScopedDocuments scoped = restrictDocumentsToWishesScope(
        <ParsedDocument>[document],
        parseWishesScope('Только Работа №5'),
      );
      final String scopeText = scoped.documents
          .map((ParsedDocument doc) => doc.text.toLowerCase())
          .join('\n');
      final List<String> foreignMarkers = <String>[
        for (final String marker in kForeignMarkers)
          if (!scopeText.contains(marker)) marker,
      ];
      final Set<String> foreignCards = <String>{};
      for (final GeneratedCard card in result.cards) {
        final String text =
            '${card.front} ${card.back} '
                    '${card.tags.join(' ')}'
                .toLowerCase();
        for (final String marker in foreignMarkers) {
          if (text.contains(marker)) {
            foreignCards.add(card.front);
            break;
          }
        }
      }
      // ignore: avoid_print
      print(
        'LIVE-LEGACY status=${result.status.wireName} '
        'requested=50 accepted=${result.cards.length} '
        'failures=${result.failures.length} '
        'tokens_in=$inputTokens tokens_out=$outputTokens '
        'cost_usd=${costUsd?.toStringAsFixed(6) ?? 'unknown'} '
        'elapsed_s=${spent.inSeconds} '
        'foreignMarkerCards=${foreignCards.length} '
        'images=$withImages/${result.cards.length}',
      );
      expect(result.cards, isNotEmpty);
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 25)),
  );
}
