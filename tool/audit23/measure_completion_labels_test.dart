// REDESIGN-23 · AUD-18-03 + AUD-18-05 — измерение ширин подписей метрик
// завершения в реальном стиле и реальном TextScaler.
//
// Служебный harness (не входит в CI). Запуск:
//
//   fvm flutter test tool/audit23/measure_completion_labels_test.dart \
//       --no-pub --tags golden
//
// Печатает ширины подписей и целых слов для масштабов 100/130/150 % и
// рассчитывает, сколько колонок метрик выберет измеряемый алгоритм при
// доступной ширине листа 320/360/390/430/800/1280.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';

import '../../test/helpers/pump_app.dart';

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final File file = File(path);
    if (!file.existsSync()) return;
    final Uint8List bytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await load('Inter', 'assets/fonts/Inter-Variable.ttf');
  await load('Manrope', 'assets/fonts/Manrope-Variable.ttf');
}

double _width(
  String text,
  TextStyle style,
  TextScaler scaler, {
  bool longestWord = false,
}) {
  final String sample = longestWord
      ? text
            .split(' ')
            .reduce((String a, String b) => a.length >= b.length ? a : b)
      : text;
  final TextPainter painter = TextPainter(
    text: TextSpan(text: sample, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
  )..layout();
  final double width = painter.width;
  painter.dispose();
  return width;
}

int _columns({
  required double availableWidth,
  required List<double> minWidths,
  double gap = 12,
  double safety = 4,
}) {
  final double widest = minWidths.fold<double>(0, (a, b) => a > b ? a : b);
  int columns = 1;
  for (int candidate = 1; candidate <= minWidths.length; candidate++) {
    final double cell = (availableWidth - gap * (candidate - 1)) / candidate;
    if (cell >= widest + safety) columns = candidate;
  }
  return columns;
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('ширины подписей метрик завершения', (WidgetTester tester) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Builder(
          builder: (BuildContext context) {
            final AppLocalizations l10n = AppLocalizations.of(context);
            final TextStyle style = SessionCompletionTheme.metricLabel(context);
            final List<String> labels = <String>[
              l10n.sessionCompletionConfident,
              l10n.sessionCompletionDifficult,
              l10n.sessionCompletionTime,
              l10n.sessionCompletionProgress,
            ];
            final List<double> sheetWidths = <double>[
              320,
              360,
              390,
              430,
              800,
              1280,
            ];
            for (final double scale in <double>[1, 1.3, 1.5]) {
              final TextScaler scaler = TextScaler.linear(scale);
              debugPrint(
                'MEASURE scale=${(scale * 100).round()}% '
                'style=${style.fontSize} ${style.fontFamily} '
                'ls=${style.letterSpacing}',
              );
              for (final String label in labels) {
                debugPrint(
                  'LABEL ${(scale * 100).round()}% "$label" '
                  'width=${_width(label, style, scaler).toStringAsFixed(2)} '
                  'longestWord=${_width(label, style, scaler, longestWord: true).toStringAsFixed(2)}',
                );
              }
              for (final double sheet in sheetWidths) {
                // Лист: padding 16 (compact) с каждой стороны.
                final double available = sheet - 32;
                final List<double> minWidths = <double>[
                  for (final String label in labels.take(3))
                    _width(label, style, scaler, longestWord: true),
                ];
                debugPrint(
                  'COLS ${(scale * 100).round()}% sheet=${sheet.toInt()} '
                  'available=${available.toStringAsFixed(1)} '
                  'columns3=${_columns(availableWidth: available, minWidths: minWidths)}',
                );
              }
            }
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  });
}
