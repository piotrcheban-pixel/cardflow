/// W4 (S5-P1b): скелет концептов сквозь production-проводку P-пути.
///
/// Проверяется контракт раннера:
/// * без `ConceptSkeletonSettings` скелет-вызовов нет, в наливочных запросах
///   нет поля подсказки — байты запросов совпадают с прогоном, который вообще
///   не знает о скелете (продакшн-дефолт D-032);
/// * с настройками — ровно один скелет-вызов на юнит, а число и состав
///   наливочных запросов те же, что без настроек; GH-02 (`Σ квот == planned`,
///   `accepted ≤ planned`) не нарушается;
/// * prompt-only (тема) и скан без текста скелет не строят.
library;

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/distinct_questions.dart';
import '../helpers/generation_fakes.dart';

void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  GenerationPPathRunner runnerOf(
    PayloadCardCaller caller, {
    ConceptSkeletonCaller? skeletonCaller,
    ConceptSkeletonSettings? conceptSkeleton,
  }) => GenerationPPathRunner(
    caller: caller,
    runStore: DriftGenerationRunStore(database),
    clock: const _FixedClock(),
    skeletonCaller: skeletonCaller,
    conceptSkeleton: conceptSkeleton,
  );

  test(
    'без ConceptSkeletonSettings: 0 скелет-вызовов, skeletonBlock нет',
    () async {
      final _FakeSkeletonCaller skeleton = _FakeSkeletonCaller();
      final _FakeCardCaller attached = _FakeCardCaller();
      final GenerationRunResult attachedResult = await runnerOf(
        attached,
        skeletonCaller: skeleton,
      ).run(_materialRequest(6), runId: 'run-skeleton-off');

      expect(skeleton.calls, 0, reason: 'без настроек порт скелета не трогают');
      expect(attached.requests, isNotEmpty);
      for (final GenerationRequest request in attached.requests) {
        expect(
          request.skeletonBlock,
          isNull,
          reason: 'продакшн-путь байт-в-байт прежний: поля подсказки нет',
        );
        expect(
          _userContentOf(request),
          isNot(contains('<skeleton>')),
          reason: 'блок <skeleton> не появляется без настроек',
        );
      }

      // Раннер, который вообще не знает о скелете: запросы те же.
      final _FakeCardCaller plain = _FakeCardCaller();
      final GenerationRunResult plainResult = await runnerOf(plain)
          .run(_materialRequest(6), runId: 'run-skeleton-plain');

      expect(plainResult.cards.length, attachedResult.cards.length);
      expect(_signatures(attached.requests), _signatures(plain.requests));
    },
  );

  test(
    'с ConceptSkeletonSettings: скелет на каждый юнит, наливка та же',
    () async {
      // База: тот же материал и заказ без шва скелета.
      final _FakeCardCaller baseline = _FakeCardCaller();
      final GenerationRunResult baselineResult = await runnerOf(baseline)
          .run(_materialRequest(6), runId: 'run-skeleton-base');
      final int baselineUnits = baselineResult.report!.unitCoverage.length;
      expect(baselineUnits, greaterThanOrEqualTo(2));
      expect(baseline.requests, isNotEmpty);

      final _FakeCardCaller caller = _FakeCardCaller();
      final _FakeSkeletonCaller skeleton = _FakeSkeletonCaller();
      final GenerationRunResult result = await runnerOf(
        caller,
        skeletonCaller: skeleton,
        conceptSkeleton: const ConceptSkeletonSettings(),
      ).run(_materialRequest(6), runId: 'run-skeleton-on');

      final report = result.report!;
      final List<String> unitIds = <String>[
        for (final coverage in report.unitCoverage) coverage.unitId,
      ];

      expect(
        skeleton.calls,
        unitIds.length,
        reason: 'ровно один скелет-вызов на юнит за прогон',
      );
      expect(skeleton.unitIds, unorderedEquals(unitIds));
      expect(
        skeleton.unitIds.length,
        skeleton.unitIds.toSet().length,
        reason: 'повторных reasoning-вызовов по юниту нет',
      );

      // Число и форма наливочных запросов не изменились настройкой.
      expect(caller.requests.length, baseline.requests.length);
      expect(_limits(caller.requests), _limits(baseline.requests));
      expect(_signatures(caller.requests), _signatures(baseline.requests));

      for (final GenerationRequest request in caller.requests) {
        expect(
          request.reasoningOverride,
          ReasoningMode.disabled,
          reason: 'наливка идёт с выключенным рассуждением',
        );
        expect(
          request.skeletonBlock,
          isNotNull,
          reason: 'скелет доезжает до GenerationRequest',
        );
        final String content = _userContentOf(request);
        expect(content, contains('<skeleton>'));
        expect(
          content.indexOf('<skeleton>'),
          lessThan(content.indexOf('<task>')),
          reason: 'скелет — в стабильном префиксе, до изменяемого хвоста',
        );
      }

      // GH-02: Σ квот юнитов == planned, accepted ≤ planned.
      final int planned = report.unitCoverage.fold<int>(
        0,
        (int sum, coverage) => sum + coverage.planned,
      );
      expect(planned, report.requested, reason: 'Σквот == planned');
      expect(report.requested, 6);
      expect(report.accepted, lessThanOrEqualTo(report.requested));
      expect(report.accepted, 6, reason: 'фейк отдаёт полный заказ');
      expect(result.cards, hasLength(6));
    },
  );

  test('prompt-only (тема): скелет не строится', () async {
    final _FakeSkeletonCaller skeleton = _FakeSkeletonCaller();
    final _FakeCardCaller caller = _FakeCardCaller();
    final GenerationRunResult result =
        await runnerOf(
          caller,
          skeletonCaller: skeleton,
          conceptSkeleton: const ConceptSkeletonSettings(),
        ).run(
          GenerationRunRequest(
            documents: const <ParsedDocument>[],
            account: testProviderAccount(modelId: 'deepseek-chat'),
            deckName: 'Тема',
            wishes: 'Сделай 2 карточки по электродинамике',
            requestedCards: 2,
          ),
          runId: 'run-skeleton-prompt-only',
        );

    expect(result.cards, hasLength(2));
    expect(
      skeleton.calls,
      0,
      reason: 'у синтетического юнита kPromptOnlyUnitId нет текста для скелета',
    );
    expect(caller.requests, hasLength(1));
    expect(caller.requests.single.skeletonBlock, isNull);
    expect(
      _userContentOf(caller.requests.single),
      isNot(contains('<skeleton>')),
    );
  });

  test('скан без текста: скелет не строится', () async {
    final _FakeSkeletonCaller skeleton = _FakeSkeletonCaller();
    final _FakeCardCaller caller = _FakeCardCaller();
    final GenerationRunResult result =
        await runnerOf(
          caller,
          skeletonCaller: skeleton,
          conceptSkeleton: const ConceptSkeletonSettings(),
        ).run(
          GenerationRunRequest(
            documents: const <ParsedDocument>[],
            images: <GenerationAttachment>[
              GenerationAttachment(
                fileName: 'скан.png',
                mediaType: AttachmentMediaType.png,
                bytes: Uint8List.fromList(<int>[
                  0x89,
                  0x50,
                  0x4E,
                  0x47,
                  0x0D,
                  0x0A,
                  0x1A,
                  0x0A,
                  1,
                  2,
                  3,
                ]),
              ),
            ],
            account: testProviderAccount(modelId: 'deepseek-chat'),
            deckName: 'Скан',
            wishes: 'Карточки по скану',
            requestedCards: 1,
          ),
          runId: 'run-skeleton-scan',
        );

    expect(result.cards, hasLength(1));
    expect(skeleton.calls, 0, reason: 'у скана нет текстового материала');
    expect(caller.requests, hasLength(1));
    expect(caller.requests.single.skeletonBlock, isNull);
    expect(
      _userContentOf(caller.requests.single),
      isNot(contains('<skeleton>')),
    );
  });
}

/// Пользовательское сообщение production-сборщиком из полей запроса.
String _userContentOf(GenerationRequest request) => buildGenerationUserContent(
  materialsText: request.materialsText,
  limit: request.limit,
  skeletonBlock: request.skeletonBlock,
);

/// Подписи наливочных запросов без поля скелета: байты продакшн-пути.
List<String> _signatures(List<GenerationRequest> requests) => <String>[
  for (final GenerationRequest request in requests)
    '${request.limit}|${request.materialsText}|'
        '${request.coverage ?? ''}|${request.outline ?? ''}',
];

List<int> _limits(List<GenerationRequest> requests) => <int>[
  for (final GenerationRequest request in requests) request.limit,
];

/// Два простых документа: каждый даёт хотя бы один смысловой юнит.
GenerationRunRequest _materialRequest(int cards) {
  const String first =
      'Момент силы равен произведению силы на плечо. '
      'Плечо измеряется в метрах, сила — в ньютонах.';
  const String second =
      'Импульс тела равен произведению массы на скорость. '
      'Скорость измеряется в метрах в секунду, масса — в килограммах.';
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'лекция-1.txt',
        text: first,
        sections: <ParsedSection>[ParsedSection(start: 0, end: first.length)],
      ),
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'лекция-2.txt',
        text: second,
        sections: <ParsedSection>[ParsedSection(start: 0, end: second.length)],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-chat'),
    deckName: 'Колода W4',
    requestedCards: cards,
  );
}

/// Фейковый порт скелета: считает вызовы и отдаёт 3 концепта на юнит.
final class _FakeSkeletonCaller implements ConceptSkeletonCaller {
  /// id юнитов, для которых строили скелет (порядок вызовов).
  final List<String> unitIds = <String>[];

  /// Число скелет-вызовов.
  int get calls => unitIds.length;

  @override
  Future<ConceptSkeleton> buildSkeleton({
    required String unitId,
    required String material,
  }) async {
    unitIds.add(unitId);
    // Якоря — дословные подстроки материала юнита (требование W4): защитная
    // проверка «подсказка не выдумана» не отбросит концепты.
    final String body = _bodyOf(material);
    return ConceptSkeleton(
      unitId: unitId,
      concepts: <SkeletonConcept>[
        SkeletonConcept(
          id: 'c1',
          text: _slice(body, 0, 15),
          kind: TargetKind.definition,
        ),
        SkeletonConcept(
          id: 'c2',
          text: _slice(body, 15, 30),
          kind: TargetKind.formula,
        ),
        SkeletonConcept(
          id: 'c3',
          text: _slice(body, 30, 45),
          kind: TargetKind.numeric,
        ),
      ],
    );
  }

  /// Тело материала без строки заголовка `## [unitId]`.
  static String _bodyOf(String material) {
    final List<String> lines = material.split('\n');
    final int heading = lines.indexWhere(
      (String line) => line.trimLeft().startsWith('## ['),
    );
    return (heading >= 0 ? lines.sublist(heading + 1) : lines)
        .join('\n')
        .trim();
  }

  /// Дословная подстрока `[from, to)` с клампом по концу тела.
  static String _slice(String body, int from, int to) {
    final int start = from < body.length ? from : body.length;
    final int end = to < body.length ? to : body.length;
    return end > start ? body.substring(start, end) : '';
  }
}

/// Фейк модели: полный ответ на часть квоты, цитата — из тела юнита.
final class _FakeCardCaller implements PayloadCardCaller {
  /// Все наливочные запросы в порядке вызовов.
  final List<GenerationRequest> requests = <GenerationRequest>[];

  int _sequence = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    final String excerpt = _excerptOf(request.materialsText, request.wishes);
    payloadSink?.call(<Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': distinctQuestion(_sequence + index),
          'back': distinctAnswer(_sequence + index),
          'card_type': 'basic',
          'source_excerpt': excerpt,
        },
    ], null);
    _sequence += request.limit;
    requests.add(request);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 100,
        completionTokens: 50,
        totalTokens: 150,
      ),
    );
  }

  /// Цитата — тело юнита из материалов; для prompt-only/скана — пожелания.
  static String _excerptOf(String materials, String? wishes) {
    final List<String> lines = materials.split('\n');
    final int heading = lines.indexWhere(
      (String line) => line.trimLeft().startsWith('## ['),
    );
    final String body = (heading >= 0 ? lines.sublist(heading + 1) : lines)
        .join('\n')
        .trim();
    if (body.isNotEmpty) {
      return body.length <= 400 ? body : body.substring(0, 400);
    }
    final String topic = wishes?.trim() ?? '';
    return topic.isEmpty ? 'тема' : topic;
  }
}

/// Фиксированные часы прогона.
class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 11, 10);
}
