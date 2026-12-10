import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/generation/completion_verdict.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_ledger.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/images/image_strategy.dart';
import 'package:tezo/domain/generation/replenish_stage.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/generation/generation_technical_ui.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

/// Срез 11, п. 9: предпросмотр берёт «принято N из M», причины недобора с
/// числами, покрытие единиц и расход токенов из [GenerationReport], а не из
/// [CompletionVerdict]; п. 10 — причина отсутствия карты знаний видна строкой.
void main() {
  GenerationRunRequest request() => GenerationRunRequest(
    documents: const <ParsedDocument>[],
    account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
    deckName: 'Новая колода',
  );

  GenerationReport reportOf({
    List<String> understandingFailures = const <String>[],
    int? materialCapacity,
    ImageStageReport? imageStage,
    double? costCny,
    int? promptTokens,
    int? cacheHitTokens,
    int? cacheMissTokens,
  }) => GenerationReport(
    requested: 8,
    accepted: 6,
    stage: GenerationStage.partial,
    reason: ReplenishStopReason.exhaustedMaterial,
    reasons: <String>[ShortfallKind.exhaustedMaterial.wireName],
    unitCoverage: <UnitCoverage>[
      const UnitCoverage(unitId: 'ku:0', planned: 4, accepted: 6),
      const UnitCoverage(unitId: 'ku:1', planned: 4, accepted: 0),
    ],
    tokensByStage: const <GenerationStage, TokenUsage>{
      GenerationStage.understanding: TokenUsage(totalTokens: 30),
      GenerationStage.generating: TokenUsage(totalTokens: 100),
      GenerationStage.replenishing: TokenUsage(totalTokens: 20),
    },
    promptVersions: const <String, String>{},
    duration: const Duration(seconds: 3),
    passes: 1,
    requests: 2,
    invalid: 2,
    materialCapacity: materialCapacity,
    unfilledSlots: 2,
    shortfallReasons: const <ShortfallKind, int>{
      ShortfallKind.exhaustedMaterial: 2,
    },
    understandingFailures: understandingFailures,
    imageStage: imageStage,
    costCny: costCny,
    promptTokens: promptTokens,
    cacheHitTokens: cacheHitTokens,
    cacheMissTokens: cacheMissTokens,
  );

  GenerationRunResult resultWith({GenerationReport? report}) =>
      GenerationRunResult(
        jobId: 'job-1',
        status: GenerationJobStatus.partial,
        cards: const <GeneratedCard>[],
        failures: const <GenerationChunkFailure>[],
        tokensUsed: 150,
        estimatedTokens: 100,
        duplicatesRemoved: 0,
        chunkCount: 1,
        cancelled: false,
        // Вердикт намеренно расходится с отчётом: UI обязан читать отчёт.
        verdict: const CompletionVerdict(
          outcome: CompletionOutcome.partial,
          requested: 10,
          accepted: 9,
        ),
        report: report,
      );

  List<Override> overrides({bool? technical}) => <Override>[
    generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
    generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    // P4 (ADR-090): тест проверяет и пользовательский вид — флаг задаётся явно.
    if (technical != null)
      generationTechnicalUiProvider.overrideWithValue(technical),
  ];

  Future<void> pumpPreview(
    WidgetTester tester,
    GenerationRunResult result, {
    bool? technical,
  }) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: overrides(technical: technical),
        home: GenerationPreviewScreen(request: request(), result: result),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('отчёт: принято N из M, причины числами, покрытие и токены', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(report: reportOf(understandingFailures: <String>[])),
    );
    final l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-preview-report')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationResultSummaryFewFacts(6, 8)),
      findsOneWidget,
      reason: 'числа — из отчёта, а не из вердикта (9 из 10)',
    );
    expect(
      find.text(l10n.generationResultSummaryFewFacts(9, 10)),
      findsNothing,
    );
    expect(
      find.text(
        l10n.generationReportShortfall(
          l10n.generationShortfallExhaustedMaterial,
          2,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-report-coverage')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationReportCoverage(1, 2)), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-report-tokens')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationReportTokens(150)), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-preview-verdict')),
      findsNothing,
      reason: 'с отчётом вердикт не источник чисел',
    );
  });

  testWidgets('P8: «Без картинки: N (причина)» видно в отчёте', (tester) async {
    await pumpPreview(
      tester,
      resultWith(
        report: reportOf(
          imageStage: ImageStageReport(
            entries: const <ImageStageEntry>[
              ImageStageEntry(
                index: 0,
                status: ImageStageStatus.ready,
                strategy: ImageStrategy.concrete,
                hadImageBefore: false,
              ),
              ImageStageEntry(
                index: 1,
                status: ImageStageStatus.ready,
                strategy: ImageStrategy.abstract,
                hadImageBefore: false,
              ),
              ImageStageEntry(
                index: 2,
                status: ImageStageStatus.failed,
                strategy: ImageStrategy.concrete,
                reason: ImageStageReason.notFound,
                hadImageBefore: false,
              ),
              ImageStageEntry(
                index: 3,
                status: ImageStageStatus.failed,
                strategy: ImageStrategy.abstract,
                reason: ImageStageReason.notFound,
                hadImageBefore: false,
              ),
              ImageStageEntry(
                index: 4,
                status: ImageStageStatus.noImageNeeded,
                strategy: ImageStrategy.none,
                reason: ImageStageReason.strategyNone,
                hadImageBefore: false,
              ),
            ],
          ),
        ),
      ),
    );
    final l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-preview-images')),
      findsOneWidget,
    );
    expect(
      find.text(
        l10n.generationImageStageWithoutImage(
          3,
          l10n.generationImageStageReasonNotFound,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('скан без текстового слоя: причина видна, а не пустой итог', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(
        report: reportOf(understandingFailures: <String>['no_text_layer']),
      ),
    );
    final l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-preview-understanding')),
      findsOneWidget,
    );
    expect(find.text(l10n.generationUnderstandingNoText), findsOneWidget);
  });

  testWidgets('ёмкость материала видна числом рядом с причиной недобора', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(report: reportOf(materialCapacity: 188)),
    );
    final l10n = l10nOf(tester);

    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-material-capacity'),
      ),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationReportMaterialCapacity(188)),
      findsOneWidget,
    );
    expect(
      find.text(
        l10n.generationReportShortfall(
          l10n.generationShortfallExhaustedMaterial,
          2,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('без отчёта: прежний вердикт (legacy-путь не меняется)', (
    tester,
  ) async {
    await pumpPreview(tester, resultWith());
    final l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-preview-verdict')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationResultSummaryIncomplete(9, 10)),
      findsOneWidget,
    );
  });

  // P4 (ADR-090): пользователь видит прогресс, действия и причины недобора,
  // но не счётчики токенов, оценку ёмкости материала и покрытие единиц.
  testWidgets('пользовательский вид: технические строки отчёта скрыты', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(report: reportOf(materialCapacity: 188)),
      technical: false,
    );
    final l10n = l10nOf(tester);

    for (final String hidden in <String>[
      'generation-preview-report-tokens',
      'generation-preview-material-capacity',
      'generation-preview-report-coverage',
    ]) {
      expect(
        find.byKey(ValueKey<String>(hidden)),
        findsNothing,
        reason: 'техническая строка $hidden скрыта от пользователя',
      );
    }
    expect(find.text(l10n.generationReportMaterialCapacity(188)), findsNothing);
    expect(
      find.text(l10n.generationReportTokens(150)),
      findsNothing,
      reason: 'счётчик токенов не показывается',
    );

    // Пользовательские данные остались на месте.
    expect(
      find.byKey(const ValueKey<String>('generation-preview-report')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationResultSummaryFewFacts(6, 8)),
      findsOneWidget,
      reason: 'прогресс «X из Y» остаётся',
    );
    expect(find.text(l10n.generationShortfallReasonsTitle), findsOneWidget);
  });

  // P4 (ADR-090): причина отсутствия картинки — объяснение реального сбоя,
  // а не счётчик конвейера: она видна и в пользовательском виде.
  testWidgets('пользовательский вид: причина «без картинки» остаётся', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(
        report: reportOf(
          materialCapacity: 188,
          imageStage: ImageStageReport(
            entries: <ImageStageEntry>[
              ImageStageEntry(
                index: 0,
                status: ImageStageStatus.failed,
                reason: ImageStageReason.storeFailed,
                hadImageBefore: false,
              ),
            ],
          ),
        ),
      ),
      technical: false,
    );

    final Finder images = find.byKey(
      const ValueKey<String>('generation-preview-images'),
    );
    expect(images, findsOneWidget, reason: 'причина отсутствия картинки видна');
    expect(
      find.textContaining('Без картинки'),
      findsOneWidget,
      reason: 'пользователь понимает, почему нет иллюстрации',
    );
  });

  // Контроль: технический вид (debug) по-прежнему показывает те же числа —
  // диагностика не потеряна, скрыт только пользовательский слой.
  testWidgets('технический вид: строки отчёта на месте', (tester) async {
    await pumpPreview(
      tester,
      resultWith(report: reportOf(materialCapacity: 188)),
      technical: true,
    );
    expect(
      find.byKey(const ValueKey<String>('generation-preview-report-tokens')),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-material-capacity'),
      ),
      findsOneWidget,
    );
  });

  // S2-DoD-4: технический отчёт показывает реальную цену прогона в ¥
  // (4 знака), cache-hit % и время прогона — всё из GenerationReport.
  testWidgets('цена ¥, cache-hit % и время прогона в техническом отчёте', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(
        report: reportOf(
          costCny: 0.0123,
          promptTokens: 1000,
          cacheHitTokens: 750,
          cacheMissTokens: 250,
        ),
      ),
      technical: true,
    );
    final l10n = l10nOf(tester);

    expect(
      find.byKey(const ValueKey<String>('generation-preview-report-cost')),
      findsOneWidget,
    );
    expect(
      find.text(l10n.generationReportCost('0.0123', '75', '0:03')),
      findsOneWidget,
      reason: 'цена с 4 знаками, cache-hit и время — из отчёта',
    );
  });

  testWidgets('цена прогона скрыта в пользовательском виде', (tester) async {
    await pumpPreview(
      tester,
      resultWith(
        report: reportOf(
          costCny: 0.0123,
          promptTokens: 1000,
          cacheHitTokens: 750,
          cacheMissTokens: 250,
        ),
      ),
      technical: false,
    );

    expect(
      find.byKey(const ValueKey<String>('generation-preview-report-cost')),
      findsNothing,
      reason: 'цена — техническая строка отчёта (ADR-090)',
    );
  });

  testWidgets('цена неизвестна — строки нет даже в техническом виде', (
    tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(report: reportOf(promptTokens: 100)),
      technical: true,
    );

    expect(
      find.byKey(const ValueKey<String>('generation-preview-report-cost')),
      findsNothing,
      reason: 'неизвестная цена не показывается как ¥0',
    );
  });
}
