import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-18 (REDESIGN-16, Wave 2): действия итогов Study закреплены снизу.
///
/// На 800×600 «Повторить ошибки» уходила под нижнюю кромку: тест тапал кнопку
/// с предупреждением «outside the bounds». Контракт: действия всегда в
/// видимой зоне, а сам итог (включая список ошибок) прокручивается.
void main() {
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
    required List<Card> errors,
    required VoidCallback onRepeat,
    required VoidCallback onDone,
  }) {
    return appWithHome(
      overrides: const [],
      home: Scaffold(
        body: StudyResultsView(
          accuracy: 25,
          correct: 2,
          total: 8,
          mistakes: errors,
          onRepeatMistakes: onRepeat,
          onDone: onDone,
        ),
      ),
    );
  }

  testWidgets('800×600: обе кнопки в видимой зоне и нажимаются', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    int repeats = 0;
    int dones = 0;
    await tester.pumpWidget(
      host(
        errors: mistakes(6),
        onRepeat: () => repeats++,
        onDone: () => dones++,
      ),
    );
    await tester.pumpAndSettle();

    final Finder repeat = find.byKey(
      const ValueKey<String>('study-repeat-mistakes'),
    );
    final Finder done = find.byKey(
      const ValueKey<String>('study-results-done'),
    );
    expect(repeat, findsOneWidget);
    expect(done, findsOneWidget);

    for (final Finder button in <Finder>[repeat, done]) {
      final Rect rect = tester.getRect(button);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(
        rect.bottom,
        lessThanOrEqualTo(600.0),
        reason: 'кнопка не должна уходить под нижнюю кромку 800×600',
      );
    }

    await tester.tap(repeat);
    await tester.pump();
    expect(repeats, 1);
    expect(dones, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('список ошибок прокручивается, действия не двигаются', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      host(errors: mistakes(20), onRepeat: () {}, onDone: () {}),
    );
    await tester.pumpAndSettle();

    final Finder repeat = find.byKey(
      const ValueKey<String>('study-repeat-mistakes'),
    );
    expect(tester.getRect(repeat).bottom, lessThanOrEqualTo(800.0));

    final Finder first = find.byKey(
      const ValueKey<String>('study-mistake-card-1'),
    );
    final Finder last = find.byKey(
      const ValueKey<String>('study-mistake-card-20'),
    );
    expect(first, findsOneWidget);
    // Список ошибок — отдельная прокручиваемая область: последняя карточка
    // доступна без прокрутки всей страницы.
    final Finder list = find.byKey(
      const ValueKey<String>('study-mistakes-list'),
    );
    // RM-05: над ошибками появились блоки фаз (основной проход/повторение),
    // поэтому на 360×800 @150 % список живёт ниже первого экрана листа.
    // Сначала показываем его прокруткой листа, затем прокручиваем сам список;
    // смысл проверки прежний — список прокручивается, действия не двигаются.
    await tester.ensureVisible(list);
    await tester.pumpAndSettle();
    await tester.drag(list, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(last, findsOneWidget);
    expect(tester.getRect(repeat).bottom, lessThanOrEqualTo(800.0));
    expect(tester.takeException(), isNull);
  });
}
