/// Ожидания бенч-прогона: успех или **ожидаемый** отказ (S5-P4.0).
///
/// Живой стенд (`test/live/generation_bench_live_test.dart`) при
/// `TEZO_BENCH_EXPECT_FAILURE=1` ждёт отказа до LLM (S9/S10), а не карточек:
/// неверный исход должен быть виден как конкретная причина, а не как
/// исключение в глубине прогона. Хелпер — чистая функция без зависимостей от
/// Flutter и `dart:io`: тот же код проверяется офлайн-тестом
/// `test/unit/live/bench_expectation_test.dart`.
library;

/// Исход сверки «ожидание сценария × факт прогона».
enum BenchOutcome {
  /// Ожидание выполнено: успех при `expectFailure=false` либо отказ с
  /// разрешённым кодом при `expectFailure=true`.
  ok,

  /// Ждали отказ, а прогон завершился результатом.
  expectedFailureMissing,

  /// Ждали успех, а прогон упал.
  unexpectedFailure,

  /// Отказ случился, но с кодом вне `allowedCodes` (или без кода).
  wrongCode,
}

/// Сверяет факт прогона с ожиданием отказа [expectFailure].
///
/// * [expectFailure] `false` → успех, только если отказа нет и результат есть;
/// * [expectFailure] `true` → успех, только если отказ есть, результата нет и
///   [actualCode] входит в [allowedCodes].
///
/// [failure] — пойманный отказ (исключение/ошибка), [result] — полезный
/// результат прогона (карточки, отчёт); оба `null`-способны.
BenchOutcome evaluateBenchOutcome({
  required bool expectFailure,
  required Object? failure,
  required Object? result,
  required Set<String> allowedCodes,
  String? actualCode,
}) {
  if (!expectFailure) {
    return failure == null && result != null
        ? BenchOutcome.ok
        : BenchOutcome.unexpectedFailure;
  }
  if (failure == null) {
    return BenchOutcome.expectedFailureMissing;
  }
  if (result != null) {
    return BenchOutcome.wrongCode;
  }
  return allowedCodes.contains(actualCode)
      ? BenchOutcome.ok
      : BenchOutcome.wrongCode;
}
