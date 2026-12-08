import 'package:flutter_test/flutter_test.dart';

import 'guard_utils.dart';

/// Убирает строчные комментарии: проверяем только исполняемый код.
///
/// Комментарии объясняют дефект и упоминают `ref.read`; guard не должен на них
/// падать (как `_code` в `pdfium_android_cache_test`).
String _code(String source) {
  return source
      .split('\n')
      .where((String line) => !line.trimLeft().startsWith('//'))
      .join('\n');
}

/// RM-07 (F-04): после `await engine.rate(...)` экран обязан сначала проверить
/// `mounted`, и только потом трогать `ref` (haptics, сообщения сессии).
///
/// Почему guard, а не поведенческий тест: в Riverpod 3 `ref.read` на
/// размонтированном `ConsumerState` бросает `StateError`, но оба экрана ловят
/// его тем же `catch`, который показывает ошибку сохранения. Пользовательски
/// наблюдаемого симптома поэтому нет — инвариант держится только структурой
/// кода, и проверяется здесь (как `pdfium_android_cache_test`). Поведенческая
/// часть контракта (запись остаётся в БД, haptic не играется, false-ошибки нет)
/// закреплена widget-тестами `review_session_screen_test` и
/// `practice_session_screen_test`.
void main() {
  const List<String> screens = <String>[
    'lib/ui/review/review_session_screen.dart',
    'lib/ui/review/practice_session_screen.dart',
  ];

  for (final String path in screens) {
    test('$path: mounted проверяется до ref/haptic после await rate', () {
      final String source = _code(readRepoFile(path));
      final int awaitRate = source.indexOf('await engine.rate(');
      expect(
        awaitRate,
        isNonNegative,
        reason: 'в экране ожидается await engine.rate(...)',
      );

      final int haptic = source.indexOf('_playHaptic(rating)', awaitRate);
      expect(
        haptic,
        greaterThan(awaitRate),
        reason: 'haptic оценки вызывается после await engine.rate',
      );

      // Окно «сразу после await — до первого обращения к haptics (ref.read)».
      // Проверка в начале метода не годится: экран может закрыться во время
      // ожидания записи, поэтому mounted проверяется после await.
      final String afterAwait = source.substring(awaitRate, haptic);
      expect(
        afterAwait,
        contains('if (!mounted) return;'),
        reason:
            'После await engine.rate нет проверки mounted до _playHaptic: '
            'выход во время записи приводит к обращению к disposed ref '
            '(F-04, RM-07)',
      );
      expect(
        afterAwait,
        isNot(contains('ref.')),
        reason:
            'между await и проверкой mounted не должно быть обращений к ref',
      );
    });
  }
}
