// REDESIGN-30: рендеры «до/после» для P3-07 (индикатор прокрутки формулы).
//
// Отдельный файл: сообщения приложения из соседних сценариев не должны
// попадать в кадр (они живут в статическом relay процесса теста).
//
//   $env:R30_OUT='before'; fvm flutter test tool/redesign30/shots_formula_test.dart \
//       --no-pub --update-goldens --tags golden
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../../test/helpers/test_fonts.dart';
import '../audit14/support.dart';

const String _root = '../../Redesign/audit/final/r30';

String get _phase {
  final String? value = Platform.environment['R30_OUT'];
  return value == null || value.isEmpty ? 'after' : value;
}

class _Case {
  const _Case(this.label, this.size, this.scale);

  final String label;
  final Size size;
  final double scale;
}

Future<void> _shoot(WidgetTester tester, String scenario, String label) async {
  while (tester.takeException() != null) {}
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$_phase/$scenario/$label.png'),
  );
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await loadMathFonts();
  });

  domain.Card card(String front) =>
      auditCardWith(id: '1', front: front, back: 'Ответ карточки.');

  List<Override> overridesFor(List<domain.Card> cards) => decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Электротехника',
          totalCards: cards.length,
          inProgressCards: cards.length,
          dueCards: cards.length,
        ),
      ],
    ),
    cardRepository: FakeCardRepository(cards: cards),
    reviewRepository: FakeReviewRepository()..previousCard = cards.first,
  );

  const String longFormula =
      r'$\frac{a_1 + a_2 + a_3 + a_4}{b_1 + b_2 + b_3} = \sum_{i=1}^{n} x_i^2 '
      r'+ \int_{0}^{1} f(x)\,dx + \sqrt{\alpha^2 + \beta^2 + \gamma^2}$';

  Future<void> pumpFormula(
    WidgetTester tester,
    _Case item,
    String front,
  ) async {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: overridesFor(<domain.Card>[card(front)]),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder formulaScrollable() => find
      .descendant(
        of: find.byKey(const ValueKey<String>('review-card')),
        matching: find.byType(SingleChildScrollView),
      )
      .last;

  testWidgets('P3-07 formula scroll affordance', (WidgetTester tester) async {
    final _Case item = const _Case('390x844_100', Size(390, 844), 1);
    await pumpFormula(tester, item, 'Формула: $longFormula');
    await _shoot(tester, 'p3-07-formula', 'long_start_390x844_100');

    final Finder formula = formulaScrollable();
    await tester.drag(formula, const Offset(-120, 0));
    await tester.pumpAndSettle();
    await _shoot(tester, 'p3-07-formula', 'long_middle_390x844_100');

    await tester.drag(formula, const Offset(-1000, 0));
    await tester.pumpAndSettle();
    await _shoot(tester, 'p3-07-formula', 'long_end_390x844_100');

    await pumpFormula(tester, item, r'Формула: $\alpha + \beta = \gamma$');
    await _shoot(tester, 'p3-07-formula', 'short_390x844_100');

    for (final _Case scale in <_Case>[
      const _Case('320x720_150', Size(320, 720), 1.5),
      const _Case('800x600_100', Size(800, 600), 1),
    ]) {
      await pumpFormula(tester, scale, 'Формула: $longFormula');
      await _shoot(tester, 'p3-07-formula', 'long_${scale.label}');
    }
  });
}
