import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-06 (REDESIGN-16, Wave 2): блок «Прогресс изучения» на экране колоды.
///
/// На 150 % подпись ломалась на узкую колонку по слогам, а значение
/// отрывалось вправо. Контракт: полное название, показатели и процент
/// читаемы при 360/390/430 и 100/130/150 %.
void main() {
  Future<void> pumpDeck(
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
    final DeckSummary summary = makeSummary(
      id: 'deck-1',
      name: 'Биология клетки',
      totalCards: 48,
      newCards: 12,
      inProgressCards: 27,
      dueCards: 9,
    );
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: <DeckSummary>[summary]),
        ),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();
  }

  double lineHeight(WidgetTester tester, Finder text) {
    final Text widget = tester.widget<Text>(text);
    final double fontSize = widget.style?.fontSize ?? 14;
    final double factor = widget.style?.height ?? 1.4;
    return MediaQuery.textScalerOf(tester.element(text)).scale(fontSize) *
        factor;
  }

  for (final (String label, Size size, double scale)
      in <(String, Size, double)>[
        ('390×844, 150 %', const Size(390, 844), 1.5),
        ('360×800, 150 %', const Size(360, 800), 1.5),
        ('430×932, 130 %', const Size(430, 932), 1.3),
        ('390×844, 100 %', const Size(390, 844), 1.0),
      ]) {
    testWidgets('$label: подпись не рассыпается по слогам', (
      WidgetTester tester,
    ) async {
      await pumpDeck(tester, size: size, textScale: scale);
      final AppLocalizations l10n = l10nOf(tester);

      final Finder title = find.text(l10n.deckProgressTitle);
      expect(title, findsOneWidget);
      expect(find.text(l10n.deckProgressCounts(36, 48)), findsOneWidget);
      expect(find.text(l10n.statisticsRetentionValue(75)), findsOneWidget);

      // Полное название в дереве (без «…») и не более двух строк.
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        title,
      );
      expect(paragraph.text.toPlainText(), l10n.deckProgressTitle);
      expect(paragraph.didExceedMaxLines, isFalse);
      final Size titleSize = tester.getSize(title);
      expect(
        titleSize.height,
        lessThanOrEqualTo(lineHeight(tester, title) * 2 + 2),
        reason: 'заголовок не должен превращаться в колонку из 4 строк',
      );
      expect(
        titleSize.width,
        greaterThan(120),
        reason: 'ширина заголовка не должна схлопываться до узкой колонки',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('нулевые значения: «0 из 0 изучено», 0 %', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final DeckSummary summary = makeSummary(
      id: 'deck-1',
      name: 'Пустая колода',
    );
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: <DeckSummary>[summary]),
        ),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.deckProgressTitle), findsOneWidget);
    expect(find.text(l10n.deckProgressCounts(0, 0)), findsOneWidget);
    expect(find.text(l10n.statisticsRetentionValue(0)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
