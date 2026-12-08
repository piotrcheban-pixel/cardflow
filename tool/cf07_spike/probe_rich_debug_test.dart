// CF-07 spike: отладка распознавания мягкого переноса в span-дереве.
//
//   fvm flutter test tool/cf07_spike/probe_rich_debug_test.dart --no-pub
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hyphenating_text_prototype.dart';
import 'soft_hyphenator_prototype.dart';
import 'spike_support.dart';

void main() {
  setUpAll(loadSpikeFonts);

  test('lines rich span', () {
    final List<InlineSpan> spans = <InlineSpan>[
      const TextSpan(text: 'Сверхпроводимость '),
      const TextSpan(
        text: 'высокотемпературная',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      const TextSpan(text: ' и '),
      const TextSpan(
        text: 'низкотемпературная',
        style: TextStyle(fontStyle: FontStyle.italic),
      ),
      const TextSpan(text: ' фазы — предмет электротехнической физики.'),
    ];
    final TextSpan root = TextSpan(children: spans);
    final InlineSpan sh = insertSoftHyphensInSpan(root)!;
    final String plain = sh.toPlainText();
    // Печатаем строки с индексами и признаком SH.
    final TextPainter painter = TextPainter(
      text: sh,
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.start,
      textScaler: const TextScaler.linear(1.5),
      locale: const Locale('ru'),
    )..layout(maxWidth: spikeTextWidth(360));
    final List<LineMetrics> metrics = painter.computeLineMetrics();
    for (int index = 0; index < metrics.length; index++) {
      final LineMetrics line = metrics[index];
      final TextPosition position = painter.getPositionForOffset(
        Offset(line.left + 0.5, line.baseline - line.ascent * 0.45),
      );
      final TextRange range = painter.getLineBoundary(position);
      final String text = plain.substring(range.start, range.end);
      final String next = range.end < plain.length
          ? plain.substring(range.end, range.end + 1)
          : '';
      final String prev = range.end > 0
          ? plain.substring(range.end - 1, range.end)
          : '';
      spikeLog(
        '$index [${range.start}..${range.end}] '
        'endsSH=${text.endsWith(kSoftHyphen)} prev=${_code(prev)} next=${_code(next)} '
        '"${text.replaceAll(kSoftHyphen, '|')}"',
      );
    }
    painter.dispose();
  });
}

String _code(String char) {
  if (char.isEmpty) return '∅';
  if (char == kSoftHyphen) return 'SH';
  return char;
}
