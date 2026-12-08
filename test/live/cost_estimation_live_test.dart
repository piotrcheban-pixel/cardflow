// Экономика генерации: 20 карточек prompt-only и 20 с DOCX.
//
// Запуск только вручную с ключом:
//   $env:DEEPSEEK_API_KEY=...; $env:TEZO_LIVE_TESTS='1'
//   $env:DEEPSEEK_MODEL='deepseek-flash'
//   fvm flutter test --no-pub test/live/cost_estimation_live_test.dart
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/card_generation_service.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/http/retry_policy.dart';
import 'package:tezo/api/parsers/docx_parser.dart';
import 'package:tezo/api/providers/generation_adapters.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_preset.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../unit/api/parsers/fixtures/document_fixtures.dart';
import 'support/live_test_config.dart';

void main() {
  final Map<String, String> env = Platform.environment;
  final String? apiKey = env['DEEPSEEK_API_KEY'];
  final String? skipReason = liveDetailedTestsSkipReason(
    apiKey: apiKey,
    keyVariable: 'DEEPSEEK_API_KEY',
    environment: env,
  );
  final String baseUrl = env['DEEPSEEK_BASE_URL'] ?? 'https://api.deepseek.com';
  final String model = env['DEEPSEEK_MODEL'] ?? 'deepseek-chat';

  ProviderAccount account() => ProviderAccount.fromPreset(
    providerPresetById('deepseek')!,
    id: 'deepseek-cost',
  ).copyWith(baseUrl: baseUrl, modelId: model);

  void printUsage(String scenario, GenerationRunResult result) {
    final GenerationReport? report = result.report;
    var prompt = 0;
    var completion = 0;
    final Map<String, String> stages = <String, String>{};
    if (report != null) {
      for (final MapEntry<GenerationStage, TokenUsage> entry
          in report.tokensByStage.entries) {
        prompt += entry.value.promptTokens ?? 0;
        completion += entry.value.completionTokens ?? 0;
        stages[entry.key.name] =
            '${entry.value.promptTokens ?? 0}/${entry.value.completionTokens ?? 0}';
      }
    }
    // ignore: avoid_print
    print(
      'COST scenario=$scenario status=${result.status.wireName} '
      'accepted=${result.cards.length} requests=${report?.requests ?? 0} '
      'shortfall=${report?.shortfallReasons} '
      'prompt=$prompt completion=$completion stages=$stages',
    );
  }

  test(
    '20 карточек prompt-only: токены',
    () async {
      final AppDatabase db = AppDatabase.inMemory();
      addTearDown(db.close);
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(minutes: 5),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final CardGenerationService service = CardGenerationService(
        adapters: generationAdapters,
        apiKeyStore: FakeApiKeyStore(<String, String>{
          'deepseek-cost': apiKey!,
        }),
        httpClient: GenerationHttpClient(dio: dio, retryPolicy: RetryPolicy()),
      );
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: service,
        runStore: DriftGenerationRunStore(db),
        clock: const _FixedClock(),
      );
      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: const <ParsedDocument>[],
          account: account(),
          deckName: 'Cost prompt-only',
          wishes:
              'Составь карточки по теме «асинхронные электродвигатели»: '
              'устройство, скольжение, КПД, пуск и регулирование скорости.',
          requestedCards: 20,
        ),
        runId: 'cost-prompt-only',
      );
      printUsage('prompt_only_20', result);
      expect(result.cards, isNotEmpty);
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test(
    '20 карточек с DOCX: токены вместе с каталогом изображения',
    () async {
      final AppDatabase db = AppDatabase.inMemory();
      addTearDown(db.close);
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(minutes: 5),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final CardGenerationService service = CardGenerationService(
        adapters: generationAdapters,
        apiKeyStore: FakeApiKeyStore(<String, String>{
          'deepseek-cost': apiKey!,
        }),
        httpClient: GenerationHttpClient(dio: dio, retryPolicy: RetryPolicy()),
      );
      final Uint8List png = pngFixture(width: 420, height: 320);
      final ParsedDocument document = await const DocxParser().parse(
        buildDocxWithImage(
          paragraphs: <String>[
            'Лабораторная работа 5. Асинхронный двигатель.',
            'Асинхронный двигатель преобразует электрическую энергию в механическую.',
            'Ротор вращается медленнее магнитного поля; разность частот называют скольжением.',
            'Скольжение вычисляют по формуле s = (n1 - n2) / n1.',
            'КПД равен отношению полезной мощности на валу к потребляемой мощности.',
            'Пуск двигателя с короткозамкнутым ротором сопровождается большим пусковым током.',
            'Регулирование частоты вращения возможно изменением числа пар полюсов.',
            'На схеме показаны обмотки статора и короткозамкнутый ротор.',
            'Синхронная частота вращения при частоте 50 Гц и одной паре полюсов — 3000 об/мин.',
            'При увеличении нагрузки на валу частота вращения ротора уменьшается.',
            'Критическое скольжение соответствует максимальному моменту двигателя.',
            'Пусковой момент возникает при неподвижном роторе в момент включения.',
            'Частотное регулирование изменяет синхронную частоту вращения.',
            'Двигатель с фазным ротором позволяет вводить добавочное сопротивление.',
            'Потери в стали зависят от частоты перемагничивания сердечника.',
            'Коэффициент мощности растёт с приближением нагрузки к номинальной.',
            'Перегрузочная способность равна отношению максимального момента к номинальному.',
            'Нагрев обмоток ограничивает длительную мощность двигателя.',
            'Схема соединения обмоток звездой снижает фазное напряжение.',
            'Схема соединения треугольником применяется при номинальном напряжении сети.',
          ],
          imageBytes: png,
          caption: 'Схема асинхронного двигателя',
        ),
        fileName: 'lab5.docx',
      );
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: service,
        runStore: DriftGenerationRunStore(db),
        clock: const _FixedClock(),
      );
      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          documentImages: document.images,
          account: account(),
          deckName: 'Cost DOCX',
          wishes:
              'Сделай карточки по методичке; используй схему из документа, '
              'где это уместно.',
          requestedCards: 20,
        ),
        runId: 'cost-docx-20',
      );
      printUsage('docx_20', result);
      expect(result.cards, isNotEmpty);
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 8, 17);
}
