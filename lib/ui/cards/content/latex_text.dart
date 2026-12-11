import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/cards/latex_markup.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/latex_formula_parts.dart';
import 'package:tezo/ui/cards/content/math_formula_view.dart';

/// Нативный LaTeX-рендер с последовательным раскрытием формул.
class LatexText extends StatefulWidget {
  const LatexText({required this.source, required this.revealed, super.key});

  final String source;
  final bool revealed;

  @override
  State<LatexText> createState() => _LatexTextState();
}

class _LatexTextState extends State<LatexText> {
  int _visibleFormulas = 1;

  @override
  void didUpdateWidget(LatexText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        (oldWidget.revealed && !widget.revealed)) {
      _visibleFormulas = 1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextStyle baseStyle = DefaultTextStyle.of(context).style;
    final markup = LatexMarkup.parse(widget.source);
    if (markup.hasUnclosedDelimiter) return _fallback(context);
    if (!markup.hasFormulas) {
      // Экранированный `\$` возвращается в текст без слэша (fix-gen, Д4).
      return Text(
        markup.segments.map((LatexSegment segment) => segment.value).join(),
      );
    }
    for (final segment in markup.segments.where((item) => item.isFormula)) {
      if (!_isParsable(segment.value)) return _fallback(context);
    }

    final formulaCount = markup.segments.where((item) => item.isFormula).length;
    final visibleCount = widget.revealed
        ? formulaCount
        : _visibleFormulas.clamp(1, formulaCount);
    final children = <Widget>[];
    var formulaIndex = 0;
    final inline = <InlineSpan>[];

    void flushInline() {
      if (inline.isEmpty) return;
      children.add(Text.rich(TextSpan(children: List<InlineSpan>.of(inline))));
      inline.clear();
    }

    for (final segment in markup.segments) {
      if (!segment.isFormula) {
        inline.add(TextSpan(text: segment.value));
        continue;
      }
      formulaIndex++;
      if (formulaIndex > visibleCount) {
        inline.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Text(
              AppLocalizations.of(context).clozeHiddenAnswer,
              key: ValueKey<String>('latex-hidden-$formulaIndex'),
            ),
          ),
        );
        continue;
      }
      final math = Math.tex(
        segment.value,
        mathStyle: segment.kind == LatexSegmentKind.displayFormula
            ? MathStyle.display
            : MathStyle.text,
        textStyle: baseStyle,
        onErrorFallback: (error) => Text(widget.source, style: baseStyle),
      );
      final Widget formula = _formulaWithCyrillicText(
        context,
        segment,
        baseStyle,
        math,
      );
      if (segment.kind == LatexSegmentKind.displayFormula) {
        flushInline();
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            // AUD-18-02: display-формула вписывается/прокручивается локально,
            // а не обрезается правым краем карточки.
            child: MathFormulaView(child: formula),
          ),
        );
      } else {
        inline.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            // AUD-18-02: inline-формула получает ту же адаптацию; внутри
            // `Text.rich` Flutter сам масштабирует WidgetSpan на кегль.
            child: MathFormulaView(child: formula),
          ),
        );
      }
    }
    flushInline();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        ...children,
        if (!widget.revealed && visibleCount < formulaCount)
          TextButton(
            key: const ValueKey<String>('latex-next-step'),
            onPressed: () => setState(() => _visibleFormulas++),
            child: Text(AppLocalizations.of(context).latexNextStep),
          ),
      ],
    );
  }

  bool _isParsable(String expression) {
    for (final LatexFormulaPart part in splitLatexFormulaText(expression)) {
      if (!part.isMath) continue;
      try {
        if (Math.tex(part.value).parseError != null) return false;
      } on Object {
        return false;
      }
    }
    return true;
  }

  /// Формула с кириллическим текстом внутри (`\text{…}`) собирается из частей.
  ///
  /// KaTeX-шрифты не содержат кириллицы, поэтому `$\text{площадь}=\pi r^2$`
  /// рисовал «□□□□□». Текст вынимается из формулы и рисуется обычным `Text`
  /// (кегль и цвет карточки те же), математика остаётся у [Math.tex]. Формула,
  /// состоящая **только** из текста (`$\text{Да}$`), рендерится как обычный
  /// текст — иначе она осталась бы «квадратиками».
  Widget _formulaWithCyrillicText(
    BuildContext context,
    LatexSegment segment,
    TextStyle baseStyle,
    Math math,
  ) {
    final List<LatexFormulaPart> parts = splitLatexFormulaText(segment.value);
    if (parts.length == 1) {
      final LatexFormulaPart only = parts.single;
      return only.isMath
          ? math
          : Text(only.value, style: latexTextPartStyle(context, baseStyle));
    }
    final MathStyle mathStyle = segment.kind == LatexSegmentKind.displayFormula
        ? MathStyle.display
        : MathStyle.text;
    final TextStyle textStyle = latexTextPartStyle(context, baseStyle);
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 2,
      runSpacing: 2,
      children: <Widget>[
        for (final LatexFormulaPart part in parts)
          if (part.isMath)
            Math.tex(
              part.value,
              mathStyle: mathStyle,
              textStyle: baseStyle,
              onErrorFallback: (Object error) =>
                  Text(part.value, style: textStyle),
            )
          else
            Text(part.value, style: textStyle),
      ],
    );
  }

  Widget _fallback(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Text(widget.source, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(
        AppLocalizations.of(context).generationIssueLatexBroken,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
        textAlign: TextAlign.center,
      ),
    ],
  );
}

/// Содержит ли текст сломанную/неполную LaTeX-разметку.
///
/// Нужен там, где карточку показывают до сохранения (предпросмотр генерации):
/// [`LatexText`] на повреждённой формуле переходит в текстовый fallback, и
/// пользователь должен понимать, что увидит то же самое после импорта.
///
/// Считается по тому же разбору ([LatexMarkup.parse] + `Math.tex`), что и
/// рендер: незакрытый разделитель `$…$`/`\[…\]` или неразбираемое выражение.
bool hasBrokenLatex(String source) {
  final LatexMarkup markup = LatexMarkup.parse(source);
  if (markup.hasUnclosedDelimiter) return true;
  for (final LatexSegment segment in markup.segments) {
    if (!segment.isFormula) continue;
    for (final LatexFormulaPart part in splitLatexFormulaText(segment.value)) {
      if (!part.isMath) continue;
      try {
        if (Math.tex(part.value).parseError != null) return true;
      } on Object {
        return true;
      }
    }
  }
  return false;
}
