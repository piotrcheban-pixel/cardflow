import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/payload_card_caller.dart';
import 'package:cardflow/api/generation/unit_cards_generator.dart';
import 'package:cardflow/domain/generation/acceptance/round_loop.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_request.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

import '../../../helpers/generation_fakes.dart';

/// Задача «Ускорение генерации»: запросы по юнитам идут параллельно
/// (ограниченная конкурентность), ответы возвращаются в порядке запроса,
/// ни один юнит не теряется.
void main() {
  test(
    'три юнита запрашиваются одновременно, ответы в порядке запроса',
    () async {
      final _TrackingCaller caller = _TrackingCaller(
        delay: const Duration(milliseconds: 20),
      );
      final List<Unit> units = <Unit>[
        _unit('unit:1', 'Первый закон Ньютона: тело сохраняет покой.'),
        _unit('unit:2', 'Второй закон Ньютона: сила равна массе на ускорение.'),
        _unit(
          'unit:3',
          'Третий закон Ньютона: действие равно противодействию.',
        ),
      ];
      final UnitCardsGenerator generator = UnitCardsGenerator(
        caller: caller,
        account: testProviderAccount(modelId: 'deepseek-chat'),
        units: <String, Unit>{for (final Unit unit in units) unit.id: unit},
      );

      final RoundReply reply = await generator.generate(
        RoundRequest(
          round: 1,
          kind: RoundRequestKind.initial,
          units: <UnitCardRequest>[
            for (final Unit unit in units)
              UnitCardRequest(unitId: unit.id, requested: 2, coverageBlock: ''),
          ],
        ),
      );

      expect(
        caller.maxActive,
        3,
        reason:
            'запросы по юнитам должны идти параллельно (concurrency = 3), '
            'а не последовательно; фактическая максимальная конкурентность: '
            '${caller.maxActive}',
      );
      expect(reply.units.map((UnitReply unit) => unit.unitId), <String>[
        'unit:1',
        'unit:2',
        'unit:3',
      ], reason: 'порядок ответов обязан совпадать с порядком запроса');
      expect(reply.units, hasLength(3));
      for (final UnitReply unit in reply.units) {
        expect(unit.cards, hasLength(2), reason: 'квота юнита выполнена');
      }
      expect(reply.httpCalls, 3);
      expect(generator.returnedCards, 6);
      expect(generator.httpCalls, 3);
    },
  );
}

Unit _unit(String id, String text) => Unit(
  id: id,
  fileId: 'file.txt',
  fileName: 'file.txt',
  headingPath: <String>['Раздел', id],
  pageFrom: null,
  pageTo: null,
  charStart: 0,
  charEnd: text.length,
  tokenEstimate: 10,
  mass: 1,
  kind: UnitKind.theory,
  text: text,
);

/// Фейк модели: считает одновременные вызовы и держит их `delay`, чтобы
/// последовательная реализация дала `maxActive == 1`.
class _TrackingCaller implements PayloadCardCaller {
  _TrackingCaller({required this.delay});

  final Duration delay;
  int active = 0;
  int maxActive = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    active++;
    if (active > maxActive) maxActive = active;
    try {
      await Future<void>.delayed(delay);
      payloadSink?.call(<Map<String, Object?>>[
        for (var index = 0; index < request.limit; index++)
          <String, Object?>{
            'front': 'Вопрос $index',
            'back': 'Ответ $index',
            'card_type': 'basic',
            'source_excerpt': request.materialsText,
          },
      ], null);
      return GenerationResult(
        provider: GenerationProvider.openai,
        model: request.account.modelId,
        promptVersion: promptVersion,
        cards: const <GeneratedCard>[],
        usage: const TokenUsage(
          promptTokens: 10,
          completionTokens: 5,
          totalTokens: 15,
        ),
      );
    } finally {
      active--;
    }
  }
}
