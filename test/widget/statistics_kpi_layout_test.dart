import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/statistics/statistics.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/statistics/statistics_screen.dart';

import '../helpers/decks_fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/settings_fakes.dart';

/// CF-11 (REDESIGN-16, Wave 2): KPI статистики при увеличенном тексте.
///
/// На 150 % подписи рвались посреди слова («ТЕКУЩА/Я СЕРИЯ»), плитки в ряду
/// были разной высоты. Контракт: при 130–150 % на телефоне KPI — одна колонка,
/// подписи не дробятся, высоты плиток в ряду выровнены.
void main() {
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);

  StatisticsSnapshot snapshot() {
    final List<ReviewSample> reviews = <ReviewSample>[
      for (int index = 0; index < 20; index++)
        ReviewSample(
          cardId: 'card-$index',
          rating: index < 18 ? 3 : 1,
          reviewedAt: today.subtract(Duration(days: index)),
          scheduledDays: 10,
        ),
    ];
    return StatisticsCalculator.build(
      reviews: reviews,
      tagsByCard: const <String, List<String>>{},
      dueDates: <DateTime>[today],
      now: today.add(const Duration(hours: 12)),
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithHome(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(),
          statisticsRepository: FakeStatisticsRepository(snapshot: snapshot()),
        ),
        home: const StatisticsScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(String id) => find.byKey(ValueKey<String>('statistics-kpi-$id'));

  Finder labelOf(AppLocalizations l10n, String id, String label) =>
      find.descendant(of: tile(id), matching: find.text(label.toUpperCase()));

  /// Ширина самого длинного слова подписи в её реальном стиле и масштабе.
  double longestWordWidth(WidgetTester tester, Finder label) {
    final Text text = tester.widget<Text>(label);
    final TextStyle style = text.style!;
    final String longest = (text.data ?? '')
        .split(' ')
        .reduce((String a, String b) => a.length >= b.length ? a : b);
    final TextPainter painter = TextPainter(
      text: TextSpan(text: longest, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(tester.element(label)),
    )..layout();
    final double width = painter.width;
    painter.dispose();
    return width;
  }

  for (final (String label, Size size, double scale)
      in <(String, Size, double)>[
        ('390×844, 150 %', const Size(390, 844), 1.5),
        ('360×800, 150 %', const Size(360, 800), 1.5),
        ('430×932, 130 %', const Size(430, 932), 1.3),
      ]) {
    testWidgets('$label: одна колонка, слова не дробятся', (
      WidgetTester tester,
    ) async {
      await pump(tester, size: size, textScale: scale);
      final AppLocalizations l10n = l10nOf(tester);

      // Телефон на 130–150 %: одна колонка во всю ширину контента.
      expect(tester.getSize(tile('streak')).width, greaterThan(300));
      expect(tester.getSize(tile('retention')).width, greaterThan(300));

      for (final (String id, String text) in <(String, String)>[
        ('streak', l10n.statisticsKpiStreak),
        ('retention', l10n.statisticsKpiRetention),
        ('reviews', l10n.statisticsKpiReviews),
        ('active-days', l10n.statisticsKpiActiveDays),
      ]) {
        final Finder labelFinder = labelOf(l10n, id, text);
        expect(labelFinder, findsOneWidget);
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          labelFinder,
        );
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(
          tester.getSize(labelFinder).width,
          greaterThanOrEqualTo(longestWordWidth(tester, labelFinder) + 2),
          reason: 'подпись «$text» не должна ломаться внутри слова',
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('390×844, 100 %: две колонки, высоты в рядах выровнены', (
    WidgetTester tester,
  ) async {
    await pump(tester, size: const Size(390, 844), textScale: 1);
    final double streakWidth = tester.getSize(tile('streak')).width;
    final double retentionWidth = tester.getSize(tile('retention')).width;
    expect(streakWidth, lessThan(250));
    expect(retentionWidth, lessThan(250));

    final double row1 = tester.getSize(tile('streak')).height;
    expect(tester.getSize(tile('retention')).height, closeTo(row1, 0.5));
    final double row2 = tester.getSize(tile('reviews')).height;
    expect(tester.getSize(tile('active-days')).height, closeTo(row2, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('800×600, 150 %: две колонки, подписи целиком', (
    WidgetTester tester,
  ) async {
    await pump(tester, size: const Size(800, 600), textScale: 1.5);
    final AppLocalizations l10n = l10nOf(tester);
    expect(tester.getSize(tile('streak')).width, greaterThan(250));
    expect(tester.getSize(tile('retention')).width, greaterThan(250));
    final Finder reviews = labelOf(l10n, 'reviews', l10n.statisticsKpiReviews);
    expect(
      tester.renderObject<RenderParagraph>(reviews).didExceedMaxLines,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });
}
