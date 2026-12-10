import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/deepseek_pricing.dart';
import 'package:tezo/domain/generation/generation_result.dart';

import '../../../helpers/generation_fakes.dart';

/// S2-DoD-4 / R8: официальный прайс DeepSeek в ¥, пиковые окна Beijing
/// (UTC+8) и расчёт цены по hit/miss/out. Тесты не зависят от часового пояса
/// машины: все моменты заданы в UTC, ожидания сравниваются как UTC-инстанты.
void main() {
  const DeepSeekPricing pricing = DeepSeekPricing();

  // Понедельник 2026-12-14: 01:00 UTC = 09:00 Beijing и т. д.
  DateTime beijing(int hour, int minute, {int dayOffset = 0}) =>
      DateTime.utc(2026, 12, 14 + dayOffset, hour - 8, minute);

  group('DeepSeekPricing: пиковые окна Beijing (UTC+8)', () {
    test('границы 09:00/12:00/14:00/18:00 понедельника', () {
      expect(pricing.tariffAt(beijing(8, 59)), DeepSeekTariff.offPeak);
      expect(pricing.tariffAt(beijing(9, 0)), DeepSeekTariff.peak);
      expect(pricing.tariffAt(beijing(11, 59)), DeepSeekTariff.peak);
      expect(pricing.tariffAt(beijing(12, 0)), DeepSeekTariff.offPeak);
      expect(pricing.tariffAt(beijing(13, 59)), DeepSeekTariff.offPeak);
      expect(pricing.tariffAt(beijing(14, 0)), DeepSeekTariff.peak);
      expect(pricing.tariffAt(beijing(17, 59)), DeepSeekTariff.peak);
      expect(pricing.tariffAt(beijing(18, 0)), DeepSeekTariff.offPeak);
      expect(pricing.tariffAt(beijing(23, 59)), DeepSeekTariff.offPeak);
      expect(pricing.tariffAt(beijing(0, 0)), DeepSeekTariff.offPeak);
    });

    test('выходные — всегда off-peak, даже в час пика', () {
      expect(
        pricing.tariffAt(beijing(10, 0, dayOffset: 5)),
        DeepSeekTariff.offPeak,
        reason: 'суббота 2026-12-19',
      );
      expect(
        pricing.tariffAt(beijing(15, 0, dayOffset: 6)),
        DeepSeekTariff.offPeak,
        reason: 'воскресенье 2026-12-20',
      );
      expect(
        pricing.tariffAt(beijing(16, 0, dayOffset: 4)),
        DeepSeekTariff.peak,
        reason: 'пятница 2026-12-18 всё ещё рабочий день',
      );
    });

    test('локальное представление момента не меняет тариф', () {
      final DateTime instant = beijing(10, 30);
      expect(pricing.tariffAt(instant.toLocal()), DeepSeekTariff.peak);
      expect(pricing.tariffAt(instant), DeepSeekTariff.peak);
    });

    test('isPeak: только пиковый тариф', () {
      expect(DeepSeekTariff.peak.isPeak, isTrue);
      expect(DeepSeekTariff.offPeak.isPeak, isFalse);
    });
  });

  group('DeepSeekPricing.nextOffPeakStart', () {
    test('в первое окно — сегодня 12:00 Beijing', () {
      final DateTime next = pricing.nextOffPeakStart(beijing(10, 30));
      expect(next.toUtc(), DateTime.utc(2026, 12, 14, 4, 0));
    });

    test('во второе окно — сегодня 18:00 Beijing', () {
      final DateTime next = pricing.nextOffPeakStart(beijing(16, 0));
      expect(next.toUtc(), DateTime.utc(2026, 12, 14, 10, 0));
    });

    test('пятница вечером — тот же день, не следующий рабочий', () {
      final DateTime next = pricing.nextOffPeakStart(
        beijing(17, 59, dayOffset: 4),
      );
      expect(next.toUtc(), DateTime.utc(2026, 12, 18, 10, 0));
    });

    test('off-peak — «уже дешевле»: возвращается тот же момент', () {
      for (final DateTime offPeak in <DateTime>[
        beijing(13, 0),
        beijing(12, 0),
        beijing(18, 0),
        beijing(2, 0),
        beijing(10, 0, dayOffset: 5),
      ]) {
        expect(
          pricing.nextOffPeakStart(offPeak),
          offPeak,
          reason: 'вне пика подсказка о времени не нужна',
        );
      }
    });
  });

  group('estimateCostCny: hit/miss/out раздельно', () {
    const TokenUsage usage = TokenUsage(
      promptTokens: 1000,
      completionTokens: 500,
      totalTokens: 1500,
      cacheHitTokens: 400,
      cacheMissTokens: 600,
    );

    test('off-peak flash: 0.02/1.00/4.00 ¥ за 1M', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(<TokenUsage>[
        usage,
      ], tariff: DeepSeekTariff.offPeak);
      expect(estimate.costCny, closeTo(0.002608, 1e-12));
      expect(estimate.cacheHitTokens, 400);
      expect(estimate.cacheMissTokens, 600);
      expect(estimate.promptTokens, 1000);
      expect(estimate.completionTokens, 500);
      expect(estimate.inputUnknown, isFalse);
      expect(estimate.outputUnknown, isFalse);
      expect(estimate.isComplete, isTrue);
    });

    test('peak: цены ×2 (0.04/2.00/8.00)', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(<TokenUsage>[
        usage,
      ], tariff: DeepSeekTariff.peak);
      expect(estimate.costCny, closeTo(0.005216, 1e-12));
      expect(estimate.tariff, DeepSeekTariff.peak);
    });

    test('сумма по этапам: hit/miss/out складываются', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(const <TokenUsage>[
        TokenUsage(
          promptTokens: 300,
          completionTokens: 300,
          cacheHitTokens: 100,
          cacheMissTokens: 200,
        ),
        TokenUsage(
          promptTokens: 200,
          completionTokens: 100,
          cacheHitTokens: 50,
          cacheMissTokens: 150,
        ),
      ], tariff: DeepSeekTariff.offPeak);
      expect(estimate.promptTokens, 500);
      expect(estimate.cacheHitTokens, 150);
      expect(estimate.cacheMissTokens, 350);
      expect(estimate.completionTokens, 400);
      expect(estimate.costCny, closeTo(0.001953, 1e-12));
    });

    test('miss выводится из prompt − hit', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(const <TokenUsage>[
        TokenUsage(promptTokens: 100, completionTokens: 10, cacheHitTokens: 40),
      ], tariff: DeepSeekTariff.offPeak);
      expect(estimate.cacheMissTokens, 60);
      expect(estimate.costCny, closeTo(0.0001008, 1e-12));
    });

    test('hit выводится из prompt − miss', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(const <TokenUsage>[
        TokenUsage(
          promptTokens: 100,
          completionTokens: 10,
          cacheMissTokens: 60,
        ),
      ], tariff: DeepSeekTariff.offPeak);
      expect(estimate.cacheHitTokens, 40);
      expect(estimate.costCny, closeTo(0.0001008, 1e-12));
    });

    test('v4-pro: другая таблица цен', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(
        <TokenUsage>[usage],
        tariff: DeepSeekTariff.offPeak,
        prices: kDeepSeekV4ProPriceTable,
      );
      expect(estimate.costCny, closeTo(0.00951, 1e-12));
    });
  });

  group('estimateCostCny: неизвестное не превращается в ноль', () {
    test('нет split входа — цена null, факты сохранены', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(const <TokenUsage>[
        TokenUsage(promptTokens: 100, completionTokens: 50),
      ], tariff: DeepSeekTariff.offPeak);
      expect(estimate.costCny, isNull);
      expect(estimate.inputUnknown, isTrue);
      expect(estimate.outputUnknown, isFalse);
      expect(estimate.promptTokens, 100);
      expect(estimate.cacheHitTokens, isNull);
      expect(estimate.cacheMissTokens, isNull);
      expect(estimate.completionTokens, 50);
    });

    test('нет completion — цена null, input известен', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(const <TokenUsage>[
        TokenUsage(promptTokens: 30, cacheHitTokens: 10, cacheMissTokens: 20),
      ], tariff: DeepSeekTariff.offPeak);
      expect(estimate.costCny, isNull);
      expect(estimate.outputUnknown, isTrue);
      expect(estimate.cacheHitTokens, 10);
      expect(estimate.cacheMissTokens, 20);
      expect(estimate.completionTokens, isNull);
    });

    test('пустой список — цена неизвестна, а не ¥0', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(
        const <TokenUsage>[],
        tariff: DeepSeekTariff.offPeak,
      );
      expect(estimate.costCny, isNull);
      expect(estimate.promptTokens, isNull);
      expect(estimate.cacheHitTokens, isNull);
      expect(estimate.cacheMissTokens, isNull);
      expect(estimate.completionTokens, isNull);
      expect(estimate.inputUnknown, isTrue);
      expect(estimate.outputUnknown, isTrue);
    });

    test(
      'противоречивый split (hit > prompt) — цена null, не отрицательная',
      () {
        final DeepSeekCostEstimate estimate = estimateCostCny(
          const <TokenUsage>[
            TokenUsage(
              promptTokens: 100,
              completionTokens: 10,
              cacheHitTokens: 150,
            ),
          ],
          tariff: DeepSeekTariff.offPeak,
        );
        expect(estimate.costCny, isNull);
        expect(estimate.cacheHitTokens, isNull);
        expect(estimate.cacheMissTokens, isNull);
        expect(estimate.promptTokens, 100);
      },
    );

    test('известные нулевые токены — честный ¥0', () {
      final DeepSeekCostEstimate estimate = estimateCostCny(const <TokenUsage>[
        TokenUsage(
          promptTokens: 0,
          completionTokens: 0,
          totalTokens: 0,
          cacheHitTokens: 0,
          cacheMissTokens: 0,
        ),
      ], tariff: DeepSeekTariff.offPeak);
      expect(estimate.costCny, 0);
      expect(estimate.inputUnknown, isFalse);
      expect(estimate.outputUnknown, isFalse);
    });
  });

  group('Прайс и аккаунт', () {
    test('flash и v4-pro — свои таблицы, legacy и чужие — без цены', () {
      expect(
        deepSeekPriceTableFor(testProviderAccount(modelId: 'deepseek-flash')),
        same(kDeepSeekFlashPriceTable),
      );
      expect(
        deepSeekPriceTableFor(testProviderAccount(modelId: 'deepseek-v4-pro')),
        same(kDeepSeekV4ProPriceTable),
      );
      expect(
        deepSeekPriceTableFor(testProviderAccount(modelId: 'deepseek-chat')),
        isNull,
        reason: 'цены legacy-имени не подтверждены',
      );
      expect(
        deepSeekPriceTableFor(testProviderAccount(presetId: 'openai')),
        isNull,
        reason: 'чужому провайдеру ¥-прайс DeepSeek не подставляется',
      );
    });

    test('адрес каталога определяет DeepSeek и без presetId', () {
      final account = testCustomProviderAccount(
        baseUrl: 'https://api.deepseek.com/',
        modelId: 'deepseek-flash',
      );
      expect(isDeepSeekAccount(account), isTrue);
      expect(deepSeekPriceTableFor(account), same(kDeepSeekFlashPriceTable));
    });

    test('кастомная модель на адресе DeepSeek — без цены', () {
      final account = testCustomProviderAccount(
        baseUrl: 'https://api.deepseek.com',
        modelId: 'qwen2.5',
      );
      expect(isDeepSeekAccount(account), isTrue);
      expect(deepSeekPriceTableFor(account), isNull);
    });
  });
}
