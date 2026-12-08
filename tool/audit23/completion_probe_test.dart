// REDESIGN-23 · AUD-18-03 + AUD-18-05 — доказательные рендеры «до/после».
//
// Служебный harness (не входит в CI): реальные Flutter-рендеры production
// `SessionCompletionView` в обвязке приложения (тема, шрифты, SafeArea).
//
// Запуск (как в REDESIGN-22):
//
//   fvm flutter test tool/audit23/completion_probe_test.dart --no-pub \
//       --update-goldens --tags golden \
//       --dart-define=AUD23_PHASE=before   (до исправления)
//       --dart-define=AUD23_PHASE=after    (после исправления)
//
// PNG  → `Redesign/audit/fixes/wave1/AUD-18-03-05/screenshots/<phase>/`
// TSV  → `Redesign/audit/fixes/wave1/AUD-18-03-05/evidence/geometry-<phase>.tsv`
@Tags(<String>['golden'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _phase = String.fromEnvironment(
  'AUD23_PHASE',
  defaultValue: 'before',
);

const String _root = 'Redesign/audit/fixes/wave1/AUD-18-03-05';

/// Корень PNG относительно каталога этого теста (`tool/audit23/`).
const String _goldenRoot = '../../$_root';

String get _absRoot => '${Directory.current.path}/$_root';

/// Сценарии, для которых обязателен PNG «до/после» (задание §11).
class _Case {
  const _Case(this.name, this.data, this.size, this.scale);

  final String name;
  final SessionCompletionData data;
  final Size size;
  final double scale;
}

const ClassicCompletion _classic2 = ClassicCompletion(
  ratedCount: 2,
  totalCount: 2,
  ratingCounts: SessionRatingCounts(good: 2),
  elapsed: Duration.zero,
  origin: SessionCompletionOrigin.deck,
);

const ClassicCompletion _classicFull = ClassicCompletion(
  ratedCount: 12,
  totalCount: 12,
  ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
  elapsed: Duration(minutes: 4, seconds: 12),
  origin: SessionCompletionOrigin.deck,
);

const ClassicTimeUpCompletion _timeUp = ClassicTimeUpCompletion(
  ratedCount: 7,
  totalCount: 20,
  ratingCounts: SessionRatingCounts(again: 2, hard: 1, good: 3, easy: 1),
  elapsed: Duration(minutes: 3),
  origin: SessionCompletionOrigin.constructor,
);

const PracticeCompletion _practice = PracticeCompletion(
  ratedCount: 8,
  totalCount: 8,
  origin: SessionCompletionOrigin.deck,
);

/// Максимально длинное содержимое: широкие значения, note, три метрики.
const ClassicCompletion _classicLong = ClassicCompletion(
  ratedCount: 1234,
  totalCount: 1234,
  ratingCounts: SessionRatingCounts(again: 312, hard: 89, good: 500, easy: 333),
  elapsed: Duration(hours: 1, minutes: 4, seconds: 12),
  origin: SessionCompletionOrigin.deck,
);

const FeedEndCompletion _feedEnd = FeedEndCompletion(
  totalCount: 9,
  origin: SessionCompletionOrigin.constructor,
);

const FeedTimeUpCompletion _feedTimeUp = FeedTimeUpCompletion(
  currentPosition: 3,
  totalCount: 9,
  origin: SessionCompletionOrigin.deck,
);

class _Row {
  _Row(this.values);

  final Map<String, String> values;

  String get header => values.keys.join('\t');

  String get line => values.values.join('\t');
}

String _rect(Rect? value) => value == null
    ? '-'
    : '(${value.left.toStringAsFixed(1)},${value.top.toStringAsFixed(1)},'
          '${value.right.toStringAsFixed(1)},${value.bottom.toStringAsFixed(1)})';

Rect? _maybeRect(WidgetTester tester, Finder finder) =>
    finder.evaluate().isEmpty ? null : tester.getRect(finder.first);

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final File file = File(path);
    if (!file.existsSync()) return;
    final Uint8List bytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await load('Inter', 'assets/fonts/Inter-Variable.ttf');
  await load('Manrope', 'assets/fonts/Manrope-Variable.ttf');
  final File icons = File(
    'build/windows/x64/runner/Debug/data/flutter_assets/fonts/MaterialIcons-Regular.otf',
  );
  if (icons.existsSync()) {
    await load('MaterialIcons', icons.path);
  } else {
    await load(
      'MaterialIcons',
      'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
          'materialicons-regular.otf',
    );
  }
}

void main() {
  final List<_Row> rows = <_Row>[];

  setUpAll(_loadFonts);

  tearDownAll(() {
    Directory('$_absRoot/evidence').createSync(recursive: true);
    final StringBuffer buffer = StringBuffer();
    if (rows.isNotEmpty) {
      buffer.writeln(rows.first.header);
      for (final _Row row in rows) {
        buffer.writeln(row.line);
      }
    }
    File('$_absRoot/evidence/geometry-$_phase.tsv')
        .writeAsStringSync(buffer.toString());
  });

  Future<void> setView(WidgetTester tester, Size size, double scale) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
  }

  Future<void> pumpCompletion(
    WidgetTester tester,
    SessionCompletionData data, {
    required Size size,
    required double scale,
    bool allowSheetScroll = true,
    VoidCallback? onPrimary,
  }) async {
    await setView(tester, size, scale);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: SafeArea(
            child: SessionCompletionView(
              data: data,
              onPrimary: onPrimary ?? () {},
              allowSheetScroll: allowSheetScroll,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Собирает геометрию и (опционально) PNG одного рендера.
  Future<void> capture(
    WidgetTester tester, {
    required String scenario,
    required Size size,
    required double scale,
    required bool shot,
  }) async {
    final AppLocalizations l10n = AppLocalizations.of(
      tester.element(find.byType(Scaffold).first),
    );
    final List<String> exceptions = <String>[];
    Object? error = tester.takeException();
    while (error != null) {
      exceptions.add(error.toString().split('\n').first.trim());
      error = tester.takeException();
    }
    final Finder cta = find.byKey(const ValueKey<String>('completion-cta'));
    final Rect? ctaRect = _maybeRect(tester, cta);
    final Rect? sheetRect = _maybeRect(
      tester,
      find.byKey(const ValueKey<String>('completion-sheet')),
    );
    final Finder scroll = find.byKey(
      const ValueKey<String>('completion-sheet-scroll'),
    );
    double scrollExtent = 0;
    if (scroll.evaluate().isNotEmpty) {
      final Finder scrollable = find.descendant(
        of: scroll,
        matching: find.byType(Scrollable),
      );
      if (scrollable.evaluate().isNotEmpty) {
        scrollExtent = tester
            .state<ScrollableState>(scrollable.first)
            .position
            .maxScrollExtent;
      }
    }

    // Метрики: линии, ширина и число колонок по фактическим прямоугольникам.
    final List<int> lineCounts = <int>[];
    final List<Rect> labelRects = <Rect>[];
    for (final String label in <String>[
      l10n.sessionCompletionConfident,
      l10n.sessionCompletionDifficult,
      l10n.sessionCompletionTime,
      l10n.sessionCompletionProgress,
    ]) {
      final Finder finder = find.text(label);
      if (finder.evaluate().isEmpty) continue;
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        finder.first,
      );
      final String text = paragraph.text.toPlainText();
      final int lines = text.isEmpty
          ? 0
          : paragraph
                .getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: text.length),
                )
                .map((ui.TextBox box) => box.top.roundToDouble())
                .toSet()
                .length;
      lineCounts.add(lines);
      labelRects.add(tester.getRect(finder.first));
    }
    int columns = 0;
    if (labelRects.isNotEmpty) {
      final double firstTop = labelRects.first.top;
      columns = labelRects
          .where((Rect rect) => (rect.top - firstTop).abs() < 0.5)
          .length;
    }

    final double viewportHeight = size.height;
    final bool fullyVisible =
        ctaRect != null &&
        ctaRect.top >= -0.5 &&
        ctaRect.bottom <= viewportHeight + 0.5;

    rows.add(
      _Row(<String, String>{
        'scenario': scenario,
        'viewport': '${size.width.toInt()}×${size.height.toInt()}',
        'scale': scale.toStringAsFixed(2),
        'cta': _rect(ctaRect),
        'sheet': _rect(sheetRect),
        'cta_fully_visible': '$fullyVisible',
        'metric_label_lines': lineCounts.join('/'),
        'metric_columns': '$columns',
        'sheet_scroll_extent': scrollExtent.toStringAsFixed(1),
        'exceptions': exceptions.join(' | '),
      }),
    );
    debugPrint(
      'AUD23 $_phase $scenario ${size.width.toInt()}×${size.height.toInt()}'
      '@${(scale * 100).round()}% cta=${_rect(ctaRect)} '
      'fullyVisible=$fullyVisible lines=${lineCounts.join("/")} '
      'columns=$columns scroll=$scrollExtent '
      'errors=${exceptions.join(" | ")}',
    );

    if (!shot) return;
    Directory('$_absRoot/screenshots/$_phase').createSync(recursive: true);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_goldenRoot/screenshots/$_phase/$scenario.png'),
    );
  }

  // --- Обязательные пары «до/после» (задание §11) -------------------------
  final List<_Case> cases = <_Case>[
    const _Case('classic2_320x720_150', _classic2, Size(320, 720), 1.5),
    const _Case('classic_320x720_150', _classicFull, Size(320, 720), 1.5),
    const _Case('classic_320x720_100', _classicFull, Size(320, 720), 1),
    const _Case('classic_360x800_150', _classicFull, Size(360, 800), 1.5),
    const _Case('classic_390x844_150', _classicFull, Size(390, 844), 1.5),
    const _Case('classic_800x600_100', _classicFull, Size(800, 600), 1),
    const _Case('classic_1280x800_100', _classicFull, Size(1280, 800), 1),
    const _Case('practice_320x720_150', _practice, Size(320, 720), 1.5),
    const _Case('practice_390x844_100', _practice, Size(390, 844), 1),
    const _Case('feed_end_320x720_150', _feedEnd, Size(320, 720), 1.5),
    const _Case('feed_end_390x844_100', _feedEnd, Size(390, 844), 1),
    const _Case('timeup_390x844_150', _timeUp, Size(390, 844), 1.5),
    const _Case('feed_timeup_320x720_150', _feedTimeUp, Size(320, 720), 1.5),
    const _Case(
      'classic_long_values_320x720_150',
      _classicLong,
      Size(320, 720),
      1.5,
    ),
  ];

  testWidgets('обязательные рендеры', (WidgetTester tester) async {
    for (final _Case item in cases) {
      await pumpCompletion(
        tester,
        item.data,
        size: item.size,
        scale: item.scale,
        // Feed End живёт внутри PageView и передаёт allowSheetScroll: false.
        allowSheetScroll: item.data.kind != SessionCompletionKind.feedEnd,
      );
      await capture(
        tester,
        scenario: item.name,
        size: item.size,
        scale: item.scale,
        shot: true,
      );
    }
  });

  // --- Полная матрица 6 × 3 для Classic (задание §8) ----------------------
  testWidgets('матрица Classic 6 viewport × 3 масштаба', (
    WidgetTester tester,
  ) async {
    const List<Size> viewports = <Size>[
      Size(320, 720),
      Size(360, 800),
      Size(390, 844),
      Size(430, 932),
      Size(800, 600),
      Size(1280, 800),
    ];
    const List<double> scales = <double>[1, 1.3, 1.5];
    for (final Size size in viewports) {
      for (final double scale in scales) {
        await pumpCompletion(tester, _classicFull, size: size, scale: scale);
        await capture(
          tester,
          scenario:
              'matrix_classic_${size.width.toInt()}x${size.height.toInt()}',
          size: size,
          scale: scale,
          shot: false,
        );
      }
    }
  });

  // --- Feed End через реальный маршрут: PageView и свайп назад -------------
  testWidgets('feed end реальный маршрут 320x720@150', (
    WidgetTester tester,
  ) async {
    final List<domain.Card> cards = <domain.Card>[
      makeCard(
        id: '1',
        deckId: 'deck-1',
        front: 'Вопрос 1',
        back: 'Ответ 1',
        createdAt: DateTime.utc(2026, 11, 14, 10, 1),
      ),
      makeCard(
        id: '2',
        deckId: 'deck-1',
        front: 'Вопрос 2',
        back: 'Ответ 2',
        createdAt: DateTime.utc(2026, 11, 14, 10, 2),
      ),
    ];
    final List<DeckSummary> summaries = <DeckSummary>[
      makeSummary(id: 'deck-1', name: 'Биология клетки', totalCards: 2),
    ];
    await setView(tester, const Size(320, 720), 1.5);
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: summaries),
          cardRepository: FakeCardRepository(cards: cards),
          reviewRepository: FakeReviewRepository(),
          practiceRepository: FakePracticeRepository(),
          cardMediaRepository: FakeCardMediaRepository(),
        ),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/feed',
      ),
    );
    await tester.pumpAndSettle();
    final Finder pageView = find.byKey(
      const ValueKey<String>('feed-page-view'),
    );
    for (int index = 0; index < cards.length; index++) {
      await tester.fling(pageView, const Offset(0, -420), 1400);
      await tester.pumpAndSettle();
    }
    await capture(
      tester,
      scenario: 'feed_end_route_320x720_150',
      size: const Size(320, 720),
      scale: 1.5,
      shot: true,
    );
  });
}
