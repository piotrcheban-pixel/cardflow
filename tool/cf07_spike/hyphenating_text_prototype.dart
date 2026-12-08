// CF-07 технический spike: прототип текста с мягкими переносами и видимым
// дефисом на конце строки (вариант C из ADR-предложения).
//
// ЭТО НЕ PRODUCTION-КОД. Один файл, чтобы эксперимент был изолирован.
//
// Идея: в текст вставляются U+00AD (движок сам выбирает место переноса),
// затем `CustomPaint(foregroundPainter:)` поверх `Text` повторно раскладывает
// тот же span и дорисовывает глиф `-` в конце тех строк, где разрыв пришёлся
// на U+00AD внутри слова. Semantics — исходный текст без U+00AD.
import 'package:material_ui/material_ui.dart';

import 'soft_hyphenator_prototype.dart';

/// Одна нарисованная позиция дефиса.
@immutable
class HyphenMark {
  const HyphenMark({
    required this.x,
    required this.top,
    required this.baseline,
    required this.slack,
  });

  /// Левый край дефиса (правый край последнего глифа строки).
  final double x;

  /// Верх глифа дефиса в координатах параграфа (для `canvas.paint`).
  final double top;

  /// Базовая линия строки (для проверок выравнивания).
  final double baseline;

  /// Свободное место до ширины колонки.
  final double slack;

  @override
  String toString() =>
      'HyphenMark(x=${x.toStringAsFixed(2)}, top=${top.toStringAsFixed(2)}, '
      'baseline=${baseline.toStringAsFixed(2)}, slack=${slack.toStringAsFixed(2)})';
}

/// Результат анализа строк для painter-а.
@immutable
class HyphenLayout {
  const HyphenLayout({
    required this.marks,
    required this.tightMarks,
    required this.overhangMax,
    required this.lineCount,
    required this.softBreaks,
    this.overhangs = const <double>[],
    this.dashAdvance = 0,
  });

  static const HyphenLayout empty = HyphenLayout(
    marks: <HyphenMark>[],
    tightMarks: 0,
    overhangMax: 0,
    lineCount: 0,
    softBreaks: 0,
  );

  final List<HyphenMark> marks;

  /// Сколько дефисов не помещается в колонку (slack < advance).
  final int tightMarks;

  /// Максимальный выход дефиса за ширину колонки, px.
  final double overhangMax;

  final int lineCount;
  final int softBreaks;

  /// Выход каждого дефиса за ширину колонки (0, если помещается).
  final List<double> overhangs;

  /// Ширина глифа дефиса в текущем стиле и масштабе.
  final double dashAdvance;

  int get visibleMarks => marks.length;
}

const String _softHyphen = '\u00AD';

/// Ширина глифа дефиса в стиле и масштабе (для резерва под дефис).
double _dashAdvance(TextStyle style, TextScaler textScaler) {
  final TextPainter dash = TextPainter(
    text: TextSpan(text: '-', style: style),
    textDirection: TextDirection.ltr,
    textScaler: textScaler,
    locale: const Locale('ru'),
  )..layout();
  final double width = dash.width;
  dash.dispose();
  return width;
}

/// Кэш расстановки переносов (в spike — статический, чтобы измерить эффект).
final Map<String, String> softHyphenCache = <String, String>{};

/// Раскладывает span и возвращает найденные места для дефиса.
///
/// [drawTight] — рисовать ли дефис, даже если он не помещается в колонку.
/// [dashStyle] — стиль глифа дефиса (обычно эффективный стиль текста).
HyphenLayout analyzeHyphenLayout({
  required InlineSpan span,
  required TextStyle dashStyle,
  required double maxWidth,
  required TextScaler textScaler,
  required TextAlign textAlign,
  required TextDirection textDirection,
  Locale? locale,
  bool applyToLastLine = false,
  double yPadding = 0,
  int? maxLines,
  TextOverflow? overflow,
}) {
  final TextPainter painter = TextPainter(
    text: span,
    textDirection: textDirection,
    textAlign: textAlign,
    textScaler: textScaler,
    locale: locale,
    maxLines: maxLines,
    ellipsis: overflow == TextOverflow.ellipsis ? '\u2026' : null,
  )..layout(maxWidth: maxWidth <= 0 ? 1 : maxWidth);
  final List<LineMetrics> metrics = painter.computeLineMetrics();
  final TextPainter dash = TextPainter(
    text: TextSpan(text: '-', style: dashStyle),
    textDirection: textDirection,
    textScaler: textScaler,
    locale: locale,
  )..layout();
  final double dashAdvance = dash.width;
  final double dashBaseline = dash.computeDistanceToActualBaseline(
    TextBaseline.alphabetic,
  );
  final List<HyphenMark> marks = <HyphenMark>[];
  final List<double> overhangs = <double>[];
  int tightMarks = 0;
  double overhangMax = 0;
  int softBreaks = 0;
  final String plain = span.toPlainText();
  final int lastIndex = metrics.length - 1;
  for (int index = 0; index < metrics.length; index++) {
    if (!applyToLastLine && index == lastIndex) continue;
    final LineMetrics line = metrics[index];
    final double probeY = line.baseline - line.ascent * 0.45;
    final TextPosition position = painter.getPositionForOffset(
      Offset(line.left + 0.5, probeY + yPadding),
    );
    final TextRange range = painter.getLineBoundary(position);
    final bool endsWithSh =
        range.end > range.start &&
        plain.substring(range.end - 1, range.end) == _softHyphen;
    final bool startsWithSh =
        range.end < plain.length &&
        plain.substring(range.end, range.end + 1) == _softHyphen;
    if (!endsWithSh && !startsWithSh) continue;
    final String before = _letterBefore(plain, range.start, range.end);
    final String after = _letterAfter(plain, range.end, range.start);
    if (before.isEmpty || after.isEmpty) continue;
    // Слово должно продолжаться на следующей строке и содержать буквы по обе
    // стороны разрыва — иначе это конец слова/пунктуация.
    if (!_isWordLetter(after)) continue;
    softBreaks++;
    final double x = line.left + line.width;
    final double slack = maxWidth - x;
    final bool fits = slack >= dashAdvance - 0.01;
    double overhang = 0;
    if (!fits) {
      tightMarks++;
      overhang = dashAdvance - slack;
      if (overhang > overhangMax) overhangMax = overhang;
    }
    overhangs.add(overhang);
    marks.add(
      HyphenMark(
        x: x,
        top: line.baseline - dashBaseline,
        baseline: line.baseline,
        slack: slack,
      ),
    );
  }
  painter.dispose();
  dash.dispose();
  return HyphenLayout(
    marks: marks,
    tightMarks: tightMarks,
    overhangMax: overhangMax,
    lineCount: metrics.length,
    softBreaks: softBreaks,
    overhangs: overhangs,
    dashAdvance: dashAdvance,
  );
}

String _letterBefore(String text, int start, int end) {
  for (int index = end - 1; index >= start; index--) {
    final String char = text.substring(index, index + 1);
    if (char == _softHyphen) continue;
    return char;
  }
  return '';
}

String _letterAfter(String text, int end, int start) {
  for (int index = end; index < text.length; index++) {
    final String char = text.substring(index, index + 1);
    if (char == _softHyphen) continue;
    return char;
  }
  return '';
}

bool _isWordLetter(String char) {
  if (char.isEmpty) return false;
  final int code = char.codeUnitAt(0);
  return (code >= 0x0410 && code <= 0x044F) ||
      (code >= 0x0041 && code <= 0x005A) ||
      (code >= 0x0061 && code <= 0x007A);
}

class _HyphenPainter extends CustomPainter {
  _HyphenPainter({
    required this.span,
    required this.dashStyle,
    required this.textAlign,
    required this.textScaler,
    required this.textDirection,
    required this.locale,
    required this.drawTight,
    required this.maxLines,
    required this.overflow,
    required this.onLayout,
    this.layoutWidthDelta = 0,
  });

  final InlineSpan span;
  final TextStyle dashStyle;
  final TextAlign textAlign;
  final TextScaler textScaler;
  final TextDirection textDirection;
  final Locale? locale;
  final bool drawTight;
  final int? maxLines;
  final TextOverflow? overflow;

  /// На сколько ширина раскладки меньше ширины painter-а (резерв под дефис).
  final double layoutWidthDelta;

  /// Колбэк отладки/измерений: вызывается на каждый paint.
  final void Function(HyphenLayout layout, Size size)? onLayout;

  @override
  void paint(Canvas canvas, Size size) {
    if (!span.toPlainText().contains(_softHyphen)) {
      onLayout?.call(HyphenLayout.empty, size);
      return;
    }
    final double layoutWidth = (size.width - layoutWidthDelta).clamp(
      1,
      size.width,
    );
    final HyphenLayout layout = analyzeHyphenLayout(
      span: span,
      dashStyle: dashStyle,
      maxWidth: layoutWidth,
      textScaler: textScaler,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      maxLines: maxLines,
      overflow: overflow,
    );
    onLayout?.call(layout, size);
    if (layout.marks.isEmpty) return;
    final TextPainter dash = TextPainter(
      text: TextSpan(text: '-', style: dashStyle),
      textDirection: textDirection,
      textScaler: textScaler,
      locale: locale,
    )..layout();
    for (final HyphenMark mark in layout.marks) {
      if (!drawTight && mark.slack < dash.width - 0.01) continue;
      dash.paint(canvas, Offset(mark.x, mark.top));
    }
    dash.dispose();
  }

  @override
  bool shouldRepaint(_HyphenPainter oldDelegate) {
    return oldDelegate.span != span ||
        oldDelegate.dashStyle != dashStyle ||
        oldDelegate.textAlign != textAlign ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.textDirection != textDirection ||
        oldDelegate.locale != locale ||
        oldDelegate.drawTight != drawTight ||
        oldDelegate.layoutWidthDelta != layoutWidthDelta;
  }
}

/// Текст с мягкими переносами и видимым дефисом (прототип).
class HyphenatingText extends StatelessWidget {
  const HyphenatingText({
    required this.text,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.hyphenate = true,
    this.drawTight = true,
    this.semanticOverride = true,
    this.onLayout,
    this.rules = const SoftHyphenationRules(),
    super.key,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool hyphenate;

  /// Рисовать дефис, даже если он не помещается в ширину колонки.
  final bool drawTight;

  /// Подменять semantics чистым текстом без U+00AD.
  final bool semanticOverride;

  final void Function(HyphenLayout layout, Size size)? onLayout;
  final SoftHyphenationRules rules;

  @override
  Widget build(BuildContext context) {
    final TextStyle effective = DefaultTextStyle.of(context).style.merge(style);
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final Locale? locale = Localizations.maybeLocaleOf(context);
    final TextAlign resolvedAlign =
        textAlign ?? DefaultTextStyle.of(context).textAlign ?? TextAlign.start;
    final String shown = hyphenate
        ? insertSoftHyphens(text, rules: rules, cache: softHyphenCache)
        : text;
    final TextSpan span = TextSpan(text: shown, style: effective);
    final Widget child = CustomPaint(
      foregroundPainter: text.isEmpty
          ? null
          : _HyphenPainter(
              span: span,
              dashStyle: effective,
              textAlign: resolvedAlign,
              textScaler: scaler,
              textDirection: Directionality.of(context),
              locale: locale,
              drawTight: drawTight,
              maxLines: maxLines,
              overflow: overflow,
              onLayout: onLayout,
            ),
      child: Text(
        shown,
        style: effective,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow ?? TextOverflow.clip,
        textScaler: scaler,
        locale: locale,
      ),
    );
    if (!semanticOverride) return child;
    return Semantics(label: text, excludeSemantics: true, child: child);
  }
}

/// Текст из готового span-дерева (несколько стилей) с переносами.
///
/// [span] не должен содержать `WidgetSpan` (формулы, cloze): `TextPainter`
/// внутри painter-а не умеет раскладывать вложенные виджеты — для таких мест
/// перенос не применяется (см. отчёт).
class HyphenatingSpanText extends StatelessWidget {
  const HyphenatingSpanText({
    required this.span,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.hyphenate = true,
    this.drawTight = true,
    this.semanticOverride = true,
    this.onLayout,
    this.rules = const SoftHyphenationRules(),
    super.key,
  });

  final InlineSpan span;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool hyphenate;
  final bool drawTight;
  final bool semanticOverride;
  final void Function(HyphenLayout layout, Size size)? onLayout;
  final SoftHyphenationRules rules;

  @override
  Widget build(BuildContext context) {
    final TextStyle effective = DefaultTextStyle.of(context).style;
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final Locale? locale = Localizations.maybeLocaleOf(context);
    final InlineSpan? withSh = hyphenate
        ? insertSoftHyphensInSpan(span, rules: rules)
        : span;
    final InlineSpan shown = withSh ?? span;
    final String plain = stripSoftHyphens(shown.toPlainText());
    final TextAlign resolvedAlign =
        textAlign ?? DefaultTextStyle.of(context).textAlign ?? TextAlign.start;
    final Widget child = CustomPaint(
      foregroundPainter: withSh == null
          ? null
          : _HyphenPainter(
              span: shown,
              dashStyle: effective,
              textAlign: resolvedAlign,
              textScaler: scaler,
              textDirection: Directionality.of(context),
              locale: locale,
              drawTight: drawTight,
              maxLines: maxLines,
              overflow: overflow,
              onLayout: onLayout,
            ),
      child: Text.rich(
        shown,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow ?? TextOverflow.clip,
        textScaler: scaler,
        locale: locale,
      ),
    );
    if (!semanticOverride) return child;
    return Semantics(label: plain, excludeSemantics: true, child: child);
  }
}

/// Вариант C2: painter с **резервом места под дефис** справа.
///
/// Текст раскладывается на `gutter` уже колонки, а дефис рисуется в резерве —
/// поэтому он никогда не выходит за границу и не обрезается. Цена — текстовая
/// колонка уже на ширину глифа дефиса (центрированный текст при этом
/// смещается влево на `gutter/2`).
class HyphenatingTextReserved extends StatelessWidget {
  const HyphenatingTextReserved({
    required this.text,
    this.style,
    this.textAlign,
    this.hyphenate = true,
    this.onLayout,
    this.rules = const SoftHyphenationRules(),
    super.key,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final bool hyphenate;
  final void Function(HyphenLayout layout, Size size)? onLayout;
  final SoftHyphenationRules rules;

  @override
  Widget build(BuildContext context) {
    final TextStyle effective = DefaultTextStyle.of(context).style.merge(style);
    final TextScaler scaler = MediaQuery.textScalerOf(context);
    final Locale? locale = Localizations.maybeLocaleOf(context);
    final TextAlign resolvedAlign =
        textAlign ?? DefaultTextStyle.of(context).textAlign ?? TextAlign.start;
    final String shown = hyphenate
        ? insertSoftHyphens(text, rules: rules, cache: softHyphenCache)
        : text;
    final double gutter = _dashAdvance(effective, scaler);
    final TextSpan span = TextSpan(text: shown, style: effective);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 0;
        return SizedBox(
          width: width,
          child: CustomPaint(
            foregroundPainter: _HyphenPainter(
              span: span,
              dashStyle: effective,
              textAlign: resolvedAlign,
              textScaler: scaler,
              textDirection: Directionality.of(context),
              locale: locale,
              drawTight: true,
              maxLines: null,
              overflow: null,
              onLayout: onLayout,
              layoutWidthDelta: gutter,
            ),
            child: Padding(
              padding: EdgeInsets.only(right: gutter),
              child: Text(
                shown,
                style: effective,
                textAlign: textAlign,
                textScaler: scaler,
                locale: locale,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Вставляет мягкие переносы в текстовые узлы span-дерева.
/// Возвращает `null`, если дерево содержит `WidgetSpan` (не поддерживается).
InlineSpan? insertSoftHyphensInSpan(
  InlineSpan span, {
  SoftHyphenationRules rules = const SoftHyphenationRules(),
}) {
  if (span is! TextSpan) return null;
  final List<InlineSpan>? children = span.children;
  if (children != null) {
    final List<InlineSpan> converted = <InlineSpan>[];
    for (final InlineSpan child in children) {
      final InlineSpan? result = insertSoftHyphensInSpan(child, rules: rules);
      if (result == null) return null;
      converted.add(result);
    }
    return TextSpan(
      text: span.text == null
          ? null
          : insertSoftHyphens(span.text!, rules: rules, cache: softHyphenCache),
      children: converted,
      style: span.style,
      recognizer: span.recognizer,
      mouseCursor: span.mouseCursor,
      onEnter: span.onEnter,
      onExit: span.onExit,
      semanticsLabel: span.semanticsLabel,
      semanticsIdentifier: span.semanticsIdentifier,
      locale: span.locale,
      spellOut: span.spellOut,
    );
  }
  return TextSpan(
    text: span.text == null
        ? null
        : insertSoftHyphens(span.text!, rules: rules, cache: softHyphenCache),
    style: span.style,
    recognizer: span.recognizer,
    mouseCursor: span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    semanticsLabel: span.semanticsLabel,
    semanticsIdentifier: span.semanticsIdentifier,
    locale: span.locale,
    spellOut: span.spellOut,
  );
}
