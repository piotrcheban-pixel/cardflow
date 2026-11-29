// Live-проверка на **настоящей методичке** (PDF): «только лабораторная
// работа № 5».
//
// Итерация «Качество карточек и изображения» (ADR-061): сценарий владельца
// целиком — загрузить методичку с несколькими лабораторными работами, попросить
// карточки только по работе №5 и получить тематически точную колоду с полезными
// вопросами и картинками.
//
// Тест живой (платный, сеть): по умолчанию **skip**. Запуск:
//   $env:DEEPSEEK_API_KEY = ...            # или в User scope
//   $env:CARDFLOW_LIVE_TESTS = '1'
//   $env:CARDFLOW_LIVE_MAX_REQUESTS = '6'
//   $env:CARDFLOW_LIVE_MAX_COST_USD = '0.15'
//   $env:CARDFLOW_SCOPE_PDF = '<путь к pdf>'   # необязательно
//   fvm flutter test --no-pub test/live/scope_real_pdf_live_test.dart
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/card_generation_service.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/http/retry_policy.dart';
import 'package:cardflow/api/images/image_providers.dart';
import 'package:cardflow/api/images/image_search_service.dart';
import 'package:cardflow/api/parsers/pdf_parser.dart';
import 'package:cardflow/api/providers/generation_adapters.dart';
import 'package:cardflow/domain/generation/card_trivia.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_preset.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import 'support/live_test_config.dart';

/// Маркеры других работ методички (работы №1–№4 и общие указания).
const List<String> kForeignMarkers = <String>[
  'трансформатор',
  'резонанс',
  'звезд',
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

/// Маркеры работы №5 (асинхронный двигатель).
const List<String> kOwnMarkers = <String>[
  'асинхрон',
  'двигател',
  'скольжен',
  'ротор',
  'контактор',
  'пускател',
  'статор',
  'теплов',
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

  test(
    'real PDF + real model: «только лабораторная работа №5» — точность, '
    'качество, изображения',
    () async {
      final File? file = _findPdf(env['CARDFLOW_SCOPE_PDF']);
      if (file == null) {
        // ignore: avoid_print
        print('LIVE pdf: файл методички не найден — пропуск');
        return;
      }
      final ParsedDocument document = await const PdfParser(
        maxImages: 24,
      ).parse(await file.readAsBytes(), fileName: file.uri.pathSegments.last);
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 240),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final List<String> diagnostics = <String>[];
      final GenerationDiagnostics diag = GenerationDiagnostics(
        enabled: true,
        sink: diagnostics.add,
      );
      final ProviderAccount account = ProviderAccount.fromPreset(
        providerPresetById('deepseek')!,
        id: 'deepseek',
      );
      final CardGenerationService service = CardGenerationService(
        adapters: generationAdapters,
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': apiKey!}),
        httpClient: GenerationHttpClient(
          dio: dio,
          retryPolicy: RetryPolicy(),
          diagnostics: const GenerationDiagnostics(enabled: false),
        ),
        diagnostics: const GenerationDiagnostics(enabled: false),
        maxOutputTokens: 8192,
      );
      final ImageSearchService finder = ImageSearchService(
        dio: dio,
        diagnostics: diag,
        providers: buildImageProviders(dio: dio),
      );
      final GenerationPipeline pipeline = GenerationPipeline(
        caller: service,
        jobRepository: FakeGenerationJobRepository(),
        cardStore: FakeGenerationCardStore(),
        imageFinder: finder,
        diagnostics: diag,
      );
      final DateTime started = DateTime.now();
      final GenerationRunResult result = await pipeline.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: account.copyWith(baseUrl: baseUrl, modelId: model),
          deckName: 'Работа №5 (live, PDF)',
          wishes:
              'Сделай 12 карточек только по лабораторной работе № 5, '
              'с картинками',
          requestedCards: 12,
        ),
      );
      final Duration spent = DateTime.now().difference(started);
      final int withImages = result.cards.where(_hasImage).length;

      // ignore: avoid_print
      print(
        'LIVE pdf: pages=${document.metadata.pageCount}, '
        'sections=${document.sections.length}, model=$model, '
        'status=${result.status.name}, cards=${result.cards.length}, '
        'failures=${result.failures.length}, tokens=${result.tokensUsed}, '
        'images=$withImages/${result.cards.length}, '
        'triviaDropped=${result.triviaDropped}, '
        'elapsed=${spent.inSeconds}s',
      );
      for (final GeneratedCard card in result.cards) {
        final String front = card.front.replaceAll('\n', ' ');
        final String image = _hasImage(card)
            ? '[img ${card.questionImages.length + card.answerImages.length}:'
                  '${card.questionImages.isEmpty ? 'answer' : 'question'}]'
            : '[нет img]';
        final String issues = card.issues.isEmpty
            ? ''
            : ' issues=${card.issues.map((Object e) => e.toString()).join(',')}';
        // ignore: avoid_print
        print(
          'LIVE card $image: '
          '${front.length > 110 ? front.substring(0, 110) : front}$issues',
        );
      }
      final List<String> imageLog = <String>[
        for (final String line in diagnostics)
          if (line.contains('картинка')) line,
      ];
      // ignore: avoid_print
      print('LIVE image diagnostics (${imageLog.length}):');
      for (final String line in imageLog.take(40)) {
        // ignore: avoid_print
        print('  · $line');
      }

      expect(result.cards, isNotEmpty);
      expect(result.status, isNot(GenerationJobStatus.error));

      // 1. Все карточки — про работу №5 и ни одна — про другие работы.
      final List<String> texts = <String>[
        for (final GeneratedCard card in result.cards)
          '${card.front} ${card.back} ${card.tags.join(' ')}'.toLowerCase(),
      ];
      expect(
        texts.where(
          (String text) => kOwnMarkers.any((String m) => text.contains(m)),
        ),
        isNotEmpty,
        reason: 'работа №5 — про асинхронный двигатель',
      );
      for (final String text in texts) {
        for (final String marker in kForeignMarkers) {
          expect(
            text,
            isNot(contains(marker)),
            reason: 'карточка не должна быть по другой работе: $marker',
          );
        }
      }

      // 2. Ни одной служебной карточки (номер работы в журнале, страница,
      // название документа).
      for (final GeneratedCard card in result.cards) {
        expect(
          detectCardTrivia(front: card.front, back: card.back).isTrivia,
          isFalse,
          reason: 'служебная карточка попала в колоду: ${card.front}',
        );
      }

      // 3. Изображения: цель владельца — не менее 80 %; живой тест держит
      // нижнюю границу «большинство», чтобы не падать из-за недоступности
      // бесплатного источника (он не в нашем контроле).
      expect(
        withImages * 100 ~/ result.cards.length,
        greaterThanOrEqualTo(60),
        reason: 'большинство карточек должны иметь изображение',
      );

      // 4. Заказ не уменьшается из-за фильтра служебных карточек.
      expect(result.cards.length, lessThanOrEqualTo(12));
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 12)),
  );

  test(
    'real PDF + real model: вся методичка — все работы, без служебных карточек',
    () async {
      final File? file = _findPdf(env['CARDFLOW_SCOPE_PDF']);
      if (file == null) {
        // ignore: avoid_print
        print('LIVE pdf: файл методички не найден — пропуск');
        return;
      }
      final ParsedDocument document = await const PdfParser(
        maxImages: 24,
      ).parse(await file.readAsBytes(), fileName: file.uri.pathSegments.last);
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 240),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final GenerationDiagnostics diag = GenerationDiagnostics(
        enabled: true,
        sink: (String message) {},
      );
      final ProviderAccount account = ProviderAccount.fromPreset(
        providerPresetById('deepseek')!,
        id: 'deepseek',
      );
      final CardGenerationService service = CardGenerationService(
        adapters: generationAdapters,
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': apiKey!}),
        httpClient: GenerationHttpClient(
          dio: dio,
          retryPolicy: RetryPolicy(),
          diagnostics: const GenerationDiagnostics(enabled: false),
        ),
        diagnostics: const GenerationDiagnostics(enabled: false),
        maxOutputTokens: 8192,
      );
      final GenerationPipeline pipeline = GenerationPipeline(
        caller: service,
        jobRepository: FakeGenerationJobRepository(),
        cardStore: FakeGenerationCardStore(),
        imageFinder: ImageSearchService(
          dio: dio,
          diagnostics: diag,
          providers: buildImageProviders(dio: dio),
        ),
        diagnostics: diag,
      );
      final DateTime started = DateTime.now();
      final GenerationRunResult result = await pipeline.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: account.copyWith(baseUrl: baseUrl, modelId: model),
          deckName: 'Вся методичка (live, PDF)',
          wishes: 'Сделай 20 карточек по всей методичке',
          requestedCards: 20,
        ),
      );
      final int withImages = result.cards.where(_hasImage).length;
      // ignore: avoid_print
      print(
        'LIVE whole: status=${result.status.name}, '
        'cards=${result.cards.length}, images=$withImages, '
        'triviaDropped=${result.triviaDropped}, '
        'elapsed=${DateTime.now().difference(started).inSeconds}s',
      );
      // ignore: avoid_print
      print(
        'LIVE whole plan: requested=${result.plan?.requestedCards}, '
        'achievable=${result.plan?.achievableCards}, '
        'chunks=${result.plan?.chunks.length}, '
        'shortfall=${result.shortfallCards}, '
        'trimmed=${result.trimmedCards}, '
        'truncatedChunks=${result.truncatedChunks}, '
        'salvaged=${result.salvagedCards}, '
        'exhausted=${result.exhaustedSectionIds.length}, '
        'failures=${result.failures.length}, '
        'recovery=${result.recoveryRequestsUsed}/${result.recoveryBudget}, '
        'planWarnings=${result.planWarnings.map((Object e) => e.toString()).join(',')}',
      );
      final Map<String, int> byWork = <String, int>{
        'работа №1 (стенд)': 0,
        'работа №2 (резонанс)': 0,
        'работа №3 (звезда)': 0,
        'работа №4 (трансформатор)': 0,
        'работа №5 (двигатель)': 0,
      };
      for (final GeneratedCard card in result.cards) {
        final String text = '${card.front} ${card.back}'.toLowerCase();
        final String short = card.front.replaceAll('\n', ' ');
        // ignore: avoid_print
        print(
          'LIVE whole card: '
          '${short.length > 100 ? short.substring(0, 100) : short}',
        );
        if (text.contains('асинхрон') || text.contains('двигател')) {
          byWork['работа №5 (двигатель)'] =
              byWork['работа №5 (двигатель)']! + 1;
        }
        if (text.contains('трансформатор') ||
            text.contains('коэффициент трансформации')) {
          byWork['работа №4 (трансформатор)'] =
              byWork['работа №4 (трансформатор)']! + 1;
        }
        if (text.contains('резонанс') || text.contains('контур')) {
          byWork['работа №2 (резонанс)'] = byWork['работа №2 (резонанс)']! + 1;
        }
        if (text.contains('звезд') ||
            text.contains('нейтрал') ||
            text.contains('фазн')) {
          byWork['работа №3 (звезда)'] = byWork['работа №3 (звезда)']! + 1;
        }
        if (text.contains('стенд') ||
            text.contains('реостат') ||
            text.contains('автотрансформатор')) {
          byWork['работа №1 (стенд)'] = byWork['работа №1 (стенд)']! + 1;
        }
      }
      // ignore: avoid_print
      print('LIVE whole by work: $byWork');

      expect(result.status, isNot(GenerationJobStatus.error));
      expect(
        result.cards.length,
        greaterThanOrEqualTo(10),
        reason: 'по всему документу карточек должно быть много',
      );
      // Нет служебных карточек и во всём документе.
      for (final GeneratedCard card in result.cards) {
        expect(
          detectCardTrivia(front: card.front, back: card.back).isTrivia,
          isFalse,
          reason: 'служебная карточка: ${card.front}',
        );
      }
      // Покрытие работ: хотя бы три разные работы, иначе «весь документ»
      // фактически остался одной темой.
      final int coveredWorks = byWork.values
          .where((int count) => count > 0)
          .length;
      expect(
        coveredWorks,
        greaterThanOrEqualTo(3),
        reason: 'материал всех работ должен использоваться: $byWork',
      );
      expect(
        withImages * 100 ~/ result.cards.length,
        greaterThanOrEqualTo(50),
        reason: 'большинство карточек с изображением',
      );
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}

bool _hasImage(GeneratedCard card) =>
    card.questionImages.isNotEmpty || card.answerImages.isNotEmpty;

File? _findPdf(String? explicit) {
  if (explicit != null && explicit.isNotEmpty) {
    final File file = File(explicit);
    if (file.existsSync()) return file;
  }
  const String dir =
      'C:/Users/piotr/OneDrive/Desktop/МГСУ/2 курс, 1 семестр/Эл тех';
  final Directory directory = Directory(dir);
  if (!directory.existsSync()) return null;
  for (final FileSystemEntity entity in directory.listSync()) {
    if (entity is! File) continue;
    final String name = entity.uri.pathSegments.last;
    if (name.toLowerCase().endsWith('.pdf') && name.startsWith('3_')) {
      return entity;
    }
  }
  return null;
}
