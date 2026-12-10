/// Модели стадии изображений P8.1.
///
/// Стадия выполняется **после** приёмки карточек и до импорта: определяет
/// [ImageStrategy] (`concrete | abstract | none`), получает объект и тип
/// визуализации, ищет картинку и проверяет её. `none` — нормальный результат:
/// карточка без картинки. Заглушек и синтетических изображений нет.
///
/// Домен не зависит от Flutter и HTTP: порты — в `image_stage_ports.dart`.
library;

import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/images/image_strategy.dart';

/// Карточка, отправляемая классификатору.
///
/// Передаётся только текст: модель выбирает стратегию по вопросу, ответу,
/// тегам и типу карточки.
class ImageClassifyCard {
  /// Создаёт карточку для классификации.
  const ImageClassifyCard({
    required this.key,
    required this.front,
    required this.back,
    this.tags = const <String>[],
    this.cardType,
  });

  /// Стабильный ключ внутри прогона (индекс карточки).
  final String key;

  /// Вопрос карточки.
  final String front;

  /// Ответ карточки.
  final String back;

  /// Теги карточки.
  final List<String> tags;

  /// Тип карточки (`basic`, `basic_reversed`, `cloze`); `null` — неизвестен.
  final String? cardType;
}

/// Решение классификатора по одной карточке.
class ImageStrategyDecision {
  /// Создаёт решение.
  const ImageStrategyDecision({
    required this.strategy,
    this.reason,
    this.query,
    this.fallbackQuery,
    this.kind = GeneratedCardImageKind.photo,
  });

  /// Карточке картинка не нужна.
  const ImageStrategyDecision.none({this.reason})
    : strategy = ImageStrategy.none,
      query = null,
      fallbackQuery = null,
      kind = GeneratedCardImageKind.photo;

  /// Стратегия иллюстрации.
  final ImageStrategy strategy;

  /// Краткое обоснование решения (для отчёта/диагностики).
  final String? reason;

  /// Поисковый запрос на английском; `null` — не задан.
  final String? query;

  /// Более общий запасной запрос; `null` — не задан.
  final String? fallbackQuery;

  /// Вид визуализации.
  final GeneratedCardImageKind kind;
}

/// Результат проверки найденной картинки.
class ImageVerification {
  const ImageVerification._({required this.accepted, this.reason});

  /// Картинка прошла проверку.
  const ImageVerification.accepted() : this._(accepted: true);

  /// Картинка отклонена; [reason] — машинный код причины.
  const ImageVerification.rejected([ImageVerificationReason? reason])
    : this._(accepted: false, reason: reason);

  /// true — картинка подходит карточке.
  final bool accepted;

  /// Причина отказа; `null` — проверка не дала причины.
  final ImageVerificationReason? reason;
}

/// Причина отказа проверки изображения.
enum ImageVerificationReason {
  /// Пустые байты.
  emptyBytes,

  /// Формат не поддерживается (не JPEG/PNG/WebP).
  unsupportedFormat,

  /// MIME не совпадает с сигнатурой.
  mimeMismatch,

  /// Размеры/пропорции не годятся для карточки.
  dimensions,

  /// Содержание не соответствует карточке (проверка релевантности).
  relevance,

  /// Иная причина (реализация проверки).
  other,
}

/// Статус карточки после стадии.
enum ImageStageStatus {
  /// Картинка получена и проверена.
  ready,

  /// Стратегия `none`: карточка без картинки (нормальный результат).
  noImageNeeded,

  /// У карточки уже была картинка до стадии.
  alreadyHasImage,

  /// Картинки нет; причина — в [ImageStageEntry.reason].
  failed,
}

/// Причина отсутствия картинки или сбоя стадии.
enum ImageStageReason {
  /// Стратегия `none` — карточке картинка не нужна.
  strategyNone,

  /// Классификатор не ответил для этой карточки.
  classifierUnavailable,

  /// Нужна картинка, но классификатор не дал запрос.
  noQuery,

  /// Поиск не нашёл подходящего кандидата.
  notFound,

  /// Найденная картинка не прошла проверку.
  rejected,

  /// Поисковик вернул изображение, уже прикреплённое к другой карточке
  /// (тот же URL или те же байты); альтернативы не нашлось.
  duplicate,

  /// Файл не удалось записать в локальное хранилище.
  storeFailed,

  /// Бюджет времени поиска исчерпан.
  budgetExhausted,

  /// Поиск упал (исключение источника).
  searchFailed,
}

/// Запись отчёта по одной карточке.
class ImageStageEntry {
  /// Создаёт запись.
  const ImageStageEntry({
    required this.index,
    required this.status,
    required this.hadImageBefore,
    this.classified = true,
    this.strategy,
    this.reason,
    this.query,
    this.imagePath,
  });

  /// Индекс карточки во входном списке.
  final int index;

  /// Итоговый статус.
  final ImageStageStatus status;

  /// Классификатор (или карточка) дал стратегию.
  final bool classified;

  /// Выбранная стратегия; `null` — не определена.
  final ImageStrategy? strategy;

  /// Причина отсутствия картинки/сбоя.
  final ImageStageReason? reason;

  /// Запрос, по которому искали.
  final String? query;

  /// Относительный путь локального файла (не URL).
  final String? imagePath;

  /// Была ли картинка у карточки до стадии.
  final bool hadImageBefore;

  /// true — карточка получила картинку на этой стадии.
  bool get isReady => status == ImageStageStatus.ready;
}

/// Отчёт стадии: счётчики по стратегиям и причины отсутствия картинок.
class ImageStageReport {
  /// Создаёт отчёт.
  ImageStageReport({required List<ImageStageEntry> entries})
    : entries = List<ImageStageEntry>.unmodifiable(entries);

  /// Пустой отчёт (стадия не запускалась).
  factory ImageStageReport.empty() => ImageStageReport(entries: const []);

  /// Записи по карточкам в порядке входного списка.
  final List<ImageStageEntry> entries;

  /// Карточек, по которым известна стратегия.
  int get classified => entries.where((entry) => entry.classified).length;

  /// Стратегия `concrete`.
  int get concrete => _count(ImageStrategy.concrete);

  /// Стратегия `abstract`.
  int get abstract => _count(ImageStrategy.abstract);

  /// Стратегия `none`.
  int get none => _count(ImageStrategy.none);

  /// Карточек с картинкой (созданной стадией или уже бывшей).
  int get withImage => entries
      .where(
        (entry) =>
            entry.isReady || entry.status == ImageStageStatus.alreadyHasImage,
      )
      .length;

  /// Из них `concrete`.
  int get withImageConcrete => entries
      .where(
        (entry) =>
            (entry.isReady ||
                entry.status == ImageStageStatus.alreadyHasImage) &&
            entry.strategy == ImageStrategy.concrete,
      )
      .length;

  /// Из них `abstract`.
  int get withImageAbstract => entries
      .where(
        (entry) =>
            (entry.isReady ||
                entry.status == ImageStageStatus.alreadyHasImage) &&
            entry.strategy == ImageStrategy.abstract,
      )
      .length;

  /// Карточек без картинки: `none` + не нашли/проверка/сбой.
  int get withoutImage => entries
      .where(
        (entry) =>
            entry.status == ImageStageStatus.noImageNeeded ||
            entry.status == ImageStageStatus.failed,
      )
      .length;

  /// Карточек, для которых классификатор не ответил.
  int get classifierFailures =>
      entries.where((entry) => !entry.classified).length;

  /// Счётчики причин отсутствия картинки.
  Map<ImageStageReason, int> get reasons {
    final Map<ImageStageReason, int> counts = <ImageStageReason, int>{};
    for (final ImageStageEntry entry in entries) {
      final ImageStageReason? reason = entry.reason;
      if (reason == null) continue;
      counts[reason] = (counts[reason] ?? 0) + 1;
    }
    return Map<ImageStageReason, int>.unmodifiable(counts);
  }

  int _count(ImageStrategy strategy) =>
      entries.where((entry) => entry.strategy == strategy).length;

  @override
  String toString() =>
      'ImageStageReport(concrete: $concrete, abstract: $abstract, '
      'none: $none, withImage: $withImage, withoutImage: $withoutImage)';
}

/// Итог стадии: карточки (с картинками и путями) и отчёт.
class ImageStageOutcome {
  /// Создаёт итог.
  ImageStageOutcome({required List<GeneratedCard> cards, required this.report})
    : cards = List<GeneratedCard>.unmodifiable(cards);

  /// Карточки после стадии (изображения в памяти + `localPath`).
  final List<GeneratedCard> cards;

  /// Отчёт для UI.
  final ImageStageReport report;

  /// Пустой итог без изменений (стадия не запускалась).
  factory ImageStageOutcome.empty(List<GeneratedCard> cards) =>
      ImageStageOutcome(cards: cards, report: ImageStageReport.empty());
}

/// Политика стадии: батчи классификатора, конкурентность и бюджет поиска.
class ImageStagePolicy {
  /// Создаёт политику.
  const ImageStagePolicy({
    // P3 (ADR-096): 20 -> 40: промпт классификатора (2 927 симв.) и карточки
    // дешевле в одном запросе; вердиктов на 40 карточек ~1 200 токенов.
    this.classifyBatchSize = 40,
    this.classifyConcurrency = 2,
    this.searchConcurrency = 3,
    this.searchBudget = const Duration(seconds: 180),
  });

  /// Сколько карточек уходит в один запрос классификатора.
  final int classifyBatchSize;

  /// Сколько батчей классификатора выполняется одновременно.
  ///
  /// 2 — ускорение без всплеска rate limit: P8 идёт после P4, конкурировать
  /// с генерацией за лимит провайдера не нужно.
  final int classifyConcurrency;

  /// Сколько поисков выполняется одновременно.
  final int searchConcurrency;

  /// Суммарный бюджет времени поиска (только вызовы `findImage`).
  final Duration searchBudget;
}
