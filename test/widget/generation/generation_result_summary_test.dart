// P9: сводка результата над списком карточек — пять исходов и действия.
//
// Действия — в bottomNavigationBar: кнопка повтора не требует прокрутки
// (ретроспектива итерации 3c). Для длинного списка — helper scrollTo.
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/api/generation/generation_plan_builder.dart';
import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/completion_verdict.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/generation_plan.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/images/image_strategy.dart';
import 'package:tezo/domain/generation/model_capabilities.dart';
import 'package:tezo/domain/generation/replenish_stage.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

void main() {
  late FakeGenerationRunner runner;
  late FakeGenerationCardStore store;

  setUp(() {
    runner = FakeGenerationRunner();
    store = FakeGenerationCardStore();
  });

  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  List<GeneratedCard> cardsOf(int count) {
    return <GeneratedCard>[
      for (var index = 0; index < count; index++)
        GeneratedCard(
          front: 'Вопрос $index',
          back: 'Ответ $index',
          cardType: CardType.basic,
        ),
    ];
  }

  GenerationRunResult resultOf({
    List<GeneratedCard> cards = const <GeneratedCard>[],
    int? requested,
    int? accepted,
    int failures = 0,
    List<String> exhaustedSectionIds = const <String>[],
    List<ShortfallKind> reasons = const <ShortfallKind>[],
    GenerationPlan? plan,
    GenerationReport? report,
  }) {
    return GenerationRunResult(
      jobId: 'job-summary',
      status: GenerationJobStatus.partial,
      cards: cards,
      failures: <GenerationChunkFailure>[
        for (var index = 0; index < failures; index++)
          GenerationChunkFailure(
            chunkIndex: index + 1,
            code: GenerationErrorCode.network,
            materialsText: 'фрагмент $index',
            limit: 5,
          ),
      ],
      tokensUsed: 0,
      estimatedTokens: 0,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
      plan: plan,
      verdict: requested == null
          ? null
          : CompletionVerdict(
              outcome: (accepted ?? cards.length) >= requested
                  ? CompletionOutcome.done
                  : CompletionOutcome.partial,
              requested: requested,
              accepted: accepted ?? cards.length,
              reasons: reasons,
            ),
      report: report,
      exhaustedSectionIds: exhaustedSectionIds,
    );
  }

  GenerationPlan planWithTitle(String title, {int requested = 50}) {
    final String text =
        'Текст раздела «$title». Достаточно фактов для карточек.';
    final ParsedDocument document = ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'лекция.txt',
      text: text,
      sections: <ParsedSection>[
        ParsedSection(start: 0, end: text.length, title: title),
      ],
    );
    return const GenerationPlanBuilder().build(
      documents: <ParsedDocument>[document],
      capabilities: const ModelCapabilities(
        contextWindowTokens: 128000,
        contextSource: CapabilitySource.officialCatalog,
        maxOutputTokens: 8192,
      ),
      requestedCards: requested,
    );
  }

  GenerationReport reportOf({
    required int requested,
    required int accepted,
    ImageStageReport? imageStage,
  }) {
    return GenerationReport(
      requested: requested,
      accepted: accepted,
      stage: GenerationStage.ready,
      reason: ReplenishStopReason.complete,
      reasons: const <String>[],
      unitCoverage: const <UnitCoverage>[],
      tokensByStage: const <GenerationStage, TokenUsage>{},
      promptVersions: const <String, String>{},
      duration: Duration.zero,
      passes: 1,
      requests: 1,
      imageStage: imageStage,
    );
  }

  List<Override> overrides() {
    return <Override>[
      generationRunnerProvider.overrideWithValue(runner),
      generationCardStoreProvider.overrideWithValue(store),
      deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    ];
  }

  Future<void> pumpPreview(
    WidgetTester tester,
    GenerationRunResult result,
  ) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(),
        home: GenerationPreviewScreen(request: request(), result: result),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder listScrollable() => find
      .descendant(
        of: find.byKey(const ValueKey<String>('generation-preview-list')),
        matching: find.byType(Scrollable),
      )
      .first;

  /// Прокручивает список к элементу [finder] (для длинного списка карточек).
  ///
  /// Позиция ставится программно: карточка предпросмотра — форма, и жест по
  /// центру вьюпорта платформа отдаёт полю ввода, а не списку.
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    final Finder scrollable = listScrollable();
    if (scrollable.evaluate().isEmpty) {
      await tester.pumpAndSettle();
      return;
    }
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    var guard = 0;
    while (finder.evaluate().isEmpty && guard < 80) {
      final double target = (state.position.pixels + 300).clamp(
        state.position.minScrollExtent,
        state.position.maxScrollExtent,
      );
      if (target == state.position.pixels) break;
      state.position.jumpTo(target);
      await tester.pumpAndSettle();
      guard++;
    }
    if (finder.evaluate().isNotEmpty) {
      await Scrollable.ensureVisible(tester.element(finder.first));
      await tester.pumpAndSettle();
    }
  }

  Finder summaryText() =>
      find.byKey(const ValueKey<String>('generation-result-summary-text'));

  Finder retryButton() =>
      find.byKey(const ValueKey<String>('generation-preview-retry-failed'));

  Finder addMaterialButton() =>
      find.byKey(const ValueKey<String>('generation-preview-add-material'));

  testWidgets('исход 1: полный успех — «50 из 50» без ≈', (tester) async {
    await pumpPreview(
      tester,
      resultOf(cards: cardsOf(50), requested: 50, accepted: 50),
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      find.text(l10n.generationResultSummaryComplete(50, 50)),
      findsOneWidget,
    );
    expect(tester.widget<Text>(summaryText()).data, isNot(contains('≈')));
    expect(retryButton(), findsNothing);
    expect(addMaterialButton(), findsNothing);
  });

  testWidgets('исход 2: исчерпан раздел — заголовок из плана', (tester) async {
    final GenerationPlan plan = planWithTitle('3.2 Материалы');
    final String sectionId =
        plan.inputPlan!.parts.first.sections.first.promptId;
    await pumpPreview(
      tester,
      resultOf(
        cards: cardsOf(48),
        requested: 50,
        accepted: 48,
        plan: plan,
        exhaustedSectionIds: <String>[sectionId],
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      find.text(
        l10n.generationResultSummaryExhaustedSection(48, 50, '3.2 Материалы'),
      ),
      findsOne,
    );
    expect(retryButton(), findsNothing);
  });

  testWidgets('исход 3: ошибки фрагментов — повтор в bottomNavigationBar', (
    tester,
  ) async {
    final GenerationRunResult first = resultOf(
      cards: cardsOf(41),
      requested: 50,
      accepted: 41,
      failures: 4,
    );
    await pumpPreview(tester, first);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.generationResultSummaryFailed(41, 50, 4)), findsOne);
    expect(retryButton(), findsOneWidget);
    expect(find.text(l10n.generationResultRetryFailed), findsOneWidget);

    // Длинный список: уходим вниз, кнопка в нижней панели остаётся доступной.
    await scrollTo(tester, find.text('Вопрос 40'));
    expect(retryButton().hitTestable(), findsOneWidget);

    runner.retryResult = resultOf(
      cards: cardsOf(50),
      requested: 50,
      accepted: 50,
    );
    await tester.tap(retryButton());
    await tester.pumpAndSettle();

    expect(runner.retryCalls, 1);
    expect(runner.lastPrevious, first);
    // Результат обновился: исход стал полным, поэтому действие повтора и
    // список ошибок ушли (сводка пересобрана из нового результата).
    expect(retryButton(), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-failure-0')),
      findsNothing,
    );
  });

  testWidgets('исход 4: мало фактов — «Добавить материал» в нижней панели', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultOf(
        cards: cardsOf(27),
        requested: 50,
        accepted: 27,
        reasons: const <ShortfallKind>[ShortfallKind.exhaustedMaterial],
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.generationResultSummaryFewFacts(27, 50)), findsOne);
    expect(addMaterialButton(), findsOneWidget);
    expect(find.text(l10n.generationResultAddMaterial), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(addMaterialButton()).onPressed,
      isNotNull,
    );
    expect(tester.widget<Text>(summaryText()).data, isNot(contains('≈')));
  });

  testWidgets('исход 5: заказ закрыт, но карточки без изображения', (
    tester,
  ) async {
    final ImageStageReport imageStage = ImageStageReport(
      entries: <ImageStageEntry>[
        for (var index = 0; index < 6; index++)
          ImageStageEntry(
            index: index,
            status: ImageStageStatus.failed,
            strategy: ImageStrategy.concrete,
            reason: ImageStageReason.notFound,
            hadImageBefore: false,
          ),
        for (var index = 0; index < 3; index++)
          ImageStageEntry(
            index: 6 + index,
            status: ImageStageStatus.noImageNeeded,
            strategy: ImageStrategy.none,
            reason: ImageStageReason.strategyNone,
            hadImageBefore: false,
          ),
      ],
    );
    await pumpPreview(
      tester,
      resultOf(
        cards: cardsOf(50),
        requested: 50,
        accepted: 50,
        report: reportOf(requested: 50, accepted: 50, imageStage: imageStage),
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    expect(
      find.text(l10n.generationResultSummaryImagesMissing(50, 50, 6)),
      findsOne,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-images')),
      findsNothing,
    );
    expect(retryButton(), findsNothing);
    expect(addMaterialButton(), findsNothing);
  });
}
