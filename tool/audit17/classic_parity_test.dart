// REDESIGN-17 · Wave 3: parity-рендеры Classic для Q2 (pixel-identical scene).
//
//   fvm flutter test tool/audit17/classic_parity_test.dart --no-pub \
//       --update-goldens --tags golden
//
// Пишет PNG в Redesign/audit/fixes/wave3/evidence/classic-after/.
@Tags(<String>['golden'])
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../audit14/support.dart';

const String _root = '../../Redesign/audit/fixes/wave3/evidence/classic-after';
const String _longAnswer =
    'Трёхфазная цепь — это совокупность трёх однофазных электрических цепей, '
    'в которых действуют три синусоидальные ЭДС одинаковой частоты и амплитуды, '
    'сдвинутые по фазе друг относительно друга на 120 градусов. Такая система '
    'ЭДС создаёт вращающееся магнитное поле, которое приводит во вращение ротор '
    'асинхронного двигателя. Соединение обмоток «звездой» или «треугольником» '
    'позволяет подключать двигатель к сети с разным линейным напряжением.';

domain.Card _textCard() => auditCardWith(
  id: '1',
  front: 'Что такое трёхфазная цепь?',
  back: _longAnswer,
  sourceExcerpt:
      'Трёхфазная цепь — совокупность трёх однофазных цепей с ЭДС, сдвинутыми '
      'по фазе на 120 градусов.',
  tags: <String>['электротехника', 'цепи'],
);

List<domain.Card> _session(domain.Card target, {int total = 9}) =>
    <domain.Card>[
      target,
      for (int index = 2; index <= total; index++)
        auditCardWith(
          id: '$index',
          front: 'Контрольный вопрос $index',
          back: 'Контрольный ответ $index',
        ),
    ];

List<Override> _overrides(List<domain.Card> cards) => decksOverrides(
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
  reviewRepository: FakeReviewRepository()..previousCard = cards.first,
  practiceRepository: FakePracticeRepository(),
);

Future<void> _pump(WidgetTester tester) async {
  setView(tester, logicalSize: const Size(390, 844));
  await tester.pumpWidget(
    appWithAppRouter(
      overrides: _overrides(_session(_textCard())),
      initialLocation: '/decks/deck-1/study',
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadAuditFonts);

  testWidgets('classic question 390 for parity', (WidgetTester tester) async {
    await _pump(tester);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_root/classic_390x844_question.png'),
    );
  });

  testWidgets('classic answer 390 for parity', (WidgetTester tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-reveal')));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_root/classic_390x844_answer.png'),
    );
  });
}
