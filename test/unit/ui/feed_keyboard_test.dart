import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/review/feed_keyboard.dart';

/// Раскладка клавиатуры ленты (ADR-044, ADR-080): навигация и раскрытие без
/// оценок. У бесконечной ленты нет «последней» карточки, поэтому `End`
/// не обрабатывается.
void main() {
  KeyEvent down(LogicalKeyboardKey key) => KeyDownEvent(
    physicalKey: PhysicalKeyboardKey.arrowDown,
    logicalKey: key,
    timeStamp: Duration.zero,
  );

  KeyEventResult run(
    LogicalKeyboardKey key, {
    required void Function(String action) onAction,
  }) {
    return handleFeedSessionKey(
      event: down(key),
      onNext: () => onAction('next'),
      onPrevious: () => onAction('previous'),
      onReveal: () => onAction('reveal'),
      onFirst: () => onAction('first'),
      onClose: () => onAction('close'),
    );
  }

  test('вниз/PageDown/вправо — следующая, вверх/PageUp/влево — предыдущая', () {
    final List<String> actions = <String>[];
    for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.pageDown,
      LogicalKeyboardKey.arrowRight,
    ]) {
      actions.clear();
      expect(run(key, onAction: actions.add), KeyEventResult.handled);
      expect(actions, <String>['next'], reason: '$key');
    }
    for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.pageUp,
      LogicalKeyboardKey.arrowLeft,
    ]) {
      actions.clear();
      expect(run(key, onAction: actions.add), KeyEventResult.handled);
      expect(actions, <String>['previous'], reason: '$key');
    }
  });

  test('Home/пробел/Enter/Esc; End у бесконечной ленты не обрабатывается', () {
    final List<String> actions = <String>[];
    expect(
      run(LogicalKeyboardKey.home, onAction: actions.add),
      KeyEventResult.handled,
    );
    expect(
      run(LogicalKeyboardKey.end, onAction: actions.add),
      KeyEventResult.ignored,
      reason: 'последней карточки нет',
    );
    expect(
      run(LogicalKeyboardKey.space, onAction: actions.add),
      KeyEventResult.handled,
    );
    expect(
      run(LogicalKeyboardKey.enter, onAction: actions.add),
      KeyEventResult.handled,
    );
    expect(
      run(LogicalKeyboardKey.escape, onAction: actions.add),
      KeyEventResult.handled,
    );
    expect(actions, <String>['first', 'reveal', 'reveal', 'close']);
  });

  test('цифры 1–4 в ленте ничего не делают: оценок здесь нет', () {
    final List<String> actions = <String>[];
    for (final LogicalKeyboardKey key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
    ]) {
      expect(run(key, onAction: actions.add), KeyEventResult.ignored);
    }
    expect(actions, isEmpty);
  });
}
