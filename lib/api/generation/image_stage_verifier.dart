/// Production-проверка картинки стадии изображений (P8).
///
/// Поиск (`ImageSearchService`) уже отсеивает кандидатов по релевантности
/// (запрос ↔ заголовок/описание, `isImageRelevant`); здесь проверяется, что
/// байты — действительно поддерживаемое изображение и годятся для карточки.
library;

import 'package:cardflow/api/images/image_dimensions.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/image_bytes.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/images/image_stage_ports.dart';

/// Строгая проверка: сигнатура, MIME, размеры и пропорции.
class StrictImageVerifier implements ImageVerifier {
  /// Создаёт проверку.
  const StrictImageVerifier();

  @override
  ImageVerification verify(GeneratedCard card, GeneratedCardImage image) {
    if (image.bytes.isEmpty) {
      return const ImageVerification.rejected(
        ImageVerificationReason.emptyBytes,
      );
    }
    if (!isSupportedImageBytes(image.bytes)) {
      return const ImageVerification.rejected(
        ImageVerificationReason.unsupportedFormat,
      );
    }
    if (!imageBytesMatchMediaType(image.bytes, image.mediaType)) {
      return const ImageVerification.rejected(
        ImageVerificationReason.mimeMismatch,
      );
    }
    final ImageDimensions? dimensions = ImageDimensions.read(image.bytes);
    if (dimensions == null || !dimensions.isUsable) {
      return const ImageVerification.rejected(
        ImageVerificationReason.dimensions,
      );
    }
    return const ImageVerification.accepted();
  }
}
