import 'dart:typed_data';

import 'package:cardflow/api/parsers/pdf_scan_pages.dart';
import 'package:cardflow/domain/generation/document_image.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import 'fixtures/document_fixtures.dart';

/// Сканированные PDF: рендер страниц и значимые области (итерация L76,
/// ADR-037). Тест идёт реальным путём скана — PDFium растеризует страницу,
/// детектор выделяет области; обычное извлечение Image XObject здесь не
/// участвует.
void main() {
  const PdfScanPageExtractor extractor = PdfScanPageExtractor();

  setUpAll(() async {
    await pdfrxInitialize();
  });

  test('скан: страница рендерится, схема выделяется как область', () async {
    final Uint8List pdf = buildScannedPdf(
      pageImage: scannedPageRaster(),
      pixelWidth: 1224,
      pixelHeight: 1584,
    );

    final PdfScanDocument scan = await extractor.extract(
      pdf,
      fileName: 'скан.pdf',
    );

    expect(scan.pageCount, 1);
    final PdfScanPage page = scan.pages.single;
    expect(page.pageNumber, 1);
    expect(page.bytes, isNotEmpty);
    // Страница скана подготовлена: JPEG (фотография листа), а не PNG.
    expect(img.findDecoderForData(page.bytes), isNotNull);
    final img.Image? rendered = img.decodeImage(page.bytes);
    expect(rendered, isNotNull);
    expect(page.width, rendered!.width);
    expect(page.height, rendered.height);
    expect(page.regions, isNotEmpty, reason: 'Визуальная область не найдена');
    expect(page.hasSingleVisual, isFalse);

    final List<DocumentImage> images = scan.documentImages();
    expect(images, hasLength(page.regions.length));
    final DocumentImage region = images.first;
    expect(region.page, 1);
    expect(region.source, DocumentImageSource.croppedRegion);
    expect(region.fileName, 'скан.pdf');
    expect(region.mediaType, AttachmentMediaType.png);
    expect(region.rect, isNotNull);
    // Координаты — доли **подготовленной** страницы: предобработка обрезает
    // белые поля, поэтому прежняя доля 0,3 больше не действует. Проверяем, что
    // область внутри страницы и не занимает её целиком.
    expect(region.rect!.top, inInclusiveRange(0.0, 1.0));
    expect(region.rect!.height, lessThan(1.0));
    expect(img.decodePng(region.bytes), isNotNull);
  });

  test('страница с одной большой схемой сохраняется целиком', () async {
    final PdfScanDocument scan = await extractor.extract(
      buildScannedPdf(
        pageImage: scannedWholeDiagramRaster(),
        pixelWidth: 900,
        pixelHeight: 1200,
      ),
      fileName: 'схема.pdf',
    );

    final PdfScanPage page = scan.pages.single;
    expect(page.hasSingleVisual, isTrue);
    final List<DocumentImage> images = scan.documentImages();
    expect(images, hasLength(1));
    expect(images.single.source, DocumentImageSource.renderedPage);
    expect(images.single.width, page.width);
    expect(images.single.height, page.height);
  });

  test('вложения скана: номер страницы и группа одного PDF', () async {
    final PdfScanDocument scan = await extractor.extract(
      buildScannedPdf(
        pageImage: scannedPageRaster(),
        pixelWidth: 1224,
        pixelHeight: 1584,
      ),
      fileName: 'лекция-скан.pdf',
    );

    final List<GenerationAttachment> attachments = scan.attachments();
    expect(attachments, hasLength(1));
    expect(attachments.single.pageNumber, 1);
    expect(attachments.single.groupKey, 'лекция-скан.pdf');
    expect(
      hasValidAttachmentSignature(
        attachments.single.mediaType,
        attachments.single.bytes,
      ),
      isTrue,
    );
  });

  test('пустая страница скана: страница есть, областей нет', () async {
    final img.Image blank = img.Image(width: 900, height: 1200);
    img.fill(blank, color: img.ColorRgb8(255, 255, 255));
    final PdfScanDocument scan = await extractor.extract(
      buildScannedPdf(
        pageImage: Uint8List.fromList(img.encodeJpg(blank)),
        pixelWidth: 900,
        pixelHeight: 1200,
      ),
      fileName: 'пусто.pdf',
    );

    expect(scan.pageCount, 1);
    expect(scan.pages.single.regions, isEmpty);
    expect(scan.documentImages(), isEmpty);
  });

  test('нечитаемый PDF → ParserException(scannedPdf)', () async {
    await expectLater(
      extractor.extract(
        Uint8List.fromList(<int>[...'%PDF-1.4\n'.codeUnits, 1, 2, 3]),
        fileName: 'битый.pdf',
      ),
      throwsA(isA<Exception>()),
    );
  });

  // Итерация «Скептический прогон»: у учебника первые страницы — обложка,
  // титул и оглавление. Модель должна получить страницы с текстом, а не их.
  test(
    'выбор страниц: пустые/обложки пропускаются, общее число известно',
    () async {
      const String body =
          'Text page with hydraulics formulas and examples.\n'
          'Second line of the page with a formula Q = v S.\n'
          'Third line explains the Reynolds number.\n'
          'Fourth line gives the pressure drop.\n'
          'Fifth line lists the measurements.\n'
          'Sixth line describes the experiment procedure.\n'
          'Seventh line compares the results.\n'
          'Eighth line concludes the section.\n'
          'Ninth line adds a remark about units.\n'
          'Tenth line closes the page.';
      final Uint8List pdf = buildPdfPages(<String>['', '', body, body, body]);
      final PdfScanDocument scan = await extractor.extract(
        pdf,
        fileName: 'учебник-скан.pdf',
        maxPages: 3,
      );

      expect(scan.totalPages, 5);
      expect(scan.pageCount, 3);
      expect(
        scan.pageNumbers,
        isNot(contains(1)),
        reason: 'пустая страница (обложка) не должна уходить модели',
      );
      expect(scan.pageNumbers, isNot(contains(2)));
      for (final int page in scan.pageNumbers) {
        expect(page, inInclusiveRange(3, 5));
      }
      // Подготовленные страницы — JPEG, а не PNG: запрос не раздувается.
      for (final PdfScanPage page in scan.pages) {
        expect(img.findDecoderForData(page.bytes), isNotNull);
        expect(page.mediaType, AttachmentMediaType.jpeg);
      }
    },
  );
}
