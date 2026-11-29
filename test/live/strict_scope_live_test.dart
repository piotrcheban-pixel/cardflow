import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/card_generation_service.dart';
import 'package:cardflow/api/generation/generation_diagnostics.dart';
import 'package:cardflow/api/generation/generation_pipeline.dart';
import 'package:cardflow/api/generation/system_prompt.dart';
import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/http/retry_policy.dart';
import 'package:cardflow/api/parsers/docx_parser.dart';
import 'package:cardflow/api/providers/generation_adapters.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_preset.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../unit/api/parsers/fixtures/document_fixtures.dart';
import 'support/live_test_config.dart';

/// Live-проверка строгой фильтрации `<wishes>` на реальном DOCX и реальной
/// модели (итерация «Строгая фильтрация», ШАГ 5).
///
/// Сценарий владельца: методичка с работами №2–№5, пожелание «Сделай 10
/// карточек только по Работе №5». Проверяется, что карточки модели относятся
/// к работе №5 и не содержат фактов других работ.
///
/// Запуск — только по явному разрешению и с ключом (иначе skip):
///   $env:DEEPSEEK_API_KEY = ...
///   $env:CARDFLOW_LIVE_TESTS = '1'
///   $env:CARDFLOW_LIVE_MAX_REQUESTS = '4'
///   $env:CARDFLOW_LIVE_MAX_COST_USD = '0.1'
///   fvm flutter test --no-pub test/live/strict_scope_live_test.dart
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

  /// Настоящий DOCX «лабораторный журнал»: общие указания и работы №2–№5.
  Future<ParsedDocument> journal() async {
    final String body = <String>[
      docxParagraph(
        'Требования к оформлению отчёта: все надписи выполняют чернилами.',
      ),
      docxParagraph('Работа №2. Резонанс напряжений', style: 'Heading1'),
      docxParagraph(
        'Исследуют последовательный контур при частоте 50 Гц и напряжении 40 В. '
        'Резонанс наступает при равенстве индуктивного и ёмкостного '
        'сопротивлений; напряжения на катушке и конденсаторах равны.',
      ),
      docxParagraph('Работа №3. Трёхфазная цепь звездой', style: 'Heading1'),
      docxParagraph(
        'Приёмники соединяют звездой с нейтральным проводом; измеряют фазные '
        'напряжения. Среднее фазное напряжение считают как '
        'Uф = (UA + UB + UC) / 3, суммарную мощность — как P = PA + PB + PC.',
      ),
      docxParagraph('Работа №4. Трансформатор', style: 'Heading1'),
      docxParagraph(
        'Опыт холостого хода проводят при U10 = U1 = 150 В. Коэффициент '
        'трансформации вычисляют как Kтр = U1 / U20, магнитные потери '
        'принимают равными мощности холостого хода.',
      ),
      docxParagraph('Работа №5. Асинхронный двигатель', style: 'Heading1'),
      docxParagraph(
        'Цель работы — изучить устройство и принцип действия трёхфазного '
        'асинхронного двигателя с короткозамкнутым ротором, снять механическую '
        'характеристику n(M) и рабочие характеристики.',
      ),
      docxParagraph(
        'Скольжение ротора вычисляют по синхронной и фактической частотам '
        'вращения: S = (n1 - n2) / n1. В начальный момент пуска скольжение '
        'равно единице, потому что ротор неподвижен.',
      ),
      docxParagraph(
        'Блокировочный контакт K контактора шунтирует пусковую кнопку S2, '
        'поэтому после перерыва питания двигатель не запускается '
        'самопроизвольно.',
      ),
      docxParagraph(
        'Мощность на валу двигателя вычисляют по измеренным моменту и частоте '
        'вращения ротора.',
      ),
    ].join();
    return const DocxParser().parse(
      buildDocx(bodyXml: body),
      fileName: 'лабораторный_журнал.docx',
    );
  }

  test(
    'real DOCX + real model: «только по Работе №5» — без карточек других работ',
    () async {
      final ParsedDocument document = await journal();
      final Dio dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 240),
        ),
      );
      addTearDown(() => dio.close(force: true));
      const GenerationDiagnostics diag = GenerationDiagnostics(enabled: false);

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
          diagnostics: diag,
        ),
        diagnostics: diag,
        maxOutputTokens: 8192,
      );
      final FakeGenerationJobRepository jobs = FakeGenerationJobRepository();
      final GenerationPipeline pipeline = GenerationPipeline(
        caller: service,
        jobRepository: jobs,
        cardStore: FakeGenerationCardStore(),
        diagnostics: diag,
      );

      final GenerationRunResult result = await pipeline.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: account.copyWith(baseUrl: baseUrl, modelId: model),
          deckName: 'Работа №5 (live)',
          wishes: 'Сделай 10 карточек только по Работе №5',
          requestedCards: 10,
        ),
      );

      final List<String> texts = <String>[
        for (final GeneratedCard card in result.cards)
          '${card.front} ${card.back} ${card.tags.join(' ')} ${card.hint ?? ''}'
              .toLowerCase(),
      ];
      // ignore: avoid_print — evidence без ключа и тел ответа.
      print(
        'LIVE scope: model=$model, status=${result.status.name}, '
        'cards=${result.cards.length}, failures=${result.failures.length}, '
        'tokens=${result.tokensUsed}, prompt=$systemPromptVersion',
      );
      for (final String text in texts) {
        final String short = text.replaceAll('\n', ' ');
        // ignore: avoid_print
        print(
          'LIVE card: ${short.length > 90 ? short.substring(0, 90) : short}',
        );
      }

      expect(result.status, isNot(GenerationJobStatus.error));
      expect(result.cards, isNotEmpty, reason: 'работа №5 в материале есть');
      expect(result.cards.length, lessThanOrEqualTo(10));

      const List<String> foreignMarkers = <String>[
        'трансформатор',
        'резонанс',
        'звезд',
        'выпрямител',
        'автотрансформатор',
        'оформлен',
        'чернил',
        'индуктивн',
        'ёмкостн',
        'конденсатор',
      ];
      for (final String text in texts) {
        for (final String marker in foreignMarkers) {
          expect(
            text,
            isNot(contains(marker)),
            reason: 'карточка не должна быть по другой работе: $marker',
          );
        }
      }
      const List<String> ownMarkers = <String>[
        'асинхрон',
        'двигател',
        'скольжен',
        'ротор',
        'контактор',
        'пусков',
      ];
      expect(
        texts.where(
          (String text) => ownMarkers.any((String m) => text.contains(m)),
        ),
        isNotEmpty,
        reason: 'хотя бы одна карточка — про асинхронный двигатель',
      );
      expect(jobs.saved.last.promptVersion, systemPromptVersion);
    },
    skip: skipReason,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
