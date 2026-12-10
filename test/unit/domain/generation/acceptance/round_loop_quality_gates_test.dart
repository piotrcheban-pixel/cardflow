import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/acceptance/card_validator_stages.dart';
import 'package:tezo/api/generation/acceptance/near_duplicate_stage.dart';
import 'package:tezo/api/generation/validation/card_validator.dart'
    hide CardVerdict;
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/acceptance/quota_contract.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';

/// P1 (ADR-089): заказ N исполняется **точно**, хотя часть карточек отклоняют
/// детерминированные стадии приёмки.
///
/// Требование: система сама инициирует новые генерирующие вызовы, пока не
/// наберёт N валидных карточек; мусор ради цифры не принимается. Отклонённая
/// карточка не занимает слот — квота возвращается, недостачу закрывает добор.
void main() {
  test('50 из 50: служебные вопросы отброшены, добор добирает заказ', () async {
    const int planned = 50;
    final List<AcceptanceCard> accepted = <AcceptanceCard>[];
    final _Generator generator = _Generator(
      (int call, int index, int global) => AcceptanceCard(<String, Object?>{
        'front': 'Вопрос u $call-$index о предмете?',
        'back': 'Ответ $call-$index.',
        'card_type': 'basic',
      }, sourceUnitId: 'u'),
      firstWavePollution: true,
    );

    final GenerationRoundLoop loop = _loop(
      planned: planned,
      generator: generator,
      batchStages: const <CardBatchAcceptanceStage>[],
      onAccepted: accepted.add,
    );
    final GenerationRoundResult result = await loop.run();

    expect(result.accepted, planned, reason: 'ровно N валидных карточек');
    expect(
      generator.requests.length,
      greaterThan(1),
      reason: 'после отказов приёмки нужен добор',
    );
    expect(
      result.rejectedByReason[CardReasonCode.organizationalTrivia],
      5,
      reason: 'служебные вопросы отброшены детерминированно',
    );
    expect(accepted, hasLength(planned));
    for (final AcceptanceCard card in accepted) {
      expect(card.front, isNot(contains('журнале')));
    }
  });

  test(
    'дубль возвращает слот: 5 из 5 при одном повторе в первой волне',
    () async {
      const int planned = 5;
      final NearDuplicateCardStage nearDuplicate = NearDuplicateCardStage();
      final _Generator generator = _Generator(
        (int call, int index, int global) =>
            _real(global: global, duplicate: call == 0 && index == 1),
        firstWavePollution: false,
      );

      final GenerationRoundLoop loop = _loop(
        planned: planned,
        generator: generator,
        batchStages: <CardBatchAcceptanceStage>[nearDuplicate],
        onAccepted: (AcceptanceCard _) {},
      );
      final GenerationRoundResult result = await loop.run();

      expect(result.accepted, planned, reason: 'слот дубля забрал добор');
      expect(
        result.rejectedByReason[CardReasonCode.nearDuplicate],
        1,
        reason: 'повтор отклонён стадией почти-дублей',
      );
      expect(generator.requests.length, greaterThan(1));
    },
  );
}

/// Реальные (различные по смыслу) вопросы: SimHash не должен их склеивать.
const List<String> _realQuestions = <String>[
  'Каким прибором измеряют силу тока в цепи?',
  'В каких единицах выражают электрическое сопротивление?',
  'Почему вольтметр включают параллельно участку цепи?',
  'Как изменяется общее сопротивление при параллельном соединении?',
  'Чему равна синхронная частота вращения при двух парах полюсов?',
  'Каково назначение теплового реле в цепи двигателя?',
  'Что происходит с ротором при увеличении нагрузки на валу?',
  'По какой формуле вычисляют мощность на валу двигателя?',
  'Для чего нужен блокировочный контакт в цепи управления?',
  'Какая опасность возникает при коротком замыкании одной из фаз?',
];

AcceptanceCard _real({required int global, required bool duplicate}) {
  // Вторая карточка первой волны дублирует первую — ровно один повтор; все
  // остальные вопросы берутся из списка по порядку и различны.
  final int source = duplicate ? 0 : global;
  return AcceptanceCard(<String, Object?>{
    'front': _realQuestions[source % _realQuestions.length],
    'back': 'Ответ по существу предмета.',
    'card_type': 'basic',
  }, sourceUnitId: 'u');
}

GenerationRoundLoop _loop({
  required int planned,
  required _Generator generator,
  required List<CardBatchAcceptanceStage> batchStages,
  required void Function(AcceptanceCard card) onAccepted,
}) {
  return GenerationRoundLoop(
    quotas: GenerationQuotas(
      plannedCards: planned,
      units: <UnitQuota>[UnitQuota(id: 'u', quota: planned)],
    ),
    generator: generator,
    pipeline: buildStandardAcceptancePipeline(
      validator: CardValidator(latexChecker: (String _) => true),
      batchStages: batchStages,
    ),
    unitTexts: const <String, String>{
      'u': 'Электрическая цепь. Закон Ома. Мощность. Напряжение. Ток.',
    },
    onAccepted: (String unitId, AcceptanceCard card, String cardId) async {
      onAccepted(card);
    },
  );
}

/// Фейковый генератор: количество карточек — по запросу, первая волна может
/// отдавать «мусор» (служебные вопросы) вместо части вопросов.
final class _Generator implements GenerationRoundGenerator {
  _Generator(this.build, {required this.firstWavePollution});

  final AcceptanceCard Function(int call, int index, int global) build;
  final bool firstWavePollution;
  final List<RoundRequest> requests = <RoundRequest>[];
  int _emitted = 0;

  @override
  Future<RoundReply> generate(RoundRequest request) async {
    requests.add(request);
    final int call = requests.length - 1;
    return RoundReply(
      units: <UnitReply>[
        for (final UnitCardRequest unit in request.units)
          UnitReply(
            unitId: unit.unitId,
            cards: <AcceptanceCard>[
              for (var index = 0; index < unit.requested; index++)
                firstWavePollution && call == 0 && index < 5
                    ? AcceptanceCard(<String, Object?>{
                        'front': 'Под каким номером в журнале работа $index?',
                        'back': '5',
                        'card_type': 'basic',
                      }, sourceUnitId: unit.unitId)
                    : build(call, index, _emitted++),
            ],
          ),
      ],
    );
  }
}
