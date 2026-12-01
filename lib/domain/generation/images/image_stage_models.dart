/// Модели стадии изображений P8.
///
/// Стадия выполняется **после** приёмки карточек и до импорта: классифицирует
/// карточку (`image_required`), получает объект и тип визуализации, ищет
/// картинку, проверяет её и при провале пробует генерацию (если провайдер её
/// поддерживает). Провал стадии не отменяет импорт: карточка сохраняется без
/// картинки, причина уходит в отчёт.
///
/// Домен не зависит от Flutter и HTTP: порты — в `image_stage_ports.dart`.
library;

import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generated_card.dart';

/// Карточка, отправляемая классификатору.
///
/// Передаётся только текст: модель решает, нужна ли иллюстрация, по вопросу,
/// ответу, тегам и типу карточки.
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
class ImageRequirement {
  /// Создаёт решение.
  const ImageRequirement({
    required this.imageRequired,
    this.reason,
    this.query,
    this.fallbackQuery,
    this.kind = GeneratedCardImageKind.photo,
  });

  /// Карточке картинка не нужна.
  const ImageRequirement.notRequired({this.reason})
    : imageRequired = false,
      query = null,
      fallbackQuery = null,
      kind = GeneratedCardImageKind.photo;

  /// Нужна ли карточке иллюстрация.
  final bool imageRequired;

  /// Краткое обоснование решения (для отчёта и диагностики).
  final String? reason;

  /// Поисковый запрос на английском; `null` — классификатор не дал запрос.
  final String? query;

  /// Более общий запасной запрос; `null` — не задан.
  final String? fallbackQuery;

  /// Вид визуализации.
  final GeneratedCardImageKind kind;
}

/// Запрос на генерацию иллюстрации (fallback после неудачного поиска).
class ImageGenerationRequest {
  /// Создаёт запрос.
  const ImageGenerationRequest({
    required this.front,
    required this.back,
    required this.query,
    required this.kind,
    this.fallbackQuery,
  });

  /// Вопрос карточки.
  final String front;

  /// Ответ карточки.
  final String back;

  /// Поисковый запрос/описание объекта.
  final String query;

  /// Вид визуализации.
  final GeneratedCardImageKind kind;

  /// Запасной запрос; `null` — не задан.
  final String? fallbackQuery;
}

/// Результат проверки найденной/сгенерированной картинки.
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

  /// Картинке картинка не нужна.
  notRequired,

  /// У карточки уже была картинка до стадии.
  alreadyHasImage,

  /// Картинки нет; причина — в [ImageStageEntry.reason].
  failed,
}

/// Источник полученной картинки.
enum ImageStageImageSource {
  /// Внешний поиск по запросу классификатора.
  search,

  /// Генерация провайдером (fallback).
  generation,
}

/// Причина, по которой карточка осталась без картинки.
enum ImageStageReason {
  /// Классификатор не ответил для этой карточки.
  classifierUnavailable,

  /// Классификатор сказал «нужна», но не дал запрос.
  noQuery,

  /// Поиск не нашёл подходящего кандидата.
  notFound,

  /// Найденная картинка не прошла проверку.
  rejected,

  /// Генерация недоступна у провайдера (нет реализации).
  generationUnavailable,

  /// Генерация доступна, но не дала картинку.
  generationFailed,

  /// Сгенерированная картинка не прошла проверку.
  generationRejected,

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
    this.required = false,
    this.reason,
    this.source,
    this.query,
    this.imagePath,
  });

  /// Индекс карточки во входном списке.
  final int index;

  /// Итоговый статус.
  final ImageStageStatus status;

  /// Классификатор дал решение по карточке.
  final bool classified;

  /// Классификатор сказал «картинка нужна» (имеет смысл при [classified]).
  final bool required;

  /// Причина отсутствия картинки.
  final ImageStageReason? reason;

  /// Источник полученной картинки.
  final ImageStageImageSource? source;

  /// Запрос, по которому искали/генерировали.
  final String? query;

  /// Относительный путь локального файла (не URL).
  final String? imagePath;

  /// Была ли картинка у карточки до стадии.
  final bool hadImageBefore;

  /// true — карточка получила картинку на этой стадии.
  bool get isReady => status == ImageStageStatus.ready;
}

/// Отчёт стадии: числа для метрик 4а/4б и причины отсутствия картинок.
class ImageStageReport {
  /// Создаёт отчёт.
  ImageStageReport({required List<ImageStageEntry> entries})
    : entries = List<ImageStageEntry>.unmodifiable(entries);

  /// Пустой отчёт (стадия не запускалась).
  factory ImageStageReport.empty() => ImageStageReport(entries: const []);

  /// Записи по карточкам в порядке входного списка.
  final List<ImageStageEntry> entries;

  /// Карточек, по которым классификатор дал решение.
  int get classified => entries.where((entry) => entry.classified).length;

  /// Карточек с `image_required = true` (знаменатель метрики 4а).
  int get required =>
      entries.where((entry) => entry.classified && entry.required).length;

  /// Проверенных картинок из поиска.
  int get verified => entries
      .where(
        (entry) =>
            entry.isReady && entry.source == ImageStageImageSource.search,
      )
      .length;

  /// Картинок, полученных генерацией.
  int get generated => entries
      .where(
        (entry) =>
            entry.isReady && entry.source == ImageStageImageSource.generation,
      )
      .length;

  /// Карточек с картинкой (поиск + генерация).
  int get withImage => verified + generated;

  /// Карточек `image_required = true` без картинки.
  int get withoutImage => required - withImage;

  /// Карточек с `image_required = false`.
  int get notRequired =>
      entries.where((entry) => entry.classified && !entry.required).length;

  /// Карточек `image_required = false`, у которых картинка всё же есть
  /// (числитель обратной метрики 4б).
  int get notRequiredWithImage => entries
      .where(
        (entry) => entry.classified && !entry.required && entry.hadImageBefore,
      )
      .length;

  /// Обратная метрика 4б: доля карточек с картинкой при `image_required=false`.
  ///
  /// `0`, если карточек с `image_required=false` нет (метрика не применима).
  double get reverseCoverage =>
      notRequired == 0 ? 0 : notRequiredWithImage / notRequired;

  /// Покрытие 4а: `|required и картинка| / |required|`.
  ///
  /// `1`, если `image_required=true` карточек нет: пустое множество покрыто.
  double get coverage => required == 0 ? 1 : withImage / required;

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

  /// Число карточек, для которых классификатор не ответил.
  int get classifierFailures =>
      entries.where((entry) => !entry.classified).length;

  @override
  String toString() =>
      'ImageStageReport(required: $required, withImage: $withImage, '
      'coverage: ${coverage.toStringAsFixed(2)}, '
      'classifierFailures: $classifierFailures)';
}

/// Итог стадии: карточки (с картинками и путями) и отчёт.
class ImageStageOutcome {
  /// Создаёт итог.
  ImageStageOutcome({required List<GeneratedCard> cards, required this.report})
    : cards = List<GeneratedCard>.unmodifiable(cards);

  /// Карточки после стадии (изображения в памяти + `localPath`).
  final List<GeneratedCard> cards;

  /// Отчёт для метрик и UI.
  final ImageStageReport report;

  /// Пустой итог без изменений (стадия не запускалась).
  factory ImageStageOutcome.empty(List<GeneratedCard> cards) =>
      ImageStageOutcome(cards: cards, report: ImageStageReport.empty());
}

/// Политика стадии: батчи классификатора, конкурентность и бюджет поиска.
class ImageStagePolicy {
  /// Создаёт политику.
  const ImageStagePolicy({
    this.classifyBatchSize = 20,
    this.searchConcurrency = 3,
    this.searchBudget = const Duration(seconds: 180),
  });

  /// Сколько карточек уходит в один запрос классификатора.
  final int classifyBatchSize;

  /// Сколько поисков выполняется одновременно.
  final int searchConcurrency;

  /// Суммарный бюджет времени поиска (только вызовы `findImage`).
  final Duration searchBudget;
}
