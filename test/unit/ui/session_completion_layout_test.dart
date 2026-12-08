import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/completion/session_completion_layout.dart';

/// REDESIGN-23 · AUD-18-05: чистый алгоритм выбора колонок метрик.
///
/// Тесты не рендерят виджеты: проверяются измерение подписи в её реальном
/// `TextStyle`/`TextScaler` и правило «ячейка не уже самой широкой подписи».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('completionMetricColumns', () {
    // Ширины подписей, измеренные TextPainter для Inter 12 px w700 ls 0.5:
    // «Уверенно», «Сложные», «Время» (Classic complete) на 150 % и 130 %.
    const List<double> widest150 = <double>[92.38, 90.35, 61.49];
    const List<double> widest130 = <double>[80.60, 78.77, 53.63];
    // Classic Time Up: «Пройдено», «Уверенно», «Время» (REDESIGN-29).
    // «Пройдено» — самая широкая подпись этого набора.
    const List<double> widest150TimeUp = <double>[95.52, 92.38, 61.49];
    const List<double> widest130TimeUp = <double>[83.32, 80.60, 53.63];

    test('320×720 @150 %: две колонки (дефект AUD-18-05)', () {
      expect(
        completionMetricColumns(availableWidth: 288, minCellWidths: widest150),
        2,
      );
    });

    test('320×720 @130 %: три колонки', () {
      expect(
        completionMetricColumns(availableWidth: 288, minCellWidths: widest130),
        3,
      );
    });

    test(
      '320×720 @130 %, Time Up: «Пройдено» 83,32 + 4 ≤ ячейке 88 — три колонки',
      () {
        // REDESIGN-29: «Пройдено» входит в тот же набор метрик Time Up и
        // является самой широкой подписью. Ячейка 88 px, запас 4,68 px.
        expect(
          completionMetricColumns(
            availableWidth: 288,
            minCellWidths: widest130TimeUp,
          ),
          3,
        );
        const double cell = (288 - 12 * 2) / 3;
        expect(cell, 88);
        expect(cell, greaterThanOrEqualTo(widest130TimeUp.first + 4));
        expect(cell - widest130TimeUp.first, closeTo(4.68, 0.001));
      },
    );

    test('«Пройдено» участвует в выборе: 285,9 px — Time Up 2 колонки, '
        'Classic complete 3', () {
      // 3 колонки при 285,9 px дают ячейку 87,3 px:
      // «Пройдено» 83,32 + 4 = 87,32 — не помещается;
      // «Уверенно» 80,60 + 4 = 84,60 — помещается.
      expect(
        completionMetricColumns(
          availableWidth: 285.9,
          minCellWidths: widest130TimeUp,
        ),
        2,
      );
      expect(
        completionMetricColumns(
          availableWidth: 285.9,
          minCellWidths: widest130,
        ),
        3,
      );
    });

    test('320×720 @130 %, Time Up: запас 4,69 px — уже две колонки', () {
      // Граница решения: 88 ≥ 83,32 + 4; при 83,32 + 4,69 = 88,01 третья
      // колонка не помещается. Это доказывает, что safety gap учитывается,
      // а не «три колонки любой ценой».
      expect(
        completionMetricColumns(
          availableWidth: 288,
          minCellWidths: widest130TimeUp,
          cellSafety: 4.69,
        ),
        2,
      );
    });

    test('320×720 @150 %, Time Up: «Пройдено» 95,52 — две колонки', () {
      expect(
        completionMetricColumns(
          availableWidth: 288,
          minCellWidths: widest150TimeUp,
        ),
        2,
      );
    });

    test('360×800 @150 %, Time Up: три колонки', () {
      expect(
        completionMetricColumns(
          availableWidth: 328,
          minCellWidths: widest150TimeUp,
        ),
        3,
      );
    });

    test('360×800 @150 %: три колонки', () {
      expect(
        completionMetricColumns(availableWidth: 328, minCellWidths: widest150),
        3,
      );
    });

    test('широкий лист: все метрики в один ряд', () {
      for (final double width in <double>[768, 1240, 1248]) {
        expect(
          completionMetricColumns(
            availableWidth: width,
            minCellWidths: widest150,
          ),
          3,
          reason: 'ширина $width',
        );
      }
    });

    test('колонок не больше числа метрик', () {
      expect(
        completionMetricColumns(
          availableWidth: 10000,
          minCellWidths: <double>[10, 10],
        ),
        2,
      );
    });

    test('одна метрика и пустой набор: одна колонка', () {
      expect(
        completionMetricColumns(
          availableWidth: 288,
          minCellWidths: <double>[50],
        ),
        1,
      );
      expect(
        completionMetricColumns(
          availableWidth: 288,
          minCellWidths: const <double>[],
        ),
        1,
      );
    });

    test(
      'подпись шире ячейки: переноса по словам недостаточно — 1 колонка',
      () {
        expect(
          completionMetricColumns(
            availableWidth: 288,
            minCellWidths: <double>[200, 200, 200],
          ),
          1,
        );
      },
    );

    test('зазор между колонками учитывается', () {
      const List<double> widths = <double>[95, 95, 95];
      expect(
        completionMetricColumns(
          availableWidth: 300,
          minCellWidths: widths,
          gap: 12,
        ),
        2,
      );
      expect(
        completionMetricColumns(
          availableWidth: 300,
          minCellWidths: widths,
          gap: 0,
        ),
        3,
      );
    });

    test('страховочный запас ячейки учитывается', () {
      const List<double> widths = <double>[60, 60, 60];
      expect(
        completionMetricColumns(
          availableWidth: 300,
          minCellWidths: widths,
          cellSafety: 4,
        ),
        3,
      );
      expect(
        completionMetricColumns(
          availableWidth: 300,
          minCellWidths: widths,
          cellSafety: 40,
        ),
        2,
      );
    });

    test('неограниченная ширина: все метрики в ряд', () {
      expect(
        completionMetricColumns(
          availableWidth: double.infinity,
          minCellWidths: widest150,
        ),
        3,
      );
      expect(
        completionMetricColumns(
          availableWidth: double.nan,
          minCellWidths: widest150,
        ),
        3,
      );
    });
  });

  group('completionHeroHeight', () {
    test('матрица не меняется: 320×720 и 800×600 — 380', () {
      expect(completionHeroHeight(720), 380);
      expect(completionHeroHeight(600), 380);
    });

    test('доля высоты и верхняя граница 410', () {
      expect(completionHeroHeight(844), closeTo(405.12, 0.01));
      expect(completionHeroHeight(932), 410);
      expect(completionHeroHeight(1080), 410);
    });

    test('очень низкое окно: hero не сжимается (нужна прокрутка страницы)', () {
      expect(completionHeroHeight(400), 380);
      expect(completionHeroHeight(200), 380);
      expect(completionHeroHeight(0), 380);
    });

    test('неограниченная высота: верхняя граница', () {
      expect(completionHeroHeight(double.infinity), 410);
    });

    test('минимальный лист под CTA — 96 px', () {
      // Порог, ниже которого закреплённая компоновка заменяется прокруткой
      // всей страницы: hero(380) + 96 = 476.
      expect(kCompletionSheetMinHeight, 96);
      expect(completionHeroHeight(720) + kCompletionSheetMinHeight, 476);
    });
  });

  group('completionLabelMinWidth', () {
    const TextStyle style = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.5,
    );

    double width(String text, {TextScaler scaler = TextScaler.noScaling}) {
      final TextPainter painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      final double value = painter.width;
      painter.dispose();
      return value;
    }

    test('одно слово измеряется целиком', () {
      expect(
        completionLabelMinWidth('Уверенно', style, TextScaler.noScaling),
        closeTo(width('Уверенно'), 0.01),
      );
    });

    test(
      'для фразы берётся самое длинное слово (перенос по словам разрешён)',
      () {
        expect(
          completionLabelMinWidth('Знаю и легко', style, TextScaler.noScaling),
          closeTo(width('легко'), 0.01),
        );
        expect(
          completionLabelMinWidth(
            'Не знаю и трудно',
            style,
            TextScaler.noScaling,
          ),
          closeTo(width('трудно'), 0.01),
        );
      },
    );

    test('учитывает TextScaler', () {
      final double base = completionLabelMinWidth(
        'Уверенно',
        style,
        TextScaler.noScaling,
      );
      final double scaled = completionLabelMinWidth(
        'Уверенно',
        style,
        const TextScaler.linear(1.5),
      );
      // Масштабирование глифов не строго линейно из-за округления
      // letterSpacing: важна пропорция, а не пиксель в пиксель.
      expect(scaled, greaterThan(base));
      expect(scaled / base, closeTo(1.5, 0.03));
    });

    test('набор подписей: по одному измерению на метрику', () {
      final List<double> widths = completionMetricMinWidths(
        labels: <String>['Уверенно', 'Сложные', 'Время'],
        style: style,
        textScaler: TextScaler.noScaling,
      );
      expect(widths, hasLength(3));
      expect(widths[0], greaterThan(widths[2]));
      expect(widths[0], closeTo(width('Уверенно'), 0.01));
    });

    test('пустая подпись не ломает измерение', () {
      expect(completionLabelMinWidth('', style, TextScaler.noScaling), 0);
    });
  });

  group('completionLegendColumns (P3-01)', () {
    // «Затрудняюсь» — одно слово, поэтому переносить его нельзя: решение о
    // колонках принимается по ширине самого широкого слова подписи.
    // Inter 12 px @150 % — 104,4 px; OpenDyslexic 12 px @150 % — 148,6 px.
    const double interWord = 104.4;
    const double dyslexicWord = 148.6;

    test('320×720 @150 %, Inter: две колонки', () {
      expect(
        completionLegendColumns(
          availableWidth: 288,
          minCellWidths: const <double>[interWord, 72, 55, 58],
          maxColumns: 2,
          gap: 12,
        ),
        2,
      );
    });

    test('320×720 @150 %, OpenDyslexic: одна колонка', () {
      // Ячейка двух колонок 138 px < 148,6 + 4 — слово было обрезано.
      expect(
        completionLegendColumns(
          availableWidth: 288,
          minCellWidths: const <double>[97, dyslexicWord, 62, 66],
          maxColumns: 2,
          gap: 12,
        ),
        1,
      );
    });

    test('широкий экран сохраняет четыре колонки', () {
      expect(
        completionLegendColumns(
          availableWidth: 1184,
          minCellWidths: const <double>[interWord, 72, 55, 58],
          maxColumns: 4,
          gap: 8,
        ),
        4,
      );
    });

    test('не больше запрошенного максимума', () {
      expect(
        completionLegendColumns(
          availableWidth: 4000,
          minCellWidths: const <double>[40],
          maxColumns: 2,
          gap: 8,
        ),
        2,
      );
    });

    test('широкий лист, но слово не влезает: 2 колонки вместо 4', () {
      expect(
        completionLegendColumns(
          availableWidth: 320,
          minCellWidths: const <double>[dyslexicWord],
          maxColumns: 4,
          gap: 8,
        ),
        2,
      );
    });

    test('ниже одной колонки не опускается', () {
      expect(
        completionLegendColumns(
          availableWidth: 120,
          minCellWidths: const <double>[dyslexicWord],
          maxColumns: 4,
          gap: 8,
        ),
        1,
      );
    });

    test('неизвестная ширина — запрошенный максимум', () {
      expect(
        completionLegendColumns(
          availableWidth: double.infinity,
          minCellWidths: const <double>[interWord],
          maxColumns: 4,
        ),
        4,
      );
      expect(
        completionLegendColumns(
          availableWidth: 0,
          minCellWidths: const <double>[interWord],
          maxColumns: 2,
        ),
        2,
      );
    });

    test('пустой набор подписей — одна колонка', () {
      expect(
        completionLegendColumns(
          availableWidth: 288,
          minCellWidths: const <double>[],
        ),
        1,
      );
    });
  });
}
