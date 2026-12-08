// REDESIGN-30: реальные Flutter-рендеры «до/после» для P3-01…P3-07,
// AUD-18-04 и сверки главной со Stitch.
//
//   $env:R30_OUT='before'; fvm flutter test tool/redesign30/shots_test.dart `
//       --no-pub --update-goldens --tags golden
//   $env:R30_OUT='after';  fvm flutter test tool/redesign30/shots_test.dart `
//       --no-pub --update-goldens --tags golden
//
// PNG: `Redesign/audit/final/r30/<R30_OUT>/<scenario>/<label>.png`.
// Только аудит: не входит в CI, не меняет `lib/`, `test/` и `pubspec.yaml`.
@Tags(<String>['golden'])
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/document_gateway.dart'
    show PickedDocument;
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';
import 'package:tezo/ui/theme/app_theme.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../../test/helpers/settings_fakes.dart';
import '../../test/helpers/test_fonts.dart';
import '../audit14/support.dart';

/// Корень golden-файлов (путь относительно папки теста).
const String _root = '../../Redesign/audit/final/r30';

/// Корень для `dart:io` (CWD процесса — корень проекта, не папка теста).
const String _ioRoot = 'Redesign/audit/final/r30';

String get _phase {
  final String? value = Platform.environment['R30_OUT'];
  return value == null || value.isEmpty ? 'after' : value;
}

/// Размер и системный масштаб одного рендера.
class _Case {
  const _Case(this.label, this.size, this.scale);

  final String label;
  final Size size;
  final double scale;

  String get human =>
      '${size.width.toInt()}×${size.height.toInt()}'
      '@${(scale * 100).round()} %';
}

Future<void> _shoot(WidgetTester tester, String scenario, String label) async {
  while (tester.takeException() != null) {}
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$_phase/$scenario/$label.png'),
  );
}

void _log(String scenario, String name, String text) {
  debugPrint(text);
  File('$_ioRoot/$_phase/$scenario/$name.txt')
    ..createSync(recursive: true)
    ..writeAsStringSync('$text\n', mode: FileMode.append);
}

void main() {
  setUpAll(() async {
    await loadTestFonts();
    await loadMathFonts();
    final Uint8List bytes = File('assets/fonts/OpenDyslexic-Regular.otf')
        .readAsBytesSync();
    final FontLoader loader = FontLoader('OpenDyslexic')
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  });

  // --- P3-01: легенда разбивки оценок на завершении ------------------------

  const ClassicCompletion classicCompletion = ClassicCompletion(
    ratedCount: 12,
    totalCount: 12,
    ratingCounts: SessionRatingCounts(again: 3, hard: 2, good: 5, easy: 2),
    elapsed: Duration(minutes: 4, seconds: 12),
    origin: SessionCompletionOrigin.deck,
  );

  Future<void> pumpCompletion(
    WidgetTester tester,
    _Case item, {
    bool dyslexia = false,
  }) async {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: ruLocalizationDelegates,
        theme: AppTheme.light(dyslexiaFont: dyslexia),
        builder: m3eThemeBuilder,
        home: Scaffold(
          body: SafeArea(
            child: SessionCompletionView(
              data: classicCompletion,
              onPrimary: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('P3-01 completion legend', (WidgetTester tester) async {
    for (final _Case item in <_Case>[
      const _Case('320x720_130', Size(320, 720), 1.3),
      const _Case('320x720_150', Size(320, 720), 1.5),
      const _Case('360x800_150', Size(360, 800), 1.5),
      const _Case('390x844_100', Size(390, 844), 1),
      const _Case('390x844_150', Size(390, 844), 1.5),
      const _Case('1280x800_100', Size(1280, 800), 1),
    ]) {
      await pumpCompletion(tester, item);
      await _shoot(tester, 'p3-01-completion', item.label);
      // Геометрия легенды: ширина ячейки и нарисованная ширина каждой подписи.
      final StringBuffer out = StringBuffer('R30 LEGEND ${item.human}\n');
      for (final String key in <String>[
        'completion-legend-again',
        'completion-legend-hard',
        'completion-legend-good',
        'completion-legend-easy',
      ]) {
        final Finder cell = find.byKey(ValueKey<String>(key));
        if (cell.evaluate().isEmpty) {
          out.writeln('  $key: not found');
          continue;
        }
        final double cellWidth = tester.getSize(cell).width;
        final Finder label = find.descendant(
          of: cell,
          matching: find.byType(Text),
        );
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          label.last,
        );
        final TextSpan span = paragraph.text as TextSpan;
        final String text = span.text ?? '';
        final List<TextBox> boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        );
        final double painted = boxes.isEmpty
            ? 0
            : boxes.map((TextBox box) => box.right).reduce(math.max);
        out.writeln(
          '  $key: cell=${cellWidth.toStringAsFixed(1)} '
          'painted=${painted.toStringAsFixed(1)} "$text"',
        );
      }
      _log('p3-01-completion', 'geometry', out.toString().trimRight());
    }
    for (final _Case item in <_Case>[
      const _Case('dyslexic_320x720_150', Size(320, 720), 1.5),
      const _Case('dyslexic_320x720_130', Size(320, 720), 1.3),
    ]) {
      await pumpCompletion(tester, item, dyslexia: true);
      await _shoot(tester, 'p3-01-completion', item.label);
      final StringBuffer out = StringBuffer('R30 LEGEND ${item.human}\n');
      for (final String key in <String>[
        'completion-legend-again',
        'completion-legend-hard',
        'completion-legend-good',
        'completion-legend-easy',
      ]) {
        final Finder cell = find.byKey(ValueKey<String>(key));
        if (cell.evaluate().isEmpty) continue;
        final double cellWidth = tester.getSize(cell).width;
        final Finder label = find.descendant(
          of: cell,
          matching: find.byType(Text),
        );
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          label.last,
        );
        final TextSpan span = paragraph.text as TextSpan;
        final String text = span.text ?? '';
        final List<TextBox> boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        );
        final double painted = boxes.isEmpty
            ? 0
            : boxes.map((TextBox box) => box.right).reduce(math.max);
        out.writeln(
          '  $key: cell=${cellWidth.toStringAsFixed(1)} '
          'painted=${painted.toStringAsFixed(1)} "$text"',
        );
      }
      _log('p3-01-completion', 'geometry', out.toString().trimRight());
    }
  });

  // --- P3-02: подсказка нижнего дока «Классики» ---------------------------

  domain.Card classicCard({String? front}) => auditCardWith(
    id: '1',
    front: front ?? 'Что такое трёхфазная цепь?',
    back:
        'Совокупность трёх однофазных электрических цепей, в которых '
        'действуют три синусоидальные ЭДС одинаковой частоты.',
  );

  List<Override> sessionOverrides(List<domain.Card> cards) => decksOverrides(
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

  Future<void> pumpClassicAnswer(WidgetTester tester, _Case item) async {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: sessionOverrides(<domain.Card>[classicCard()]),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  testWidgets('P3-02 classic dock prompt', (WidgetTester tester) async {
    for (final _Case item in <_Case>[
      const _Case('320x720_100', Size(320, 720), 1),
      const _Case('320x720_130', Size(320, 720), 1.3),
      const _Case('320x720_150', Size(320, 720), 1.5),
      const _Case('360x800_100', Size(360, 800), 1),
      const _Case('360x800_150', Size(360, 800), 1.5),
      const _Case('390x844_100', Size(390, 844), 1),
      const _Case('390x844_150', Size(390, 844), 1.5),
      const _Case('800x600_100', Size(800, 600), 1),
    ]) {
      await pumpClassicAnswer(tester, item);
      await _shoot(tester, 'p3-02-dock', item.label);
      final AppLocalizations l10n = l10nOf(tester);
      final Finder prompt = find.text(l10n.reviewRatePrompt);
      final Rect promptRect = tester.getRect(prompt);
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        prompt,
      );
      final TextSpan span = paragraph.text as TextSpan;
      final String text = span.text ?? '';
      final List<TextBox> boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      );
      final double painted = boxes.isEmpty
          ? 0
          : boxes.map((TextBox box) => box.right).reduce(math.max);
      final Rect dock = tester.getRect(
        find.byKey(const ValueKey<String>('review-dock')),
      );
      _log(
        'p3-02-dock',
        'geometry',
        'R30 DOCK ${item.human}\n'
            '  prompt: box=${promptRect.width.toStringAsFixed(1)} '
            'painted=${painted.toStringAsFixed(1)} '
            'height=${promptRect.height.toStringAsFixed(1)} '
            'lines=${boxes.length}\n'
            '  dock: height=${dock.height.toStringAsFixed(1)}',
      );
    }
  });

  // --- P3-06: итоги Study-режимов ----------------------------------------

  List<domain.Card> mistakes(int count) => <domain.Card>[
    for (int index = 1; index <= count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Понятие $index: что означает этот термин?',
        back: 'Определение $index в одно короткое предложение.',
      ),
  ];

  Future<void> pumpStudyResults(
    WidgetTester tester,
    _Case item, {
    required int accuracy,
    required int correct,
    required int total,
    required List<domain.Card> errors,
    String title = '',
  }) async {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: StudyResultsView(
            accuracy: accuracy,
            correct: correct,
            total: total,
            mistakes: errors,
            title: title,
            onRepeatMistakes: errors.isEmpty ? null : () {},
            onDone: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('P3-06 study results', (WidgetTester tester) async {
    for (final _Case item in <_Case>[
      const _Case('390x844_100', Size(390, 844), 1),
      const _Case('390x844_150', Size(390, 844), 1.5),
      const _Case('360x800_150', Size(360, 800), 1.5),
      const _Case('320x720_150', Size(320, 720), 1.5),
      const _Case('800x600_100', Size(800, 600), 1),
      const _Case('1280x800_100', Size(1280, 800), 1),
    ]) {
      await pumpStudyResults(
        tester,
        item,
        accuracy: 25,
        correct: 2,
        total: 8,
        errors: mistakes(3),
      );
      await _shoot(tester, 'p3-06-study-results', 'normal_${item.label}');
    }
    for (final _Case item in <_Case>[
      const _Case('390x844_100', Size(390, 844), 1),
      const _Case('320x720_150', Size(320, 720), 1.5),
    ]) {
      await pumpStudyResults(
        tester,
        item,
        accuracy: 0,
        correct: 0,
        total: 0,
        errors: const <domain.Card>[],
      );
      await _shoot(tester, 'p3-06-study-results', 'empty_${item.label}');
    }
    for (final _Case item in <_Case>[
      const _Case('390x844_100', Size(390, 844), 1),
      const _Case('360x800_150', Size(360, 800), 1.5),
    ]) {
      await pumpStudyResults(
        tester,
        item,
        accuracy: 100,
        correct: 20,
        total: 20,
        errors: const <domain.Card>[],
      );
      await _shoot(tester, 'p3-06-study-results', 'max_${item.label}');
    }
    await pumpStudyResults(
      tester,
      const _Case('390x844_100', Size(390, 844), 1),
      accuracy: 0,
      correct: 0,
      total: 20,
      errors: mistakes(20),
    );
    await _shoot(tester, 'p3-06-study-results', 'errors20_390x844_100');
  });

  // --- P3-03: H1 экрана генерации ----------------------------------------

  FakeDocumentGateway gateway = FakeDocumentGateway();
  FakeGenerationRunner runner = FakeGenerationRunner();

  List<Override> generationOverrides() => <Override>[
    documentGatewayProvider.overrideWithValue(gateway),
    generationRunnerProvider.overrideWithValue(runner),
    generationCardStoreProvider.overrideWithValue(FakeGenerationCardStore()),
    apiKeyStoreProvider.overrideWithValue(
      FakeApiKeyStore(<String, String>{'openai': 'sk-audit'}),
    ),
    providerAccountsStoreProvider.overrideWithValue(
      FakeProviderAccountsStore(
        ProviderAccounts.empty.withAccount(
          testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
        ),
      ),
    ),
    deckRepositoryProvider.overrideWithValue(FakeDeckRepository()),
    appSettingsStoreProvider.overrideWithValue(FakeAppSettingsStore()),
  ];

  Future<void> pumpGenerationScreen(WidgetTester tester, _Case item) async {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      appWithHome(
        overrides: generationOverrides(),
        home: const GenerationScreen(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('P3-03 generation h1', (WidgetTester tester) async {
    for (final _Case item in <_Case>[
      const _Case('320x720_150', Size(320, 720), 1.5),
      const _Case('360x800_150', Size(360, 800), 1.5),
      const _Case('390x844_100', Size(390, 844), 1),
      const _Case('1440x900_100', Size(1440, 900), 1),
    ]) {
      await pumpGenerationScreen(tester, item);
      final AppLocalizations l10n = l10nOf(tester);
      await _shoot(tester, 'p3-03-generation', item.label);
      final Finder title = find.text(l10n.generationPageTitle);
      final Rect rect = tester.getRect(title);
      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        title,
      );
      final TextSpan span = paragraph.text as TextSpan;
      final String text = span.text ?? '';
      final List<TextBox> boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: 0, extentOffset: text.length),
      );
      final double painted = boxes.isEmpty
          ? 0
          : boxes.map((TextBox box) => box.right).reduce(math.max);
      _log(
        'p3-03-generation',
        'geometry',
        'R30 H1 ${item.human}\n'
            '  box=${rect.width.toStringAsFixed(1)} '
            'painted=${painted.toStringAsFixed(1)} '
            'height=${rect.height.toStringAsFixed(1)} '
            'didExceedMaxLines=${paragraph.didExceedMaxLines}',
      );
    }
  });

  // --- P3-04 / P3-05: предпросмотр генерации -----------------------------

  ParsedDocument document() {
    const String text =
        'Трёхфазная цепь — совокупность трёх однофазных электрических цепей, '
        'в которых действуют три синусоидальные ЭДС одинаковой частоты и '
        'амплитуды, сдвинутые по фазе друг относительно друга на 120 градусов.';
    return ParsedDocument(
      format: DocumentFormat.txt,
      fileName: 'Лекция.txt',
      text: text,
      sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
    );
  }

  GenerationRunRequest previewRequest({required bool withMaterials}) {
    return GenerationRunRequest(
      documents: withMaterials
          ? <ParsedDocument>[document()]
          : const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  GenerationRunResult previewResult(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 1200,
      estimatedTokens: 1100,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  /// Карточка в форме production-нормализатора `CardContentValidator`:
  /// `source_excerpt` проверен по материалу, `quote_ref` не заполняется.
  GeneratedCard productionCard({
    required String front,
    required String back,
    String? sourceExcerpt,
  }) {
    return GeneratedCard(
      front: front,
      back: back,
      cardType: domain.CardType.basic,
      sourceExcerpt: sourceExcerpt,
      sourceFile: sourceExcerpt == null ? null : 'Лекция.txt',
    );
  }

  Widget previewApp({
    required List<GeneratedCard> cards,
    required bool withMaterials,
  }) {
    return appWithHome(
      overrides: <Override>[
        ...decksOverrides(
          deckRepository: FakeDeckRepository(),
          cardRepository: FakeCardRepository(),
          providerAccountsStore: FakeProviderAccountsStore(
            ProviderAccounts.empty.withAccount(
              testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
            ),
          ),
          apiKeyStore: FakeApiKeyStore(<String, String>{'openai': 'sk-audit'}),
        ),
        documentGatewayProvider.overrideWithValue(gateway),
        generationRunnerProvider.overrideWithValue(runner),
        generationCardStoreProvider.overrideWithValue(
          FakeGenerationCardStore(),
        ),
      ],
      home: GenerationPreviewScreen(
        request: previewRequest(withMaterials: withMaterials),
        result: previewResult(cards),
      ),
    );
  }

  Future<void> pumpPreview(
    WidgetTester tester,
    _Case item, {
    required List<GeneratedCard> cards,
    required bool withMaterials,
  }) async {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      previewApp(cards: cards, withMaterials: withMaterials),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollPreview(WidgetTester tester, Finder finder) async {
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

  const String excerpt =
      'Трёхфазная цепь — совокупность трёх однофазных электрических цепей';

  testWidgets('P3-05 no source mark', (WidgetTester tester) async {
    final _Case item = const _Case('390x844_100', Size(390, 844), 1);
    await pumpPreview(
      tester,
      item,
      withMaterials: true,
      cards: <GeneratedCard>[
        productionCard(
          front: 'Что такое трёхфазная цепь?',
          back: 'Совокупность трёх однофазных электрических цепей.',
          sourceExcerpt: excerpt,
        ),
        productionCard(
          front: 'Что такое линейное напряжение?',
          back: 'Напряжение между двумя линейными проводами.',
        ),
      ],
    );
    await scrollPreview(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-card-0')),
    );
    await _shoot(tester, 'p3-05-preview-mark', 'production_cards_390x844_100');
    _log(
      'p3-05-preview-mark',
      'geometry',
      'R30 NO-SOURCE production cards\n'
          '  card0 mark=${find.byKey(const ValueKey<String>('generation-mark-no-source')).evaluate().length}\n'
          '  card0 why=${find.byKey(const ValueKey<String>('generation-preview-why-0')).evaluate().length}',
    );

    await pumpPreview(
      tester,
      item,
      withMaterials: false,
      cards: <GeneratedCard>[
        productionCard(
          front: 'Что такое трёхфазная цепь?',
          back: 'Совокупность трёх однофазных электрических цепей.',
        ),
      ],
    );
    await _shoot(tester, 'p3-05-preview-mark', 'prompt_only_390x844_100');
  });

  testWidgets('P3-04 add image message', (WidgetTester tester) async {
    final Uint8List png = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
    gateway = FakeDocumentGateway();
    gateway.picked = <PickedDocument>[
      const PickedDocument(
        path: 'C:/tmp/photo.png',
        name: 'photo.png',
        sizeBytes: 68,
      ),
    ];
    gateway.bytesByPath['C:/tmp/photo.png'] = png;
    final _Case item = const _Case('390x844_100', Size(390, 844), 1);
    await pumpPreview(
      tester,
      item,
      withMaterials: true,
      cards: <GeneratedCard>[
        productionCard(
          front: 'Что такое трёхфазная цепь?',
          back: 'Совокупность трёх однофазных электрических цепей.',
          sourceExcerpt: excerpt,
        ),
      ],
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('generation-preview-question-add-0')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _shoot(tester, 'p3-04-preview-message', 'add_image_390x844_100');
    final AppLocalizations l10n = l10nOf(tester);
    _log(
      'p3-04-preview-message',
      'message',
      'R30 ADD-IMAGE message\n'
          '  replaced="${l10n.generationPreviewImageReplaced}" found='
          '${find.text(l10n.generationPreviewImageReplaced).evaluate().length}\n'
          '  added-found='
          '${find.textContaining('Картинка добавлена').evaluate().length}',
    );

    // Замена существующего изображения — то же действие по другой кнопке.
    await tester.tap(
      find.byKey(
        const ValueKey<String>('generation-preview-replace-question-0-0'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await _shoot(tester, 'p3-04-preview-message', 'replace_image_390x844_100');
  });

  // --- P3-07: индикатор горизонтальной прокрутки формулы ------------------

  // --- AUD-18-04: KPI главной --------------------------------------------

  List<Override> homeOverrides() => <Override>[
    ...decksOverrides(
      deckRepository: FakeDeckRepository(summaries: auditSummaries()),
      statisticsRepository: FakeStatisticsRepository(),
    ),
  ];

  testWidgets('AUD-18-04 home kpi', (WidgetTester tester) async {
    for (final _Case item in <_Case>[
      const _Case('360x800_100', Size(360, 800), 1),
      const _Case('360x800_130', Size(360, 800), 1.3),
      const _Case('360x800_150', Size(360, 800), 1.5),
      const _Case('320x720_150', Size(320, 720), 1.5),
      const _Case('1280x800_100', Size(1280, 800), 1),
    ]) {
      setView(tester, logicalSize: item.size, textScale: item.scale);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        appWithAppRouter(overrides: homeOverrides(), initialLocation: '/'),
      );
      await tester.pumpAndSettle();
      await _shoot(tester, 'aud-18-04-home', item.label);
      // Подписи KPI: ни одно слово не должно быть разорвано по буквам.
      final StringBuffer out = StringBuffer('R30 KPI ${item.human}\n');
      for (final String key in <String>[
        'decks-kpi-total',
        'decks-kpi-studied',
        'decks-kpi-decks',
      ]) {
        final Finder cell = find.byKey(ValueKey<String>(key));
        if (cell.evaluate().isEmpty) {
          out.writeln('  $key: not found');
          continue;
        }
        final Finder text = find.descendant(
          of: cell,
          matching: find.byType(Text),
        );
        final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
          text.last,
        );
        final TextSpan span = paragraph.text as TextSpan;
        final String value = span.text ?? '';
        final List<TextBox> boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: value.length),
        );
        final double painted = boxes.isEmpty
            ? 0
            : boxes.map((TextBox box) => box.right).reduce(math.max);
        out.writeln(
          '  $key: cell=${tester.getSize(cell.first).width.toStringAsFixed(1)} '
          'box=${paragraph.size.width.toStringAsFixed(1)} '
          'painted=${painted.toStringAsFixed(1)} "$value"',
        );
      }
      _log('aud-18-04-home', 'geometry', out.toString().trimRight());
    }
  });

  // --- Сверка REDESIGN-26 со Stitch --------------------------------------

  testWidgets('R26 stitch deltas', (WidgetTester tester) async {
    for (final _Case item in <_Case>[
      const _Case('360x800_100', Size(360, 800), 1),
      const _Case('360x800_120', Size(360, 800), 1.2),
      const _Case('360x800_130', Size(360, 800), 1.3),
      const _Case('320x720_150', Size(320, 720), 1.5),
      const _Case('1280x800_100', Size(1280, 800), 1),
    ]) {
      setView(tester, logicalSize: item.size, textScale: item.scale);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        appWithAppRouter(overrides: homeOverrides(), initialLocation: '/'),
      );
      await tester.pumpAndSettle();
      await _shoot(tester, 'r26-stitch', item.label);
      final Finder due = find.byKey(const ValueKey<String>('decks-kpi-due'));
      final Finder total = find.byKey(
        const ValueKey<String>('decks-kpi-total'),
      );
      final Finder add = find.byKey(const ValueKey<String>('decks-new-deck'));
      final Finder firstCard = find.byWidgetPredicate((Widget widget) {
        final Key? key = widget.key;
        return key is ValueKey<String> && key.value.startsWith('deck-card-');
      });
      final StringBuffer out = StringBuffer('R30 GEOMETRY ${item.human}\n');
      for (final (String name, Finder finder) in <(String, Finder)>[
        ('due-block', due),
        ('kpi-total', total),
        ('add-button', add),
        ('first-card', firstCard),
      ]) {
        if (finder.evaluate().isEmpty) {
          out.writeln('  $name: not found');
          continue;
        }
        final List<Rect> rects = <Rect>[
          for (int i = 0; i < finder.evaluate().length; i++)
            tester.getRect(finder.at(i)),
        ];
        final Rect rect = rects.reduce(
          (Rect a, Rect b) => a.top <= b.top ? (a.left <= b.left ? a : b) : b,
        );
        out.writeln(
          '  $name: (${rect.left.toStringAsFixed(0)},'
          '${rect.top.toStringAsFixed(0)})-'
          '(${rect.right.toStringAsFixed(0)},'
          '${rect.bottom.toStringAsFixed(0)}) '
          '${rect.width.toStringAsFixed(1)}×'
          '${rect.height.toStringAsFixed(1)}',
        );
      }
      // Капс-подписи: размеры и выход за пределы блока due.
      for (final Element element
          in find.descendant(of: due, matching: find.byType(Text)).evaluate()) {
        final RenderParagraph paragraph =
            element.renderObject! as RenderParagraph;
        final TextSpan span = paragraph.text as TextSpan;
        final String value = span.text ?? '';
        final List<TextBox> boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: value.length),
        );
        final double painted = boxes.isEmpty
            ? 0
            : boxes.map((TextBox box) => box.right).reduce(math.max);
        out.writeln(
          '  due-label "$value": '
          'size=${span.style?.fontSize?.toStringAsFixed(1)} '
          'box=${paragraph.size.width.toStringAsFixed(1)} '
          'painted=${painted.toStringAsFixed(1)}',
        );
      }
      _log('r26-stitch', 'geometry', out.toString().trimRight());
    }
  });
}
