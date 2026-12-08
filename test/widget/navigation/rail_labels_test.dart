// CF-19 (REDESIGN-17 · Wave 3): раскрываемая навигационная рейка 640–1024 px.
//
// Дефект: на 800×600 навигация — семь иконок без подписей, а единственный
// способ узнать назначение — Tooltip по hover; на планшете hover нет.
//
// Контракт: в диапазоне 640–1023 px по умолчанию компактная рейка с явной
// кнопкой раскрытия/сворачивания; при раскрытии — текстовые подписи всех семи
// пунктов; управление мышью, касанием и клавиатурой; раскрытие не перекрывает
// контент; маршруты, порядок, иконки и семантика разделов сохраняются; на
// телефоне (< 640) и широком десктопе (≥ 1024) поведение прежнее.
library;

import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/archive_screen.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:tezo/ui/generation/generation_diagnostics_screen.dart';
import 'package:tezo/ui/generation/generation_screen.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/session/session_constructor_screen.dart';
import 'package:tezo/ui/settings/settings_screen.dart';
import 'package:tezo/ui/shell/app_sidebar.dart';
import 'package:tezo/ui/shell/app_top_header.dart';
import 'package:tezo/ui/statistics/statistics_screen.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/settings_fakes.dart';

/// Ключи пунктов рейки — прежние (ветки 0/1/2, маршруты вне оболочки).
const List<String> _itemKeys = <String>[
  'shell-rail-0',
  'shell-rail-/archive',
  'shell-rail-/generate',
  'shell-rail-/constructor',
  'shell-rail-/diagnostics',
  'shell-rail-1',
  'shell-rail-2',
];

void main() {
  List<Override> overrides() => <Override>[
    ...decksOverrides(
      deckRepository: FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(id: 'deck-1', name: 'Испанский', totalCards: 1),
        ],
      ),
      statisticsRepository: FakeStatisticsRepository(),
    ),
  ];

  Future<void> pumpShell(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
    String location = AppRoutes.decksPath,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithAppRouter(overrides: overrides(), initialLocation: location),
    );
    await tester.pumpAndSettle();
  }

  final Finder rail = find.byType(AppNavRail);
  final Finder toggle = find.byKey(const ValueKey<String>('shell-rail-toggle'));

  AppLocalizations l10n(WidgetTester tester) => l10nOf(tester);

  List<String> navLabels(AppLocalizations strings) => <String>[
    strings.navDecks,
    strings.navArchive,
    strings.navAi,
    strings.navConstructor,
    strings.navDiagnostics,
    strings.navStatistics,
    strings.navSettings,
  ];

  Finder railItem(int index) => find.byKey(ValueKey<String>(_itemKeys[index]));

  Finder labelInRail(String label) =>
      find.descendant(of: rail, matching: find.text(label));

  double railWidth(WidgetTester tester) => tester.getSize(rail).width;

  Future<void> expandRail(WidgetTester tester) async {
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }

  Future<void> pressEsc(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  group('компактное состояние 640–1023', () {
    for (final (String name, Size size) in <(String, Size)>[
      ('640×800', const Size(640, 800)),
      ('800×600', const Size(800, 600)),
      ('1000×700', const Size(1000, 700)),
    ]) {
      testWidgets('$name: по умолчанию рейка без подписей и без hover', (
        WidgetTester tester,
      ) async {
        await pumpShell(tester, size: size);
        final AppLocalizations strings = l10n(tester);

        expect(rail, findsOneWidget);
        expect(find.byType(AppSidebar), findsNothing);
        expect(tester.takeException(), isNull);

        // Компактная рейка: только иконки.
        expect(railWidth(tester), AppSizes.navRailWidth);
        for (final String label in navLabels(strings)) {
          expect(
            labelInRail(label),
            findsNothing,
            reason: '$name: в свёрнутой рейке не должно быть подписи «$label»',
          );
        }
        // Все семь пунктов на месте (ключи сохранены).
        for (final String key in _itemKeys) {
          expect(
            find.descendant(
              of: rail,
              matching: find.byKey(ValueKey<String>(key)),
            ),
            findsOneWidget,
            reason: '$name: пункт $key пропал из рейки',
          );
        }
        // Явная кнопка раскрытия — не hover.
        expect(toggle, findsOneWidget);
        expect(
          tester.getSize(toggle).width,
          greaterThanOrEqualTo(44),
          reason: '$name: цель кнопки раскрытия меньше 44 px',
        );
        expect(
          tester.getSize(toggle).height,
          greaterThanOrEqualTo(44),
          reason: '$name: цель кнопки раскрытия меньше 44 px',
        );
        expect(find.byTooltip(strings.shellExpandNavTooltip), findsOneWidget);
        expect(find.byTooltip(strings.shellCollapseNavTooltip), findsNothing);
      });
    }

    testWidgets('иконки и порядок пунктов сохранены', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(800, 600));
      final List<IconData> icons = <IconData>[
        Icons.view_agenda, // «Колоды» — выбранная ветка
        Icons.archive_outlined,
        Icons.auto_awesome_outlined,
        Icons.tune_outlined,
        Icons.receipt_long_outlined,
        Icons.insights_outlined,
        Icons.settings_outlined,
      ];
      double previousTop = -1;
      for (var index = 0; index < icons.length; index++) {
        final Finder icon = find.descendant(
          of: railItem(index),
          matching: find.byIcon(icons[index]),
        );
        expect(
          icon,
          findsOneWidget,
          reason: 'пункт ${_itemKeys[index]}: иконка изменена',
        );
        final double top = tester.getTopLeft(icon).dy;
        expect(
          top,
          greaterThan(previousTop),
          reason: 'пункт ${_itemKeys[index]}: порядок пунктов изменён',
        );
        previousTop = top;
      }
    });
  });

  group('раскрытие и сворачивание', () {
    testWidgets('кнопка раскрывает подписи всех семи пунктов и сворачивает', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(800, 600));
      final AppLocalizations strings = l10n(tester);

      await expandRail(tester);

      expect(
        railWidth(tester),
        greaterThanOrEqualTo(200),
        reason: 'раскрытая рейка обязана быть шире компактной',
      );
      expect(railWidth(tester), lessThanOrEqualTo(264));
      for (final String label in navLabels(strings)) {
        expect(
          labelInRail(label),
          findsOneWidget,
          reason: 'в раскрытой рейке нет подписи «$label»',
        );
      }
      expect(find.byTooltip(strings.shellCollapseNavTooltip), findsOneWidget);
      expect(find.byTooltip(strings.shellExpandNavTooltip), findsNothing);
      expect(tester.takeException(), isNull);

      // Повторное нажатие возвращает компактный вид.
      await expandRail(tester);
      expect(railWidth(tester), AppSizes.navRailWidth);
      for (final String label in navLabels(strings)) {
        expect(labelInRail(label), findsNothing, reason: label);
      }
      expect(find.byTooltip(strings.shellExpandNavTooltip), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('подписи не зависят от hover: наведение не раскрывает рейку', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(800, 600));
      final AppLocalizations strings = l10n(tester);

      // Наводим мышь на пункт: подсказка — дополнение, а не замена подписям.
      final TestGesture gesture = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(tester.getCenter(railItem(5)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(
        railWidth(tester),
        AppSizes.navRailWidth,
        reason: 'hover не должен раскрывать рейку',
      );

      // Уводим мышь: подсказка не превращается в постоянную подпись —
      // для подписей нужно явное раскрытие.
      await gesture.moveTo(const Offset(1, 1));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(
        labelInRail(strings.navStatistics),
        findsNothing,
        reason: 'подпись появляется только после явного раскрытия',
      );

      // Явное раскрытие доступно без hover.
      await expandRail(tester);
      expect(labelInRail(strings.navStatistics), findsOneWidget);
    });

    testWidgets('касание, мышь и клавиатура управляют раскрытием', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(800, 600));

      // Касание.
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(railWidth(tester), greaterThan(AppSizes.navRailWidth));

      // Мышь.
      await tester.tap(toggle, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(railWidth(tester), AppSizes.navRailWidth);

      // Клавиатура: фокус на кнопке + Enter.
      final IconButton button = tester.widget<IconButton>(toggle);
      expect(
        button.focusNode,
        isNotNull,
        reason: 'кнопка раскрытия обязана быть доступна клавиатуре',
      );
      button.focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        railWidth(tester),
        greaterThan(AppSizes.navRailWidth),
        reason: 'Enter на кнопке раскрытия должен раскрывать рейку',
      );
    });
  });

  group('клавиатура и семантика', () {
    testWidgets('пункты активируются с клавиатуры (Enter/Space)', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(800, 600));
      await expandRail(tester);

      final InkWell statistics = tester.widget<InkWell>(railItem(5));
      expect(
        statistics.focusNode,
        isNotNull,
        reason: 'пункт рейки обязан принимать фокус с клавиатуры',
      );
      statistics.focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(StatisticsScreen), findsOneWidget);

      final InkWell decks = tester.widget<InkWell>(railItem(0));
      decks.focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(find.byType(DecksScreen), findsOneWidget);
    });

    testWidgets('семантика: кнопка, выбранное состояние, подпись', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(800, 600));
      final AppLocalizations strings = l10n(tester);

      // Свёрнутая рейка: подпись читается скринридером, хотя текста нет.
      final collapsed = tester.getSemantics(railItem(5));
      expect(collapsed.label, contains(strings.navStatistics));
      expect(collapsed.flagsCollection.isButton, isTrue);
      expect(
        collapsed.flagsCollection.isSelected,
        ui.Tristate.isFalse,
        reason: 'невыбранный пункт не должен быть selected',
      );

      // Выбранная ветка помечена.
      expect(
        tester.getSemantics(railItem(0)).flagsCollection.isSelected,
        ui.Tristate.isTrue,
      );

      await expandRail(tester);
      expect(
        tester.getSemantics(railItem(5)).label,
        contains(strings.navStatistics),
      );
    });
  });

  group('маршруты всех семи пунктов', () {
    testWidgets('переходы сохранены', (WidgetTester tester) async {
      await pumpShell(tester, size: const Size(800, 600));
      await expandRail(tester);

      // Ветки оболочки.
      await tester.tap(railItem(5));
      await tester.pumpAndSettle();
      expect(find.byType(StatisticsScreen), findsOneWidget);
      await tester.tap(railItem(6));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      await tester.tap(railItem(0));
      await tester.pumpAndSettle();
      expect(find.byType(DecksScreen), findsOneWidget);

      // Маршруты верхнего уровня поверх оболочки.
      for (final (int index, Type screen) in <(int, Type)>[
        (1, ArchiveScreen),
        (2, GenerationScreen),
        (3, SessionConstructorScreen),
        (4, GenerationDiagnosticsScreen),
      ]) {
        await tester.tap(railItem(index));
        await tester.pumpAndSettle();
        expect(
          find.byType(screen),
          findsOneWidget,
          reason: 'пункт ${_itemKeys[index]} не открыл $screen',
        );
        await pressEsc(tester);
        expect(find.byType(DecksScreen), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('раскрытие не перекрывает контент', () {
    for (final Size size in const <Size>[Size(640, 800), Size(800, 600)]) {
      testWidgets(
        '${size.width.toInt()}×${size.height.toInt()}: контент рядом',
        (WidgetTester tester) async {
          await pumpShell(tester, size: size);
          await expandRail(tester);

          final Rect railRect = tester.getRect(rail);
          final Rect headerRect = tester.getRect(find.byType(AppTopHeader));
          final Rect contentRect = tester.getRect(find.byType(DecksScreen));

          expect(
            railRect.right,
            lessThanOrEqualTo(headerRect.left + 0.5),
            reason: 'рейка перекрывает шапку',
          );
          expect(
            railRect.right,
            lessThanOrEqualTo(contentRect.left + 0.5),
            reason: 'рейка перекрывает контент',
          );
          expect(
            railRect.right + contentRect.width,
            closeTo(size.width, 1),
            reason: 'контент обязан занимать остаток ширины окна',
          );
          expect(railRect.bottom, lessThanOrEqualTo(size.height));
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('границы адаптивности', () {
    testWidgets('640–1023 — рейка, 1024+ — прежняя боковая панель', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(640, 800));
      expect(rail, findsOneWidget);
      expect(find.byType(AppSidebar), findsNothing);

      await pumpShell(tester, size: const Size(800, 600));
      expect(rail, findsOneWidget);
      expect(find.byType(AppSidebar), findsNothing);

      await pumpShell(tester, size: const Size(1024, 768));
      expect(rail, findsNothing);
      expect(find.byType(AppSidebar), findsOneWidget);

      await pumpShell(tester, size: const Size(1280, 800));
      expect(rail, findsNothing);
      expect(find.byType(AppSidebar), findsOneWidget);
    });

    testWidgets('телефон: поведение прежнее (Drawer, рейки нет)', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(390, 844));
      final AppLocalizations strings = l10n(tester);

      expect(rail, findsNothing);
      expect(find.byType(AppSidebar), findsNothing);
      await tester.tap(find.byTooltip(strings.shellOpenNavTooltip));
      await tester.pumpAndSettle();
      expect(find.byType(AppSidebar), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('масштаб 100/130/150 %', () {
    for (final double scale in <double>[1, 1.3, 1.5]) {
      testWidgets('800×600 ${(scale * 100).round()} %: подписи читаются', (
        WidgetTester tester,
      ) async {
        await pumpShell(tester, size: const Size(800, 600), textScale: scale);
        final AppLocalizations strings = l10n(tester);
        await expandRail(tester);

        expect(tester.takeException(), isNull, reason: 'переполнение рейки');
        expect(railWidth(tester), lessThanOrEqualTo(264));
        for (final String label in navLabels(strings)) {
          final Finder text = labelInRail(label);
          expect(text, findsOneWidget, reason: 'нет подписи «$label»');
          final RenderParagraph paragraph = tester
              .renderObject<RenderParagraph>(text);
          expect(
            paragraph.didExceedMaxLines,
            isFalse,
            reason: 'подпись «$label» обрезана на ${(scale * 100).round()} %',
          );
          final Rect rect = tester.getRect(text);
          final Rect railRect = tester.getRect(rail);
          expect(
            rect.right,
            lessThanOrEqualTo(railRect.right + 0.5),
            reason: 'подпись «$label» выходит за рейку',
          );
        }
        // Кнопка сворачивания остаётся достижимой.
        expect(toggle.hitTestable(), findsOneWidget);
      });
    }

    testWidgets('640×800 150 %: раскрытая рейка не даёт overflow', (
      WidgetTester tester,
    ) async {
      await pumpShell(tester, size: const Size(640, 800), textScale: 1.5);
      await expandRail(tester);
      expect(tester.takeException(), isNull);
      expect(railWidth(tester), lessThanOrEqualTo(264));
    });
  });
}
