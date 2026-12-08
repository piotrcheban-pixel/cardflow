// REDESIGN-17 · Wave 3 · этап Typing: компонент сравнения ответов.
//
// `TypingAnswerComparison` — две подписанные строки «Ваш ответ» /
// «Правильный ответ». Проверяем не вёрстку «на глаз», а контракт:
//  - diff подсвечивает только строку пользователя (лишнее зачёркнуто), а не
//    смешивает её с правильным ответом в одно слово (TY-02);
//  - правильный ответ идёт через `CardText` (LaTeX), сырого `$…$` нет;
//  - сдача («Показать ответ») не выдаёт пустой ввод за ответ;
//  - на 360 × 150 % подписи остаются одной строкой, блок растёт по высоте.
//
// До реализации файл падает на компиляции: класса `TypingAnswerComparison`
// ещё нет.
library;

import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/study/answer_matcher.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/study/typing_answer_comparison.dart';
import 'package:tezo/ui/theme/app_theme.dart';

import '../../helpers/pump_app.dart';
import '../../helpers/test_fonts.dart';

Future<void> _pump(
  WidgetTester tester,
  AnswerMatch match, {
  bool gaveUp = false,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  final double dpr = size.width >= 1000 ? 1 : 2;
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: ruLocalizationDelegates,
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: TypingAnswerComparison(match: match, gaveUp: gaveUp),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

AppLocalizations _l10n(WidgetTester tester) =>
    AppLocalizations.of(tester.element(find.byType(TypingAnswerComparison)));

String _text(WidgetTester tester, String key) =>
    plainTextUnder(tester, _key(key));

/// Совпадение «почти/неверно» с честным diff из доменного матчера.
AnswerMatch _match({
  required AnswerMatchResult result,
  required String expected,
  required String input,
}) {
  return AnswerMatch(
    result: result,
    expected: expected,
    normalizedInput: input,
    diff: buildAnswerDiff(expected.toLowerCase(), input),
  );
}

void main() {
  setUpAll(loadTestFonts);

  group('TypingAnswerComparison', () {
    testWidgets('две подписанные строки, diff — только у пользователя', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        _match(
          result: AnswerMatchResult.wrong,
          expected: 'Митохондрия',
          input: 'блк',
        ),
      );
      final AppLocalizations l10n = _l10n(tester);

      expect(_text(tester, 'typing-your-answer-label'), l10n.typingYourAnswer);
      expect(
        _text(tester, 'typing-expected-label'),
        l10n.studyCorrectAnswerLabel,
      );
      expect(
        _text(tester, 'typing-diff'),
        'блк',
        reason: 'в строке пользователя только его ввод',
      );
      expect(
        _text(tester, 'typing-expected'),
        contains('Митохондрия'),
        reason: 'правильный ответ не смешан с вводом',
      );
      expect(
        tester.getRect(_key('typing-your-answer')).bottom,
        lessThanOrEqualTo(tester.getRect(_key('typing-expected-label')).top),
        reason: 'строки не сливаются в один блок',
      );
    });

    testWidgets('опечатка: лишний символ зачёркнут, ответ читается', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        _match(
          result: AnswerMatchResult.almost,
          expected: 'Лизосома',
          input: 'лизосомаа',
        ),
      );

      expect(_text(tester, 'typing-diff'), 'лизосомаа');
      expect(_text(tester, 'typing-expected'), contains('Лизосома'));

      final Text diff = tester.widget<Text>(_key('typing-diff'));
      bool hasLineThrough = false;
      diff.textSpan!.visitChildren((InlineSpan span) {
        if (span is TextSpan &&
            span.style?.decoration == TextDecoration.lineThrough) {
          hasLineThrough = true;
        }
        return true;
      });
      expect(hasLineThrough, isTrue, reason: 'лишний символ зачёркнут');
    });

    testWidgets('сдача: «Ваш ответ» — «Ответ не введён», diff нет', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        const AnswerMatch(
          result: AnswerMatchResult.wrong,
          expected: 'Митохондрия',
          normalizedInput: '',
        ),
        gaveUp: true,
      );
      final AppLocalizations l10n = _l10n(tester);

      expect(_key('typing-diff'), findsNothing);
      expect(
        _text(tester, 'typing-your-answer'),
        l10n.typingAnswerNotGiven,
        reason: 'пустой ввод не показывается как ответ',
      );
      expect(_text(tester, 'typing-expected'), 'Митохондрия');
    });

    testWidgets(r'правильный ответ с формулой — Math, без сырого $', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        const AnswerMatch(
          result: AnswerMatchResult.wrong,
          expected: r'$E=mc^2$',
          normalizedInput: 'энергия',
        ),
      );

      expect(
        find.descendant(
          of: _key('typing-expected'),
          matching: find.byType(Math),
          matchRoot: true,
        ),
        findsOneWidget,
        reason: 'формула отрисована единым рендером CardText',
      );
      expect(find.textContaining(r'$', findRichText: true), findsNothing);
    });

    testWidgets('360 × 150 %: подписи одной строкой, блок растёт без клипа', (
      WidgetTester tester,
    ) async {
      await _pump(
        tester,
        _match(
          result: AnswerMatchResult.wrong,
          expected: 'Сверхнизкотемпературная сверхпроводимость материалов',
          input: 'сверхнизкотемпературная сверхпроводимость',
        ),
        size: const Size(360, 800),
        textScale: 1.5,
      );

      expect(tester.takeException(), isNull);
      final Text yourLabel = tester.widget<Text>(
        _key('typing-your-answer-label'),
      );
      expect(yourLabel.maxLines, isNull, reason: 'подпись не обрезается');
      expect(yourLabel.overflow, isNull);
      expect(
        tester.getRect(_key('typing-expected')).bottom,
        greaterThan(tester.getRect(_key('typing-expected-label')).bottom),
        reason: 'длинный ответ занимает место, а не обрезается',
      );
    });
  });
}
