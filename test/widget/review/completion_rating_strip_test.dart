import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/theme/app_theme.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// P3-01 (REDESIGN-30): легенда разбивки оценок на экране завершения.
///
/// Подпись «Затрудняюсь» (и остальные три) обязана оставаться целиком: ни
/// обрезки по краю ячейки, ни разрыва слова по буквам. Ячейка легенды
/// проверяется геометрически — измеряется фактическая ширина ячейки и
/// фактическая ширина самого широкого слова подписи тем же стилем и тем же
/// `TextScaler`, что применяет рендер.
void main() {
  setUpAll(() async {
    await loadTestFonts();
    final Uint8List bytes = File('assets/fonts/OpenDyslexic-Regular.otf')
        .readAsBytesSync();
    final FontLoader loader = FontLoader('OpenDyslexic')
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  });

  const ClassicCompletion classic = ClassicCompletion(
    ratedCount: 12,
    totalCount: 12,
    ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
    elapsed: Duration(minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
  );

  Future<void> pumpCompletion(
    WidgetTester tester, {
    required Size size,
    required double textScale,
    bool dyslexiaFont = false,
    bool dark = false,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: ruLocalizationDelegates,
        theme: dark
            ? AppTheme.dark(dyslexiaFont: dyslexiaFont)
            : AppTheme.light(dyslexiaFont: dyslexiaFont),
        builder: m3eThemeBuilder,
        home: Scaffold(
          body: SafeArea(
            child: SessionCompletionView(data: classic, onPrimary: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Ширина строки тем же стилем и тем же масштабом, без ограничения ширины.
  double textWidth(String text, TextStyle style, TextScaler scaler) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  /// Проверяет, что каждая подпись легенды физически помещается в ячейку.
  void expectLegendFits(WidgetTester tester, {required String where}) {
    final AppLocalizations l10n = l10nOf(tester);
    final Map<Rating, String> labels = <Rating, String>{
      Rating.again: l10n.ratingAgain,
      Rating.hard: l10n.ratingHard,
      Rating.good: l10n.ratingGood,
      Rating.easy: l10n.ratingEasy,
    };
    for (final MapEntry<Rating, String> entry in labels.entries) {
      final Finder cell = find.byKey(
        ValueKey<String>('completion-legend-${entry.key.name}'),
      );
      expect(
        cell,
        findsOneWidget,
        reason: '$where: ячейка легенды «${entry.value}» не найдена',
      );
      final double cellWidth = tester.getSize(cell).width;

      final Finder label = find.descendant(
        of: cell,
        matching: find.text(entry.value),
      );
      expect(
        label,
        findsOneWidget,
        reason: '$where: подпись «${entry.value}» не найдена',
      );
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        label,
      );
      final TextSpan span = paragraph.text as TextSpan;
      final TextStyle style = span.style!;
      final TextScaler scaler = MediaQuery.textScalerOf(tester.element(label));
      // Самое широкое слово подписи — граница, ниже которой Flutter начнёт
      // рвать слово по буквам (это и был дефект «Затрудняюсь»).
      for (final String word in entry.value.split(RegExp(r'\s+'))) {
        expect(
          textWidth(word, style, scaler),
          lessThanOrEqualTo(cellWidth + 0.5),
          reason:
              '$where: слово «$word» шире ячейки легенды '
              '(${tester.getSize(cell).width} px)',
        );
      }
      // Целая подпись либо помещается в одну строку, либо переносится по
      // словам — но не выходит за ячейку целиком.
      expect(
        paragraph.size.width,
        lessThanOrEqualTo(cellWidth + 0.5),
        reason: '$where: подпись «${entry.value}» шире своей ячейки',
      );
    }
  }

  /// Сколько ячеек легенды стоит в одной строке (по общей верхней границе).
  int legendColumns(WidgetTester tester) {
    final Set<double> tops = <double>{
      for (final Rating rating in Rating.values)
        tester
            .getTopLeft(
              find.byKey(ValueKey<String>('completion-legend-${rating.name}')),
            )
            .dy
            .roundToDouble(),
    };
    return tops.length == 1 ? 4 : (tops.length == 2 ? 2 : 1);
  }

  const List<(Size, double)> matrix = <(Size, double)>[
    (Size(320, 720), 1),
    (Size(320, 720), 1.3),
    (Size(320, 720), 1.5),
    (Size(360, 800), 1),
    (Size(360, 800), 1.3),
    (Size(360, 800), 1.5),
    (Size(390, 844), 1),
    (Size(390, 844), 1.3),
    (Size(390, 844), 1.5),
    (Size(430, 932), 1),
    (Size(430, 932), 1.5),
    (Size(800, 600), 1),
    (Size(800, 600), 1.5),
    (Size(1280, 800), 1),
    (Size(1280, 800), 1.5),
  ];

  testWidgets('подписи легенды не обрезаются на всей матрице', (
    WidgetTester tester,
  ) async {
    for (final (Size size, double scale) in matrix) {
      final String where =
          '${size.width.toInt()}×${size.height.toInt()}@${(scale * 100).round()} %';
      await pumpCompletion(tester, size: size, textScale: scale);
      expectLegendFits(tester, where: where);
      expect(
        tester.takeException(),
        isNull,
        reason: '$where: исключение раскладки на экране завершения',
      );
    }
  });

  testWidgets('320×720 при 150 %: «Затрудняюсь» целиком', (
    WidgetTester tester,
  ) async {
    await pumpCompletion(tester, size: const Size(320, 720), textScale: 1.5);
    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.ratingHard), findsOneWidget);
    expectLegendFits(tester, where: '320×720@150 %');
  });

  testWidgets('OpenDyslexic 320×720 при 150 % и тёмная тема', (
    WidgetTester tester,
  ) async {
    for (final bool dark in <bool>[false, true]) {
      await pumpCompletion(
        tester,
        size: const Size(320, 720),
        textScale: 1.5,
        dyslexiaFont: true,
        dark: dark,
      );
      expectLegendFits(
        tester,
        where: 'OpenDyslexic 320×720@150 % (dark=$dark)',
      );
    }
  });

  testWidgets('широкий экран: легенда остаётся в четыре колонки', (
    WidgetTester tester,
  ) async {
    for (final Size size in <Size>[
      const Size(800, 600),
      const Size(1280, 800),
    ]) {
      await pumpCompletion(tester, size: size, textScale: 1);
      expect(
        legendColumns(tester),
        4,
        reason:
            '${size.width.toInt()} px: компоновка широкого экрана изменилась',
      );
      expectLegendFits(tester, where: '${size.width.toInt()} px');
    }
  });

  testWidgets(
    '320×720 при 150 %: легенда не остаётся в одну колонку без нужды',
    (WidgetTester tester) async {
      await pumpCompletion(tester, size: const Size(320, 720), textScale: 1.5);
      // Подписи короткие — при измеренной раскладке хватает двух колонок.
      expect(legendColumns(tester), 2);
    },
  );
}
