import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/cards/latex_markup.dart';
import 'package:tezo/ui/cards/content/latex_formula_parts.dart';
import 'package:tezo/ui/cards/content/math_formula_view.dart';

/// Строит inline-спаны для текста с `$…$`, `$$…$$`, `\(…\)`, `\[…\]`.
///
/// Отличие от [LatexText] (пошаговое раскрытие) и от `CardContentView`: все
/// формулы показываются сразу и остаются внутри одного `Text.rich`. Это нужно
/// кнопкам вариантов, плиткам пар, строке правильного ответа и diff-у (7.17) —
/// там макет задаёт родитель, а не блочная вёрстка карточки.
///
/// Формула, которую `flutter_math_fork` не разбирает, остаётся текстом этого
/// фрагмента (без падения и без сырых `$…$` — разделители уже разобраны).
List<InlineSpan> latexTextSpans(
  BuildContext context,
  String source, {
  TextStyle? style,
  TextStyle? formulaStyle,
}) {
  final LatexMarkup markup = LatexMarkup.parse(source);
  if (!markup.hasFormulas) {
    return <InlineSpan>[TextSpan(text: source, style: style)];
  }
  // Цвет/кегль формулы наследуются от кнопки/плашки, а не от bodyMedium:
  // варианты Теста бывают зелёными и красными. `Math` требует непустые
  // `fontSize` и `color`, поэтому подставляем значения темы явно.
  final ThemeData theme = Theme.of(context);
  final TextStyle effective = DefaultTextStyle.of(context).style
      .merge(theme.textTheme.bodyMedium)
      .merge(formulaStyle ?? style);
  final TextStyle mathStyle = effective.copyWith(
    color: effective.color ?? theme.colorScheme.onSurface,
    fontSize: effective.fontSize ?? 16,
  );
  final List<InlineSpan> spans = <InlineSpan>[];
  final TextStyle textStyle = latexTextPartStyle(context, mathStyle);
  for (final LatexSegment segment in markup.segments) {
    if (!segment.isFormula) {
      spans.add(TextSpan(text: segment.value, style: style));
      continue;
    }
    final List<LatexFormulaPart> parts = splitLatexFormulaText(segment.value);
    // Формула только из текста (`$\text{Да}$`) — обычный текст, а не KaTeX:
    // иначе кириллица рисуется «квадратиками».
    if (parts.length == 1 && !parts.single.isMath) {
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Text(parts.single.value, style: textStyle),
        ),
      );
      continue;
    }
    // Та же политика отказа, что у `LatexText`: если хоть одна математическая
    // часть не разбирается, весь фрагмент показывается текстом. Сырые обрывки
    // формулы в вариантах ответа/Study недопустимы.
    if (parts.any((LatexFormulaPart part) => part.isMath && !_parsable(part))) {
      spans.add(TextSpan(text: segment.value, style: style));
      continue;
    }
    // AUD-18-02: формула вписывается в доступную ширину или получает
    // локальную прокрутку вместо обрезки правым краем. Кириллический текст
    // из `\text{…}` рисуется обычным `Text` — шрифты KaTeX его не содержат.
    final Widget formula = parts.length <= 1
        ? Math.tex(
            segment.value,
            mathStyle: MathStyle.text,
            textStyle: mathStyle,
            onErrorFallback: (Object error) =>
                Text(segment.value, style: style ?? mathStyle),
          )
        : Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            runSpacing: 2,
            children: <Widget>[
              for (final LatexFormulaPart part in parts)
                if (part.isMath)
                  Math.tex(
                    part.value,
                    mathStyle: MathStyle.text,
                    textStyle: mathStyle,
                    onErrorFallback: (Object error) =>
                        Text(part.value, style: textStyle),
                  )
                else
                  Text(part.value, style: textStyle),
            ],
          );
    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: MathFormulaView(child: formula),
      ),
    );
  }
  return spans;
}

/// Разбирается ли математическая часть формулы (`flutter_math_fork`).
bool _parsable(LatexFormulaPart part) {
  try {
    return Math.tex(part.value).parseError == null;
  } on Object {
    return false;
  }
}
