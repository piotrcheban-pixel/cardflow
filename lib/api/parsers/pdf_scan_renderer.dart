/// Рендер страниц PDF-скана в PNG для моделей с Vision (итерация 7.9, ADR-023).
///
/// Скан без текстового слоя нельзя отправить текстовой моделью; PDFium
/// (`pdfrx`) растеризует страницы, а `package:image` кодирует их в PNG.
/// Класс не зависит от Flutter и выполняется в изоляте (A8.3).
///
/// Итерация L76 (ADR-037): рендер возвращает номер страницы, чтобы изображения
/// скана не теряли связь с исходной страницей; общий помощник
/// [pdfScanPageToPng] используется и парсером (у него документ уже открыт).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as image;
import 'package:pdfrx/pdfrx.dart';

import 'package:cardflow/api/parsers/pdfium_bootstrap.dart';
import 'package:cardflow/api/parsers/scan_page_preprocess.dart';
import 'package:cardflow/domain/text/parser_exception.dart';

/// Отрендеренная страница PDF с номером (с 1).
class PdfScanPageRender {
  /// Создаёт рендер страницы.
  const PdfScanPageRender({
    required this.pageNumber,
    required this.bytes,
    required this.width,
    required this.height,
    this.mediaType = 'image/png',
  });

  /// Номер страницы (с 1).
  final int pageNumber;

  /// Байты страницы (PNG сразу после рендера, JPEG после подготовки).
  final Uint8List bytes;

  /// Ширина в пикселях.
  final int width;

  /// Высота в пикселях.
  final int height;

  /// MIME-тип байтов: подготовленная для модели страница — `image/jpeg`.
  final String mediaType;
}

/// Рендерит одну страницу PDFium в PNG (144 dpi, но не шире [maxWidth]).
///
/// Возвращает `null`, если страницу отрисовать не удалось (битая страница не
/// отменяет остальные — частичный успех, ADR-037).
Future<PdfScanPageRender?> pdfScanPageToPng(
  PdfPage page, {
  required int pageNumber,
  int maxWidth = 1600,
}) async {
  final double pageWidth = page.width;
  final double pageHeight = page.height;
  if (pageWidth <= 0 || pageHeight <= 0) return null;
  final double targetWidth = math.min(maxWidth.toDouble(), pageWidth * 2);
  final double targetHeight = targetWidth * (pageHeight / pageWidth);
  PdfImage? rendered;
  try {
    rendered = await page.render(
      fullWidth: targetWidth,
      fullHeight: targetHeight,
    );
    if (rendered == null) return null;
    final image.Image raster = rendered.createImageNF(
      pixelSizeThreshold: maxWidth,
    );
    final Uint8List png = Uint8List.fromList(image.encodePng(raster));
    return PdfScanPageRender(
      pageNumber: pageNumber,
      bytes: png,
      width: raster.width,
      height: raster.height,
    );
  } on Object {
    return null;
  } finally {
    rendered?.dispose();
  }
}

/// Рендерер страниц PDF-скана.
class PdfScanRenderer {
  /// Создаёт рендерер.
  ///
  /// [maxPages] — сколько страниц уходит модели; по умолчанию 3 (ADR-027):
  /// изображения-страницы дороги по токенам, а трёх страниц достаточно для
  /// первой колоды. [maxCandidates] — пул страниц-кандидатов для выбора
  /// пригодных (`renderBestPages`); [analysisWidth] — ширина уменьшенной копии
  /// для оценки и поиска перекоса; [maxWidth] — максимальная ширина PNG.
  const PdfScanRenderer({
    this.maxPages = 3,
    this.maxWidth = 1600,
    this.maxCandidates = 12,
    this.analysisWidth = 640,
    this.cacheDirectory,
  });

  /// Максимум страниц, отправляемых модели.
  final int maxPages;

  /// Максимальная ширина страницы в пикселях.
  final int maxWidth;

  /// Сколько страниц просматривается при выборе пригодных.
  final int maxCandidates;

  /// Ширина уменьшенной копии страницы для анализа.
  final int analysisWidth;

  /// Каталог кэша PDFium (TASK 04): без него на Android pdfrx падал на `HOME`.
  final String? cacheDirectory;

  /// Копия рендерера с явным каталогом кэша PDFium.
  PdfScanRenderer withCacheDirectory(String? value) => PdfScanRenderer(
    maxPages: maxPages,
    maxWidth: maxWidth,
    maxCandidates: maxCandidates,
    analysisWidth: analysisWidth,
    cacheDirectory: value,
  );

  /// Рендерит первые страницы [bytes] в PNG.
  ///
  /// Любая ошибка PDFium/PDF → `ParserException(scannedPdf)`: вызывающий экран
  /// показывает понятную строку ARB и не выпускает сырое исключение.
  Future<List<Uint8List>> render(
    Uint8List bytes, {
    String? fileName,
    int? maxPages,
  }) async {
    final List<PdfScanPageRender> pages = await renderPages(
      bytes,
      fileName: fileName,
      maxPages: maxPages,
    );
    return List<Uint8List>.unmodifiable(<Uint8List>[
      for (final PdfScanPageRender page in pages) page.bytes,
    ]);
  }

  /// Рендерит первые страницы [bytes] с номерами (без выбора и подготовки).
  Future<List<PdfScanPageRender>> renderPages(
    Uint8List bytes, {
    String? fileName,
    int? maxPages,
  }) async {
    if (bytes.isEmpty) {
      throw const ParserException(
        ParserErrorCode.scannedPdf,
        details: 'Пустой PDF-файл',
      );
    }
    try {
      await ensurePdfiumInitialized(cacheDirectory: cacheDirectory);
    } on Object catch (error) {
      throw ParserException(
        ParserErrorCode.scannedPdf,
        details: 'Не удалось инициализировать PDFium: $error',
      );
    }
    PdfDocument document;
    try {
      document = await PdfDocument.openData(
        bytes,
        sourceName: fileName ?? 'scan.pdf',
        passwordProvider: () => null,
      );
    } on Object catch (error) {
      throw ParserException(
        ParserErrorCode.scannedPdf,
        details: 'Не удалось открыть PDF для рендера: $error',
      );
    }
    final int limit = math.max(1, maxPages ?? this.maxPages);
    try {
      if (document.pages.isEmpty) {
        throw const ParserException(
          ParserErrorCode.scannedPdf,
          details: 'В PDF нет страниц',
        );
      }
      final int count = math.min(document.pages.length, limit);
      final List<PdfScanPageRender> pages = <PdfScanPageRender>[];
      for (var index = 0; index < count; index++) {
        final PdfScanPageRender? page = await pdfScanPageToPng(
          document.pages[index],
          pageNumber: index + 1,
          maxWidth: maxWidth,
        );
        if (page != null) pages.add(page);
      }
      if (pages.isEmpty) {
        throw const ParserException(
          ParserErrorCode.scannedPdf,
          details: 'Не удалось отрендерить ни одной страницы PDF',
        );
      }
      return List<PdfScanPageRender>.unmodifiable(pages);
    } finally {
      await document.dispose();
    }
  }

  /// Рендерит страницы PDF-скана, выбирая **пригодные для чтения** страницы.
  ///
  /// Итерация «Скептический прогон»: раньше брались первые три страницы, а у
  /// учебника это обложка, титул и оглавление — карточки получались «ни о чём».
  /// Теперь:
  /// 1. равномерно по документу рендерится пул кандидатов ([maxCandidates]);
  /// 2. каждая страница оценивается (`analyzeScanPage`): пустые, обложки и
  ///    страницы-картинки отбрасываются, остальные сортируются по «текстовости»;
  /// 3. выбранные страницы рендерятся в полном размере и **выпрямляются**
  ///    (`ScanPagePreprocessor`: перекос, поля, контраст).
  ///
  /// Возвращает выбранные страницы в порядке документа и общее число страниц
  /// документа — экран честно показывает «страницы 3, 8, 14 из 300».
  Future<PdfScanBestPages> renderBestPages(
    Uint8List bytes, {
    String? fileName,
    int? maxPages,
    int? maxCandidates,
  }) async {
    if (bytes.isEmpty) {
      throw const ParserException(
        ParserErrorCode.scannedPdf,
        details: 'Пустой PDF-файл',
      );
    }
    try {
      await ensurePdfiumInitialized(cacheDirectory: cacheDirectory);
    } on Object catch (error) {
      throw ParserException(
        ParserErrorCode.scannedPdf,
        details: 'Не удалось инициализировать PDFium: $error',
      );
    }
    PdfDocument document;
    try {
      document = await PdfDocument.openData(
        bytes,
        sourceName: fileName ?? 'scan.pdf',
        passwordProvider: () => null,
      );
    } on Object catch (error) {
      throw ParserException(
        ParserErrorCode.scannedPdf,
        details: 'Не удалось открыть PDF для рендера: $error',
      );
    }
    final int limit = math.max(1, maxPages ?? this.maxPages);
    final int candidates = math.max(limit, maxCandidates ?? this.maxCandidates);
    try {
      if (document.pages.isEmpty) {
        throw const ParserException(
          ParserErrorCode.scannedPdf,
          details: 'В PDF нет страниц',
        );
      }
      final int total = document.pages.length;
      final List<int> indices = _candidateIndices(total, candidates);
      final List<({int index, double score})> scored =
          <({int index, double score})>[];
      for (final int index in indices) {
        final PdfScanPageRender? probe = await pdfScanPageToPng(
          document.pages[index],
          pageNumber: index + 1,
          maxWidth: analysisWidth,
        );
        if (probe == null) continue;
        final ScanPageQuality? quality = analyzeScanPage(probe.bytes);
        if (quality == null || !quality.isInformative) continue;
        scored.add((index: index, score: quality.score));
      }
      // Отбираем лучшие по «текстовости», затем возвращаем порядок документа.
      scored.sort((a, b) => b.score.compareTo(a.score));
      final List<int> selected = <int>[
        for (final entry in scored.take(limit)) entry.index,
      ]..sort();
      final List<int> effective = selected.isEmpty
          // Все страницы «неинформативны» (например, плотные иллюстрации):
          // лучше отдать первые страницы, чем ничего.
          ? <int>[for (var i = 0; i < math.min(limit, total); i++) i]
          : selected;
      final List<PdfScanPageRender> pages = <PdfScanPageRender>[];
      const ScanPagePreprocessor preprocessor = ScanPagePreprocessor();
      for (final int index in effective) {
        final PdfScanPageRender? render = await pdfScanPageToPng(
          document.pages[index],
          pageNumber: index + 1,
          maxWidth: maxWidth,
        );
        if (render == null) continue;
        final ScanPagePrepared? prepared = preprocessor.prepare(render.bytes);
        if (prepared == null) continue;
        pages.add(
          PdfScanPageRender(
            pageNumber: render.pageNumber,
            bytes: prepared.bytes,
            width: prepared.width,
            height: prepared.height,
            mediaType: prepared.mediaType,
          ),
        );
      }
      if (pages.isEmpty) {
        throw const ParserException(
          ParserErrorCode.scannedPdf,
          details: 'Не удалось подготовить ни одной страницы PDF',
        );
      }
      return PdfScanBestPages(
        pages: List<PdfScanPageRender>.unmodifiable(pages),
        totalPages: total,
        candidatePages: List<int>.unmodifiable(indices),
      );
    } finally {
      await document.dispose();
    }
  }

  /// Равномерно распределённые индексы страниц (0-based) для пула кандидатов.
  static List<int> _candidateIndices(int total, int count) {
    if (total <= 0) return const <int>[];
    final int take = math.min(total, math.max(1, count));
    if (take == 1) return <int>[0];
    final List<int> indices = <int>[];
    var previous = -1;
    for (var i = 0; i < take; i++) {
      final int index = (i * (total - 1) / (take - 1)).round();
      if (index <= previous) continue;
      indices.add(index);
      previous = index;
    }
    return indices;
  }
}

/// Итог выбора страниц скана.
class PdfScanBestPages {
  /// Создаёт итог.
  const PdfScanBestPages({
    required this.pages,
    required this.totalPages,
    required this.candidatePages,
  });

  /// Выбранные и подготовленные страницы в порядке документа.
  final List<PdfScanPageRender> pages;

  /// Сколько всего страниц в документе.
  final int totalPages;

  /// Какие страницы (1-based) рассматривались как кандидаты.
  final List<int> candidatePages;
}
