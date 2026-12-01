// Resume-логика P7.2 на реальной drift-БД: цикл P4 + `DriftGenerationPlanStore`.
//
// Группа «г»: resume после падения между юнитами (состояние совпадает с
// сохранённым, `<coverage>` следующего запроса собран из БД), повторный запуск
// после коммита — no-op (проверка по счётчику вызовов генератора), отмена —
// `job.status = cancelled` и частичный результат как «черновик» предпросмотра.
//
// Роль production-адаптера «принято → saveAccepted» играет тест: конвейер
// принимает все карточки, а генератор сохраняет выданное до возврата ответа.
// Поток персистентности внутри цикла — проводка P4 (L264), в P7.2 не входит.
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/acceptance/card_validator_stages.dart';
import 'package:cardflow/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_plan_store.dart';
import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/acceptance/quota_contract.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/acceptance/round_result.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_error.dart';
import 'package:cardflow/domain/generation/generation_job.dart';
import 'package:cardflow/domain/generation/persistence/generation_plan_snapshot.dart';
import 'package:cardflow/domain/generation/persistence/plan_card_id.dart';
import 'package:cardflow/domain/generation/persistence/plan_unit_status.dart';
import 'package:cardflow/domain/generation/plan/quota_planner.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

const String _jobId = 'job-p7-2-flow';
final DateTime _now = DateTime.utc(2026, 12, 1, 9);

const String _impulseText = 'Импульс — это произведение массы на скорость.';
const String _forceText =
    'Сила — мера взаимодействия тел. Энергия — способность совершать работу.';
const String _workText = 'Работа — это произведение силы на перемещение.';

Unit _unit({required String id, required String text, UnitKind? kind}) {
  return Unit(
    id: id,
    fileId: 'методичка.pdf',
    fileName: 'методичка.pdf',
    headingPath: const <String>['Лабораторная работа № 5'],
    pageFrom: 3,
    pageTo: 4,
    charStart: 0,
    charEnd: text.length,
    tokenEstimate: 40,
    mass: 1.2,
    kind: kind ?? UnitKind.theory,
    text: text,
  );
}

SelectedUnits _planUnits() => SelectedUnits(
  units: <Unit>[
    _unit(id: 'unit:a', text: _impulseText),
    _unit(id: 'unit:b', text: _forceText),
    _unit(id: 'unit:c', text: _workText),
  ],
);

SelectedUnits _singleUnit() => SelectedUnits(
  units: <Unit>[_unit(id: 'unit:u', text: _impulseText)],
);

QuotaPlan _quotaPlan() => QuotaPlan(
  entries: const <GenerationQuota>[
    GenerationQuota(
      unitId: 'unit:a',
      target: 3,
      stretch: false,
      eligible: true,
    ),
    GenerationQuota(
      unitId: 'unit:b',
      target: 3,
      stretch: false,
      eligible: true,
    ),
    GenerationQuota(
      unitId: 'unit:c',
      target: 1,
      stretch: false,
      eligible: true,
    ),
  ],
  estimatedCapacity: 5,
  stretchCount: 0,
);

QuotaPlan _singleQuotaPlan() => QuotaPlan(
  entries: const <GenerationQuota>[
    GenerationQuota(
      unitId: 'unit:u',
      target: 2,
      stretch: false,
      eligible: true,
    ),
  ],
  estimatedCapacity: 2,
  stretchCount: 0,
);

CoverageState _planCoverage() =>
    CoverageState.fromElements(const <CoverageElement>[
      CoverageElement(
        id: 'cov:unit:a#0',
        unitId: 'unit:a',
        kind: TargetKind.definition,
        anchor: _impulseText,
      ),
      CoverageElement(
        id: 'cov:unit:b#0',
        unitId: 'unit:b',
        kind: TargetKind.definition,
        anchor: 'Сила — мера взаимодействия тел.',
      ),
      CoverageElement(
        id: 'cov:unit:b#1',
        unitId: 'unit:b',
        kind: TargetKind.definition,
        anchor: 'Энергия — способность совершать работу.',
      ),
      CoverageElement(
        id: 'cov:unit:c#0',
        unitId: 'unit:c',
        kind: TargetKind.definition,
        anchor: _workText,
      ),
    ]);

CoverageState _singleCoverage() =>
    CoverageState.fromElements(const <CoverageElement>[
      CoverageElement(
        id: 'cov:unit:u#0',
        unitId: 'unit:u',
        kind: TargetKind.definition,
        anchor: _impulseText,
      ),
    ]);

AcceptanceCard _card(String unitId, int attempt, int index) {
  return AcceptanceCard(<String, Object?>{
    'front': 'Вопрос $unitId $attempt-$index?',
    'back': 'Ответ $attempt-$index.',
    'card_type': 'basic',
  }, sourceUnitId: unitId);
}

AcceptanceCard _impulseCard() {
  return AcceptanceCard(<String, Object?>{
    'front': 'Что такое импульс?',
    'back': _impulseText,
    'card_type': 'basic',
  }, sourceUnitId: 'unit:a');
}

RoundReply _replyAll(RoundRequest request) {
  return RoundReply(
    units: <UnitReply>[
      for (final UnitCardRequest unit in request.units)
        UnitReply(
          unitId: unit.unitId,
          cards: <AcceptanceCard>[
            for (var index = 0; index < unit.requested; index++)
              _card(unit.unitId, unit.attempt, index),
          ],
        ),
    ],
  );
}

typedef _ReplyBuilder = Future<RoundReply> Function(
  RoundRequest request,
  int call,
);

final class _Generator implements GenerationRoundGenerator {
  _Generator(this.builder);

  final _ReplyBuilder builder;
  final List<RoundRequest> requests = <RoundRequest>[];

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    requests.add(request);
    return builder(request, requests.length - 1);
  }
}

CardAcceptancePipeline _pipeline() {
  return buildStandardAcceptancePipeline(
    validator: CardValidator(latexChecker: (String _) => true),
  );
}

/// Фейковый источник документов (P1): resume не должен его вызывать.
final class _DocumentSource {
  _DocumentSource(this.units);

  final SelectedUnits units;
  int parseCalls = 0;

  SelectedUnits parse() {
    parseCalls++;
    return units;
  }
}

void main() {
  late AppDatabase db;
  late DriftGenerationPlanStore store;
  late CoverageState coverage;

  setUp(() {
    db = AppDatabase.inMemory();
    store = DriftGenerationPlanStore(db);
  });

  tearDown(() async {
    await db.close();
  });

  /// Роль production-адаптера: принятые карточки юнита + покрытие — одной
  /// транзакцией store. Конвейер в тестах принимает всё, поэтому сохраняем
  /// ровно ответ генератора.
  Future<void> persist({
    required String unitId,
    required int attempt,
    required List<AcceptanceCard> cards,
  }) async {
    final List<GeneratedCard> generated = <GeneratedCard>[
      for (final AcceptanceCard card in cards)
        GeneratedCard(
          front: card.front,
          back: card.back,
          cardType: CardType.basic,
          unitId: unitId,
          quoteRef: 'цитата',
        ),
    ];
    var after = coverage;
    for (var index = 0; index < generated.length; index++) {
      after = after.acceptCard(
        cardId: planCardId(
          jobId: _jobId,
          unitId: unitId,
          partIndex: 0,
          attempt: attempt,
          cardIndex: index,
        ),
        front: generated[index].front,
        back: generated[index].back,
      );
    }
    await store.saveAccepted(
      jobId: _jobId,
      unitId: unitId,
      partIndex: 0,
      attempt: attempt,
      cards: generated,
      coverageUpdates: after.elements,
      now: _now,
    );
    coverage = after;
  }

  Future<List<GenerationCardRow>> cardRows() =>
      db.select(db.generationCards).get();

  test(
    'resume после падения между юнитами: состояние совпадает, <coverage> из БД',
    () async {
      coverage = _planCoverage();
      final _DocumentSource source = _DocumentSource(_planUnits());
      await store.openPlan(
        jobId: _jobId,
        units: source.parse(),
        quotas: _quotaPlan(),
        coverage: coverage,
        now: _now,
      );
      await store.saveRejections(
        jobId: _jobId,
        rejections: <CoverageRejection>[
          CoverageRejection(
            unitId: 'unit:b',
            frontHash: cardFrontHash('Лишняя карточка про силу'),
            reason: CardReasonCode.answerInFront,
          ),
        ],
        now: _now,
      );

      // Живой прогон: волна запросила unit:a/unit:b/unit:c, адаптер успел
      // сохранить принятое по unit:a и «упал» до unit:b.
      final _Generator crashing = _Generator((
        RoundRequest request,
        int call,
      ) async {
        final UnitCardRequest unitA = request.units.firstWhere(
          (UnitCardRequest unit) => unit.unitId == 'unit:a',
        );
        await persist(
          unitId: 'unit:a',
          attempt: unitA.attempt,
          cards: <AcceptanceCard>[_impulseCard()],
        );
        throw GenerationException(
          GenerationErrorCode.network,
          details: 'обрыв до unit:b',
        );
      });
      final GenerationRoundLoop first = GenerationRoundLoop(
        quotas: GenerationQuotas(
          plannedCards: 7,
          coverage: coverage,
          units: const <UnitQuota>[
            UnitQuota(id: 'unit:a', quota: 3),
            UnitQuota(id: 'unit:b', quota: 3),
            UnitQuota(id: 'unit:c', quota: 1),
          ],
        ),
        generator: crashing,
        pipeline: _pipeline(),
      );
      await expectLater(first.run(), throwsA(isA<GenerationException>()));

      final GenerationPlanSnapshot snapshot = (await store.loadSnapshot(
        _jobId,
      ))!;
      expect(snapshot.status, GenerationJobStatus.running);
      expect(snapshot.acceptedCount, 1);
      expect(snapshot.plannedCards, 7);
      expect(snapshot.remaining, 6);
      expect(snapshot.isResumable, isTrue);
      expect(snapshot.unitById('unit:a')!.status, PlanUnitStatus.inProgress);
      expect(snapshot.unitById('unit:a')!.quotaDone, 1);
      expect(snapshot.unitById('unit:a')!.attempt, 1);
      expect(snapshot.unitById('unit:b')!.quotaDone, 0);
      expect(await store.latestResumableRunId(), _jobId);
      // UI-подготовка (L270): данных «Продолжить (1 из 7)» достаточно.
      expect(
        await cardRows(),
        hasLength(1),
        reason: 'N = accepted_count, M = planned',
      );

      // Инвариант «цикл не оставил inconsistent state»: счётчики юнитов ==
      // карточкам, покрытие ссылается только на существующие карточки.
      final Set<String> cardIds = <String>{
        for (final PlanAcceptedCard card in snapshot.acceptedCards) card.cardId,
      };
      expect(
        snapshot.units.fold<int>(
          0,
          (int total, PlanUnitState unit) => total + unit.quotaDone,
        ),
        snapshot.acceptedCount,
      );
      for (final CoverageElement element in snapshot.coverage.elements) {
        for (final String cardId in element.cardIds) {
          expect(cardIds, contains(cardId));
        }
      }
      expect(
        snapshot.coverage.elements
            .firstWhere(
              (CoverageElement element) => element.id == 'cov:unit:a#0',
            )
            .status,
        CoverageStatus.covered,
      );

      // Возобновление: единственный вход — снимок (не документ).
      final _Generator resumer = _Generator((
        RoundRequest request,
        int call,
      ) async {
        for (final UnitCardRequest unit in request.units) {
          await persist(
            unitId: unit.unitId,
            attempt: unit.attempt,
            cards: <AcceptanceCard>[
              for (var index = 0; index < unit.requested; index++)
                _card(unit.unitId, unit.attempt, index),
            ],
          );
        }
        return _replyAll(request);
      });
      final GenerationRoundLoop loop = GenerationRoundLoop.fromSnapshot(
        snapshot: snapshot,
        generator: resumer,
        pipeline: _pipeline(),
      );
      final GenerationRoundResult result = await loop.resume(snapshot);

      expect(resumer.requests, hasLength(1));
      final RoundRequest resumed = resumer.requests.single;
      expect(
        <String, int>{
          for (final UnitCardRequest unit in resumed.units)
            unit.unitId: unit.requested,
        },
        <String, int>{'unit:a': 2, 'unit:b': 3, 'unit:c': 1},
      );
      expect(
        <String, int>{
          for (final UnitCardRequest unit in resumed.units)
            unit.unitId: unit.attempt,
        },
        <String, int>{'unit:a': 2, 'unit:b': 1, 'unit:c': 1},
      );
      expect(
        resumed.units
            .firstWhere((UnitCardRequest unit) => unit.unitId == 'unit:a')
            .coverageBlock,
        contains('покрыто: definition ×1'),
        reason: 'ранее закрытый элемент в фактическом <coverage> из БД',
      );
      expect(
        resumed.units
            .firstWhere((UnitCardRequest unit) => unit.unitId == 'unit:b')
            .coverageBlock,
        contains(
          '${cardFrontHash('Лишняя карточка про силу')} — answer_in_front',
        ),
        reason: 'ранее отклонённое в фактическом <coverage> из БД',
      );
      expect(
        source.parseCalls,
        1,
        reason: 'resume не парсит: план построен один раз, дальше — снимок',
      );
      expect(result.accepted, 7);
      expect(result.remaining, 0);
      expect(result.stopReason, RoundStopReason.done);

      await store.saveRound(
        jobId: _jobId,
        result: result,
        updates: loop.planUnitUpdates,
        now: _now,
      );
      final GenerationPlanSnapshot done = (await store.loadSnapshot(_jobId))!;
      expect(done.status, GenerationJobStatus.done);
      expect(done.acceptedCount, 7);
      expect(await cardRows(), hasLength(7));
      expect(
        <String>{
          for (final GenerationCardRow row in await cardRows()) row.cardId,
        },
        hasLength(7),
        reason: 'стабильные id: дублей после resume нет',
      );
    },
  );

  test(
    'повторный запуск после коммита — no-op, проверка по счётчику вызовов',
    () async {
      coverage = _singleCoverage();
      await store.openPlan(
        jobId: _jobId,
        units: _singleUnit(),
        quotas: _singleQuotaPlan(),
        coverage: coverage,
        now: _now,
      );
      final _Generator generator = _Generator((
        RoundRequest request,
        int call,
      ) async {
        for (final UnitCardRequest unit in request.units) {
          await persist(
            unitId: unit.unitId,
            attempt: unit.attempt,
            cards: <AcceptanceCard>[
              for (var index = 0; index < unit.requested; index++)
                _card(unit.unitId, unit.attempt, index),
            ],
          );
        }
        return _replyAll(request);
      });
      final GenerationRoundLoop loop = GenerationRoundLoop(
        quotas: GenerationQuotas(
          plannedCards: 2,
          coverage: coverage,
          units: const <UnitQuota>[UnitQuota(id: 'unit:u', quota: 2)],
        ),
        generator: generator,
        pipeline: _pipeline(),
      );
      final GenerationRoundResult first = await loop.run();
      await store.saveRound(
        jobId: _jobId,
        result: first,
        updates: loop.planUnitUpdates,
        now: _now,
      );
      final GenerationPlanSnapshot done = (await store.loadSnapshot(_jobId))!;
      expect(done.status, GenerationJobStatus.done);
      expect(await cardRows(), hasLength(2));

      final _Generator noop = _Generator(
        (RoundRequest request, int call) =>
            throw StateError('генератор не должен вызываться'),
      );
      final GenerationRoundLoop again = GenerationRoundLoop.fromSnapshot(
        snapshot: done,
        generator: noop,
        pipeline: _pipeline(),
      );
      final GenerationRoundResult repeat = await again.resume(done);

      expect(noop.requests, isEmpty, reason: 'проверка по счётчику вызовов');
      expect(repeat.generatorCalls, 0);
      expect(repeat.httpCalls, 0);
      expect(repeat.accepted, 2);
      expect(repeat.remaining, 0);
      expect(await cardRows(), hasLength(2), reason: 'дублей не появилось');
      await expectLater(
        store.markCancelled(jobId: _jobId),
        throwsArgumentError,
      );
    },
  );

  test(
    'отмена: job cancelled, частичный результат — черновик предпросмотра',
    () async {
      coverage = _singleCoverage();
      await store.openPlan(
        jobId: _jobId,
        units: _singleUnit(),
        quotas: _singleQuotaPlan(),
        coverage: coverage,
        now: _now,
      );
      await persist(
        unitId: 'unit:u',
        attempt: 1,
        cards: <AcceptanceCard>[_impulseCard()],
      );
      expect(await store.latestResumableRunId(), _jobId);

      await store.markCancelled(jobId: _jobId);
      await store.markCancelled(jobId: _jobId);

      final GenerationJobRow job = await (db.select(
        db.generationJobs,
      )..where((table) => table.id.equals(_jobId))).getSingle();
      expect(job.status, GenerationJobStatus.cancelled.wireName);
      expect(job.cardsCount, 1);

      final GenerationPlanSnapshot snapshot = (await store.loadSnapshot(
        _jobId,
      ))!;
      expect(snapshot.status, GenerationJobStatus.cancelled);
      expect(snapshot.acceptedCount, 1);
      final PlanAcceptedCard draft = snapshot.acceptedCards.single;
      expect(draft.card.front, 'Что такое импульс?');
      expect(draft.card.back, _impulseText);
      expect(
        draft.card.questionImages,
        isEmpty,
        reason: 'байты картинок не пишутся — P8',
      );
      expect(await store.latestResumableRunId(), isNull);

      final GenerationRoundLoop loop = GenerationRoundLoop.fromSnapshot(
        snapshot: snapshot,
        generator: _Generator(
          (RoundRequest request, int call) =>
              throw StateError('генератор не должен вызываться'),
        ),
        pipeline: _pipeline(),
      );
      await expectLater(loop.resume(snapshot), throwsArgumentError);
      await expectLater(
        store.markCancelled(jobId: 'no-such-job'),
        throwsArgumentError,
      );
    },
  );
}
