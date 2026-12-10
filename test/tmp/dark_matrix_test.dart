import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_data.dart';
import 'package:tezo/ui/review/completion/session_completion_view.dart';
import 'package:tezo/ui/theme/app_theme.dart';

import '../helpers/decks_fakes.dart';
import '../helpers/pump_app.dart';
import '../helpers/review_fakes.dart';

/// ВРЕМЕННЫЙ harness (ADR-095): PNG-матрица тёмной темы.
///
/// Снимает восемь экранов (`/`, `/decks/deck-1`, `/decks/deck-1/feed`,
/// `/statistics`, `/settings`, `/generate`, `/decks/deck-1/study`,
/// `/decks/deck-1/test`) при 390×844 и 320×720 в обеих темах.
/// Реальные шрифты Inter/Manrope подкладываются через `FontLoader`, чтобы
/// сравнение шло по кириллице, а не по тестовому `Ahem`.
///
/// Запуск: `fvm flutter test --no-pub test/tmp/dark_matrix_test.dart`
/// Результат: `orchestration/runtime/corrective/dark-matrix/`.
void main() {
  final Directory out = Directory(
    'orchestration/runtime/corrective/dark-matrix',
  );
  final List<Map<String, Object>> report = <Map<String, Object>>[];

  setUpAll(() async {
    final FontLoader inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    final FontLoader manrope = FontLoader('Manrope')
      ..addFont(rootBundle.load('assets/fonts/Manrope-Variable.ttf'));
    await inter.load();
    await manrope.load();
  });

  List<Card> cards(int count) => <Card>[
    for (var index = 0; index < count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Вопрос $index: что такое электрическое напряжение?',
        back: 'Напряжение — работа поля по переносу единичного заряда.',
        createdAt: DateTime.utc(2026, 11, 1, 10, index),
        due: DateTime.utc(2026, 11, 20, 10, index),
        state: index < 4 ? CardState.newCard : CardState.review,
      ),
  ];

  /// Тот же датасет, что в `final-pass` (для светлых снимков).
  ///
  /// `inProgressCards` = 0 у обеих колод намеренно: счетчики витрины
  /// (`28 в процессе`) считаются как `total - new`, а фильтр «В процессе» —
  /// по `inProgressCards`. В `final-pass` фильтр показывал 0.
  List<Override> overrides() => decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Электротехника и электроснабжение',
          totalCards: 12,
          newCards: 4,
          inProgressCards: 0,
          dueCards: 8,
        ),
        makeSummary(
          id: 'deck-2',
          name: 'Биология клетки',
          totalCards: 40,
          newCards: 12,
          inProgressCards: 0,
          dueCards: 28,
        ),
      ],
    ),
    cardRepository: FakeCardRepository(cards: cards(12)),
    reviewRepository: FakeReviewRepository(),
  );

  Future<void> shoot(
    WidgetTester tester, {
    required String name,
    required ui.Size size,
    required String route,
    required ui.Brightness brightness,
  }) async {
    final GlobalKey key = GlobalKey();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: appWithAppRouter(
          overrides: overrides(),
          initialLocation: route,
        ),
      ),
    );
    for (var frame = 0; frame < 24; frame++) {
      await tester.pump(const Duration(milliseconds: 40));
    }

    final RenderRepaintBoundary boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    ByteData? data;
    await tester.runAsync(() async {
      final ui.Image image = await boundary.toImage(pixelRatio: 2);
      data = await image.toByteData(format: ui.ImageByteFormat.png);
    });
    out.createSync(recursive: true);
    final File file = File('${out.path}/$name.png');
    file.writeAsBytesSync(data!.buffer.asUint8List(), flush: true);
    report.add(<String, Object>{
      'name': name,
      'route': route,
      'size': '${size.width.toInt()}x${size.height.toInt()}',
      'theme': brightness.name,
      'bytes': file.lengthSync(),
    });
  }

  testWidgets('dark matrix: 8 screens × 2 sizes × 2 themes', (
    WidgetTester tester,
  ) async {
    const Map<String, String> screens = <String, String>{
      'decks': '/',
      'deck': '/decks/deck-1',
      'feed': '/decks/deck-1/feed',
      'stats': '/statistics',
      'settings': '/settings',
      'generate': '/generate',
      'study': '/decks/deck-1/study',
      'test': '/decks/deck-1/test',
    };
    for (final ui.Size size in <ui.Size>[
      const ui.Size(390, 844),
      const ui.Size(320, 720),
    ]) {
      final String width = size.width.toInt().toString();
      for (final ui.Brightness brightness in <ui.Brightness>[
        ui.Brightness.light,
        ui.Brightness.dark,
      ]) {
        for (final MapEntry<String, String> screen in screens.entries) {
          await shoot(
            tester,
            name: '${screen.key}-$width-${brightness.name}',
            size: size,
            route: screen.value,
            brightness: brightness,
          );
        }
      }
    }
    final File manifest = File('${out.path}/manifest.json');
    manifest.writeAsStringSync(
      report.map((Map<String, Object> item) => item.toString()).join('\n'),
    );
    // ignore: avoid_print
    print('DARK_MATRIX_FILES ${report.length}');
    for (final Map<String, Object> item in report) {
      // ignore: avoid_print
      print('DARK_MATRIX ${item['name']} ${item['bytes']}B');
    }
  });

  testWidgets('dark matrix: completion (semantic segments)', (
    WidgetTester tester,
  ) async {
    for (final ui.Brightness brightness in <ui.Brightness>[
      ui.Brightness.light,
      ui.Brightness.dark,
    ]) {
      final GlobalKey key = GlobalKey();
      tester.view.physicalSize = const ui.Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ru'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: ruLocalizationDelegates,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            home: Scaffold(
              body: SessionCompletionView(
                data: const ClassicCompletion(
                  ratedCount: 8,
                  totalCount: 12,
                  ratingCounts: SessionRatingCounts(
                    again: 2,
                    hard: 1,
                    good: 4,
                    easy: 1,
                  ),
                  elapsed: Duration(minutes: 3, seconds: 24),
                  origin: SessionOrigin.deck,
                ),
                onPrimary: _noop,
                onUndo: _noop,
              ),
            ),
          ),
        ),
      );
      for (var frame = 0; frame < 24; frame++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      final RenderRepaintBoundary boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      ByteData? data;
      await tester.runAsync(() async {
        final ui.Image image = await boundary.toImage(pixelRatio: 2);
        data = await image.toByteData(format: ui.ImageByteFormat.png);
      });
      out.createSync(recursive: true);
      final File file = File(
        '${out.path}/completion-390-${brightness.name}.png',
      );
      file.writeAsBytesSync(data!.buffer.asUint8List(), flush: true);
      // ignore: avoid_print
      print(
        'DARK_MATRIX completion-390-${brightness.name} '
        '${file.lengthSync()}B',
      );
    }
  });
}

void _noop() {}
