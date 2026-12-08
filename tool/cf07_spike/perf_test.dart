// CF-07 spike: производительность (относительные замеры в flutter_test).
//
//   fvm flutter test tool/cf07_spike/perf_test.dart --no-pub
//
// Ограничение: debug-режим flutter_tester на Windows, не release-GPU.
// Абсолютные значения не показательны; сравниваются варианты между собой
// в одинаковых условиях (медиана и p95 по 50 итерациям после прогрева).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hyphenating_text_prototype.dart';
import 'soft_hyphenator_prototype.dart';
import 'spike_support.dart';

const String _short = 'Сверхпроводимость';
const String _medium =
    'Трёхфазная цепь — это совокупность трёх однофазных электрических цепей, '
    'в которых действуют три синусоидальные ЭДС одинаковой частоты.';
const String _long =
    'Трёхфазная цепь — это совокупность трёх однофазных электрических цепей, '
    'в которых действуют три синусоидальные ЭДС одинаковой частоты и амплитуды, '
    'сдвинутые по фазе друг относительно друга на 120 градусов. Такая система '
    'ЭДС создаёт вращающееся магнитное поле, которое приводит во вращение ротор '
    'асинхронного двигателя. Соединение обмоток «звездой» или «треугольником» '
    'позволяет подключать двигатель к сети с разным линейным напряжением. '
    'Электротехническая сталь применяется в трансформаторах и генераторах, где '
    'требуются высокие магнитные свойства и низкие потери на перемагничивание. '
    'Высокотемпературная сверхпроводимость наблюдается в сложных оксидах меди.';

class _Stats {
  const _Stats(this.median, this.p95, this.max, this.mean);
  final double median;
  final double p95;
  final double max;
  final double mean;

  @override
  String toString() =>
      'median=${median.toStringAsFixed(3)} p95=${p95.toStringAsFixed(3)} '
      'max=${max.toStringAsFixed(3)} mean=${mean.toStringAsFixed(3)}';
}

_Stats _stats(List<double> values) {
  final List<double> sorted = <double>[...values]..sort();
  final int last = sorted.length - 1;
  double at(double p) => sorted[((last) * p).round()];
  final double mean =
      sorted.reduce((double a, double b) => a + b) / sorted.length;
  return _Stats(at(0.5), at(0.95), sorted.last, mean);
}

_Stats _measureAll(int iterations, void Function(int index) action) {
  for (int index = 0; index < 5; index++) {
    action(index);
  }
  final List<double> samples = <double>[];
  for (int index = 0; index < iterations; index++) {
    final Stopwatch watch = Stopwatch()..start();
    action(index);
    watch.stop();
    samples.add(watch.elapsedMicroseconds / 1000);
  }
  return _stats(samples);
}

void main() {
  setUpAll(loadSpikeFonts);

  test('подготовка текста: insertSoftHyphens, мс', () {
    for (final (String name, String text) in <(String, String)>[
      ('short', _short),
      ('medium', _medium),
      ('long', _long),
    ]) {
      final _Stats cold = _measureAll(50, (int index) {
        insertSoftHyphens(text, cache: <String, String>{});
      });
      final Map<String, String> cache = <String, String>{};
      insertSoftHyphens(text, cache: cache);
      final _Stats warm = _measureAll(50, (int index) {
        insertSoftHyphens(text, cache: cache);
      });
      spikeLog('$name (${text.length} симв.): cold $cold; warm $warm');
    }
  });

  test('layout: plain vs U+00AD vs painter-анализ, мс', () {
    final TextStyle style = spikeQuestionStyle();
    for (final double scale in <double>[1, 1.5]) {
      final TextScaler scaler = TextScaler.linear(scale);
      for (final (String name, String text) in <(String, String)>[
        ('short', _short),
        ('medium', _medium),
        ('long', _long),
      ]) {
        final String hyphenated = insertSoftHyphens(text);
        final _Stats plain = _measureAll(50, (int index) {
          final TextPainter painter = TextPainter(
            text: TextSpan(text: text, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            locale: const Locale('ru'),
          )..layout(maxWidth: spikeTextWidth(360));
          painter.dispose();
        });
        final _Stats soft = _measureAll(50, (int index) {
          final TextPainter painter = TextPainter(
            text: TextSpan(text: hyphenated, style: style),
            textDirection: TextDirection.ltr,
            textScaler: scaler,
            locale: const Locale('ru'),
          )..layout(maxWidth: spikeTextWidth(360));
          painter.dispose();
        });
        final _Stats painter = _measureAll(50, (int index) {
          analyzeHyphenLayout(
            span: TextSpan(text: hyphenated, style: style),
            dashStyle: style,
            maxWidth: spikeTextWidth(360),
            textScaler: scaler,
            textAlign: TextAlign.start,
            textDirection: TextDirection.ltr,
            locale: const Locale('ru'),
          );
        });
        spikeLog(
          'scale=$scale $name: plain $plain; soft $soft; painter $painter; '
          'доп. стоимость painter/plain = '
          '${(painter.median / math.max(0.001, plain.median)).toStringAsFixed(2)}x',
        );
      }
    }
  });

  test('hyphenator: разбор слова, мкс', () {
    final _Stats stats = _measureAll(2000, (int index) {
      russianBreakPoints('высокотемпературная');
    });
    spikeLog('russianBreakPoints(17 букв): $stats');
    final _Stats stats2 = _measureAll(2000, (int index) {
      russianBreakPoints('электромагнитная');
    });
    spikeLog('russianBreakPoints(16 букв): $stats2');
    expect(stats.median, greaterThanOrEqualTo(0));
  });
}
