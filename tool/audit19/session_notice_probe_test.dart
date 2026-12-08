// REDESIGN-21 · Wave 1.2 · AUD-18-01 — доказательные рендеры «до/после».
//
// Не входит в CI (`tool/` и тег `golden`). Запуск:
//
//   fvm flutter test tool/audit19/session_notice_probe_test.dart --no-pub \
//       --update-goldens --tags golden \
//       --dart-define=AUD19_PHASE=before   (до исправления)
//       --dart-define=AUD19_PHASE=after    (после исправления)
//
// Пишет PNG в `Redesign/audit/fixes/wave1/AUD-18-01/screenshots/<phase>/`
// и геометрию в `.../evidence/geometry-<phase>.tsv`.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/ui/decks/deck_actions.dart' show showAppMessage;
import 'package:tezo/ui/decks/deck_screen.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../audit18/support.dart'
    show auditCardWith, drainExceptions, loadAuditFonts, setView, AuditView;

const String _phase = String.fromEnvironment(
  'AUD19_PHASE',
  defaultValue: 'before',
);

const String _pending = 'Карточка создана';

const String _longMessage =
    'Не удалось сохранить оценку: запись в журнал повторений временно '
    'недоступна. Проверьте свободное место на устройстве и повторите '
    'попытку — карточка и прогресс сессии не потеряны, ответ можно '
    'отправить ещё раз.';

const List<String> _answers = <String>[
  'Митохондрия',
  'Рибосома',
  'Хлоропласт',
  'Лизосома',
  'Гольджи',
  'Ядро',
  'Вакуоль',
  'Пластида',
];

/// Корень PNG относительно каталога этого теста (`tool/audit19/`).
final String _shotRoot =
    '../../Redesign/audit/fixes/wave1/AUD-18-01/screenshots/$_phase';

/// Абсолютный корень (для `Directory.createSync`).
String get _absRoot =>
    '${Directory.current.path}/Redesign/audit/fixes/wave1/AUD-18-01';

class _Row {
  _Row(this.scenario, this.viewport, this.scale, this.details);

  final String scenario;
  final String viewport;
  final double scale;
  final String details;
}

String _rect(Rect? value) => value == null
    ? '-'
    : '(${value.left.toStringAsFixed(1)},${value.top.toStringAsFixed(1)},'
          '${value.right.toStringAsFixed(1)},${value.bottom.toStringAsFixed(1)})';

Rect? _maybeRect(WidgetTester tester, Finder finder) =>
    finder.evaluate().isEmpty ? null : tester.getRect(finder.first);

/// Показывает сообщение ровно так, как это делает приложение.
///
/// Синхронный helper: `BuildContext` не пересекает async-gap теста
/// (`use_build_context_synchronously`).
void _showTestMessage(WidgetTester tester, String message) {
  final BuildContext context = tester.element(find.byType(DeckScreen));
  showAppMessage(context, message);
}

/// Переход тем же маршрутом без нажатия (длинный снекбар закрывает кнопку).
void _pushStudyRoute(WidgetTester tester, String location) {
  final BuildContext context = tester.element(find.byType(DeckScreen));
  GoRouter.of(context).push(location);
}

void main() {
  final List<_Row> rows = <_Row>[];

  setUpAll(() async {
    await loadAuditFonts();
  });

  tearDownAll(() {
    Directory('$_absRoot/evidence').createSync(recursive: true);
    final StringBuffer buffer = StringBuffer()
      ..writeln(
        'scenario\tviewport\tscale\tsnackbar\tnotice\tprimary'
        '\tnotice_overlap\tsnackbar_overlap\texceptions',
      );
    for (final _Row row in rows) {
      buffer.writeln(
        '${row.scenario}\t${row.viewport}\t${row.scale.toStringAsFixed(2)}'
        '\t${row.details}',
      );
    }
    File('$_absRoot/evidence/geometry-$_phase.tsv')
        .writeAsStringSync(buffer.toString());
  });

  List<Card> cards() => <Card>[
    for (var index = 0; index < _answers.length; index++)
      auditCardWith(
        id: '${index + 1}',
        front: 'Вопрос $index?',
        back: _answers[index],
      ),
  ];

  List<Override> overrides(List<Card> deck) => decksOverrides(
    deckRepository: FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-1',
          name: 'Биология клетки',
          totalCards: deck.length,
          inProgressCards: deck.length,
          dueCards: deck.length,
        ),
      ],
    ),
    cardRepository: FakeCardRepository(cards: deck),
    reviewRepository: FakeReviewRepository()..previousCard = deck.first,
    practiceRepository: FakePracticeRepository(),
  );

  Future<void> pumpDeck(
    WidgetTester tester,
    List<Card> deck, {
    AuditView view = const AuditView(Size(390, 844)),
    String message = _pending,
  }) async {
    setView(tester, view);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: overrides(deck),
        initialLocation: '/decks/deck-1',
      ),
    );
    await tester.pumpAndSettle();
    _showTestMessage(tester, message);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> openMode(
    WidgetTester tester,
    String modeKey, {
    Duration extra = Duration.zero,
  }) async {
    await tester.tap(find.byKey(const ValueKey<String>('deck-start-session')));
    await tester.pumpAndSettle();
    final Finder tile = find.byKey(ValueKey<String>(modeKey));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    if (extra > Duration.zero) {
      await tester.pump(extra);
    }
  }

  Future<void> capture(
    WidgetTester tester, {
    required String scenario,
    required AuditView view,
    required Finder primary,
  }) async {
    final List<String> errors = drainExceptions(tester);
    final Finder snackFinder = find.byType(SnackBar);
    final int snackCount = snackFinder.evaluate().length;
    final Rect? snack = snackCount == 0
        ? null
        : tester.getRect(snackFinder.first);
    final Rect? notice = _maybeRect(
      tester,
      find.byKey(const ValueKey<String>('session-notice')),
    );
    final Rect? primaryRect = _maybeRect(tester, primary);
    final bool overlap =
        notice != null && primaryRect != null && notice.overlaps(primaryRect);
    final bool snackbarOverlap =
        snack != null && primaryRect != null && snack.overlaps(primaryRect);
    final String details =
        '${_rect(snack)}\t${_rect(notice)}\t${_rect(primaryRect)}'
        '\t$overlap\t$snackbarOverlap\t${errors.join(" | ")}';
    rows.add(_Row(scenario, view.viewportLabel, view.scale, details));
    debugPrint(
      'AUD19 $_phase $scenario ${view.viewportLabel}: snacks=$snackCount '
      'snackbar=${_rect(snack)} notice=${_rect(notice)} '
      'primary=${_rect(primaryRect)} overlap=$overlap '
      'snackbarOverlap=$snackbarOverlap errors=${errors.join(" | ")}',
    );
    Directory('$_absRoot/screenshots/$_phase').createSync(recursive: true);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotRoot/$scenario.png'),
    );
  }

  testWidgets('S1 Classic 390×844', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await pumpDeck(tester, cards(), view: view);
    await openMode(tester, 'review-mode-classic');
    await capture(
      tester,
      scenario: 'classic_390x844',
      view: view,
      primary: find.byKey(const ValueKey<String>('review-reveal')),
    );
  });

  testWidgets('Classic long 320×720@150', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(320, 720), scale: 1.5);
    await pumpDeck(tester, cards(), view: view, message: _longMessage);
    // Длинный снекбар сам закрывает «Начать сессию» на 320×150, поэтому
    // переходим напрямую тем же маршрутом — сообщение остаётся активным.
    _pushStudyRoute(tester, '/decks/deck-1/study');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await capture(
      tester,
      scenario: 'classic_long_320x720_150',
      view: view,
      primary: find.byKey(const ValueKey<String>('review-reveal')),
    );
  });

  testWidgets('Classic desktop 1280×800', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(1280, 800));
    await pumpDeck(tester, cards(), view: view);
    await openMode(tester, 'review-mode-classic');
    await capture(
      tester,
      scenario: 'classic_1280x800',
      view: view,
      primary: find.byKey(const ValueKey<String>('review-reveal')),
    );
  });

  testWidgets('Typing 390×844', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await pumpDeck(tester, cards(), view: view);
    await openMode(tester, 'review-mode-typing');
    await capture(
      tester,
      scenario: 'typing_390x844',
      view: view,
      primary: find.byKey(const ValueKey<String>('study-action-dock')),
    );
  });

  testWidgets('Typing keyboard 390×844', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await pumpDeck(tester, cards(), view: view);
    await openMode(tester, 'review-mode-typing');
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await capture(
      tester,
      scenario: 'typing_keyboard_390x844',
      view: view,
      primary: find.byKey(const ValueKey<String>('study-action-dock')),
    );
    tester.view.resetViewInsets();
  });

  testWidgets('Test 390×844', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await pumpDeck(tester, cards(), view: view);
    await openMode(tester, 'review-mode-test');
    // Отвечаем, чтобы внизу появился док «Далее» — именно его перекрывал
    // снекбар в подтверждённом дефекте.
    await tester.tap(find.byKey(const ValueKey<String>('study-option-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await capture(
      tester,
      scenario: 'test_390x844',
      view: view,
      primary: find.byKey(const ValueKey<String>('study-action-dock')),
    );
  });

  testWidgets('TrueFalse 390×844', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await pumpDeck(tester, cards(), view: view);
    await openMode(tester, 'review-mode-true-false');
    await tester.tap(find.byKey(const ValueKey<String>('tf-true')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await capture(
      tester,
      scenario: 'true_false_390x844',
      view: view,
      primary: find.byKey(const ValueKey<String>('study-action-dock')),
    );
  });

  testWidgets('Match 390×844', (WidgetTester tester) async {
    const AuditView view = AuditView(Size(390, 844));
    await pumpDeck(tester, cards(), view: view);
    await openMode(tester, 'review-mode-match');
    await capture(
      tester,
      scenario: 'match_390x844',
      view: view,
      primary: find.byKey(const ValueKey<String>('match-grid')),
    );
  });
}
