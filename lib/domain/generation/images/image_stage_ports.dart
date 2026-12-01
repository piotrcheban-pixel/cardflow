/// Порты стадии изображений P8.
///
/// Домен не знает ни HTTP, ни файловой системы: реализации приходят из
/// `lib/api/` (классификатор, проверка, поиск) и `lib/data/` (хранилище).
library;

import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/provider_account.dart';

/// Классификатор `image_required` и объекта визуализации.
abstract interface class ImageRequirementClassifier {
  /// Возвращает решение на **каждую** карточку в порядке [cards].
  ///
  /// Несоблюдение длины — ошибка стадии: карточка не может потеряться молча.
  Future<List<ImageRequirement>> classify(
    List<ImageClassifyCard> cards, {
    required ProviderAccount account,
  });
}

/// Генератор иллюстраций (fallback, если поиск не дал проверенной картинки).
///
/// В приложении нет провайдера с image-выходом: production-реализации нет,
/// стадия честно пишет `generationUnavailable` в отчёт. Порт существует, чтобы
/// будущий провайдер не потребовал переписывать стадию.
abstract interface class ImageGenerator {
  /// Поддерживает ли провайдер генерацию изображений для [account].
  bool isAvailableFor(ProviderAccount account);

  /// Генерирует иллюстрацию; `null` — не получилось.
  Future<GeneratedCardImage?> generate(
    ImageGenerationRequest request, {
    required ProviderAccount account,
  });
}

/// Проверка соответствия полученной картинки карточке.
abstract interface class ImageVerifier {
  /// Проверяет [image] для [card].
  ImageVerification verify(GeneratedCard card, GeneratedCardImage image);
}

/// Локальное хранилище разрешённых картинок (до импорта в колоду).
abstract interface class ImageStageStore {
  /// Записывает байты картинки и возвращает **относительный путь** файла.
  ///
  /// Путь — не URL: URL ротируется, локальный файл — нет. Байты в карточке не
  /// сериализуются (черновик хранит путь).
  Future<String> save({
    required String runId,
    required GeneratedCardImage image,
  });
}
