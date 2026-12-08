// CF-07 spike: реальные Flutter-рендеры матрицы (golden PNG).
//
//   fvm flutter test tool/cf07_spike/render_test.dart --no-pub \
//       --update-goldens --tags golden
//
// PNG: Redesign/audit/final/cf07/screenshots/.
@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart';

import '../../test/helpers/decks_fakes.dart';
import 'hyphenating_text_prototype.dart';
import 'soft_hyphenator_prototype.dart';
import 'spike_content.dart';
import 'spike_support.dart';

const Color _muted = Color(0xFF7A7F8A);
const Color _card = Color(0xFFFFFFFF);
const Color _canvas = Color(0xFFF6F7F9);
const Color _rule = Color(0xFFE3E6EB);

Widget _app({
  required double window,
  required double height,
  required double scale,
  required Widget child,
}) {
  return MaterialApp(
    locale: const Locale('ru'),
    supportedLocales: const <Locale>[Locale('ru')],
    localizationsDelegates: <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: Scaffold(
      backgroundColor: _canvas,
      body: MediaQuery(
        data: const MediaQueryData(size: Size(800, 1400))
            .copyWith(textScaler: TextScaler.linear(scale)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(width: window, height: height, child: child),
          ),
        ),
      ),
    ),
  );
}

/// Панель карточки: 20 px полей, как `ClassicStudyCard`.
Widget _cardPanel({
  required double cardWidth,
  required String title,
  required Widget child,
}) {
  return Container(
    width: cardWidth,
    padding: const EdgeInsets.all(20),
    color: _card,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          title,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 11,
            height: 16 / 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            color: _muted,
          ),
        ),
        const SizedBox(height: 6),
        // ClipRect эмулирует viewport `SingleChildScrollView` в карточке:
        // текст не может выйти за текстовую колонку.
        ClipRect(child: child),
        const SizedBox(height: 18),
        const Divider(color: _rule, height: 1),
        const SizedBox(height: 18),
      ],
    ),
  );
}

Widget _plain(
  String text,
  TextStyle style, {
  TextAlign align = TextAlign.start,
}) => Text(text, style: style, textAlign: align);

Widget _softOnly(
  String text,
  TextStyle style, {
  TextAlign align = TextAlign.start,
}) => Text(insertSoftHyphens(text), style: style, textAlign: align);

Widget _painter(
  String text,
  TextStyle style, {
  TextAlign align = TextAlign.start,
  bool drawTight = true,
}) => HyphenatingText(
  text: text,
  style: style,
  textAlign: align,
  drawTight: drawTight,
);

Widget _reserved(String text, TextStyle style) =>
    HyphenatingTextReserved(text: text, style: style);

const String _word = 'высокотемпературная';
const String _paragraph =
    'Трёхфазная цепь — это совокупность трёх однофазных электрических цепей, '
    'в которых действуют три синусоидальные ЭДС одинаковой частоты и амплитуды, '
    'сдвинутые по фазе на 120 градусов.';

TextStyle _dashStyle(String family) => spikeStyleFor(family);

Widget _matrixStrip({
  required double cardWidth,
  required double scale,
  required TextStyle style,
  required bool includeSoftOnly,
  required bool includeReserved,
}) {
  final List<Widget> panels = <Widget>[
    _cardPanel(
      cardWidth: cardWidth,
      title: 'ИСХОДНО — без мягких переносов',
      child: _plain('$_word\n\n$_paragraph', style),
    ),
    if (includeSoftOnly)
      _cardPanel(
        cardWidth: cardWidth,
        title: 'U+00AD БЕЗ PAINTER — перенос есть, дефиса нет',
        child: _softOnly('$_word\n\n$_paragraph', style),
      ),
    _cardPanel(
      cardWidth: cardWidth,
      title: 'U+00AD + PAINTER — дефис в конце строки',
      child: _painter('$_word\n\n$_paragraph', style),
    ),
    if (includeReserved)
      _cardPanel(
        cardWidth: cardWidth,
        title: 'U+00AD + PAINTER + РЕЗЕРВ — дефис не обрезается',
        child: _reserved('$_word\n\n$_paragraph', style),
      ),
  ];
  return Column(mainAxisSize: MainAxisSize.min, children: panels);
}

void main() {
  setUpAll(() => loadSpikeFonts(katex: true));

  for (final double scale in <double>[1, 1.3, 1.5]) {
    for (final double window in <double>[320, 360, 390, 430, 800]) {
      testWidgets('matrix ${window.toInt()} @ ${(scale * 100).round()} %', (
        WidgetTester tester,
      ) async {
        final double height = scale >= 1.5
            ? 3000
            : (scale >= 1.3 ? 2600 : 2200);
        setView(
          tester,
          logicalSize: Size(window, height),
          textScale: scale,
          dpr: 1,
        );
        await tester.pumpWidget(
          _app(
            window: window,
            height: height,
            scale: scale,
            child: SingleChildScrollView(
              child: _matrixStrip(
                cardWidth: window - 40,
                scale: scale,
                style: _dashStyle('Manrope'),
                includeSoftOnly: false,
                includeReserved: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await shoot(
          tester,
          'matrix',
          'w${window.toInt()}_s${(scale * 100).round()}',
        );
      });
    }
  }

  for (final double scale in <double>[1, 1.3, 1.5]) {
    for (final double window in <double>[320, 360, 390, 430, 800]) {
      testWidgets(
        'word compare ${window.toInt()} @ ${(scale * 100).round()} %',
        (WidgetTester tester) async {
          final double height = 1100;
          setView(
            tester,
            logicalSize: Size(window, height),
            textScale: scale,
            dpr: 2,
          );
          final TextStyle style = _dashStyle('Manrope');
          await tester.pumpWidget(
            _app(
              window: window,
              height: height,
              scale: scale,
              child: Column(
                children: <Widget>[
                  _cardPanel(
                    cardWidth: window - 40,
                    title: 'ИСХОДНО',
                    child: _plain(_word, style),
                  ),
                  _cardPanel(
                    cardWidth: window - 40,
                    title: 'U+00AD БЕЗ PAINTER',
                    child: _softOnly(_word, style),
                  ),
                  _cardPanel(
                    cardWidth: window - 40,
                    title: 'U+00AD + PAINTER',
                    child: _painter(_word, style),
                  ),
                ],
              ),
            ),
          );
          await tester.pumpAndSettle();
          await shoot(
            tester,
            'compare',
            'word_w${window.toInt()}_s${(scale * 100).round()}',
          );
        },
      );
    }
  }

  testWidgets('варианты C / C2 и B на 360 @ 150 %', (
    WidgetTester tester,
  ) async {
    const double window = 360;
    const double height = 3200;
    setView(
      tester,
      logicalSize: const Size(window, height),
      textScale: 1.5,
      dpr: 1,
    );
    await tester.pumpWidget(
      _app(
        window: window,
        height: height,
        scale: 1.5,
        child: SingleChildScrollView(
          child: _matrixStrip(
            cardWidth: window - 40,
            scale: 1.5,
            style: _dashStyle('Manrope'),
            includeSoftOnly: true,
            includeReserved: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'variants', 'variants_360_150');
  });

  testWidgets('варианты C / C2 и B на 390 @ 100 %', (
    WidgetTester tester,
  ) async {
    const double window = 390;
    const double height = 2600;
    setView(
      tester,
      logicalSize: const Size(window, height),
      textScale: 1,
      dpr: 1,
    );
    await tester.pumpWidget(
      _app(
        window: window,
        height: height,
        scale: 1,
        child: SingleChildScrollView(
          child: _matrixStrip(
            cardWidth: window - 40,
            scale: 1,
            style: _dashStyle('Manrope'),
            includeSoftOnly: true,
            includeReserved: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'variants', 'variants_390_100');
  });

  for (final String family in <String>['Manrope', 'Inter', 'OpenDyslexic']) {
    for (final double scale in <double>[1, 1.5]) {
      testWidgets('шрифт $family @ ${(scale * 100).round()} %', (
        WidgetTester tester,
      ) async {
        const double window = 390;
        final double height = scale >= 1.5 ? 2600 : 2000;
        setView(
          tester,
          logicalSize: Size(window, height),
          textScale: scale,
          dpr: 1,
        );
        await tester.pumpWidget(
          _app(
            window: window,
            height: height,
            scale: scale,
            child: SingleChildScrollView(
              child: Column(
                children: <Widget>[
                  _cardPanel(
                    cardWidth: window - 40,
                    title: 'ИСХОДНО — $family',
                    child: _plain('$_word\n\n$_paragraph', _dashStyle(family)),
                  ),
                  _cardPanel(
                    cardWidth: window - 40,
                    title: 'U+00AD + PAINTER — $family',
                    child: _painter(
                      '$_word\n\n$_paragraph',
                      _dashStyle(family),
                    ),
                  ),
                  _cardPanel(
                    cardWidth: window - 40,
                    title: 'U+00AD + PAINTER + РЕЗЕРВ — $family',
                    child: _reserved(
                      '$_word\n\n$_paragraph',
                      _dashStyle(family),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await shoot(
          tester,
          'fonts',
          '${family.toLowerCase()}_s${(scale * 100).round()}',
        );
      });
    }
  }

  // Типы содержимого: 2 настройки × 13 кейсов.
  for (final (String setup, double window, double scale, double height)
      in <(String, double, double, double)>[
        ('390_100', 390, 1, 1400),
        ('360_150', 360, 1.5, 2100),
      ]) {
    for (final SpikeCase item in allCases()) {
      testWidgets('content ${item.id} $setup', (WidgetTester tester) async {
        setView(
          tester,
          logicalSize: Size(window, height),
          textScale: scale,
          dpr: 1,
        );
        final TextStyle style = spikeStyleFor('Manrope');
        final Widget baseline;
        final Widget hyphenated;
        if (item.kind == SpikeContentKind.latex ||
            item.kind == SpikeContentKind.cloze) {
          // Реальные компоненты приложения: LaTeX/Cloze не участвуют в
          // переносе, показываем, что их рендер не меняется.
          baseline = _cardPanel(
            cardWidth: window - 40,
            title: 'СТАЛО — ${item.title} (реальный CardContentView)',
            child: _RealCard(item: item, scale: scale),
          );
          hyphenated = const SizedBox.shrink();
          await tester.pumpWidget(
            _app(
              window: window,
              height: height,
              scale: scale,
              child: SingleChildScrollView(child: baseline),
            ),
          );
          await tester.pumpAndSettle();
          await shoot(tester, 'content', '${item.id}_$setup');
          return;
        }
        if (item.kind == SpikeContentKind.rich) {
          final InlineSpan span = _emphasisSpan();
          baseline = _cardPanel(
            cardWidth: window - 40,
            title: 'ИСХОДНО — ${item.title}',
            child: DefaultTextStyle(
              style: style,
              textAlign: TextAlign.start,
              child: Text.rich(span),
            ),
          );
          hyphenated = _cardPanel(
            cardWidth: window - 40,
            title: 'U+00AD + PAINTER — ${item.title}',
            child: DefaultTextStyle(
              style: style,
              textAlign: TextAlign.start,
              child: HyphenatingSpanText(span: span),
            ),
          );
        } else {
          baseline = _cardPanel(
            cardWidth: window - 40,
            title: 'ИСХОДНО — ${item.title}',
            child: _plain(item.text, style),
          );
          hyphenated = _cardPanel(
            cardWidth: window - 40,
            title: 'U+00AD + PAINTER — ${item.title}',
            child: _painter(item.text, style),
          );
        }
        await tester.pumpWidget(
          _app(
            window: window,
            height: height,
            scale: scale,
            child: SingleChildScrollView(
              child: Column(children: <Widget>[baseline, hyphenated]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await shoot(tester, 'content', '${item.id}_$setup');
      });
    }
  }

  // Реальная карточка Classic (ClassicStudyCard) — исходное поведение.
  for (final (String name, double window, double scale)
      in <(String, double, double)>[
        ('classic_390_100', 390, 1),
        ('classic_360_150', 360, 1.5),
      ]) {
    for (final bool revealed in <bool>[false, true]) {
      testWidgets('real classic ${name}_${revealed ? 'answer' : 'question'}', (
        WidgetTester tester,
      ) async {
        setView(
          tester,
          logicalSize: Size(window, 844),
          textScale: scale,
          dpr: 1,
        );
        await tester.pumpWidget(
          _app(
            window: window,
            height: 844,
            scale: scale,
            child: _RealClassicCard(
              window: window,
              scale: scale,
              revealed: revealed,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await shoot(
          tester,
          'real',
          '${name}_${revealed ? 'answer' : 'question'}',
        );
      });
    }
  }
}

InlineSpan _emphasisSpan() {
  final List<InlineSpan> spans = <InlineSpan>[];
  for (final (String text, bool bold, bool italic) in kEmphasisSpans) {
    spans.add(
      TextSpan(
        text: text,
        style: TextStyle(
          fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
          fontStyle: italic ? FontStyle.italic : FontStyle.normal,
        ),
      ),
    );
  }
  return TextSpan(children: spans);
}

/// Реальный `CardContentView` (LaTeX/cloze) в стилях вопроса карточки.
class _RealCard extends StatelessWidget {
  const _RealCard({required this.item, required this.scale});

  final SpikeCase item;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final bool cloze = item.kind == SpikeContentKind.cloze;
    return DefaultTextStyle(
      style: spikeStyleFor('Manrope'),
      textAlign: TextAlign.start,
      child: CardContentView(
        card: item.card!,
        side: item.card!.front,
        revealed: false,
        faceKey: const ValueKey<String>('spike-face'),
        questionStyle: spikeStyleFor('Manrope'),
        answerStyle: spikeStyleFor('Inter'),
        includeClozeFront: !cloze,
        showAllFormulas: true,
        textAlign: TextAlign.start,
      ),
    );
  }
}

/// Реальная `ClassicStudyCard` в теме приложения (только исходное поведение).
class _RealClassicCard extends StatelessWidget {
  const _RealClassicCard({
    required this.window,
    required this.scale,
    this.revealed = false,
  });

  final double window;
  final double scale;
  final bool revealed;

  @override
  Widget build(BuildContext context) {
    final domain.Card card = makeCard(
      id: 'classic-1',
      deckId: 'deck-1',
      front: _word,
      back:
          'Сверхпроводимость — свойство некоторых материалов обладать строго '
          'нулевым электрическим сопротивлением при достижении температуры '
          'ниже критической.',
      cardType: domain.CardType.basic,
    );
    return _ClassicCardHost(
      card: card,
      width: window - 40,
      height: 500,
      revealed: revealed,
    );
  }
}

/// Карточка `ClassicStudyCard` с контроллером прокрутки.
class _ClassicCardHost extends StatefulWidget {
  const _ClassicCardHost({
    required this.card,
    required this.width,
    required this.height,
    this.revealed = false,
  });

  final domain.Card card;
  final double width;
  final double height;
  final bool revealed;

  @override
  State<_ClassicCardHost> createState() => _ClassicCardHostState();
}

class _ClassicCardHostState extends State<_ClassicCardHost> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ClassicStudyCard(
        card: widget.card,
        width: widget.width,
        height: widget.height,
        revealed: widget.revealed,
        onTap: () {},
        scrollController: _controller,
      ),
    );
  }
}
