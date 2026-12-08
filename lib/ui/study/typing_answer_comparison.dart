/// Сравнение ответа пользователя с правильным (REDESIGN-17, Wave 3, TY-02).
///
/// Аудит Study-режимов: посимвольный diff в одну строку смешивал введённый и
/// ожидаемый ответ в одно слово (`определневерниео`) с зачёркиванием и
/// подчёркиванием — прочитать нельзя ни на 390 × 844 / 100 %, ни на
/// 360 × 800 / 150 %. Здесь две подписанные строки:
///
///  - «Ваш ответ» — нормализованный ввод; лишние символы зачёркнуты, а
///    недостающие в эту строку не попадают (они видны в правильном ответе
///    строкой ниже, поэтому ввод читается как ввод);
///  - «Правильный ответ» — ожидаемый ответ через общий рендер `CardText`
///    (LaTeX/cloze), без обрезки.
///
/// Матчер (`matchCardAnswer`, `buildAnswerDiff`) не меняется: виджет только
/// перекладывает уже посчитанный `AnswerMatch` в читаемую форму.
library;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/study/answer_matcher.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_text.dart';
import 'package:tezo/ui/cards/content/latex_spans.dart';
import 'package:tezo/ui/theme/app_typography.dart';

/// Две подписанные строки «Ваш ответ» / «Правильный ответ».
class TypingAnswerComparison extends StatelessWidget {
  /// Создаёт сравнение для результата [match].
  const TypingAnswerComparison({
    required this.match,
    this.gaveUp = false,
    this.labelStyle,
    this.valueStyle,
    super.key,
  });

  /// Результат сравнения ввода с ответом карточки.
  final AnswerMatch match;

  /// Пользователь нажал «Показать ответ» — ввода не было.
  final bool gaveUp;

  /// Стиль подписей строк; `null` — производный от `DefaultTextStyle`.
  final TextStyle? labelStyle;

  /// Стиль значений строк; `null` — `DefaultTextStyle` панели.
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Color? color =
        valueStyle?.color ?? DefaultTextStyle.of(context).style.color;
    // Значение — тот же кегль, что у текста задачи Study (17/26, Inter): ответ
    // читается как ответ, а не как подпись. Подпись — токен надзаголовка Study
    // (13/18, Inter 700): две строки различимы и не сливаются в один абзац.
    final TextStyle base =
        valueStyle ?? AppTypography.studyTaskBody(context, color: color);
    final TextStyle label =
        labelStyle ??
        AppTypography.studyLabel(context, color: color?.withValues(alpha: 0.9));
    final Color separator =
        color?.withValues(alpha: 0.24) ??
        Theme.of(context).colorScheme.outlineVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          l10n.typingYourAnswer,
          key: const ValueKey<String>('typing-your-answer-label'),
          style: label,
        ),
        const SizedBox(height: 2),
        KeyedSubtree(
          key: const ValueKey<String>('typing-your-answer'),
          child: _userAnswer(context, base),
        ),
        const SizedBox(height: 10),
        Divider(height: 1, thickness: 1, color: separator),
        const SizedBox(height: 10),
        Text(
          l10n.studyCorrectAnswerLabel,
          key: const ValueKey<String>('typing-expected-label'),
          style: label,
        ),
        const SizedBox(height: 2),
        CardText(
          key: const ValueKey<String>('typing-expected'),
          source: match.expected,
          style: base,
        ),
      ],
    );
  }

  /// Строка «Ваш ответ»: diff ввода, «Ответ не введён» при сдаче.
  Widget _userAnswer(BuildContext context, TextStyle base) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    if (gaveUp || match.normalizedInput.isEmpty) {
      return Text(l10n.typingAnswerNotGiven, style: base);
    }
    if (match.diff.isEmpty) {
      return Text(match.normalizedInput, style: base);
    }
    // Только пользовательская сторона: недостающее относится к правильному
    // ответу и живёт отдельной строкой.
    final List<AnswerDiffOp> userOps = match.diff
        .where((AnswerDiffOp op) => op.kind != AnswerDiffKind.missing)
        .toList(growable: false);
    if (userOps.isEmpty) {
      return Text(match.normalizedInput, style: base);
    }
    return AnswerDiffView(diff: userOps, baseStyle: base);
  }
}

/// Diff ответа: лишнее зачёркнуто, недостающее подчёркнуто.
///
/// Фрагменты идут через тот же LaTeX-рендер, что и остальной текст режима
/// (7.17): готовая формула во фрагменте показывается `Math`, а обрывок
/// (разделитель попал внутрь фрагмента) остаётся текстом, а не падает.
///
/// В сравнении «Ваш ответ»/«Правильный ответ» виджет получает только
/// пользовательскую сторону (`equal` + `extra`): недостающие символы относятся
/// к правильному ответу и показаны отдельной строкой, иначе получается
/// нечитаемое `определневерниео` (TY-02).
class AnswerDiffView extends StatelessWidget {
  /// Создаёт diff-строку.
  const AnswerDiffView({required this.diff, this.baseStyle, super.key});

  /// Посимвольный diff правильного ответа и ввода.
  final List<AnswerDiffOp> diff;

  /// Базовый стиль строки.
  final TextStyle? baseStyle;

  @override
  Widget build(BuildContext context) {
    final List<InlineSpan> spans = <InlineSpan>[];
    for (final AnswerDiffOp op in diff) {
      // Цвета не вводятся заново: подсветка наследует тон панели результата
      // (`feedback*Foreground`), поэтому контраст сохраняется на всех тонах.
      final TextStyle? style = switch (op.kind) {
        AnswerDiffKind.equal => baseStyle,
        AnswerDiffKind.extra => baseStyle?.copyWith(
          decoration: TextDecoration.lineThrough,
          decorationColor: baseStyle?.color,
          decorationThickness: 2,
          color: baseStyle?.color?.withValues(alpha: 0.72),
        ),
        AnswerDiffKind.missing => baseStyle?.copyWith(
          decoration: TextDecoration.underline,
          decorationColor: baseStyle?.color,
          fontWeight: FontWeight.w700,
        ),
      };
      spans.addAll(
        latexTextSpans(context, op.text, style: style, formulaStyle: style),
      );
    }
    return Text.rich(
      TextSpan(children: spans),
      key: const ValueKey<String>('typing-diff'),
    );
  }
}
