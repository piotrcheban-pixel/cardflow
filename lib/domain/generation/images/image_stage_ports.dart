/// Порты стадии изображений P8.1.
///
/// Домен не знает ни HTTP, ни файловой системы: реализации приходят из
/// `lib/api/` (классификатор, проверка, поиск) и `lib/data/` (хранилище).
library;

import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/provider_account.dart';

/// Классификатор стратегии иллюстрации (`concrete | abstract | none`).
abstract interface class ImageStrategyClassifier {
  /// Возвращает решение на **каждую** карточку в порядке [cards].
  ///
  /// Несоблюдение длины — ошибка стадии: карточка не может потеряться молча.
  Future<List<ImageStrategyDecision>> classify(
    List<ImageClassifyCard> cards, {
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
