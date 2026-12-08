// REDESIGN-17 · Wave 3 · `StudyFeedbackPanel` — единая обратная связь Study.
//
// Три тона (верно/неверно/почти), заголовок и содержимое режима, объявление
// скринридеру (live region), рост по высоте на 130–150 % без обрезки текста.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/ui/review/study_frame/study_feedback_panel.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

void _setView(
  WidgetTester tester, {
  required Size size,
  required double textScale,
}) {
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

Future<void> _pumpPanel(
  WidgetTester tester, {
  required StudyFeedbackTone tone,
  required String title,
  required Widget child,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  _setView(tester, size: size, textScale: textScale);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: StudyFeedbackPanel(
            key: const ValueKey<String>('feedback'),
            tone: tone,
            title: title,
            titleKey: const ValueKey<String>('feedback-title'),
            child: child,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Color? _fill(WidgetTester tester) {
  final Container container = tester.widget<Container>(
    find
        .descendant(
          of: find.byKey(const ValueKey<String>('feedback')),
          matching: find.byType(Container),
        )
        .first,
  );
  final Decoration? decoration = container.decoration;
  return decoration is BoxDecoration ? decoration.color : null;
}

void main() {
  testWidgets('верно: зелёный тон, заголовок и содержимое', (
    WidgetTester tester,
  ) async {
    await _pumpPanel(
      tester,
      tone: StudyFeedbackTone.correct,
      title: 'Верно',
      child: const Text('Ответ принят'),
    );
    final ColorScheme scheme = Theme.of(tester.element(find.byType(Scaffold)))
        .colorScheme;

    expect(find.text('Верно'), findsOneWidget);
    expect(find.text('Ответ принят'), findsOneWidget);
    expect(_fill(tester), AppColors.feedbackCorrectBackground(scheme));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
  });

  testWidgets('неверно: красный тон и иконка ошибки', (
    WidgetTester tester,
  ) async {
    await _pumpPanel(
      tester,
      tone: StudyFeedbackTone.wrong,
      title: 'Неверно',
      child: const Text('Правильный ответ: Митохондрия'),
    );
    final ColorScheme scheme = Theme.of(tester.element(find.byType(Scaffold)))
        .colorScheme;

    expect(find.text('Неверно'), findsOneWidget);
    expect(_fill(tester), AppColors.feedbackWrongBackground(scheme));
    expect(find.byIcon(Icons.cancel), findsOneWidget);
  });

  testWidgets('почти: жёлтый тон', (WidgetTester tester) async {
    await _pumpPanel(
      tester,
      tone: StudyFeedbackTone.almost,
      title: 'Почти!',
      child: const Text('Правильный ответ: Митохондрия'),
    );
    final ColorScheme scheme = Theme.of(tester.element(find.byType(Scaffold)))
        .colorScheme;
    expect(_fill(tester), AppColors.feedbackAlmostBackground(scheme));
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
  });

  testWidgets('результат объявляется скринридеру (live region)', (
    WidgetTester tester,
  ) async {
    await _pumpPanel(
      tester,
      tone: StudyFeedbackTone.correct,
      title: 'Верно',
      child: const Text('Ответ принят'),
    );
    final Iterable<Semantics> semantics = tester.widgetList<Semantics>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('feedback')),
        matching: find.byType(Semantics),
      ),
    );
    expect(
      semantics.any((Semantics item) => item.properties.liveRegion == true),
      isTrue,
    );
  });

  testWidgets('360×150 %: длинные заголовок и ответ не обрезаются', (
    WidgetTester tester,
  ) async {
    await _pumpPanel(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      tone: StudyFeedbackTone.wrong,
      title: 'Неверно',
      child: const Text(
        'Правильный ответ: совокупность трёх однофазных цепей с ЭДС, '
        'сдвинутыми по фазе на 120 градусов.',
      ),
    );
    expect(tester.takeException(), isNull);
    final Rect panel = tester.getRect(
      find.byKey(const ValueKey<String>('feedback')),
    );
    expect(panel.width, lessThanOrEqualTo(360));
    final Rect child = tester.getRect(find.textContaining('совокупность'));
    expect(child.left, greaterThanOrEqualTo(panel.left));
    expect(child.right, lessThanOrEqualTo(panel.right + 0.5));
    expect(child.bottom, lessThanOrEqualTo(panel.bottom + 0.5));
    final Text text = tester.widget<Text>(find.textContaining('совокупность'));
    expect(text.maxLines, isNull, reason: 'содержимое не обрезается');
  });
}
