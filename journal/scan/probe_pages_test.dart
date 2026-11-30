// Проба: как выглядит текст страниц чужого учебника (проверка заголовков).
//
// Запуск: fvm flutter test --no-pub journal/scan/probe_pages_test.dart
library;

import 'dart:io';

import 'package:cardflow/api/parsers/pdf_parser.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('страницы английского учебника', () async {
    final File? file = _find('Грамматика_англ');
    if (file == null) return;
    final ParsedDocument document = await const PdfParser(maxImages: 0)
        .parse(await file.readAsBytes(), fileName: file.uri.pathSegments.last);
    final List<int> wanted = <int>[5, 30, 60, 100, 150, 200, 250, 290];
    for (final int page in wanted) {
      final ParsedSection? section = document.sections
          .where((ParsedSection s) => s.page == page)
          .firstOrNull;
      if (section == null) continue;
      final String body = document.text.substring(section.start, section.end);
      final List<String> lines = body
          .split('\n')
          .map((String line) => line.trim())
          .where((String line) => line.isNotEmpty)
          .take(6)
          .toList();
      stdout.writeln(
        'PAGE|' +
            page.toString() +
            '|TITLE|' +
            (section.title ?? '-') +
            '|BODY|' +
            lines.join(' / '),
      );
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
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
