import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-09/CF-10 (REDESIGN-16, Wave 2): заголовок предпросмотра, бейдж типа,
/// строка «Изображение 1» и баннер автоматических изображений.
void main() {
  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  );

  GenerationRunRequest request() => GenerationRunRequest(
    documents: const <ParsedDocument>[],
    account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
    deckName: 'Новая колода',
  );

  GenerationRunResult resultWith(List<GeneratedCard> cards) =>
      GenerationRunResult(
        jobId: 'job-1',
        status: GenerationJobStatus.done,
        cards: cards,
        failures: const <GenerationChunkFailure>[],
        tokensUsed: 100,
        estimatedTokens: 100,
        duplicatesRemoved: 0,
        chunkCount: 1,
        cancelled: false,
      );

  Future<void> pumpPreview(
    WidgetTester tester,
    GenerationRunResult result, {
    required Size size,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[
          generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
          generationCardStoreProvider.overrideWithValue(
            FakeGenerationCardStore(),
          ),
          deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
        ],
        home: GenerationPreviewScreen(request: request(), result: result),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('generation-preview-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  GeneratedCard card({List<GeneratedCardImage> images = const []}) =>
      makeGeneratedCard(
        front: 'Что такое фотосинтез?',
        back: 'Процесс синтеза органических веществ на свету.',
        questionImages: images,
      );

  testWidgets('390 px: короткий заголовок целиком, без многоточия', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(<GeneratedCard>[card()]),
      size: const Size(390, 844),
    );
    final AppLocalizations l10n = l10nOf(tester);

    final Finder title = find.text(l10n.generationPreviewTitleShort);
    expect(title, findsOneWidget);
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      title,
    );
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(find.text(l10n.generationPreviewTitle), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('1280 px: полный заголовок без обрезки', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(<GeneratedCard>[card()]),
      size: const Size(1280, 800),
    );
    final AppLocalizations l10n = l10nOf(tester);
    final Finder title = find.text(l10n.generationPreviewTitle);
    expect(title, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('бейдж типа не сокращается на 390 px (CF-09)', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(<GeneratedCard>[card()]),
      size: const Size(390, 844),
    );
    final AppLocalizations l10n = l10nOf(tester);
    final Finder badge = find.text(l10n.cardTypeBasic);
    expect(badge, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(badge).didExceedMaxLines,
      isFalse,
    );
  });

  testWidgets('360×800, 150 %: «Изображение 1» читается, без переполнения', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(<GeneratedCard>[
        card(images: <GeneratedCardImage>[makeCardImage(bytes: png)]),
      ]),
      size: const Size(360, 800),
      textScale: 1.5,
    );
    final AppLocalizations l10n = l10nOf(tester);
    await scrollTo(
      tester,
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
    );

    final Finder label = find.text(l10n.generationPreviewImageNumber(1));
    expect(label, findsOneWidget);
    final Size labelSize = tester.getSize(label);
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      label,
    );
    final double lineHeight =
        MediaQuery.textScalerOf(tester.element(label))
            .scale(paragraph.text.style?.fontSize ?? 12) *
        (paragraph.text.style?.height ?? 1.4);
    expect(
      labelSize.width,
      greaterThan(60),
      reason: 'подпись не должна сжиматься в колонку по одному символу',
    );
    expect(labelSize.height, lessThanOrEqualTo(lineHeight * 2 + 4));
    expect(find.text(l10n.generationPreviewRemoveShort), findsOneWidget);
    expect(find.text(l10n.generationPreviewReplaceShort), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360×800, 150 %: баннер авто-изображений не переполняется', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      resultWith(<GeneratedCard>[
        card(images: <GeneratedCardImage>[makeCardImage(bytes: png)]),
      ]),
      size: const Size(360, 800),
      textScale: 1.5,
    );
    final AppLocalizations l10n = l10nOf(tester);
    final Finder banner = find.byKey(
      const ValueKey<String>('generation-preview-auto-images'),
    );
    await scrollTo(tester, banner);

    expect(find.text(l10n.generationImagesAutoTitle), findsOneWidget);
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-remove-all-images'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
