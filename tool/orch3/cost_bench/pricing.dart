/// Прайс DeepSeek в ¥ и правило тарифа (`baseline/pricing_notes.md`).
///
/// В `lib/` цен нет вообще (A2.0), поэтому прайс — **вход стенда**; версия
/// таблицы пишется в каждую строку jsonl. `prompt_cache_hit_tokens` адаптеры не
/// читают (A2.0/G2) → hit = 0, пометка `cache: estimated`, цена — ОЦЕНКА offline.
library;

/// Версия таблицы цен (в jsonl/json/csv).
const String kPriceTableVersion = 'deepseek-cny-2026-12-10';

/// Тариф DeepSeek (Beijing, UTC+8): пик пн–пт 09–12 и 14–18, иначе off-peak.
enum BenchTariff {
  peak('peak'),
  offPeak('off_peak');

  const BenchTariff(this.wireName);

  /// Имя в отчётах.
  final String wireName;
}

/// Цены за 1M токенов, ¥ (`deepseek-flash`).
class TokenPriceCny {
  const TokenPriceCny({
    required this.cacheHit,
    required this.cacheMiss,
    required this.output,
  });

  final double cacheHit, cacheMiss, output;
}

const TokenPriceCny kDeepSeekFlashPeakCny = TokenPriceCny(
  cacheHit: 0.04,
  cacheMiss: 2.00,
  output: 8.00,
);

const TokenPriceCny kDeepSeekFlashOffPeakCny = TokenPriceCny(
  cacheHit: 0.02,
  cacheMiss: 1.00,
  output: 4.00,
);

/// Прайс по тарифу.
TokenPriceCny priceForTariff(BenchTariff tariff) => tariff == BenchTariff.peak
    ? kDeepSeekFlashPeakCny
    : kDeepSeekFlashOffPeakCny;

/// Тариф по моменту времени (UTC). Праздники КНР не моделируются.
BenchTariff tariffFor(DateTime instant) {
  final DateTime beijing = instant.toUtc().add(const Duration(hours: 8));
  if (beijing.weekday > DateTime.friday) return BenchTariff.offPeak;
  final int minutes = beijing.hour * 60 + beijing.minute;
  final bool peak =
      (minutes >= 540 && minutes < 720) || (minutes >= 840 && minutes < 1080);
  return peak ? BenchTariff.peak : BenchTariff.offPeak;
}

/// Цена вызова в ¥; hit и miss считаются раздельно (pricing_notes §3.3).
double costCnyOf({
  required int inputTokens,
  required int cacheHitTokens,
  required int outputTokens,
  required TokenPriceCny price,
}) {
  final int total = inputTokens < 0 ? 0 : inputTokens;
  final int hit = cacheHitTokens.clamp(0, total);
  final int out = outputTokens < 0 ? 0 : outputTokens;
  return hit / 1e6 * price.cacheHit +
      (total - hit) / 1e6 * price.cacheMiss +
      out / 1e6 * price.output;
}
