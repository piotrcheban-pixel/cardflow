import 'package:material_ui/material_ui.dart';

/// Часть математического выражения: формула для KaTeX или обычный текст.
///
/// KaTeX-шрифты `flutter_math_fork` (`Main-Regular` и др.) **не содержат
/// кириллицы**: `$\text{площадь} = \pi r^2$` рисовал в карточке «□□□□□» —
/// пустые прямоугольники вместо слова. Это ломало формулы с русским текстом во
/// всех режимах (Классика, Лента, Тренировка, предпросмотр генерации).
///
/// Решение — не второй рендерер, а **разбиение** выражения: кириллический текст
/// из текстовых команд (`\text`, `\textbf`, `\textit`, `\textrm`, `\textsf`,
/// `\mbox`) вынимается из формулы и рисуется обычным `Text` (кегль и цвет
/// наследуются от карточки), а математика остаётся у `Math.tex` (KaTeX).
/// Несколько частей собираются в `Wrap` по центру — формула остаётся читаемой,
/// а слово перестаёт быть «квадратиками».
class LatexFormulaPart {
  /// Математический фрагмент (LaTeX без кириллицы).
  const LatexFormulaPart.math(this.value) : isMath = true;

  /// Текстовый фрагмент (кириллица из `\text{…}`), уже без команды.
  const LatexFormulaPart.text(this.value) : isMath = false;

  /// Содержимое части: LaTeX-выражение или готовый текст.
  final String value;

  /// `true` — часть рендерится `Math.tex`, иначе — обычным `Text`.
  final bool isMath;

  @override
  String toString() => 'LatexFormulaPart(${isMath ? 'math' : 'text'}: $value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LatexFormulaPart &&
          other.isMath == isMath &&
          other.value == value;

  @override
  int get hashCode => Object.hash(isMath, value);
}

/// Текстовые LaTeX-команды, содержимое которых может быть обычным текстом.
const List<String> _textCommands = <String>[
  r'\text',
  r'\textbf',
  r'\textit',
  r'\textrm',
  r'\textsf',
  r'\mbox',
];

/// Есть ли в строке буква вне ASCII (кириллица, греческий текст и т. п.).
bool _hasNonAsciiLetters(String value) {
  for (final int rune in value.runes) {
    if (rune > 0x7F && rune != 0x2013 && rune != 0x2014) return true;
  }
  return false;
}

/// Разбирает [formula] на математические и текстовые части.
///
/// Если кириллицы в текстовых командах нет — возвращает одну математическую
/// часть ровно с исходным выражением (поведение прежних версий). Незакрытая
/// `{` текстовой команды — формула остаётся целой: разбор не должен портить
/// даже повреждённую формулу.
///
/// **Граница разбора — только верхний уровень формулы** (глубина скобок 0).
/// Вырезать `\text{…}` из середины группы нельзя: `$U_{\text{ф}}$` распался бы
/// на `U_{`, `ф`, `}` — куски, каждый из которых невалиден, и вся формула
/// уходила бы в текстовый fallback. Производственные формулы как раз такие
/// (`U_{\text{ф}}`, `G_{\text{ф}} = \frac{A_{\text{ок}}}{R_{\text{и}}}`),
/// поэтому вложенный текст остаётся в формуле (поведение до этой итерации:
/// KaTeX рисует такие слова без глифов — см. L312 в KNOWN_LIMITATIONS).
List<LatexFormulaPart> splitLatexFormulaText(String formula) {
  if (formula.isEmpty) return const <LatexFormulaPart>[];
  final List<LatexFormulaPart> parts = <LatexFormulaPart>[];
  final StringBuffer math = StringBuffer();
  var index = 0;
  var depth = 0;
  var split = false;

  void flushMath() {
    final String value = math.toString().trim();
    if (value.isNotEmpty) parts.add(LatexFormulaPart.math(value));
    math.clear();
  }

  while (index < formula.length) {
    final String char = formula[index];
    if (char == r'\' && index + 1 < formula.length) {
      // Экранированный символ — не разделитель скобок и не команда.
      if (depth == 0) {
        final _TextCommandMatch? match = _matchTextCommand(formula, index);
        if (match != null) {
          final int contentEnd = _closingBrace(formula, match.contentStart);
          if (contentEnd < 0) {
            // Повреждённая формула: не выдумываем структуру.
            return <LatexFormulaPart>[LatexFormulaPart.math(formula)];
          }
          final String content = formula.substring(
            match.contentStart,
            contentEnd,
          );
          if (_hasNonAsciiLetters(content)) {
            split = true;
            flushMath();
            parts.add(LatexFormulaPart.text(_unescapeText(content)));
            index = contentEnd + 1;
            continue;
          }
          math.write(formula.substring(index, contentEnd + 1));
          index = contentEnd + 1;
          continue;
        }
      }
      math.write(char);
      if (index + 1 < formula.length) math.write(formula[index + 1]);
      index += 2;
      continue;
    }
    if (char == '{') depth++;
    if (char == '}' && depth > 0) depth--;
    math.write(char);
    index++;
  }
  if (!split) return <LatexFormulaPart>[LatexFormulaPart.math(formula)];
  flushMath();
  return List<LatexFormulaPart>.unmodifiable(parts);
}

/// Совпадение текстовой команды в позиции [index] (`\text{` и подобные).
_TextCommandMatch? _matchTextCommand(String formula, int index) {
  if (formula.codeUnitAt(index) != 0x5C) return null; // '\'
  for (final String command in _textCommands) {
    if (!formula.startsWith(command, index)) continue;
    final int brace = index + command.length;
    // `\text` — префикс `\textbf`/`\textit`: без `{` сразу после имени команда
    // не совпала, проверяем следующую, а не сдаёмся.
    if (brace >= formula.length || formula[brace] != '{') continue;
    return _TextCommandMatch(contentStart: brace + 1);
  }
  return null;
}

/// Позиция закрывающей `}` для группы, открытой перед [start]; `-1` — нет.
int _closingBrace(String formula, int start) {
  var depth = 1;
  var index = start;
  while (index < formula.length) {
    final String char = formula[index];
    if (char == r'\' && index + 1 < formula.length) {
      // Экранированная скобка не участвует в счёте вложенности.
      index += 2;
      continue;
    }
    if (char == '{') depth++;
    if (char == '}') {
      depth--;
      if (depth == 0) return index;
    }
    index++;
  }
  return -1;
}

/// Текст из `\text{…}`: экранированные `\{`, `\}`, `\$` возвращаются символами,
/// вложенная текстовая команда (`\text{\textbf{сила}}`) разворачивается в слово.
String _unescapeText(String value) {
  var text = value;
  // Вложенные текстовые команды: пользователь должен видеть слово, а не LaTeX.
  final RegExp nested = RegExp(
    r'\\(?:text|textbf|textit|textrm|textsf|mbox)\{([^{}]*)\}',
  );
  for (var round = 0; round < 4; round++) {
    if (!nested.hasMatch(text)) break;
    text = text.replaceAllMapped(nested, (Match match) => match.group(1) ?? '');
  }
  return text
      .replaceAll(r'\{', '{')
      .replaceAll(r'\}', '}')
      .replaceAll(r'\$', r'$')
      .replaceAll(r'\&', '&')
      .replaceAll(r'\%', '%')
      .replaceAll(r'\_', '_');
}

/// Текстовая часть в стиле карточки.
///
/// Кегль формулы в KaTeX считается от `textStyle.fontSize`; текстовая часть
/// получает тот же кегль и цвет, поэтому внутри формулы слово не «выпадает».
TextStyle latexTextPartStyle(BuildContext context, TextStyle base) {
  final TextStyle inherited = DefaultTextStyle.of(context).style;
  final TextStyle merged = inherited.merge(base);
  return merged.copyWith(
    fontSize: base.fontSize ?? merged.fontSize,
    color: base.color ?? merged.color,
    height: 1.2,
  );
}

/// Совпадение текстовой команды в позиции [index] (`\text{` и подобные).
class _TextCommandMatch {
  const _TextCommandMatch({required this.contentStart});

  final int contentStart;
}
