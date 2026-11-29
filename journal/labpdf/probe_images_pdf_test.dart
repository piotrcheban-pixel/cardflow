// Проба: сколько изображений реально в методичке и на каких страницах.
//
// Нужна, чтобы понять, теряются ли рисунки работы №5 из-за глобального лимита
// `PdfParser.maxImages` (первые N изображений документа), ведь работа №5 — в
// конце журнала.
//
// Запуск: fvm flutter test --no-pub journal/labpdf/probe_images_pdf_test.dart
library;

import 'dart:io';

import 'package:cardflow/api/parsers/pdf_parser.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('PDF: изображения, страницы и суммарный размер', () async {
    final File file = _findPdf();
    if (!file.existsSync()) return;
    final ParsedDocument document = await const PdfParser(
      maxImages: 500,
      maxScanPages: 0,
    ).parse(await file.readAsBytes(), fileName: file.uri.pathSegments.last);
    var total = 0;
    final Map<int, int> byPage = <int, int>{};
    for (final image in document.images) {
      total += image.bytes.length;
      final int page = image.page ?? 0;
      byPage[page] = (byPage[page] ?? 0) + 1;
    }
    stdout.writeln(
      'Изображений: ${document.images.length}, суммарно '
      '${(total / (1024 * 1024)).toStringAsFixed(1)} МБ',
    );
    final List<int> pages = byPage.keys.toList()..sort();
    stdout.writeln('Страницы с изображениями: ${pages.join(', ')}');
    for (final int page in pages) {
      stdout.writeln('  стр. $page → ${byPage[page]} шт.');
    }
    final int last24 = document.images
        .take(24)
        .fold(0, (int sum, image) => sum + image.bytes.length);
    stdout.writeln(
      'Первые 24 изображения (текущий лимит): '
      '${(last24 / (1024 * 1024)).toStringAsFixed(1)} МБ',
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}

File _findPdf() {
  const String dir =
      'C:/Users/piotr/OneDrive/Desktop/МГСУ/2 курс, 1 семестр/Эл тех';
  final Directory directory = Directory(dir);
  if (!directory.existsSync()) return File('missing.pdf');
  for (final FileSystemEntity entity in directory.listSync()) {
    if (entity is! File) continue;
    final String name = entity.uri.pathSegments.last;
    if (name.toLowerCase().endsWith('.pdf') && name.startsWith('3_')) {
      return entity;
    }
  }
  return File('missing.pdf');
}
