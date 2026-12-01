// Retry-After на виртуальных часах (P7.2, группа «в»: сверка п.5 задания P7).
//
// Поведение реализовано в P6 (`RetryPolicy` + инжектируемый
// `GenerationHttpClient.delay`); этот файл — недостающие тесты: 429 с
// `Retry-After: 7` повторяется не раньше +7 с на каждую попытку, всего не
// больше 4 попыток; 400 не повторяется, часов не двигает.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/http/generation_http_client.dart';
import 'package:cardflow/api/http/retry_policy.dart';
import 'package:cardflow/api/providers/generation_provider_adapter.dart';
import 'package:cardflow/domain/generation/generation_error.dart';

import '../../../helpers/fake_clock.dart';
import '../../../helpers/fake_http_adapter.dart';

void main() {
  final ProviderRequest request = ProviderRequest(
    uri: Uri.parse('https://provider.test/v1/generate'),
    headers: <String, String>{
      'Content-Type': 'application/json',
      'Authorization': 'Bearer test-key',
    },
    body: <String, Object?>{'model': 'test-model'},
  );

  GenerationHttpClient clientWith(Dio dio, FakeClock clock) {
    return GenerationHttpClient(
      dio: dio,
      retryPolicy: RetryPolicy(jitter: () => 1.0),
      delay: clock.delay,
    );
  }

  ResponseBody rateLimited(String retryAfter) {
    return jsonResponse(
      <String, Object?>{'error': 'rate limit'},
      statusCode: 429,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
        'retry-after': <String>[retryAfter],
      },
    );
  }

  test('429 Retry-After: 7 — 4 попытки, каждая не раньше +7 с', () async {
    final FakeClock clock = FakeClock();
    final DateTime start = clock.now;
    final List<DateTime> attempts = <DateTime>[];
    final FakeHttpAdapter adapter = FakeHttpAdapter((_) {
      attempts.add(clock.now);
      return rateLimited('7');
    });
    final GenerationHttpClient client = clientWith(
      dioWithAdapter(adapter),
      clock,
    );

    await expectLater(
      client.postJson(request),
      throwsA(
        isA<GenerationException>()
            .having(
              (GenerationException exception) => exception.code,
              'code',
              GenerationErrorCode.rateLimited,
            )
            .having(
              (GenerationException exception) => exception.retryAfter,
              'retryAfter',
              const Duration(seconds: 7),
            ),
      ),
    );

    expect(adapter.requests, hasLength(4), reason: 'не больше 4 попыток');
    expect(clock.waits, <Duration>[
      const Duration(seconds: 7),
      const Duration(seconds: 7),
      const Duration(seconds: 7),
    ]);
    expect(clock.elapsed, const Duration(seconds: 21));
    expect(attempts, <DateTime>[
      start,
      start.add(const Duration(seconds: 7)),
      start.add(const Duration(seconds: 14)),
      start.add(const Duration(seconds: 21)),
    ]);
    for (var index = 1; index < attempts.length; index++) {
      expect(
        attempts[index].difference(attempts[index - 1]),
        greaterThanOrEqualTo(const Duration(seconds: 7)),
        reason: 'пауза перед попыткой ${index + 1} не короче Retry-After',
      );
    }
  });

  test('400 не повторяется и виртуальное время не идёт', () async {
    final FakeClock clock = FakeClock();
    final DateTime start = clock.now;
    final FakeHttpAdapter adapter = FakeHttpAdapter(
      (_) => jsonResponse(<String, Object?>{
        'error': <String, Object?>{'message': 'invalid request format'},
      }, statusCode: 400),
    );
    final GenerationHttpClient client = clientWith(
      dioWithAdapter(adapter),
      clock,
    );

    await expectLater(
      client.postJson(request),
      throwsA(
        isA<GenerationException>().having(
          (GenerationException exception) => exception.code,
          'code',
          GenerationErrorCode.badRequest,
        ),
      ),
    );

    expect(adapter.requests, hasLength(1));
    expect(clock.waits, isEmpty);
    expect(clock.now, start, reason: 'пауз не было — часы не двигались');
  });
}
