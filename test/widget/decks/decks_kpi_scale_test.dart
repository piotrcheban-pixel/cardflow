import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/deck_study_summary.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// AUD-18-04 / P3 (REDESIGN-30): подписи KPI главной не рвутся по буквам.
///
/// Дефект возвращается на промежуточных системных кеглях (1,15–1,24): при
/// пороге «до 1,25 — одна строка из четырёх блоков» ячейки метрик становятся
/// уже самого длинного слова («КАРТОЧЕК», «ИЗУЧЕНО»), Flutter рвёт слово, а
/// подпись due-блока («к повторению») после переноса обрезается до одной буквы.
/// Контракт: при любом кегле слово целиком помещается в свою ячейку; решение о
/// раскладке принимается по фактической ширине, а не только по порогу.
void main() {
  setUpAll(loadTestFonts);

  Widget host({
    required double width,
    int totalCards = 300,
    int studiedCards = 228,
    int decks = 5,
    int due = 37,
  }) {
    return appWithHome(
      overrides: const [],
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: DeckStudySummary(
              totalCards: totalCards,
              dueCards: due,
              studiedCards: studiedCards,
              decksCount: decks,
              onStudy: () {},
            ),
          ),
        ),
      ),
    );
  }

  Future<void> pump(
    WidgetTester tester, {
    required double width,
    required double textScale,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(host(width: width));
    await tester.pumpAndSettle();
  }

  /// Ни один фрагмент текста не выходит за область своего абзаца.
  void expectNoHorizonalClipping(WidgetTester tester, Finder finder) {
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      finder,
    );
    final TextSpan span = paragraph.text as TextSpan;
    final String text = span.text ?? '';
    final List<TextBox> boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    expect(boxes, isNotEmpty, reason: 'текст «$text» не отрисован');
    for (final TextBox box in boxes) {
      expect(
        box.right,
        lessThanOrEqualTo(paragraph.size.width + 0.5),
        reason: 'текст «$text» обрезан по ширине',
      );
    }
  }

  /// Самое широкое слово подписи помещается в ячейку (нет разрыва по буквам).
  void expectWordFits(WidgetTester tester, Finder cell, Finder label) {
    final double cellWidth = tester.getSize(cell).width;
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      label,
    );
    final TextSpan span = paragraph.text as TextSpan;
    final String text = span.text ?? '';
    final TextStyle style = span.style!;
    final TextScaler scaler = MediaQuery.textScalerOf(tester.element(label));
    for (final String word in text.split(RegExp(r'\s+'))) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: word, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final double width = painter.width;
      painter.dispose();
      expect(
        width,
        lessThanOrEqualTo(cellWidth + 0.5),
        reason:
            'слово «$word» шире ячейки KPI '
            '(${width.toStringAsFixed(1)} > ${cellWidth.toStringAsFixed(1)})',
      );
    }
  }

  const List<double> scales = <double>[1, 1.15, 1.2, 1.3, 1.5];

  for (final double scale in scales) {
    testWidgets(
      'KPI 360×800 при ${(scale * 100).round()} %: без разрыва слов',
      (WidgetTester tester) async {
        // 360 px окно → 320 px контента (поля по 20).
        await pump(tester, width: 320, textScale: scale);
        final AppLocalizations l10n = l10nOf(tester);

        for (final (String key, String label) in <(String, String)>[
          ('decks-kpi-total', l10n.decksMetricTotal),
          ('decks-kpi-studied', l10n.decksMetricStudied),
          ('decks-kpi-decks', l10n.decksMetricDecksLabel(5)),
        ]) {
          final Finder cell = find.byKey(ValueKey<String>(key));
          expect(cell, findsOneWidget, reason: '$key отсутствует');
          final Finder labelFinder = find.descendant(
            of: cell,
            matching: find.text(label.toUpperCase()),
          );
          expect(
            labelFinder,
            findsOneWidget,
            reason: 'подпись «$label» не найдена',
          );
          expectNoHorizonalClipping(tester, labelFinder);
          expectWordFits(tester, cell, labelFinder);
        }

        // Подпись due-блока видна целиком («к повторению», а не «к»).
        final Finder dueLabel = find.byKey(
          const ValueKey<String>('decks-kpi-due-label'),
        );
        expect(dueLabel, findsOneWidget, reason: 'подписи due-блока нет');
        expectNoHorizonalClipping(tester, dueLabel);
        final Rect dueRect = tester.getRect(
          find.byKey(const ValueKey<String>('decks-kpi-due')),
        );
        final Rect labelRect = tester.getRect(dueLabel);
        expect(labelRect.right, lessThanOrEqualTo(dueRect.right + 0.5));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('KPI 320×720 при 150 %: без разрыва слов', (
    WidgetTester tester,
  ) async {
    await pump(tester, width: 280, textScale: 1.5);
    final AppLocalizations l10n = l10nOf(tester);
    for (final (String key, String label) in <(String, String)>[
      ('decks-kpi-total', l10n.decksMetricTotal),
      ('decks-kpi-studied', l10n.decksMetricStudied),
      ('decks-kpi-decks', l10n.decksMetricDecksLabel(5)),
    ]) {
      final Finder cell = find.byKey(ValueKey<String>(key));
      final Finder labelFinder = find.descendant(
        of: cell,
        matching: find.text(label.toUpperCase()),
      );
      expectWordFits(tester, cell, labelFinder);
      expectNoHorizonalClipping(tester, labelFinder);
    }
    expectNoHorizonalClipping(
      tester,
      find.byKey(const ValueKey<String>('decks-kpi-due-label')),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('широкий экран: четыре блока остаются в одну строку', (
    WidgetTester tester,
  ) async {
    await pump(tester, width: 900, textScale: 1);
    final Rect due = tester.getRect(
      find.byKey(const ValueKey<String>('decks-kpi-due')),
    );
    final Rect total = tester.getRect(
      find.byKey(const ValueKey<String>('decks-kpi-total')),
    );
    expect(total.top, due.top, reason: 'на широком экране KPI в одном ряду');
    expect(total.left, greaterThan(due.right));
  });
}
