// REDESIGN-30 · P3-06: реконструкция прежней реализации итогов Study.
//
// Прежний `StudyResultsView` до правки R30 собирался из публичных компонентов
// (`AppPanel` + `AppIconBadge` + `AppActionBar`) — код ниже перенесён дословно
// из `study_session_chrome.dart` до REDESIGN-30. Рендер показывает реальное
// состояние «до» без изменения `lib/`.
//
//   fvm flutter test tool/redesign30/shots_study_legacy_test.dart \
//       --no-pub --update-goldens --tags golden
@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/cards/content/card_text.dart';
import 'package:tezo/ui/components/app_action_bar.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/test_fonts.dart';
import '../audit14/support.dart';

const String _root = '../../Redesign/audit/final/r30';

List<Card> mistakes(int count) => <Card>[
  for (int index = 1; index <= count; index++)
    makeCard(
      id: 'card-$index',
      deckId: 'deck-1',
      front: 'Понятие $index: что означает этот термин?',
      back: 'Определение $index в одно короткое предложение.',
    ),
];

Future<void> _shoot(WidgetTester tester, String phase, String name) async {
  while (tester.takeException() != null) {}
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$phase/p3-06-study-results/$name.png'),
  );
}

void main() {
  setUpAll(loadTestFonts);

  const List<(String, Size, double)> cases = <(String, Size, double)>[
    ('legacy_390x844_100', Size(390, 844), 1),
    ('legacy_320x720_150', Size(320, 720), 1.5),
    ('legacy_800x600_100', Size(800, 600), 1),
  ];

  testWidgets('P3-06: до (реконструкция прежней реализации)', (
    WidgetTester tester,
  ) async {
    for (final (String label, Size size, double scale) in cases) {
      setView(tester, logicalSize: size, textScale: scale);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        appWithHome(
          overrides: const [],
          home: Scaffold(
            body: _LegacyStudyResults(
              accuracy: 25,
              correct: 2,
              total: 8,
              mistakes: mistakes(3),
              onRepeatMistakes: () {},
              onDone: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _shoot(tester, 'before', label);
    }
  });

  testWidgets('P3-06: после (текущая реализация)', (WidgetTester tester) async {
    for (final (String label, Size size, double scale) in cases) {
      setView(tester, logicalSize: size, textScale: scale);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        appWithHome(
          overrides: const [],
          home: Scaffold(
            body: StudyResultsView(
              accuracy: 25,
              correct: 2,
              total: 8,
              mistakes: mistakes(3),
              onRepeatMistakes: () {},
              onDone: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _shoot(tester, 'after', 'legacy_${label.substring(7)}');
    }
  });
}

/// Прежний `StudyResultsView` (код до REDESIGN-30, дословно).
class _LegacyStudyResults extends StatelessWidget {
  const _LegacyStudyResults({
    required this.accuracy,
    required this.correct,
    required this.total,
    required this.mistakes,
    required this.onRepeatMistakes,
    required this.onDone,
  });

  final int accuracy;
  final int correct;
  final int total;
  final List<Card> mistakes;
  final VoidCallback? onRepeatMistakes;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final List<Widget> content = <Widget>[
      Center(
        child: AppIconBadge(
          icon: Icons.emoji_events_outlined,
          color: scheme.primary,
          size: 56,
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        l10n.testResultsTitle,
        style: theme.textTheme.headlineSmall,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        l10n.testAccuracy(accuracy),
        textAlign: TextAlign.center,
        style: theme.textTheme.displaySmall?.copyWith(color: scheme.primary),
      ),
      const SizedBox(height: AppSpacing.xxs),
      Text(
        l10n.studyResultsScore(correct, total),
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
      if (total - correct > 0) ...<Widget>[
        const SizedBox(height: AppSpacing.xxs),
        Text(
          l10n.testErrorsCount(mistakes.length),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(color: scheme.tertiary),
        ),
      ],
      if (mistakes.isNotEmpty) ...<Widget>[
        const SizedBox(height: AppSpacing.md),
        Divider(color: scheme.outlineVariant),
        const SizedBox(height: AppSpacing.sm),
        Text(l10n.studyWrongListTitle, style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xxs + 2),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: ListView(
            shrinkWrap: true,
            children: <Widget>[
              for (final Card card in mistakes)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: CardText(source: card.front, maxLines: 2),
                  subtitle: CardText(source: card.back, maxLines: 1),
                ),
            ],
          ),
        ),
      ],
    ];
    final List<Widget> actions = <Widget>[
      if (onRepeatMistakes != null) ...<Widget>[
        FilledButton(
          onPressed: onRepeatMistakes,
          child: Text(l10n.testRepeatMistakes),
        ),
        const SizedBox(height: AppSpacing.xs),
      ],
      OutlinedButton(onPressed: onDone, child: Text(l10n.reviewDone)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double minHeight = constraints.maxHeight > AppSpacing.md * 2
                  ? constraints.maxHeight - AppSpacing.md * 2
                  : 0;
              return SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: AppSizes.studyCardWidth(
                          MediaQuery.sizeOf(context).width,
                        ),
                      ),
                      child: AppPanel(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: content,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        AppActionBar(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: actions,
          ),
        ),
      ],
    );
  }
}
