// Ручной live smoke UICE (сессия 4): 5 нестандартных сценариев на реальном
// DeepSeek. Не входит в CI: без `TEZO_LIVE_TESTS=1` и ключа — skip.
//
//   $env:DEEPSEEK_API_KEY = ...
//   $env:TEZO_LIVE_TESTS = '1'
//   fvm flutter test --no-pub test/live/uice_live_smoke_test.dart
//
// Проверяется: direct extraction без LLM (verbatim 1:1), таблица, код,
// точное число карточек и cloze-формат на живом провайдере.
@Tags(<String>['live'])
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/card_generation_service.dart';
import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_diagnostics.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/http_card_critic.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/http/retry_policy.dart';
import 'package:tezo/api/parsers/txt_parser.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_preset.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import 'support/live_test_config.dart';

const String kMaterials = 'orchestration/orch4/materials';

final class _UiceLive {
  _UiceLive(this.runner, this.document);

  final PPathGenerationRunner runner;
  final ParsedDocument document;
}

Future<_UiceLive> _setUp(
  String apiKey,
  String file, {
  required void Function(AppDatabase) addTearDownDb,
  required void Function(Dio) addTearDownDio,
}) async {
  final ParsedDocument document = await const TxtParser().parse(
    File(file).readAsBytesSync(),
    fileName: file.split('/').last,
  );
  final AppDatabase database = AppDatabase.inMemory();
  addTearDownDb(database);
  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 600),
    ),
  );
  addTearDownDio(dio);
  final FakeApiKeyStore keys = FakeApiKeyStore(<String, String>{
    'deepseek': apiKey,
  });
  final GenerationHttpClient http = GenerationHttpClient(
    dio: dio,
    retryPolicy: RetryPolicy(),
    diagnostics: const GenerationDiagnostics(enabled: false),
  );
  final GenerationAuditLog audit = GenerationAuditLog();
  final DriftGenerationPlanStore planStore = DriftGenerationPlanStore(database);
  final GenerationPPathRunner path = GenerationPPathRunner(
    caller: CardGenerationService(
      adapters: generationAdapters,
      apiKeyStore: keys,
      httpClient: http,
      diagnostics: const GenerationDiagnostics(enabled: false),
    ),
    runStore: DriftGenerationRunStore(database),
    planStore: planStore,
    imageStage: null,
    audit: audit,
    criticFor: (ProviderAccount value) => HttpCardCritic(
      transport: http,
      apiKeyStore: keys,
      account: value,
      audit: audit,
    ),
  );
  return _UiceLive(
    PPathGenerationRunner(
      path: path,
      planStore: planStore,
      jobIdFactory: () => 'uice-live-${DateTime.now().microsecondsSinceEpoch}',
    ),
    document,
  );
}

Future<GenerationRunResult> _run(
  _UiceLive live,
  String wishes, {
  required int cards,
}) {
  final ProviderAccount account = ProviderAccount.fromPreset(
    providerPresetById('deepseek')!,
    id: 'deepseek',
  ).copyWith(modelId: 'deepseek-flash');
  return live.runner.run(
    GenerationRunRequest(
      documents: <ParsedDocument>[live.document],
      account: account,
      deckName: 'uice-live',
      wishes: wishes,
      requestedCards: cards,
    ),
  );
}

void main() {
  final String? apiKey = Platform.environment['DEEPSEEK_API_KEY'];
  final String? skipReason = liveDetailedTestsSkipReason(
    apiKey: apiKey,
    keyVariable: 'DEEPSEEK_API_KEY',
    environment: Platform.environment,
  );

  test(
    'uice-live 1: Q/A + «только формулы, без цифр» — verbatim без LLM',
    () async {
      final _UiceLive live = await _setUp(
        apiKey!,
        '$kMaterials/uice_qa_formulas.txt',
        addTearDownDb: (AppDatabase database) {
          addTearDown(database.close);
        },
        addTearDownDio: (Dio dio) {
          addTearDown(() => dio.close(force: true));
        },
      );
      final GenerationRunResult result = await _run(
        live,
        'Только формулы, без цифр',
        cards: 5,
      );
      expect(result.tokensUsed, 0, reason: 'direct extraction не тратит LLM');
      expect(result.cards, isNotEmpty);
      for (final GeneratedCard card in result.cards) {
        expect(live.document.text.contains(card.back.trim()), isTrue);
        expect(card.back, contains('='));
      }
      // ignore: avoid_print
      print(
        'UICE_LIVE qa_formulas cards=${result.cards.length} '
        'tokens=${result.tokensUsed}',
      );
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test(
    'uice-live 2: код дословно — код не перефразирован, 0 LLM',
    () async {
      final _UiceLive live = await _setUp(
        apiKey!,
        '$kMaterials/uice_code.txt',
        addTearDownDb: (AppDatabase database) {
          addTearDown(database.close);
        },
        addTearDownDio: (Dio dio) {
          addTearDown(() => dio.close(force: true));
        },
      );
      final GenerationRunResult result = await _run(
        live,
        'Сделай карточки по синтаксису функции add дословно',
        cards: 5,
      );
      expect(result.tokensUsed, 0);
      expect(result.cards, isNotEmpty);
      for (final GeneratedCard card in result.cards) {
        expect(live.document.text.contains(card.back), isTrue);
        expect(card.back, contains('return a + b;'));
      }
      // ignore: avoid_print
      print('UICE_LIVE code cards=${result.cards.length}');
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test(
    'uice-live 3: таблица сравнений — пары по ячейкам, 0 LLM',
    () async {
      final _UiceLive live = await _setUp(
        apiKey!,
        '$kMaterials/uice_table.txt',
        addTearDownDb: (AppDatabase database) {
          addTearDown(database.close);
        },
        addTearDownDio: (Dio dio) {
          addTearDown(() => dio.close(force: true));
        },
      );
      final GenerationRunResult result = await _run(
        live,
        'Сопоставь даты и события',
        cards: 10,
      );
      expect(result.tokensUsed, 0);
      expect(result.cards.length, 6);
      expect(result.cards.map((GeneratedCard c) => c.back), contains('1066'));
      // ignore: avoid_print
      print('UICE_LIVE table cards=${result.cards.length}');
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test(
    'uice-live 4: ровно 5 карточек на живом провайдере',
    () async {
      final _UiceLive live = await _setUp(
        apiKey!,
        'orchestration/genopt/materials/photosynthesis.txt',
        addTearDownDb: (AppDatabase database) {
          addTearDown(database.close);
        },
        addTearDownDio: (Dio dio) {
          addTearDown(() => dio.close(force: true));
        },
      );
      final GenerationRunResult result = await _run(
        live,
        'Сделай ровно 5 карточек по ключевым понятиям',
        cards: 5,
      );
      expect(result.tokensUsed, greaterThan(0));
      expect(result.cards.length, 5);
      // ignore: avoid_print
      print(
        'UICE_LIVE exact cards=${result.cards.length} tokens=${result.tokensUsed}',
      );
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 20)),
  );

  test(
    'uice-live 5: cloze-формат на живом провайдере',
    () async {
      final _UiceLive live = await _setUp(
        apiKey!,
        'orchestration/genopt/materials/photosynthesis.txt',
        addTearDownDb: (AppDatabase database) {
          addTearDown(database.close);
        },
        addTearDownDio: (Dio dio) {
          addTearDown(() => dio.close(force: true));
        },
      );
      final GenerationRunResult result = await _run(
        live,
        'Сделай карточки в виде Cloze, а не вопрос-ответ',
        cards: 5,
      );
      expect(result.tokensUsed, greaterThan(0));
      expect(result.cards, isNotEmpty);
      expect(
        result.cards.any((GeneratedCard card) => card.front.contains('{{')),
        isTrue,
      );
      // ignore: avoid_print
      print('UICE_LIVE cloze cards=${result.cards.length}');
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
