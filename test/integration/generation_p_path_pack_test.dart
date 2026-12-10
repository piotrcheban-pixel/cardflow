import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/card_generation_service.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/http/generation_http_client.dart';
import 'package:tezo/api/providers/generation_provider_adapter.dart';
import 'package:tezo/api/providers/openai_compatible_adapter.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generation_report.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_builder.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/text/document_format.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/distinct_questions.dart';
import '../helpers/generation_fakes.dart';

/// S2-R2 §8.5: упаковка юнитов в P-пути через **настоящую** проводку
/// (`GenerationPPathRunner` → `PackedUnitCardsGenerator` →
/// `CardsPartGenerator` → `CardGenerationService` → `GenerationTransport`).
///
/// Проверяется: 3 юнита уходят одним cards-вызовом с блоком `<units>`,
/// принятые карточки раскладываются по своим юнитам (`crossUnitLeak == 0`),
/// второй запрос просит только дефицит, а один юнит (S1) даёт байт-в-байт
/// прежний запрос и то же число вызовов.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  test(
    '3 юнита → 1 cards-вызов с <units>; добор — только по дефициту',
    () async {
      final ParsedDocument document = _document();
      final List<Unit> units = const UnitBuilder().build(<ParsedDocument>[
        document,
      ]);
      expect(units, hasLength(3), reason: 'фикстура даёт ровно три юнита');
      final String deficitUnit = units
          .firstWhere((Unit unit) => unit.text.contains('Масса'))
          .id;
      final _PackTransport transport = _PackTransport(
        countFor: (String unitId, int requested, int call) {
          // Первая волна: недодаём второй юнит (дефицит 1).
          if (call == 1) {
            return unitId == deficitUnit ? 0 : 1;
          }
          return requested;
        },
      );
      final GenerationPPathRunner runner = GenerationPPathRunner(
        caller: _service(transport),
        runStore: DriftGenerationRunStore(database),
        clock: const _FixedClock(),
        // A6: упаковка снята с прод-дефолта — механизм проверяется явно.
        unitPacking: const UnitPackLimits(),
      );

      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'S2-R2 pack',
          requestedCards: 3,
        ),
        runId: 'run-pack-3',
      );

      expect(transport.cardsCalls, 2, reason: '1 пак + 1 добор по дефициту');
      final String first = transport.userContents.first;
      expect(first, contains('<units>'));
      expect(
        RegExp(
          r'^- unit:[^\n]+ — 1$',
          multiLine: true,
        ).allMatches(first).length,
        3,
        reason: 'три квоты по одной карточке',
      );
      expect(first, contains('<cards>3</cards>'));
      expect(
        RegExp('## \\[').allMatches(first).length,
        3,
        reason: 'материал первого запроса — все три юнита',
      );

      final String second = transport.userContents[1];
      expect(second, isNot(contains('<units>')), reason: 'добор — один юнит');
      expect(
        RegExp('## \\[').allMatches(second).length,
        1,
        reason: 'второй запрос несёт только юнит с дефицитом',
      );
      expect(second, contains('## [$deficitUnit]'));

      expect(result.cards, hasLength(3), reason: 'Σ accepted == N');
      expect(result.crossUnitLeak, 0, reason: 'GH-02/провенанс: утечки нет');
      expect(result.excerptNotInUnitDropped, 0);
      expect(result.report, isNotNull);
      final Map<String, int> acceptedByUnit = <String, int>{
        for (final UnitCoverage coverage in result.report!.unitCoverage)
          coverage.unitId: coverage.accepted,
      };
      expect(acceptedByUnit.values.fold<int>(0, (int a, int b) => a + b), 3);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'S1-контроль: один юнит — те же байты запроса и то же число вызовов',
    () async {
      final _PackTransport packed = _PackTransport(
        countFor: (String unitId, int requested, int call) => requested,
      );
      final _PackTransport plain = _PackTransport(
        countFor: (String unitId, int requested, int call) => requested,
      );
      final GenerationRunResult packedResult = await _runSingle(
        database,
        packed,
        unitPacking: const UnitPackLimits(),
      );
      final GenerationRunResult plainResult = await _runSingle(
        database,
        plain,
        unitPacking: null,
      );

      expect(packed.cardsCalls, plain.cardsCalls);
      expect(packed.cardsCalls, 1);
      expect(
        packed.userContents,
        plain.userContents,
        reason: 'пак из одного юнита обязан быть байт-в-байт прежним',
      );
      expect(packed.userContents.single, isNot(contains('<units>')));
      expect(packedResult.cards.length, plainResult.cards.length);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('прод-дефолт упаковки — выключена (A6): поле unitPacking = null', () {
    final GenerationPPathRunner runner = GenerationPPathRunner(
      caller: _service(_PackTransport(countFor: (_, _, _) => 0)),
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
    );
    expect(
      runner.unitPacking,
      isNull,
      reason: 'A6: упаковка юнитов снята с прод-дефолта, ветка осталась швом',
    );
  });
}

/// Явный режим упаковки: A6 снял упаковку с прод-дефолта, поэтому тесты
/// механизма передают [UnitPackLimits] или `null` сами.
Future<GenerationRunResult> _runSingle(
  AppDatabase database,
  _PackTransport transport, {
  required UnitPackLimits? unitPacking,
}) {
  final GenerationPPathRunner runner = GenerationPPathRunner(
    caller: _service(transport),
    runStore: DriftGenerationRunStore(database),
    clock: const _FixedClock(),
    unitPacking: unitPacking,
  );
  return runner.run(
    GenerationRunRequest(
      documents: <ParsedDocument>[_singleDocument()],
      account: testProviderAccount(modelId: 'deepseek-chat'),
      deckName: 'S1 control',
      requestedCards: 5,
    ),
    runId: 'run-s1-${unitPacking == null ? 'plain' : 'packed'}',
  );
}

CardGenerationService _service(_PackTransport transport) {
  return CardGenerationService(
    adapters: const <OpenAiCompatibleAdapter>[OpenAiCompatibleAdapter()],
    apiKeyStore: FakeApiKeyStore(<String, String>{'deepseek': 'test-key'}),
    httpClient: transport,
  );
}

ParsedDocument _document() {
  const List<String> blocks = <String>[
    'Лабораторная работа № 1. Сила\n\n'
        'Сила — это мера взаимодействия тел, измеряемая в ньютонах. '
        'Сила характеризует действие одного тела на другое и направлена '
        'вдоль линии взаимодействия тел.',
    'Лабораторная работа № 2. Масса\n\n'
        'Масса — это мера инертности тела, измеряемая в килограммах. '
        'Масса определяет ускорение тела под действием приложенной силы '
        'и не зависит от положения тела.',
    'Лабораторная работа № 3. Работа\n\n'
        'Работа — это мера передачи энергии, измеряемая в джоулях. '
        'Работа силы равна произведению силы на перемещение тела '
        'вдоль направления действия силы.',
  ];
  final String text = blocks.join('\n\n');
  return ParsedDocument(
    format: DocumentFormat.txt,
    fileName: 'three_units.txt',
    text: text,
    sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
  );
}

ParsedDocument _singleDocument() {
  const String text =
      'Лабораторная работа № 1. Сила\n\n'
      'Сила — это мера взаимодействия тел, измеряемая в ньютонах. '
      'Сила характеризует действие одного тела на другое и направлена '
      'вдоль линии взаимодействия тел. Масса — это мера инертности тела, '
      'измеряемая в килограммах.';
  return ParsedDocument(
    format: DocumentFormat.txt,
    fileName: 'one_unit.txt',
    text: text,
    sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
  );
}

/// Транспорт-скрипт: карточки строятся из `<materials>` **этого** запроса,
/// квоты берутся из блока `<units>`, число карточек — из [countFor].
final class _PackTransport implements GenerationTransport {
  _PackTransport({required this.countFor});

  /// Сколько карточек отдать юниту: `unitId`, запрошено, номер cards-вызова.
  final int Function(String unitId, int requested, int call) countFor;

  final List<String> userContents = <String>[];
  int cardsCalls = 0;
  int _sequence = 0;

  @override
  Future<Map<String, Object?>> postJson(
    ProviderRequest request, {
    CancelToken? cancelToken,
  }) async {
    final String user = _userOf(request);
    userContents.add(user);
    cardsCalls++;
    final List<Map<String, Object?>> cards = _cardsOf(user, cardsCalls);
    final String content = jsonEncode(<String, Object?>{
      'cards': cards,
      'source_exhausted': false,
      'shortfall_reason': null,
    });
    return <String, Object?>{
      'id': 'pack-$cardsCalls',
      'object': 'chat.completion',
      'created': 0,
      'model': 'deepseek-chat',
      'choices': <Object?>[
        <String, Object?>{
          'index': 0,
          'message': <String, Object?>{'role': 'assistant', 'content': content},
          'finish_reason': 'stop',
        },
      ],
      'usage': <String, Object?>{
        'prompt_tokens': 100,
        'completion_tokens': 60,
        'total_tokens': 160,
      },
    };
  }

  List<Map<String, Object?>> _cardsOf(String user, int call) {
    final Map<String, String> bodies = _unitBodiesOf(user);
    final List<({String unitId, int count})> quotas = _quotasOf(user);
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[];
    if (quotas.isNotEmpty) {
      for (final ({String unitId, int count}) quota in quotas) {
        final String? body = bodies[quota.unitId];
        if (body == null) continue;
        final int take = countFor(quota.unitId, quota.count, call);
        for (var index = 0; index < take; index++) {
          cards.add(_card(quota.unitId, body, _sequence++));
        }
      }
      return cards;
    }
    // Один юнит: квота — `<cards>` запроса; берём первый юнит материалов.
    if (bodies.isEmpty) return cards;
    final String unitId = bodies.keys.first;
    final int requested = _intBetween(user, '<cards>', '</cards>') ?? 1;
    final int take = countFor(unitId, requested, call);
    for (var index = 0; index < take && index < requested; index++) {
      cards.add(_card(unitId, bodies[unitId]!, _sequence++));
    }
    return cards;
  }

  Map<String, Object?> _card(String unitId, String body, int sequence) {
    final String excerpt = body.length <= 100 ? body : body.substring(0, 100);
    return <String, Object?>{
      'front': distinctQuestion(sequence),
      'back': distinctAnswer(sequence),
      'card_type': 'basic',
      'source_excerpt': excerpt,
    };
  }

  /// Тело юнитов из `<materials>`: `id → текст` (без заголовков `## [id]`).
  static Map<String, String> _unitBodiesOf(String user) {
    final String? materials = _between(user, '<materials>', '</materials>');
    if (materials == null || materials.trim().isEmpty) {
      return <String, String>{};
    }
    final List<String> lines = materials.split('\n');
    final Map<String, String> bodies = <String, String>{};
    String? current;
    final List<String> buffer = <String>[];
    void flush() {
      final String? id = current;
      if (id == null) return;
      final String text = buffer.join('\n').trim();
      if (text.isNotEmpty) bodies[id] = text;
      buffer.clear();
    }

    for (final String line in lines) {
      if (line.startsWith('Файл: ')) continue;
      final RegExpMatch? heading = RegExp(r'^## \[([^\]\n]+)\]')
          .firstMatch(line);
      if (heading != null) {
        flush();
        current = heading.group(1)!.trim();
        continue;
      }
      if (current != null) buffer.add(line);
    }
    flush();
    return bodies;
  }

  /// Квоты блока `<units>`: `unitId → cards`.
  static List<({String unitId, int count})> _quotasOf(String user) {
    final String? block = _between(user, '<units>', '</units>');
    if (block == null) return const <({String unitId, int count})>[];
    final List<({String unitId, int count})> quotas =
        <({String unitId, int count})>[];
    for (final String line in block.split('\n')) {
      final RegExpMatch? match = RegExp(r'^- (\S+) — (\d+)$')
          .firstMatch(line.trim());
      if (match == null) continue;
      quotas.add((
        unitId: match.group(1)!.trim(),
        count: int.parse(match.group(2)!),
      ));
    }
    return quotas;
  }

  static String _userOf(ProviderRequest request) {
    final Object? messages = request.body['messages'];
    if (messages is! List || messages.isEmpty) return '';
    final Object? last = messages.last;
    if (last is! Map) return '';
    final Object? content = last['content'];
    if (content is String) return content;
    if (content is! List) return '';
    final StringBuffer buffer = StringBuffer();
    for (final Object? part in content) {
      if (part is Map && part['text'] is String) {
        buffer.write(part['text'] as String);
      }
    }
    return buffer.toString();
  }

  static String? _between(String text, String open, String close) {
    final int start = text.indexOf(open);
    if (start < 0) return null;
    final int from = start + open.length;
    final int end = text.indexOf(close, from);
    return end < 0 ? null : text.substring(from, end);
  }

  static int? _intBetween(String text, String open, String close) =>
      int.tryParse((_between(text, open, close) ?? '').trim());
}

/// Фиксированные часы прогона.
class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 10, 12);
}
