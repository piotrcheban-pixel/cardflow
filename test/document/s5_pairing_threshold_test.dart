/// S5-P0-T · RED: порог уверенности pairing должен быть 0.8 (сейчас 0.75).
///
/// Контракт брифа Сессии 4: пара с `confidence < 0.8` уходит человеку
/// (`QaBlockPair.needsHumanReview == true`), а не в LLM на додумывание —
/// иначе нарушается verbatim-требование дословных пар.
///
/// Почему здесь проверяется правило порога, а не готовый документ:
/// `PairingPipeline` присваивает уверенности только значения
/// `{0.95, 0.92, 0.90, 0.82, 0.80}` (и ×0.5 при неподтверждённом якоре), т.е.
/// **ни один документ не даёт уверенность в диапазоне `[0.75, 0.80)`** — пара
/// на 0.78 этим пайплайном физически не порождается. Поэтому, как допускает
/// бриф (§2), проверяется чистое правило порога, которое пайплайн применяет в
/// `_withThreshold` (`pairing_pipeline.dart:103-116`):
/// `needsHumanReview = pair.needsHumanReview || confidence < threshold`.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/document/pairing_pipeline.dart';

/// Правило `PairingPipeline._withThreshold` для дефолтного порога: пара ниже
/// порога помечается «нужен человек». Взято из production-кода как контракт,
/// публичной чистой функции порога у пайплайна нет.
bool _needsHumanReview(QaBlockPair pair) =>
    pair.needsHumanReview || pair.confidence < kPairingConfidenceThreshold;

void main() {
  test('kPairingConfidenceThreshold == 0.8', () {
    expect(
      kPairingConfidenceThreshold,
      0.8,
      reason:
          'бриф Сессии 4: пары ниже 0.8 уходят человеку; 0.75 пропускал пары '
          'с частичным совпадением нумерации (шум)',
    );
  });

  test('PairingPipeline по умолчанию использует порог 0.8', () {
    expect(
      const PairingPipeline().confidenceThreshold,
      0.8,
      reason:
          'порог по умолчанию обязан брать kPairingConfidenceThreshold = 0.8, '
          'иначе правило порога действует только на бумаге',
    );
  });

  test('пара с confidence = 0.78 помечается needsHumanReview', () {
    const QaBlockPair pair = QaBlockPair(
      questionRaw: 'Что такое фотосинтез?',
      answerRaw: 'Процесс преобразования энергии света в химическую энергию.',
      confidence: 0.78,
      anchor: 'Процесс преобразования энергии света в химическую энергию.',
      needsHumanReview: false,
      number: 1,
    );

    expect(
      pair.confidence,
      greaterThanOrEqualTo(0.75),
      reason: 'пара из диапазона [0.75, 0.80)',
    );
    expect(
      pair.confidence,
      lessThan(0.80),
      reason: 'пара из диапазона [0.75, 0.80), исключая сам порог 0.8',
    );
    expect(
      _needsHumanReview(pair),
      isTrue,
      reason:
          'пара с уверенностью 0.78 ниже порога 0.8 → needsHumanReview == true; '
          'фактический порог $kPairingConfidenceThreshold её пропускает, '
          'и шумная пара уходит в LLM на додумывание',
    );
  });
}
