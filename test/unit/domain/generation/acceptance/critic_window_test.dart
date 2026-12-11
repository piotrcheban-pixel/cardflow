import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/acceptance/critic_window.dart';

/// S3-A3: критик получает не весь `unitText`, а окна ±300 символов вокруг
/// цитат карточек. Окна пересекаются — объединяются, порядок — по тексту,
/// каждая карточка помечена своим id.
const String _quoteA =
    'Скольжение ротора — это отношение разности частот вращения '
    'магнитного поля и ротора к частоте поля.';
const String _quoteB =
    'КПД двигателя — это отношение полезной мощности к потребляемой '
    'мощности двигателя.';

String _filler(String token, int length) {
  final StringBuffer buffer = StringBuffer();
  while (buffer.length < length) {
    buffer.write(token);
  }
  return buffer.toString().substring(0, length);
}

List<CriticWindowRequest> _cards(
  List<(String, String)> pairs,
) => <CriticWindowRequest>[
  for (final (String id, String excerpt) in pairs) (id: id, excerpt: excerpt),
];

void main() {
  test('окно ±300: границы от цитаты, начало и конец текста обрезаются', () {
    final String text = '${_filler('ааа', 500)}$_quoteA${_filler('ббб', 1000)}';
    final int at = text.indexOf(_quoteA);

    final List<CriticTextWindow> windows = criticTextWindows(
      text,
      _cards(<(String, String)>[('c0', _quoteA)]),
    );

    expect(windows, hasLength(1));
    expect(windows.single.start, at - 300, reason: 'слева ровно ±300');
    expect(
      windows.single.end,
      at + _quoteA.length + 300,
      reason: 'справа ровно ±300',
    );
    expect(windows.single.cardIds, <String>['c0']);
  });

  test('окно у начала текста: start = 0; у конца: end = длина текста', () {
    final String startText = '$_quoteA${_filler('ааа', 1000)}';
    final List<CriticTextWindow> atStart = criticTextWindows(
      startText,
      _cards(<(String, String)>[('c0', _quoteA)]),
    );
    expect(atStart.single.start, 0);
    expect(atStart.single.end, _quoteA.length + 300);

    final String endText = '${_filler('ббб', 500)}$_quoteA';
    final List<CriticTextWindow> atEnd = criticTextWindows(
      endText,
      _cards(<(String, String)>[('c0', _quoteA)]),
    );
    expect(atEnd.single.start, 500 - 300);
    expect(atEnd.single.end, endText.length);
  });

  test(
    'пересекающиеся окна объединяются, id обеих карточек в порядке входа',
    () {
      final String text =
          '${_filler('ааа', 500)}$_quoteA${_filler(' ', 100)}$_quoteB'
          '${_filler('ббб', 500)}';

      final List<CriticTextWindow> windows = criticTextWindows(
        text,
        _cards(<(String, String)>[('c0', _quoteA), ('c1', _quoteB)]),
      );

      expect(windows, hasLength(1), reason: 'окна пересекаются — одно');
      expect(windows.single.cardIds, <String>['c0', 'c1']);
      final String windowText = windows.single.textIn(text);
      expect(windowText, contains(_quoteA));
      expect(windowText, contains(_quoteB));
    },
  );

  test('далёкие окна остаются раздельными и не содержат чужих цитат', () {
    final String text =
        '${_filler('ааа', 1000)}$_quoteA'
        '${_filler('ббб', 2000)}$_quoteB${_filler('ввв', 1000)}';

    final List<CriticTextWindow> windows = criticTextWindows(
      text,
      _cards(<(String, String)>[('c0', _quoteA), ('c1', _quoteB)]),
    );

    expect(windows, hasLength(2));
    expect(windows.first.cardIds, <String>['c0']);
    expect(windows.last.cardIds, <String>['c1']);
    expect(
      windows.first.textIn(text),
      isNot(contains('КПД двигателя')),
      reason: 'окно c0 не захватывает цитату c1',
    );
    expect(
      windows.last.textIn(text),
      isNot(contains('Скольжение ротора')),
      reason: 'окно c1 не захватывает цитату c0',
    );
    expect(
      windows.first.start < windows.last.start,
      isTrue,
      reason: 'порядок окон — по тексту',
    );
  });

  test('цитата находится при других пробелах/переносах/регистре', () {
    final String text =
        'Начало. Скольжение   ротора —\n это ОТНОШЕНИЕ разности частот. '
        'Конец.';
    const String excerpt = 'Скольжение ротора — это отношение разности частот.';

    final List<CriticTextWindow> windows = criticTextWindows(
      text,
      _cards(<(String, String)>[('c0', excerpt)]),
    );

    expect(windows, hasLength(1));
    final String windowText = windows.single.textIn(text);
    expect(windowText.toLowerCase(), contains('скольжение'));
    expect(windowText.toLowerCase(), contains('отношение разности частот'));
  });

  test(
    'ненайденная цитата: окна нет, но критик получает полный текст (S3-A3 fix)',
    () {
      final String text =
          '${_filler('ааа', 500)}$_quoteA${_filler('ббб', 500)}';

      final List<CriticTextWindow> windows = criticTextWindows(
        text,
        _cards(<(String, String)>[
          ('c0', _quoteA),
          ('c1', 'Этого текста в юните нет совсем, но цитата длинная.'),
        ]),
      );

      expect(windows, hasLength(1));
      expect(windows.single.cardIds, <String>['c0']);

      final String content = buildCriticWindowText(
        text,
        _cards(<(String, String)>[
          ('c0', _quoteA),
          ('c1', 'Этого текста в юните нет совсем, но цитата длинная.'),
        ]),
      );
      expect(content, contains('cards="c0"'));
      // S3-A3 fix (review): карточка без найденного окна не остаётся без
      // материала — иначе критик ставит notFromSource без фрагмента.
      expect(content, contains('cards="c1"'));
      expect(
        content,
        contains('ааа'),
        reason: 'фолбэк — текст юнита, не цитата',
      );
    },
  );

  test('ни одна цитата не найдена: фрагмент-заглушка из начала текста', () {
    final String text = '${_filler('ааа', 5000)}$_quoteA';
    final String content = buildCriticWindowText(
      text,
      _cards(<(String, String)>[
        ('c0', 'нет такой цитаты'),
        ('c1', 'и такой тоже нет'),
      ]),
    );

    expect(content, contains('<fragment cards="c0 c1">'));
    expect(content.length, lessThan(1000), reason: 'заглушка ограничена');
    expect(content, contains(text.substring(0, 100)));
  });

  test('текст окон: метки id, разделители, без остального юнита', () {
    final String text =
        '${_filler('ааа', 1000)}МАРКЕР-ДАЛЕКО'
        '${_filler('ббб', 2000)}$_quoteA${_filler('ввв', 1000)}';

    final String content = buildCriticWindowText(
      text,
      _cards(<(String, String)>[('c0', _quoteA)]),
    );

    expect(content, contains('<fragment cards="c0">'));
    expect(content, contains('</fragment>'));
    expect(content, contains(_quoteA));
    expect(
      content,
      isNot(contains('МАРКЕР-ДАЛЕКО')),
      reason: 'в запрос уходит только окно вокруг цитаты',
    );
    expect(content.trimRight(), endsWith('</fragment>'));
  });

  test('длинная цитата не раздувает окно: предел 1200 символов', () {
    final String longQuote = 'а' * 5000;
    final String text =
        '${_filler('ббб', 500)}$longQuote${_filler('ввв', 500)}';

    final List<CriticTextWindow> windows = criticTextWindows(
      text,
      _cards(<(String, String)>[('c0', longQuote)]),
    );

    expect(windows, hasLength(1));
    expect(
      windows.single.length,
      lessThanOrEqualTo(kCriticWindowQuoteLimit + 2 * kCriticWindowRadius),
      reason: 'окно строится по первым 1200 симв. цитаты + ±300',
    );
  });

  test('пустой вход: пустой текст окон', () {
    expect(buildCriticWindowText('', const <CriticWindowRequest>[]), isEmpty);
    expect(
      buildCriticWindowText('', _cards(<(String, String)>[('c0', 'цитата')])),
      isEmpty,
    );
  });
}
