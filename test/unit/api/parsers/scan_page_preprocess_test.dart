import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:cardflow/api/parsers/scan_page_preprocess.dart';

/// Итерация «Скептический прогон»: подготовка страниц «кривого скана»
/// (перекос, поля, контраст, боком отсканированная страница) и отбор пригодных
/// страниц. Проверки идут на синтетических страницах: строки «текста» —
/// тёмные полосы, как у настоящего листа.
void main() {
  /// Страница с 24 строками «текста»; [angle] — поворот в градусах.
  Uint8List pageWithLines({int angle = 0, int lines = 24}) {
    final img.Image page = img.Image(width: 700, height: 900);
    img.fill(page, color: img.ColorRgb8(255, 255, 255));
    for (var line = 0; line < lines; line++) {
      img.fillRect(
        page,
        x1: 70,
        y1: 70 + line * 32,
        x2: 630,
        y2: 70 + line * 32 + 10,
        color: img.ColorRgb8(20, 20, 20),
      );
    }
    final img.Image result = angle == 0
        ? page
        : img.copyRotate(page, angle: angle.toDouble());
    return Uint8List.fromList(img.encodePng(result));
  }

  Uint8List blankPage() {
    final img.Image page = img.Image(width: 700, height: 900);
    img.fill(page, color: img.ColorRgb8(255, 255, 255));
    return Uint8List.fromList(img.encodePng(page));
  }

  group('ScanPagePreprocessor', () {
    test('выпрямляет страницу, наклонённую на 4°', () {
      const ScanPagePreprocessor preprocessor = ScanPagePreprocessor();
      final ScanPagePrepared? prepared = preprocessor.prepare(
        pageWithLines(angle: 4),
      );
      expect(prepared, isNotNull);
      expect(
        prepared!.skewDegrees,
        closeTo(-4, 1.5),
        reason: 'угол нужен противоположного знака, чтобы выпрямить лист',
      );
    });

    test('результат — JPEG (страница скана — фотография листа)', () {
      const ScanPagePreprocessor preprocessor = ScanPagePreprocessor();
      final ScanPagePrepared? prepared = preprocessor.prepare(pageWithLines());
      expect(prepared, isNotNull);
      expect(prepared!.mediaType, 'image/jpeg');
      expect(prepared.bytes[0], 0xFF);
      expect(prepared.bytes[1], 0xD8);
      expect(img.findDecoderForData(prepared.bytes), isNotNull);
    });

    test('обрезает белые поля страницы', () {
      final img.Image wide = img.Image(width: 1000, height: 1400);
      img.fill(wide, color: img.ColorRgb8(255, 255, 255));
      img.fillRect(
        wide,
        x1: 300,
        y1: 400,
        x2: 700,
        y2: 1000,
        color: img.ColorRgb8(0, 0, 0),
      );
      const ScanPagePreprocessor preprocessor = ScanPagePreprocessor();
      final ScanPagePrepared? prepared = preprocessor.prepare(
        Uint8List.fromList(img.encodePng(wide)),
      );
      expect(prepared, isNotNull);
      expect(prepared!.width, lessThan(700));
      expect(prepared.height, lessThan(1000));
    });

    test('боком отсканированная страница поворачивается вертикально', () {
      // Наклоняем «книжный» лист на 90°: ширина становится больше высоты.
      final img.Image landscape = img.Image(width: 900, height: 700);
      img.fill(landscape, color: img.ColorRgb8(255, 255, 255));
      for (var line = 0; line < 24; line++) {
        img.fillRect(
          landscape,
          x1: 70,
          y1: 70 + line * 25,
          x2: 830,
          y2: 70 + line * 25 + 8,
          color: img.ColorRgb8(20, 20, 20),
        );
      }
      const ScanPagePreprocessor preprocessor = ScanPagePreprocessor();
      final ScanPagePrepared? prepared = preprocessor.prepare(
        Uint8List.fromList(img.encodePng(landscape)),
      );
      expect(prepared, isNotNull);
      expect(prepared!.rotated, isTrue);
      expect(
        prepared.height,
        greaterThan(prepared.width),
        reason: 'после поворота лист должен быть вертикальным',
      );
    });
  });

  group('analyzeScanPage', () {
    test('страница с текстом пригодна, пустая — нет', () {
      final ScanPageQuality? text = analyzeScanPage(pageWithLines());
      expect(text, isNotNull);
      expect(text!.isInformative, isTrue, reason: text.toString());

      final ScanPageQuality? blank = analyzeScanPage(blankPage());
      expect(blank, isNotNull);
      expect(blank!.isInformative, isFalse);
      expect(blank.score, 0);
    });

    test('битые байты — null, а не исключение', () {
      expect(analyzeScanPage(Uint8List.fromList(<int>[1, 2, 3, 4])), isNull);
    });
  });
}
