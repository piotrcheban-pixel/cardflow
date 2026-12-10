import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/cards_part_generator.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/reasoning_mode.dart';

import '../../../helpers/generation_fakes.dart';

/// S3-A2: параметры гибридного режима (`alreadyCreated`, `reasoningOverride`)
/// доходят от генератора части до `GenerationRequest`, а без параметров поля
/// остаются `null` — байты запроса не меняются.
void main() {
  CardsPartGenerator generatorWith(FakePayloadCardCaller caller) =>
      CardsPartGenerator(
        caller: caller,
        account: testProviderAccount(modelId: 'deepseek-flash'),
      );

  FakePayloadCardCaller callerReturning(int cards) {
    return FakePayloadCardCaller(
      onGenerate:
          (GenerationRequest request, int call, CardPayloadSink? sink) async {
            sink?.call(<Map<String, Object?>>[
              for (var index = 0; index < cards; index++)
                <String, Object?>{
                  'front': 'Вопрос $index',
                  'back': 'Ответ $index',
                  'card_type': 'basic',
                  'source_excerpt': 'цитата',
                },
            ], null);
            return payloadCallResult();
          },
    );
  }

  test(
    'alreadyCreated и reasoningOverride проброшены в GenerationRequest',
    () async {
      final caller = callerReturning(1);
      final CardsPartResult result = await generatorWith(caller).generate(
        materialsText: 'Материал',
        coverageBlock: '',
        outline: '',
        limit: 2,
        alreadyCreated: '- Вопрос из первой части',
        reasoningOverride: ReasoningMode.lowEffort,
      );

      expect(result.payloads, hasLength(1));
      final GenerationRequest request = caller.requests.single;
      expect(request.alreadyCreated, '- Вопрос из первой части');
      expect(request.reasoningOverride, ReasoningMode.lowEffort);
    },
  );

  test('невалидный JSON модели — один повтор, затем успех (S3)', () async {
    var calls = 0;
    final FakePayloadCardCaller caller = FakePayloadCardCaller(
      onGenerate:
          (GenerationRequest request, int call, CardPayloadSink? sink) async {
            calls++;
            if (calls == 1) {
              throw const GenerationException(
                GenerationErrorCode.invalidResponse,
                details: 'json_parse',
              );
            }
            sink?.call(<Map<String, Object?>>[
              <String, Object?>{
                'front': 'Вопрос',
                'back': 'Ответ',
                'card_type': 'basic',
                'source_excerpt': 'цитата',
              },
            ], null);
            return payloadCallResult();
          },
    );

    final CardsPartResult result = await generatorWith(caller).generate(
      materialsText: 'Материал',
      coverageBlock: '',
      outline: '',
      limit: 2,
    );

    expect(result.payloads, hasLength(1));
    expect(result.calls, 2);
    expect(caller.requests, hasLength(2));
  });

  test('без параметров поля null (байты промпта прежние)', () async {
    final caller = callerReturning(1);
    await generatorWith(caller).generate(
      materialsText: 'Материал',
      coverageBlock: '',
      outline: '',
      limit: 2,
    );

    final GenerationRequest request = caller.requests.single;
    expect(request.alreadyCreated, isNull);
    expect(request.reasoningOverride, isNull);
  });
}
