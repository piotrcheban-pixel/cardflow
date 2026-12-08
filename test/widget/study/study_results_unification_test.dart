import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/session_completion_theme.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

/// P3-06 / AUD-18-09 (REDESIGN-30): итоги Study-режимов — часть той же
/// визуальной системы, что и `SessionCompletionView`.
///
/// Проверяется только презентационный контракт: мятная сцена с заголовком
/// системы завершения, тот же белый лист (общий компонент), действия внутри
/// листа, сохранённые счёт и список ошибок. Расчёт результатов, порядок
/// вопросов и навигация не проверяются — они не меняются.
void main() {
  setUpAll(loadTestFonts);

  List<Card> mistakes(int count) => <Card>[
    for (int index = 1; index <= count; index++)
      makeCard(
        id: 'card-$index',
        deckId: 'deck-1',
        front: 'Понятие $index',
        back: 'Определение $index',
      ),
  ];

  Widget host({
    required int accuracy,
    required int correct,
    required int total,
    required List<Card> errors,
    VoidCallback? onRepeat,
    VoidCallback? onDone,
  }) {
    return appWithHome(
      overrides: const <Override>[],
      home: Scaffold(
        body: StudyResultsView(
          accuracy: accuracy,
          correct: correct,
          total: total,
          mistakes: errors,
          onRepeatMistakes: onRepeat,
          onDone: onDone ?? () {},
        ),
      ),
    );
  }

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(child);
    await tester.pumpAndSettle();
  }

  testWidgets('итоги используют поверхность и лист системы завершения', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      host(
        accuracy: 25,
        correct: 2,
        total: 8,
        errors: mistakes(3),
        onRepeat: () {},
      ),
    );

    final Finder hero = find.byKey(
      const ValueKey<String>('study-results-hero'),
    );
    expect(hero, findsOneWidget, reason: 'мятная сцена итогов отсутствует');

    final BuildContext context = tester.element(hero);
    final Container container = tester.widget<Container>(hero);
    final BoxDecoration decoration = container.decoration! as BoxDecoration;
    expect(
      decoration.color,
      SessionCompletionTheme.mintSurface(context),
      reason: 'сцена итогов должна быть мятной поверхностью завершения',
    );

    // Тот же белый лист, что у завершения сессии (общий компонент).
    expect(
      find.byKey(const ValueKey<String>('completion-sheet')),
      findsOneWidget,
      reason: 'итоги должны рисоваться общим листом завершения',
    );
  });

  testWidgets('заголовок итогов — типографика системы завершения', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      host(accuracy: 100, correct: 4, total: 4, errors: const <Card>[]),
    );
    final AppLocalizations l10n = l10nOf(tester);
    final Finder title = find.text(l10n.testResultsTitle);
    expect(title, findsOneWidget);
    final BuildContext context = tester.element(title);
    final TextStyle expected = SessionCompletionTheme.heroTitle(context);
    final TextStyle actual = tester.widget<Text>(title).style!;
    expect(actual.fontFamily, expected.fontFamily);
    expect(actual.fontWeight, expected.fontWeight);
    expect(actual.fontSize, expected.fontSize);
  });

  testWidgets('действия живут внутри листа, счёт и ошибки сохранены', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      host(
        accuracy: 25,
        correct: 2,
        total: 8,
        errors: mistakes(2),
        onRepeat: () {},
      ),
    );
    final AppLocalizations l10n = l10nOf(tester);

    // Счёт и точность — прежние строки (контент не меняется).
    expect(find.text(l10n.studyResultsScore(2, 8)), findsOneWidget);
    expect(find.text(l10n.testAccuracy(25)), findsWidgets);
    expect(find.text(l10n.testErrorsCount(2)), findsOneWidget);
    expect(find.text(l10n.studyWrongListTitle), findsOneWidget);

    final Finder sheet = find.byKey(const ValueKey<String>('completion-sheet'));
    expect(
      find.descendant(
        of: sheet,
        matching: find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      ),
      findsOneWidget,
      reason: 'основное действие итогов должно быть в листе',
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.byKey(const ValueKey<String>('study-results-done')),
      ),
      findsOneWidget,
      reason: 'завершение должно быть в листе',
    );
  });

  testWidgets('пустой результат: без ошибок и без «Повторить ошибки»', (
    WidgetTester tester,
  ) async {
    await pump(
      tester,
      host(accuracy: 0, correct: 0, total: 0, errors: const <Card>[]),
    );
    final AppLocalizations l10n = l10nOf(tester);
    expect(find.text(l10n.testResultsTitle), findsOneWidget);
    expect(find.text(l10n.studyResultsScore(0, 0)), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('study-mistakes-list')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('study-repeat-mistakes')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('study-results-done')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('матрица 320–1536 × 100–150 %: без переполнений', (
    WidgetTester tester,
  ) async {
    const List<(Size, double)> matrix = <(Size, double)>[
      (Size(320, 720), 1),
      (Size(320, 720), 1.5),
      (Size(360, 800), 1.3),
      (Size(360, 800), 1.5),
      (Size(390, 844), 1),
      (Size(390, 844), 1.5),
      (Size(430, 932), 1),
      (Size(800, 600), 1),
      (Size(800, 600), 1.5),
      (Size(1280, 800), 1),
      // TG-10 (Study-итоги, RM-16): 1536×1152 не входил ни в одну матрицу.
      (Size(1536, 1152), 1),
      (Size(1536, 1152), 1.3),
    ];
    for (final (Size size, double scale) in matrix) {
      await pump(
        tester,
        host(
          accuracy: 25,
          correct: 2,
          total: 8,
          errors: mistakes(6),
          onRepeat: () {},
          onDone: () {},
        ),
        size: size,
        textScale: scale,
      );
      expect(
        tester.takeException(),
        isNull,
        reason:
            '${size.width.toInt()}×${size.height.toInt()}'
            '@${(scale * 100).round()} %: переполнение итогов',
      );
      expect(
        find.byKey(const ValueKey<String>('study-results-done')),
        findsOneWidget,
      );
    }
  });
}
