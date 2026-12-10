// P7.3 на production-проводке (ADR-076): 10 карточек, обрыв после 5 принятых,
// новый экземпляр раннера возобновляет прогон по снимку плана. Документ и
// LLM-роутер повторно не участвуют, готовые 5 карточек не запрашиваются.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_cancellation.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/generation_runner.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_plan_store.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/coverage/coverage_state.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:tezo/domain/generation/plan/quota_planner.dart';
import 'package:tezo/domain/generation/plan/selected_units.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';
import '../helpers/distinct_questions.dart';

const String _jobId = 'job-p7-production';
const String _fileName = 'лекция.txt';

/// Текст одной работы без подзаголовков: UnitBuilder даёт ровно один юнит,
/// поэтому «10 карточек» — это одна квота, а не раскладка по разделам.
String _material() {
  final StringBuffer buffer = StringBuffer(
    'Сила равна произведению массы на ускорение. '
    'Импульс тела равен произведению массы на скорость. '
    'Работа силы равна произведению силы на перемещение. ',
  );
  for (var index = 0; index < 60; index++) {
    buffer.write(
      'Определение $index: физическая величина описывается формулой и '
      'измеряется в единицах СИ. ',
    );
  }
  return buffer.toString();
}

final class _NoopCaller implements PayloadCardCaller {
  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) {
    throw StateError('HTTP-вызов не expected: генератор подменён фабрикой');
  }
}

final class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 3, 12);
}

/// Запоминает снимок материала, под который создан генератор.
final class _GeneratorCapture {
  final List<_RecordingGenerator> generators = <_RecordingGenerator>[];

  _RecordingGenerator get last => generators.last;
}

final class _RecordingGenerator implements GenerationRoundGenerator {
  _RecordingGenerator(this.scope, this._onCall);

  final RoundGenerationScope scope;
  final Future<RoundReply> Function(RoundRequest request, int call) _onCall;
  final List<RoundRequest> requests = <RoundRequest>[];

  @override
  Future<RoundReply> generate(RoundRequest request) {
    requests.add(request);
    return _onCall(request, requests.length - 1);
  }
}

AcceptanceCard _card(RoundGenerationScope scope, UnitCardRequest unit) {
  final String text = scope.units[unit.unitId]?.text ?? '';
  final String excerpt = text.length > 80 ? text.substring(0, 80) : text;
  return AcceptanceCard(<String, Object?>{
    'front': distinctQuestion(_cardSequence++),
    'back': distinctAnswer(_cardSequence),
    'card_type': 'basic',
    'source_excerpt': excerpt,
  }, sourceUnitId: unit.unitId);
}

/// Сквозной счётчик карточек: вопросы должны различаться, иначе стадия
/// почти-дублей (P1, ADR-089) справедливо отклонит одинаковые фронты.
int _cardSequence = 0;

RoundReply _reply(RoundGenerationScope scope, RoundRequest request, int count) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        UnitReply(
          unitId: unit.unitId,
          cards: <AcceptanceCard>[
            for (var index = 0; index < count; index++) _card(scope, unit),
          ],
        ),
    ],
  );
}

GenerationRunRequest _request() {
  final String text = _material();
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: _fileName,
        text: text,
        sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-chat'),
    deckName: 'Колода',
    requestedCards: 10,
  );
}

PPathGenerationRunner _runner(
  AppDatabase database,
  DriftGenerationPlanStore planStore,
  String Function() jobId,
  RoundGeneratorFactory factory,
) {
  return PPathGenerationRunner(
    path: GenerationPPathRunner(
      caller: _NoopCaller(),
      runStore: DriftGenerationRunStore(database),
      planStore: planStore,
      clock: const _FixedClock(),
      generatorFactory: factory,
    ),
    planStore: planStore,
    jobIdFactory: jobId,
  );
}

void main() {
  late AppDatabase database;
  late DriftGenerationPlanStore planStore;

  setUp(() {
    database = AppDatabase.inMemory();
    planStore = DriftGenerationPlanStore(database);
  });

  tearDown(() async {
    await database.close();
  });

  test('обрыв на 5-й карточке: новый раннер возобновляет без повторного '
      'запроса готовых карточек и без парсинга/роутера', () async {
    final _GeneratorCapture crashCapture = _GeneratorCapture();
    final PPathGenerationRunner first = _runner(
      database,
      planStore,
      () => _jobId,
      (RoundGenerationScope scope) {
        final _RecordingGenerator generator = _RecordingGenerator(scope, (
          RoundRequest request,
          int call,
        ) async {
          if (call == 0) {
            // Первая волна: просили 10, модель отдала 5.
            return _reply(scope, request, 5);
          }
          throw const GenerationException(
            GenerationErrorCode.network,
            details: 'тестовый обрыв после 5 принятых',
          );
        });
        crashCapture.generators.add(generator);
        return generator;
      },
    );

    await expectLater(
      first.run(_request()),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.network,
        ),
      ),
    );

    final GenerationPlanSnapshot? snapshot = await planStore.loadSnapshot(
      _jobId,
    );
    expect(snapshot, isNotNull);
    expect(snapshot!.status, GenerationJobStatus.running);
    expect(snapshot.acceptedCount, 5);
    expect(snapshot.plannedCards, 10);
    expect(snapshot.isResumable, isTrue);
    expect(
      await planStore.latestResumableRunId(),
      _jobId,
      reason: 'сбой не закрывает прогон: «Продолжить» доступно',
    );
    expect(crashCapture.last.requests, hasLength(2));
    expect(crashCapture.last.requests.first.requestedCards, 10);

    // Новый экземпляр раннера — как после перезапуска приложения.
    final _GeneratorCapture resumeCapture = _GeneratorCapture();
    final PPathGenerationRunner restarted = _runner(
      database,
      planStore,
      () => 'unused-on-resume',
      (RoundGenerationScope scope) {
        final _RecordingGenerator generator = _RecordingGenerator(
          scope,
          (RoundRequest request, int call) async =>
              _reply(scope, request, request.requestedCards),
        );
        resumeCapture.generators.add(generator);
        return generator;
      },
    );

    final GenerationRunResult resumed = await restarted.resume(
      _jobId,
      GenerationRunRequest(
        documents: const <ParsedDocument>[],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Колода',
      ),
    );

    expect(resumeCapture.last.requests, hasLength(1));
    final RoundRequest request = resumeCapture.last.requests.single;
    expect(
      request.requestedCards,
      5,
      reason: 'готовые 5 карточек не запрашиваются повторно',
    );
    expect(
      request.units.single.attempt,
      2,
      reason: 'attempt продолжается со snapshot.attempt + 1',
    );
    expect(
      resumeCapture.last.scope.units.values.single.text,
      crashCapture.last.scope.units.values.single.text,
      reason: 'материал взят из снимка, документ повторно не парсится',
    );
    expect(resumed.cards, hasLength(10));
    expect(resumed.report!.accepted, 10);

    final GenerationPlanSnapshot done = (await planStore.loadSnapshot(_jobId))!;
    expect(done.status, GenerationJobStatus.done);
    expect(done.acceptedCount, 10);
    expect(
      await planStore.latestResumableRunId(),
      isNull,
      reason: 'после завершения прогон не висит в «Продолжить»',
    );
    expect(
      <String>{
        for (final row in await database.select(database.generationCards).get())
          row.cardId,
      },
      hasLength(10),
      reason: 'стабильные id: повтор resume не создал дублей',
    );
  });

  test(
    'кнопка «Отмена»: цикл прерывается, план помечается cancelled',
    () async {
      final GenerationCancellation cancellation = GenerationCancellation();
      final PPathGenerationRunner runner = _runner(
        database,
        planStore,
        () => _jobId,
        (RoundGenerationScope scope) =>
            _RecordingGenerator(scope, (RoundRequest request, int call) async {
              cancellation.cancel();
              return _reply(scope, request, 5);
            }),
      );

      await expectLater(
        runner.run(_request(), cancellation: cancellation),
        throwsA(
          isA<GenerationException>().having(
            (GenerationException error) => error.code,
            'code',
            GenerationErrorCode.cancelled,
          ),
        ),
      );

      final GenerationPlanSnapshot snapshot = (await planStore.loadSnapshot(
        _jobId,
      ))!;
      expect(snapshot.status, GenerationJobStatus.cancelled);
      expect(
        snapshot.acceptedCount,
        5,
        reason: 'принятое до отмены не теряется',
      );
      expect(await planStore.latestResumableRunId(), isNull);
      expect(await runner.resumableRun(), isNull);
    },
  );

  test('успешный прогон закрывает план и не оставляет «Продолжить»', () async {
    final PPathGenerationRunner runner = _runner(
      database,
      planStore,
      () => _jobId,
      (RoundGenerationScope scope) => _RecordingGenerator(
        scope,
        (RoundRequest request, int call) async =>
            _reply(scope, request, request.requestedCards),
      ),
    );

    final GenerationRunResult result = await runner.run(_request());

    expect(result.cards, hasLength(10));
    final GenerationPlanSnapshot done = (await planStore.loadSnapshot(_jobId))!;
    expect(done.status, GenerationJobStatus.done);
    expect(done.acceptedCount, 10);
    expect(await planStore.latestResumableRunId(), isNull);
    expect(await runner.resumableRun(), isNull);
    final GenerationJobRow job = await (database.select(
      database.generationJobs,
    )..where((table) => table.id.equals(_jobId))).getSingle();
    expect(job.status, GenerationJobStatus.done.wireName);
    expect(job.cardsCount, 10);
  });

  test('«Начать заново» отменяет сохранённый прогон идемпотентно', () async {
    final String text = _material();
    final SelectedUnits units = SelectedUnits(
      units: <Unit>[
        Unit(
          id: 'unit:a',
          fileId: _fileName,
          fileName: _fileName,
          headingPath: const <String>['Работа'],
          pageFrom: null,
          pageTo: null,
          charStart: 0,
          charEnd: text.length,
          tokenEstimate: 1,
          mass: 1,
          kind: UnitKind.theory,
          text: text,
        ),
      ],
    );
    await planStore.openPlan(
      jobId: _jobId,
      units: units,
      quotas: QuotaPlan(
        entries: const <GenerationQuota>[
          GenerationQuota(
            unitId: 'unit:a',
            target: 2,
            stretch: false,
            eligible: true,
          ),
        ],
        estimatedCapacity: 2,
        stretchCount: 0,
      ),
      coverage: CoverageState.fromUnits(units.units),
      now: const _FixedClock().now(),
    );
    expect(await planStore.latestResumableRunId(), _jobId);

    final PPathGenerationRunner runner = _runner(
      database,
      planStore,
      () => 'unused',
      (RoundGenerationScope scope) =>
          throw StateError('генератор не должен вызываться'),
    );
    await runner.cancelRun(_jobId);
    await runner.cancelRun(_jobId);

    expect(await planStore.latestResumableRunId(), isNull);
    final GenerationPlanSnapshot cancelled = (await planStore.loadSnapshot(
      _jobId,
    ))!;
    expect(cancelled.status, GenerationJobStatus.cancelled);
    expect(await runner.resumableRun(), isNull);

    // Отменённый прогон не возобновляется, и поздняя ошибка не перезаписывает
    // статус `cancelled` на `error`.
    await expectLater(
      runner.resume(
        _jobId,
        GenerationRunRequest(
          documents: const <ParsedDocument>[],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Колода',
        ),
      ),
      throwsArgumentError,
    );
    expect(
      (await planStore.loadSnapshot(_jobId))!.status,
      GenerationJobStatus.cancelled,
    );
  });
}
