/// Подготовка страниц скана к чтению моделью (итерация «Скептический прогон»).
///
/// Зачем отдельный шаг. Скан учебника редко бывает ровным: страницы повёрнуты
/// на несколько градусов, обрезаны по краю стола, с серым фоном и пятнами.
/// Vision-модель читает такой лист хуже, а карточки получаются по мусору.
/// Поэтому перед отправкой страница:
///
/// 1. выпрямляется (оценка перекоса по профилю строк);
/// 2. обрезается по содержимому (белые поля не несут информации, но занимают
///    пиксели и токены);
/// 3. нормализуется по контрасту (сглаживает серый фон и выцветший текст);
/// 4. перекодируется в PNG разумной ширины.
///
/// Модуль чистый (без Flutter и сети), работает в изоляте разбора файла:
/// `package:image` уже зависимость парсеров (PDF-сканы, L76).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as image;

/// Результат подготовки страницы.
class ScanPagePrepared {
  /// Создаёт результат.
  const ScanPagePrepared({
    required this.bytes,
    required this.mediaType,
    required this.width,
    required this.height,
    required this.skewDegrees,
    required this.inkRatio,
    this.rotated = false,
  });

  /// Готовые байты изображения.
  final Uint8List bytes;

  /// MIME-тип результата: страницы скана — JPEG (фотография листа).
  final String mediaType;

  /// Ширина в пикселях.
  final int width;

  /// Высота в пикселях.
  final int height;

  /// Определённый угол перекоса (положительный — против часовой стрелки).
  final double skewDegrees;

  /// Доля тёмных пикселей до обрезки (оценка «на странице есть текст»).
  final double inkRatio;

  /// true — страницу пришлось повернуть на 90° (боком отсканирована).
  final bool rotated;
}

/// Параметры подготовки.
class ScanPreprocessorConfig {
  /// Создаёт параметры.
  const ScanPreprocessorConfig({
    this.maxSkewDegrees = 6,
    this.skewStepDegrees = 1,
    this.maxWidth = 1600,
    this.analysisWidth = 420,
    this.cropMarginRatio = 0.02,
    this.contrastPercentile = 0.02,
    this.jpegQuality = 88,
  });

  /// Максимальный угол перекоса, который исправляем (градусы).
  final int maxSkewDegrees;

  /// Шаг поиска угла (градусы).
  final int skewStepDegrees;

  /// Максимальная ширина результата.
  final int maxWidth;

  /// Ширина уменьшенной копии для анализа.
  final int analysisWidth;

  /// Отступ при обрезке (доля стороны).
  final double cropMarginRatio;

  /// Доля самых тёмных/светлых пикселей для уровней контраста.
  final double contrastPercentile;

  /// Качество JPEG для страниц скана (88 — текст остаётся читаемым, файл
  /// в разы меньше PNG).
  final int jpegQuality;
}

/// Оценка страницы скана: есть ли на ней читаемый текст.
class ScanPageQuality {
  /// Создаёт оценку.
  const ScanPageQuality({required this.inkRatio, required this.rowStructure});

  /// Доля тёмных пикселей.
  final double inkRatio;

  /// Резкость чередования строк (коэффициент вариации профиля строк).
  final double rowStructure;

  /// Минимальная «чернильность» страницы: ниже — пустой лист/обложка.
  /// 0,4 % — это примерно две строки мелкого текста: страница с одной цифрой
  /// (номер страницы) порог не проходит, разреженная страница с текстом — да.
  static const double minInk = 0.004;

  /// Максимальная «чернильность»: выше — фотография или залитая страница.
  static const double maxInk = 0.55;

  /// Минимальная структура строк: ниже — картинка без текстовых строк.
  static const double minRowStructure = 0.32;

  /// true — страница пригодна для чтения моделью (есть строки текста).
  bool get isInformative =>
      inkRatio >= minInk &&
      inkRatio <= maxInk &&
      rowStructure >= minRowStructure;

  /// Оценка «насколько страница полезна»: больше строк — лучше.
  double get score => isInformative ? rowStructure : 0;

  @override
  String toString() =>
      'ScanPageQuality(ink ${inkRatio.toStringAsFixed(3)}, '
      'rows ${rowStructure.toStringAsFixed(2)})';
}

/// Оценивает PNG-страницу скана (декодирует и считает статистику).
///
/// `null` — PNG не декодируется (страница не годится для отправки).
ScanPageQuality? analyzeScanPage(
  Uint8List pngBytes, {
  ScanPreprocessorConfig config = const ScanPreprocessorConfig(),
}) {
  final image.Image? decoded = image.decodeImage(pngBytes);
  if (decoded == null) return null;
  final image.Image small = decoded.width <= config.analysisWidth
      ? decoded
      : image.copyResize(
          decoded,
          width: config.analysisWidth,
          height: math.max(
            1,
            (decoded.height * config.analysisWidth / decoded.width).round(),
          ),
          interpolation: image.Interpolation.average,
        );
  final image.Image gray = image.grayscale(small);
  var dark = 0;
  final List<int> rows = List<int>.filled(gray.height, 0);
  for (final image.Pixel pixel in gray) {
    if (pixel.luminance < 140) {
      dark++;
      rows[pixel.y]++;
    }
  }
  final int total = gray.width * gray.height;
  final double ink = total == 0 ? 0 : dark / total;
  double structure = 0;
  if (rows.isNotEmpty) {
    final double mean = rows.reduce((int a, int b) => a + b) / rows.length;
    if (mean > 0) {
      var sum = 0.0;
      for (final int value in rows) {
        final double diff = value - mean;
        sum += diff * diff;
      }
      structure = math.sqrt(sum / rows.length) / mean;
    }
  }
  return ScanPageQuality(inkRatio: ink, rowStructure: structure);
}

/// Подготовка страниц скана: перекос, поля, контраст.
class ScanPagePreprocessor {
  /// Создаёт подготовку.
  const ScanPagePreprocessor({this.config = const ScanPreprocessorConfig()});

  /// Параметры.
  final ScanPreprocessorConfig config;

  /// Поворот страницы с белым фоном.
  ///
  /// `copyRotate` заливает появившиеся углы чёрным (или фоном изображения), и
  /// обрезка «по содержимому» принимала их за текст. Белый фон — то, что
  /// ждёт vision-модель на месте полей.
  image.Image _rotatePage(image.Image source, double angle) {
    final image.Image whiteBackground = source.clone();
    whiteBackground.backgroundColor = image.ColorRgb8(255, 255, 255);
    return image.copyRotate(whiteBackground, angle: angle);
  }

  /// Готовит страницу PNG к отправке модели; `null` — не удалось декодировать.
  ScanPagePrepared? prepare(Uint8List pngBytes) {
    final image.Image? decoded = image.decodeImage(pngBytes);
    if (decoded == null) return null;
    final double inkRatio = inkRatioOf(decoded);
    // Боком отсканированная страница: у книжного листа ширина меньше высоты.
    image.Image page = decoded;
    var rotated = false;
    if (page.width > page.height * 1.15) {
      final image.Image clockwise = _rotatePage(page, 90);
      final image.Image counterClockwise = _rotatePage(page, -90);
      final bool clockwiseBetter =
          _rowProfileVariance(clockwise) >=
          _rowProfileVariance(counterClockwise);
      page = clockwiseBetter ? clockwise : counterClockwise;
      rotated = true;
    }
    final double skew = estimateSkewDegrees(page);
    if (skew.abs() >= config.skewStepDegrees / 2) {
      page = _rotatePage(page, skew);
    }
    page = _autoContrast(page);
    page = _cropToContent(page);
    page = _limitWidth(page);
    // Скан — фотография листа: JPEG в 5–10 раз меньше PNG при той же
    // читаемости и не раздувает тело запроса до лимита.
    final Uint8List bytes = Uint8List.fromList(
      image.encodeJpg(page, quality: config.jpegQuality),
    );
    return ScanPagePrepared(
      bytes: bytes,
      mediaType: 'image/jpeg',
      width: page.width,
      height: page.height,
      skewDegrees: skew,
      inkRatio: inkRatio,
      rotated: rotated,
    );
  }

  /// Доля «чернильных» пикселей (темнее половины динамического диапазона).
  double inkRatioOf(image.Image source) {
    final image.Image small = _analysisCopy(source);
    final image.Image gray = image.grayscale(small);
    var dark = 0;
    for (final image.Pixel pixel in gray) {
      if (pixel.luminance < 140) dark++;
    }
    final int total = gray.width * gray.height;
    if (total == 0) return 0;
    return dark / total;
  }

  /// Оценка перекоса по профилю строк: у ровного текста строки «чернил»
  /// чередуются резко, у наклонённого — размываются.
  ///
  /// Возвращает угол, на который нужно повернуть страницу, чтобы выпрямить.
  /// Угол не применяется, если выигрыш по структуре строк меньше 10 %: у
  /// страницы-иллюстрации «лучший» угол случаен, и поворот только испортил бы
  /// картинку.
  double estimateSkewDegrees(image.Image source) {
    final image.Image small = _analysisCopy(source);
    final double baseScore = _rowProfileVariance(small);
    double bestAngle = 0;
    double bestScore = double.negativeInfinity;
    for (
      var angle = -config.maxSkewDegrees;
      angle <= config.maxSkewDegrees;
      angle += config.skewStepDegrees
    ) {
      final image.Image rotated = angle == 0
          ? small
          : image.copyRotate(small, angle: angle.toDouble());
      final double score = _rowProfileVariance(rotated);
      if (score > bestScore) {
        bestScore = score;
        bestAngle = angle.toDouble();
      }
    }
    if (bestAngle == 0) return 0;
    if (bestScore < baseScore * 1.10) return 0;
    // Угол, при котором строки максимально ровные, — это и есть угол
    // выпрямления: его и возвращаем, `prepare` поворачивает страницу на него.
    return bestAngle;
  }

  /// Дисперсия профиля строк: чем резче строки, тем «текстовее» страница.
  double _rowProfileVariance(image.Image source) {
    final image.Image gray = image.grayscale(source);
    final List<int> rows = List<int>.filled(gray.height, 0);
    for (final image.Pixel pixel in gray) {
      if (pixel.luminance < 140) rows[pixel.y]++;
    }
    if (rows.isEmpty) return 0;
    final double mean = rows.reduce((int a, int b) => a + b) / rows.length;
    var sum = 0.0;
    for (final int value in rows) {
      final double diff = value - mean;
      sum += diff * diff;
    }
    return sum / rows.length;
  }

  image.Image _analysisCopy(image.Image source) {
    if (source.width <= config.analysisWidth) return source;
    final int height = math.max(
      1,
      (source.height * config.analysisWidth / source.width).round(),
    );
    return image.copyResize(
      source,
      width: config.analysisWidth,
      height: height,
      interpolation: image.Interpolation.average,
    );
  }

  /// Нормализует уровни: тёмное → чёрное, светлое → белое.
  image.Image _autoContrast(image.Image source) {
    final image.Image gray = image.grayscale(_analysisCopy(source));
    final List<int> histogram = List<int>.filled(256, 0);
    for (final image.Pixel pixel in gray) {
      histogram[pixel.luminance.toInt().clamp(0, 255)]++;
    }
    final int total = gray.width * gray.height;
    final int lowCount = (total * config.contrastPercentile).round();
    final int highCount = total - lowCount;
    var accumulated = 0;
    var low = 0;
    var high = 255;
    for (var value = 0; value < 256; value++) {
      accumulated += histogram[value];
      if (accumulated >= lowCount) {
        low = value;
        break;
      }
    }
    accumulated = 0;
    for (var value = 0; value < 256; value++) {
      accumulated += histogram[value];
      if (accumulated >= highCount) {
        high = value;
        break;
      }
    }
    if (high <= low + 8) return source;
    final image.Image result = source.clone();
    final double scale = 255 / (high - low);
    for (final image.Pixel pixel in result) {
      for (var channel = 0; channel < result.numChannels; channel++) {
        final num value = pixel[channel];
        final double normalized = ((value - low) * scale).clamp(0, 255);
        pixel[channel] = normalized;
      }
    }
    return result;
  }

  /// Обрезает почти белые поля вокруг содержимого.
  image.Image _cropToContent(image.Image source) {
    final image.Image gray = image.grayscale(source);
    var left = source.width;
    var right = -1;
    var top = source.height;
    var bottom = -1;
    for (var y = 0; y < gray.height; y++) {
      for (var x = 0; x < gray.width; x++) {
        if (gray.getPixel(x, y).luminance >= 200) continue;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    if (right <= left || bottom <= top) return source;
    final int marginX = (source.width * config.cropMarginRatio).round();
    final int marginY = (source.height * config.cropMarginRatio).round();
    final int x = math.max(0, left - marginX);
    final int y = math.max(0, top - marginY);
    final int width = math.min(
      source.width - x,
      right - left + 1 + marginX * 2,
    );
    final int height = math.min(
      source.height - y,
      bottom - top + 1 + marginY * 2,
    );
    if (width <= 0 || height <= 0) return source;
    // Страница и так почти целиком — обрезка не нужна.
    if (width > source.width * 0.98 && height > source.height * 0.98) {
      return source;
    }
    return image.copyCrop(source, x: x, y: y, width: width, height: height);
  }

  image.Image _limitWidth(image.Image source) {
    if (source.width <= config.maxWidth) return source;
    final int height = math.max(
      1,
      (source.height * config.maxWidth / source.width).round(),
    );
    return image.copyResize(
      source,
      width: config.maxWidth,
      height: height,
      interpolation: image.Interpolation.average,
    );
  }
}
