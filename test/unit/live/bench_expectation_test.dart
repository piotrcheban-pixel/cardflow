/// S5-P4.0 · Контракт `evaluateBenchOutcome`: успех или ожидаемый отказ.
///
/// Стенд `TEZO_BENCH_EXPECT_FAILURE=1` обязан отличать ожидаемый отказ
/// (S9/S10) от настоящей поломки. Здесь 6 кейсов контракта
/// `test/live/support/bench_expectation.dart` — без сети и без Flutter.
library;

import 'package:flutter_test/flutter_test.dart';

import '../../live/support/bench_expectation.dart';

/// wire-имена `GenerationErrorCode`, допустимые для ожидаемого отказа UICE.
const Set<String> _allowedIntentCodes = <String>{
  'intentAmbiguous',
  'intentOutOfDomain',
};

/// Нет разрешённых кодов: успешному прогону набор безразличен.
const Set<String> _noCodes = <String>{};

void main() {
  test('успех: отказа нет и результат есть → ok', () {
    expect(
      evaluateBenchOutcome(
        expectFailure: false,
        failure: null,
        result: <String>['card-1'],
        allowedCodes: _noCodes,
      ),
      BenchOutcome.ok,
    );
  });

  test('ожидаемый отказ с разрешённым кодом → ok', () {
    expect(
      evaluateBenchOutcome(
        expectFailure: true,
        failure: StateError('intentAmbiguous: запрос неоднозначен'),
        result: null,
        allowedCodes: _allowedIntentCodes,
        actualCode: 'intentAmbiguous',
      ),
      BenchOutcome.ok,
    );
  });

  test('ждали отказ, а прогон успешен → expectedFailureMissing', () {
    expect(
      evaluateBenchOutcome(
        expectFailure: true,
        failure: null,
        result: <String>['card-1'],
        allowedCodes: _allowedIntentCodes,
      ),
      BenchOutcome.expectedFailureMissing,
    );
  });

  test('отказ есть, но код чужой → wrongCode', () {
    expect(
      evaluateBenchOutcome(
        expectFailure: true,
        failure: StateError('http_500'),
        result: null,
        allowedCodes: _allowedIntentCodes,
        actualCode: 'http500',
      ),
      BenchOutcome.wrongCode,
    );
  });

  test('ждали успех, а прогон упал → unexpectedFailure', () {
    expect(
      evaluateBenchOutcome(
        expectFailure: false,
        failure: StateError('generationFailed'),
        result: null,
        allowedCodes: _noCodes,
      ),
      BenchOutcome.unexpectedFailure,
    );
  });

  test('ждали успех, но нет ни отказа, ни результата → unexpectedFailure', () {
    expect(
      evaluateBenchOutcome(
        expectFailure: false,
        failure: null,
        result: null,
        allowedCodes: _noCodes,
      ),
      BenchOutcome.unexpectedFailure,
    );
  });
}
