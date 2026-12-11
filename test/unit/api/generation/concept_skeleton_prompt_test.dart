import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_prompt.dart';
import 'package:tezo/api/prompts/concept_skeleton_prompt.dart';
import 'package:tezo/domain/generation/coverage/coverage_element.dart';
import 'package:tezo/domain/generation/plan/concept_skeleton.dart';

/// W4 (S5-P1a): скелет концептов — промпт `concept-skeleton-v1`, strict-схема
/// ответа и вставка блока `<skeleton>` в пользовательское сообщение генерации.
void main() {
  test('concept-skeleton-v1: копия в docs совпадает байт в байт', () {
    expect(conceptSkeletonPromptVersion, 'concept-skeleton-v1');
    final File file = File('docs/prompts/concept-skeleton-v1.txt');
    expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
    expect(
      utf8.encode(conceptSkeletonSystemPrompt),
      file.readAsBytesSync(),
      reason: 'Промпт в коде должен быть дословной копией файла',
    );
  });

  test('схема: object, ответ только {concepts}, kind — enum из TargetKind', () {
    final Map<String, Object?> schema = conceptSkeletonResponseSchema;
    expect(schema['type'], 'object');
    expect(schema['additionalProperties'], isFalse);
    expect(schema['required'], contains('concepts'));
    final Map<String, Object?> properties =
        schema['properties']! as Map<String, Object?>;
    final Map<String, Object?> concepts =
        properties['concepts']! as Map<String, Object?>;
    expect(concepts['type'], 'array');
    final Map<String, Object?> items =
        concepts['items']! as Map<String, Object?>;
    expect(items['type'], 'object');
    expect(items['additionalProperties'], isFalse);
    final Map<String, Object?> itemProperties =
        items['properties']! as Map<String, Object?>;
    final Map<String, Object?> kind =
        itemProperties['kind']! as Map<String, Object?>;
    expect(kind['type'], 'string');
    expect(
      kind['enum'],
      containsAll(TargetKind.values.map((TargetKind kind) => kind.wireName)),
      reason: 'wire-имена всех видов TargetKind обязаны быть в enum',
    );
  });

  test('блок <skeleton> стоит после </rules> и до <task>', () {
    final String content = buildGenerationUserContent(
      materialsText: 'Материал юнита.',
      wishes: 'Пожелание',
      limit: 3,
      rulesBlock: 'R',
      skeletonBlock: '<skeleton>\n- c1 | definition | X\n</skeleton>',
    );

    final int rulesEnd = content.indexOf('</rules>');
    final int skeletonStart = content.indexOf('<skeleton>');
    final int taskStart = content.indexOf('<task>');
    expect(rulesEnd, greaterThanOrEqualTo(0), reason: 'нет </rules>');
    expect(
      skeletonStart,
      greaterThan(rulesEnd),
      reason: '<skeleton> должен идти после </rules>',
    );
    expect(
      taskStart,
      greaterThan(skeletonStart),
      reason: '<skeleton> должен идти до изменяемого хвоста <task>',
    );
    expect(content, contains('- c1 | definition | X'));
  });

  test('skeletonBlock: null и пустая строка не меняют байты промпта', () {
    String build({String? skeletonBlock}) => buildGenerationUserContent(
      materialsText: 'Материал юнита.',
      wishes: 'Пожелание',
      limit: 3,
      rulesBlock: 'R',
      skeletonBlock: skeletonBlock,
    );

    final String base = build();
    expect(
      build(skeletonBlock: null),
      base,
      reason: 'null — тот же промпт, что и без параметра',
    );
    expect(
      build(skeletonBlock: ''),
      base,
      reason: 'пустая строка не добавляет блок',
    );
    expect(base, isNot(contains('<skeleton>')));
  });

  test(
    'ConceptSkeleton: пустой isEmpty/promptBlock null, непустой — строки',
    () {
      const ConceptSkeleton empty = ConceptSkeleton(
        unitId: 'u1',
        concepts: <SkeletonConcept>[],
      );
      expect(empty.isEmpty, isTrue);
      expect(empty.promptBlock, isNull);

      const ConceptSkeleton filled = ConceptSkeleton(
        unitId: 'u1',
        concepts: <SkeletonConcept>[
          SkeletonConcept(
            id: 'c1',
            text: 'виды потерь',
            kind: TargetKind.classification,
          ),
          SkeletonConcept(
            id: 'c2',
            text: 'формула КПД',
            kind: TargetKind.formula,
          ),
        ],
      );
      expect(filled.isEmpty, isFalse);
      final String block = filled.promptBlock!;
      expect(block, contains('- c1 |'));
      expect(block, contains('classification'));
      expect(
        block,
        isNot(contains('<task>')),
        reason: 'promptBlock — только строки скелета, не хвост задания',
      );
    },
  );
}
