import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_aura.dart';
import 'package:tezo/ui/decks/deck_cover_art.dart';
import 'package:tezo/ui/decks/deck_showcase_card.dart';
import 'package:tezo/ui/review/feed/feed_chrome.dart';
import 'package:tezo/ui/theme/app_contrast.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// B3 (orchestration ORCH3): генеративные обложки колод и мягкие ауры.
///
/// Инварианты: узор — чистая функция `deck.id` (одинаковый id → одинаковый
/// painter); пустое состояние и одна колода не бросают исключений;
/// `disableAnimations` ничего не ломает (визуал статичный, анимаций/таймеров
/// нет); аура — низкая непрозрачность, текст поверх неё держит AA.
void main() {
  group('DeckCoverSpec: детерминированность', () {
    test('одинаковый id → одинаковая спецификация', () {
      final DeckCoverSpec a = DeckCoverSpec.fromId('deck-42');
      final DeckCoverSpec b = DeckCoverSpec.fromId('deck-42');
      expect(a, b);
      expect(a.seed, b.seed);
      expect(a.pattern, b.pattern);
      expect(a.spacing, b.spacing);
      expect(a.tilt, b.tilt);
      expect(a.phase, b.phase);
      expect(a.hashCode, b.hashCode);
    });

    test('разные id → разные seed, встречаются разные узоры', () {
      final List<String> ids = <String>[
        'deck-1',
        'deck-2',
        'deck-3',
        'Биология клетки',
        '',
      ];
      final Set<int> seeds = ids.map(deckCoverSeed).toSet();
      expect(seeds.length, ids.length, reason: 'seed не должен схлопываться');
      final Set<DeckCoverPattern> patterns = ids
          .map((String id) => DeckCoverSpec.fromId(id).pattern)
          .toSet();
      expect(
        patterns.length,
        greaterThan(1),
        reason: 'узор — не одна и та же картинка для всех колод',
      );
    });

    test('seed — стабильный FNV-1a, а не hashCode платформы', () {
      expect(deckCoverSeed('deck-1'), deckCoverSeed('deck-1'));
      expect(deckCoverSeed('a'), isNot(deckCoverSeed('b')));
      // Пустая строка — начальное значение FNV-1a (31 бит).
      expect(deckCoverSeed(''), 0x011c9dc5);
    });
  });

  group('DeckCoverPainter: перерисовка только по делу', () {
    const Color accent = Color(0xFF315DEB);
    const Color mint = Color(0xFF0F8A6B);

    DeckCoverPainter painter(String id) => DeckCoverPainter(
      spec: DeckCoverSpec.fromId(id),
      accent: accent,
      secondary: mint,
      brightness: Brightness.light,
    );

    test('одинаковый id → shouldRepaint false (детерминированный узор)', () {
      expect(painter('deck-9').shouldRepaint(painter('deck-9')), isFalse);
    });

    test('другой id → shouldRepaint true', () {
      expect(painter('deck-9').shouldRepaint(painter('deck-10')), isTrue);
    });

    test('другая тема → shouldRepaint true (цвета темы)', () {
      final DeckCoverPainter light = painter('deck-9');
      final DeckCoverPainter dark = DeckCoverPainter(
        spec: light.spec,
        accent: accent,
        secondary: mint,
        brightness: Brightness.dark,
      );
      expect(light.shouldRepaint(dark), isTrue);
    });
  });

  Widget host(
    Widget child, {
    Brightness brightness = Brightness.light,
    bool disableAnimations = false,
    double textScale = 1,
  }) {
    return MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: ruLocalizationDelegates,
      theme: brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: disableAnimations,
        ),
        child: Scaffold(
          body: Center(child: SizedBox(width: 390, height: 240, child: child)),
        ),
      ),
    );
  }

  DeckCoverPainter painterOf(WidgetTester tester, String deckId) {
    final Finder paint = find.byKey(ValueKey<String>('deck-cover-$deckId'));
    expect(paint, findsOneWidget, reason: 'обложка колоды $deckId');
    final CustomPaint widget = tester.widget<CustomPaint>(paint);
    return widget.painter! as DeckCoverPainter;
  }

  testWidgets('обложка: один и тот же id даёт тот же seed и цвета темы', (
    WidgetTester tester,
  ) async {
    for (final Brightness brightness in Brightness.values) {
      await tester.pumpWidget(
        host(
          SizedBox(
            height: 150,
            child: DeckShowcaseCard(
              summary: makeSummary(
                id: 'deck-7',
                name: 'Биология',
                totalCards: 4,
                newCards: 2,
              ),
              onOpen: () {},
              onStudy: () {},
              onMenu: () {},
            ),
          ),
          brightness: brightness,
        ),
      );
      // Материал анимирует смену темы (AnimatedTheme, 200 мс): без settle
      // обложка получает цвета предыдущей темы.
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$brightness');

      final DeckCoverPainter first = painterOf(tester, 'deck-7');
      final ColorScheme scheme = brightness == Brightness.dark
          ? AppColors.darkScheme()
          : AppColors.lightScheme();
      expect(first.spec, DeckCoverSpec.fromId('deck-7'));
      expect(first.accent, AppColors.deckPrimary(scheme));
      expect(first.secondary, AppColors.deckMintFill(scheme));
      expect(first.brightness, brightness);
    }
  });

  testWidgets('все три узора рисуются без исключений', (
    WidgetTester tester,
  ) async {
    for (final DeckCoverPattern pattern in DeckCoverPattern.values) {
      await tester.pumpWidget(
        host(
          DeckCoverArt(
            deckId: 'deck-pattern-${pattern.name}',
            pattern: pattern,
          ),
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: pattern.name);
      expect(
        find.byKey(ValueKey<String>('deck-cover-deck-pattern-${pattern.name}')),
        findsOneWidget,
      );
    }
  });

  testWidgets('0 и 1 колода: обложки рисуются без исключений', (
    WidgetTester tester,
  ) async {
    // 0 колод: экрана витрины нет вовсе — пустое состояние.
    await tester.pumpWidget(host(const SizedBox.shrink()));
    expect(tester.takeException(), isNull);

    // 1 колода: ровно одна обложка, painter детерминирован.
    await tester.pumpWidget(
      host(
        DeckShowcaseCard(
          summary: makeSummary(
            id: 'only-deck',
            name: 'Единственная',
            totalCards: 0,
          ),
          onOpen: () {},
          onStudy: () {},
          onMenu: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(DeckCoverArt), findsOneWidget);
    expect(
      painterOf(tester, 'only-deck').spec,
      DeckCoverSpec.fromId('only-deck'),
    );
  });

  testWidgets('disableAnimations: статичный визуал без таймеров и анимаций', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      host(
        Column(
          children: <Widget>[
            const Expanded(child: AppHeaderAura()),
            SizedBox(
              height: 150,
              child: DeckShowcaseCard(
                summary: makeSummary(
                  id: 'deck-a11y',
                  name: 'Доступность',
                  totalCards: 3,
                ),
                onOpen: () {},
                onStudy: () {},
                onMenu: () {},
              ),
            ),
          ],
        ),
        disableAnimations: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.byType(DeckCoverArt), findsOneWidget);
    expect(find.byType(AppHeaderAura), findsOneWidget);
    // Постоянных анимаций/таймеров нет: кадров в очереди не остаётся.
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets('аура: низкая непрозрачность, тема-зависимая', (
    WidgetTester tester,
  ) async {
    final ColorScheme light = AppColors.lightScheme();
    final ColorScheme dark = AppColors.darkScheme();
    expect(AppHeaderAura.primaryAlpha(light), lessThanOrEqualTo(0.12));
    expect(AppHeaderAura.primaryAlpha(dark), lessThanOrEqualTo(0.2));
    expect(
      AppHeaderAura.primaryAlpha(dark),
      greaterThan(AppHeaderAura.primaryAlpha(light)),
      reason: 'в тёмной теме свечение чуть заметнее',
    );
    expect(
      AppHeaderAura.secondaryAlpha(dark),
      greaterThan(AppHeaderAura.secondaryAlpha(light)),
    );

    for (final (String name, ColorScheme scheme) in <(String, ColorScheme)>[
      ('light', light),
      ('dark', dark),
    ]) {
      await tester.pumpWidget(
        host(const AppHeaderAura(), brightness: scheme.brightness),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: name);

      final DecoratedBox primary = tester.widget<DecoratedBox>(
        find.byKey(const ValueKey<String>('app-header-aura-primary')),
      );
      final RadialGradient gradient =
          (primary.decoration as BoxDecoration).gradient! as RadialGradient;
      expect(
        gradient.colors.first.a,
        closeTo(AppHeaderAura.primaryAlpha(scheme), 0.001),
      );
      expect(
        gradient.colors.first.withValues(alpha: 1),
        AppColors.deckPrimary(scheme),
      );
      expect(gradient.colors.last.a, 0);
    }
  });

  testWidgets('B3 встроено: главная — аура в шапке и обложка на карточке', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Биология',
                totalCards: 3,
                newCards: 1,
              ),
            ],
          ),
        ),
        routes: decksRoutes(),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AppHeaderAura), findsOneWidget);
    expect(find.byType(DeckCoverArt), findsOneWidget);
  });

  testWidgets('B3 встроено: экран колоды — аура и обложка панели старта', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(id: 'deck-1', name: 'Биология'),
            ],
          ),
        ),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AppHeaderAura), findsOneWidget);
    expect(find.byType(DeckCoverArt), findsOneWidget);
  });

  testWidgets('B3 встроено: шапка ленты — аура под названием и счётчиками', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          body: FeedHeader(
            title: 'Биология',
            position: 1,
            total: 3,
            onClose: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AppHeaderAura), findsOneWidget);
  });

  testWidgets('текст поверх ауры держит AA (худший случай — центр пятна)', (
    WidgetTester tester,
  ) async {
    for (final ColorScheme scheme in <ColorScheme>[
      AppColors.lightScheme(),
      AppColors.darkScheme(),
    ]) {
      final Color tinted = Color.alphaBlend(
        AppColors.deckPrimary(scheme)
            .withValues(alpha: AppHeaderAura.primaryAlpha(scheme)),
        AppColors.deckCanvas(scheme),
      );
      expect(
        contrastRatio(AppColors.deckTextPrimary(scheme), tinted),
        greaterThanOrEqualTo(4.5),
        reason: '${scheme.brightness}: текст на ауре',
      );
    }
  });
}
