import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_chunker.dart';

/// P1, п.8: чанк не пересекает границу юнита.
void main() {
  Unit unitOf(String id, String text, int ordinal) => Unit(
    id: id,
    fileId: 'doc.txt',
    fileName: 'doc.txt',
    headingPath: <String>['Работа №$ordinal'],
    pageFrom: null,
    pageTo: null,
    charStart: 0,
    charEnd: text.length,
    tokenEstimate: text.length ~/ 3,
    mass: 1,
    kind: UnitKind.theory,
    text: text,
  );

  test('юнит, разрезанный на 3 части, не содержит текста соседнего юнита', () {
    final String textA =
        'AAAA-${'a' * 100}\n\nBBBB-${'b' * 100}\n\nCCCC-${'c' * 100}';
    final Unit unitA = unitOf('unit-a', textA, 1);
    final Unit unitB = unitOf('unit-b', 'ZZZZ-${'z' * 200}', 2);
    final List<UnitPart> parts = chunkUnits(<Unit>[
      unitA,
      unitB,
    ], maxChars: 110);

    final List<UnitPart> partsA = parts
        .where((UnitPart part) => part.unitId == 'unit-a')
        .toList();
    final List<UnitPart> partsB = parts
        .where((UnitPart part) => part.unitId == 'unit-b')
        .toList();
    expect(partsA.length, greaterThanOrEqualTo(3));
    expect(partsB, isNotEmpty);

    for (final UnitPart part in partsA) {
      expect(part.text.length, lessThanOrEqualTo(110));
      expect(unitA.text.contains(part.text), isTrue);
      expect(part.text.contains('ZZZZ-'), isFalse, reason: 'текст соседа');
    }
    for (final UnitPart part in partsB) {
      expect(part.text.length, lessThanOrEqualTo(110));
      expect(unitB.text.contains(part.text), isTrue);
      expect(part.text.contains('AAAA-'), isFalse, reason: 'текст соседа');
    }
    // Совокупный текст частей A покрывает текст A (без учёта пробелов).
    expect(
      partsA
          .map((UnitPart part) => part.text)
          .join()
          .replaceAll(RegExp(r'\s'), ''),
      unitA.text.replaceAll(RegExp(r'\s'), ''),
    );
  });
}
