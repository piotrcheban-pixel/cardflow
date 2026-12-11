/// W4 (S5-P1b): проводка скелета концептов в генератор карточек по юнитам.
///
/// Контракт:
/// * один скелет-вызов на юнит за прогон — части квоты и повторные волны
///   берут кэш (`skeletonCache` общий между генераторами);
/// * наливка всех частей идёт с `reasoningOverride == ReasoningMode.disabled`
///   (единственный reasoning-вызов — сам скелет);
/// * скелет доезжает до промпта: `GenerationRequest.skeletonBlock` превращается
///   в блок `<skeleton>` в стабильном префиксе каждой наливочной части;
/// * `FilterMask` отсекает концепты запрещённых `ConceptType` до промпта;
/// * пустой скелет — fail-open: число наливочных запросов и квоты GH-02
///   (`Σ частей == requested`, `accepted ≤ planned`) не меняются.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/generation/unit_cards_generator.dart';
import 'package:tezo/core/intent/filter_mask.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

import '../helpers/generation_fakes.dart';

void main() {
  const String unitText1 =
      'Первый закон Ньютона: тело сохраняет состояние покоя или '
      'равномерного прямолинейного движения, если на него не действуют силы.';
  const String unitText2 =
      'Второй закон Ньютона: ускорение тела прямо пропорционально '
      'приложенной силе и обратно пропорционально массе тела.';

  Unit unitOf(String id, String text) => Unit(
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

  String unitIdOf(String materials) {
    final RegExpMatch? match = RegExp(r'## \[([^\]]+)\]').firstMatch(materials);
    return match!.group(1)!;
  }

  /// Фейк модели: отдаёт ровно `limit` карточек своего юнита.
  Future<GenerationResult> echoCards(
    GenerationRequest request,
    int call,
    CardPayloadSink? sink,
  ) async {
    final String unitId = unitIdOf(request.materialsText);
    sink?.call(<Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': '$unitId — вопрос $index',
          'back': 'ответ',
          'card_type': 'basic',
          'source_excerpt': request.materialsText,
        },
    ], null);
    return payloadCallResult();
  }

  /// Фейковый порт скелета: считает вызовы и отдаёт 3 концепта юнита.
  ///
  /// [empty] — fail-open: вызыватель вернул пустой скелет (битый/оборванный
  /// ответ модели), генерация обязана продолжиться без подсказки.
  _FakeSkeletonCaller skeletonCallerOf({bool empty = false}) =>
      _FakeSkeletonCaller(empty: empty);

  UnitCardsGenerator generatorOf(
    FakePayloadCardCaller caller, {
    Map<String, Unit>? units,
    bool hybridReasoning = false,
    ReasoningMode? baseReasoning,
    ConceptSkeletonCaller? skeletonCaller,
    ConceptSkeletonSettings? skeletonSettings,
    Map<String, ConceptSkeleton>? skeletonCache,
    FilterMask skeletonMask = FilterMask.empty,
  }) => UnitCardsGenerator(
    caller: caller,
    account: testProviderAccount(modelId: 'deepseek-flash'),
    units: units ?? <String, Unit>{'unit:1': unitOf('unit:1', unitText1)},
    concurrency: 1,
    hybridReasoning: hybridReasoning,
    baseReasoning: baseReasoning,
    skeletonCaller: skeletonCaller,
    skeletonSettings: skeletonSettings,
    skeletonCache: skeletonCache,
    skeletonMask: skeletonMask,
  );

  RoundRequest wave(
    int round,
    RoundRequestKind kind,
    Map<String, int> quotas,
  ) => RoundRequest(
    round: round,
    kind: kind,
    units: <UnitCardRequest>[
      for (final MapEntry<String, int> entry in quotas.entries)
        UnitCardRequest(
          unitId: entry.key,
          requested: entry.value,
          coverageBlock: '',
        ),
    ],
  );

  /// Пользовательское сообщение production-сборщиком из полей запроса: так
  /// проверяется, что скелет реально попадает в `<skeleton>` каждой части.
  String userContentOf(GenerationRequest request) => buildGenerationUserContent(
    materialsText: request.materialsText,
    limit: request.limit,
    skeletonBlock: request.skeletonBlock,
  );

  test(
    'один скелет-вызов на юнит: части квоты и вторая волна берут кэш',
    () async {
      final FakePayloadCardCaller caller = FakePayloadCardCaller(
        onGenerate: echoCards,
      );
      final _FakeSkeletonCaller skeleton = skeletonCallerOf();
      final Map<String, ConceptSkeleton> cache = <String, ConceptSkeleton>{};
      final UnitCardsGenerator generator = generatorOf(
        caller,
        skeletonCaller: skeleton,
        skeletonSettings: const ConceptSkeletonSettings(),
        skeletonCache: cache,
      );

      // Квота 30 > kRoundMaxCardsPerRequest (25): ровно две части; вторая волна
      // (добор) — третий наливочный запрос одного и того же юнита.
      final RoundReply firstWave = await generator.generate(
        wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 30}),
      );
      final RoundReply secondWave = await generator.generate(
        wave(2, RoundRequestKind.topUp, <String, int>{'unit:1': 2}),
      );

      expect(skeleton.calls, 1, reason: 'скелет строится один раз на юнит');
      expect(skeleton.unitIds, <String>['unit:1']);
      expect(cache.keys, <String>[
        'unit:1',
      ], reason: 'скелет кэширован по unitId');
      expect(cache['unit:1']!.concepts, hasLength(3));

      expect(caller.requests, hasLength(3));
      final List<int> limits = <int>[
        for (final GenerationRequest request in caller.requests) request.limit,
      ];
      expect(limits, <int>[
        kRoundMaxCardsPerRequest,
        5,
        2,
      ], reason: 'скелет не меняет разбиение квоты на части');

      // GH-02: наливочные части покрывают ровно заказ каждой волны.
      expect(limits[0] + limits[1], 30);
      expect(firstWave.units.single.cards, hasLength(30));
      expect(secondWave.units.single.cards, hasLength(2));

      GenerationRequest? previous;
      for (final GenerationRequest request in caller.requests) {
        expect(
          request.reasoningOverride,
          ReasoningMode.disabled,
          reason: 'наливка идёт без рассуждения',
        );
        expect(request.skeletonBlock, isNotNull);
        expect(request.skeletonBlock, contains('- c1 | definition |'));
        final String content = userContentOf(request);
        expect(content, contains('<skeleton>'));
        expect(
          content.indexOf('<skeleton>'),
          lessThan(content.indexOf('<task>')),
          reason: 'скелет — в стабильном префиксе, до изменяемого хвоста',
        );
        if (previous != null) {
          expect(
            request.skeletonBlock,
            previous.skeletonBlock,
            reason: 'скелет юнита одинаков во всех частях и волнах',
          );
        }
        previous = request;
      }
    },
  );

  test(
    'общий skeletonCache: второй генератор не повторяет скелет-вызов',
    () async {
      final Map<String, ConceptSkeleton> cache = <String, ConceptSkeleton>{};
      final _FakeSkeletonCaller skeleton = skeletonCallerOf();
      const ConceptSkeletonSettings settings = ConceptSkeletonSettings();

      final FakePayloadCardCaller caller = FakePayloadCardCaller(
        onGenerate: echoCards,
      );
      await generatorOf(
        caller,
        skeletonCaller: skeleton,
        skeletonSettings: settings,
        skeletonCache: cache,
      ).generate(wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 2}));
      expect(skeleton.calls, 1);

      // Второй генератор того же прогона (например, другая ветка волн) видит
      // общий кэш: повторного reasoning-вызова нет, подсказка та же.
      await generatorOf(
        caller,
        skeletonCaller: skeleton,
        skeletonSettings: settings,
        skeletonCache: cache,
      ).generate(wave(2, RoundRequestKind.topUp, <String, int>{'unit:1': 6}));

      expect(skeleton.calls, 1, reason: 'кэш переживает смену генератора');
      expect(caller.requests, hasLength(2));
      expect(caller.requests[1].skeletonBlock, isNotNull);
      expect(
        caller.requests[1].skeletonBlock,
        caller.requests[0].skeletonBlock,
      );
    },
  );

  test('два юнита — по одному скелет-вызову, скелеты не перепутаны', () async {
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate: echoCards,
    );
    final _FakeSkeletonCaller skeleton = skeletonCallerOf();
    final UnitCardsGenerator generator = generatorOf(
      caller,
      units: <String, Unit>{
        'unit:1': unitOf('unit:1', unitText1),
        'unit:2': unitOf('unit:2', unitText2),
      },
      skeletonCaller: skeleton,
      skeletonSettings: const ConceptSkeletonSettings(),
    );

    await generator.generate(
      wave(1, RoundRequestKind.initial, <String, int>{
        'unit:1': 2,
        'unit:2': 3,
      }),
    );

    expect(skeleton.calls, 2);
    expect(skeleton.unitIds, unorderedEquals(<String>['unit:1', 'unit:2']));
    expect(caller.requests, hasLength(2));

    for (final GenerationRequest request in caller.requests) {
      final String unitId = unitIdOf(request.materialsText);
      final String marker = unitId == 'unit:1'
          ? 'Первый закон'
          : 'Второй закон';
      final String other = unitId == 'unit:1' ? 'Второй закон' : 'Первый закон';
      expect(request.skeletonBlock, contains(marker));
      expect(
        request.skeletonBlock,
        isNot(contains(other)),
        reason: 'скелет чужого юнита не попадает в промпт',
      );
    }
  });

  test(
    'наливка без reasoning: skeleton включает disabled при hybrid/base',
    () async {
      final FakePayloadCardCaller caller = FakePayloadCardCaller(
        onGenerate: echoCards,
      );
      final _FakeSkeletonCaller skeleton = skeletonCallerOf();
      final UnitCardsGenerator generator = generatorOf(
        caller,
        hybridReasoning: true,
        baseReasoning: ReasoningMode.providerDefault,
        skeletonCaller: skeleton,
        skeletonSettings: const ConceptSkeletonSettings(),
      );

      await generator.generate(
        wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 30}),
      );

      expect(skeleton.calls, 1);
      expect(caller.requests, hasLength(2));
      for (final GenerationRequest request in caller.requests) {
        expect(
          request.reasoningOverride,
          ReasoningMode.disabled,
          reason: 'W4: единственный reasoning-вызов — скелет, наливка — off',
        );
        expect(request.skeletonBlock, isNotNull);
      }
    },
  );

  test('FilterMask отсекает запрещённые ConceptType до промпта', () async {
    final FakePayloadCardCaller maskedCaller = FakePayloadCardCaller(
      onGenerate: echoCards,
    );
    final _FakeSkeletonCaller skeleton = skeletonCallerOf();
    final UnitCardsGenerator masked = generatorOf(
      maskedCaller,
      skeletonCaller: skeleton,
      skeletonSettings: const ConceptSkeletonSettings(),
      skeletonMask: const FilterMask(
        excludedFromGoldPlan: <ConceptType>{ConceptType.numeric},
      ),
    );

    await masked.generate(
      wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 3}),
    );

    final GenerationRequest filtered = maskedCaller.requests.single;
    expect(filtered.skeletonBlock, contains('- c1 | definition |'));
    expect(filtered.skeletonBlock, contains('- c2 | formula |'));
    expect(
      filtered.skeletonBlock,
      isNot(contains('c3')),
      reason: 'числовой концепт исключён маской до промпта',
    );
    expect(filtered.skeletonBlock, isNot(contains('numeric')));
    final String filteredContent = userContentOf(filtered);
    expect(filteredContent, contains('<skeleton>'));
    expect(filteredContent, isNot(contains('numeric')));

    // Пустая маска предписана прод-дефолту: ничего не исключено.
    final FakePayloadCardCaller openCaller = FakePayloadCardCaller(
      onGenerate: echoCards,
    );
    final _FakeSkeletonCaller openSkeleton = skeletonCallerOf();
    final UnitCardsGenerator open = generatorOf(
      openCaller,
      skeletonCaller: openSkeleton,
      skeletonSettings: const ConceptSkeletonSettings(),
      skeletonMask: FilterMask.empty,
    );
    await open.generate(
      wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 3}),
    );
    final GenerationRequest kept = openCaller.requests.single;
    expect(kept.skeletonBlock, contains('- c3 | numeric |'));
    expect(userContentOf(kept), contains('numeric'));
  });

  test('пустой скелет — fail-open: части как без скелета, GH-02 цел', () async {
    // Прогон с пустым скелетом (fail-open вызывателя).
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate: echoCards,
    );
    final _FakeSkeletonCaller skeleton = skeletonCallerOf(empty: true);
    final UnitCardsGenerator withSkeleton = generatorOf(
      caller,
      skeletonCaller: skeleton,
      skeletonSettings: const ConceptSkeletonSettings(),
    );
    final RoundReply first = await withSkeleton.generate(
      wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 30}),
    );
    final RoundReply second = await withSkeleton.generate(
      wave(2, RoundRequestKind.topUp, <String, int>{'unit:1': 2}),
    );

    expect(skeleton.calls, 1, reason: 'пустой скелет тоже один на юнит');
    expect(caller.requests, hasLength(3), reason: 'генерация не отменена');
    for (final GenerationRequest request in caller.requests) {
      expect(
        request.skeletonBlock,
        isNull,
        reason: 'подсказки нет — блока нет',
      );
      expect(request.reasoningOverride, ReasoningMode.disabled);
      expect(userContentOf(request), isNot(contains('<skeleton>')));
    }
    expect(first.units.single.cards, hasLength(30));
    expect(second.units.single.cards, hasLength(2));

    // Прогон без скелета: байты квоты/частей те же, вызовов столько же.
    final FakePayloadCardCaller baselineCaller = FakePayloadCardCaller(
      onGenerate: echoCards,
    );
    final UnitCardsGenerator baseline = generatorOf(baselineCaller);
    await baseline.generate(
      wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 30}),
    );
    await baseline.generate(
      wave(2, RoundRequestKind.topUp, <String, int>{'unit:1': 2}),
    );

    final List<int> limits = <int>[
      for (final GenerationRequest request in caller.requests) request.limit,
    ];
    final List<int> baselineLimits = <int>[
      for (final GenerationRequest request in baselineCaller.requests)
        request.limit,
    ];
    expect(limits, baselineLimits, reason: 'пустой скелет не меняет части');
    expect(
      <String?>[
        for (final GenerationRequest request in caller.requests)
          request.skeletonBlock,
      ],
      <String?>[
        for (final GenerationRequest request in baselineCaller.requests)
          request.skeletonBlock,
      ],
      reason: 'без подсказки поле скелета такое же, как в прогоне без скелета',
    );
  });
}

/// Фейковый `ConceptSkeletonCaller`: считает вызовы и отдаёт 3 концепта.
final class _FakeSkeletonCaller implements ConceptSkeletonCaller {
  _FakeSkeletonCaller({this.empty = false});

  /// `true` — fail-open: вызыватель не нашёл/не разобрал концепты.
  final bool empty;

  /// Все вызовы по порядку.
  final List<String> unitIds = <String>[];

  /// Материал, который получил вызыватель.
  final List<String> materials = <String>[];

  /// Число скелет-вызовов.
  int get calls => unitIds.length;

  @override
  Future<ConceptSkeleton> buildSkeleton({
    required String unitId,
    required String material,
  }) async {
    unitIds.add(unitId);
    materials.add(material);
    if (empty) {
      return ConceptSkeleton(
        unitId: unitId,
        concepts: const <SkeletonConcept>[],
      );
    }
    // Якоря — дословные подстроки материала юнита (как требует W4): проверка
    // «подсказка не выдумана» не отбросит концепты теста.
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
