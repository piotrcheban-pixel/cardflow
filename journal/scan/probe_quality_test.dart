// Проба: оценки страниц тестовой PDF-фикстуры (почему не выбираются).
//
// Запуск: fvm flutter test --no-pub journal/scan/probe_quality_test.dart
library;

import 'dart:io';

import 'package:cardflow/api/parsers/pdf_scan_renderer.dart';
import 'package:cardflow/api/parsers/scan_page_preprocess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../test/unit/api/parsers/fixtures/document_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('качество страниц фикстуры', () async {
    await pdfrxInitialize();
    final String text =
        'Text page with hydraulics formulas and examples.\nSecond line.';
    final bytes = buildPdfPages(<String>['', '', text, text, text]);
    final List<PdfScanPageRender> analysisPages = await const PdfScanRenderer(
      maxWidth: 640,
      maxPages: 5,
    ).renderPages(bytes, fileName: 't.pdf', maxPages: 5);
    for (final PdfScanPageRender page in analysisPages) {
      stdout.writeln(
        'ANALYSIS|${page.pageNumber} ${page.width}x${page.height} ${analyzeScanPage(page.bytes)}',
      );
    }
    final List<PdfScanPageRender> pages =
        await const PdfScanRenderer(
          maxPages: 5,
          maxCandidates: 5,
        ).renderBestPages(bytes, fileName: 't.pdf', maxPages: 5).then((
          PdfScanBestPages best,
        ) {
          stdout.writeln(
            'best: total=${best.totalPages} pages=${best.pages.map((p) => p.pageNumber).toList()} candidates=${best.candidatePages}',
          );
          return best.pages;
        });
    stdout.writeln('выбрано: ${pages.map((p) => p.pageNumber).toList()}');
    for (final PdfScanPageRender page in pages) {
      stdout.writeln(
        'PAGE|${page.pageNumber} ${page.width}x${page.height} '
        '${(page.bytes.length / 1024).round()}КБ '
        '${analyzeScanPage(page.bytes)}',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}
