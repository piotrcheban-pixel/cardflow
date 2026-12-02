import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/prompts/critic_prompt.dart';
import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';

void main() {
  test('critic-v1 совпадает с docs/prompts/critic-v1.txt', () {
    final File file = File('docs/prompts/critic-v1.txt');
    expect(file.existsSync(), isTrue);
    expect(
      utf8.encode(cardCriticSystemPrompt),
      file.readAsBytesSync(),
      reason: 'промпт хранится в коде и документации байт в байт',
    );
  });

  test('сообщение критика: юнит, coverage, карточки и режим', () {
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
        unitText: 'Скольжение ротора — важная величина.',
        coverageBlock: '<element kind="definition">…</element>',
        stricter: true,
      ),
    );

    expect(content, contains('<unit>'));
    expect(content, contains('Скольжение ротора — важная величина.'));
    expect(content, contains('<coverage>'));
    expect(content, contains('<card id="c0">'));
    expect(content, contains('<front>Что такое скольжение?</front>'));
    expect(content, contains('второй, более строгий проход'));
  });
}
