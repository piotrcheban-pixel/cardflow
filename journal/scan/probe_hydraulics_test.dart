// Проба: ограничение «только § 76» на OCR-учебнике по гидравлике.
//
// Печатает, какие разделы оставлены (заголовок + страница) и сколько их.
// Запуск: fvm flutter test --no-pub journal/scan/probe_hydraulics_test.dart
library;

import 'dart:io';

import 'package:cardflow/api/generation/generation_plan_entry.dart';
import 'package:cardflow/api/parsers/pdf_parser.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_preset.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/parsed_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('гидравлика: § 76 и соседи', () async {
    final File? file = _find('Гидравлика_и_аэродинамика');
    if (file == null) return;
    final ParsedDocument document = await const PdfParser(maxImages: 0).parse(
      await file.readAsBytes(),
      fileName: file.uri.pathSegments.last,
    );
    // Показываем заголовки вокруг § 76 в исходном документе.
    final List<ParsedSection> around = <ParsedSection>[
      for (final ParsedSection section in document.sections)
        if ((section.title ?? '').contains('76') ||
            (section.title ?? '').contains('§ 7'))
          section,
    ];
    stdout.writeln('Заголовки с §7x: ${around.length}');
    for (final ParsedSection section in around.take(12)) {
      stdout.writeln('  стр. ${section.page} | ${section.title}');
    }

    final ProviderPreset preset = providerPresetById('deepseek')!;
    final ScopedDocuments scoped = scopeDocumentsForRun(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: ProviderAccount.fromPreset(preset, id: preset.id),
        deckName: 'Гидравлика',
        wishes: 'Сделай 8 карточек только по § 76',
        requestedCards: 8,
      ),
    );
    stdout.writeln(
      'scope=${scoped.scope} | разделов ${scoped.sectionsKept} из '
      '${scoped.sectionsTotal}',
    );
    final ParsedDocument kept = scoped.documents.first;
    for (final ParsedSection section in kept.sections.take(20)) {
      stdout.writeln('  keep стр. ${section.page} | ${section.title}');
    }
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
