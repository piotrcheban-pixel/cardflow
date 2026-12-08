import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/acceptance/quota_contract.dart';
import 'package:tezo/domain/generation/acceptance/quota_ledger.dart';

GenerationQuotas _quotas(Map<String, int> values) {
  var planned = 0;
  for (final int value in values.values) {
    planned += value;
  }
  return GenerationQuotas(
    plannedCards: planned,
    units: <UnitQuota>[
      for (final MapEntry<String, int> entry in values.entries)
        UnitQuota(id: entry.key, quota: entry.value),
    ],
  );
}

void main() {
  group('GenerationQuotas', () {
    test('сумма квот равна plannedCards', () {
      final GenerationQuotas quotas = _quotas(<String, int>{'a': 30, 'b': 20});
      expect(quotas.totalQuota, 50);
      expect(quotas.plannedCards, 50);
    });

    test('plannedCards > 0 без квот запрещён', () {
      expect(
        () => GenerationQuotas(plannedCards: 5, units: const <UnitQuota>[]),
        throwsArgumentError,
      );
    });

    test('сумма квот, не равная plannedCards, запрещена', () {
      expect(
        () => GenerationQuotas(
          plannedCards: 50,
          units: const <UnitQuota>[
            UnitQuota(id: 'a', quota: 30),
            UnitQuota(id: 'b', quota: 19),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('дубликаты id и отрицательные квоты запрещены', () {
      expect(
        () => GenerationQuotas(
          plannedCards: 10,
          units: const <UnitQuota>[
            UnitQuota(id: 'a', quota: 5),
            UnitQuota(id: 'a', quota: 5),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => UnitQuota(id: 'a', quota: -1),
        throwsAssertionError,
        reason: 'UnitQuota не пропускает отрицательную квоту уже в assert',
      );
    });

    test('plannedCards == 0 с пустыми квотами валиден', () {
      final GenerationQuotas quotas = GenerationQuotas(
        plannedCards: 0,
        units: const <UnitQuota>[],
      );
      expect(quotas.totalQuota, 0);
    });
  });

  group('QuotaLedger', () {
    test('начальные квоты неизменяемы, остаток равен сумме', () {
      final QuotaLedger ledger = QuotaLedger.fromQuotas(
        _quotas(<String, int>{'a': 30, 'b': 20}),
      );
      expect(ledger.initialQuotaByUnit, <String, int>{'a': 30, 'b': 20});
      expect(ledger.activeTargetByUnit, <String, int>{'a': 30, 'b': 20});
      expect(ledger.totalRemaining, 50);
    });

    test('recordAccepted уменьшает остаток и не уходит ниже нуля', () {
      QuotaLedger ledger = QuotaLedger.fromQuotas(
        _quotas(<String, int>{'a': 10, 'b': 40}),
      );
      ledger = ledger.recordAccepted('a', count: 30);
      expect(ledger.remainingByUnit['a'], 0);
      expect(ledger.totalRemaining, 40);
    });

    test('exhaust помечает юнит исчерпанным и не двигает квоту (P7)', () {
      final QuotaLedger ledger = QuotaLedger.fromQuotas(
        _quotas(<String, int>{'a': 30, 'b': 20}),
      );
      final QuotaLedger after = ledger.exhaust('a');
      // Перенос квоты увеличил бы quotaTarget приёмника, а снимок P7 это
      // запрещает (ADR-068). Остаток остаётся честным долгом.
      expect(after.remainingByUnit['a'], 30);
      expect(after.remainingByUnit['b'], 20);
      expect(after.activeTargetByUnit['a'], 0);
      expect(after.totalRemaining, 50, reason: 'сумма не теряется');
      expect(after.isExhausted('a'), isTrue);
    });

    test('exhaust без активных юнитов сохраняет остаток как shortfall', () {
      final QuotaLedger ledger = QuotaLedger.fromQuotas(
        _quotas(<String, int>{'a': 10}),
      );
      final QuotaLedger after = ledger.exhaust('a');
      expect(after.remainingByUnit['a'], 10);
      expect(after.totalRemaining, 10);
      expect(after.activeTargetByUnit['a'], 0);
    });

    test('исчерпание сохраняет сумму остатка и не двигает квоту', () {
      QuotaLedger ledger = QuotaLedger.fromQuotas(
        _quotas(<String, int>{'a': 10, 'b': 20, 'c': 30}),
      );
      ledger = ledger.recordAccepted('a', count: 4);
      ledger = ledger.exhaust('a');
      expect(ledger.totalRemaining, 56);
      expect(ledger.remainingByUnit, <String, int>{'a': 6, 'b': 20, 'c': 30});
      ledger = ledger.exhaust('b');
      expect(ledger.totalRemaining, 56);
      expect(ledger.remainingByUnit['b'], 20);
      expect(ledger.remainingByUnit['c'], 30);
      expect(ledger.isExhausted('a'), isTrue);
      expect(ledger.isExhausted('b'), isTrue);
    });

    test('distributeByWeights — наибольшие остатки и стабильный порядок', () {
      expect(
        QuotaLedger.distributeByWeights(80, <String, int>{
          'a': 10,
          'b': 20,
          'c': 20,
        }),
        <String, int>{'a': 16, 'b': 32, 'c': 32},
      );
      expect(
        QuotaLedger.distributeByWeights(4, <String, int>{
          'a': 1,
          'b': 1,
          'c': 1,
        }),
        <String, int>{'a': 2, 'b': 1, 'c': 1},
      );
      expect(
        QuotaLedger.distributeByWeights(0, <String, int>{'a': 1}),
        isEmpty,
      );
    });
  });
}
