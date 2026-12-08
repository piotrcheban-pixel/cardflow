// CF-07 spike, проба 1: как Flutter 3.47.9 переносит русские слова с U+00AD.
//
//   fvm flutter test tool/cf07_spike/probe_soft_hyphen_test.dart --no-pub
//
// Пишет `data/soft_hyphen_lines.tsv` и краткий отчёт в stdout.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'soft_hyphenator_prototype.dart';
import 'spike_support.dart';

class _Case {
  const _Case(this.name, this.text);
  final String name;
  final String text;
}

const List<_Case> _words = <_Case>[
  _Case('высокотемпературная', 'высокотемпературная'),
  _Case('сверхпроводимость', 'сверхпроводимость'),
  _Case('электротехническая', 'электротехническая'),
  _Case('низкотемпературная', 'низкотемпературная'),
  _Case('трёхфазная', 'трёхфазная'),
  _Case('полупроводниковый', 'полупроводниковый'),
  _Case('кристаллографический', 'кристаллографический'),
  _Case('конденсатор', 'конденсатор'),
];

const String _paragraph =
    'Сверхпроводимость наблюдается у ряда металлов при низких температурах. '
    'Электротехническая сталь применяется в трансформаторах и генераторах. '
    'Низкотемпературная плазма используется в технологических процессах.';

void main() {
  setUpAll(loadSpikeFonts);

  test('U+00AD: перенос по мягкому дефису в Flutter 3.47.9', () {
    final List<String> rows = <String>[
      tsvRow(<Object?>[
        'case',
        'family',
        'scale',
        'width',
        'variant',
        'line',
        'start',
        'end',
        'lineText',
        'lineLeft',
        'lineWidth',
        'slack',
        'dashAdvance',
        'endsWithSH',
        'startsWithSH',
        'breaksInsideWord',
        'charBefore',
        'charAfter',
      ]),
    ];
    int shBreaks = 0;
    int shBreaksWithoutVisibleHyphen = 0;
    int breaksAtSh = 0;
    int plainBreaks = 0;
    int plainCharBreaks = 0;

    for (final String family in <String>['Manrope', 'Inter']) {
      final TextStyle style = spikeStyleFor(family);
      for (final double scale in <double>[1, 1.3, 1.5]) {
        final TextScaler scaler = TextScaler.linear(scale);
        final double dash = dashAdvance(style, scaler);
        for (final double window in <double>[360, 390, 800]) {
          final double width = spikeTextWidth(window);
          for (final _Case item in <_Case>[
            ..._words,
            const _Case('paragraph', _paragraph),
          ]) {
            final String hyphenated = insertSoftHyphens(item.text);
            for (final MapEntry<String, String> variant in <String, String>{
              'plain': item.text,
              'soft': hyphenated,
            }.entries) {
              final List<SpikeLine> lines = probeLines(
                text: variant.value,
                style: style,
                maxWidth: width,
                textScaler: scaler,
              );
              for (final SpikeLine line in lines) {
                final bool charBreakInPlain =
                    variant.key == 'plain' &&
                    line.index != lines.length - 1 &&
                    line.charAfter.isNotEmpty &&
                    RegExp(r'[А-Яа-яЁёA-Za-z]').hasMatch(line.charAfter) &&
                    line.charBefore.trim().isNotEmpty;
                if (charBreakInPlain) plainCharBreaks++;
                if (line.breaksInsideWord) {
                  if (variant.key == 'soft') {
                    shBreaks++;
                  } else {
                    plainBreaks++;
                  }
                }
                if (variant.key == 'soft' &&
                    line.breaksInsideWord &&
                    (line.endsWithSoftHyphen || line.startsWithSoftHyphen)) {
                  breaksAtSh++;
                  if (line.slack < dash) {
                    shBreaksWithoutVisibleHyphen++;
                  }
                }
                rows.add(
                  tsvRow(<Object?>[
                    item.name,
                    family,
                    scale,
                    width,
                    variant.key,
                    line.index,
                    line.start,
                    line.end,
                    line.text.replaceAll(kSoftHyphen, '|'),
                    line.left,
                    line.width,
                    line.slack,
                    dash,
                    line.endsWithSoftHyphen,
                    line.startsWithSoftHyphen,
                    line.breaksInsideWord,
                    line.charBefore,
                    line.charAfter,
                  ]),
                );
              }
            }
          }
        }
      }
    }

    final File file = writeData('soft_hyphen_lines.tsv', rows.join('\n'));
    spikeLog('TSV: ${file.path} (${rows.length - 1} строк)');
    spikeLog(
      'Переносов на U+00AD: $shBreaks (в строках: $breaksAtSh); '
      'разрывов по символам в plain: $plainCharBreaks; '
      'разрывов на U+00AD в plain-ветке: $plainBreaks; '
      'дефис не влезает в колонку: $shBreaksWithoutVisibleHyphen '
      '(${(100 * shBreaksWithoutVisibleHyphen / (shBreaks == 0 ? 1 : shBreaks)).toStringAsFixed(1)} %)',
    );
    expect(breaksAtSh, greaterThan(0), reason: 'U+00AD должен давать перенос');
  });

  test('U+00AD не виден сам по себе (нет глифа дефиса в строке)', () {
    // Прямая проверка: суммарная ширина текста с мягким дефисом не включает
    // дефис. Сравниваем ширину строки «высоко…» и «высоко…» + дефис в style.
    final TextStyle style = spikeQuestionStyle();
    final String hyphenated = insertSoftHyphens('высокотемпературная');
    final List<SpikeLine> lines = probeLines(
      text: hyphenated,
      style: style,
      maxWidth: 280,
    );
    final List<SpikeLine> plain = probeLines(
      text: 'высокотемпературная',
      style: style,
      maxWidth: 280,
    );
    spikeLog(
      'soft =\n${lines.map((SpikeLine l) => '${l.text.replaceAll(kSoftHyphen, '|')} w=${l.width}').join('\n')}',
    );
    spikeLog(
      'plain =\n${plain.map((SpikeLine l) => '${l.text} w=${l.width}').join('\n')}',
    );
    // Мягкий дефис не должен занимать место: ширина одинакового текста без SH
    // и с SH совпадает (SH имеет нулевой advance).
    final List<SpikeLine> a = probeLines(
      text: 'высокотемпературная',
      style: style,
      maxWidth: double.infinity,
    );
    final List<SpikeLine> b = probeLines(
      text: insertSoftHyphens('высокотемпературная'),
      style: style,
      maxWidth: double.infinity,
    );
    // Мягкий дефис почти не занимает места, но и не строго нулевой: в Manrope
    // каждая U+00AD даёт −0.7 px (см. probe_metrics). Ширина отличается на
    // несколько десятых пикселя на символ — фиксируем это, а не «идеальный ноль».
    final int shCount = softHyphenPositions(
      insertSoftHyphens('высокотемпературная'),
    ).length;
    final double delta = b.single.width - a.single.width;
    spikeLog(
      'ширина: plain=${a.single.width} soft=${b.single.width} '
      'delta=$delta SH=$shCount perSH=${(delta / shCount).toStringAsFixed(3)}',
    );
    expect(delta.abs(), lessThan(shCount * 1.0));
  });
}
