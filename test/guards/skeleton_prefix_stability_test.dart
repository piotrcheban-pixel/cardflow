/// Guard L1 + W4 (S5-P1b): префикс запроса со скелетом остаётся кэш-дружелюбным.
///
/// Скелет концептов — константа юнита, поэтому он обязан жить в стабильном
/// префиксе (после `</rules>`/`</wishes>`, до `<task>`). Внутри частей одной
/// квоты меняется только `<cards>`, между волнами — только `<coverage>`;
/// блок `<skeleton>` во всех запросах юнита одинаков — префиксный кэш
/// провайдера не ломается.
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/domain/generation/plan/unit.dart';

void main() {
  // Формат — `coverage_prompt.dart:154-179`: волна 2 — `definition` покрыт.
  const String wave1 =
      'не покрыто: definition (якорь: Сила — это векторная величина), '
      'formula (якорь: F = ma)';
  const String wave2 =
      'не покрыто: formula (якорь: F = ma); покрыто: definition ×1';

  // Скелет юнита — константа: id стабильны, якоря дословны, ≤ 120 символов.
  const String skeletonBlock =
      '- c1 | definition | Сила — это векторная величина\n'
      '- c2 | formula | F = ma';

  final Unit unit = Unit(
    id: 'unit:000000000000001',
    fileId: 'file-a.docx',
    fileName: 'file-a.docx',
    headingPath: <String>['Лабораторная работа № 5', 'Сила и масса'],
    pageFrom: 3,
    pageTo: 4,
    charStart: 0,
    charEnd: 100,
    tokenEstimate: 30,
    mass: 1,
    kind: UnitKind.theory,
    text:
        'Сила — это векторная величина, измеряется в ньютонах (Н).\n'
        'Масса — мера инертности, килограмм (кг).',
  );

  /// Вызов части/волны юнита production-сборщиком с одним и тем же скелетом.
  String userContent({
    required int limit,
    required String coverage,
    String? rulesBlock,
  }) => buildGenerationUserContentFromUnits(
    units: <Unit>[unit],
    wishes: 'Акцент на формулах',
    limit: limit,
    coverage: coverage,
    rulesBlock: rulesBlock,
    skeletonBlock: skeletonBlock,
  );

  String prefixOf(String content) => generationUserContentPrefix(content);
  String tailOf(String content) => content.substring(prefixOf(content).length);

  /// Строка блока `<skeleton>…</skeleton>` вместе с обёрткой.
  String skeletonOf(String content) {
    final int start = content.indexOf('<skeleton>');
    final int end = content.indexOf('</skeleton>');
    expect(start, isNonNegative, reason: 'блок <skeleton> потерян');
    expect(end, greaterThan(start));
    return content.substring(start, end + '</skeleton>'.length);
  }

  test('части квоты и волны: меняются только <cards> и <coverage>', () {
    final String part = userContent(limit: 25, coverage: wave1);
    final String topUp = userContent(limit: 10, coverage: wave1);
    final String nextWave = userContent(limit: 10, coverage: wave2);

    expect(prefixOf(topUp), prefixOf(part), reason: 'квота сдвинула префикс');
    expect(
      prefixOf(nextWave),
      prefixOf(part),
      reason: 'волна сдвинула префикс',
    );

    // Хвост обязан различаться, иначе тест ничего не ловит.
    final String tailPart = tailOf(part);
    final String tailTopUp = tailOf(topUp);
    final String tailWave = tailOf(nextWave);
    expect(tailPart, isNot(tailTopUp));
    expect(tailTopUp, isNot(tailWave));
    // Между частями квоты меняется ровно число в `<cards>`…
    expect(
      tailPart.replaceFirst('<cards>25</cards>', '<cards>10</cards>'),
      tailTopUp,
      reason: 'между частями изменилось что-то кроме <cards>',
    );
    // …между волнами — ровно содержимое `<coverage>`.
    expect(
      tailTopUp.replaceFirst(wave1, wave2),
      tailWave,
      reason: 'между волнами изменилось что-то кроме <coverage>',
    );
  });

  test('<skeleton> в стабильном префиксе и одинаков во всех частях юнита', () {
    final String part = userContent(limit: 25, coverage: wave1);
    final String topUp = userContent(limit: 10, coverage: wave1);
    final String nextWave = userContent(limit: 10, coverage: wave2);

    final String skeleton = skeletonOf(part);
    expect(skeleton, contains('- c1 | definition |'));
    expect(skeleton, contains('- c2 | formula |'));

    expect(
      skeletonOf(topUp),
      skeleton,
      reason: 'скелет сдвинулся между частями',
    );
    expect(
      skeletonOf(nextWave),
      skeleton,
      reason: 'скелет сдвинулся между волнами',
    );
    expect(
      skeletonBlock,
      isNot(contains('</skeleton>')),
      reason: 'домен отдаёт строки скелета, обёртку добавляет сборщик',
    );

    for (final String content in <String>[part, topUp, nextWave]) {
      final String prefix = prefixOf(content);
      expect(prefix, contains('<skeleton>'));
      expect(prefix, contains('</skeleton>'));
      expect(
        '<skeleton>'.allMatches(content).length,
        1,
        reason: 'скелет ровно один раз',
      );
      expect(tailOf(content), isNot(contains('<skeleton>')));
      for (final String marker in <String>['<task>', '<cards>', '<coverage>']) {
        expect(prefix, isNot(contains(marker)), reason: '$marker в префиксе');
      }
    }
  });

  test('с <rules>: скелет после </rules> и до <task>, префикс стабилен', () {
    const String rules = '[HARD CONSTRAINT] не выходи за материал';
    final String part = userContent(
      limit: 25,
      coverage: wave1,
      rulesBlock: rules,
    );
    final String topUp = userContent(
      limit: 10,
      coverage: wave1,
      rulesBlock: rules,
    );
    final String nextWave = userContent(
      limit: 10,
      coverage: wave2,
      rulesBlock: rules,
    );

    final String prefix = prefixOf(part);
    expect(prefixOf(topUp), prefix);
    expect(prefixOf(nextWave), prefix);
    expect(
      prefix.indexOf('</rules>'),
      lessThan(prefix.indexOf('<skeleton>')),
      reason: 'скелет обязан идти после </rules>',
    );
    expect(
      prefix.indexOf('</skeleton>'),
      lessThan(part.indexOf('\n<task>')),
      reason: 'скелет обязан идти до изменяемого хвоста',
    );
    expect(skeletonOf(topUp), skeletonOf(part));
    expect(skeletonOf(nextWave), skeletonOf(part));
  });
}
