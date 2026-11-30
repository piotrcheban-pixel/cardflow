import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_prompt.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/generation/plan/wishes_unit_resolver.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// P1, п.7: изоляция. Два файла по 5 работ, пожелание «работа №5» не должно
/// протащить в промпт ни одной длинной подстроки из работ №1–4.
void main() {
  test(
    'два файла по 5 работ: «только работа №5» не содержит текста работ 1–4',
    () {
      final List<ParsedDocument> documents = <ParsedDocument>[
        _documentWithWorks('file-a.txt'),
        _documentWithWorks('file-b.txt'),
      ];
      final List<Unit> units = const UnitBuilder().build(documents);
      final WishesScope scope = parseWishesScope('Только работа №5');

      final WishesUnitResolution resolution = resolveUnitsToWishes(
        units: units,
        scope: scope,
      );
      expect(
        resolution.status,
        WishesUnitStatus.ambiguous,
        reason: 'работа №5 есть в двух файлах: угадывать файл запрещено',
      );
      expect(resolution.options, hasLength(2));

      final WishesUnitOption choice = resolution.options.first;
      final String prompt = buildGenerationUserContentFromUnits(
        units: choice.units,
        wishes: 'Только работа №5',
        limit: 20,
      );

      // Выбранная работа присутствует.
      expect(prompt, contains('Работа №5'));
      expect(prompt, contains(_markerFor(5)));

      // Ни одна 21-символьная подстрока текста работ 1–4 не попала в промпт.
      final List<String> forbiddenMarkers = <String>[
        for (final Unit unit in units)
          if (unit.headingPath.any(
            (String heading) => RegExp(r'Работа №[1-4]\b').hasMatch(heading),
          ))
            for (final String line in unit.text.split('\n'))
              if (line.contains('ZZ-')) line,
      ];
      expect(forbiddenMarkers, isNotEmpty);
      for (final String marker in forbiddenMarkers) {
        expect(
          _containsLongSubstring(prompt, marker, 20),
          isFalse,
          reason: 'в промпт попал текст чужой работы',
        );
      }
      // Оглавление тоже не должно перечислять другие работы.
      expect(prompt, isNot(contains('Работа №1')));
      expect(prompt, isNot(contains('Работа №2')));
      expect(prompt, isNot(contains('Работа №3')));
      expect(prompt, isNot(contains('Работа №4')));
    },
  );

  test('однозначная работа №5 в одном файле — resolved', () {
    final List<Unit> units = const UnitBuilder().build(<ParsedDocument>[
      _documentWithWorks('only.txt'),
    ]);
    final WishesUnitResolution resolution = resolveUnitsToWishes(
      units: units,
      scope: parseWishesScope('Только работа №5'),
    );
    expect(resolution.status, WishesUnitStatus.resolved);
    expect(
      resolution.units.every(
        (Unit unit) => unit.headingPath.any(
          (String heading) => heading.contains('Работа №5'),
        ),
      ),
      isTrue,
    );
  });
}

bool _containsLongSubstring(String haystack, String needle, int length) {
  if (needle.length < length) return haystack.contains(needle);
  final Set<String> windows = <String>{
    for (var i = 0; i + length <= haystack.length; i++)
      haystack.substring(i, i + length),
  };
  for (var i = 0; i + length <= needle.length; i++) {
    if (windows.contains(needle.substring(i, i + length))) return true;
  }
  return false;
}

ParsedDocument _documentWithWorks(String fileName) {
  final StringBuffer buffer = StringBuffer();
  final List<ParsedSection> sections = <ParsedSection>[];
  for (var work = 1; work <= 5; work++) {
    final int start = buffer.length;
    buffer
      ..writeln('Работа №$work. Тема $work')
      ..writeln('Цель работы:')
      ..writeln(_markerFor(work))
      ..writeln('Содержание работы:')
      ..writeln('Текст работы $work файла $fileName.');
    sections.add(
      ParsedSection(
        start: start,
        end: buffer.length,
        title: 'Работа №$work. Тема $work',
      ),
    );
  }
  return ParsedDocument(
    format: DocumentFormat.txt,
    fileName: fileName,
    text: buffer.toString(),
    sections: sections,
  );
}

/// Уникальная строка работы: разные буквы, поэтому 21-символьные окна
/// разных работ не пересекаются.
String _markerFor(int work) {
  final String char = String.fromCharCode(80 + work); // P..T
  return 'ZZ-$char${char * 40}';
}
