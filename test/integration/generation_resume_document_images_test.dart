import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/intent_resolver.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/plan/quota_planner.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// Регресс G4-1: после «Продолжить» каталог изображений должен относиться
/// к восстановленному диапазону юнита, а не к началу документа.
void main() {
  test(
    'resume: карточка получает картинку своего раздела, не первого',
    () async {
      final AppDatabase db = AppDatabase.inMemory();
      addTearDown(db.close);
      final DriftGenerationPlanStore planStore = DriftGenerationPlanStore(db);
      const String sentence5 =
          'Электродвигатель преобразует электрическую энергию в механическую.';
      const String work1 =
          'Работа 1. Кинематика\nСкорость — производная координаты.';
      final String work5 = 'Работа 5. Электрические машины\n$sentence5';
      final String text = '$work1\n\n$work5';
      final int start5 = text.indexOf(work5);
      final int sentenceStart = text.indexOf(sentence5);
      final int sentenceEnd = sentenceStart + sentence5.length;
      final Uint8List firstImage = Uint8List.fromList(<int>[1, 1, 1]);
      final Uint8List fifthImage = Uint8List.fromList(<int>[5, 5, 5]);
      final ParsedDocument document = ParsedDocument(
        format: DocumentFormat.docx,
        fileName: 'lab.docx',
        text: text,
        sections: <ParsedSection>[
          ParsedSection(start: 0, end: work1.length, title: 'Работа 1'),
          ParsedSection(start: start5, end: text.length, title: 'Работа 5'),
        ],
        images: <DocumentImage>[
          DocumentImage(
            fileName: 'lab.docx',
            bytes: firstImage,
            mediaType: AttachmentMediaType.png,
            caption: 'Схема 1',
            sectionIndex: 0,
            order: 0,
          ),
          DocumentImage(
            fileName: 'lab.docx',
            bytes: fifthImage,
            mediaType: AttachmentMediaType.png,
            caption: 'Схема 5',
            sectionIndex: 1,
            order: 1,
          ),
        ],
      );
      final Unit unit = Unit(
        id: 'unit:5',
        fileId: 'lab.docx',
        fileName: 'lab.docx',
        headingPath: const <String>['Работа 5'],
        pageFrom: null,
        pageTo: null,
        charStart: sentenceStart,
        charEnd: sentenceEnd,
        tokenEstimate: 1,
        mass: 1,
        kind: UnitKind.theory,
        text: sentence5,
      );
      await planStore.openPlan(
        jobId: 'resume-images',
        units: SelectedUnits(units: <Unit>[unit]),
        quotas: QuotaPlan(
          entries: <GenerationQuota>[
            GenerationQuota(
              unitId: 'unit:5',
              target: 1,
              stretch: false,
              eligible: true,
            ),
          ],
          estimatedCapacity: 1,
          stretchCount: 0,
        ),
        coverage: CoverageState.fromUnits(<Unit>[unit]),
        now: DateTime.utc(2026, 12, 8),
      );

      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: _ResumeImageCaller(sentence5),
        runStore: DriftGenerationRunStore(db),
        planStore: planStore,
        clock: const _FixedClock(),
      );
      final GenerationRunResult result = await runner.resume(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          documentImages: document.images,
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          requestedCards: 1,
        ),
        runId: 'resume-images',
      );

      expect(result.cards, hasLength(1));
      final GeneratedCard card = result.cards.single;
      expect(card.questionImages, hasLength(1));
      expect(
        card.questionImages.single.bytes,
        fifthImage,
        reason: 'картинка должна быть из раздела 5, а не 1',
      );
      expect(card.questionImages.single.bytes, isNot(firstImage));
    },
  );

  test('legacy WishesScope: images берутся из scoped-документа', () async {
    final AppDatabase db = AppDatabase.inMemory();
    addTearDown(db.close);
    const String sentence5 =
        'Электродвигатель преобразует электрическую энергию в механическую.';
    const String work1 =
        'Работа 1. Кинематика\nСкорость — производная координаты.';
    final String work5 = 'Работа 5. Электрические машины\n$sentence5';
    final String text = '$work1\n\n$work5';
    final int start5 = text.indexOf(work5);
    final Uint8List firstImage = Uint8List.fromList(<int>[1, 1, 1]);
    final Uint8List fifthImage = Uint8List.fromList(<int>[5, 5, 5]);
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.docx,
      fileName: 'lab.docx',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: work1.length, title: 'Работа 1'),
        ParsedSection(start: start5, end: text.length, title: 'Работа 5'),
      ],
      images: <DocumentImage>[
        DocumentImage(
          fileName: 'lab.docx',
          bytes: firstImage,
          mediaType: AttachmentMediaType.png,
          caption: 'Схема 1',
          sectionIndex: 0,
          order: 0,
        ),
        DocumentImage(
          fileName: 'lab.docx',
          bytes: fifthImage,
          mediaType: AttachmentMediaType.png,
          caption: 'Схема 5',
          sectionIndex: 1,
          order: 1,
        ),
      ],
    );
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _ResumeImageCaller(sentence5),
      runStore: DriftGenerationRunStore(db),
      intentResolverFor: (ProviderAccount account) => _ThrowingResolver(),
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        documentImages: document.images,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        wishes: 'Только работа 5',
        requestedCards: 1,
      ),
      runId: 'legacy-images',
    );
    expect(result.cards, hasLength(1));
    expect(
      result.cards.single.questionImages.single.bytes,
      fifthImage,
      reason: 'scoped-юнит работы 5 не должен получить картинку работы 1',
    );
  });

  test('resume без восстановимых offsets: картинки не привязываются', () async {
    final AppDatabase db = AppDatabase.inMemory();
    addTearDown(db.close);
    final DriftGenerationPlanStore planStore = DriftGenerationPlanStore(db);
    const String sentence5 =
        'Электродвигатель преобразует электрическую энергию в механическую.';
    final Unit unit = Unit(
      id: 'unit:5',
      fileId: 'lab.docx',
      fileName: 'lab.docx',
      headingPath: const <String>['Работа 5'],
      pageFrom: null,
      pageTo: null,
      charStart: 0,
      charEnd: sentence5.length,
      tokenEstimate: 1,
      mass: 1,
      kind: UnitKind.theory,
      text: sentence5,
    );
    await planStore.openPlan(
      jobId: 'resume-no-offsets',
      units: SelectedUnits(units: <Unit>[unit]),
      quotas: QuotaPlan(
        entries: <GenerationQuota>[
          GenerationQuota(
            unitId: unit.id,
            target: 1,
            stretch: false,
            eligible: true,
          ),
        ],
        estimatedCapacity: 1,
        stretchCount: 0,
      ),
      coverage: CoverageState.fromUnits(<Unit>[unit]),
      now: DateTime.utc(2026, 12, 8),
    );
    final Uint8List image = Uint8List.fromList(<int>[7, 7, 7]);
    const String otherText = 'Другой документ без текста этого юнита.';
    final ParsedDocument other = ParsedDocument(
      format: DocumentFormat.docx,
      fileName: 'lab.docx',
      text: otherText,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: otherText.length, title: 'Другое'),
      ],
      images: <DocumentImage>[
        DocumentImage(
          fileName: 'lab.docx',
          bytes: image,
          mediaType: AttachmentMediaType.png,
          caption: 'Чужая схема',
          sectionIndex: 0,
          order: 0,
        ),
      ],
    );
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _ResumeImageCaller(sentence5),
      runStore: DriftGenerationRunStore(db),
      planStore: planStore,
      clock: const _FixedClock(),
    );
    final GenerationRunResult result = await runner.resume(
      GenerationRunRequest(
        documents: <ParsedDocument>[other],
        documentImages: other.images,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Работа 5',
        requestedCards: 1,
      ),
      runId: 'resume-no-offsets',
    );
    expect(result.cards, hasLength(1));
    expect(
      result.cards.single.questionImages,
      isEmpty,
      reason: 'лучше без картинки, чем картинка чужого раздела',
    );
  });
}

final class _ThrowingResolver implements IntentResolver {
  @override
  Future<IntentResolution> resolve({
    required String wishes,
    required List<Unit> units,
  }) async {
    throw StateError('router unavailable (test)');
  }
}

final class _ResumeImageCaller implements PayloadCardCaller {
  _ResumeImageCaller(this.excerpt);

  final String excerpt;

  @override
  String get promptVersion => 'test';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    payloadSink?.call(<Map<String, Object?>>[
      <String, Object?>{
        'front': 'Какое устройство показано на схеме?',
        'back': 'Электродвигатель.',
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
          front: 'Какое устройство показано на схеме?',
          back: 'Электродвигатель.',
          cardType: CardType.basic,
        ),
      ],
      usage: TokenUsage(),
    );
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 8, 5);
}
