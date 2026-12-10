import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/generation_audit.dart';
import 'package:tezo/api/generation/generation_p_path.dart';
import 'package:tezo/api/generation/payload_card_caller.dart';
import 'package:tezo/api/parsers/txt_parser.dart';
import 'package:tezo/data/db/app_database.dart';
import 'package:tezo/data/generation/drift_generation_run_store.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generation_error.dart';
import 'package:tezo/domain/generation/generation_provider.dart';
import 'package:tezo/domain/generation/generation_request.dart';
import 'package:tezo/domain/generation/generation_result.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/intent_resolver.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_builder.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';
import 'package:tezo/domain/generation/ports.dart';
import 'package:tezo/domain/generation/wishes_scope.dart';
import 'package:tezo/domain/text/parsed_document.dart';

import '../helpers/generation_fakes.dart';

/// LLM-роутер пожеланий в production-проводке P-пути (ADR-072).
///
/// Сценарий владельца: «50 карточек по работе 5» **без слова «только»**.
/// Раньше regex не активировался и в модель уходил весь документ; теперь
/// роутер возвращает id работы 5 — в план и запросы попадают только её юниты.
void main() {
  late AppDatabase database;

  setUp(() {
    database = AppDatabase.inMemory();
  });

  tearDown(() async {
    await database.close();
  });

  Future<ParsedDocument> fixture() async {
    final Uint8List bytes = File(
      'test/fixtures/documents/lab_works_extract.txt',
    ).readAsBytesSync();
    return const TxtParser().parse(bytes, fileName: 'lab_works_extract.txt');
  }

  /// Юниты работы №5 по тому же ограничению, что и в старом пути.
  List<Unit> workFiveUnits(ParsedDocument document) {
    final ScopedDocuments scoped = restrictDocumentsToWishesScope(
      <ParsedDocument>[document],
      parseWishesScope('Только работа №5'),
    );
    return const UnitBuilder().build(scoped.documents);
  }

  GenerationPPathRunner runnerFor({
    required _FakeResolver resolver,
    required _FakeUnitCaller caller,
    GenerationAuditLog? audit,
    UnitPackLimits? packing = const UnitPackLimits(),
  }) {
    return GenerationPPathRunner(
      caller: caller,
      runStore: DriftGenerationRunStore(database),
      clock: const _FixedClock(),
      intentResolverFor: (_) => resolver,
      audit: audit,
      unitPacking: packing,
    );
  }

  test(
    '50 карточек по работе 5 без «только»: в план только юниты работы 5',
    () async {
      final ParsedDocument document = await fixture();
      final List<Unit> allUnits = const UnitBuilder().build(<ParsedDocument>[
        document,
      ]);
      final List<Unit> expected = workFiveUnits(document);
      expect(
        expected,
        isNotEmpty,
        reason: 'работа 5 находится в фикстуре; её размер зависит от документа',
      );
      expect(
        allUnits.length,
        greaterThan(expected.length),
        reason: 'без ограничения юнитов в документе больше',
      );
      // Ограничение пересобирает документ, поэтому ordinal/id его юнитов
      // отличаются от юнитов полного документа. Роутер видит полный документ:
      // выбираем те же разделы по headingPath и запоминаем их настоящие id.
      final Set<String> workHeadings = <String>{
        for (final Unit unit in expected) unit.headingPath.join(' · '),
      };
      final Set<String> expectedIds = <String>{};
      final _FakeResolver resolver = _FakeResolver((
        String wishes,
        List<Unit> units,
      ) async {
        final List<Unit> selected = <Unit>[
          for (final Unit unit in units)
            if (workHeadings.contains(unit.headingPath.join(' · '))) unit,
        ];
        expectedIds.addAll(selected.map((Unit unit) => unit.id));
        return IntentResolution.resolved(
          selectedUnitIds: selected.map((Unit unit) => unit.id).toList(),
          explanation: 'Пользователь просит работу 5.',
        );
      });
      final _FakeUnitCaller caller = _FakeUnitCaller();
      final List<String> auditLines = <String>[];
      final GenerationAuditLog audit = GenerationAuditLog(
        onLine: auditLines.add,
      );
      final GenerationPPathRunner runner = runnerFor(
        resolver: resolver,
        caller: caller,
        audit: audit,
      );

      final GenerationRunResult result = await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Работа 5',
          // Никакого «только»: именно этот случай ломал regex-турникет.
          wishes: '50 карточек по работе 5',
          requestedCards: 50,
        ),
        runId: 'run-intent-1',
      );

      expect(resolver.calls, 1);
      expect(
        resolver.lastUnits,
        hasLength(allUnits.length),
        reason: 'роутер обязан видеть все юниты, а не regex-подмножество',
      );
      expect(
        expectedIds,
        hasLength(expected.length),
        reason: 'выбраны все юниты работы 5 и только они',
      );
      expect(result.cards, hasLength(50));
      expect(caller.requests, isNotEmpty);
      for (final GenerationRequest sent in caller.requests) {
        final RegExpMatch? unit = RegExp(r'## \[([^\]]+)\]')
            .firstMatch(sent.materialsText);
        expect(unit, isNotNull);
        expect(
          expectedIds,
          contains(unit!.group(1)),
          reason: 'в запрос попадает только юнит работы 5',
        );
        for (final String foreign in <String>[
          'трансформатора',
          'Цепь синусоидального тока',
          'соединении электроприемников звездой',
        ]) {
          expect(sent.materialsText, isNot(contains(foreign)));
        }
      }
      final String auditText = auditLines.join('\n');
      expect(
        auditText,
        contains('юнитов до выбора=${allUnits.length}'),
        reason: 'видно, сколько юнитов было до фильтра',
      );
      expect(auditText, contains('IntentResolver вызван'));
      expect(
        auditText,
        contains('выбрано ${expectedIds.length} из ${allUnits.length}'),
      );
      expect(
        auditText,
        contains('в GenerationPlanBuilder уйдёт ${expectedIds.length}'),
      );
      expect(auditText, contains('квоты: юнитов=${expectedIds.length}'));
      audit.dispose();
    },
  );

  test('ambiguous: генерация не стартует, ошибка wishesAmbiguous', () async {
    final ParsedDocument document = await fixture();
    final _FakeUnitCaller caller = _FakeUnitCaller();
    final _FakeResolver resolver = _FakeResolver(
      (String wishes, List<Unit> units) async =>
          IntentResolution.ambiguous(explanation: 'Нужен номер работы.'),
    );
    final GenerationPPathRunner runner = runnerFor(
      resolver: resolver,
      caller: caller,
    );

    await expectLater(
      runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Уточнение',
          wishes: 'сделай карточки по работе',
          requestedCards: 10,
        ),
        runId: 'run-intent-ambiguous',
      ),
      throwsA(isA<AmbiguousWishesException>()),
    );

    expect(
      caller.requests,
      isEmpty,
      reason: 'карточных запросов быть не должно',
    );
    // Код ошибки в generation_jobs пишет production-слой
    // (GenerationPipeline); прямая проводка P-раннера проверяет тип
    // исключения и отсутствие карточных запросов.
  });

  test('сбой роутера: legacy-regex fallback, приложение не падает', () async {
    final ParsedDocument document = await fixture();
    final List<Unit> expected = workFiveUnits(document);
    final Set<String> expectedIds = <String>{
      for (final Unit unit in expected) unit.id,
    };
    final _FakeUnitCaller caller = _FakeUnitCaller();
    final _FakeResolver resolver = _FakeResolver(
      (String wishes, List<Unit> units) async =>
          throw const GenerationException(GenerationErrorCode.network),
    );
    final GenerationPPathRunner runner = runnerFor(
      resolver: resolver,
      caller: caller,
    );

    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Fallback',
        wishes: 'Только работа №5',
        requestedCards: 20,
      ),
      runId: 'run-intent-fallback',
    );

    expect(resolver.calls, 1);
    expect(result.cards, hasLength(20));
    expect(caller.requests, isNotEmpty);
    for (final GenerationRequest sent in caller.requests) {
      final RegExpMatch? unit = RegExp(r'## \[([^\]]+)\]')
          .firstMatch(sent.materialsText);
      expect(expectedIds, contains(unit!.group(1)));
    }
  });

  test(
    'аудит: сбой роутера виден с кодом и указывает regex fallback',
    () async {
      final ParsedDocument document = await fixture();
      final _FakeUnitCaller caller = _FakeUnitCaller();
      final _FakeResolver resolver = _FakeResolver(
        (String wishes, List<Unit> units) async =>
            throw const GenerationException(GenerationErrorCode.network),
      );
      final List<String> auditLines = <String>[];
      final GenerationAuditLog audit = GenerationAuditLog(
        onLine: auditLines.add,
      );
      final GenerationPPathRunner runner = runnerFor(
        resolver: resolver,
        caller: caller,
        audit: audit,
      );

      await runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Аудит fallback',
          wishes: 'Только работа №5',
          requestedCards: 10,
        ),
        runId: 'run-intent-audit-fallback',
      );

      final String text = auditLines.join('\n');
      expect(text, contains('IntentResolver упал'));
      expect(text, contains('code=network'));
      expect(text, contains('fallback на WishesScope'));
      expect(text, contains('fallback WishesScope'));
      audit.dispose();
    },
  );

  test('пустые пожелания: роутер не вызывается, материал целиком', () async {
    final ParsedDocument document = await fixture();
    final _FakeUnitCaller caller = _FakeUnitCaller();
    final _FakeResolver resolver = _FakeResolver(
      (String wishes, List<Unit> units) async =>
          throw StateError('роутер не должен вызываться'),
    );
    final GenerationPPathRunner runner = runnerFor(
      resolver: resolver,
      caller: caller,
      // Фейк не моделирует блоки `<units>` (одна цитата первого юнита на
      // запрос): кейс проверяет «материал целиком» без упаковки. Поведение
      // упаковки покрыто generation_p_path_pack_test.
      packing: null,
    );

    final GenerationRunResult result = await runner.run(
      GenerationRunRequest(
        documents: <ParsedDocument>[document],
        account: testProviderAccount(modelId: 'deepseek-chat'),
        deckName: 'Всё',
        requestedCards: 10,
      ),
      runId: 'run-intent-all',
    );

    expect(resolver.calls, 0);
    expect(result.cards, hasLength(10));
    expect(caller.requests, isNotEmpty);
  });

  test('resolved с несуществующими id: уточнение, не весь документ', () async {
    final ParsedDocument document = await fixture();
    final _FakeUnitCaller caller = _FakeUnitCaller();
    final _FakeResolver resolver = _FakeResolver(
      (String wishes, List<Unit> units) async => IntentResolution.resolved(
        selectedUnitIds: const <String>['unit:does-not-exist'],
      ),
    );
    final GenerationPPathRunner runner = runnerFor(
      resolver: resolver,
      caller: caller,
    );

    await expectLater(
      runner.run(
        GenerationRunRequest(
          documents: <ParsedDocument>[document],
          account: testProviderAccount(modelId: 'deepseek-chat'),
          deckName: 'Ошибка роутера',
          wishes: '50 карточек по работе 5',
          requestedCards: 50,
        ),
        runId: 'run-intent-unknown',
      ),
      throwsA(isA<AmbiguousWishesException>()),
    );
    expect(caller.requests, isEmpty);
  });
}

/// Фейковый LLM-роутер: запоминает вызовы и отдаёт заданный результат.
final class _FakeResolver implements IntentResolver {
  _FakeResolver(this._responder);

  final Future<IntentResolution> Function(String wishes, List<Unit> units)
  _responder;

  int calls = 0;
  List<Unit>? lastUnits;
  String? lastWishes;

  @override
  Future<IntentResolution> resolve({
    required String wishes,
    required List<Unit> units,
  }) {
    calls++;
    lastWishes = wishes;
    lastUnits = units;
    return _responder(wishes, units);
  }
}

/// Фейк вызова модели: отдаёт карточки по `<cards>`, цитата — тело юнита.
class _FakeUnitCaller implements PayloadCardCaller {
  final List<GenerationRequest> requests = <GenerationRequest>[];
  int _sequence = 0;

  @override
  String get promptVersion => 'gen-ru-v13';

  @override
  Future<GenerationResult> generate(
    GenerationRequest request, {
    CancelToken? cancelToken,
    CardPayloadSink? payloadSink,
  }) async {
    requests.add(request);
    final String excerpt = _excerptOf(request.materialsText);
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[
      for (var index = 0; index < request.limit; index++)
        <String, Object?>{
          'front': 'Вопрос ${_sequence + index}: как работает двигатель?',
          'back': 'Ответ ${_sequence + index}: вращение ротора.',
          'card_type': 'basic',
          'source_excerpt': excerpt,
          'tags': <String>['двигатель'],
        },
    ];
    _sequence += request.limit;
    payloadSink?.call(cards, null);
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
    final List<String> lines = materials.split('\n');
    final int heading = lines.indexWhere(
      (String line) => line.trimLeft().startsWith('## ['),
    );
    final String body = (heading >= 0 ? lines.sublist(heading + 1) : lines)
        .join('\n')
        .trim();
    if (body.length <= 400) return body;
    return body.substring(0, 400);
  }
}

/// Фиксированные часы прогона.
class _FixedClock implements Clock {
  const _FixedClock();

  @override
  DateTime now() => DateTime.utc(2026, 12, 2, 10);
}
