// Проба: что приложение видит в чужих документах (другой предмет, сканы).
//
// Файлы ищутся по подстроке имени — пути с кириллицей не хардкодятся.
//
// Запуск: fvm flutter test --no-pub journal/scan/probe_documents_test.dart
library;

import 'dart:io';

import 'package:cardflow/api/parsers/docx_parser.dart';
import 'package:cardflow/api/parsers/pdf_parser.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:cardflow/domain/text/parser_exception.dart';
import 'package:flutter_test/flutter_test.dart';

const List<String> roots = <String>[
  'C:/Users/piotr/OneDrive/Desktop/МГСУ',
  'C:/Users/piotr/Downloads/Telegram Desktop',
];

const List<String> candidates = <String>[
  'Гидравлика_и_аэродинамика',
  'МУ_Устройство_и_поверки',
  'Грамматика_англ',
  'Scan2024',
  'РТ Информатика',
  'учебник.pdf',
];

File? findFile(String needle) {
  for (final String root in roots) {
    final Directory dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final FileSystemEntity entity in dir.listSync(recursive: true)) {
      if (entity is! File) continue;
      final String name = entity.uri.pathSegments.last;
      if (name.contains(needle)) return entity;
    }
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('кандидаты: разбор и структура', () async {
    for (final String needle in candidates) {
      final File? file = findFile(needle);
      stdout.writeln('\n=== $needle');
      if (file == null) {
        stdout.writeln('  файл не найден');
        continue;
      }
      stdout.writeln(
        '  ${file.uri.pathSegments.last} '
        '(${(file.lengthSync() / (1024 * 1024)).toStringAsFixed(1)} МБ)',
      );
      final String name = file.uri.pathSegments.last.toLowerCase();
      final Stopwatch watch = Stopwatch()..start();
      try {
        final ParsedDocument document = name.endsWith('.docx')
            ? await const DocxParser().parse(
                await file.readAsBytes(),
                fileName: name,
              )
            : await const PdfParser(maxImages: 0).parse(
                await file.readAsBytes(),
                fileName: name,
              );
        watch.stop();
        final Map<String, int> titleCounts = <String, int>{};
        for (final ParsedSection section in document.sections) {
          final String title = (section.title ?? '').trim();
          if (title.isEmpty) continue;
          titleCounts[title] = (titleCounts[title] ?? 0) + 1;
        }
        final List<MapEntry<String, int>> top = titleCounts.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        stdout.writeln(
          '  страниц=${document.metadata.pageCount ?? '—'}, '
          'разделов=${document.sections.length}, '
          'символов=${document.text.length}, '
          'уникальных заголовков=${titleCounts.length}, '
          'разбор=${watch.elapsedMilliseconds} мс',
        );
        for (final MapEntry<String, int> entry in top.take(8)) {
          final String title = entry.key.length > 80
              ? entry.key.substring(0, 80)
              : entry.key;
          stdout.writeln('   ×${entry.value}  $title');
        }
        final List<String> head = document.text
            .split('\n')
            .map((String line) => line.trim())
            .where((String line) => line.isNotEmpty)
            .take(6)
            .toList();
        stdout.writeln('  начало: ${head.join(' / ')}');
      } on ParserException catch (error) {
        watch.stop();
        stdout.writeln(
          '  ОШИБКА ПАРСЕРА: ${error.code.name} '
          '(${watch.elapsedMilliseconds} мс) ${error.details ?? ''}',
        );
      } on Object catch (error) {
        stdout.writeln('  ОШИБКА: $error');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 15)));
}
