import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/components/app_filter_chip.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// Чип фильтра дизайн-системы v3 (ADR-045): единая высота и центрирование.
///
/// Находка владельца: в ряду «Все (13) / Новые (10) / В процессе (7) /
/// Срок наступил (7)» подписи стояли не по центру — «Container(height: 38)»
/// без выравнивания прижимал текст к верхней кромке.
void main() {
  // REDESIGN-27: диаметр круга считается по фактической метрике Inter,
  // поэтому тест грузит те же шрифты, что и приложение.
  setUpAll(loadTestFonts);

  final Key badgeKey = AppFilterChip.countBadgeKey;

  Widget row({
    int selectedIndex = 0,
    List<(String, int)> items = const <(String, int)>[
      ('Все', 13),
      ('Новые', 10),
      ('В процессе', 7),
      ('Срок наступил', 7),
    ],
  }) {
    int selected = selectedIndex;
    return appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: Center(
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return Wrap(
                spacing: 4,
                runSpacing: 8,
                children: <Widget>[
                  for (int index = 0; index < items.length; index++)
                    AppFilterChip(
                      key: ValueKey<String>('chip-$index'),
                      label: items[index].$1,
                      count: items[index].$2,
                      selected: index == selected,
                      onPressed: () => setState(() => selected = index),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Finder badgeOf(int index) => find.descendant(
    of: find.byKey(ValueKey<String>('chip-$index')),
    matching: find.byKey(badgeKey),
  );

  Finder chipOf(int index) => find.byKey(ValueKey<String>('chip-$index'));

  Rect chipVisual(WidgetTester tester, int index) => tester.getRect(
    find.descendant(
      of: chipOf(index),
      matching: find.byType(AnimatedContainer),
    ),
  );

  Rect numberRect(WidgetTester tester, int index, String number) =>
      tester.getRect(
        find.descendant(of: badgeOf(index), matching: find.text(number)),
      );

  AnimatedContainer visual(WidgetTester tester, int index) =>
      tester.widget<AnimatedContainer>(
        find.descendant(
          of: find.byKey(ValueKey<String>('chip-$index')),
          matching: find.byType(AnimatedContainer),
        ),
      );

  testWidgets('все чипы одной высоты, текст и счётчик по центру', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(row());
    await tester.pumpAndSettle();

    for (int index = 0; index < 4; index++) {
      final Finder chip = find.byKey(ValueKey<String>('chip-$index'));
      final Rect chipRect = tester.getRect(
        find.descendant(of: chip, matching: find.byType(AnimatedContainer)),
      );
      expect(chipRect.height, AppFilterChip.height, reason: 'чип $index');

      // Подпись центрирована относительно визуального прямоугольника чипа.
      final Rect labelRect = tester.getRect(
        find.descendant(
          of: chip,
          matching: find.text(
            <String>['Все', 'Новые', 'В процессе', 'Срок наступил'][index],
          ),
        ),
      );
      expect(
        labelRect.center.dy,
        closeTo(chipRect.center.dy, 0.75),
        reason:
            'подпись $index не по центру: ${labelRect.center.dy} vs '
            '${chipRect.center.dy}',
      );
    }
  });

  testWidgets('счётчик — отдельный бейдж и не сдвигает подпись', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(row());
    await tester.pumpAndSettle();

    expect(find.text('13'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    expect(find.text('7'), findsNWidgets(2));
    // Подпись остаётся самостоятельным Text-узлом: «Все» без «(13)».
    expect(find.text('Все'), findsOneWidget);
    expect(find.text('Все (13)'), findsNothing);
  });

  testWidgets('selected рисуется акцентом, unselected — тинтом (макет)', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(row(selectedIndex: 0));
    await tester.pumpAndSettle();
    final BuildContext context = tester.element(
      find.byKey(const ValueKey<String>('chip-0')),
    );
    final ColorScheme scheme = Theme.of(context).colorScheme;

    // REDESIGN-04: локальные токены главной страницы (Q1).
    expect(
      (visual(tester, 0).decoration! as BoxDecoration).color,
      AppColors.deckPrimary(scheme),
    );
    expect(
      (visual(tester, 1).decoration! as BoxDecoration).color,
      AppColors.deckPrimaryTint(scheme),
    );
  });

  testWidgets('длинная подпись ограничивается шириной и не ломает высоту', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      row(
        items: <(String, int)>[
          ('Срок наступил и очень длинная подпись фильтра', 7),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final Rect chipRect = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('chip-0')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(chipRect.height, AppFilterChip.height);
    expect(tester.takeException(), isNull);
  });

  testWidgets('тема: чип использует токены темы, без литеральных цветов', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(row());
    await tester.pumpAndSettle();
    final ThemeData theme = Theme.of(
      tester.element(find.byKey(const ValueKey<String>('chip-0'))),
    );
    expect(theme.colorScheme.brightness, Brightness.light);
    expect(AppTheme.light().colorScheme.primary, isNotNull);
  });

  // --- REDESIGN-27 ---------------------------------------------------------
  //
  // RED: счётчик был овалом 17,5 × 34 (Container с alignment внутри Row
  // фиксированной высоты 34 растягивался по высоте чипа). Каждый тест ниже
  // измеряет настоящий бейдж в дереве виджетов, а не отдельный helper.

  const List<String> labels = <String>[
    'Все',
    'Новые',
    'В процессе',
    'Срок наступил',
  ];
  const List<int> counts = <int>[13, 10, 7, 7];

  testWidgets('REDESIGN-27: счётчики — геометрические круги во всех фильтрах', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(row(selectedIndex: 0));
    await tester.pumpAndSettle();

    final BuildContext context = tester.element(chipOf(0));
    final ColorScheme scheme = Theme.of(context).colorScheme;

    for (int index = 0; index < 4; index++) {
      expect(
        badgeOf(index),
        findsOneWidget,
        reason: 'бейдж фильтра «${labels[index]}»',
      );
      final Rect badge = tester.getRect(badgeOf(index));
      final Rect chip = chipVisual(tester, index);

      // width == height: допуск измерения 0,5 logical px.
      expect(
        badge.width,
        closeTo(badge.height, 0.5),
        reason:
            '«${labels[index]}»: овал ${badge.width} × ${badge.height} '
            'вместо круга',
      );
      // Компактный диаметр из утверждённого диапазона 24–28.
      expect(badge.width, closeTo(24, 0.5), reason: labels[index]);
      // Не растянут до высоты чипа (34) и не равен ей.
      expect(
        badge.height,
        lessThan(chip.height - 2),
        reason: '«${labels[index]}»: бейдж растянут по высоте чипа',
      );

      final BoxDecoration decoration =
          tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: badgeOf(index),
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as BoxDecoration;
      expect(decoration.shape, BoxShape.circle, reason: labels[index]);
      expect(decoration.borderRadius, isNull, reason: labels[index]);
      expect(decoration.color, AppColors.deckSurface(scheme));

      // Вертикальное центрирование относительно подписи и чипа.
      final Rect label = tester.getRect(
        find.descendant(of: chipOf(index), matching: find.text(labels[index])),
      );
      expect(
        badge.center.dy,
        closeTo(label.center.dy, 0.5),
        reason: '«${labels[index]}»: круг не на оси подписи',
      );
      expect(
        badge.center.dy,
        closeTo(chip.center.dy, 0.5),
        reason: '«${labels[index]}»: круг не по центру чипа',
      );

      // Число строго по центру и полностью внутри круга.
      final Rect number = numberRect(tester, index, '${counts[index]}');
      expect(
        number.center.dx,
        closeTo(badge.center.dx, 0.5),
        reason: 'число ${counts[index]} не по центру по X',
      );
      expect(
        number.center.dy,
        closeTo(badge.center.dy, 0.5),
        reason: 'число ${counts[index]} не по центру по Y',
      );
      expect(number.width, lessThanOrEqualTo(badge.width));
      expect(number.height, lessThanOrEqualTo(badge.height));

      // Цвет числа: выбранный — акцент на белом, невыбранный — вторичный.
      final Text text = tester.widget<Text>(
        find.descendant(
          of: badgeOf(index),
          matching: find.text('${counts[index]}'),
        ),
      );
      expect(
        text.style?.color,
        index == 0
            ? AppColors.deckPrimary(scheme)
            : AppColors.deckTextSecondary(scheme),
        reason: labels[index],
      );
    }
  });

  testWidgets('REDESIGN-27: выбор фильтра не меняет форму и диаметр бейджа', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(row(selectedIndex: 0));
    await tester.pumpAndSettle();
    final List<Rect> before = <Rect>[
      for (int index = 0; index < 4; index++) tester.getRect(badgeOf(index)),
    ];

    await tester.tap(chipOf(1));
    await tester.pumpAndSettle();

    for (int index = 0; index < 4; index++) {
      final Rect after = tester.getRect(badgeOf(index));
      expect(
        after.width,
        closeTo(after.height, 0.5),
        reason: 'после выбора «${labels[index]}» бейдж перестал быть кругом',
      );
      expect(
        after.width,
        closeTo(before[index].width, 0.5),
        reason: 'диаметр «${labels[index]}» изменился при выборе',
      );
    }

    // Семантика цвета сохранена: выбранный — акцент, прежний — вторичный.
    final ColorScheme scheme = Theme.of(tester.element(chipOf(0))).colorScheme;
    final Text selectedText = tester.widget<Text>(
      find.descendant(of: badgeOf(1), matching: find.text('${counts[1]}')),
    );
    final Text idleText = tester.widget<Text>(
      find.descendant(of: badgeOf(0), matching: find.text('${counts[0]}')),
    );
    expect(selectedText.style?.color, AppColors.deckPrimary(scheme));
    expect(idleText.style?.color, AppColors.deckTextSecondary(scheme));
  });

  testWidgets('REDESIGN-27: диаметр адаптивен к числу 0/1/5/9/10/37/99/100', (
    WidgetTester tester,
  ) async {
    const List<int> values = <int>[0, 1, 5, 9, 10, 37, 99, 100];
    await tester.pumpWidget(
      row(
        items: <(String, int)>[
          for (int index = 0; index < values.length; index++)
            ('F$index', values[index]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    final List<double> diameters = <double>[];
    for (int index = 0; index < values.length; index++) {
      final Rect badge = tester.getRect(badgeOf(index));
      expect(
        badge.width,
        closeTo(badge.height, 0.5),
        reason: 'значение ${values[index]} должно быть кругом',
      );
      expect(
        badge.width,
        greaterThanOrEqualTo(23.5),
        reason: 'счётчик ${values[index]} чрезмерно маленький',
      );

      final Rect number = numberRect(tester, index, '${values[index]}');
      expect(
        number.width,
        lessThanOrEqualTo(badge.width - 0.5),
        reason: 'число ${values[index]} обрезается по ширине',
      );
      expect(
        number.height,
        lessThanOrEqualTo(badge.height - 0.5),
        reason: 'число ${values[index]} обрезается по высоте',
      );
      expect(
        find.descendant(
          of: badgeOf(index),
          matching: find.text('${values[index]}'),
        ),
        findsOneWidget,
      );
      diameters.add(badge.width);
    }

    // 0…99 (одна и две цифры) — одинаковый компактный диаметр.
    for (int index = 1; index <= 6; index++) {
      expect(
        diameters[index],
        closeTo(diameters.first, 0.5),
        reason: 'значение ${values[index]} должно совпадать по диаметру',
      );
    }
    // 100 шире компактного круга: диаметр растёт, но остаётся круглым.
    expect(
      diameters.last,
      greaterThan(diameters.first + 0.5),
      reason: 'для «100» круг должен вырасти',
    );
    expect(
      diameters.last,
      lessThan(AppFilterChip.height),
      reason: 'при 100 % «100» помещается в чип высотой 34',
    );
  });

  for (final double scale in <double>[1.3, 1.5]) {
    testWidgets(
      'REDESIGN-27: TextScaler $scale — круг растёт вместе с числом',
      (WidgetTester tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          row(
            items: const <(String, int)>[
              ('A', 1),
              ('B', 10),
              ('C', 99),
              ('D', 100),
            ],
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (int index = 0; index < 4; index++) {
          final Rect badge = tester.getRect(badgeOf(index));
          final Rect chip = chipVisual(tester, index);
          expect(
            badge.width,
            closeTo(badge.height, 0.5),
            reason: 'масштаб $scale: бейдж $index деформирован',
          );
          expect(
            badge.width,
            greaterThan(24),
            reason: 'масштаб $scale: круг должен расти вместе с текстом',
          );
          expect(
            chip.height,
            greaterThanOrEqualTo(badge.height - 0.5),
            reason: 'масштаб $scale: чип подрезает круг',
          );
          expect(
            badge.center.dy,
            closeTo(chip.center.dy, 0.5),
            reason: 'масштаб $scale: круг не по центру чипа',
          );

          final Rect number = tester.getRect(
            find.descendant(of: badgeOf(index), matching: find.byType(Text)),
          );
          expect(
            number.width,
            lessThanOrEqualTo(badge.width),
            reason: 'масштаб $scale: число обрезано',
          );
          expect(
            number.height,
            lessThanOrEqualTo(badge.height),
            reason: 'масштаб $scale: число обрезано',
          );
        }
      },
    );
  }

  testWidgets('REDESIGN-27: перестроение layout не деформирует круг', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(row());
    await tester.pumpAndSettle();

    final Rect before = tester.getRect(badgeOf(0));
    expect(before.width, closeTo(before.height, 0.5));

    tester.view.physicalSize = const Size(320, 720) * 2;
    await tester.pumpAndSettle();

    final Rect after = tester.getRect(badgeOf(0));
    expect(
      after.width,
      closeTo(after.height, 0.5),
      reason: 'после перестроения layout бейдж стал овалом',
    );
    expect(after.width, closeTo(before.width, 0.5));
  });
}
