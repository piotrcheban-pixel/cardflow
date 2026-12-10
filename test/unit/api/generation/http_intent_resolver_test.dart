import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/http_intent_resolver.dart';
import 'package:tezo/api/generation/provider_schema.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/intent_resolver.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

import '../../../helpers/generation_fakes.dart';

Unit unitOf(String id) => Unit(
  id: id,
  fileId: 'методичка.pdf',
  fileName: 'методичка.pdf',
  headingPath: <String>['Работа 5', 'Цель работы $id'],
  pageFrom: 34,
  pageTo: 34,
  charStart: 0,
  charEnd: 20,
  tokenEstimate: 5,
  mass: 1,
  kind: UnitKind.theory,
  text: 'Цель работы — изучить двигатель.',
);

Map<String, Object?> openAiResponse(String content) => <String, Object?>{
  'choices': <Object?>[
    <String, Object?>{
      'message': <String, Object?>{'content': content},
      'finish_reason': 'stop',
    },
  ],
  'usage': <String, Object?>{
    'prompt_tokens': 30,
    'completion_tokens': 10,
    'total_tokens': 40,
  },
};

void main() {
  test('роутер: temperature 0, strict-схема и разбор resolved', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        jsonEncode(<String, Object?>{
          'status': 'resolved',
          'selectedUnitIds': <String>['unit:a', 'unit:b'],
          'explanation': 'Пользователь просит работу 5.',
        }),
      ),
    );
    final HttpIntentResolver resolver = HttpIntentResolver(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
    );

    final IntentResolution resolution = await resolver.resolve(
      wishes: '50 карточек по работе 5',
      units: <Unit>[unitOf('unit:a'), unitOf('unit:b')],
    );

    expect(resolution.status, IntentResolutionStatus.resolved);
    expect(resolution.selectedUnitIds, <String>['unit:a', 'unit:b']);
    expect(transport.requests, hasLength(1));
    final Map<String, Object?> body = transport.requests.single.body;
    expect(body['temperature'], 0);
    expect(body['response_format'], isNotNull);
    final Map<String, Object?> message =
        (body['messages']! as List<Object?>).last as Map<String, Object?>;
    final String content = message['content']! as String;
    expect(content, contains('<unit id="unit:a"'));
    expect(content, contains('50 карточек по работе 5'));
  });

  test('роутер: ambiguous разбирается без ids', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        jsonEncode(<String, Object?>{
          'status': 'ambiguous',
          'selectedUnitIds': <String>[],
          'explanation': 'Не указан номер работы.',
        }),
      ),
    );
    final HttpIntentResolver resolver = HttpIntentResolver(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
    );

    final IntentResolution resolution = await resolver.resolve(
      wishes: 'сделай карточки по работе',
      units: <Unit>[unitOf('unit:a')],
    );
    expect(resolution.status, IntentResolutionStatus.ambiguous);
    expect(resolution.selectedUnitIds, isEmpty);
  });

  test('роутер: невалидная схема — GenerationException для fallback', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse('{"status":"resolved"}'),
    );
    final HttpIntentResolver resolver = HttpIntentResolver(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
    );

    await expectLater(
      resolver.resolve(
        wishes: '50 карточек по работе 5',
        units: <Unit>[unitOf('unit:a')],
      ),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException error) => error.code,
          'code',
          GenerationErrorCode.invalidResponse,
        ),
      ),
    );
  });

  test('роутер: OpenAI-compatible 400 уходит на лестницу без схемы', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        jsonEncode(<String, Object?>{
          'status': 'all',
          'selectedUnitIds': <String>[],
          'explanation': 'Ограничения нет.',
        }),
      ),
      errorsBeforeResponse: <Object?>[
        const GenerationException(GenerationErrorCode.badRequest),
      ],
    );
    final HttpIntentResolver resolver = HttpIntentResolver(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'custom': 'sk-test'}),
      account: testCustomProviderAccount(modelId: 'deepseek-chat'),
    );

    final IntentResolution resolution = await resolver.resolve(
      wishes: '50 карточек',
      units: <Unit>[unitOf('unit:a')],
    );

    expect(resolution.status, IntentResolutionStatus.all);
    expect(transport.requests, hasLength(2));
    expect(
      transport.requests.first.body['response_format'],
      isNotNull,
      reason: 'первая попытка — strict-схема',
    );
    expect(
      transport.requests.last.body['response_format'],
      isNull,
      reason: 'совместимый сервер отверг схему — повтор без неё',
    );
  });

  test('схема роутера проецируется под все протоколы', () {
    for (final ProviderSchemaFlavor flavor in ProviderSchemaFlavor.values) {
      final Map<String, Object?> schema = intentRouterSchemaFor(flavor);
      expect(schema['type'], isNotNull);
    }
  });

  test('аудит: вызов, попытка, сырой JSON и статус', () async {
    final List<String> lines = <String>[];
    final GenerationAuditLog audit = GenerationAuditLog(
      onLine: lines.add,
      clock: () => DateTime.utc(2026, 12, 2, 17, 20, 0),
    );
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        jsonEncode(<String, Object?>{
          'status': 'resolved',
          'selectedUnitIds': <String>['unit:a'],
          'explanation': 'Пользователь просит работу 5.',
        }),
      ),
    );
    final HttpIntentResolver resolver = HttpIntentResolver(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
      audit: audit,
    );

    await resolver.resolve(
      wishes: '50 карточек по работе 5',
      units: <Unit>[unitOf('unit:a')],
    );

    final String text = lines.join('\n');
    expect(text, contains('HTTP-роутер вызван'));
    expect(text, contains('попытка 1/1'));
    expect(text, contains('сырой ответ LLM'));
    expect(text, contains('"status":"resolved"'));
    expect(text, contains('ответ LLM: status=resolved'));
    audit.dispose();
  });

  test('аудит: ошибка провайдера с кодом и причиной', () async {
    final List<String> lines = <String>[];
    final GenerationAuditLog audit = GenerationAuditLog(onLine: lines.add);
    final FakeGenerationTransport transport = FakeGenerationTransport(
      error: const GenerationException(
        GenerationErrorCode.badRequest,
        details: 'HTTP 400',
        providerReason: 'response_format is unsupported',
      ),
    );
    final HttpIntentResolver resolver = HttpIntentResolver(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-test'}),
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o-mini'),
      audit: audit,
    );

    await expectLater(
      resolver.resolve(
        wishes: '50 карточек по работе 5',
        units: <Unit>[unitOf('unit:a')],
      ),
      throwsA(isA<GenerationException>()),
    );

    final String text = lines.join('\n');
    expect(text, contains('ошибка попытки 1'));
    expect(text, contains('code=badRequest'));
    expect(text, contains('details=HTTP 400'));
    expect(text, contains('response_format is unsupported'));
    audit.dispose();
  });

  // S3-A2: роутер — детерминированный разбор пожеланий; рассуждение ему не
  // нужно и оплачивается как ответ. Режим передаётся явно `disabled`.
  test('роутер: reasoning disabled в теле запроса', () async {
    final FakeGenerationTransport transport = FakeGenerationTransport(
      response: openAiResponse(
        jsonEncode(<String, Object?>{
          'status': 'resolved',
          'selectedUnitIds': <String>['unit:a'],
          'explanation': 'Пользователь просит работу 5.',
        }),
      ),
    );
    final HttpIntentResolver resolver = HttpIntentResolver(
      transport: transport,
      apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
      account: testProviderAccount(modelId: 'deepseek-flash'),
    );

    await resolver.resolve(
      wishes: '50 карточек по работе 5',
      units: <Unit>[unitOf('unit:a')],
    );

    final Map<String, Object?> body = transport.requests.single.body;
    expect(body['thinking'], <String, Object?>{'type': 'disabled'});
    expect(body.containsKey('reasoning_effort'), isFalse);
  });
}
