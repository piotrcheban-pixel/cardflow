import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_extractor.dart';

/// P3: детерминированное извлечение образовательных элементов по маркерам.
void main() {
  group('извлечение элементов', () {
    test('3 определения и 2 формулы — в порядке текста', () {
      final List<CoverageElement> elements = extractFromCoverageUnits(
        const CoverageUnit(
          id: 'u1',
          title: 'Импульс и энергия',
          text:
              'Импульс — это произведение массы на скорость.\n'
              'Сила — это мера взаимодействия тел.\n'
              'Энергия — это способность тела совершать работу.\n'
              r'Формула: $p = m v$.'
              '\n'
              r'Закон: $F = m a$.',
        ),
      );
      expect(elements, hasLength(5));
      expect(elements.map((CoverageElement e) => e.kind), <TargetKind>[
        TargetKind.definition,
        TargetKind.definition,
        TargetKind.definition,
        TargetKind.formula,
        TargetKind.formula,
      ]);
      expect(elements.first.unitId, 'u1');
      expect(elements.first.id, isNotEmpty);
      expect(elements.first.status, CoverageStatus.uncovered);
      expect(elements.first.cardIds, isEmpty);
    });

    test('шесть структурных маркеров дают шесть видов', () {
      final List<CoverageElement> elements = extractFromCoverageUnits(
        const CoverageUnit(
          id: 'u2',
          title: 'Давление',
          text:
              'Давление — это сила, действующая на единицу площади.\n'
              r'Формула: $p = F / S$.'
              '\n'
              'Нормальное давление равно 101 кПа.\n'
              'Давление делится на абсолютное и избыточное.\n'
              'Температура влияет на давление газа.\n'
              'Закройте вентиль и проверьте показания манометра.',
        ),
      );
      expect(elements.map((CoverageElement e) => e.kind), <TargetKind>[
        TargetKind.definition,
        TargetKind.formula,
        TargetKind.numeric,
        TargetKind.classification,
        TargetKind.relation,
        TargetKind.procedure,
      ]);
    });

    test('якорь — дословная подстрока текста и не длиннее 120 символов', () {
      const String text =
          'Определение — это очень длинное определение величины, которое '
          'продолжается и продолжается, чтобы превысить лимит якоря '
          'в сто двадцать символов и проверить обрезку по границе слова.';
      final List<CoverageElement> elements = extractFromCoverageUnits(
        const CoverageUnit(id: 'u3', title: 'Длинный', text: text),
      );
      expect(elements, isNotEmpty);
      final CoverageElement element = elements.first;
      expect(element.anchor.length, lessThanOrEqualTo(120));
      expect(text, contains(element.anchor));
      expect(text, startsWith(element.anchor));
    });

    test('служебный раздел — ноль элементов', () {
      final List<CoverageElement> elements = extractFromCoverageUnits(
        const CoverageUnit(
          id: 'u4',
          title: 'Список литературы',
          text: 'Иванов И. И. Физика. — М.: Наука, 2020. — 320 с.',
        ),
      );
      expect(elements, isEmpty);
    });

    test('контрольные вопросы — полноценный материал, не ноль', () {
      final List<CoverageElement> elements = extractFromCoverageUnits(
        const CoverageUnit(
          id: 'u5',
          title: 'Контрольные вопросы',
          text:
              'Что называется импульсом тела? '
              'Почему сила зависит от массы тела?',
        ),
      );
      expect(elements, isNotEmpty);
    });

    test('кап 40: приоритет формулам, определениям и числам', () {
      final StringBuffer buffer = StringBuffer();
      for (var index = 0; index < 5; index++) {
        buffer.writeln('Формула $index: \$x = y + $index.');
      }
      for (var index = 0; index < 50; index++) {
        buffer.writeln('${index + 1}. Выполните шаг номер $index.');
      }
      final List<CoverageElement> elements = extractFromCoverageUnits(
        CoverageUnit(id: 'u6', title: 'Методика', text: buffer.toString()),
      );
      expect(elements, hasLength(kMaxCoverageElementsPerUnit));
      expect(
        elements.where((CoverageElement e) => e.kind == TargetKind.formula),
        hasLength(5),
      );
      expect(
        elements.where((CoverageElement e) => e.kind == TargetKind.procedure),
        hasLength(kMaxCoverageElementsPerUnit - 5),
      );
    });

    test('повторяющийся якорь не дублируется', () {
      final List<CoverageElement> elements = extractFromCoverageUnits(
        const CoverageUnit(
          id: 'u7',
          title: 'Повтор',
          text:
              'Сила — это мера взаимодействия тел.\n'
              'Сила — это мера взаимодействия тел.',
        ),
      );
      expect(elements, hasLength(1));
    });
  });
}
