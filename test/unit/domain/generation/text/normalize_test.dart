import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/text/normalize.dart';

/// P3: единая нормализация домена для покрытия, near-dup и answerInFront.
void main() {
  group('normalizeText: регистр, ё, переносы, пробелы', () {
    test('нижний регистр и ё→е', () {
      expect(normalizeText('Ёлка и ЁЖ'), 'елка и еж');
    });

    test('перенос строки и мягкий перенос снимаются', () {
      expect(normalizeText('пере-\nнос'), 'перенос');
      expect(normalizeText('мягкий\u00ADзнак'), 'мягкийзнак');
    });

    test('переводы строк и лишние пробелы схлопываются', () {
      expect(normalizeText('  a\n\n b\t c  '), 'a b c');
    });

    test('идемпотентность', () {
      const String raw = '  Ёмкость — это ВЕЛИЧИНА,\nзависящая от  объёма ';
      final String once = normalizeText(raw);
      expect(normalizeText(once), once);
    });

    test('пустой текст остаётся пустым', () {
      expect(normalizeText('   '), '');
    });
  });

  group('normalizeTerms: стоп-лист и стеммер', () {
    test('стоп-слова отбрасываются', () {
      final List<String> terms = normalizeTerms(
        'это формула и в ней есть коэффициент',
      );
      expect(terms, isNot(contains('это')));
      expect(terms, isNot(contains('и')));
      expect(terms, isNot(contains('в')));
      expect(terms, contains('формул'));
    });

    test('формы одного слова дают один стем', () {
      expect(stemRuWord('определения'), stemRuWord('определение'));
      expect(stemRuWord('определением'), stemRuWord('определение'));
      expect(stemRuWord('формулы'), stemRuWord('формула'));
      expect(stemRuWord('числах'), stemRuWord('число'));
    });

    test('разные слова не склеиваются', () {
      expect(stemRuWord('момент'), isNot(stemRuWord('импульс')));
    });

    test('термы дедуплицируются и сохраняют порядок', () {
      expect(normalizeTerms('формула формулы формула, сила'), <String>[
        'формул',
        'сил',
      ]);
    });

    test('дефис разделяет составное слово', () {
      expect(normalizeTerms('газ-турбина'), <String>['газ', 'турбин']);
    });

    test('пустой текст — пустой список', () {
      expect(normalizeTerms('  '), isEmpty);
    });
  });
}
