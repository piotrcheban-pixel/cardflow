import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/packed_unit_cards_generator.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';
import 'package:tezo/domain/generation/shortfall_reason.dart';

import '../../../helpers/generation_fakes.dart';

/// S2-R2 §8.3: упаковочный генератор на фейковом [PayloadCardCaller].
///
/// Проверяется: один HTTP-вызов на пак нескольких юнитов, квоты и материалы
/// запроса, раскладка ответа, правило `fewFacts` §5.4, обрыв/спасение и
/// защитный выключатель «по одному юниту».
void main() {
  const String textPrefix =
      'Сила — это мера взаимодействия тел, измеряемая в ньютонах. '
      'Второй закон Ньютона связывает силу, массу и ускорение тела.';

  Unit unit(String id, {String fileId = 'doc.txt', int tokenEstimate = 60}) {
    return Unit(
      id: id,
      fileId: fileId,
      fileName: fileId,
      headingPath: <String>['Работа', id],
      pageFrom: null,
      pageTo: null,
      charStart: 0,
      charEnd: textPrefix.length,
      tokenEstimate: tokenEstimate,
      mass: 1,
      kind: UnitKind.theory,
      // Id — в начале текста: цитата (первые 120 симв.) уникальна для юнита,
      // иначе маршрутизация честно отнесла бы все карточки первому.
      text: 'Юнит $id. $textPrefix',
    );
  }

  Map<String, Unit> unitsOf(List<String> ids) => <String, Unit>{
    for (final String id in ids) id: unit(id),
  };

  List<UnitCardRequest> requestsOf(Map<String, int> quotas) {
    return <UnitCardRequest>[
      for (final MapEntry<String, int> entry in quotas.entries)
        UnitCardRequest(
          unitId: entry.key,
          requested: entry.value,
          coverageBlock: '',
        ),
    ];
  }

  test(
    '8 юнитов по 1 карточке → 1 вызов модели, ответ на каждый юнит',
    () async {
      final List<String> ids = <String>[
        for (var index = 0; index < 8; index++) 'unit:$index',
      ];
      final _ScriptedCaller caller = _ScriptedCaller(
        unitTexts: <String, String>{
          for (final String id in ids) id: unitsOf(ids)[id]!.text,
        },
      );
      final PackedUnitCardsGenerator generator = PackedUnitCardsGenerator(
        caller: caller,
        account: testProviderAccount(),
        units: unitsOf(ids),
        limits: const UnitPackLimits(),
      );

      final RoundReply reply = await generator.generate(
        RoundRequest(
          round: 1,
          kind: RoundRequestKind.initial,
          units: requestsOf(<String, int>{for (final String id in ids) id: 1}),
        ),
      );

      expect(caller.calls, 1, reason: '8 юнитов ушли одним cards-вызовом');
      expect(reply.httpCalls, 1);
      expect(generator.httpCalls, 1);
      expect(generator.packs, 1);
      expect(reply.units, hasLength(8), reason: 'UnitReply на каждый юнит');
      expect(reply.units.map((UnitReply value) => value.unitId).toList(), ids);
      for (final UnitReply value in reply.units) {
        expect(value.cards, hasLength(1));
      }
      expect(generator.returnedCards, 8);
      expect(
        generator.returnedByUnit.values.fold<int>(
          0,
          (int sum, int v) => sum + v,
        ),
        8,
        reason: 'returnedByUnit суммарно == числу карточек от caller',
      );
      final GenerationRequest sent = caller.requests.single;
      expect(sent.limit, 8);
      expect(sent.unitQuotas, hasLength(8));
      expect(
        sent.unitQuotas
            .map((GenerationUnitQuota quota) => quota.unitId)
            .toList(),
        ids,
      );
      expect(
        RegExp('## \\[').allMatches(sent.materialsText).length,
        8,
        reason: 'в материалах все 8 юнитов',
      );
      expect(
        sent.maxOutputTokens,
        7412,
        reason:
            '8 × 250 × 1,2 + 512 + 4500 = 7 412 (S2-R3-2; после A6 у DeepSeek '
            'снова reasoning включён, резерв рассуждения применяется)',
      );
    },
  );

  test('fewFacts не проставляется, если модель не сказала fewFacts', () async {
    final List<String> ids = <String>['unit:1', 'unit:2', 'unit:3'];
    final Map<String, Unit> units = unitsOf(ids);
    final _ScriptedCaller caller = _ScriptedCaller(
      unitTexts: <String, String>{
        for (final String id in ids) id: units[id]!.text,
      },
      // Паку недодали: 2+1 из 4 запрошенных, third unit — 0.
      counts: <String, int>{'unit:1': 2, 'unit:2': 1, 'unit:3': 0},
    );
    final PackedUnitCardsGenerator generator = PackedUnitCardsGenerator(
      caller: caller,
      account: testProviderAccount(modelId: 'deepseek-chat'),
      units: units,
    );

    final RoundReply reply = await generator.generate(
      RoundRequest(
        round: 1,
        kind: RoundRequestKind.initial,
        units: requestsOf(<String, int>{'unit:1': 2, 'unit:2': 1, 'unit:3': 1}),
      ),
    );

    expect(caller.calls, 1);
    for (final UnitReply value in reply.units) {
      expect(
        value.fewFacts,
        isFalse,
        reason: 'модель не сообщала fewFacts — серия исчерпания не растёт',
      );
      expect(value.shortfallReason, isNull);
    }
  });

  test('fewFacts только «голодному» юниту пака', () async {
    final List<String> ids = <String>['unit:1', 'unit:2', 'unit:3'];
    final Map<String, Unit> units = unitsOf(ids);
    final _ScriptedCaller caller = _ScriptedCaller(
      unitTexts: <String, String>{
        for (final String id in ids) id: units[id]!.text,
      },
      counts: <String, int>{'unit:1': 2, 'unit:2': 1, 'unit:3': 0},
      shortfall: ShortfallReason.fewFacts,
    );
    final PackedUnitCardsGenerator generator = PackedUnitCardsGenerator(
      caller: caller,
      account: testProviderAccount(modelId: 'deepseek-chat'),
      units: units,
    );

    final RoundReply reply = await generator.generate(
      RoundRequest(
        round: 1,
        kind: RoundRequestKind.initial,
        units: requestsOf(<String, int>{'unit:1': 2, 'unit:2': 1, 'unit:3': 1}),
      ),
    );

    final Map<String, bool> fewFacts = <String, bool>{
      for (final UnitReply value in reply.units) value.unitId: value.fewFacts,
    };
    expect(fewFacts['unit:1'], isFalse);
    expect(fewFacts['unit:2'], isFalse);
    expect(fewFacts['unit:3'], isTrue, reason: 'юнит не получил ни карточки');
    for (final UnitReply value in reply.units) {
      expect(
        value.shortfallReason,
        isNull,
        reason: 'причина пака не освобождает квоту (GH-02)',
      );
    }
  });

  test(
    'duplicates/outOfScope не дают fewFacts и не освобождают квоту',
    () async {
      final List<String> ids = <String>['unit:1', 'unit:2'];
      final Map<String, Unit> units = unitsOf(ids);
      final _ScriptedCaller caller = _ScriptedCaller(
        unitTexts: <String, String>{
          for (final String id in ids) id: units[id]!.text,
        },
        shortfall: ShortfallReason.duplicates,
      );
      final PackedUnitCardsGenerator generator = PackedUnitCardsGenerator(
        caller: caller,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        units: units,
      );

      final RoundReply reply = await generator.generate(
        RoundRequest(
          round: 1,
          kind: RoundRequestKind.initial,
          units: requestsOf(<String, int>{'unit:1': 1, 'unit:2': 1}),
        ),
      );

      for (final UnitReply value in reply.units) {
        expect(value.fewFacts, isFalse);
        expect(value.shortfallReason, isNull);
      }
    },
  );

  test(
    'обрыв ответа: truncatedChunks/спасённые — у первого юнита пака',
    () async {
      final List<String> ids = <String>['unit:1', 'unit:2', 'unit:3'];
      final Map<String, Unit> units = unitsOf(ids);
      final _ScriptedCaller caller = _ScriptedCaller(
        unitTexts: <String, String>{
          for (final String id in ids) id: units[id]!.text,
        },
        counts: <String, int>{'unit:1': 1, 'unit:2': 1, 'unit:3': 1},
        truncated: true,
        salvaged: 3,
      );
      final PackedUnitCardsGenerator generator = PackedUnitCardsGenerator(
        caller: caller,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        units: units,
      );

      final RoundReply reply = await generator.generate(
        RoundRequest(
          round: 1,
          kind: RoundRequestKind.initial,
          units: requestsOf(<String, int>{
            'unit:1': 1,
            'unit:2': 1,
            'unit:3': 1,
          }),
        ),
      );

      final UnitReply first = reply.units.first;
      expect(first.truncatedChunks, 1);
      expect(first.salvagedCards, 3);
      for (final UnitReply value in reply.units.skip(1)) {
        expect(
          value.truncatedChunks,
          0,
          reason: 'обрыв считается один раз на пак',
        );
        expect(value.salvagedCards, 0);
      }
      expect(
        reply.units.fold<int>(
          0,
          (int sum, UnitReply value) => sum + value.cards.length,
        ),
        3,
      );
    },
  );

  test(
    'выключатель: 2 пака с unrouted > 35 % → остаток по одному юниту',
    () async {
      final List<String> ids = <String>[
        for (var index = 0; index < 8; index++) 'unit:$index',
      ];
      final Map<String, Unit> units = unitsOf(ids);
      final _ScriptedCaller caller = _ScriptedCaller(
        unitTexts: <String, String>{
          for (final String id in ids) id: units[id]!.text,
        },
        unrouteFirstPackedCalls: 2,
      );
      final PackedUnitCardsGenerator generator = PackedUnitCardsGenerator(
        caller: caller,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        units: units,
        concurrency: 1,
        limits: const UnitPackLimits(maxCards: 3, maxUnits: 3),
      );

      final RoundReply reply = await generator.generate(
        RoundRequest(
          round: 1,
          kind: RoundRequestKind.initial,
          units: requestsOf(<String, int>{for (final String id in ids) id: 1}),
        ),
      );

      expect(generator.packUnsafe, isTrue);
      expect(reply.units, hasLength(8));
      expect(caller.requests, hasLength(4), reason: '2 пака + 2 одиночных');
      expect(caller.requests[0].unitQuotas, hasLength(3));
      expect(caller.requests[1].unitQuotas, hasLength(3));
      expect(
        caller.requests[2].unitQuotas,
        isEmpty,
        reason: 'после выключателя — по одному юниту',
      );
      expect(caller.requests[3].unitQuotas, isEmpty);
      expect(generator.unroutedCards, greaterThan(0));
    },
  );

  test(
    'раунд починки (repairItems) — отказ, как у UnitCardsGenerator',
    () async {
      final PackedUnitCardsGenerator generator = PackedUnitCardsGenerator(
        caller: _ScriptedCaller(unitTexts: const <String, String>{}),
        account: testProviderAccount(modelId: 'deepseek-chat'),
        units: unitsOf(<String>['unit:1']),
      );

      await expectLater(
        generator.generate(
          RoundRequest(
            round: 1,
            kind: RoundRequestKind.repair,
            units: <UnitCardRequest>[
              UnitCardRequest(
                unitId: 'unit:1',
                requested: 0,
                coverageBlock: '',
                repairItems: <CardRepairItem>[
                  CardRepairItem(
                    id: 'fix-1',
                    front: 'Вопрос',
                    back: 'Ответ',
                    fixHint: 'уточнить',
                  ),
                ],
              ),
            ],
          ),
        ),
        throwsA(isA<UnsupportedError>()),
      );
    },
  );
}

/// Фейковый вызов модели, отвечающий по структуре запроса.
class _ScriptedCaller implements PayloadCardCaller {
  _ScriptedCaller({
    required this.unitTexts,
    this.counts = const <String, int>{},
    this.shortfall,
    this.truncated = false,
    this.salvaged = 0,
    this.unrouteFirstPackedCalls = 0,
  });

  final Map<String, String> unitTexts;

  /// Переопределение числа карточек по юниту (`null` — ровно квота).
  final Map<String, int> counts;
  final ShortfallReason? shortfall;
  final bool truncated;
  final int salvaged;

  /// Столько первых **паковых** вызовов вернут цитаты вне всех юнитов.
  final int unrouteFirstPackedCalls;

  final List<GenerationRequest> requests = <GenerationRequest>[];

  int get calls => requests.length;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    requests.add(request);
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[];
    final bool unroute =
        request.unitQuotas.length >= 2 && calls <= unrouteFirstPackedCalls;
    if (request.unitQuotas.length >= 2) {
      for (final GenerationUnitQuota quota in request.unitQuotas) {
        final int count = counts[quota.unitId] ?? (unroute ? 2 : quota.cards);
        for (var index = 0; index < count; index++) {
          cards.add(_card(quota.unitId, index, unroute: unroute));
        }
      }
    } else {
      final String? unitId = _unitIdOf(request.materialsText);
      final int count = unitId == null
          ? request.limit
          : counts[unitId] ?? request.limit;
      for (var index = 0; index < count; index++) {
        cards.add(_card(unitId ?? 'unit:x', index));
      }
    }
    payloadSink?.call(cards, shortfall);
    return payloadCallResult(truncated: truncated, salvagedCards: salvaged);
  }

  Map<String, Object?> _card(String unitId, int index, {bool unroute = false}) {
    final String excerpt = unroute
        ? 'квантовая запутанность описывает корреляцию квантовых состояний '
              'и не встречается в материале $unitId-$index'
        : _excerptOf(unitId);
    return <String, Object?>{
      'front': 'Что характеризует ${unitId.replaceAll(':', '')}-$index?',
      'back': 'Ответ ${unitId.replaceAll(':', '')}-$index',
      'card_type': 'basic',
      'source_excerpt': excerpt,
    };
  }

  String _excerptOf(String unitId) {
    final String text = unitTexts[unitId] ?? textFallback;
    return text.length <= 120 ? text : text.substring(0, 120);
  }

  static const String textFallback =
      'Материал запроса без текста — этой цитаты нет ни в одном юните плана.';

  static String? _unitIdOf(String materials) {
    final RegExpMatch? match = RegExp(
      r'^## \[([^\]\n]+)\]',
      multiLine: true,
    ).firstMatch(materials);
    return match?.group(1);
  }
}
