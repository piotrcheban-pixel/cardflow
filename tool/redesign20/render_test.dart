// REDESIGN-20 · Wave 1.1 · AUD-18-02 — реальные рендеры «до/после».
//
//   fvm flutter test --no-pub --tags golden --update-goldens \
//       tool/redesign20/render_test.dart
//
// По умолчанию пишет PNG «после» в
// `Redesign/audit/fixes/wave1/screenshots/latex/`. Если задать
// `R20_SHOT_SET=before`, кадры идут в `.../AUD-18-02/before/` — так снимается
// контрольный «до» на временно возвращённой legacy-проводке `LatexText` (см.
// отчёт `Redesign/audit/fixes/wave1/AUD-18-02/README.md`). Фикстуры и обвязка
// — те же, что у аудита REDESIGN-18 (`tool/audit18/support.dart`).
//
// Не входит в CI. Только рендеры: `lib/`, `test/` и `tool/audit18/` не меняет.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/cards/content/math_formula_view.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../audit18/support.dart';

/// Выбор каталога кадров: `after` (по умолчанию) или `before`.
final String shotSet = Platform.environment['R20_SHOT_SET'] ?? 'after';

const String _afterRoot = '../../Redesign/audit/fixes/wave1/screenshots/latex';
const String _beforeRoot = '../../Redesign/audit/fixes/wave1/AUD-18-02/before';

String get shotRoot => shotSet == 'before' ? _beforeRoot : _afterRoot;

String get shotAbsRoot =>
    '${Directory.current.path}/Redesign/audit/fixes/wave1/'
    '${shotSet == 'before' ? 'AUD-18-02/before' : 'screenshots/latex'}';

/// Legacy-проводка (AUD-18-02 «до») не содержит `MathFormulaView`: жесты
/// локальной прокрутки в контрольном прогоне недоступны.
bool get hasFormulaView => find.byType(MathFormulaView).evaluate().isNotEmpty;

String _rect(Rect value) =>
    '(${value.left.toStringAsFixed(1)},${value.top.toStringAsFixed(1)},'
    '${value.right.toStringAsFixed(1)},${value.bottom.toStringAsFixed(1)})';

void main() {
  setUpAll(() async {
    await loadAuditFonts();
    Directory(shotAbsRoot).createSync(recursive: true);
  });

  List<Override> overridesFor(List<domain.Card> cards) {
    return decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Биология клетки',
            totalCards: cards.length,
            inProgressCards: cards.length,
            dueCards: cards.length,
          ),
        ],
      ),
      cardRepository: FakeCardRepository(cards: cards),
      reviewRepository: FakeReviewRepository(),
      practiceRepository: FakePracticeRepository(),
    );
  }

  Future<void> pumpSession(
    WidgetTester tester, {
    required String location,
    required List<domain.Card> cards,
    required AuditView view,
  }) async {
    setView(tester, view);
    await tester.pumpWidget(
      appWithRouter(
        overrides: overridesFor(cards),
        routes: decksRoutes(),
        initialLocation: location,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> reveal(
    WidgetTester tester, {
    String key = 'review-reveal',
  }) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$shotRoot/$name.png'),
    );
  }

  /// Логирует геометрию формулы и карточки: числовое доказательство, что
  /// формула внутри карточки, а не «на глаз».
  void logGeometry(WidgetTester tester, String label) {
    final Finder math = find.byType(Math);
    if (math.evaluate().isEmpty) {
      debugPrint('GEOMETRY $label: формула не найдена');
      return;
    }
    final Rect formula = tester.getRect(math.first);
    Rect? card;
    for (final String key in <String>[
      'review-card',
      'practice-card',
      'feed-card',
    ]) {
      final Finder finder = find.byKey(ValueKey<String>(key));
      if (finder.evaluate().isNotEmpty) {
        card = tester.getRect(finder.first);
        break;
      }
    }
    final Finder statement = find.byKey(const ValueKey<String>('tf-statement'));
    if (statement.evaluate().isNotEmpty) card = tester.getRect(statement);
    debugPrint(
      'GEOMETRY $label: formula=${_rect(formula)} '
      'card=${card == null ? '-' : _rect(card)} '
      'inside=${card == null || (formula.left >= card.left - 0.5 && formula.right <= card.right + 0.5)}',
    );
  }

  group('Classic', () {
    testWidgets('репро 320×720 100/130/150 %', (WidgetTester tester) async {
      for (final double scale in <double>[1, 1.3, 1.5]) {
        final int percent = (scale * 100).round();
        final AuditView view = AuditView(const Size(320, 720), scale: scale);
        await pumpSession(
          tester,
          location: '/decks/deck-1/study',
          cards: sessionWith(formulaCard()),
          view: view,
        );
        await reveal(tester);
        logGeometry(tester, 'classic_320x720_${percent}pct');
        await shoot(tester, 'classic_formula_320x720_${percent}pct');
      }
    });

    testWidgets('репро 360×800 × 150 %', (WidgetTester tester) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/study',
        cards: sessionWith(formulaCard()),
        view: const AuditView(Size(360, 800), scale: 1.5),
      );
      await reveal(tester);
      logGeometry(tester, 'classic_360x800_150pct');
      await shoot(tester, 'classic_formula_360x800_150pct');
    });

    // Паритет с аудитом REDESIGN-18: те же рендеры, что
    // `screenshots/B_classic/classic_formula_answer_<viewport>_100pct.png`.
    // Формула помещается — она должна выглядеть как «до».
    testWidgets('паритет 390/800/1280 × 100 %', (WidgetTester tester) async {
      for (final Size size in <Size>[
        const Size(390, 844),
        const Size(800, 600),
        const Size(1280, 800),
      ]) {
        final String id = '${size.width.round()}x${size.height.round()}';
        await pumpSession(
          tester,
          location: '/decks/deck-1/study',
          cards: sessionWith(formulaCard()),
          view: AuditView(size),
        );
        await reveal(tester);
        logGeometry(tester, 'classic_${id}_100pct');
        await shoot(tester, 'classic_formula_${id}_100pct');
      }
    });

    testWidgets('длинная формула: начало и конец прокрутки', (
      WidgetTester tester,
    ) async {
      const String longFormula =
          r'$S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot'
          r'\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$';
      await pumpSession(
        tester,
        location: '/decks/deck-1/study',
        cards: sessionWith(
          auditCardWith(id: '1', front: 'Формула суммы', back: longFormula),
        ),
        view: const AuditView(Size(320, 720), scale: 1.5),
      );
      await reveal(tester);
      logGeometry(tester, 'classic_long_start');
      await shoot(tester, 'classic_long_formula_320x720_150pct_start');

      // Прокручиваем саму формулу: жест по видимой области блока.
      if (hasFormulaView) {
        await tester.drag(find.byType(MathFormulaView), const Offset(-600, 0));
        await tester.pumpAndSettle();
        final ScrollPosition position = tester
            .state<ScrollableState>(
              find.descendant(
                of: find.byType(MathFormulaView),
                matching: find.byType(Scrollable),
              ),
            )
            .position;
        debugPrint(
          'GEOMETRY classic_long_end: pixels=${position.pixels.toStringAsFixed(1)} '
          'max=${position.maxScrollExtent.toStringAsFixed(1)}',
        );
      } else {
        debugPrint(
          'GEOMETRY classic_long_end: legacy — локальной прокрутки нет',
        );
      }
      await shoot(tester, 'classic_long_formula_320x720_150pct_end');
    });

    testWidgets('display-формула 320×720 × 150 %', (WidgetTester tester) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/study',
        cards: sessionWith(
          auditCardWith(
            id: '1',
            front: 'Вычислите интеграл',
            back: r'$$\int_0^\infty e^{-x^2}dx=\dfrac{\sqrt\pi}{2}$$',
          ),
        ),
        view: const AuditView(Size(320, 720), scale: 1.5),
      );
      await reveal(tester);
      logGeometry(tester, 'classic_display_320x720_150pct');
      await shoot(tester, 'classic_display_320x720_150pct');
    });

    testWidgets('короткая формула 320×720 × 150 % (не изменилась)', (
      WidgetTester tester,
    ) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/study',
        cards: sessionWith(
          auditCardWith(id: '1', front: 'Энергия', back: r'$E=mc^2$'),
        ),
        view: const AuditView(Size(320, 720), scale: 1.5),
      );
      await reveal(tester);
      logGeometry(tester, 'classic_short_320x720_150pct');
      await shoot(tester, 'classic_short_formula_320x720_150pct');
    });
  });

  group('Practice / Feed', () {
    testWidgets('Practice 320×720 × 150 %', (WidgetTester tester) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/practice',
        cards: sessionWith(formulaCard()),
        view: const AuditView(Size(320, 720), scale: 1.5),
      );
      await reveal(tester, key: 'practice-reveal');
      logGeometry(tester, 'practice_320x720_150pct');
      await shoot(tester, 'practice_formula_320x720_150pct');
    });

    testWidgets('Feed 320×720 × 150 %', (WidgetTester tester) async {
      await pumpSession(
        tester,
        location: '/decks/deck-1/feed',
        cards: sessionWith(formulaCard()),
        view: const AuditView(Size(320, 720), scale: 1.5),
      );
      await tester.tap(find.byKey(const ValueKey<String>('feed-card')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      logGeometry(tester, 'feed_320x720_150pct');
      await shoot(tester, 'feed_formula_320x720_150pct');
    });
  });

  group('Study', () {
    testWidgets('Тест: длинная формула в вопросе 320×720 × 150 %', (
      WidgetTester tester,
    ) async {
      const String longFormula =
          r'$S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot'
          r'\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$';
      await pumpSession(
        tester,
        location: '/decks/deck-1/test',
        cards: <domain.Card>[
          auditCardWith(id: '1', front: 'Найдите $longFormula', back: 'A'),
          auditCardWith(id: '2', front: 'Вопрос 2', back: 'B'),
          auditCardWith(id: '3', front: 'Вопрос 3', back: 'C'),
          auditCardWith(id: '4', front: 'Вопрос 4', back: 'D'),
        ],
        view: const AuditView(Size(320, 720), scale: 1.5),
      );
      logGeometry(tester, 'study_test_320x720_150pct');
      await shoot(tester, 'study_test_formula_320x720_150pct');
    });

    testWidgets('Верно/Неверно: длинная формула 320×720 × 150 %', (
      WidgetTester tester,
    ) async {
      const String longFormula =
          r'$S = \sum_{i=1}^{n}\dfrac{a_i+b_i}{c_i-d_i}\cdot'
          r'\sqrt{\dfrac{x_i^2+y_i^2}{z_i^2}}$';
      await pumpSession(
        tester,
        location: '/decks/deck-1/true-false',
        cards: <domain.Card>[
          for (int index = 1; index <= 6; index++)
            auditCardWith(
              id: '$index',
              front: 'Вопрос $index',
              back: '$longFormula + $index',
            ),
        ],
        view: const AuditView(Size(320, 720), scale: 1.5),
      );
      logGeometry(tester, 'study_truefalse_320x720_150pct');
      await shoot(tester, 'study_truefalse_formula_320x720_150pct');
    });
  });
}
