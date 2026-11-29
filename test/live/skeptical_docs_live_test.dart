// «Скептический» прогон на чужих документах (итерация «Скептический прогон»).
//
// Проверяются три сценария, которых не было в предыдущей итерации:
// 1. реальный скан учебника (физика) — путь скана: выбор страниц, подготовка,
//    честная ошибка без vision-модели (запрос к API не уходит);
// 2. методичка другого предмета (информатика, «Практическая работа № 3») —
//    ограничение по работе в документе с иной структурой;
// 3. распознанный учебник (гидравлика, 329 страниц, OCR-мусор) — ограничение
//    по «§ 76» должно вырезать только этот параграф.
//
// Тест живой (платный, сеть): по умолчанию skip. Запуск:
//   $env:DEEPSEEK_API_KEY = ...
//   $env:CARDFLOW_LIVE_TESTS = '1'
//   $env:CARDFLOW_LIVE_MAX_REQUESTS = '8'
//   $env:CARDFLOW_LIVE_MAX_COST_USD = '0.25'
//   fvm flutter test --no-pub test/live/skeptical_docs_live_test.dart
library;

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/card_generation_service.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/http/retry_policy.dart';
import 'package:cardflow/api/parsers/pdf_parser.dart';
import 'package:cardflow/api/parsers/pdf_scan_pages.dart';
import 'package:cardflow/api/providers/generation_adapters.dart';
import 'package:cardflow/domain/generation/card_trivia.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_preset.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:cardflow/domain/text/parser_exception.dart';

import '../helpers/generation_fakes.dart';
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
  final String model = env['DEEPSEEK_MODEL'] ?? 'deepseek-flash';

  ProviderAccount account() => ProviderAccount.fromPreset(
    providerPresetById('deepseek')!,
    id: 'deepseek',
  ).copyWith(baseUrl: baseUrl, modelId: model);

  CardGenerationService service(Dio dio) => CardGenerationService(
    adapters: generationAdapters,
    apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': apiKey ?? ''}),
    httpClient: GenerationHttpClient(
      dio: dio,
      retryPolicy: RetryPolicy(),
      diagnostics: const GenerationDiagnostics(enabled: false),
    ),
    diagnostics: const GenerationDiagnostics(enabled: false),
    maxOutputTokens: 8192,
  );

  GenerationPipeline pipeline(Dio dio) => GenerationPipeline(
    caller: service(dio),
    jobRepository: FakeGenerationJobRepository(),
    cardStore: FakeGenerationCardStore(),
    diagnostics: GenerationDiagnostics(enabled: true, sink: (String _) {}),
  );

  test(
    'реальный скан: страницы выбраны, подготовлены и прочитаны vision-моделью',
    () async {
      final File? file = _find('Scan2024');
      expect(file, isNotNull, reason: 'скан физики не найден');
      final String fileName = file!.uri.pathSegments.last;
      final bytes = await file.readAsBytes();

      // 1. Скан определяется парсером.
      await expectLater(
        const PdfParser().parse(bytes, fileName: fileName),
        throwsA(
          isA<ParserException>().having(
            (ParserException error) => error.code,
            'code',
            ParserErrorCode.scannedPdf,
          ),
        ),
      );

      // 2. Страницы выбираются (не первые попавшиеся) и готовятся к чтению.
      final PdfScanDocument scan = await const PdfScanPageExtractor().extract(
        bytes,
        fileName: fileName,
      );
      // ignore: avoid_print
      print(
        'LIVE scan: total=${scan.totalPages}, pages=${scan.pageNumbers}, '
        'media=${scan.pages.map((p) => p.mediaType.name).toSet()}, '
        'bytes=${(scan.attachments().fold<int>(0, (int s, a) => s + a.bytes.length) / (1024 * 1024)).toStringAsFixed(2)}МБ',
      );
      expect(scan.pageCount, greaterThan(0));
      expect(scan.totalPages, greaterThan(0));
      for (final page in scan.pages) {
        expect(page.mediaType, AttachmentMediaType.jpeg);
        expect(page.width, greaterThan(200));
      }

      // 3. Живой прогон: `deepseek-flash` — модель с Vision, поэтому страницы
      //    уходят как изображения и карточки должны быть по содержанию скана.
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 240),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final GenerationRunResult result = await pipeline(dio).run(
        GenerationRunRequest(
          documents: const <ParsedDocument>[],
          images: scan.attachments(),
          documentImages: scan.documentImages(),
          account: account(),
          deckName: 'Скан',
          wishes: 'Сделай 8 карточек по этому скану',
          requestedCards: 8,
        ),
      );
      // ignore: avoid_print
      print(
        'LIVE scan result: status=${result.status.name}, '
        'cards=${result.cards.length}, tokens=${result.tokensUsed}, '
        'images=${result.cards.where((c) => _hasImage(c)).length}',
      );
      for (final GeneratedCard card in result.cards) {
        final String front = card.front.replaceAll('\n', ' ');
        // ignore: avoid_print
        print(
          'LIVE scan card: '
          '${front.length > 110 ? front.substring(0, 110) : front}',
        );
      }
      expect(
        result.status,
        isNot(GenerationJobStatus.error),
        reason: 'скан не должен ронять генерацию',
      );
      expect(
        result.cards,
        isNotEmpty,
        reason: 'vision-модель обязана прочитать страницы скана',
      );
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 10)),
  );

  test(
    'информатика: «только практическая работа № 3» — другая структура документа',
    () async {
      final File? file = _find('РТ Информатика');
      expect(file, isNotNull, reason: 'рабочая тетрадь не найдена');
      final String fileName = file!.uri.pathSegments.last;
      final ParsedDocument document = await const PdfParser().parse(
        await file.readAsBytes(),
        fileName: fileName,
      );
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 240),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final GenerationRunResult result = await pipeline(dio).run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: account(),
          deckName: 'Информатика',
          wishes: 'Сделай 10 карточек только по практической работе № 3',
          requestedCards: 10,
        ),
      );
      // ignore: avoid_print
      print(
        'LIVE informatics: status=${result.status.name}, '
        'cards=${result.cards.length}, trivia=${result.triviaDropped}, '
        'images=${result.cards.where((c) => _hasImage(c)).length}',
      );
      final List<String> texts = <String>[
        for (final GeneratedCard card in result.cards)
          '${card.front} ${card.back}'.toLowerCase(),
      ];
      for (final String text in texts) {
        // ignore: avoid_print
        print('LIVE informatics card: ${text.replaceAll('\n', ' ')}');
      }
      expect(result.cards, isNotEmpty);
      // Все карточки — из материала работы №3 (Python/информатика); карточки
      // про другие практические работы не появляются.
      expect(
        texts.every(
          (String text) =>
              !text.contains('практическая работа № 1') &&
              !text.contains('практическая работа № 2') &&
              !text.contains('практическая работа № 4') &&
              !text.contains('практическая работа № 5') &&
              !text.contains('практическая работа № 6') &&
              !text.contains('практическая работа № 7'),
        ),
        isTrue,
      );
      for (final GeneratedCard card in result.cards) {
        expect(
          detectCardTrivia(front: card.front, back: card.back).isTrivia,
          isFalse,
          reason: 'служебная карточка: ${card.front}',
        );
      }
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 15)),
  );

  test(
    'гидравлика (OCR-учебник): «только § 76» — один параграф, без мусора',
    () async {
      final File? file = _find('Гидравлика_и_аэродинамика');
      expect(file, isNotNull, reason: 'учебник по гидравлике не найден');
      final String fileName = file!.uri.pathSegments.last;
      final ParsedDocument document = await const PdfParser().parse(
        await file.readAsBytes(),
        fileName: fileName,
      );
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 240),
        ),
      );
      addTearDown(() => dio.close(force: true));
      final GenerationRunResult result = await pipeline(dio).run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: account(),
          deckName: 'Гидравлика',
          wishes: 'Сделай 8 карточек только по § 76',
          requestedCards: 8,
        ),
      );
      // ignore: avoid_print
      print(
        'LIVE hydraulics: status=${result.status.name}, '
        'cards=${result.cards.length}, trivia=${result.triviaDropped}, '
        'images=${result.cards.where((c) => _hasImage(c)).length}',
      );
      for (final GeneratedCard card in result.cards) {
        final String front = card.front.replaceAll('\n', ' ');
        // ignore: avoid_print
        print(
          'LIVE hydraulics card: '
          '${front.length > 110 ? front.substring(0, 110) : front}',
        );
      }
      expect(result.cards, isNotEmpty);
      // Мусорные строки OCR не должны становиться вопросом карточки.
      for (final GeneratedCard card in result.cards) {
        expect(
          card.front.toLowerCase(),
          isNot(contains('работЬ1')),
          reason: 'OCR-мусор попал в вопрос: ${card.front}',
        );
        expect(
          detectCardTrivia(front: card.front, back: card.back).isTrivia,
          isFalse,
        );
      }
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 15)),
  );
}

bool _hasImage(GeneratedCard card) =>
    card.questionImages.isNotEmpty || card.answerImages.isNotEmpty;

File? _find(String needle) {
  final Directory dir = Directory('C:/Users/piotr/OneDrive/Desktop/МГСУ');
  if (!dir.existsSync()) return null;
  for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
    if (entity is! File) continue;
    if (entity.uri.pathSegments.last.contains(needle)) return entity;
  }
  return null;
}
