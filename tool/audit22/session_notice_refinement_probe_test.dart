// REDESIGN-22 · AUD-18-01 refinement — доказательные рендеры «до/после».
//
// Не входит в CI (`tool/` и тег `golden`). Запуск:
//
//   fvm flutter test tool/audit22/session_notice_refinement_probe_test.dart \
//       --no-pub --update-goldens --tags golden \
//       --dart-define=AUD22_PHASE=before   (до исправления)
//       --dart-define=AUD22_PHASE=after    (после исправления)
//
// Пишет PNG в
// `Redesign/audit/fixes/wave1/AUD-18-01-refinement/screenshots/<phase>/`
// и геометрию в `.../evidence/geometry-<phase>.tsv`.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/review/feed/feed_progress_rail.dart';

import '../../test/helpers/pump_app.dart';
import '../../test/helpers/session_notice_harness.dart';
import '../audit18/support.dart'
    show AuditView, drainExceptions, loadAuditFonts, setView;

const String _phase = String.fromEnvironment(
  'AUD22_PHASE',
  defaultValue: 'before',
);

const String _root = 'Redesign/audit/fixes/wave1/AUD-18-01-refinement';

/// Корень PNG относительно каталога этого теста (`tool/audit22/`).
const String _goldenRoot = '../../$_root';

String get _absRoot => '${Directory.current.path}/$_root';

class _Row {
  _Row({
    required this.scenario,
    required this.viewport,
    required this.scale,
    required this.card,
    required this.notice,
    required this.dock,
    required this.cardOverlap,
    required this.dockOverlap,
    required this.exceptions,
  });

  final String scenario;
  final String viewport;
  final double scale;
  final Rect? card;
  final Rect? notice;
  final Rect? dock;
  final bool cardOverlap;
  final bool dockOverlap;
  final String exceptions;
}

String _rect(Rect? value) => value == null
    ? '-'
    : '(${value.left.toStringAsFixed(1)},${value.top.toStringAsFixed(1)},'
          '${value.right.toStringAsFixed(1)},${value.bottom.toStringAsFixed(1)})';

Rect? _maybeRect(WidgetTester tester, Finder finder) =>
    finder.evaluate().isEmpty ? null : tester.getRect(finder.first);

void main() {
  final List<_Row> rows = <_Row>[];

  setUpAll(() async {
    await loadAuditFonts();
  });

  tearDownAll(() {
    Directory('$_absRoot/evidence').createSync(recursive: true);
    final StringBuffer buffer = StringBuffer()
      ..writeln(
        'scenario\tviewport\tscale\tcard\tnotice\tdock\t'
        'card_overlap\tdock_overlap\texceptions',
      );
    for (final _Row row in rows) {
      buffer.writeln(
        '${row.scenario}\t${row.viewport}\t'
        '${row.scale.toStringAsFixed(2)}\t${_rect(row.card)}\t'
        '${_rect(row.notice)}\t${_rect(row.dock)}\t'
        '${row.cardOverlap}\t${row.dockOverlap}\t${row.exceptions}',
      );
    }
    File('$_absRoot/evidence/geometry-$_phase.tsv')
        .writeAsStringSync(buffer.toString());
  });

  Future<void> capture(
    WidgetTester tester, {
    required String scenario,
    required Size size,
    required double scale,
    required SessionMode mode,
  }) async {
    final List<String> errors = drainExceptions(tester);
    final Finder noticeFinder = find.byKey(
      const ValueKey<String>('session-notice'),
    );
    final Finder cardFinder = mode == SessionMode.feed
        ? find.byKey(const ValueKey<String>('feed-card'))
        : find.byKey(const ValueKey<String>('review-card'));
    final Finder dockFinder = switch (mode) {
      SessionMode.classic => find.byKey(
        const ValueKey<String>('review-reveal'),
      ),
      SessionMode.practice => find.byKey(
        const ValueKey<String>('practice-reveal'),
      ),
      SessionMode.feed => find.byType(FeedProgressRail),
    };
    final Rect? card = _maybeRect(tester, cardFinder);
    final Rect? notice = _maybeRect(tester, noticeFinder);
    final Rect? dock = _maybeRect(tester, dockFinder);
    final bool cardOverlap =
        notice != null && card != null && notice.overlaps(card);
    final bool dockOverlap =
        notice != null && dock != null && notice.overlaps(dock);
    rows.add(
      _Row(
        scenario: scenario,
        viewport: '${size.width.toInt()}×${size.height.toInt()}',
        scale: scale,
        card: card,
        notice: notice,
        dock: dock,
        cardOverlap: cardOverlap,
        dockOverlap: dockOverlap,
        exceptions: errors.join(' | '),
      ),
    );
    debugPrint(
      'AUD22 $_phase $scenario ${size.width.toInt()}×${size.height.toInt()}'
      '@${(scale * 100).round()}%: card=${_rect(card)} '
      'notice=${_rect(notice)} dock=${_rect(dock)} '
      'cardOverlap=$cardOverlap dockOverlap=$dockOverlap '
      'errors=${errors.join(" | ")}',
    );
    Directory('$_absRoot/screenshots/$_phase').createSync(recursive: true);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_goldenRoot/screenshots/$_phase/$scenario.png'),
    );
  }

  Future<void> renderSession(
    WidgetTester tester, {
    required String scenario,
    required SessionMode mode,
    required Size size,
    required double scale,
    String? message = kLongSessionMessage,
    AppMessageAction? action,
    List<Card>? cards,
  }) async {
    final List<Card> deck = cards ?? noticeCards();
    setView(tester, AuditView(size, scale: scale));
    AppMessageRelay.takeActive();
    if (message != null) {
      AppMessageRelay.remember(message, action: action);
    }
    await tester.pumpWidget(
      appWithRouter(
        overrides: noticeOverrides(cards: deck),
        routes: decksRoutes(),
        initialLocation: sessionRoute(mode),
      ),
    );
    await tester.pumpAndSettle();
    await capture(
      tester,
      scenario: scenario,
      size: size,
      scale: scale,
      mode: mode,
    );
  }

  testWidgets('Classic long 390×844', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'classic_390x844_100',
      mode: SessionMode.classic,
      size: const Size(390, 844),
      scale: 1,
    );
  });

  testWidgets('Classic long 320×720@150', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'classic_320x720_150',
      mode: SessionMode.classic,
      size: const Size(320, 720),
      scale: 1.5,
    );
  });

  testWidgets('Practice long 390×844', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'practice_390x844_100',
      mode: SessionMode.practice,
      size: const Size(390, 844),
      scale: 1,
    );
  });

  testWidgets('Practice long 320×720@150', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'practice_320x720_150',
      mode: SessionMode.practice,
      size: const Size(320, 720),
      scale: 1.5,
    );
  });

  testWidgets('Feed long 390×844', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'feed_390x844_100',
      mode: SessionMode.feed,
      size: const Size(390, 844),
      scale: 1,
    );
  });

  testWidgets('Feed long 320×720@150', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'feed_320x720_150',
      mode: SessionMode.feed,
      size: const Size(320, 720),
      scale: 1.5,
    );
  });

  testWidgets('Classic undo 390×844', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'classic_undo_390x844_100',
      mode: SessionMode.classic,
      size: const Size(390, 844),
      scale: 1,
      message: 'Колода в архиве',
      action: const UndoDeckArchiveAction('deck-1'),
    );
  });

  testWidgets('Classic undo 320×720@150', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'classic_undo_320x720_150',
      mode: SessionMode.classic,
      size: const Size(320, 720),
      scale: 1.5,
      message: 'Колода в архиве',
      action: const UndoDeckArchiveAction('deck-1'),
    );
  });

  testWidgets('Classic empty 390×844', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'classic_empty_390x844_100',
      mode: SessionMode.classic,
      size: const Size(390, 844),
      scale: 1,
      message: kShortSessionMessage,
      cards: noticeCards(count: 1, dueInPast: false),
    );
  });

  testWidgets('Practice empty 390×844', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'practice_empty_390x844_100',
      mode: SessionMode.practice,
      size: const Size(390, 844),
      scale: 1,
      message: kShortSessionMessage,
      cards: const <Card>[],
    );
  });

  testWidgets('Feed empty 390×844', (WidgetTester tester) async {
    await renderSession(
      tester,
      scenario: 'feed_empty_390x844_100',
      mode: SessionMode.feed,
      size: const Size(390, 844),
      scale: 1,
      message: kShortSessionMessage,
      cards: const <Card>[],
    );
  });
}
