import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'guard_utils.dart';

/// S2-R3-1 → S3-A2: режим рассуждения обязан доходить до **каждого**
/// прод-вызова LLM, а поле запроса `thinking` — писать только
/// OpenAI-совместимый адаптер.
///
/// A6 снял `disabled` с прод-дефолта (каталог снова не задаёт режим). S3-A2
/// сделал режим гибридным: генерация карточек берёт перекрытие запроса
/// (`reasoningOverride`) поверх режима аккаунта, а служебные вызовы
/// (критик/классификатор/роутер) рассуждать не должны — им передаётся явный
/// `ReasoningMode.disabled`.
///
/// Почему проверка по исходникам: критик, классификатор изображений, роутер
/// пожеланий и v3-порт сами создают адаптер внутри (`_adapterFor`) и не
/// принимают его injection-ом; тело их запроса иначе проверяется только живым
/// прогоном. Guard не даёт молча потерять `reasoning:` при рефакторинге —
/// потеря сразу превращается в «явный disabled аккаунта игнорируется» или
/// «служебный вызов снова рассуждает».
void main() {
  const Map<String, String> prodCallSites = <String, String>{
    'генерация карточек': 'lib/api/generation/card_generation_service.dart',
    'семантический критик': 'lib/api/generation/http_card_critic.dart',
    'классификатор изображений':
        'lib/api/generation/http_image_strategy_classifier.dart',
    'роутер пожеланий': 'lib/api/generation/http_intent_resolver.dart',
    'v3-порт карточек': 'lib/api/generation/cards_batch_port.dart',
  };

  /// Что именно обязан передать каждый прод-вызов (S3-A2).
  const Map<String, String> expectedWiring = <String, String>{
    'генерация карточек':
        'request.reasoningOverride ?? account.effectiveReasoning',
    'семантический критик': 'reasoning: ReasoningMode.disabled',
    'классификатор изображений': 'reasoning: ReasoningMode.disabled',
    'роутер пожеланий': 'reasoning: ReasoningMode.disabled',
    'v3-порт карточек': 'account.effectiveReasoning',
  };

  test('каждый прод-вызов LLM передаёт режим рассуждения', () {
    final List<String> missing = <String>[];
    for (final MapEntry<String, String> entry in prodCallSites.entries) {
      final String source = readRepoFile(entry.value);
      final String expected = expectedWiring[entry.key]!;
      if (!source.contains(expected)) {
        missing.add('${entry.key} (${entry.value}): ожидалось «$expected»');
      }
    }
    expect(
      missing,
      isEmpty,
      reason:
          'Режим рассуждения не прокинут в прод-вызов: $missing. '
          'S3-A2: генерация — override запроса поверх аккаунта, служебные '
          'вызовы — явный disabled.',
    );
  });

  test('поле thinking пишет только OpenAI-совместимый адаптер', () {
    final List<File> files = repoFiles(
      'lib/api/providers',
      include: (String name) => name.endsWith('.dart'),
    );
    expect(files, isNotEmpty);
    final List<String> wrong = <String>[];
    for (final File file in files) {
      final String name = file.uri.pathSegments.last;
      final bool writesThinking = RegExp(r"\['thinking'\]")
          .hasMatch(file.readAsStringSync());
      if (writesThinking != (name == 'openai_compatible_adapter.dart')) {
        wrong.add(name);
      }
    }
    expect(
      wrong,
      isEmpty,
      reason:
          '`thinking` — поле DeepSeek (openaiCompletions), его не должны '
          'получать нативные протоколы: $wrong',
    );
  });
}
