import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_plan_builder.dart';
import 'package:cardflow/api/generation/generation_plan_entry.dart';
import 'package:cardflow/api/parsers/docx_parser.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_plan.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/model_capabilities.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../unit/api/parsers/fixtures/document_fixtures.dart';

/// ШАГ 5 итерации: проверка на **реальном документе** (настоящий DOCX
/// собирается программной фикстурой, разбирается production-парсером
/// `DocxParser`, план строится production-функцией `buildRunPlan`).
///
/// Сценарий владельца: методичка с работами №2…№5, пожелание «Только Работа
/// №5». Проверяется, что в запрос к модели уходит материал только работы №5 —
/// а не 44 карточки по всему журналу.
void main() {
  /// DOCX «лабораторный журнал»: общие указания и четыре работы.
  List<String> journalParagraphs() => <String>[
    'Требования к оформлению отчёта: все надписи выполняют чернилами.',
    'Работа №2. Резонанс напряжений',
    'Исследуют последовательный контур при частоте 50 Гц и напряжении 40 В.',
    'Резонанс наступает при равенстве индуктивного и ёмкостного сопротивлений.',
    'Работа №3. Трёхфазная цепь звездой',
    'Приёмники соединяют звездой с нейтральным проводом; измеряют фазные напряжения.',
    'Работа №4. Трансформатор',
    'Опыт холостого хода даёт магнитные потери, опыт короткого замыкания — электрические.',
    'Коэффициент трансформации вычисляют по напряжению первичной и вторичной обмоток.',
    'Работа №5. Асинхронный двигатель',
    'Скольжение ротора вычисляют по синхронной и фактической частотам вращения.',
    'Механическую характеристику снимают при изменении момента нагрузки на валу.',
  ];

  Future<ParsedDocument> parsedJournal() {
    final List<String> paragraphs = journalParagraphs();
    // Заголовки работ — стилем Heading1: парсер строит по ним разделы.
    final String body = <String>[
      for (final String paragraph in paragraphs)
        paragraph.startsWith('Работа №')
            ? docxParagraph(paragraph, style: 'Heading1')
            : docxParagraph(paragraph),
    ].join();
    return const DocxParser().parse(
      buildDocx(bodyXml: body),
      fileName: 'журнал.docx',
    );
  }

  ModelCapabilities capabilities() => const ModelCapabilities(
    contextWindowTokens: 128000,
    contextSource: CapabilitySource.officialCatalog,
    pricing: null,
    pricingSource: CapabilitySource.unknown,
  );

  GenerationPlan planFor({
    required ParsedDocument document,
    String? wishes,
    required int requestedCards,
  }) {
    return buildRunPlan(
      builder: const GenerationPlanBuilder(),
      request: GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(),
        deckName: 'Электротехника',
        wishes: wishes,
        requestedCards: requestedCards,
      ),
      capabilities: capabilities(),
    )!;
  }

  String materialOf(GenerationPlan plan) =>
      plan.chunks.map((PlannedChunk chunk) => chunk.materialsText).join('\n');

  test(
    'настоящий DOCX: «Только Работа №5» — в плане только работа №5',
    () async {
      final ParsedDocument document = await parsedJournal();
      expect(
        document.sections.length,
        greaterThanOrEqualTo(5),
        reason: 'DOCX с заголовками Heading1 даёт разделы',
      );
      expect(document.text, contains('Трансформатор'));

      final GenerationPlan plan = planFor(
        document: document,
        wishes: 'Сделай 10 карточек только по Работе №5',
        requestedCards: 10,
      );
      final String material = materialOf(plan);

      expect(material, contains('Асинхронный двигатель'));
      expect(material, contains('Скольжение ротора'));
      expect(
        material,
        isNot(contains('Трансформатор')),
        reason: 'работа №4 не должна уходить модели',
      );
      expect(material, isNot(contains('Резонанс')));
      expect(material, isNot(contains('Трёхфазная')));
      expect(material, isNot(contains('оформлению отчёта')));

      final ScopedDocuments scoped = scopeDocumentsForRun(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(),
          deckName: 'Электротехника',
          wishes: 'Только работа №5',
        ),
      );
      expect(scoped.applied, isTrue);
      expect(scoped.sectionsKept, lessThan(scoped.sectionsTotal));
    },
  );

  test(
    'настоящий DOCX без ограничения: материал всех работ на месте',
    () async {
      final ParsedDocument document = await parsedJournal();
      final GenerationPlan plan = planFor(
        document: document,
        wishes: 'Сделай 40 карточек',
        requestedCards: 40,
      );
      final String material = materialOf(plan);

      expect(material, contains('Трансформатор'));
      expect(material, contains('Резонанс'));
      expect(material, contains('Асинхронный двигатель'));
    },
  );

  test('настоящий DOCX: «Только раздел 5» находит работу по номеру', () async {
    final ParsedDocument document = await parsedJournal();
    final GenerationPlan plan = planFor(
      document: document,
      wishes: 'Только раздел 5',
      requestedCards: 5,
    );
    final String material = materialOf(plan);

    // В документе раздел с номером 5 — работа №5.
    expect(material, contains('Асинхронный двигатель'));
    expect(material, isNot(contains('Трансформатор')));
  });

  test(
    'настоящий DOCX: названного раздела нет — явная ошибка, а не весь журнал',
    () async {
      final ParsedDocument document = await parsedJournal();

      expect(
        () => planFor(
          document: document,
          wishes: 'Сделай 10 карточек только по Работе №1',
          requestedCards: 10,
        ),
        throwsA(
          isA<GenerationException>().having(
            (GenerationException error) => error.code,
            'code',
            GenerationErrorCode.wishesScopeNotFound,
          ),
        ),
        reason: 'молчаливая подмена темы запрещена: пользователь видит причину',
      );
    },
  );
}
