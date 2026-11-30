// Проба: путь скана на реальном скане (физика) и на «кривом» варианте.
//
// Печатает: всего страниц, выбранные страницы, размеры, перекос, «чернильность»
// и время. Нужна, чтобы увидеть, какие страницы уходят модели и что делает
// предобработка.
//
// Запуск: fvm flutter test --no-pub journal/scan/probe_scan_test.dart
library;

import 'dart:io';

import 'package:cardflow/api/parsers/pdf_scan_pages.dart';
import 'package:cardflow/api/parsers/scan_page_preprocess.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('реальный скан: выбор страниц и подготовка', () async {
    final File? file = _find('Scan2024');
    if (file == null) {
      stdout.writeln('скан не найден');
      return;
    }
    stdout.writeln(
      'Файл: ${file.uri.pathSegments.last} '
      '(${(file.lengthSync() / (1024 * 1024)).toStringAsFixed(1)} МБ)',
    );
    final Stopwatch watch = Stopwatch()..start();
    final PdfScanDocument scan = await const PdfScanPageExtractor().extract(
      await file.readAsBytes(),
      fileName: file.uri.pathSegments.last,
    );
    watch.stop();
    stdout.writeln(
      'SCAN|всего=${scan.totalPages} выбрано=${scan.pageNumbers} '
      'время=${watch.elapsedMilliseconds} мс',
    );
    for (final PdfScanPage page in scan.pages) {
      final ScanPageQuality? quality = analyzeScanPage(page.bytes);
      stdout.writeln(
        'PAGE|стр. ${page.pageNumber} | ${page.width}x${page.height} | '
        '${(page.bytes.length / 1024).round()} КБ | '
        'областей=${page.regions.length} | $quality',
      );
    }
    for (final PdfScanPage page in scan.pages) {
      File('journal/scan/prepared-page-${page.pageNumber}.jpg')
          .writeAsBytesSync(page.bytes);
    }
    final List<GenerationAttachment> attachments = scan.attachments();
    final int totalBytes = attachments.fold(
      0,
      (int sum, GenerationAttachment a) => sum + a.bytes.length,
    );
    stdout.writeln(
      'Вложения: ${attachments.length} шт., '
      '${(totalBytes / (1024 * 1024)).toStringAsFixed(2)} МБ',
    );
  }, timeout: const Timeout(Duration(minutes: 10)));
}

File? _find(String needle) {
  final Directory dir = Directory('C:/Users/piotr/OneDrive/Desktop/МГСУ');
  if (!dir.existsSync()) return null;
  for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
    if (entity is! File) continue;
    if (entity.uri.pathSegments.last.contains(needle)) return entity;
  }
  return null;
}
