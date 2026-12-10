/// Цены и тариф DeepSeek для отчёта генерации (S2-DoD-4 / R8).
///
/// Источник цен — официальная страница тарифов DeepSeek
/// (`https://api-docs.deepseek.com/quick_start/pricing`, CNY), сверка и
/// пересчёт зафиксированы в `orchestration/orch3/baseline/pricing_notes.md`:
/// - input cache **hit**: 0.02 ¥ / 0.04 ¥ (off-peak / peak) за 1M токенов;
/// - input cache **miss**: 1.00 ¥ / 2.00 ¥;
/// - output: 4.00 ¥ / 8.00 ¥.
///
/// Пик — Beijing (UTC+8) Mon–Fri 09:00–12:00 и 14:00–18:00, иначе off-peak.
/// **Праздники КНР не моделируются** (официальный календарь не входит в
/// приложение): в праздничные дни расчёт покажет пиковый тариф, хотя
/// провайдер возьмёт off-peak. Это известное ограничение, а не ошибка.
///
/// Цена — **nullable**: неизвестные токены не превращаются в ноль. Правило
/// репозитория (D-005) «в `lib/` цен нет» осознанно изменено этим срезом:
/// цены нужны, чтобы технический отчёт показывал реальную стоимость прогона,
/// а не оценку стенда. UI-настроек цен нет — прайс-лист доменный и общий.
/// Домен не зависит от Flutter.
library;

import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_preset.dart';

/// Цена за 1M токенов (¥) одной категории расхода.
class TokenPriceCny {
  /// Создаёт цену; отрицательные значения запрещены.
  const TokenPriceCny({
    required this.inputCacheHit,
    required this.inputCacheMiss,
    required this.output,
  }) : assert(inputCacheHit >= 0, 'Цена cache-hit не может быть отрицательной'),
       assert(
         inputCacheMiss >= 0,
         'Цена cache-miss не может быть отрицательной',
       ),
       assert(output >= 0, 'Цена вывода не может быть отрицательной');

  /// Цена входных токенов, попавших в кэш провайдера (¥ за 1M).
  final double inputCacheHit;

  /// Цена входных токенов, не попавших в кэш (¥ за 1M).
  final double inputCacheMiss;

  /// Цена токенов ответа, включая токены рассуждения (¥ за 1M).
  final double output;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TokenPriceCny &&
          other.inputCacheHit == inputCacheHit &&
          other.inputCacheMiss == inputCacheMiss &&
          other.output == output;

  @override
  int get hashCode => Object.hash(inputCacheHit, inputCacheMiss, output);

  @override
  String toString() =>
      'TokenPriceCny(hit: $inputCacheHit, miss: $inputCacheMiss, '
      'out: $output ¥/1M)';
}

/// Тариф DeepSeek: обычный или пиковый (цены ×2 по всем категориям).
enum DeepSeekTariff {
  /// Дешёвый тариф: всё время вне пиковых окон, включая выходные.
  offPeak,

  /// Пиковый тариф: Beijing Mon–Fri 09:00–12:00 и 14:00–18:00.
  peak;

  /// true — действует пиковый (удвоенный) тариф.
  bool get isPeak => this == DeepSeekTariff.peak;
}

/// Прайс-лист одной модели DeepSeek: цены за 1M токенов по двум тарифам.
class DeepSeekPriceTable {
  /// Создаёт прайс-лист модели.
  const DeepSeekPriceTable({
    required this.modelId,
    required this.offPeak,
    required this.peak,
  }) : assert(modelId != '', 'У прайс-листа обязан быть id модели');

  /// id модели, к которой относится таблица (`deepseek-flash`, …).
  final String modelId;

  /// Цены дешёвого тарифа.
  final TokenPriceCny offPeak;

  /// Цены пикового тарифа.
  final TokenPriceCny peak;

  /// Цены действующего тарифа.
  TokenPriceCny priceFor(DeepSeekTariff tariff) =>
      tariff.isPeak ? peak : offPeak;

  @override
  String toString() => 'DeepSeekPriceTable($modelId)';
}

/// Официальные цены `deepseek-flash` (¥ за 1M токенов).
const DeepSeekPriceTable kDeepSeekFlashPriceTable = DeepSeekPriceTable(
  modelId: 'deepseek-flash',
  offPeak: TokenPriceCny(
    inputCacheHit: 0.02,
    inputCacheMiss: 1.00,
    output: 4.00,
  ),
  peak: TokenPriceCny(inputCacheHit: 0.04, inputCacheMiss: 2.00, output: 8.00),
);

/// Официальные цены `deepseek-v4-pro` (¥ за 1M токенов).
///
/// Модель не выбирается по умолчанию, но её аккаунты существуют: подставлять
/// им цены `deepseek-flash` нельзя — таблица из того же источника.
const DeepSeekPriceTable kDeepSeekV4ProPriceTable = DeepSeekPriceTable(
  modelId: 'deepseek-v4-pro',
  offPeak: TokenPriceCny(
    inputCacheHit: 0.15,
    inputCacheMiss: 4.50,
    output: 13.50,
  ),
  peak: TokenPriceCny(inputCacheHit: 0.30, inputCacheMiss: 9.00, output: 27.00),
);

/// true — аккаунт относится к DeepSeek (пресет каталога или его адрес).
bool isDeepSeekAccount(ProviderAccount account) {
  if (account.presetId == 'deepseek') return true;
  return providerPresetByBaseUrl(account.baseUrl)?.id == 'deepseek';
}

/// Прайс-лист аккаунта; `null` — цены для этой модели не подтверждены.
///
/// Legacy-имена (`deepseek-chat`, `deepseek-reasoner`) получают `null`:
/// официальной цены для них в сверенных источниках нет, а подставлять цену
/// другой модели значит показывать выдуманную сумму.
DeepSeekPriceTable? deepSeekPriceTableFor(ProviderAccount account) {
  if (!isDeepSeekAccount(account)) return null;
  return switch (account.modelId) {
    'deepseek-flash' => kDeepSeekFlashPriceTable,
    'deepseek-v4-pro' => kDeepSeekV4ProPriceTable,
    _ => null,
  };
}

/// Расписание тарифов DeepSeek (Beijing, UTC+8).
///
/// Часовой пояс пользователя не важен: [tariffAt] и [nextOffPeakStart]
/// принимают момент в любом представлении и сами переводят его в Beijing.
class DeepSeekPricing {
  /// Создаёт расписание (все параметры — константы правила DeepSeek).
  const DeepSeekPricing();

  /// Смещение Beijing от UTC.
  static const Duration beijingOffset = Duration(hours: 8);

  /// Начало первого пикового окна, минуты от полуночи (09:00).
  static const int morningPeakStartMinute = 9 * 60;

  /// Конец первого пикового окна (12:00).
  static const int morningPeakEndMinute = 12 * 60;

  /// Начало второго пикового окна (14:00).
  static const int eveningPeakStartMinute = 14 * 60;

  /// Конец второго пикового окна (18:00).
  static const int eveningPeakEndMinute = 18 * 60;

  /// Тариф на момент [local] (локальное или UTC-время — любой момент).
  DeepSeekTariff tariffAt(DateTime local) {
    final DateTime beijing = _beijingWallClock(local);
    if (!_isWorkday(beijing.weekday)) return DeepSeekTariff.offPeak;
    final int minuteOfDay = beijing.hour * 60 + beijing.minute;
    final bool inMorning =
        minuteOfDay >= morningPeakStartMinute &&
        minuteOfDay < morningPeakEndMinute;
    final bool inEvening =
        minuteOfDay >= eveningPeakStartMinute &&
        minuteOfDay < eveningPeakEndMinute;
    return inMorning || inEvening
        ? DeepSeekTariff.peak
        : DeepSeekTariff.offPeak;
  }

  /// Ближайшее начало off-peak в **локальном** времени пользователя.
  ///
  /// В пик — конец текущего окна (12:00 или 18:00 Beijing); в off-peak,
  /// включая выходные, — сам [local] («уже дешёвый тариф»). Возвращаемое
  /// значение — тот же момент в локальном поясе устройства: UI печатает его
  /// `HH:mm` без названий часовых поясов (их нельзя хардкодить в ARB).
  DateTime nextOffPeakStart(DateTime local) {
    if (tariffAt(local) != DeepSeekTariff.peak) return local;
    final DateTime beijing = _beijingWallClock(local);
    final int minuteOfDay = beijing.hour * 60 + beijing.minute;
    final int endMinute = minuteOfDay < morningPeakEndMinute
        ? morningPeakEndMinute
        : eveningPeakEndMinute;
    final DateTime endBeijing = DateTime.utc(
      beijing.year,
      beijing.month,
      beijing.day,
      endMinute ~/ 60,
    );
    // Beijing — фиксированное UTC+8 (переходов на летнее время нет).
    return endBeijing.subtract(beijingOffset).toLocal();
  }

  static DateTime _beijingWallClock(DateTime instant) =>
      instant.toUtc().add(beijingOffset);

  static bool _isWorkday(int weekday) =>
      weekday >= DateTime.monday && weekday <= DateTime.friday;
}

/// Разложение цены прогона: сколько токенов каждой категории и сколько ¥.
///
/// [costCny] `null` — хотя бы одна обязательная часть расхода неизвестна;
/// известные части при этом сохраняются (не заменяются нулём).
class DeepSeekCostEstimate {
  /// Создаёт разложение.
  const DeepSeekCostEstimate({
    required this.tariff,
    required this.prices,
    required this.costCny,
    required this.promptTokens,
    required this.cacheHitTokens,
    required this.cacheMissTokens,
    required this.completionTokens,
    required this.inputUnknown,
    required this.outputUnknown,
  });

  /// Тариф, по которому посчитана цена.
  final DeepSeekTariff tariff;

  /// Прайс-лист модели.
  final DeepSeekPriceTable prices;

  /// Стоимость прогона в ¥; `null` — часть расхода неизвестна.
  final double? costCny;

  /// Всего входных токенов; `null` — неизвестно (не ноль).
  final int? promptTokens;

  /// Входные токены, попавшие в кэш; `null` — неизвестно.
  final int? cacheHitTokens;

  /// Входные токены, не попавшие в кэш; `null` — неизвестно.
  final int? cacheMissTokens;

  /// Токены ответа; `null` — неизвестно.
  final int? completionTokens;

  /// true — разделение входа на hit/miss не известно (цена не считается).
  final bool inputUnknown;

  /// true — токены ответа не известны (цена не считается).
  final bool outputUnknown;

  /// true — цена посчитана полностью.
  bool get isComplete => costCny != null;

  @override
  String toString() =>
      'DeepSeekCostEstimate(${costCny?.toStringAsFixed(6) ?? 'unknown'} ¥, '
      '${tariff.name}, hit: ${cacheHitTokens ?? '?'}, '
      'miss: ${cacheMissTokens ?? '?'}, out: ${completionTokens ?? '?'})';
}

/// Цена прогона в ¥ по расходу [usages] и тарифу [tariff].
///
/// Правила:
/// - вход считается **раздельно** по cache-hit и cache-miss (цены разные);
/// - split берётся из [TokenUsage.cacheHitTokens]/[TokenUsage.cacheMissTokens],
///   недостающая половина выводится из [TokenUsage.promptTokens] только если
///   результат неотрицателен; иначе вход «неизвестен»;
/// - [TokenUsage.completionTokens] включает токены рассуждения — они
///   оплачиваются по цене ответа и отдельно не суммируются;
/// - неизвестная часть расхода делает [DeepSeekCostEstimate.costCny] `null`,
///   известные части сохраняются; пустой список — тоже «неизвестно», а не 0;
/// - известные нулевые токены дают честный `0.0`, а не `null`.
DeepSeekCostEstimate estimateCostCny(
  Iterable<TokenUsage> usages, {
  required DeepSeekTariff tariff,
  DeepSeekPriceTable prices = kDeepSeekFlashPriceTable,
}) {
  var hitSum = 0;
  var missSum = 0;
  var promptSum = 0;
  var completionSum = 0;
  var inputKnown = true;
  var promptKnown = true;
  var outputKnown = true;
  var sawUsage = false;

  for (final TokenUsage usage in usages) {
    sawUsage = true;
    final _InputSplit split = _splitInput(usage);
    if (split.hit == null || split.miss == null) {
      inputKnown = false;
    } else {
      hitSum += split.hit!;
      missSum += split.miss!;
    }
    if (split.prompt == null) {
      promptKnown = false;
    } else {
      promptSum += split.prompt!;
    }
    final int? completion = usage.completionTokens;
    if (completion == null) {
      outputKnown = false;
    } else {
      completionSum += completion;
    }
  }

  if (!sawUsage) {
    return DeepSeekCostEstimate(
      tariff: tariff,
      prices: prices,
      costCny: null,
      promptTokens: null,
      cacheHitTokens: null,
      cacheMissTokens: null,
      completionTokens: null,
      inputUnknown: true,
      outputUnknown: true,
    );
  }

  final TokenPriceCny price = prices.priceFor(tariff);
  final double? cost = inputKnown && outputKnown
      ? (hitSum * price.inputCacheHit +
                missSum * price.inputCacheMiss +
                completionSum * price.output) /
            1000000
      : null;
  return DeepSeekCostEstimate(
    tariff: tariff,
    prices: prices,
    costCny: cost,
    promptTokens: promptKnown ? promptSum : null,
    cacheHitTokens: inputKnown ? hitSum : null,
    cacheMissTokens: inputKnown ? missSum : null,
    completionTokens: outputKnown ? completionSum : null,
    inputUnknown: !inputKnown,
    outputUnknown: !outputKnown,
  );
}

/// Вход одного `usage`, разложенный на hit/miss и суммарный prompt.
class _InputSplit {
  const _InputSplit({
    required this.hit,
    required this.miss,
    required this.prompt,
  });

  final int? hit;
  final int? miss;
  final int? prompt;
}

_InputSplit _splitInput(TokenUsage usage) {
  final int? prompt = usage.promptTokens;
  final int? hit = usage.cacheHitTokens;
  final int? miss = usage.cacheMissTokens;
  if (hit != null && miss != null && hit >= 0 && miss >= 0) {
    return _InputSplit(hit: hit, miss: miss, prompt: prompt ?? hit + miss);
  }
  if (prompt != null && prompt >= 0) {
    if (hit != null && hit >= 0 && hit <= prompt) {
      return _InputSplit(hit: hit, miss: prompt - hit, prompt: prompt);
    }
    if (miss != null && miss >= 0 && miss <= prompt) {
      return _InputSplit(hit: prompt - miss, miss: miss, prompt: prompt);
    }
  }
  // Split неизвестен: цена входа не выдумывается, prompt остаётся фактом.
  return _InputSplit(hit: null, miss: null, prompt: prompt);
}
