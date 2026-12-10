import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/generation/unit_cards_generator.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/coverage/coverage_prompt.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

import '../../../helpers/generation_fakes.dart';

/// S3-A1/A2: гибридная проводка генератора юнитов.
///
/// A1.4 — `<already_created>` собирается из front-ов **своего** юнита между
/// частями и волнами (генератор живёт весь прогон), пустой список не меняет
/// байты запроса.
/// A2.4 — первый запрос юнита идёт с `lowEffort` (рассуждение включено, но
/// низкое усилие), все последующие части/доборы — `disabled`.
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

  /// Фейк модели: отдаёт ровно `limit` карточек своего юнита. Front содержит
  /// id юнита — так видно, что в дайджест не попадают чужие карточки.
  Future<GenerationResult> echoCards(
    GenerationRequest request,
    int call,
    CardPayloadSink? sink, {
    String Function(int index)? frontOf,
  }) async {
    final String unitId = unitIdOf(request.materialsText);
    sink?.call(<Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': frontOf?.call(index) ?? '$unitId — вопрос $index',
          'back': 'ответ',
          'card_type': 'basic',
          'source_excerpt': request.materialsText,
        },
    ], null);
    return payloadCallResult();
  }

  UnitCardsGenerator generatorOf(
    FakePayloadCardCaller caller,
    Map<String, Unit> units, {
    int concurrency = 1,
    bool hybridReasoning = false,
    bool includeAlreadyCreated = true,
  }) => UnitCardsGenerator(
    caller: caller,
    account: testProviderAccount(modelId: 'deepseek-flash'),
    units: units,
    concurrency: concurrency,
    hybridReasoning: hybridReasoning,
    includeAlreadyCreated: includeAlreadyCreated,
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

  test(
    'первый запрос юнита — полное рассуждение, вторая часть — disabled',
    () async {
      final FakePayloadCardCaller caller = FakePayloadCardCaller(
        onGenerate: (
          GenerationRequest request,
          int call,
          CardPayloadSink? sink,
        ) => echoCards(request, call, sink),
      );
      final UnitCardsGenerator generator = generatorOf(caller, <String, Unit>{
        'unit:1': unitOf('unit:1', unitText1),
      }, hybridReasoning: true);

      // Квота 30 > kRoundMaxCardsPerRequest (25): ровно две части.
      await generator.generate(
        wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 30}),
      );

      expect(caller.requests, hasLength(2));
      expect(caller.requests[0].limit, kHybridStructureCards);
      expect(
        caller.requests[0].reasoningOverride,
        ReasoningMode.providerDefault,
        reason: 'структурный первый запрос — полное рассуждение',
      );
      expect(
        caller.requests[1].reasoningOverride,
        ReasoningMode.disabled,
        reason: 'все последующие части юнита — без рассуждения',
      );
    },
  );

  test('мелкий юнит (1–2 карточки) — рассуждение выключено', () async {
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate: (
        GenerationRequest request,
        int call,
        CardPayloadSink? sink,
      ) => echoCards(request, call, sink),
    );
    final UnitCardsGenerator generator = generatorOf(caller, <String, Unit>{
      'unit:1': unitOf('unit:1', unitText1),
    }, hybridReasoning: true);

    await generator.generate(
      wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 1}),
    );

    expect(caller.requests, hasLength(1));
    expect(caller.requests[0].reasoningOverride, ReasoningMode.disabled);
  });

  test(
    'по умолчанию hybridReasoning=false: первый запрос без reasoningOverride '
    'и limit 25',
    () async {
      // S3-REVERT (A6): прод-путь параметр не передаёт — baseline сессии 2.
      final FakePayloadCardCaller caller = FakePayloadCardCaller(
        onGenerate: (
          GenerationRequest request,
          int call,
          CardPayloadSink? sink,
        ) => echoCards(request, call, sink),
      );
      final UnitCardsGenerator generator = generatorOf(
        caller,
        <String, Unit>{'unit:1': unitOf('unit:1', unitText1)},
        includeAlreadyCreated: false,
      );

      await generator.generate(
        wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 30}),
      );

      expect(caller.requests, hasLength(2));
      expect(
        caller.requests[0].limit,
        kRoundMaxCardsPerRequest,
        reason: 'квота юнита не режется на kHybridStructureCards',
      );
      expect(caller.requests[0].limit, 25);
      expect(
        caller.requests[0].reasoningOverride,
        isNull,
        reason: 'прод-путь режим рассуждения не перекрывает',
      );
      expect(caller.requests[1].reasoningOverride, isNull);
      expect(
        caller.requests[1].alreadyCreated,
        isNull,
        reason: 'прод-дефолт includeAlreadyCreated=false',
      );
    },
  );

  test('alreadyCreated: второй запрос юнита несёт front первой карточки, без чужих', () async {
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate: (
        GenerationRequest request,
        int call,
        CardPayloadSink? sink,
      ) => echoCards(request, call, sink),
    );
    final UnitCardsGenerator generator = generatorOf(caller, <String, Unit>{
      'unit:1': unitOf('unit:1', unitText1),
      'unit:2': unitOf('unit:2', unitText2),
    }, hybridReasoning: true);

    await generator.generate(
      wave(1, RoundRequestKind.initial, <String, int>{
        'unit:1': 2,
        'unit:2': 2,
      }),
    );
    // Первая волна: дайджеста ещё нет — байты промпта прежние.
    for (final GenerationRequest request in caller.requests) {
      expect(request.alreadyCreated, isNull);
    }
    expect(caller.requests, hasLength(2));

    final List<GenerationRequest> firstWave = List<GenerationRequest>.of(
      caller.requests,
    );
    await generator.generate(
      wave(2, RoundRequestKind.topUp, <String, int>{'unit:1': 2, 'unit:2': 2}),
    );

    final List<GenerationRequest> secondWave = caller.requests.sublist(2);
    expect(secondWave, hasLength(2));
    for (final GenerationRequest request in secondWave) {
      expect(
        request.reasoningOverride,
        ReasoningMode.disabled,
        reason: 'добор юнита — без рассуждения',
      );
    }

    GenerationRequest requestOf(String unitId) {
      final String marker = '## [$unitId]';
      return secondWave.firstWhere(
        (GenerationRequest request) => request.materialsText.contains(marker),
      );
    }

    final GenerationRequest first = requestOf('unit:1');
    final GenerationRequest second = requestOf('unit:2');
    expect(first.alreadyCreated, contains('- unit:1 — вопрос 0'));
    expect(first.alreadyCreated, contains('- unit:1 — вопрос 1'));
    expect(
      first.alreadyCreated,
      isNot(contains('unit:2 — вопрос')),
      reason: 'в дайджест юнита не попадают чужие карточки',
    );
    expect(second.alreadyCreated, contains('- unit:2 — вопрос 0'));
    expect(second.alreadyCreated, isNot(contains('unit:1 — вопрос')));

    // Сборщик сообщения (production) выводит дайджест отдельным блоком.
    final String secondContent = buildGenerationUserContent(
      materialsText: first.materialsText,
      limit: first.limit,
      alreadyCreated: first.alreadyCreated,
    );
    expect(secondContent, contains('<already_created>'));
    expect(secondContent, contains('- unit:1 — вопрос 0'));
    expect(secondContent, isNot(contains('unit:2 — вопрос')));

    // Дайджест первой волны в текущей волне не потерялся и не изменился.
    expect(
      firstWave
          .firstWhere(
            (GenerationRequest request) =>
                request.materialsText.contains('## [unit:1]'),
          )
          .alreadyCreated,
      isNull,
    );
  });

  test('дайджест ограничен: front ≤ 80 символов, строк ≤ 80', () async {
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate:
          (GenerationRequest request, int call, CardPayloadSink? sink) =>
              echoCards(
                request,
                call,
                sink,
                frontOf: (int index) =>
                    '${List<String>.filled(30, 'unit:1 ').join()}$index',
              ),
    );
    final UnitCardsGenerator generator = generatorOf(caller, <String, Unit>{
      'unit:1': unitOf('unit:1', unitText1),
    });

    // 100 карточек: 4 части по 25 — дайджест накапливается между частями.
    await generator.generate(
      wave(1, RoundRequestKind.initial, <String, int>{'unit:1': 100}),
    );

    expect(caller.requests.length, greaterThan(1));
    final GenerationRequest last = caller.requests.last;
    expect(last.alreadyCreated, isNotNull);
    final List<String> lines = last.alreadyCreated!.split('\n');
    expect(lines, isNotEmpty);
    expect(
      lines.length,
      lessThanOrEqualTo(kAlreadyCreatedMaxFronts),
      reason: 'не больше $kAlreadyCreatedMaxFronts front-ов',
    );
    for (final String line in lines) {
      expect(line, startsWith('- '));
      expect(
        line.length,
        lessThanOrEqualTo(kAlreadyCreatedFrontLimit + 2),
        reason: 'front обрезается до $kAlreadyCreatedFrontLimit символов',
      );
    }
  });
}
