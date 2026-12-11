// CF-39 (RED): функция «Почему?» в предпросмотре.
//
// Контракт SPEC A6.4/A8.4: действие доступно, если у карточки есть проверенный
// фрагмент источника, и показывает именно его. Карточка без достоверного
// фрагмента не имеет действия (никаких пустых листов и выдуманных цитат).
//
// Карточки в тесте — в production-форме `CardContentValidator`: проверенная
// цитата в `sourceExcerpt`; `sourceAnchorText` production P-путь заполняет сам
// (проверяется интеграционным тестом source_anchor_pipeline_test.dart).
library;

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-cf39',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 100,
      estimatedTokens: 100,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  List<Override> overrides() {
    return <Override>[
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    ];
  }

  /// Production-форма карточки: проверенная цитата в `sourceExcerpt`.
  GeneratedCard productionCard({
    String front = 'Что такое трёхфазная цепь?',
    String back = 'Совокупность трёх однофазных электрических цепей.',
    String? sourceExcerpt,
    String? sourceAnchorText,
    String? sourceAnchorSection,
  }) {
    return GeneratedCard(
      front: front,
      back: back,
      cardType: CardType.basic,
      sourceExcerpt: sourceExcerpt,
      sourceAnchorText: sourceAnchorText,
      sourceAnchorSection: sourceAnchorSection,
    );
  }

  Future<void> pumpPreview(
    WidgetTester tester,
    List<GeneratedCard> cards,
  ) async {
    tester.view.physicalSize = const Size(1200, 3600);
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

  Finder why(int index) =>
      find.byKey(ValueKey<String>('generation-preview-why-$index'));

  Future<void> openWhy(WidgetTester tester, int index) async {
    await tester.tap(why(index));
    await tester.pumpAndSettle();
  }

  Future<void> closeWhy(WidgetTester tester) async {
    // Модальный барьер листа: тап вне нижнего листа закрывает его.
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();
  }

  String whyTextOf(WidgetTester tester) {
    final Text block = tester.widget<Text>(
      find.byKey(const ValueKey<String>('generation-why-block')),
    );
    return block.data ?? '';
  }

  testWidgets('проверенная цитата делает «Почему?» доступной и показывает её', (
    WidgetTester tester,
  ) async {
    const String excerpt =
        'Трёхфазная цепь — совокупность трёх однофазных цепей, в которых '
        'действуют три синусоидальные ЭДС одинаковой частоты.';
    await pumpPreview(tester, <GeneratedCard>[
      productionCard(sourceExcerpt: excerpt),
    ]);
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      why(0),
      findsOneWidget,
      reason:
          'у карточки с проверенной цитатой нет действия «Почему?» '
          '(sourceAnchorText не заполнен)',
    );
    expect(find.byTooltip(l10n.reviewWhyTooltip), findsOneWidget);

    await openWhy(tester, 0);
    expect(find.text(l10n.reviewWhySheetTitle), findsOneWidget);
    expect(
      whyTextOf(tester),
      excerpt,
      reason: 'лист обязан показать проверенный фрагмент источника',
    );
  });

  testWidgets('anchor приоритетнее excerpt: лист показывает якорь и раздел', (
    WidgetTester tester,
  ) async {
    const String excerpt = 'Короткая цитата.';
    const String anchor =
        'Полный блок источника, на котором основана карточка: '
        'определение и условие применимости.';
    await pumpPreview(tester, <GeneratedCard>[
      productionCard(
        sourceExcerpt: excerpt,
        sourceAnchorText: anchor,
        sourceAnchorSection: 'Раздел 1',
      ),
    ]);
    final AppLocalizations l10n = l10nOf(tester);

    await openWhy(tester, 0);
    expect(
      find.text(l10n.generationWhySourceSection('Раздел 1')),
      findsOneWidget,
    );
    expect(whyTextOf(tester), anchor);
  });

  testWidgets('без проверенного фрагмента действия «Почему?» нет', (
    WidgetTester tester,
  ) async {
    await pumpPreview(tester, <GeneratedCard>[productionCard()]);
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      why(0),
      findsNothing,
      reason: 'кнопка без источника не показывается вовсе',
    );
    expect(find.text(l10n.reviewWhySheetTitle), findsNothing);
  });

  testWidgets('две карточки: лист показывает фрагмент выбранной карточки', (
    WidgetTester tester,
  ) async {
    const String first =
        'Первый фрагмент источника: ток в последовательной цепи одинаков '
        'на всех участках.';
    const String second =
        'Второй фрагмент источника: напряжение делится между резисторами '
        'пропорционально их сопротивлениям.';
    await pumpPreview(tester, <GeneratedCard>[
      productionCard(front: 'Карточка A?', sourceExcerpt: first),
      productionCard(front: 'Карточка B?', sourceExcerpt: second),
    ]);

    await openWhy(tester, 0);
    expect(whyTextOf(tester), first);
    await closeWhy(tester);

    await openWhy(tester, 1);
    expect(
      whyTextOf(tester),
      second,
      reason: 'лист не должен показывать anchor предыдущей карточки',
    );
  });

  testWidgets('длинный фрагмент источника читается целиком', (
    WidgetTester tester,
  ) async {
    final String long = <String>[
      'Длинный фрагмент источника.',
      for (var index = 0; index < 10; index++)
        'Положение ${index + 1}: материал объясняется полностью и без обрезки.',
    ].join(' ');
    expect(long.length, greaterThan(400));
    await pumpPreview(tester, <GeneratedCard>[
      productionCard(sourceExcerpt: long),
    ]);

    await openWhy(tester, 0);
    expect(whyTextOf(tester), long);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey<String>('generation-why-block')),
        matching: find.byType(SingleChildScrollView),
      ),
      findsWidgets,
      reason: 'длинный текст должен прокручиваться, а не обрезаться',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('действие «Почему?» доступно через Semantics (tooltip)', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle semantics = tester.ensureSemantics();
    await pumpPreview(tester, <GeneratedCard>[
      productionCard(
        sourceExcerpt:
            'Проверенный фрагмент источника для семантической проверки.',
      ),
    ]);
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      find.byTooltip(l10n.reviewWhyTooltip),
      findsOneWidget,
      reason: 'у действия есть семантическая подсказка «Почему?»',
    );
    final SemanticsNode node = tester.getSemantics(why(0));
    expect(node.tooltip, l10n.reviewWhyTooltip);
    expect(node.flagsCollection.isButton, isTrue);
    semantics.dispose();
  });

  testWidgets('закрытие листа не меняет состояние карточки', (
    WidgetTester tester,
  ) async {
    const String excerpt =
        'Проверенный фрагмент источника, который не меняет карточку.';
    await pumpPreview(tester, <GeneratedCard>[
      productionCard(sourceExcerpt: excerpt),
    ]);

    await openWhy(tester, 0);
    await closeWhy(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-why-block')),
      findsNothing,
    );
    final Checkbox checkbox = tester.widget<Checkbox>(
      find.byKey(const ValueKey<String>('generation-preview-checkbox-0')),
    );
    expect(checkbox.value, isTrue, reason: 'карточка осталась выбранной');
    // Текст карточки виден дважды: в редакторе стороны и в блоке «Как будет в
    // карточке» — проверяем само значение поля ввода.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('generation-preview-front-0')),
        matching: find.text('Что такое трёхфазная цепь?'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
