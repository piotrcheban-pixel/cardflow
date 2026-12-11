// PHASE 0 probe №2: как реально выглядят LaTeX и длинный вопрос ленты
// с настоящими шрифтами. Только аудит, не входит в CI.
//
//   fvm flutter test tool/probe_phase0/render_probe_test.dart --no-pub \
//       --update-goldens
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/review/feed/feed_card_view.dart';

import '../../test/helpers/pump_app.dart';
import '../audit14/support.dart';

const List<String> _formulas = <String>[
  r'Inline: $E=mc^2$ и $a^2+b^2=c^2$ в тексте.',
  r'Скобки: \(E=mc^2\) и \(x_1 + x_2\).',
  r'Блок: $$E=mc^2$$',
  r'Блок-скобки: \[E=mc^2\]',
  r'Дробь: $\frac{a}{b} + \frac{x+1}{y-1}$',
  r'Корни и степени: $\sqrt{x^2+y^2}$, $x^{10}$, $a_{n+1}$',
  r'Сумма: $\sum_{i=1}^{n} i = \frac{n(n+1)}{2}$, интеграл: $\int_0^1 x^2\,dx$',
  r'Греческие: $\alpha+\beta+\gamma+\Delta+\Omega$',
  r'Матрица: $\begin{pmatrix} a & b \\ c & d \end{pmatrix}$',
  r'Система: $$\begin{cases} x+y=1 \\ x-y=0 \end{cases}$$',
  r'Текст в формуле: $\text{площадь} = \pi r^2$',
  r'Многострочно: $$\begin{aligned} a &= b+c \\ d &= e-f \end{aligned}$$',
  r'Некорректная: $\frac{a}{$',
  r'Незакрытая: $$x+1',
];

domain.Card _card(String front, String back) {
  return domain.Card(
    id: 'c1',
    deckId: 'd1',
    front: front,
    back: back,
    cardType: domain.CardType.basic,
    state: domain.CardState.newCard,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
}

void main() {
  setUpAll(() async {
    await loadAuditFonts();
  });

  testWidgets('LaTeX: все требуемые формы через CardContentView', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(560, 3400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[],
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final String formula in _formulas)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: CardContentView(
                      card: _card(formula, formula),
                      side: formula,
                      revealed: true,
                      showAllFormulas: true,
                      showMedia: false,
                      faceKey: ValueKey<String>(formula),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/latex_probe.png'),
    );
  });

  testWidgets('FEED: длинный вопрос и кнопка «Читать целиком»', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final String longText =
        'Объясните, почему при последовательном соединении проводников сила '
            'тока одинакова на всех участках цепи и как это следует из закона '
            'сохранения заряда и установившегося движения носителей. ' *
        10;
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[],
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: FeedCardView(
              front: longText,
              back: 'Ответ',
              card: _card(longText, 'Ответ'),
              revealed: false,
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/feed_long_probe.png'),
    );
  });
}
