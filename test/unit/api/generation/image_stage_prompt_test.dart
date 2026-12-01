import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/prompts/image_stage_prompt.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';

/// P8.1: промпт `image-stage-v1` — три стратегии вместо `image_required`.
void main() {
  test('версия закреплена, текст не содержит шаблонных подстановок', () {
    expect(imageStagePromptVersion, 'image-stage-v1');
    expect(imageStageSystemPrompt.trim(), isNotEmpty);
    expect(imageStageSystemPrompt, isNot(contains(r'${')));
    expect(imageStageSystemPrompt, contains('concrete'));
    expect(imageStageSystemPrompt, contains('abstract'));
    expect(imageStageSystemPrompt, contains('none'));
    expect(imageStageSystemPrompt, isNot(contains('image_needed')));
  });

  test('константа совпадает с docs/prompts/image-stage-v1.txt байт в байт', () {
    final File file = File('docs/prompts/image-stage-v1.txt');
    expect(file.existsSync(), isTrue, reason: 'Копия промпта потеряна');
    expect(
      imageStageSystemPrompt,
      file.readAsStringSync(),
      reason: 'Промпт в коде должен быть дословной копией файла',
    );
  });

  test('схема ответа: image_strategy — enum из трёх стратегий', () {
    final Map<String, Object?> properties =
        imageStageResponseSchema['properties']! as Map<String, Object?>;
    final Map<String, Object?> decisions =
        properties['decisions']! as Map<String, Object?>;
    final Map<String, Object?> item =
        decisions['items']! as Map<String, Object?>;
    final Map<String, Object?> itemProperties =
        item['properties']! as Map<String, Object?>;
    final Map<String, Object?> strategy =
        itemProperties['image_strategy']! as Map<String, Object?>;
    expect(strategy['enum'], <Object?>['concrete', 'abstract', 'none']);
    final List<Object?> required = item['required']! as List<Object?>;
    expect(
      required,
      containsAll(<String>[
        'index',
        'image_strategy',
        'reason',
        'query',
        'fallback_query',
        'kind',
      ]),
    );
    expect(item['additionalProperties'], isFalse);
  });

  test('пользовательское сообщение: index, front, back, tags без URL', () {
    final String content = buildImageStageUserContent(<ImageClassifyCard>[
      const ImageClassifyCard(
        key: '0',
        front: 'Какой прибор измеряет диаметр?',
        back: 'Штангенциркуль.',
        tags: <String>['приборы'],
        cardType: 'basic',
      ),
    ]);
    expect(content, contains('<cards>'));
    expect(content, contains('<card index="0" type="basic" tags="приборы">'));
    expect(content, contains('<front>Какой прибор измеряет диаметр?</front>'));
    expect(content, contains('<back>Штангенциркуль.</back>'));
    expect(content, isNot(contains('http')));
  });
}
