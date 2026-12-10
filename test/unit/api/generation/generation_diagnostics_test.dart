import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_diagnostics.dart';
import 'package:tezo/api/http/log_redaction.dart';
import 'package:tezo/domain/generation/acceptance/round_result.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/token_accounting.dart';

GenerationRoundResult _roundResult({
  int criticRequests = 1,
  int promptTokens = 180,
  int completionTokens = 54,
  int restored = 7,
  int dropped = 4,
  int fixes = 2,
  bool unreliable = false,
  int skipped = 3,
  int repairRequests = 1,
  int repairDropped = 1,
}) {
  return GenerationRoundResult(
    planned: 18,
    accepted: 11,
    requestedTotal: 18,
    generatorCalls: 2,
    httpCalls: 2,
    yHat: 11 / 18,
    rounds: 1,
    remaining: 7,
    rejectedByReason: const <CardReasonCode, int>{},
    shortfall: 7,
    exhaustedUnits: const <String>[],
    stretchUnits: const <String>[],
    stopReason: RoundStopReason.maxRounds,
    roundYields: const <RoundYield>[],
    needsFixCards: 0,
    expandedRetryUnits: 0,
    expandedRetryCards: 0,
    redistributionRequests: 0,
    redistributedCards: 0,
    remainingQuotaByUnit: const <String, int>{'u': 7},
    acceptedByUnit: const <String, int>{'u': 11},
    criticRequests: criticRequests,
    criticPromptTokens: promptTokens,
    criticCompletionTokens: completionTokens,
    criticRestored: restored,
    criticDropped: dropped,
    criticFixes: fixes,
    criticUnreliable: unreliable,
    criticSkipped: skipped,
    repairRequests: repairRequests,
    repairDropped: repairDropped,
  );
}

/// TASK 04: диагностика ответов провайдера не выносит секреты и материалы.
///
/// Проверяется единый санитайзер (`redactSecretsInText`): префиксы ключей,
/// `Bearer`, заголовки, секретные query-параметры. Тело **запроса** сюда не
/// попадает никогда — это не тестируется «удачей», а гарантируется вызовом
/// диагностики только для ответов.
void main() {
  group('redactedDiagnosticText', () {
    test('редактирует ключ в теле ответа провайдера', () {
      final text =
          'HTTP 400, ответ: {"error":"bad key '
          'sk-${'A' * 32}"}';
      final redacted = redactedDiagnosticText(text);
      expect(redacted, isNot(contains('sk-${'A' * 32}')));
      expect(redacted, contains('bad key'));
      expect(redacted, contains(redactedValue));
    });

    test('редактирует Pixabay-подобный ключ в query и заголовок', () {
      final redacted = redactedDiagnosticText(
        'GET https://pixabay.com/api/?key=SECRET-PIX&q=cat '
        'headers: {Authorization: SECRET-PEXELS}',
      );
      expect(redacted, isNot(contains('SECRET-PIX')));
      expect(redacted, isNot(contains('SECRET-PEXELS')));
      expect(redacted, contains('q=cat'));
    });

    test('схлопывает управляющие символы и ограничивает длину', () {
      final redacted = redactedDiagnosticText('a\u0000b\u0007c', maxLength: 4);
      expect(redacted, 'a b …');
    });

    test('без секретов текст сохраняется', () {
      expect(
        redactedDiagnosticText('ответ модели: {"cards": []}'),
        'ответ модели: {"cards": []}',
      );
    });
  });

  group('GenerationDiagnostics', () {
    test('выключенная диагностика — no-op для всех методов', () {
      final messages = <String>[];
      final diagnostics = GenerationDiagnostics(
        enabled: false,
        sink: messages.add,
      );

      diagnostics.apiError(statusCode: 500, body: 'SECRET-ANSWER');
      diagnostics.modelResponse('{"cards":[]}');
      diagnostics.imageSearch(query: 'кот', outcome: 'найдено');
      diagnostics.tokenCalibration(const TokenCalibrationReport.empty());
      diagnostics.imageParticipation(outcome: 'передано');
      diagnostics.fragmentFailure(
        chunkIndex: 1,
        chunkCount: 2,
        errorCode: 'invalidResponse',
        reason: 'json_parse',
      );

      expect(messages, isEmpty);
    });

    test('включённая диагностика пишет тело ошибки без ключа', () {
      final messages = <String>[];
      final diagnostics = GenerationDiagnostics(
        enabled: true,
        sink: messages.add,
      );

      diagnostics.apiError(
        statusCode: 401,
        body: '{"error":"invalid key sk-${'D' * 24}"}',
      );

      expect(messages, hasLength(1));
      expect(messages.single, contains('HTTP 401'));
      expect(messages.single, contains('invalid key'));
      expect(messages.single, isNot(contains('sk-${'D' * 24}')));
    });

    test('сводка калибровки содержит только числа и версию оценщика', () {
      final messages = <String>[];
      final diagnostics = GenerationDiagnostics(
        enabled: true,
        sink: messages.add,
      );

      diagnostics.tokenCalibration(
        const TokenCalibrationReport(
          samples: <TokenCalibrationSample>[
            TokenCalibrationSample(
              chunkIndex: 1,
              attempt: 1,
              recovered: false,
              plannedInput: TokenValue.estimate(100, source: 'plan'),
              requestInput: TokenValue.estimate(120, source: 'request'),
              actualInput: TokenValue.exact(250, source: 'usage'),
              actualOutput: TokenValue.exact(40, source: 'usage'),
              reservedOutput: TokenValue.reserve(1000, source: 'request'),
              estimatorVersion: 'heuristic/1',
            ),
          ],
          failedRequests: 0,
        ),
      );

      expect(messages, hasLength(1));
      expect(messages.single, contains('калибровка токенов'));
      expect(messages.single, contains('фрагмент 1'));
      expect(messages.single, contains('факт 250'));
      expect(messages.single, isNot(contains('карточк')));
    });

    test('criticRound пишет стоимость раунда: токены входа/выхода', () {
      final List<String> messages = <String>[];
      final GenerationDiagnostics diagnostics = GenerationDiagnostics(
        enabled: true,
        sink: messages.add,
      );

      diagnostics.criticRound(_roundResult());

      expect(messages, hasLength(1));
      expect(messages.single, contains('критик'));
      expect(messages.single, contains('запросов=1'));
      expect(messages.single, contains('вход=180'));
      expect(messages.single, contains('выход=54'));
      expect(messages.single, contains('восстановлено=7'));
      expect(messages.single, contains('подтверждено=4'));
      expect(messages.single, contains('пропущено=3'));
      expect(messages.single, contains('breaker=нет'));
    });

    test('criticRound помечает breaker и при выключенной — no-op', () {
      final List<String> messages = <String>[];
      GenerationDiagnostics(
        enabled: true,
        sink: messages.add,
      ).criticRound(_roundResult(unreliable: true));
      expect(messages.single, contains('breaker=да'));

      final List<String> disabled = <String>[];
      GenerationDiagnostics(
        enabled: false,
        sink: disabled.add,
      ).criticRound(_roundResult());
      expect(disabled, isEmpty, reason: 'в release/выключенной — no-op');
    });
  });
}
