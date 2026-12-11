import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/prompts/critic_prompt.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';

/// S3-A3: промпт критика `critic-v4` — компактный ответ, только отклонённые
/// карточки `[{"id","reason"}]`. Блок «КАК ЧИТАТЬ КАРТОЧКУ» (v4) прямо
/// защищает нормальные cloze-карточки от ложного `tooVague`.
void main() {
  test('critic-v4 совпадает с docs/prompts/critic-v4.txt', () {
    expect(cardCriticPromptVersion, 'critic-v4');
    final File file = File('docs/prompts/critic-v4.txt');
    expect(file.existsSync(), isTrue);
    expect(
      utf8.encode(cardCriticSystemPrompt),
      file.readAsBytesSync(),
      reason: 'промпт хранится в коде и документации байт в байт',
    );
  });

  test('предыдущие версии сохранены (critic-v1, critic-v2, critic-v3)', () {
    for (final String version in <String>[
      'critic-v1',
      'critic-v2',
      'critic-v3',
    ]) {
      final File previous = File('docs/prompts/$version.txt');
      expect(previous.existsSync(), isTrue, reason: version);
      expect(previous.lengthSync(), greaterThan(0), reason: version);
    }
  });

  test('служебные вопросы по-прежнему перечислены и отклоняются', () {
    // Категория требования: защита, оформление, преподаватель, баллы, срок.
    for (final String category in <String>[
      'преподаватель',
      'защит',
      'балл',
      'срок',
      'титульный лист',
      'оформление',
      'номер работы',
      'объём методички',
    ]) {
      expect(
        cardCriticSystemPrompt.toLowerCase(),
        contains(category),
        reason: 'промпт называет категорию «$category»',
      );
    }
    expect(cardCriticSystemPrompt, contains('notEducational'));
    expect(cardCriticSystemPrompt, contains('Всегда отклоняй'));
    expect(cardCriticSystemPrompt, contains('правкой это не спасается'));
  });

  test('правило почти-дубля есть в промпте', () {
    expect(cardCriticSystemPrompt, contains('duplicate'));
    expect(cardCriticSystemPrompt, contains('reason="duplicate"'));
    expect(cardCriticSystemPrompt, contains('переформулировка'));
    expect(cardCriticSystemPrompt, contains('вопрос и обратный ему вопрос'));
    // Разные грани одного закона дублями не считаются — защита от перебора.
    expect(cardCriticSystemPrompt, contains('дублями НЕ считаются'));
  });

  test('v4: блок «КАК ЧИТАТЬ КАРТОЧКУ» защищает cloze и LaTeX', () {
    expect(cardCriticSystemPrompt, contains('КАК ЧИТАТЬ КАРТОЧКУ'));
    // Ключевое исправление v4: скрытый ответ cloze — не «ответ в вопросе».
    expect(cardCriticSystemPrompt, contains('{{c1::…}}'));
    expect(
      cardCriticSystemPrompt,
      contains('Ответ в разметке пропуска НЕ считается «ответом в вопросе»'),
    );
    expect(cardCriticSystemPrompt, contains('LaTeX'));
    expect(
      cardCriticSystemPrompt,
      contains('обычное оформление формул, а не ошибка'),
    );
    // Тема без материала: проверка по общепринятым знаниям, notFromSource нет.
    expect(
      cardCriticSystemPrompt,
      contains('notFromSource тогда не используй'),
    );
  });

  test('v4: проверки упорядочены, первый сработавший код — причина', () {
    final List<String> ordered = <String>[
      '1. notEducational',
      '2. notFromSource',
      '3. wrongAnswer',
      '4. tooVague',
      '5. duplicate',
    ];
    int previous = -1;
    for (final String marker in ordered) {
      final int index = cardCriticSystemPrompt.indexOf(marker);
      expect(index, greaterThan(previous), reason: marker);
      previous = index;
    }
    expect(
      cardCriticSystemPrompt,
      contains('первый сработавший код — причина отклонения'),
    );
    // v4 сохраняет разделы про ограничения пользователя и второй проход.
    expect(cardCriticSystemPrompt, contains('ПОЛЬЗОВАТЕЛЬСКИЕ ОГРАНИЧЕНИЯ'));
    expect(cardCriticSystemPrompt, contains('ВТОРОЙ ПРОХОД'));
    expect(cardCriticSystemPrompt, contains('notFromSource'));
  });

  test('компактный ответ: только отклонённые, пять известных кодов', () {
    expect(cardCriticSystemPrompt, contains('{"rejected":[]}'));
    expect(
      cardCriticSystemPrompt,
      contains('Принятые карточки в ответ не попадают'),
    );
    for (final String code in <String>[
      'notEducational',
      'duplicate',
      'wrongAnswer',
      'tooVague',
      'notFromSource',
    ]) {
      expect(cardCriticSystemPrompt, contains(code), reason: code);
    }
    // Оценок, вердиктов и подсказок починки в новом формате нет.
    expect(cardCriticSystemPrompt, isNot(contains('fix_hint')));
    expect(cardCriticSystemPrompt, isNot(contains('"verdict"')));
  });

  test('схема ответа: rejected-only, id + reason из enum', () {
    final Map<String, Object?> schema = cardCriticResponseSchema;
    expect(schema['required'], <String>['rejected']);
    final Map<String, Object?> properties =
        schema['properties']! as Map<String, Object?>;
    final Map<String, Object?> rejected =
        properties['rejected']! as Map<String, Object?>;
    expect(rejected['type'], 'array');
    final Map<String, Object?> items =
        rejected['items']! as Map<String, Object?>;
    expect(items['required'], <String>['id', 'reason']);
    final Map<String, Object?> itemProperties =
        items['properties']! as Map<String, Object?>;
    expect((itemProperties['id']! as Map<String, Object?>)['type'], 'string');
    final Map<String, Object?> reason =
        itemProperties['reason']! as Map<String, Object?>;
    expect(reason['type'], 'string');
    expect(reason['enum'], <String>[
      'notEducational',
      'duplicate',
      'wrongAnswer',
      'tooVague',
      'notFromSource',
    ]);
  });

  test('сообщение критика: окна юнита, coverage, карточки и режим', () {
    final String content = buildCriticUserContent(
      const CriticBatchRequest(
        cards: <CriticCardInput>[
          CriticCardInput(
            id: 'c0',
            front: 'Что такое скольжение?',
            back: 'Отношение разности частот.',
            sourceExcerpt: 'Скольжение ротора',
          ),
        ],
        unitText:
            '<fragment cards="c0">\n'
            'Скольжение ротора — важная величина.\n'
            '</fragment>',
        coverageBlock: '<element kind="definition">…</element>',
        stricter: true,
      ),
    );

    expect(content, contains('<unit>'));
    expect(content, contains('<fragment cards="c0">'));
    expect(content, contains('Скольжение ротора — важная величина.'));
    expect(content, contains('<coverage>'));
    expect(content, contains('<card id="c0">'));
    expect(content, contains('<front>Что такое скольжение?</front>'));
    expect(content, contains('второй, более строгий проход'));
  });
}
