import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/cards_part_generator.dart';
import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';

/// ВРЕМЕННЫЙ калькулятор: стоимость конфигураций «до/после» по реальным
/// константам кода. Не измеряет сеть — считает запросы и символы входа.
void main() {
  // Константы из аудита (проверены по коду).
  const int sysChars = 27929; // gen-ru-v13
  const int criticSysChars = 5972; // critic-v4
  const int classifierSysChars = 4901; // image-stage-v2
  const int routerSysChars = 4372; // intent-router-v2
  const double charsPerToken = 2.5;
  const int coverageChars = 2400; // ≈1 200 токен-экв.
  const double cardCharsInCritic = 450;

  // Кейс: методичка, 1 работа, N=50; юниты и квоты из аудита.
  final List<(String, int, int)> units = <(String, int, int)>[
    ('u1 цель', 700, 2),
    ('u2 теория', 11070, 30),
    ('u3 формулы', 2070, 6),
    ('u4 порядок', 3070, 2),
    ('u5 вопросы', 3470, 10),
  ];

  double tokens(int chars) => chars / charsPerToken;

  Map<String, Object> measure({
    required int genBatch,
    required int criticBatch,
    required int classifierBatch,
  }) {
    var genRequests = 0;
    var genChars = 0;
    var criticRequests = 0;
    var criticChars = 0;
    var cards = 0;
    for (final (String _, int text, int quota) in units) {
      final int parts = (quota / genBatch).ceil();
      genRequests += parts;
      genChars += parts * (sysChars + text + coverageChars + 200);
      final int chunks = (quota / criticBatch).ceil();
      criticRequests += chunks;
      criticChars +=
          chunks *
          (criticSysChars +
              text +
              coverageChars +
              (quota * cardCharsInCritic).round());
      cards += quota;
    }
    final int classifierRequests = (cards / classifierBatch).ceil();
    final int classifierChars =
        classifierRequests * classifierSysChars + cards * 450;
    final int routerRequests = 1;
    final int routerChars = routerSysChars + 300;

    final int totalChars =
        genChars + criticChars + classifierChars + routerChars;
    return <String, Object>{
      'genRequests': genRequests,
      'genTokens': tokens(genChars).round(),
      'criticRequests': criticRequests,
      'criticTokens': tokens(criticChars).round(),
      'classifierRequests': classifierRequests,
      'classifierTokens': tokens(classifierChars).round(),
      'routerRequests': routerRequests,
      'totalTokens': tokens(totalChars).round(),
      'llmCalls': genRequests + criticRequests + classifierRequests + 1,
      // Модель стоимости: вход 2,1 CNY/млн, выход 8,4 CNY/млн (аудит).
      'costCNY': (tokens(totalChars) * 2.1 / 1e6) + (cards * 220 * 8.4 / 1e6),
    };
  }

  test('cost model old vs new', () {
    // Старые значения: партия 15 (из git-истории), критик 20, классификатор 20.
    final Map<String, Object> old = measure(
      genBatch: 15,
      criticBatch: 20,
      classifierBatch: 20,
    );
    final Map<String, Object> now = measure(
      genBatch: kRoundMaxCardsPerRequest,
      criticBatch: const CriticSettings().maxCardsPerBatch,
      classifierBatch: const ImageStagePolicy().classifyBatchSize,
    );
    // ignore: avoid_print
    print('OLD $old');
    // ignore: avoid_print
    print('NEW $now');
    final double oldTokens = (old['totalTokens']! as int).toDouble();
    final double newTokens = (now['totalTokens']! as int).toDouble();
    // ignore: avoid_print
    print(
      'DELTA tokens=${((newTokens / oldTokens - 1) * 100).toStringAsFixed(1)}% '
      'cost=${(((now['costCNY']! as double) / (old['costCNY']! as double) - 1) * 100).toStringAsFixed(1)}% '
      'calls=${old['llmCalls']}->${now['llmCalls']}',
    );
    // Прогон с двумя волнами добора: каждая волна повторяет gen+critic по
    // юнитам с остатком (4 юнита) — консервативно считаем 60 % от первой волны.
    final double waves = 1.6;
    for (final Map<String, Object> row in <Map<String, Object>>[old, now]) {
      final double tokens1 = (row['totalTokens']! as int).toDouble();
      final double cost = (row['costCNY']! as double);
      // ignore: avoid_print
      print(
        'RUNx$waves tokens=${(tokens1 * waves).round()} '
        'costCNY=${(cost * waves).toStringAsFixed(3)}',
      );
    }
    expect(math.max(1, 1), 1);
  });
}
