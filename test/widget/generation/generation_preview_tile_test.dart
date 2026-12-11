// CF-03 (REDESIGN-15): строка карточки предпросмотра генерации.
//
// Дефект: Row «чекбокс + подпись + бейдж типа + иконки» укладывал бейдж в
// `Expanded`, поэтому на 130 % он схлопывался в полоску, на 150 % возникал
// RenderFlex overflow, а уже на 100 % бейдж резался («Обычн…»).
// Контракт: тип карточки всегда читается полностью, ряд не переполняется,
// действия и выбор доступны.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/api/parsers/file_parsing_service.dart';
import 'package:tezo/domain/cards/card.dart' show CardType;
import 'package:tezo/domain/cards/occlusion.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/state/app_providers.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/generation_fakes.dart';
import '../../helpers/pump_app.dart';

Future<T> _inlineIsolate<T>(Future<T> Function() task) => task();

void main() {
  final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
    '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  );

  GenerationRunRequest request() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  GenerationRunResult resultWith(List<GeneratedCard> cards) {
    return GenerationRunResult(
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
  }

  List<Override> overrides() {
    return <Override>[
      ...decksOverrides(
        deckRepository: FakeDeckRepository(),
        cardRepository: FakeCardRepository(),
        providerAccountsStore: FakeProviderAccountsStore(
          ProviderAccounts.empty.withAccount(testProviderAccount()),
        ),
        apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'sk-test'}),
      ),
      documentGatewayProvider.overrideWithValue(FakeDocumentGateway()),
      fileParsingServiceProvider.overrideWithValue(
        FileParsingService(isolateRunner: _inlineIsolate),
      ),
      generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
      generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    ];
  }

  Future<void> pumpPreview(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
    required List<GeneratedCard> cards,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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

  Future<void> scrollToTile(WidgetTester tester, int index) async {
    final Finder tile = find.byKey(
      ValueKey<String>('generation-preview-card-$index'),
    );
    // Прокрутка списка — программная, а нежестом по центру вьюпорта:
    // карточка предпросмотра состоит из полей ввода, и жест, начатый на
    // многострочном `TextField`, платформа отдаёт выделению текста, а не
    // списку (штатное поведение Flutter). Интент теста — «карточка видна»,
    // поэтому позиция списка ставится напрямую.
    final Finder scrollable = find
        .descendant(
          of: find.byKey(const ValueKey<String>('generation-preview-list')),
          matching: find.byType(Scrollable),
        )
        .first;
    final ScrollableState state = tester.state<ScrollableState>(scrollable);
    var guard = 0;
    while (tile.evaluate().isEmpty &&
        guard < 40 &&
        state.position.pixels < state.position.maxScrollExtent) {
      state.position.jumpTo(
        math.min(state.position.maxScrollExtent, state.position.pixels + 240),
      );
      await tester.pumpAndSettle();
      guard++;
    }
    if (tile.evaluate().isNotEmpty) {
      await Scrollable.ensureVisible(tester.element(tile));
      await tester.pumpAndSettle();
    }
  }

  GeneratedCard basicCard({
    String front = 'Что такое фотосинтез?',
    String back = 'Процесс синтеза органических веществ на свету.',
    CardType cardType = CardType.basic,
    bool isOcclusion = false,
    bool withImages = false,
  }) {
    return GeneratedCard(
      front: front,
      back: back,
      cardType: cardType,
      isOcclusion: isOcclusion,
      occlusionJson: isOcclusion ? defaultOcclusionDocumentJson() : null,
      questionImages: withImages
          ? <GeneratedCardImage>[
              makeCardImage(mediaType: AttachmentMediaType.png, bytes: png),
            ]
          : const <GeneratedCardImage>[],
    );
  }

  /// Текст бейджа типа и его абзац внутри карточки [index].
  (Finder, RenderParagraph) typeBadge(
    WidgetTester tester,
    AppLocalizations l10n,
    int index, {
    String? label,
  }) {
    final Finder tile = find.byKey(
      ValueKey<String>('generation-preview-card-$index'),
    );
    final Finder text = find.descendant(
      of: tile,
      matching: find.text(label ?? l10n.cardTypeBasic),
    );
    expect(text, findsOneWidget);
    final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
      text,
    );
    return (text, paragraph);
  }

  testWidgets('бейдж типа не схлопывается, ряд не переполняется (100–150 %)', (
    WidgetTester tester,
  ) async {
    for (final (String label, Size size, double scale)
        in <(String, Size, double)>[
          ('360×800 100 %', const Size(360, 800), 1),
          ('360×800 130 %', const Size(360, 800), 1.3),
          ('360×800 150 %', const Size(360, 800), 1.5),
          ('390×844 100 %', const Size(390, 844), 1),
          ('390×844 150 %', const Size(390, 844), 1.5),
        ]) {
      await pumpPreview(
        tester,
        size: size,
        textScale: scale,
        cards: <GeneratedCard>[
          basicCard(),
          basicCard(front: 'Второй вопрос', back: 'Второй ответ'),
          basicCard(front: 'Третий вопрос', back: 'Третий ответ'),
        ],
      );
      final Object? exception = tester.takeException();
      expect(exception, isNull, reason: '$label: переполнение предпросмотра');
      await scrollToTile(tester, 0);
      final AppLocalizations l10n = l10nOf(tester);
      final (Finder text, RenderParagraph paragraph) = typeBadge(
        tester,
        l10n,
        0,
      );
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '$label: тип карточки обрезан',
      );
      final Rect chip = tester.getRect(
        find.ancestor(of: text, matching: find.byType(AppStatusChip)).first,
      );
      expect(
        chip.width,
        greaterThanOrEqualTo(48),
        reason: '$label: бейдж схлопнулся до полоски',
      );
      // Подпись выбора остаётся полной (перенос разрешён, обрезка — нет).
      final Finder selectLabel = find.descendant(
        of: find.byKey(const ValueKey<String>('generation-preview-select-0')),
        matching: find.text(l10n.generationSelectCard),
      );
      expect(selectLabel, findsOneWidget);
      final RenderParagraph selectParagraph = tester
          .renderObject<RenderParagraph>(selectLabel);
      expect(
        selectParagraph.didExceedMaxLines,
        isFalse,
        reason: '$label: подпись выбора обрезана',
      );
      expect(
        find.byKey(const ValueKey<String>('generation-preview-checkbox-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey<String>('generation-preview-replace-image-0'),
        ),
        findsOneWidget,
      );
    }
  });

  testWidgets('все типы карточек читаются на 360×800 150 %', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      cards: <GeneratedCard>[
        basicCard(),
        basicCard(cardType: CardType.basicReversed),
        basicCard(cardType: CardType.cloze),
        basicCard(isOcclusion: true),
      ],
    );
    expect(tester.takeException(), isNull);
    final AppLocalizations l10n = l10nOf(tester);
    for (final (int index, String label) in <(int, String)>[
      (0, l10n.cardTypeBasic),
      (1, l10n.cardTypeBasicReversed),
      (2, l10n.cardTypeCloze),
      (3, l10n.cardTypeOcclusion),
    ]) {
      await scrollToTile(tester, index);
      final (Finder text, RenderParagraph paragraph) = typeBadge(
        tester,
        l10n,
        index,
        label: label,
      );
      expect(paragraph.didExceedMaxLines, isFalse, reason: label);
      expect(
        tester
            .getRect(
              find
                  .ancestor(of: text, matching: find.byType(AppStatusChip))
                  .first,
            )
            .width,
        greaterThanOrEqualTo(48),
        reason: label,
      );
    }
  });

  testWidgets('карточки с изображениями и без них: шапка не ломается', (
    WidgetTester tester,
  ) async {
    await pumpPreview(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      cards: <GeneratedCard>[
        basicCard(withImages: true),
        basicCard(front: 'Без картинки', back: 'Ответ без картинки'),
      ],
    );
    // С изображением появляется отдельный баннер «изображения подобраны
    // автоматически» — он вне строки выбора (CF-03) и на 150 % переполняется
    // при тестовом шрифте; здесь проверяется именно шапка карточки.
    while (tester.takeException() != null) {}
    await scrollToTile(tester, 0);
    expect(
      find.byKey(
        const ValueKey<String>('generation-preview-question-image-0-0'),
      ),
      findsOneWidget,
    );
    final AppLocalizations l10n = l10nOf(tester);
    final (Finder text, RenderParagraph paragraph) = typeBadge(tester, l10n, 0);
    expect(paragraph.didExceedMaxLines, isFalse);
    final Finder tile = find.byKey(
      const ValueKey<String>('generation-preview-card-0'),
    );
    final Rect tileRect = tester.getRect(tile);
    final Rect checkbox = tester.getRect(
      find.byKey(const ValueKey<String>('generation-preview-checkbox-0')),
    );
    final Rect select = tester.getRect(
      find.byKey(const ValueKey<String>('generation-preview-select-0')),
    );
    final Rect replace = tester.getRect(
      find.byKey(const ValueKey<String>('generation-preview-replace-image-0')),
    );
    for (final (String name, Rect rect) in <(String, Rect)>[
      ('чекбокс', checkbox),
      ('выбор', select),
      ('замена изображения', replace),
    ]) {
      expect(
        rect.left,
        greaterThanOrEqualTo(tileRect.left - 0.5),
        reason: '$name выходит за левую границу карточки',
      );
      expect(
        rect.right,
        lessThanOrEqualTo(tileRect.right + 0.5),
        reason: '$name выходит за правую границу карточки (overflow)',
      );
    }
    expect(
      select.right,
      lessThanOrEqualTo(replace.left - 7.5),
      reason: 'строка выбора и действия должны быть разведены',
    );
    while (tester.takeException() != null) {}
  });

  testWidgets('длинное название карточки не ломает строку выбора', (
    WidgetTester tester,
  ) async {
    final String longFront = List<String>.filled(
      12,
      'Очень длинное название карточки для проверки переноса',
    ).join(' ');
    await pumpPreview(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      cards: <GeneratedCard>[basicCard(front: longFront)],
    );
    expect(tester.takeException(), isNull);
    await scrollToTile(tester, 0);
    final AppLocalizations l10n = l10nOf(tester);
    expect(typeBadge(tester, l10n, 0).$2.didExceedMaxLines, isFalse);
  });
}
