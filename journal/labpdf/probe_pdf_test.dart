// Проба: что реально видит система в методичке по электротехнике.
//
// Разбирает настоящий PDF production-парсером `PdfParser` и печатает:
//   * количество страниц/разделов;
//   * первые строки каждого раздела (чтобы увидеть, есть ли заголовки);
//   * результат строгого ограничения пожеланий («только работа №5»).
//
// Запуск (PDF читается через PDFium, поэтому нужен flutter test):
//   fvm flutter test --no-pub journal/labpdf/probe_pdf_test.dart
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

  test('PDF: структура и ограничение «только работа №5»', () async {
    final File file = _findPdf();
    if (!file.existsSync()) {
      stdout.writeln('PDF не найден — проба пропущена');
      return;
    }
    const String wishes =
        'Сделай 20 карточек только по лабораторной работе № 5';
    stdout.writeln('Файл: ${file.path}');
    final ParsedDocument document = await const PdfParser(maxImages: 0).parse(
      await file.readAsBytes(),
      fileName: file.uri.pathSegments.last,
    );
    stdout.writeln(
      'Страниц: ${document.metadata.pageCount}, разделов: '
      '${document.sections.length}, символов: ${document.text.length}',
    );
    for (var i = 0; i < document.sections.length; i++) {
      final ParsedSection section = document.sections[i];
      final String body = document.text.substring(section.start, section.end);
      final List<String> lines = body
          .split('\n')
          .map((String line) => line.trim())
          .where((String line) => line.isNotEmpty)
          .take(2)
          .toList();
      final int? marker = WishesScope.workMarker(body);
      final String head = lines.join(' / ');
      stdout.writeln(
        '[$i] title=${section.title ?? '—'} маркер=${marker ?? '—'} '
        '| ${head.length > 120 ? head.substring(0, 120) : head}',
      );
    }
    final ProviderPreset preset = providerPresetById('deepseek')!;
    final GenerationRunRequest request = GenerationRunRequest(
      documents: <ParsedDocument>[document],
      account: ProviderAccount.fromPreset(preset, id: preset.id),
      deckName: 'Проба',
      wishes: wishes,
      requestedCards: 20,
    );
    final ScopedDocuments scoped = scopeDocumentsForRun(request);
    stdout.writeln('Пожелания: «$wishes»');
    stdout.writeln('Ограничение: ${scoped.scope}');
    stdout.writeln(
      'Разделов оставлено: ${scoped.sectionsKept} из ${scoped.sectionsTotal} '
      '(применено: ${scoped.applied}, найдено: ${scoped.matched})',
    );
    if (scoped.applied) {
      final ParsedDocument kept = scoped.documents.first;
      for (var i = 0; i < kept.sections.length; i++) {
        final ParsedSection section = kept.sections[i];
        final String body = kept.text.substring(section.start, section.end);
        final String head = body
            .split('\n')
            .map((String line) => line.trim())
            .firstWhere((String line) => line.isNotEmpty, orElse: () => '');
        stdout.writeln(
          '  keep[$i] стр. ${section.page ?? '—'} | '
          '${(section.title ?? '—').length > 60 ? (section.title ?? '').substring(0, 60) : section.title ?? '—'}',
        );
        if (i > 30) {
          stdout.writeln('  …');
          break;
        }
        if (head.isEmpty) continue;
      }
    }
    // Сценарий «диапазон страниц» (Тест №3): тот же документ, другое пожелание.
    for (final String other in <String>[
      'только страницы 45–50',
      'только раздел 2',
      'только про асинхронный двигатель',
    ]) {
      final ScopedDocuments probe = scopeDocumentsForRun(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: ProviderAccount.fromPreset(preset, id: preset.id),
          deckName: 'Проба',
          wishes: other,
          requestedCards: 10,
        ),
      );
      final List<int?> pages = <int?>[
        for (final ParsedSection section in probe.documents.first.sections)
          section.page,
      ];
      stdout.writeln(
        '«$other» → ${probe.scope} | разделов ${probe.sectionsKept} из '
        '${probe.sectionsTotal}, применено=${probe.applied}, '
        'страницы=${pages.join(',')}',
      );
    }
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
