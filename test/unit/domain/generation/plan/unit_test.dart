import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/plan/unit.dart';

/// P1: стабильный id и веса видов.
void main() {
  test(
    'stableUnitId зависит от fileId/headingPath/ordinal, но не от вызова',
    () {
      final String first = stableUnitId(
        fileId: 'doc.txt',
        headingPath: <String>['Работа №5', 'Вопросы к работе'],
        ordinal: 3,
      );
      final String again = stableUnitId(
        fileId: 'doc.txt',
        headingPath: <String>['Работа №5', 'Вопросы к работе'],
        ordinal: 3,
      );
      expect(again, first, reason: 'id обязан быть стабильным между вызовами');
      expect(
        stableUnitId(
          fileId: 'doc.txt',
          headingPath: <String>['Работа №5', 'Вопросы к работе'],
          ordinal: 4,
        ),
        isNot(first),
      );
      expect(
        stableUnitId(
          fileId: 'other.txt',
          headingPath: <String>['Работа №5', 'Вопросы к работе'],
          ordinal: 3,
        ),
        isNot(first),
      );
    },
  );

  test('веса: service = 0, procedure < 1, questions > 0', () {
    expect(UnitMetrics.massFor(UnitKind.service, 'Оглавление'), 0);
    expect(UnitMetrics.massFor(UnitKind.procedure, 'Порядок выполнения'), 0.3);
    expect(
      UnitMetrics.massFor(UnitKind.questions, '1. Что такое ток?'),
      greaterThan(0),
    );
  });

  test('плотность маркеров: определения и формулы повышают оценку', () {
    const String plain = 'Это обычный текст без формул и определений.';
    const String marked =
        'Импульс — это произведение массы на скорость. '
        'Формула: \$p = mv\$. Сила 5 Н, напряжение 220 В.';
    expect(
      UnitMetrics.markersPer1000(marked),
      greaterThan(UnitMetrics.markersPer1000(plain)),
    );
    expect(
      UnitMetrics.massFor(UnitKind.theory, marked),
      greaterThan(UnitMetrics.massFor(UnitKind.theory, plain)),
    );
  });
}
