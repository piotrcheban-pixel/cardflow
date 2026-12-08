// CF-07 spike, проба 2: метрики U+00AD (advance, boxes, переносы, slack).
//
//   fvm flutter test tool/cf07_spike/probe_soft_hyphen_metrics_test.dart --no-pub
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'soft_hyphenator_prototype.dart';
import 'spike_support.dart';

void main() {
  setUpAll(loadSpikeFonts);

  test('advance мягкого дефиса и обычного дефиса', () {
    final TextStyle style = spikeQuestionStyle();
    double widthOf(String text) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        locale: const Locale('ru'),
      )..layout();
      final double width = painter.width;
      painter.dispose();
      return width;
    }

    final String base = 'высокотемпературная';
    final String withSh =
        'вы\u00ADсо\u00ADко\u00ADтем\u00ADпе\u00ADра\u00ADтур\u00ADная';
    final String withHard = 'вы-со-ко-тем-пе-ра-тур-ная';
    spikeLog('base  = ${widthOf(base)}');
    spikeLog('soft  = ${widthOf(withSh)}');
    spikeLog('hard  = ${widthOf(withHard)}');
    spikeLog('dash "-" = ${widthOf('-')}');

    // По-символьные advance: где меняется ширина.
    final TextPainter painter = TextPainter(
      text: TextSpan(text: withSh, style: style),
      textDirection: TextDirection.ltr,
      locale: const Locale('ru'),
    )..layout();
    final List<String> advances = <String>[];
    double previous = 0;
    for (int index = 1; index <= withSh.length; index++) {
      final Offset offset = painter.getOffsetForCaret(
        TextPosition(offset: index),
        Rect.zero,
      );
      final String char = index <= withSh.length
          ? withSh.substring(index - 1, index)
          : '';
      advances.add(
        '$index ${char == kSoftHyphen ? 'SH' : char} '
        'd=${(offset.dx - previous).toStringAsFixed(2)}',
      );
      previous = offset.dx;
    }
    painter.dispose();
    spikeLog(advances.join(' | '));
  });

  test('разрыв на U+00AD: остаток строки и место под дефис', () {
    final TextStyle style = spikeQuestionStyle();
    final String text = insertSoftHyphens(
      'Сверхпроводимость наблюдается у ряда металлов при низких температурах.',
    );
    final List<SpikeLine> lines = probeLines(
      text: text,
      style: style,
      maxWidth: spikeTextWidth(390),
    );
    final double dash = dashAdvance(style, TextScaler.noScaling);
    spikeLog('dash advance=${dash.toStringAsFixed(2)} px');
    for (final SpikeLine line in lines) {
      spikeLog(
        'line ${line.index}: "${line.text.replaceAll(kSoftHyphen, '|')}" '
        'w=${line.width.toStringAsFixed(1)} left=${line.left.toStringAsFixed(1)} '
        'slack=${line.slack.toStringAsFixed(1)} '
        'sh=${line.endsWithSoftHyphen}/${line.startsWithSoftHyphen} '
        'fits=${line.slack >= dash}',
      );
    }
    // Проверяем, что движок не резервирует место под дефис: суммарная ширина
    // строки + дефис не обязана влезать.
    expect(lines, isNotEmpty);
  });

  test('plain-текст: перенос по символам без дефиса (исходное поведение)', () {
    final TextStyle style = spikeQuestionStyle();
    final String text =
        'Сверхпроводимость наблюдается у ряда металлов при низких температурах.';
    for (final double window in <double>[320, 360, 390, 430, 800]) {
      final List<SpikeLine> lines = probeLines(
        text: text,
        style: style,
        maxWidth: spikeTextWidth(window),
      );
      final int charBreaks = lines
          .where(
            (SpikeLine line) =>
                line.index != lines.length - 1 &&
                line.charAfter.isNotEmpty &&
                !line.charBefore.contains(RegExp(r'[\s\-]')) &&
                _isLetterLike(line.charAfter),
          )
          .length;
      spikeLog(
        'window=$window width=${spikeTextWidth(window)} charBreaks=$charBreaks',
      );
    }
  });

  test('центрированный текст: left и slack при центровке', () {
    final TextStyle style = spikeQuestionStyle();
    final String text = insertSoftHyphens('высокотемпературная');
    for (final double width in <double>[240, 280, 310, 350]) {
      final List<SpikeLine> lines = probeLines(
        text: text,
        style: style,
        maxWidth: width,
        textAlign: TextAlign.center,
      );
      final double dash = dashAdvance(style, TextScaler.noScaling);
      for (final SpikeLine line in lines) {
        spikeLog(
          'width=$width line=${line.index} "${line.text.replaceAll(kSoftHyphen, '|')}" '
          'left=${line.left.toStringAsFixed(1)} w=${line.width.toStringAsFixed(1)} '
          'slack=${line.slack.toStringAsFixed(1)} dash=${dash.toStringAsFixed(1)} '
          'fits=${line.slack >= dash}',
        );
      }
    }
  });
}

bool _isLetterLike(String ch) {
  if (ch.isEmpty) return false;
  final int code = ch.codeUnitAt(0);
  return (code >= 0x0410 && code <= 0x044F) ||
      (code >= 0x0041 && code <= 0x005A) ||
      (code >= 0x0061 && code <= 0x007A);
}
