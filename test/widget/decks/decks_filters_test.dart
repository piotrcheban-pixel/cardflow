import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_filter_chip.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// REDESIGN-05: компактные фильтры главной (вариант A «Compact Chips»).
///
/// Контракт: четыре фильтра в прежнем порядке; счётчики — число колод по
/// категории; активный чип — синий, неактивные — светлый тинт; чипы по ширине
/// содержимого (не растянуты), зона нажатия ≥ 44; естественный перенос; на
/// 360/390/430 и при кегле 130–150 % нет горизонтального переполнения.
void main() {
  Future<void> pumpWith(
    WidgetTester tester, {
    Size size = const Size(390, 844),
    double textScale = 1,
    required List<DeckSummary> summaries,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: summaries),
        ),
        routes: decksRoutes(),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<DeckSummary> fiveDecks() => <DeckSummary>[
    makeSummary(
      id: 'd1',
      name: 'История России',
      totalCards: 120,
      newCards: 40,
      inProgressCards: 80,
      dueCards: 25,
    ),
    makeSummary(
      id: 'd2',
      name: 'Органическая химия',
      totalCards: 20,
      newCards: 20,
      inProgressCards: 0,
      dueCards: 0,
    ),
    makeSummary(
      id: 'd3',
      name: 'Квантовая механика',
      totalCards: 48,
      newCards: 28,
      inProgressCards: 20,
      dueCards: 12,
    ),
    makeSummary(
      id: 'd4',
      name: 'Электротехника',
      totalCards: 32,
      newCards: 28,
      inProgressCards: 4,
      dueCards: 4,
    ),
    makeSummary(
      id: 'd5',
      name: 'Английские идиомы',
      totalCards: 64,
      newCards: 0,
      inProgressCards: 64,
      dueCards: 0,
    ),
  ];

  List<DeckSummary> reviewedDecks() => <DeckSummary>[
    for (int index = 0; index < 5; index++)
      makeSummary(
        id: 'r$index',
        name: 'Колода $index',
        totalCards: 10 + index,
        newCards: 0,
        inProgressCards: 0,
        dueCards: 0,
      ),
  ];

  const List<String> filterNames = <String>[
    'all',
    'withNewCards',
    'inProgress',
    'due',
  ];

  Finder chip(String name) =>
      find.byKey(ValueKey<String>('decks-filter-$name'));

  List<Rect> chipRects(WidgetTester tester) => <Rect>[
    for (final String name in filterNames) tester.getRect(chip(name)),
  ];

  Finder inChip(String name, String text) =>
      find.descendant(of: chip(name), matching: find.text(text));

  testWidgets('порядок фильтров и счётчики по 5 колодам', (
    WidgetTester tester,
  ) async {
    await pumpWith(tester, summaries: fiveDecks());
    final AppLocalizations l10n = l10nOf(tester);

    // Порядок «слева-направо, сверху-вниз» = порядок фильтров.
    final List<Rect> rects = chipRects(tester);
    final List<Rect> visualOrder = List<Rect>.of(rects)
      ..sort((Rect a, Rect b) {
        final int byTop = a.top.compareTo(b.top);
        return byTop != 0 ? byTop : a.left.compareTo(b.left);
      });
    expect(visualOrder, rects);

    expect(inChip('all', l10n.decksFilterAll), findsOneWidget);
    expect(inChip('withNewCards', l10n.decksFilterNew), findsOneWidget);
    expect(inChip('inProgress', l10n.decksFilterInProgress), findsOneWidget);
    expect(inChip('due', l10n.decksFilterDue), findsOneWidget);

    // Счётчики: 5 колод / 4 с новыми / 4 в процессе / 3 со сроком.
    expect(inChip('all', '5'), findsOneWidget);
    expect(inChip('withNewCards', '4'), findsOneWidget);
    expect(inChip('inProgress', '4'), findsOneWidget);
    expect(inChip('due', '3'), findsOneWidget);
  });

  testWidgets('активный чип синий, неактивные — тинт; выбор переключается', (
    WidgetTester tester,
  ) async {
    await pumpWith(tester, summaries: fiveDecks());
    final BuildContext context = tester.element(chip('all'));
    final ColorScheme scheme = Theme.of(context).colorScheme;

    BoxDecoration deco(String name) {
      final AnimatedContainer container = tester.widget<AnimatedContainer>(
        find.descendant(
          of: chip(name),
          matching: find.byType(AnimatedContainer),
        ),
      );
      return container.decoration! as BoxDecoration;
    }

    expect(deco('all').color, AppColors.deckPrimary(scheme));
    for (final String name in <String>['withNewCards', 'inProgress', 'due']) {
      expect(deco(name).color, AppColors.deckPrimaryTint(scheme));
    }

    await tester.tap(chip('withNewCards'));
    await tester.pumpAndSettle();
    expect(deco('withNewCards').color, AppColors.deckPrimary(scheme));
    expect(deco('all').color, AppColors.deckPrimaryTint(scheme));
    // Логика фильтрации не изменилась: колода без новых карточек скрыта.
    expect(find.text('Органическая химия'), findsOneWidget);
    expect(find.text('Английские идиомы'), findsNothing);
  });

  testWidgets('зона нажатия ≥ 44, визуальная высота чипа 34', (
    WidgetTester tester,
  ) async {
    await pumpWith(tester, summaries: fiveDecks());
    for (final String name in filterNames) {
      expect(tester.getRect(chip(name)).height, greaterThanOrEqualTo(44));
      final Rect visual = tester.getRect(
        find.descendant(
          of: chip(name),
          matching: find.byType(AnimatedContainer),
        ),
      );
      expect(visual.height, AppFilterChip.height);
      expect(AppFilterChip.height, lessThan(44));
    }
  });

  testWidgets('переключение фильтра не сдвигает чипы', (
    WidgetTester tester,
  ) async {
    await pumpWith(tester, summaries: fiveDecks());
    final List<Rect> before = chipRects(tester);
    await tester.tap(chip('inProgress'));
    await tester.pumpAndSettle();
    final List<Rect> after = chipRects(tester);
    for (int index = 0; index < before.length; index++) {
      expect(
        after[index],
        before[index],
        reason: 'чип $index не должен прыгать',
      );
    }
  });

  testWidgets('нулевые счётчики отображаются у трёх фильтров', (
    WidgetTester tester,
  ) async {
    await pumpWith(tester, summaries: reviewedDecks());
    expect(inChip('all', '5'), findsOneWidget);
    for (final String name in <String>['withNewCards', 'inProgress', 'due']) {
      expect(inChip(name, '0'), findsOneWidget, reason: 'фильтр $name');
    }
  });

  for (final Size size in const <Size>[
    Size(360, 800),
    Size(390, 844),
    Size(430, 932),
  ]) {
    testWidgets(
      '${size.width.toInt()} px: четыре чипа в одной прокручиваемой строке',
      (WidgetTester tester) async {
        await pumpWith(tester, size: size, summaries: fiveDecks());
        expect(tester.takeException(), isNull);
        final Finder strip = find.byKey(
          const ValueKey<String>('decks-filter-strip'),
        );
        expect(strip, findsOneWidget);
        expect(
          tester.getRect(strip).width,
          lessThanOrEqualTo(size.width - 40 + 0.01),
        );
        for (final String name in filterNames) {
          expect(chip(name), findsOneWidget);
          expect(tester.getRect(chip(name)).height, greaterThanOrEqualTo(44));
        }
        // Все четыре доступны: прокручиваем ленту до последнего.
        await tester.drag(strip, const Offset(-1000, 0));
        await tester.pumpAndSettle();
        final Rect due = tester.getRect(chip('due'));
        expect(due.right, lessThanOrEqualTo(size.width - 20 + 0.01));
        expect(due.height, greaterThanOrEqualTo(44));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final Size size in const <Size>[Size(360, 800), Size(390, 844)]) {
    for (final double scale in <double>[1.3, 1.5]) {
      testWidgets('${size.width.toInt()} px, кегль ${(scale * 100).round()} %: '
          'подписи не теряются, лента прокручивается', (
        WidgetTester tester,
      ) async {
        await pumpWith(
          tester,
          size: size,
          textScale: scale,
          summaries: fiveDecks(),
        );
        expect(tester.takeException(), isNull);
        final AppLocalizations l10n = l10nOf(tester);
        for (final String label in <String>[
          l10n.decksFilterAll,
          l10n.decksFilterNew,
          l10n.decksFilterInProgress,
          l10n.decksFilterDue,
        ]) {
          expect(find.text(label), findsOneWidget);
        }
        final Finder strip = find.byKey(
          const ValueKey<String>('decks-filter-strip'),
        );
        await tester.drag(strip, const Offset(-1000, 0));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(chip('due')).right,
          lessThanOrEqualTo(size.width - 20 + 0.01),
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
}
