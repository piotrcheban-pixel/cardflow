// JSON-кодеки домена P7.1 (ADR-068): Unit v1.
//
// Формат — версионированный JSON-объект (`version`); разбор строгий:
// неизвестная версия, отсутствующее обязательное поле, неверный тип или
// диапазон — [FormatException]. Кодек — граница хранения: после перезапуска
// план восстанавливается из него, «примерно такой» объект не подставляется.
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/persistence/unit_json.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

/// Сверяет все поля [Unit] (у Unit нет value-equality: id — хэш, но текст
/// в id не входит).
void expectUnitSame(Unit actual, Unit expected) {
  expect(actual.id, expected.id);
  expect(actual.fileId, expected.fileId);
  expect(actual.fileName, expected.fileName);
  expect(actual.headingPath, expected.headingPath);
  expect(actual.pageFrom, expected.pageFrom);
  expect(actual.pageTo, expected.pageTo);
  expect(actual.charStart, expected.charStart);
  expect(actual.charEnd, expected.charEnd);
  expect(actual.tokenEstimate, expected.tokenEstimate);
  expect(actual.mass, expected.mass);
  expect(actual.kind, expected.kind);
  expect(actual.text, expected.text);
}

Unit sampleUnit() => Unit(
  id: 'unit:0123456789abcde',
  fileId: 'методичка.pdf',
  fileName: 'методичка.pdf',
  headingPath: const <String>['Лабораторная работа № 5', 'Цель работы'],
  pageFrom: 12,
  pageTo: 13,
  charStart: 400,
  charEnd: 1200,
  tokenEstimate: 210,
  mass: 0.86,
  kind: UnitKind.questions,
  text:
      'Вопросы к работе 5. Что такое момент силы? \$M = F \\cdot l\$\n'
      'Ответ: произведение силы на плечо.',
);

void main() {
  test('Unit v1: encode → decode сохраняет все поля', () {
    final Unit unit = sampleUnit();
    final Map<String, Object?> json = encodeUnitJson(unit);
    expect(json['version'], 1);
    final Unit decoded = decodeUnitJson(json);
    expectUnitSame(decoded, unit);
  });

  test('Unit v1: повторное кодирование совпадает с исходным JSON', () {
    final Unit unit = sampleUnit();
    final Map<String, Object?> once = encodeUnitJson(unit);
    final Map<String, Object?> twice = encodeUnitJson(decodeUnitJson(once));
    expect(twice, once);
  });

  test(
    'Unit v1: юнит без страниц (формат без страниц) переживает round-trip',
    () {
      final Unit unit = Unit(
        id: 'unit:fffffffffffffff',
        fileId: 'конспект.md',
        fileName: 'конспект.md',
        headingPath: const <String>[],
        pageFrom: null,
        pageTo: null,
        charStart: 0,
        charEnd: 42,
        tokenEstimate: 11,
        mass: 0.1,
        kind: UnitKind.theory,
        text: 'Короткий теоретический юнит.',
      );
      expectUnitSame(decodeUnitJson(encodeUnitJson(unit)), unit);
    },
  );

  test('Unit v1: неизвестная версия → FormatException', () {
    final Map<String, Object?> json = encodeUnitJson(sampleUnit());
    json['version'] = 2;
    expect(() => decodeUnitJson(json), throwsFormatException);
    final Map<String, Object?> noVersion = encodeUnitJson(sampleUnit())
      ..remove('version');
    expect(() => decodeUnitJson(noVersion), throwsFormatException);
  });

  test('Unit v1: нет обязательного поля → FormatException', () {
    for (final String field in <String>[
      'id',
      'file_id',
      'file_name',
      'heading_path',
      'char_start',
      'char_end',
      'token_estimate',
      'mass',
      'kind',
      'text',
    ]) {
      final Map<String, Object?> json = encodeUnitJson(sampleUnit())
        ..remove(field);
      expect(
        () => decodeUnitJson(json),
        throwsFormatException,
        reason: 'без поля $field',
      );
    }
  });

  test('Unit v1: неверный тип или диапазон → FormatException', () {
    final Map<String, Object?> base = encodeUnitJson(sampleUnit());

    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'mass': 'много'}),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'mass': -0.1}),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'char_end': 100}),
      throwsFormatException,
      reason: 'char_end раньше char_start',
    );
    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'char_start': -1}),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'token_estimate': -1}),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'kind': 'unknown'}),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'text': '   '}),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{...base, 'heading_path': 'a/b'}),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{
        ...base,
        'heading_path': <Object?>['ok', 42],
      }),
      throwsFormatException,
    );
    expect(
      () => decodeUnitJson(<String, Object?>{
        ...base,
        'heading_path': <Object?>['ok', ''],
      }),
      throwsFormatException,
    );
  });

  test('Unit v1: строка JSON и битый JSON', () {
    final Unit unit = sampleUnit();
    expectUnitSame(decodeUnitJsonString(encodeUnitJsonString(unit)), unit);
    expect(() => decodeUnitJsonString('{не json'), throwsFormatException);
    expect(() => decodeUnitJsonString('[]'), throwsFormatException);
  });

  test('headingPath: JSON-массив → список и обратно', () {
    const List<String> path = <String>[
      'Лабораторная работа № 5',
      'Порядок выполнения',
      'Опыт 2',
    ];
    expect(decodeHeadingPathJson(encodeHeadingPathJson(path)), path);
    expect(
      decodeHeadingPathJson(encodeHeadingPathJson(const <String>[])),
      isEmpty,
    );
  });

  test(
    'headingPath: битый JSON, не массив, пустой элемент → FormatException',
    () {
      expect(() => decodeHeadingPathJson('{'), throwsFormatException);
      expect(() => decodeHeadingPathJson('"строка"'), throwsFormatException);
      expect(() => decodeHeadingPathJson('["ok",""]'), throwsFormatException);
      expect(() => decodeHeadingPathJson('[42]'), throwsFormatException);
    },
  );
}
