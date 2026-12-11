import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

/// LaTeX в предпросмотре генерации: формулы обязаны выглядеть так же, как в
/// карточке (общий `CardContentView`), а не как сырой текст в поле ввода.
///
/// На исходном коде блока «Как будет в карточке» не было вовсе: `$E=mc^2$`
/// показывался строкой в `TextField`, а `Math` в дереве предпросмотра не
/// появлялся — эти проверки падали.
void main() {
  late FakeGenerationRunner runner;
  late FakeGenerationCardStore store;

  setUp(() {
    runner = FakeGenerationRunner();
    store = FakeGenerationCardStore();
  });

  List<Override> overrides() => <Override>[
    generationRunnerProvider.overrideWithValue(runner),
    generationCardStoreProvider.overrideWithValue(store),
    deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
  ];

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 42,
      estimatedTokens: 100,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  GenerationRunRequest request() => GenerationRunRequest(
    documents: const <ParsedDocument>[],
    account: testProviderAccount(),
    deckName: 'Новая колода',
  );

  Future<void> pumpPreview(
    WidgetTester tester,
    List<GeneratedCard> cards, {
    Size size = const Size(900, 2400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: GenerationPreviewScreen(
          request: request(),
          result: resultWith(cards),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder renderedFront(int index) =>
      find.byKey(ValueKey<String>('generation-preview-face-front-$index'));

  Finder renderedBack(int index) =>
      find.byKey(ValueKey<String>('generation-preview-face-back-$index'));

  testWidgets(r'inline-формула `$`…`$` рендерится Math, а не сырым текстом', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'Чему равно $E=mc^2$?',
        back: r'Энергия $E=mc^2$.',
        cardType: CardType.basic,
      ),
    ]);

    expect(renderedFront(0), findsOneWidget);
    expect(
      find.descendant(of: renderedFront(0), matching: find.byType(Math)),
      findsOneWidget,
      reason: 'формула вопроса рисуется общим рендерером карточки',
    );
    expect(
      find.descendant(of: renderedBack(0), matching: find.byType(Math)),
      findsOneWidget,
      reason: 'формула ответа тоже',
    );
    // Сырой `$…$` остаётся только в поле ввода (редактор), не в рендере.
    expect(
      find.descendant(
        of: renderedFront(0),
        matching: find.textContaining(r'$E=mc^2$'),
      ),
      findsNothing,
    );
  });

  testWidgets(r'block-формулы ``…``, \[…\] и \(…\) рендерятся', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'$$E=mc^2$$ и \[F=ma\] и \(a^2+b^2=c^2\)',
        back: r'$$\int_0^1 x^2\,dx = \frac{1}{3}$$',
        cardType: CardType.basic,
      ),
    ]);
    final Finder math = find.descendant(
      of: renderedFront(0),
      matching: find.byType(Math),
    );
    expect(math, findsNWidgets(3), reason: 'три формулы — три блока Math');
    expect(
      find.descendant(of: renderedBack(0), matching: find.byType(Math)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('сложные выражения: дроби, матрицы, системы, суммы', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'$$\frac{a}{b} + \sqrt{x^2} + \sum_{i=1}^{n} i$$',
        back:
            r'$$\begin{pmatrix} a & b \\ c & d \end{pmatrix} '
            r'\begin{cases} x+y=1 \\ x-y=0 \end{cases}$$',
        cardType: CardType.basic,
      ),
    ]);
    expect(
      find.descendant(of: renderedFront(0), matching: find.byType(Math)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: renderedBack(0), matching: find.byType(Math)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(r'кириллица в \text{…} не превращается в «квадратики»', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'$$\text{площадь} = \pi r^2$$',
        back: r'Ответ: $\text{сила} = m a$',
        cardType: CardType.basic,
      ),
    ]);
    // Слово рисуется обычным Text (шрифты KaTeX кириллицу не содержат).
    expect(
      find.descendant(of: renderedFront(0), matching: find.text('площадь')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: renderedBack(0), matching: find.text('сила')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: renderedFront(0), matching: find.byType(Math)),
      findsWidgets,
    );
  });

  testWidgets('некорректная формула не ломает карточку и помечена', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'Сломанная формула: $\frac{a}{$',
        back: r'Незакрытая: $$x+1',
        cardType: CardType.basic,
      ),
    ]);
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-face-math-broken-0'),
      ),
      findsOneWidget,
      reason: 'пользователь видит, что формула не разберётся',
    );
    // Пометка стороны: видно, какая сторона сломана, а не только «что-то не так».
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-face-broken-front-0'),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-face-broken-back-0'),
      ),
      findsOneWidget,
    );
    expect(renderedFront(0), findsOneWidget);
    expect(renderedBack(0), findsOneWidget);
  });

  // БЛОКЕР независимого аудита: производственные формулы держат кириллицу в
  // \text{…} внутри группы. Наивная нарезка давала невалидные куски и уводила
  // корректную формулу в «Ошибка разметки формулы» — это был регресс.
  testWidgets('валидная формула с \\text{…} в индексе не считается сломанной', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'$U_{\text{ф}} = \sqrt{3} U_{\text{л}}$',
        back: r'$G_{\text{ф}} = \frac{A_{\text{ок}} \cdot \Delta P^{0.67}}{R_{\text{и}}}$',
        cardType: CardType.basic,
      ),
    ]);
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-face-math-broken-0'),
      ),
      findsNothing,
      reason: 'валидная формула не должна помечаться сломанной',
    );
    expect(
      find.descendant(
        of: renderedFront(0),
        matching: find.textContaining('Ошибка разметки'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(of: renderedFront(0), matching: find.byType(Math)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('формула только из \\text{…} — текст, а не «квадратики»', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'$\text{Да}$',
        back: r'$$\text{Сила тока}$$',
        cardType: CardType.basic,
      ),
    ]);
    expect(
      find.descendant(of: renderedFront(0), matching: find.text('Да')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: renderedBack(0), matching: find.text('Сила тока')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: renderedFront(0), matching: find.byType(Math)),
      findsNothing,
      reason: 'текст рисуется обычным Text: KaTeX-шрифты кириллицу не содержат',
    );
  });

  testWidgets('правка поля сразу меняет рендер стороны', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'Старый вопрос $a+b$',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ]);
    expect(
      find.descendant(of: renderedFront(0), matching: find.text('Ответ')),
      findsNothing,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('generation-preview-front-0')),
      r'Новый вопрос $c^2$',
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: renderedFront(0), matching: find.byType(Math)),
      findsOneWidget,
      reason: 'рендер следует за правкой до импорта',
    );
  });

  testWidgets('рендер предпросмотра — тот же CardContentView, что в обучении', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: 'Вопрос',
        back: 'Ответ',
        cardType: CardType.basic,
      ),
    ]);
    expect(
      find.descendant(
        of: renderedFront(0),
        matching: find.byType(CardContentView),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: renderedBack(0),
        matching: find.byType(CardContentView),
      ),
      findsOneWidget,
    );
  });

  testWidgets(r'формула рядом с обычным текстом не сдвигает смысл', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[
      const GeneratedCard(
        front: r'Найдите силу тока: $I = U/R$, если $U = 6$ В.',
        back: r'Ответ: $I = 2$ А.',
        cardType: CardType.basic,
      ),
    ]);
    expect(
      find.descendant(
        of: renderedFront(0),
        matching: find.textContaining('Найдите силу тока:'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: renderedFront(0), matching: find.byType(Math)),
      findsNWidgets(2),
    );
  });
}
