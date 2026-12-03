import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/api/generation/generation_p_path.dart';
import 'package:cardflow/api/generation/payload_card_caller.dart';
import 'package:cardflow/data/db/app_database.dart';
import 'package:cardflow/data/generation/drift_generation_run_store.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generation_provider.dart';
import 'package:cardflow/domain/generation/generation_request.dart';
import 'package:cardflow/domain/generation/generation_result.dart';
import 'package:cardflow/domain/generation/generation_run.dart';
import 'package:cardflow/domain/generation/ports.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// Задача «Перемешивание карточек»: в конце генерации принятые карточки
/// перемешиваются случайным seed-ом. Два одинаковых прогона не должны давать
/// один и тот же порядок, при этом набор карточек обязан совпадать.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  test('два одинаковых прогона дают разные порядки карточек', () async {
    final _StableUnitCaller caller = _StableUnitCaller();
    final GenerationAuditLog audit = GenerationAuditLog();
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      importer: (String runId, String? deckId, String deckName) async => 0,
      clock: const _FixedClock(),
      audit: audit,
    );

    final List<List<String>> orders = <List<String>>[];
    for (var run = 0; run < 3; run++) {
      final GenerationRunResult result = await runner.run(
        _request(cards: 10),
        runId: 'run-shuffle-$run',
      );
      expect(result.cards, hasLength(10), reason: 'ни одна карточка не теряется');
      orders.add(<String>[
        for (final GeneratedCard card in result.cards) card.front,
      ]);
    }
    audit.dispose();

    // Устойчивость к редкому совпадению: случайный порядок проверяем на трёх
    // прогонах, а не на паре.
    expect(
      orders.map((List<String> order) => order.join('|')).toSet(),
      hasLength(greaterThan(1)),
      reason:
          'порядок карточек обязан меняться между запусками, '
          'получены одинаковые: ${orders.first.join(', ')}',
    );
    for (final List<String> order in orders) {
      expect(order.toSet(), hasLength(10), reason: 'дублей быть не должно');
      expect(
        order.toSet(),
        orders.first.toSet(),
        reason: 'набор карточек между прогонами не меняется',
      );
    }
  });
}

GenerationRunRequest _request({required int cards}) {
  final String text = List<String>.generate(
    8,
    (int index) =>
        'Определение $index: сила равна произведению массы на ускорение. '
        'Импульс тела сохраняется в замкнутой системе.',
  ).join('\n');
  return GenerationRunRequest(
    documents: <ParsedDocument>[
      ParsedDocument(
        format: DocumentFormat.txt,
        fileName: 'тема.txt',
        text: text,
        sections: <ParsedSection>[
          ParsedSection(start: 0, end: text.length),
        ],
      ),
    ],
    account: testProviderAccount(modelId: 'deepseek-chat'),
    deckName: 'Перемешивание',
    requestedCards: cards,
  );
}

/// Стабильный фейк модели: одинаковый материал и одинаковые карточки в каждом
/// прогоне (иначе различие порядка объяснялось бы разным текстом).
class _StableUnitCaller implements PayloadCardCaller {
  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    final String excerpt = _excerptOf(request.materialsText);
    final List<Map<String, Object?>> payloads = <Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': 'Вопрос ${index + 1}: что такое сила?',
          'back': 'Ответ ${index + 1}: мера взаимодействия тел.',
          'card_type': 'basic',
          'source_excerpt': excerpt,
        },
    ];
    payloadSink?.call(payloads, null);
    return GenerationResult(
      provider: GenerationProvider.openai,
      model: request.account.modelId,
      promptVersion: promptVersion,
      cards: const <GeneratedCard>[],
      usage: const TokenUsage(
        promptTokens: 100,
        completionTokens: 50,
        totalTokens: 150,
      ),
    );
  }

  static String _excerptOf(String materials) {
    final String body = materials
        .split('\n')
        .where((String line) => !line.trimLeft().startsWith('## ['))
        .where((String line) => !line.startsWith('Файл:'))
        .join('\n')
        .trim();
    return body.length <= 400 ? body : body.substring(0, 400);
  }
}

class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 3, 9);
}
